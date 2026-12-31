-- Who is behind the numbers of the admin page: online now, active in the last
-- 24 hours, and joined in the last seven days. Only for admins. Somebody who
-- hides when they are online has nothing saved, so they are not in here.
-- And how much happened in the last 24 hours: only numbers, never what anybody
-- wrote.
create function public.admin_people() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  now_us bigint := (extract(epoch from now()) * 1000000)::bigint;
  day_us bigint := now_us - 86400000000;
begin
  perform ping.need_admin();
  return (
    with seen as (
      select d.id, (d.data -> 'at' ->> '$t')::bigint as at,
        d.data -> 'open' = 'true' and (d.data -> 'at' ->> '$t')::bigint > now_us - 180000000 as online
      from public.docs d where d.kind = 'presence'
        and (d.data -> 'at' ->> '$t')::bigint > now_us - 86400000000
    ), fresh as (
      select u.id::text as id, (extract(epoch from u.created_at) * 1000000)::bigint as at
      from auth.users u where not coalesce(u.raw_app_meta_data, '{}') ? 'uid'
        and u.created_at > now() - interval '7 days'
    ), named as (
      select 'online' as list, s.id, s.at from seen s where s.online
      union all select 'active', s.id, s.at from seen s
      union all select 'joined', f.id, f.at from fresh f
    ), numbered as (
      select n.list, n.id, n.at, d.data ->> 'name' as name, d.data ->> 'username' as username,
        row_number() over (partition by n.list order by n.at desc) as place
      from named n join public.docs d on d.kind = 'users' and d.path = 'users/' || n.id
    )
    select jsonb_build_object('online', '[]'::jsonb, 'active', '[]'::jsonb, 'joined', '[]'::jsonb,
        'activity', jsonb_build_object(
          'messages', (select count(*) from public.docs d where d.kind = 'messages'
            and (d.data -> 'sentAt' ->> '$t')::bigint > day_us),
          'chats', (select count(distinct d.parent) from public.docs d where d.kind = 'messages'
            and (d.data -> 'sentAt' ->> '$t')::bigint > day_us),
          'calls', (select count(*) from public.docs d where d.kind = 'calls'
            and (d.data -> 'createdAt' ->> '$t')::bigint > day_us),
          'games', (select count(*) from public.docs d where d.kind = 'games'
            and (d.data -> 'createdAt' ->> '$t')::bigint > day_us)))
      || coalesce(jsonb_object_agg(x.list, x.people), '{}')
    from (select n.list, jsonb_agg(jsonb_build_object('id', n.id, 'name', n.name,
        'username', n.username, 'at', n.at) order by n.at desc) as people
      from numbered n where n.place <= 100 group by n.list) x);
end $$;

-- Everybody, a hundred at a time: who was here last comes first.
create function public.admin_everyone(search text default '', skip int default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare wanted text := lower(trim(both ' @' from search));
begin
  perform ping.need_admin();
  return (select coalesce(jsonb_agg(x.person order by x.place), '[]') from (
    select row_number() over (order by p.at desc nulls last, lower(d.data ->> 'name'), d.id) as place,
      jsonb_build_object('id', d.id, 'name', d.data ->> 'name',
        'username', d.data ->> 'username', 'at', p.at) as person
    from public.docs d left join lateral (
      select (s.data -> 'at' ->> '$t')::bigint as at from public.docs s
      where s.kind = 'presence' and s.path = 'presence/' || d.id) p on true
    where d.kind = 'users' and (wanted = ''
      or strpos(lower(d.data ->> 'username'), wanted) > 0
      or strpos(lower(d.data ->> 'name'), wanted) > 0)
    order by 1 limit 100 offset greatest(skip, 0)) x);
end $$;

-- One of those numbers for each of the last seven days, today last. [ahead] is
-- how many minutes the clock of the reader is ahead of UTC.
create function public.admin_week(what text, ahead int default 0) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  shift bigint := ahead * 60000000::bigint;
  today bigint := ((extract(epoch from now()) * 1000000)::bigint + shift) / 86400000000;
begin
  perform ping.need_admin();
  if what not in ('messages', 'chats', 'calls', 'games') then
    raise exception 'invalid-argument' using errcode = '22023';
  end if;
  return (
    with happened as (
      select d.parent, ((d.data -> case when d.kind = 'messages' then 'sentAt' else 'createdAt' end
        ->> '$t')::bigint + shift) / 86400000000 as day
      from public.docs d where d.kind = case when what = 'chats' then 'messages' else what end
    ), counted as (
      select h.day, case when what = 'chats' then count(distinct h.parent) else count(*) end as n
      from happened h where h.day > today - 7 group by h.day
    )
    select jsonb_agg(coalesce(c.n, 0) order by g.day)
    from generate_series(today - 6, today) g(day) left join counted c on c.day = g.day);
end $$;

revoke all on function public.admin_people(), public.admin_everyone(text, int),
  public.admin_week(text, int) from public, anon;
grant execute on function public.admin_people(), public.admin_everyone(text, int),
  public.admin_week(text, int) to authenticated;

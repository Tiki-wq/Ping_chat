-- For the accounts that are listed under "admins", and nobody else. None of
-- this shows anybody's chats: a report only holds what its writer sent along.
create function ping.need_admin() returns void language plpgsql stable set search_path = '' as $$
begin
  if not ping.is_admin() then
    raise exception 'permission-denied' using errcode = '42501';
  end if;
end $$;

create function public.admin_view() returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare now_us bigint := (extract(epoch from now()) * 1000000)::bigint;
begin
  perform ping.need_admin();
  return jsonb_build_object(
    'people', (select count(*) from public.docs where kind = 'users'),
    'online', (select count(*) from public.docs d where d.kind = 'presence'
      and d.data -> 'open' = 'true'
      and (d.data -> 'at' ->> '$t')::bigint > now_us - 180000000),
    'today', (select count(*) from public.docs d where d.kind = 'presence'
      and (d.data -> 'at' ->> '$t')::bigint > now_us - 86400000000),
    'fresh', (select count(*) from auth.users u
      where not coalesce(u.raw_app_meta_data, '{}') ? 'uid'
        and u.created_at > now() - interval '7 days'),
    'feedback', (select count(*) from public.docs d where d.kind = 'feedback'
      and d.data -> 'done' = 'false'),
    'verified', (select coalesce(jsonb_agg(d.id order by lower(d.data ->> 'name')), '[]')
      from public.docs d where d.kind = 'users' and d.data -> 'verified' = 'true'),
    'reports', (select coalesce(jsonb_agg(r.x), '[]') from (
      select jsonb_build_object('id', d.id, 'from', d.data -> 'from',
        'about', d.data -> 'about', 'reason', d.data -> 'reason',
        'text', d.data -> 'messageText', 'at', d.data -> 'at' -> '$t',
        'done', coalesce(d.data -> 'done', 'false')) x
      from public.docs d where d.kind = 'reports'
      order by (d.data -> 'at' ->> '$t')::bigint desc limit 200) r));
end $$;

create function public.admin_verify(who text, value boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform ping.need_admin();
  update public.docs d
    set data = case when value then d.data || '{"verified": true}' else d.data - 'verified' end,
      version = nextval('ping.versions')
    where d.kind = 'users' and d.path = 'users/' || who;
  if not found then
    raise exception 'not-found' using errcode = 'P0002';
  end if;
end $$;

create function public.admin_report_done(report text, value boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform ping.need_admin();
  update public.docs d set data = d.data || jsonb_build_object('done', value),
      version = nextval('ping.versions')
    where d.kind = 'reports' and d.path = 'reports/' || report;
end $$;

revoke all on function ping.need_admin() from public;
revoke all on function public.admin_view(), public.admin_verify(text, boolean),
  public.admin_report_done(text, boolean) from public, anon;
grant execute on function public.admin_view(), public.admin_verify(text, boolean),
  public.admin_report_done(text, boolean) to authenticated;

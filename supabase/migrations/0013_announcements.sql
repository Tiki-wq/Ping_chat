-- A message from the admin to everybody. The newest one counts, for a week or
-- until it is taken down.
create table ping.announcements (
  id bigint generated always as identity primary key,
  words text not null check (length(words) between 1 and 300),
  by_whom text not null,
  at timestamptz not null default now(),
  ended_at timestamptz
);
alter table ping.announcements enable row level security;
revoke all on ping.announcements from public, anon, authenticated;

create function public.announcement() returns jsonb
language sql stable security definer set search_path = '' as $$
  select case when a.ended_at is null and a.at > now() - interval '7 days'
      and ping.me() is not null
    then jsonb_build_object('id', a.id, 'words', a.words,
      'at', (extract(epoch from a.at) * 1000000)::bigint) end
  from ping.announcements a order by a.id desc limit 1;
$$;

create function public.admin_announce(words text) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform ping.need_admin();
  if length(trim(coalesce(words, ''))) not between 1 and 300 then
    raise exception 'invalid-argument' using errcode = '22023';
  end if;
  insert into ping.announcements (words, by_whom) values (trim(admin_announce.words), ping.me());
end $$;

create function public.admin_end_announcement() returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform ping.need_admin();
  update ping.announcements a set ended_at = now() where a.ended_at is null;
end $$;

revoke all on function public.announcement(), public.admin_announce(text),
  public.admin_end_announcement() from public, anon;
grant execute on function public.announcement(), public.admin_announce(text),
  public.admin_end_announcement() to authenticated;

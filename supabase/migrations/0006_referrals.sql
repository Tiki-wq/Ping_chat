-- Who invited whom. Nobody can read or change this table directly.
create table ping.referrals (
  who text primary key,  -- The new person. Only one other person can invite you.
  by_whom text not null,
  at timestamptz not null default now(),
  check (who <> by_whom)
);
create index on ping.referrals (by_whom, at desc);
alter table ping.referrals enable row level security;
revoke all on ping.referrals from public, anon, authenticated;

-- A new account says once whose link it used. Accounts from the first Ping and
-- accounts older than a day can't, so nobody collects friends who were here.
create function public.refer(username text) returns boolean
language plpgsql volatile security definer set search_path = '' as $$
declare
  me text := ping.me();
  other text := ping.now_at('usernames/' || lower(refer.username)) ->> 'uid';
begin
  if me is null or other is null or other = me
      or ping.now_at('users/' || me) is null
      or ping.now_at('users/' || other) is null
      or not exists (select 1 from auth.users u where u.id = auth.uid()
        and not coalesce(u.raw_app_meta_data, '{}') ? 'uid'
        and u.created_at > now() - interval '1 day') then
    return false;
  end if;
  insert into ping.referrals (who, by_whom) values (me, other) on conflict do nothing;
  return found;
end $$;

-- The people who joined with your link, the newest first.
create function public.my_referrals() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(r.who order by r.at desc), '[]') from ping.referrals r
  where r.by_whom = ping.me()
    and exists (select 1 from public.docs d where d.kind = 'users' and d.path = 'users/' || r.who);
$$;

-- The same as before, and it forgets the invitations too.
create or replace function public.delete_my_account() returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'unauthenticated' using errcode = '42501';
  end if;
  if ping.now_at('users/' || ping.me()) is not null then
    raise exception 'failed-precondition' using errcode = '22023';
  end if;
  delete from ping.referrals r where ping.me() in (r.who, r.by_whom);
  delete from auth.users where id = auth.uid();
end $$;

revoke all on function public.refer(text), public.my_referrals() from public, anon;
grant execute on function public.refer(text), public.my_referrals() to authenticated;

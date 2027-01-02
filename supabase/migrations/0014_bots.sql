-- Against bots and scrapers: limits on how many people one account or one
-- address can look up, and on how many accounts one address can make. And a
-- switch that closes Ping for a while.

create table ping.settings (
  one boolean primary key default true check (one),
  closed boolean not null default false,
  -- Mixed into addresses, so nobody can tell from the table below whose they are.
  salt text not null default gen_random_uuid()::text
);
insert into ping.settings default values;
alter table ping.settings enable row level security;

create table ping.counted (
  who text primary key,
  since timestamptz not null default now(),
  n int not null default 0,
  today date not null default current_date,
  in_day int not null default 0
);
alter table ping.counted enable row level security;
revoke all on ping.settings, ping.counted from public, anon, authenticated;

-- Adds to what somebody did. False once it is too much for an hour or a day.
create function ping.count_up(who_ text, more int, in_hour int, a_day int) returns boolean
language plpgsql volatile security definer set search_path = '' as $$
declare c ping.counted;
begin
  insert into ping.counted as x (who, n, in_day) values (who_, more, more)
    on conflict (who) do update set
      since = case when x.since < now() - interval '1 hour' then now() else x.since end,
      n = case when x.since < now() - interval '1 hour' then more else x.n + more end,
      today = current_date,
      in_day = case when x.today < current_date then more else x.in_day + more end
    returning * into c;
  if random() < 0.005 then
    delete from ping.counted x where x.today < current_date - 1;
  end if;
  return c.n <= in_hour and c.in_day <= a_day;
end $$;

create function ping.address_key(address text) returns text
language sql stable security definer set search_path = '' as $$
  select encode(sha256(convert_to(s.salt || address, 'UTF8')), 'hex') from ping.settings s;
$$;

-- Counts the people somebody was shown. Far above what a person looks at. An
-- address can be shared by a whole school or phone network, so it gets plenty.
create function ping.keep_reads(people int) returns void
language plpgsql volatile security definer set search_path = '' as $$
declare
  heads jsonb := nullif(current_setting('request.headers', true), '')::jsonb;
  address text := coalesce(heads ->> 'cf-connecting-ip',
    nullif(trim(split_part(heads ->> 'x-forwarded-for', ',', 1)), ''));
  fine boolean;
begin
  if people <= 0 then return; end if;
  if ping.me() is not null then
    fine := ping.count_up('me:' || ping.me(), people, 1000, 3000) or ping.is_admin();
  else
    fine := address is null
      or ping.count_up('at:' || ping.address_key(address), people, 600, 3000);
  end if;
  if not fine then
    raise exception 'too-many-requests' using errcode = 'PT429';
  end if;
end $$;

-- While Ping is closed, only admins get in.
create function ping.need_open() returns void
language plpgsql stable security definer set search_path = '' as $$
begin
  if (select s.closed from ping.settings s) and not ping.is_admin() then
    raise exception 'updating' using errcode = 'PT503';
  end if;
end $$;

create function public.is_updating() returns boolean
language sql stable security definer set search_path = '' as $$
  select s.closed from ping.settings s;
$$;

create function public.admin_set_updating(value boolean) returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform ping.need_admin();
  update ping.settings set closed = coalesce(value, false) where one;
end $$;

do $do$
declare
  what record;
  fn regprocedure;
  def text;
begin
  for what in select * from (values
    ('public.db_commit(jsonb, jsonb, uuid)',
     $a$  if jsonb_typeof(writes) <> 'array'$a$,
     $a$  perform ping.need_open();
  if jsonb_typeof(writes) <> 'array'$a$),
    ('public.search_people(text)',
     $a$  if wanted = '' then$a$,
     $a$  perform ping.need_open();
  if wanted = '' then$a$),
    -- Without an account you only look up one name, when signing up.
    ('public.db_get(text[], jsonb)',
     $a$  foreach path_ in array paths loop$a$,
     $a$  perform ping.need_open();
  if ping.me() is null then
    if cardinality(paths) > 5 then
      raise exception 'permission-denied' using errcode = '42501';
    end if;
    perform ping.keep_reads(cardinality(paths));
  end if;
  foreach path_ in array paths loop$a$),
    ('public.db_get(text[], jsonb)',
     $a$  return r;$a$,
     $a$  perform ping.keep_reads((select count(*)::int from jsonb_array_elements(r) e
    where e ? 'd' and e ->> 'p' ~ '^users/[^/]+$' and e ->> 'p' <> 'users/' || ping.me()));
  return r;$a$),
    -- Nobody needs the whole list of people, or of who follows whom.
    ('public.db_query(jsonb, jsonb)',
     $a$  if f is not null then$a$,
     $a$  perform ping.need_open();
  if q ->> 'path' = 'follows' and not exists (
    select 1 from jsonb_array_elements(coalesce(q -> 'where', '[]')) w
    where w ->> 0 in ('from', 'to') and w ->> 1 = '=') then
    raise exception 'permission-denied' using errcode = '42501', detail = 'list follows';
  end if;
  if f is not null then$a$),
    ('public.db_query(jsonb, jsonb)',
     $a$'limit')::int, 2000), 2000)$a$,
     $a$'limit')::int, 2000), case q ->> 'path' when 'users' then 120 else 2000 end)$a$),
    ('public.db_query(jsonb, jsonb)',
     $a$  return r;$a$,
     $a$  if q ->> 'path' = 'users' then
    perform ping.keep_reads(jsonb_array_length(r));
  end if;
  return r;$a$)
  ) v (name, before, after) loop
    fn := what.name::regprocedure;
    def := pg_get_functiondef(fn);
    if (length(def) - length(replace(def, what.before, ''))) <> length(what.before) then
      raise exception 'The rules are not what was expected: %', what.name;
    end if;
    execute replace(def, what.before, what.after);
  end loop;
end $do$;

-- Counting is writing, which a "stable" function may not do.
alter function public.db_get(text[], jsonb) volatile;
alter function public.db_query(jsonb, jsonb) volatile;

-- The same as before, but counted.
create or replace function public.public_profile(username text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
begin
  perform ping.need_open();
  perform ping.keep_reads(1);
  return (select jsonb_build_object(
    'id', u.id,
    'profile', (select jsonb_object_agg(e.key, e.value) from jsonb_each(u.data) e
      where e.key in ('name', 'username', 'bio', 'photo', 'banner', 'verified')),
    'pictures', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'picture', p.data)), '[]')
      from public.docs p where p.kind = 'profile_pictures'
        and p.parent = 'users/' || u.id || '/pictures'))
  from public.docs u
  where u.kind = 'users' and u.data ->> 'username' = lower(public_profile.username)
    and u.data -> 'isPublic' = 'true');
end $$;

-- Supabase asks this before it makes an account, once it is chosen under
-- Authentication, Hooks, "Before User Created". Twenty accounts in an hour for
-- one address, and no email addresses that are made to be thrown away.
create function public.before_sign_up(event jsonb) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  address text := event -> 'metadata' ->> 'ip_address';
  domain text := lower(split_part(event -> 'user' ->> 'email', '@', 2));
begin
  if (select s.closed from ping.settings s) then
    return '{"error": {"http_code": 503, "message": "Ping is getting an update."}}';
  end if;
  if domain in ('mailinator.com', 'guerrillamail.com', 'sharklasers.com', '10minutemail.com',
      'temp-mail.org', 'tempmail.com', 'yopmail.com', 'trashmail.com', 'getnada.com',
      'dispostable.com', 'maildrop.cc', 'throwawaymail.com', 'fakeinbox.com', 'mohmal.com') then
    return '{"error": {"http_code": 400, "message": "Use an email address that you keep."}}';
  end if;
  if address <> '' and not ping.count_up('new:' || ping.address_key(address), 1, 20, 60) then
    return '{"error": {"http_code": 429, "message": "Too many new accounts from here."}}';
  end if;
  return '{}';
end $$;

revoke all on function ping.count_up(text, int, int, int), ping.address_key(text),
  ping.keep_reads(int), ping.need_open() from public, anon, authenticated;
revoke all on function public.is_updating(), public.admin_set_updating(boolean),
  public.before_sign_up(jsonb) from public, anon, authenticated;
grant execute on function public.is_updating() to anon, authenticated;
grant execute on function public.admin_set_updating(boolean) to authenticated;
do $$ begin
  if exists (select 1 from pg_roles where rolname = 'supabase_auth_admin') then
    grant execute on function public.before_sign_up(jsonb) to supabase_auth_admin;
  end if;
end $$;

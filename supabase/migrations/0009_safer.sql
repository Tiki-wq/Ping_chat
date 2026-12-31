-- Harder to misuse: limits on how fast one account can save things and how
-- often an old password can be tried. What the move needed is gone.

-- 1500 changes in five minutes and 60 MB in a day: far above what a person does.
create table ping.pace (
  who text primary key,
  since timestamptz not null default now(),
  changes int not null default 0,
  today date not null default current_date,
  bytes bigint not null default 0
);
alter table ping.pace enable row level security;

create function ping.keep_pace(n int, size int) returns void
language plpgsql security definer set search_path = '' as $$
declare p ping.pace;
begin
  insert into ping.pace as x (who, changes, bytes) values (ping.me(), n, size)
    on conflict (who) do update set
      since = case when x.since < now() - interval '5 minutes' then now() else x.since end,
      changes = case when x.since < now() - interval '5 minutes' then n else x.changes + n end,
      today = current_date,
      bytes = case when x.today < current_date then size else x.bytes + size end
    returning * into p;
  if p.changes > 1500 or p.bytes > 60000000 then
    raise exception 'too-many-requests' using errcode = 'PT429';
  end if;
end $$;

-- The same as before, with the limit.
create or replace function public.db_commit(writes jsonb, expect jsonb default '{}', once uuid default null) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare
  w jsonb; f text; path_ text; p text[]; k text;
  t jsonb := jsonb_build_object('$t', (extract(epoch from clock_timestamp()) * 1000000)::bigint);
  before jsonb := '{}'; versions jsonb := '{}';
  d jsonb; v bigint; op text; touched text[]; answer_ jsonb;
begin
  if ping.me() is null then
    raise exception 'unauthenticated' using errcode = '42501';
  end if;
  if jsonb_typeof(writes) <> 'array' or jsonb_array_length(writes) > 500 then
    raise exception 'invalid-argument' using errcode = '22023';
  end if;

  if once is not null then
    perform pg_advisory_xact_lock(hashtextextended(once::text, 1));
    select x.answer into answer_ from ping.done x
      where x.once = db_commit.once and x.who = ping.me();
    if found then return answer_; end if;
  end if;
  -- First of all, so two saves of one person can't wait for each other.
  perform ping.keep_pace(jsonb_array_length(writes), octet_length(writes::text));

  -- Always in the same order, so two people can't wait for each other.
  select array_agg(x order by x) into touched from (
    select distinct e ->> 'p' x from jsonb_array_elements(writes) e
    union select jsonb_object_keys(expect)) y;
  foreach path_ in array coalesce(touched, '{}') loop
    p := ping.split(path_);
    k := ping.kind_of(p);
    perform pg_advisory_xact_lock(hashtextextended(path_, 0));
    d := null; v := 0;
    select x.data, x.version into d, v from public.docs x
      where x.kind = k and x.path = path_ for update;
    if expect ? path_ and (expect ->> path_)::bigint <> coalesce(v, 0) then
      raise exception 'aborted' using errcode = 'PT409';
    end if;
    before := before || jsonb_build_object(path_, d);
  end loop;

  for w in select * from jsonb_array_elements(writes) loop
    path_ := w ->> 'p'; p := string_to_array(path_, '/'); k := ping.kind_of(p);
    if w ->> 'op' = 'delete' then
      delete from public.docs x where x.kind = k and x.path = path_;
      continue;
    end if;
    d := null;
    select x.data into d from public.docs x where x.kind = k and x.path = path_;
    if w ->> 'op' = 'update' then
      if d is null then
        raise exception 'not-found' using errcode = 'PT404';
      end if;
      for f in select jsonb_object_keys(w -> 'd') loop
        d := ping.put(d, string_to_array(f, '.'), w -> 'd' -> f, t);
      end loop;
    elsif w ->> 'op' in ('set', 'merge') then
      d := ping.settle(d, w -> 'd', t, w ->> 'op' = 'merge');
    else
      raise exception 'invalid-argument' using errcode = '22023';
    end if;
    if jsonb_typeof(d) is distinct from 'object' or octet_length(d::text) > 1450000 then
      raise exception 'invalid-argument' using errcode = '22023', detail = 'Too big';
    end if;
    insert into public.docs as x (kind, path, parent, id, data)
      values (k, path_, array_to_string(p[:cardinality(p) - 1], '/'), p[cardinality(p)], d)
      on conflict (kind, path) do update
        set data = excluded.data, version = excluded.version;
  end loop;

  -- Now that everything is in place, check it. An error undoes all of it.
  perform set_config('ping.before', before::text, true),
    set_config('ping.now', t::text, true);
  foreach path_ in array coalesce(touched, '{}') loop
    if not exists (select 1 from jsonb_array_elements(writes) e where e ->> 'p' = path_) then
      continue;
    end if;
    p := string_to_array(path_, '/'); k := ping.kind_of(p);
    d := null; v := null;
    select x.data, x.version into d, v from public.docs x where x.kind = k and x.path = path_;
    op := case when nullif(before -> path_, 'null'::jsonb) is null then 'create'
      when d is null then 'delete' else 'update' end;
    -- Deleting what is not there changes nothing.
    if op = 'create' and d is null then continue; end if;
    if (ping.may_write(k, p, op, nullif(before -> path_, 'null'::jsonb), d, t)) is not true then
      raise exception 'permission-denied' using errcode = '42501', detail = op || ' ' || k;
    end if;
    versions := versions || jsonb_build_object(path_,
      coalesce(v, nextval('ping.versions')));
  end loop;
  perform ping.tell(before, versions);
  perform set_config('ping.before', '', true);
  answer_ := jsonb_build_object('t', t -> '$t', 'v', versions);
  if once is not null then
    insert into ping.done (once, who, answer) values (db_commit.once, ping.me(), answer_);
    if random() < 0.01 then
      delete from ping.done x where x.at < now() - interval '1 day';
    end if;
  end if;
  return answer_;
end $$;

-- Ten tries of an old password in 15 minutes for one account.
create table ping.tries (
  who text primary key,
  since timestamptz not null default now(),
  n int not null default 0
);
alter table ping.tries enable row level security;

drop function public.old_account(text);
create function public.old_account(address text) returns jsonb
language plpgsql volatile security definer set search_path = '' as $$
declare found_ jsonb; id_ text; tried int;
begin
  select jsonb_build_object('id', u.id, 'uid', u.raw_app_meta_data ->> 'uid'), u.id::text
    into found_, id_ from auth.users u
    where u.email = lower(address) and u.raw_app_meta_data ->> 'old' = 'true';
  if found_ is null then return null; end if;
  insert into ping.tries as x (who, n) values (id_, 1)
    on conflict (who) do update set
      since = case when x.since < now() - interval '15 minutes' then now() else x.since end,
      n = case when x.since < now() - interval '15 minutes' then 1 else x.n + 1 end
    returning n into tried;
  return case when tried <= 10 then found_ end;
end $$;

revoke all on ping.pace, ping.tries from public, anon, authenticated;
revoke all on function ping.keep_pace(int, int) from public, anon, authenticated;
revoke all on function public.old_account(text) from public, anon, authenticated;
grant execute on function public.old_account(text) to service_role;

alter table ping.done enable row level security;

-- Everybody is here now.
drop function public.move_in(jsonb, boolean), public.move_clear(), public.move_over(),
  public.move_check(jsonb), public.move_count();
drop table ping.moving;

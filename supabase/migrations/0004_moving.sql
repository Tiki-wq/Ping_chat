-- Moving people over from Firebase. Only the server may use these.

-- False until people start using Ping here. After that, nothing can be copied
-- over what they have written.
create table ping.moving (is_over boolean not null, only_one boolean primary key default true check (only_one));
insert into ping.moving values (false);

-- Somebody who was moved and has not signed in since.
create function public.old_account(address text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object('id', u.id, 'uid', u.raw_app_meta_data ->> 'uid')
  from auth.users u
  where u.email = lower(address) and u.raw_app_meta_data ->> 'old' = 'true';
$$;

-- Puts documents in place exactly as they were. Safe to run again: what
-- changed in Ping after the move is not touched, unless you ask for it.
create function public.move_in(docs jsonb, again boolean default false) returns int
language plpgsql volatile security definer set search_path = '' as $$
declare n int;
begin
  if (select is_over from ping.moving) then raise exception 'Ping is already in use here'; end if;
  insert into public.docs as x (kind, path, parent, id, data)
    select ping.kind_of(p), array_to_string(p, '/'),
      array_to_string(p[:cardinality(p) - 1], '/'), p[cardinality(p)], e -> 'd'
    from jsonb_array_elements(docs) e, lateral (select ping.split(e ->> 'p') p) y
    on conflict (kind, path) do update
      set data = excluded.data, version = excluded.version where again;
  get diagnostics n = row_count;
  return n;
end $$;

-- Empties everything before the last copy, so what was deleted in the meantime
-- doesn't come back.
create function public.move_clear() returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if (select is_over from ping.moving) then raise exception 'Ping is already in use here'; end if;
  delete from public.docs where true;
end $$;

create function public.move_over() returns void
language sql volatile security definer set search_path = '' as $$
  update ping.moving set is_over = true where true;
$$;

-- Which of these are missing, or not exactly the same.
create function public.move_check(docs jsonb) returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(e ->> 'p'), '[]') from jsonb_array_elements(docs) e
  where ping.now_at(e ->> 'p') is distinct from e -> 'd';
$$;

-- How many there are of each, to compare with Firebase.
create function public.move_count() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_object_agg(kind, n), '{}')
    from (select kind, count(*) n from public.docs group by kind) x;
$$;

revoke all on function public.old_account(text), public.move_in(jsonb, boolean),
  public.move_count(), public.move_clear(), public.move_over(), public.move_check(jsonb) from public, anon, authenticated;
grant execute on function public.old_account(text), public.move_in(jsonb, boolean),
  public.move_count(), public.move_clear(), public.move_over(), public.move_check(jsonb) to service_role;

-- Once somebody has a password here, the one in Firebase never counts again.
create function ping.forget_old_password() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.encrypted_password is distinct from old.encrypted_password
      and new.raw_app_meta_data ->> 'old' = 'true' then
    new.raw_app_meta_data := new.raw_app_meta_data || '{"old": false}';
  end if;
  return new;
end $$;
create trigger forget_old_password before update on auth.users
  for each row execute function ping.forget_old_password();

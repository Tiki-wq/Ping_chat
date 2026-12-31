-- Pictures on a profile, and profiles that anybody with the link can open.
create table public.profile_pictures partition of public.docs for values in ('profile_pictures');
alter table public.profile_pictures enable row level security;
revoke all on public.profile_pictures from anon, authenticated;

do $do$
declare
  what record;
  fn regprocedure;
  def text;
begin
  for what in select * from (values
    ('ping.kind_of(text[])',
     $a$when 'users/stories' then 'stories'$a$,
     $a$when 'users/stories' then 'stories'
      when 'users/pictures' then 'profile_pictures'$a$),
    -- Yours, those of your friends, and those of public profiles.
    ('ping.may_list(text, text[])',
     $a$    when k = 'story_views' then p[2] = me$a$,
     $a$    when k = 'profile_pictures' then p[2] = me
      or (not ping.has_blocked(p[2], me) and (ping.are_friends(p[2], me)
        or coalesce(ping.now_at('users/' || p[2]) -> 'isPublic', 'false') = 'true'))
    when k = 'story_views' then p[2] = me$a$),
    ('ping.may_write(text, text[], text, jsonb, jsonb, jsonb)',
     $a$          'banner', 'note', 'noteAt', 'birthday']$a$,
     $a$          'banner', 'note', 'noteAt', 'birthday', 'isPublic']
      and jsonb_typeof(coalesce(n -> 'isPublic', 'false')) = 'boolean'$a$),
    -- Six at most.
    ('ping.may_write(text, text[], text, jsonb, jsonb, jsonb)',
     $a$  -- Your hidden chats. Nobody else can see that you have any.$a$,
     $a$  when 'profile_pictures' then
    return p[2] = me and (op = 'delete' or (p[4] ~ '^[0-5]$'
      and ping.has_only(n, 'bytes', 'at') and ping.is_bytes(n -> 'bytes', 200000)
      and n -> 'at' = t));

  -- Your hidden chats. Nobody else can see that you have any.$a$)
  ) v (name, before, after) loop
    fn := what.name::regprocedure;
    def := pg_get_functiondef(fn);
    if (length(def) - length(replace(def, what.before, ''))) <> length(what.before) then
      raise exception 'The rules are not what was expected: %', what.name;
    end if;
    execute replace(def, what.before, what.after);
  end loop;
end $do$;

-- What everybody with the link may see: no birthday, note, friends or when
-- somebody was here. Null for a profile that is not public, or not there.
create function public.public_profile(username text) returns jsonb
language sql stable security definer set search_path = '' as $$
  select jsonb_build_object(
    'id', u.id,
    'profile', (select jsonb_object_agg(e.key, e.value) from jsonb_each(u.data) e
      where e.key in ('name', 'username', 'bio', 'photo', 'banner', 'verified')),
    'pictures', (select coalesce(jsonb_agg(jsonb_build_object('id', p.id, 'picture', p.data)), '[]')
      from public.docs p where p.kind = 'profile_pictures'
        and p.parent = 'users/' || u.id || '/pictures'))
  from public.docs u
  where u.kind = 'users' and u.data ->> 'username' = lower(public_profile.username)
    and u.data -> 'isPublic' = 'true';
$$;

-- Finds people by the start of their username, or of a word in their name.
create function public.search_people(search text) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare wanted text := lower(trim(both ' @' from left(search, 60)));
begin
  if ping.me() is null then
    raise exception 'permission-denied' using errcode = '42501';
  end if;
  if wanted = '' then return '[]'; end if;
  return (select coalesce(jsonb_agg(x.id order by x.place, x.name), '[]') from (
    select u.id, lower(u.data ->> 'name') as name,
      case when starts_with(u.data ->> 'username', wanted) then 0
        when starts_with(lower(u.data ->> 'name'), wanted) then 1 else 2 end as place
    from public.docs u where u.kind = 'users' and u.id <> ping.me()
      and (starts_with(u.data ->> 'username', wanted)
        or strpos(' ' || lower(u.data ->> 'name'), ' ' || wanted) > 0)
    order by place, name limit 20) x);
end $$;

revoke all on function public.public_profile(text), public.search_people(text) from public, anon;
grant execute on function public.public_profile(text) to anon, authenticated;
grant execute on function public.search_people(text) to authenticated;

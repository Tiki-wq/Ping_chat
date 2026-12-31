-- The stories of the last two days that you have watched, so they are not new
-- again on another device. It only ever tells you about yourself.
create index on public.story_views (id);
create function public.my_seen_stories() returns jsonb
language sql stable security definer set search_path = '' as $$
  select coalesce(jsonb_agg(split_part(v.path, '/', 4)), '[]') from public.docs v
  where v.kind = 'story_views' and v.id = ping.me()
    and (v.data -> 'at' ->> '$t')::bigint
      > (extract(epoch from now() - interval '2 days') * 1000000)::bigint;
$$;
revoke all on function public.my_seen_stories() from public, anon;
grant execute on function public.my_seen_stories() to authenticated;

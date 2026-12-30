-- The small notes that set up a call only go to the other person, and nobody
-- needs to hear that they were cleared away.
create or replace function ping.listeners(k text, p text[], o jsonb, n jsonb) returns text[] language sql stable set search_path = '' as $$
  select array_agg(distinct x) from unnest(case
    when k = 'conversations' then (select array_agg('user:' || m) from
      jsonb_array_elements_text(coalesce(o -> 'members', '[]') || coalesce(n -> 'members', '[]')) m)
    when k in ('messages', 'games', 'questions', 'callers') then
      (select array_agg('user:' || m) from jsonb_array_elements_text(
        ping.now_at('conversations/' || p[2]) -> 'members') m)
    when k in ('signals', 'call_candidates') and n is null then '{}'
    when k = 'signals' then array['user:' || (n ->> 'to')]
    when k in ('follows', 'friend_requests') then
      array['user:' || (coalesce(n, o) ->> 'from'), 'user:' || (coalesce(n, o) ->> 'to')]
    when k = 'calls' then
      array['user:' || (coalesce(n, o) ->> 'callerId'), 'user:' || (coalesce(n, o) ->> 'calleeId')]
    when k = 'call_candidates' then (select array['user:' || case
        when c ->> 'callerId' = n ->> 'from' then c ->> 'calleeId' else c ->> 'callerId' end]
      from (select ping.now_at('calls/' || p[2]) c) y)
    when k in ('user_private', 'blocks', 'saved', 'joined_communities', 'friends')
      then array['user:' || p[2]]
    when k = 'presence' then array['presence:' || p[2]]
    when k = 'community_posts' then array['community:' || p[2]]
    when k = 'feedback' then array['feedback']
    else '{}' end) x where x is not null;
$$;

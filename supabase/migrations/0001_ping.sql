-- Ping's database.
--
-- Every kind of thing has its own table (users, messages, friends, ...), so
-- you can look at them in the Table Editor. They all have the same columns:
-- where it belongs (path, parent, id) and what it says (data).
--
-- The app never touches the tables. It uses four functions: db_get, db_query,
-- db_count and db_commit. They check the rules at the bottom of this file, so
-- nobody can read or change what they shouldn't.

create schema if not exists ping;
revoke all on schema ping from public;

create sequence ping.versions;

create table public.docs (
  kind text not null,
  path text not null,
  parent text not null,
  id text collate "C" not null,
  data jsonb not null,
  version bigint not null default nextval('ping.versions'),
  primary key (kind, path)
) partition by list (kind);

do $$
declare k text;
begin
  foreach k in array array[
    'users', 'usernames', 'user_private', 'blocks', 'friends',
    'friend_requests', 'follows', 'presence', 'saved', 'joined_communities',
    'stories', 'story_media', 'story_views',
    'conversations', 'conversation_media', 'messages', 'message_media',
    'games', 'questions', 'callers', 'signals',
    'calls', 'call_candidates',
    'communities', 'community_members', 'community_posts',
    'devices', 'reports', 'admins', 'feedback', 'feedback_media']
  loop
    execute format('create table public.%I partition of public.docs for values in (%L)', k, k);
    execute format('alter table public.%I enable row level security', k);
    execute format('revoke all on public.%I from anon, authenticated', k);
  end loop;
end $$;
alter table public.docs enable row level security;
revoke all on public.docs from anon, authenticated;

create index on public.docs (parent, id);
create index on public.messages (parent, (data->'sentAt'));
create index on public.games (parent, (data->'createdAt'));
create index on public.conversations using gin ((data->'members'));
create index on public.calls ((data->>'callerId'), (data->'createdAt'));
create index on public.calls ((data->>'calleeId'), (data->'createdAt'));
create index on public.follows ((data->>'from'));
create index on public.follows ((data->>'to'));
create index on public.friend_requests ((data->>'from'));
create index on public.friend_requests ((data->>'to'));
create index on public.users ((data->>'username') collate "C");
create index on public.messages ((data->>'senderId'));

-- ---------------------------------------------------------------------------
-- Small helpers
-- ---------------------------------------------------------------------------

-- Your id. People who came from the first version of Ping keep their old one.
create function ping.me() returns text language sql stable set search_path = '' as $$
  select coalesce(
    nullif(current_setting('request.jwt.claims', true), '')::jsonb
      -> 'app_metadata' ->> 'uid',
    nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub');
$$;

create function ping.kind_of(p text[]) returns text language sql immutable set search_path = '' as $$
  select case cardinality(p)
    when 2 then case p[1]
      when 'friendRequests' then 'friend_requests'
      when 'users' then 'users' when 'usernames' then 'usernames'
      when 'follows' then 'follows' when 'presence' then 'presence'
      when 'conversations' then 'conversations' when 'calls' then 'calls'
      when 'communities' then 'communities' when 'devices' then 'devices'
      when 'reports' then 'reports' when 'admins' then 'admins'
      when 'feedback' then 'feedback' end
    when 4 then case p[1] || '/' || p[3]
      when 'users/private' then 'user_private'
      when 'users/blocks' then 'blocks'
      when 'users/friends' then 'friends'
      when 'users/saved' then 'saved'
      when 'users/communities' then 'joined_communities'
      when 'users/stories' then 'stories'
      when 'conversations/media' then 'conversation_media'
      when 'conversations/messages' then 'messages'
      when 'conversations/games' then 'games'
      when 'conversations/questions' then 'questions'
      when 'conversations/callers' then 'callers'
      when 'conversations/signals' then 'signals'
      when 'calls/candidates' then 'call_candidates'
      when 'communities/members' then 'community_members'
      when 'communities/posts' then 'community_posts'
      when 'feedback/media' then 'feedback_media' end
    when 6 then case p[1] || '/' || p[3] || '/' || p[5]
      when 'users/stories/media' then 'story_media'
      when 'users/stories/views' then 'story_views'
      when 'conversations/messages/media' then 'message_media' end
  end;
$$;

create function ping.split(path text) returns text[] language plpgsql immutable set search_path = '' as $$
declare p text[] := string_to_array(path, '/');
begin
  if ping.kind_of(p) is null or '' = any (p) or length(path) > 500 then
    raise exception 'permission-denied' using errcode = '42501', detail = 'No such place';
  end if;
  return p;
end $$;

-- What a document says now.
create function ping.now_at(path text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare r jsonb; k text := ping.kind_of(string_to_array(path, '/'));
begin
  select d.data into r from public.docs d where d.kind = k and d.path = now_at.path;
  return r;
end $$;

-- What it said before the change that is being checked.
create function ping.was_at(path text) returns jsonb language plpgsql stable security definer set search_path = '' as $$
declare b jsonb := nullif(current_setting('ping.before', true), '')::jsonb;
begin
  if b ? path then return nullif(b -> path, 'null'::jsonb); end if;
  return ping.now_at(path);
end $$;

create function ping.has(path text) returns boolean language sql stable set search_path = '' as $$
  select ping.was_at(path) is not null;
$$;

create function ping.has_only(j jsonb, variadic allowed text[]) returns boolean language sql immutable set search_path = '' as $$
  select jsonb_typeof(j) = 'object'
    and not exists (select 1 from jsonb_object_keys(j) k where k <> all (allowed));
$$;

create function ping.size_of(j jsonb) returns int language sql immutable set search_path = '' as $$
  select case jsonb_typeof(j)
    when 'object' then (select count(*)::int from jsonb_object_keys(j))
    when 'array' then jsonb_array_length(j)
    when 'string' then length(j #>> '{}') end;
$$;

create function ping.changed(o jsonb, n jsonb) returns text[] language sql immutable set search_path = '' as $$
  select coalesce(array_agg(k), '{}') from (
    select jsonb_object_keys(coalesce(o, '{}')) k
    union select jsonb_object_keys(coalesce(n, '{}'))) x
  where coalesce(o, '{}') -> k is distinct from coalesce(n, '{}') -> k;
$$;

-- True if nothing but your own entry changed.
create function ping.only_mine(o jsonb, n jsonb) returns boolean language sql stable set search_path = '' as $$
  select ping.changed(o, n) <@ array[ping.me()];
$$;

create function ping.is_text(j jsonb, longest int, shortest int default 0) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(j) = 'string'
    and length(j #>> '{}') between shortest and longest, false);
$$;

create function ping.is_whole(j jsonb) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(j) = 'number' and j #>> '{}' ~ '^-?[0-9]{1,15}$', false);
$$;

create function ping.is_bytes(j jsonb, most int default 1048576) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(j) = 'object' and jsonb_typeof(j -> '$b') = 'string'
    and length(j ->> '$b') * 3 / 4 <= most, false);
$$;

create function ping.is_time(j jsonb) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(j) = 'object' and jsonb_typeof(j -> '$t') = 'number', false);
$$;

create function ping.us(j jsonb) returns bigint language sql immutable set search_path = '' as $$
  select (j ->> '$t')::numeric::bigint;
$$;

-- ---------------------------------------------------------------------------
-- Who may read what
-- ---------------------------------------------------------------------------

create function ping.has_blocked(who text, other text) returns boolean language sql stable set search_path = '' as $$
  select ping.has('users/' || who || '/blocks/' || other);
$$;

create function ping.are_friends(who text, other text) returns boolean language sql stable set search_path = '' as $$
  select ping.has('users/' || who || '/friends/' || other);
$$;

create function ping.pair(a text, b text) returns text language sql immutable set search_path = '' as $$
  select case when a collate "C" < b collate "C" then a || '_' || b else b || '_' || a end;
$$;

-- True if this person is your friend, or has written to you in a one-to-one
-- chat, and has not blocked you. Used for stories and for last seen.
create function ping.shares_with_me(who text) returns boolean language sql stable set search_path = '' as $$
  select (ping.are_friends(who, ping.me())
      or coalesce(ping.was_at('conversations/' || ping.pair(ping.me(), who))
           -> 'spoke' -> who = 'true'::jsonb, false))
    and not ping.has_blocked(who, ping.me());
$$;

create function ping.is_admin() returns boolean language sql stable set search_path = '' as $$
  select coalesce(ping.has('admins/' || ping.me()), false);
$$;

create function ping.is_member(chat text) returns boolean language sql stable set search_path = '' as $$
  select coalesce(ping.was_at('conversations/' || chat) -> 'members' ? ping.me(), false);
$$;

-- For a whole collection: true if you may read all of it, false if none of
-- it, and null if it depends on each one.
create function ping.may_list(k text, p text[]) returns boolean language plpgsql stable set search_path = '' as $$
declare me text := ping.me();
begin
  if me is null then return false; end if;
  return case
    when k in ('users', 'follows', 'communities', 'community_members', 'community_posts') then true
    when k in ('user_private', 'blocks', 'saved', 'joined_communities') then p[2] = me
    when k = 'friends' then p[2] = me
      or (ping.are_friends(p[2], me) and not ping.has_blocked(p[2], me)
          and coalesce(ping.now_at('users/' || p[2]) -> 'hidesFriends', 'false') = 'false')
    when k in ('stories', 'story_media') then p[2] = me or ping.shares_with_me(p[2])
    when k = 'story_views' then p[2] = me
    when k in ('messages', 'games', 'questions', 'callers', 'conversation_media')
      then ping.is_member(p[2])
    when k = 'call_candidates' then coalesce(
      me in (ping.now_at('calls/' || p[2]) ->> 'callerId',
             ping.now_at('calls/' || p[2]) ->> 'calleeId'), false)
    when k in ('conversations', 'calls', 'friend_requests', 'signals', 'devices') then null
    when k = 'feedback' then case when ping.is_admin() then true end
    else false end;
end $$;

-- For one document. It is null if there is nothing there.
create function ping.may_read(k text, p text[], d jsonb) returns boolean language plpgsql stable set search_path = '' as $$
declare me text := ping.me(); m jsonb;
begin
  -- The sign-up page looks up one name before there is an account.
  if k = 'usernames' then return true; end if;
  if me is null then return false; end if;
  case k
    when 'presence' then return p[2] = me or ping.shares_with_me(p[2]);
    when 'admins' then return p[2] = me;
    when 'feedback_media' then return ping.is_admin();
    when 'conversations' then return d is null or coalesce(d -> 'members' ? me, false);
    when 'calls' then return d is null
      or coalesce(me in (d ->> 'callerId', d ->> 'calleeId'), false);
    when 'friend_requests' then return coalesce(me in (d ->> 'from', d ->> 'to'), d is null);
    when 'signals' then return coalesce(me in (d ->> 'from', d ->> 'to'), false);
    when 'devices' then return coalesce(d ->> 'uid' = me, false);
    when 'feedback' then return ping.is_admin() or coalesce(d ->> 'from' = me, false);
    when 'message_media' then
      -- A view once photo can be loaded until you have opened it.
      m := ping.now_at('conversations/' || p[2] || '/messages/' || p[4]);
      return ping.is_member(p[2]) and m is not null
        and (coalesce(m -> 'once', 'false') = 'false'
          or (m ->> 'senderId' <> me and not coalesce(m -> 'opened', '{}') ? me));
    else return coalesce(ping.may_list(k, p), false);
  end case;
end $$;

-- ---------------------------------------------------------------------------
-- Who may change what
-- ---------------------------------------------------------------------------

-- o is what it said before, n what it says after, t the time of the change.
-- op is create, update or delete.
create function ping.may_write(k text, p text[], op text, o jsonb, n jsonb, t jsonb)
returns boolean language plpgsql stable set search_path = '' as $$
declare
  me text := ping.me();
  ch text[] := ping.changed(o, n);
  c jsonb;  -- the chat, community, call or message it belongs to
  a jsonb;
  other text;
begin
  if me is null then return false; end if;

  case k
  when 'presence' then
    return p[2] = me and (op = 'delete'
      or (ping.has_only(n, 'open', 'at') and n -> 'at' = t));

  when 'devices' then
    if op = 'delete' then return o ->> 'uid' = me; end if;
    return ping.has_only(n, 'uid', 'platform', 'at', 'private')
      and jsonb_typeof(coalesce(n -> 'private', '[]')) = 'array'
      and ping.size_of(coalesce(n -> 'private', '[]')) <= 500
      and n ->> 'uid' = me
      and n ->> 'platform' in ('android', 'ios')
      and n -> 'at' = t;

  when 'reports' then
    return op = 'create'
      and n ->> 'from' = me and n -> 'at' = t
      and ping.has_only(n, 'from', 'about', 'reason', 'conversationId',
            'messageId', 'messageText', 'at')
      and ping.is_text(n -> 'reason', 100)
      and ping.is_text(n -> 'messageText', 300);

  when 'admins' then return false;

  when 'feedback' then
    if op = 'delete' then return o ->> 'from' = me or ping.is_admin(); end if;
    if op = 'update' then
      return ping.is_admin() and ch <@ array['done']
        and jsonb_typeof(n -> 'done') = 'boolean';
    end if;
    return ping.has_only(n, 'from', 'name', 'kind', 'text', 'device', 'hasPhoto', 'done', 'at')
      and n ->> 'from' = me and n -> 'at' = t
      and n -> 'done' = 'false'
      and jsonb_typeof(n -> 'hasPhoto') = 'boolean'
      and n ->> 'kind' in ('problem', 'idea', 'other')
      and ping.is_text(n -> 'name', 60)
      and ping.is_text(n -> 'text', 2000)
      and ping.is_text(n -> 'device', 200);

  when 'feedback_media' then
    if op = 'delete' then
      return ping.was_at('feedback/' || p[2]) ->> 'from' = me or ping.is_admin();
    end if;
    return op = 'create' and p[4] = 'photo'
      and ping.has_only(n, 'bytes') and ping.is_bytes(n -> 'bytes')
      and not ping.has('feedback/' || p[2])
      and ping.now_at('feedback/' || p[2]) ->> 'from' = me;

  when 'users' then
    if p[2] <> me then return false; end if;
    if op = 'delete' then return true; end if;
    if op = 'create' then
      return ping.has_only(n, 'name', 'username')
        and ping.is_text(n -> 'name', 40, 1)
        and ping.is_text(n -> 'username', 20)
        and ping.now_at('usernames/' || (n ->> 'username')) ->> 'uid' = me;
    end if;
    -- Your own name, bio and photo. The username can't be changed.
    return ch <@ array['name', 'bio', 'photo', 'hidesSeen', 'hidesFriends',
          'banner', 'note', 'noteAt', 'birthday']
      -- Month and day only.
      and coalesce(n ->> 'birthday', '') ~ '^(|[01][0-9]-[0-3][0-9])$'
      and ping.is_text(coalesce(n -> 'note', '""'), 160)
      and (not 'noteAt' = any (ch) or not n ? 'noteAt' or n -> 'noteAt' = t)
      and jsonb_typeof(coalesce(n -> 'hidesSeen', 'false')) = 'boolean'
      and jsonb_typeof(coalesce(n -> 'hidesFriends', 'false')) = 'boolean'
      and ping.is_whole(coalesce(n -> 'banner', '0'))
      and ping.is_text(n -> 'name', 40, 1)
      and ping.is_text(coalesce(n -> 'bio', '""'), 120)
      and (not n ? 'photo' or ping.is_bytes(n -> 'photo', 200000));

  -- Your hidden chats. Nobody else can see that you have any.
  when 'user_private' then return p[2] = me;

  when 'blocks' then
    return p[2] = me and (op = 'delete'
      or (p[4] <> me and ping.has_only(n, 'name', 'at')));

  when 'saved' then
    return p[2] = me and (op = 'delete'
      or ping.has_only(n, 'conversationId', 'from', 'chat', 'text', 'at'));

  when 'joined_communities' then
    return p[2] = me and (op = 'delete'
      or ping.has_only(n, 'name', 'kind', 'about', 'by', 'at'));

  -- Friends are always saved on both sides. Only the person who was asked can
  -- do that, and only while the request is there.
  when 'friends' then
    if me not in (p[2], p[4]) then return false; end if;
    if op = 'delete' then return true; end if;
    other := case when p[2] = me then p[4] else p[2] end;
    return p[2] <> p[4]
      and ping.has_only(n, 'at') and n -> 'at' = t
      and ping.has('friendRequests/' || other || '_' || me)
      -- The request is used up, so nobody can add themselves back later.
      and ping.now_at('friendRequests/' || other || '_' || me) is null
      and not ping.has_blocked(other, me)
      and not ping.has_blocked(me, other);

  when 'stories' then
    if p[2] <> me then return false; end if;
    if op = 'delete' then return true; end if;
    return op = 'create'
      and ping.has_only(n, 'text', 'color', 'hasPhoto', 'createdAt', 'expiresAt')
      and ping.is_text(n -> 'text', 300)
      and ping.is_whole(n -> 'color')
      and jsonb_typeof(n -> 'hasPhoto') = 'boolean'
      and n -> 'createdAt' = t
      and ping.is_time(n -> 'expiresAt')
      and ping.us(n -> 'expiresAt') < ping.us(t) + 90000000000;

  when 'story_media' then return p[2] = me and op in ('create', 'delete');

  when 'story_views' then
    if op = 'delete' then return p[2] = me; end if;
    return p[6] = me and (p[2] = me or ping.shares_with_me(p[2]))
      and ping.has_only(n, 'name', 'at') and n -> 'at' = t
      and n -> 'name' = ping.was_at('users/' || me) -> 'name';

  when 'friend_requests' then
    if op = 'delete' then return me in (o ->> 'from', o ->> 'to'); end if;
    return op = 'create'
      and ping.has_only(n, 'from', 'to', 'at')
      and n ->> 'from' = me and n ->> 'to' <> me and n -> 'at' = t
      and p[2] = me || '_' || (n ->> 'to')
      and ping.has('users/' || (n ->> 'to'))
      and not ping.are_friends(me, n ->> 'to')
      and not ping.has_blocked(n ->> 'to', me)
      and not ping.has_blocked(me, n ->> 'to');

  -- Who follows whom. Nobody has to accept, but both can end it.
  when 'follows' then
    if op = 'delete' then return me in (o ->> 'from', o ->> 'to'); end if;
    return op = 'create'
      and ping.has_only(n, 'from', 'to', 'at')
      and n ->> 'from' = me and n ->> 'to' <> me and n -> 'at' = t
      and p[2] = me || '_' || (n ->> 'to')
      and ping.has('users/' || (n ->> 'to'))
      and not ping.has_blocked(n ->> 'to', me)
      and not ping.has_blocked(me, n ->> 'to');

  -- No update, so a taken username can never be claimed again.
  when 'usernames' then
    if op = 'delete' then
      -- Only when deleting the whole account.
      return o ->> 'uid' = me and ping.now_at('users/' || me) is null;
    end if;
    return op = 'create' and p[2] ~ '^[a-z0-9_]{3,20}$'
      and ping.has_only(n, 'uid') and n ->> 'uid' = me
      and ping.now_at('users/' || me) ->> 'username' = p[2];

  when 'calls' then
    if op = 'create' then
      c := ping.was_at('conversations/' || (n ->> 'conversationId'));
      -- You can only ring someone you share a one-to-one chat with.
      return n ->> 'callerId' = me and n ->> 'calleeId' <> me
        and n ->> 'status' = 'ringing'
        and not ping.has_blocked(n ->> 'calleeId', me)
        and n -> 'createdAt' = t
        and n -> 'callerName' = ping.was_at('users/' || me) -> 'name'
        and coalesce(c -> 'isGroup', 'false') = 'false'
        and jsonb_typeof(n -> 'video') = 'boolean'
        and jsonb_typeof(n -> 'offer') = 'object'
        and c -> 'members' ?& array[me, n ->> 'calleeId'];
    end if;
    -- A call that is over can't be started again.
    return op = 'update'
      and me in (o ->> 'callerId', o ->> 'calleeId')
      and o ->> 'status' in ('ringing', 'accepted')
      and ch <@ array['status', 'offer', 'answer']
      and (n ->> 'status' in ('declined', 'missed', 'ended')
        or (n ->> 'status' = 'accepted' and o ->> 'status' = 'ringing'
            and me = o ->> 'calleeId'));

  when 'call_candidates' then
    if op = 'delete' then return o ->> 'from' = me; end if;
    c := ping.was_at('calls/' || p[2]);
    return op = 'create' and me in (c ->> 'callerId', c ->> 'calleeId')
      and n ->> 'from' = me;

  -- Open to everyone on Ping. The states are made by whoever joins first, and
  -- belong to nobody.
  when 'communities' then
    return op = 'create'
      and ping.has_only(n, 'name', 'kind', 'about', 'by', 'at')
      and ping.is_text(n -> 'name', 60, 2)
      and ping.is_text(n -> 'about', 200)
      and n -> 'at' = t
      and case when p[2] like 'state\_%'
        then n ->> 'kind' = 'state' and n ->> 'by' = ''
        else n ->> 'kind' in ('school', 'other') and n ->> 'by' = me end;

  when 'community_members' then
    return p[4] = me and (op = 'delete'
      or (ping.has_only(n, 'at') and ping.has('communities/' || p[2])));

  when 'community_posts' then
    if op = 'delete' then
      -- The writer, or whoever made the community.
      return o ->> 'by' = me or ping.was_at('communities/' || p[2]) ->> 'by' = me;
    end if;
    return op = 'create'
      and ping.has('communities/' || p[2] || '/members/' || me)
      and ping.has_only(n, 'by', 'name', 'text', 'at')
      and n ->> 'by' = me
      and n -> 'name' = ping.was_at('users/' || me) -> 'name'
      and ping.is_text(n -> 'text', 1000, 1)
      and n -> 'at' = t;

  when 'conversations' then
    return case op
      when 'create' then ping.may_start_chat(p[2], n)
      when 'update' then ping.may_change_chat(o, n, ch)
      else false end;
  else null;
  end case;

  -- Everything that is left belongs to a chat.
  if k = 'signals' and op = 'delete' then
    return me in (o ->> 'from', o ->> 'to');
  end if;
  if not ping.is_member(p[2]) then return false; end if;
  c := ping.was_at('conversations/' || p[2]);

  case k
  -- The group photo.
  when 'conversation_media' then return c -> 'isGroup' = 'true';

  -- Who is in the group call right now.
  when 'callers' then return p[4] = me;

  when 'signals' then return op = 'create' and n ->> 'from' = me;

  -- Games. Everyone in the chat can play, and nobody can change who started
  -- one or which game it is.
  when 'games' then
    if op = 'delete' or not coalesce(
        ping.has_only(n, 'kind', 'startedBy', 'createdAt', 'players', 'status',
          'turn', 'state', 'scores', 'winners', 'updatedAt')
        and n ->> 'status' in ('waiting', 'playing', 'done')
        and jsonb_typeof(n -> 'players') = 'array' and ping.size_of(n -> 'players') <= 50
        and jsonb_typeof(n -> 'turn') = 'string'
        and jsonb_typeof(n -> 'state') = 'object'
        and jsonb_typeof(n -> 'scores') = 'object' and ping.size_of(n -> 'scores') <= 50
        and jsonb_typeof(n -> 'winners') = 'array'
        and n -> 'updatedAt' = t, false) then
      return false;
    end if;
    if op = 'create' then
      return ping.is_open(c)
        and n ->> 'kind' in ('whot', 'ludo', 'trivia', 'song', 'charades', 'debate')
        and n ->> 'startedBy' = me and n -> 'createdAt' = t;
    end if;
    -- A finished game stays as it is.
    return o ->> 'status' <> 'done'
      and not ch && array['kind', 'startedBy', 'createdAt']
      -- In Whot and Ludo you can only move on your own turn, unless you are
      -- leaving, or somebody has been away for a minute.
      and (o ->> 'kind' not in ('whot', 'ludo')
        or o ->> 'status' <> 'playing'
        or o ->> 'turn' = me
        or ping.us(t) > ping.us(o -> 'updatedAt') + 60000000
        or (o -> 'players' ? me and n -> 'players' = (o -> 'players') - me));

  -- Questions, words and topics that people in the chat added.
  when 'questions' then
    return op = 'delete' or (op = 'create'
      and ping.has_only(n, 'kind', 'text', 'options', 'by', 'at')
      and n ->> 'kind' in ('trivia', 'charades', 'debate')
      and ping.is_text(n -> 'text', 200, 1)
      and ping.few_words(n -> 'options', 0, 4, 400)
      and n ->> 'by' = me and n -> 'at' = t);

  when 'messages' then
    return case op
      when 'create' then ping.is_open(c) and ping.may_send(n)
      -- A disappearing message can be deleted once its time is up.
      when 'delete' then o ? 'expiresAt' and ping.us(o -> 'expiresAt') < ping.us(t)
      else ping.may_change_message(c, o, n, ch, t) end;

  -- The sound of a voice message or a view once photo, saved beside it.
  when 'message_media' then
    a := ping.now_at('conversations/' || p[2] || '/messages/' || p[4]);
    if op = 'create' then
      return a ->> 'senderId' = me and ping.has_only(n, 'bytes');
    end if;
    o := ping.was_at('conversations/' || p[2] || '/messages/' || p[4]);
    return op = 'delete' and coalesce(o ->> 'senderId' = me
      -- Everyone opened it.
      or (a -> 'once' = 'true' and ping.size_of(coalesce(a -> 'opened', '{}')) + 1
            >= ping.size_of(c -> 'members'))
      or (o ? 'expiresAt' and ping.us(o -> 'expiresAt') < ping.us(t)), false);
  else return false;
  end case;
end $$;

-- A short list of words, and nothing else.
create function ping.few_words(j jsonb, fewest int, most int, letters int) returns boolean language sql immutable set search_path = '' as $$
  select coalesce(jsonb_typeof(j) = 'array'
    and jsonb_array_length(j) between fewest and most
    and not exists (select 1 from jsonb_array_elements(j) x where jsonb_typeof(x) <> 'string')
    and (select coalesce(sum(length(x)), 0) from jsonb_array_elements_text(j) x) <= letters, false);
$$;

-- Nobody can write in a one-to-one chat when either person blocked the other.
create function ping.is_open(c jsonb) returns boolean language sql stable set search_path = '' as $$
  select c -> 'isGroup' = 'true'
    or (not ping.has_blocked(c #>> '{members,0}', c #>> '{members,1}')
        and not ping.has_blocked(c #>> '{members,1}', c #>> '{members,0}'));
$$;

create function ping.may_start_chat(chat text, n jsonb) returns boolean language sql stable set search_path = '' as $$
  select n -> 'members' ? ping.me()
    and jsonb_typeof(n -> 'members') = 'array'
    and jsonb_array_length(n -> 'members') between 2 and 50
    and ping.has_only(coalesce(n -> 'spoke', '{}'), ping.me())
    and coalesce(n ->> 'admin', ping.me()) = ping.me()
    and n -> 'names' -> ping.me() = ping.was_at('users/' || ping.me()) -> 'name'
    -- A new chat is empty, so nobody can put words in it.
    and n ->> 'lastText' = '' and n ->> 'lastSenderId' = ''
    and ping.size_of(n -> 'unread') = 0
    and ping.is_text(n -> 'title', 60)
    -- Two ids joined by _ belong to the chat of those two people.
    and ((n -> 'isGroup' = 'true' and position('_' in chat) = 0)
      or (n -> 'isGroup' = 'false' and jsonb_array_length(n -> 'members') = 2
          and (n #>> '{members,0}') collate "C" < (n #>> '{members,1}') collate "C"
          and chat = (n #>> '{members,0}') || '_' || (n #>> '{members,1}')));
$$;

create function ping.may_change_chat(o jsonb, n jsonb, ch text[]) returns boolean language plpgsql stable set search_path = '' as $$
declare
  me text := ping.me();
  is_group boolean := coalesce(o -> 'isGroup' = 'true', false);
  admin text := coalesce(o ->> 'admin', o #>> '{members,0}');
  added text[];
begin
  if not coalesce(o -> 'members' ? me, false) then return false; end if;

  if is_group and 'members' = any (ch) then
    -- Anyone in the group can add people.
    if ch <@ array['members', 'names'] and n -> 'members' @> (o -> 'members') then
      select coalesce(array_agg(x), '{}') into added
        from jsonb_array_elements_text(n -> 'members') x where not o -> 'members' ? x;
      return jsonb_array_length(n -> 'members') <= 50
        and ping.changed(o -> 'names', n -> 'names') <@ added;
    end if;
    -- Only the admin can remove somebody else.
    if me = admin and ch <@ array['members']
        and o -> 'members' @> (n -> 'members') and n -> 'members' ? me then
      return true;
    end if;
    -- Anyone can leave. An admin hands the group to somebody still in it.
    return ch <@ array['members', 'admin']
      and n -> 'members' = (o -> 'members') - me
      and (not 'admin' = any (ch)
        or (me = admin and n -> 'members' ? (n ->> 'admin')));
  end if;

  -- Members can refresh the preview and unread counts, but can only change
  -- their own read time and typing state.
  return ch <@ (array['lastText', 'lastSenderId', 'updatedAt', 'unread',
        'lastRead', 'typing', 'spoke', 'theme', 'vanishAfter', 'groupCall',
        'names', 'pinned', 'muted', 'archived', 'streak']
        || case when is_group then array['title', 'photoAt'] else '{}' end)
    and ping.only_mine(o -> 'pinned', n -> 'pinned')
    and ping.only_mine(o -> 'muted', n -> 'muted')
    and ping.only_mine(o -> 'archived', n -> 'archived')
    and ping.is_whole(coalesce(n #> '{streak,count}', '0'))
    and ping.is_whole(coalesce(n #> '{streak,day}', '0'))
    and ping.only_mine(o #> '{streak,days}', n #> '{streak,days}')
    and ping.is_text(n -> 'title', 60)
    and ping.is_text(n -> 'lastText', 500)
    and n ->> 'lastSenderId' in (o ->> 'lastSenderId', me)
    and jsonb_typeof(coalesce(n -> 'unread', '{}')) = 'object'
    -- Blocked people can only change what the other would not notice.
    and (is_group
      or (not ch && array['lastSenderId', 'updatedAt']
          and n ->> 'lastText' in (o ->> 'lastText', 'Message unsent')
          and ping.only_mine(o -> 'unread', n -> 'unread'))
      or ping.is_open(o))
    -- You can only change your own name, to the one on your profile.
    and ping.only_mine(o -> 'names', n -> 'names')
    and (n -> 'names' -> me = o -> 'names' -> me
      or n -> 'names' -> me = ping.was_at('users/' || me) -> 'name'
      or n -> 'names' ->> me = 'Deleted account')
    and ping.only_mine(o -> 'spoke', n -> 'spoke')
    and ping.only_mine(o -> 'lastRead', n -> 'lastRead')
    and ping.only_mine(o -> 'typing', n -> 'typing');
end $$;

create function ping.may_send(n jsonb) returns boolean language sql stable set search_path = '' as $$
  select ping.has_only(n, 'senderId', 'text', 'sentAt', 'reactions', 'unsent',
        'notice', 'image', 'sticker', 'gif', 'voice', 'replyText',
        'replySenderId', 'expiresAt', 'poll', 'votes', 'event', 'play', 'once', 'game')
    and (not n ? 'event' or (ping.has_only(n -> 'event', 'title', 'place', 'at')
      and ping.is_text(n #> '{event,title}', 200)
      and ping.is_text(n #> '{event,place}', 200)
      and ping.is_time(n #> '{event,at}')))
    and (not n ? 'play' or (ping.has_only(n -> 'play', 'id', 'kind')
      and ping.is_text(n #> '{play,id}', 40) and ping.is_text(n #> '{play,kind}', 20)))
    and ping.size_of(coalesce(n -> 'votes', '{}')) = 0
    and jsonb_typeof(coalesce(n -> 'once', 'false')) = 'boolean'
    and (not n ? 'game' or (ping.has_only(n -> 'game', 'step', 'answers')
      and n #>> '{game,step}' in ('ask', 'truth', 'dare')
      and ping.is_text(n #> '{game,answers}', 100)))
    and (not n ? 'poll' or (ping.has_only(n -> 'poll', 'question', 'options')
      and ping.is_text(n #> '{poll,question}', 300)
      and ping.few_words(n #> '{poll,options}', 2, 6, 800)))
    and n ->> 'senderId' = ping.me()
    and n -> 'sentAt' = nullif(current_setting('ping.now', true), '')::jsonb
    and ping.is_text(n -> 'text', 4000)
    and ping.size_of(n -> 'reactions') = 0
    and n -> 'unsent' = 'false'
    and (not n ? 'expiresAt' or ping.is_time(n -> 'expiresAt'))
    -- GIFs only from GIPHY, so a message can't load any other address.
    and (not n ? 'gif'
      or n #>> '{gif,url}' ~ '^https://media[0-9]*[.]giphy[.]com/');
$$;

create function ping.may_change_message(c jsonb, o jsonb, n jsonb, ch text[], t jsonb) returns boolean language plpgsql stable set search_path = '' as $$
declare me text := ping.me();
begin
  -- Edit your own words for 15 minutes.
  if coalesce(ping.is_open(c) and o ->> 'senderId' = me
      and o -> 'unsent' = 'false' and length(o ->> 'text') > 0
      and ping.us(t) < ping.us(o -> 'sentAt') + 900000000
      and ch <@ array['text', 'edited'] and n -> 'edited' = 'true'
      and ping.is_text(n -> 'text', 4000, 1), false) then return true; end if;

  -- Vote in a poll or answer an invitation, for yourself only.
  if coalesce(o -> 'unsent' = 'false' and (o ? 'poll' or o ? 'event')
      and ch <@ array['votes'] and ping.only_mine(o -> 'votes', n -> 'votes')
      and (not n -> 'votes' ? me
        or (ping.is_whole(n -> 'votes' -> me)
          and (n -> 'votes' ->> me)::bigint >= 0
          and (n -> 'votes' ->> me)::bigint < case when o ? 'poll'
            then ping.size_of(o #> '{poll,options}') else 3 end)), false) then
    return true;
  end if;

  -- Mark a view once photo as opened by you. This can't be undone.
  if coalesce(o -> 'once' = 'true' and o ->> 'senderId' <> me
      and ch <@ array['opened'] and ping.only_mine(o -> 'opened', n -> 'opened')
      and n -> 'opened' -> me = 'true', false) then return true; end if;

  -- Either change only your own reaction, or unsend your own message.
  return coalesce(o -> 'unsent' = 'false' and ch <@ array['reactions']
      and ping.only_mine(o -> 'reactions', n -> 'reactions'), false)
    or coalesce(o ->> 'senderId' = me and n -> 'unsent' = 'true'
      and n ->> 'text' = '' and ping.size_of(n -> 'reactions') = 0
      and ch <@ array['unsent', 'text', 'image', 'sticker', 'gif', 'voice',
        'poll', 'votes', 'event', 'play', 'replyText', 'replySenderId',
        'reactions', 'once', 'opened'], false);
end $$;

-- ---------------------------------------------------------------------------
-- Saving
-- ---------------------------------------------------------------------------

-- Works out what a field becomes. Some values are orders: {"$now": 1} is the
-- time of the change, {"$inc": 2} adds up, {"$add": [..]} and {"$rem": [..]}
-- change a list, and {"$del": 1} takes the field away.
create function ping.settle(prev jsonb, v jsonb, t jsonb, merging boolean) returns jsonb language plpgsql immutable set search_path = '' as $$
declare r jsonb; k text; x jsonb;
begin
  if jsonb_typeof(v) <> 'object' then return v; end if;
  if v ? '$t' or v ? '$b' then return v; end if;
  if v ? '$now' then return t; end if;
  if v ? '$del' then return null; end if;
  if v ? '$inc' then
    return to_jsonb(case when jsonb_typeof(prev) = 'number'
      then (prev #>> '{}')::numeric else 0 end + (v ->> '$inc')::numeric);
  end if;
  if v ? '$add' then
    r := case when jsonb_typeof(prev) = 'array' then prev else '[]' end;
    for x in select * from jsonb_array_elements(v -> '$add') loop
      if not exists (select 1 from jsonb_array_elements(r) e where e = x) then
        r := r || jsonb_build_array(x);
      end if;
    end loop;
    return r;
  end if;
  if v ? '$rem' then
    return (select coalesce(jsonb_agg(e order by i), '[]')
      from jsonb_array_elements(case when jsonb_typeof(prev) = 'array'
        then prev else '[]' end) with ordinality z(e, i)
      where not exists (select 1 from jsonb_array_elements(v -> '$rem') y where y = e));
  end if;
  r := case when merging and jsonb_typeof(prev) = 'object' then prev else '{}' end;
  for k in select jsonb_object_keys(v) loop
    x := ping.settle(case when jsonb_typeof(prev) = 'object' then prev -> k end,
      v -> k, t, merging);
    r := case when x is null then r - k else r || jsonb_build_object(k, x) end;
  end loop;
  return r;
end $$;

-- Changes one field, which can be inside another one: names.abc
create function ping.put(d jsonb, field text[], v jsonb, t jsonb) returns jsonb language plpgsql immutable set search_path = '' as $$
declare x jsonb; k text := field[1];
begin
  if jsonb_typeof(d) is distinct from 'object' then d := '{}'; end if;
  if cardinality(field) = 1 then
    x := ping.settle(d -> k, v, t, false);
  else
    if v ? '$del' and jsonb_typeof(d -> k) is distinct from 'object' then return d; end if;
    x := ping.put(d -> k, field[2:], v, t);
  end if;
  return case when x is null then d - k else d || jsonb_build_object(k, x) end;
end $$;

-- Saves several changes at once: all of them, or none.
--
-- writes: [{"op": "set" | "merge" | "update" | "delete", "p": path, "d": data}]
-- expect: {path: version}. If something changed since you read it, nothing is
--         saved and you get "aborted", so you can try again.
-- once:   a number the app makes up for each change. If the answer got lost and
--         the app sends it again, it isn't saved twice.
create unlogged table ping.done (
  once uuid primary key,
  who text not null,
  answer jsonb not null,
  at timestamptz not null default now()
);

create function public.db_commit(writes jsonb, expect jsonb default '{}', once uuid default null) returns jsonb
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

-- ---------------------------------------------------------------------------
-- Live updates
-- ---------------------------------------------------------------------------

-- Who hears about a change. Everyone has one channel of their own, so nobody
-- can listen in on a chat they are not in.
create function ping.listeners(k text, p text[], o jsonb, n jsonb) returns text[] language sql stable set search_path = '' as $$
  select array_agg(distinct x) from unnest(case
    when k = 'conversations' then (select array_agg('user:' || m) from
      jsonb_array_elements_text(coalesce(o -> 'members', '[]') || coalesce(n -> 'members', '[]')) m)
    when k in ('messages', 'games', 'questions', 'callers') then
      (select array_agg('user:' || m) from jsonb_array_elements_text(
        ping.now_at('conversations/' || p[2]) -> 'members') m)
    when k in ('signals', 'follows', 'friend_requests') then
      array['user:' || (coalesce(n, o) ->> 'from'), 'user:' || (coalesce(n, o) ->> 'to')]
    when k = 'calls' then
      array['user:' || (coalesce(n, o) ->> 'callerId'), 'user:' || (coalesce(n, o) ->> 'calleeId')]
    when k = 'call_candidates' then
      array['user:' || (ping.now_at('calls/' || p[2]) ->> 'callerId'),
            'user:' || (ping.now_at('calls/' || p[2]) ->> 'calleeId')]
    when k in ('user_private', 'blocks', 'saved', 'joined_communities', 'friends')
      then array['user:' || p[2]]
    when k = 'presence' then array['presence:' || p[2]]
    when k = 'community_posts' then array['community:' || p[2]]
    when k = 'feedback' then array['feedback']
    else '{}' end) x where x is not null;
$$;

create function ping.tell(before jsonb, versions jsonb) returns void language plpgsql volatile set search_path = '' as $$
declare r record;
begin
  for r in
    with c as (
      select x.key path, string_to_array(x.key, '/') p, x.value v,
        nullif(before -> x.key, 'null'::jsonb) o, ping.now_at(x.key) n
      from jsonb_each(versions) x),
    m as (
      select l topic, c.path, jsonb_strip_nulls(jsonb_build_object('p', c.path, 'v', c.v,
        -- Gone, for everyone or only for you.
        'x', case when c.n is null or (ping.kind_of(c.p) = 'conversations'
          and not c.n -> 'members' ? substr(l, 6)) then 1 end)) head,
        c.n, octet_length(c.n::text) size
      from c, unnest(ping.listeners(ping.kind_of(c.p), c.p, c.o, c.n)) l)
    select topic, jsonb_agg(case when head ? 'x' or size > 60000 then head
      else head || jsonb_build_object('d', n) end order by path) changes
    from m group by topic
  loop
    -- If there is a lot, only say what changed. The app then asks for it.
    if octet_length(r.changes::text) > 200000 then
      r.changes := (select jsonb_agg(e - 'd') from jsonb_array_elements(r.changes) e);
    end if;
    perform realtime.send(jsonb_build_object('c', r.changes), 'change', r.topic, true);
  end loop;
end $$;

create function public.db_may_join(topic text) returns boolean language plpgsql stable security definer set search_path = '' as $$
declare who text := split_part(topic, ':', 2);
begin
  return ping.me() is not null and coalesce(case split_part(topic, ':', 1)
    when 'user' then who = ping.me()
    when 'presence' then who = ping.me() or ping.shares_with_me(who)
    when 'community' then true
    when 'feedback' then ping.is_admin() end, false);
end $$;

-- ---------------------------------------------------------------------------
-- Reading
-- ---------------------------------------------------------------------------

-- known: {path: version} of what the app already has, so it isn't sent twice.
create function public.db_get(paths text[], known jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare path_ text; p text[]; k text; d jsonb; v bigint; r jsonb := '[]';
begin
  if cardinality(paths) > 200 then
    raise exception 'invalid-argument' using errcode = '22023';
  end if;
  foreach path_ in array paths loop
    p := ping.split(path_); k := ping.kind_of(p); d := null; v := 0;
    select x.data, x.version into d, v from public.docs x where x.kind = k and x.path = path_;
    if ping.may_read(k, p, d) is not true then
      r := r || jsonb_build_array(jsonb_build_object('p', path_, 'e', 'permission-denied'));
    elsif d is null then
      r := r || jsonb_build_array(jsonb_build_object('p', path_, 'v', 0));
    elsif (known ->> path_)::bigint = v then
      r := r || jsonb_build_array(jsonb_build_object('p', path_, 'v', v));
    else
      r := r || jsonb_build_array(jsonb_build_object('p', path_, 'v', v, 'd', d));
    end if;
  end loop;
  return r;
end $$;

-- The part of the search that both functions below share.
create function ping.search(q jsonb) returns text language plpgsql stable set search_path = '' as $$
declare
  p text[] := string_to_array(q ->> 'path', '/') || 'x'::text;
  k text := ping.kind_of(p);
  s text; w jsonb; f text; op text; v jsonb; may boolean;
begin
  if k is null then
    raise exception 'permission-denied' using errcode = '42501';
  end if;
  may := ping.may_list(k, p);
  if may = false then
    raise exception 'permission-denied' using errcode = '42501', detail = 'list ' || k;
  end if;
  s := format(' from public.%I x where x.kind = %L and x.parent = %L', k, k, q ->> 'path');
  for w in select * from jsonb_array_elements(coalesce(q -> 'where', '[]')) loop
    f := w ->> 0; op := w ->> 1; v := w -> 2;
    if f !~ '^[A-Za-z]{1,30}$' or op not in ('=', '<', '<=', '>', '>=', 'has') then
      raise exception 'invalid-argument' using errcode = '22023';
    end if;
    s := s || case
      when op = 'has' then format(' and x.data -> %L @> %L::jsonb', f, v)
      when jsonb_typeof(v) = 'string' and op = '=' then format(' and x.data ->> %L = %L', f, v #>> '{}')
      when jsonb_typeof(v) = 'string' then format(' and (x.data ->> %L) collate "C" %s %L', f, op, v #>> '{}')
      else format(' and x.data ? %L and x.data -> %L %s %L::jsonb', f, f, op, v) end;
  end loop;
  if may is null then
    s := s || format(' and ping.may_read(%L, string_to_array(x.path, ''/''), x.data)', k);
  end if;
  return s;
end $$;

-- q: {path, where: [[field, op, value]], order, desc, limit,
--     after: [value, id], from: id}
create function public.db_query(q jsonb, known jsonb default '{}') returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare
  s text := ping.search(q); f text := q ->> 'order'; r jsonb;
  dir text := case when q -> 'desc' = 'true' then 'desc' else 'asc' end;
begin
  if f is not null then
    if f !~ '^[A-Za-z]{1,30}$' then
      raise exception 'invalid-argument' using errcode = '22023';
    end if;
    s := s || format(' and x.data ? %L', f);
    if q ? 'after' then
      s := s || format(' and (x.data -> %L, x.id) %s (%L::jsonb, %L)', f,
        case dir when 'desc' then '<' else '>' end, q -> 'after' -> 0, q -> 'after' ->> 1);
    end if;
  elsif q ? 'from' then
    s := s || format(' and x.id >= %L', q ->> 'from');
  end if;
  s := s || ' order by ' || case when f is null then '' else format('x.data -> %L %s, ', f, dir) end
    || 'x.id ' || dir || format(' limit %s', least(coalesce((q ->> 'limit')::int, 2000), 2000));
  execute 'select coalesce(jsonb_agg(case when ($1 ->> y.path)::bigint = y.version '
    || 'then jsonb_build_object(''p'', y.path, ''v'', y.version) '
    || 'else jsonb_build_object(''p'', y.path, ''v'', y.version, ''d'', y.data) end), ''[]'') '
    || 'from (select x.path, x.version, x.data' || s || ') y' into r using known;
  return r;
end $$;

create function public.db_count(q jsonb) returns bigint
language plpgsql stable security definer set search_path = '' as $$
declare r bigint;
begin
  execute 'select count(*)' || ping.search(q) into r;
  return r;
end $$;

revoke all on all functions in schema ping from public;
revoke all on function public.db_commit(jsonb, jsonb, uuid), public.db_get(text[], jsonb),
  public.db_query(jsonb, jsonb), public.db_count(jsonb), public.db_may_join(text) from public, anon, authenticated;
grant execute on function public.db_get(text[], jsonb) to anon, authenticated;
grant execute on function public.db_commit(jsonb, jsonb, uuid), public.db_query(jsonb, jsonb),
  public.db_count(jsonb), public.db_may_join(text) to authenticated;

create policy "Listen to your own changes" on realtime.messages
  for select to authenticated
  using (realtime.messages.extension = 'broadcast'
    and (select public.db_may_join((select realtime.topic()))));

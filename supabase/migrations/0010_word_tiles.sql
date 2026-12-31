-- Word tiles can be started, in place of the debate. Only on your own turn, as
-- in Whot and Ludo.
do $do$
declare
  fn constant regprocedure := 'ping.may_write(text, text[], text, jsonb, jsonb, jsonb)'::regprocedure;
  def text := pg_get_functiondef(fn);
  before text := def;
begin
  def := replace(def, $a$('whot', 'ludo', 'trivia', 'song', 'charades', 'debate')$a$,
    $a$('whot', 'ludo', 'trivia', 'song', 'charades', 'words')$a$);
  def := replace(def, $a$(o ->> 'kind' not in ('whot', 'ludo')$a$,
    $a$(o ->> 'kind' not in ('whot', 'ludo', 'words')$a$);
  def := replace(def, $a$in ('trivia', 'charades', 'debate')$a$, $a$in ('trivia', 'charades')$a$);
  execute def;
  if (select prosrc from pg_proc where oid = fn) like '%debate%'
      or (length(def) - length(replace(def, '''words''', ''))) / 7 <> 2 then
    raise exception 'The rules are not what was expected';
  end if;
end $do$;

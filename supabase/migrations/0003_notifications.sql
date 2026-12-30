-- For the notifications server: reads a few fields as the person who sent the
-- message, so a large picture is not sent along.
create function public.db_peek(path text, fields text[]) returns jsonb
language plpgsql stable security definer set search_path = '' as $$
declare r jsonb := public.db_get(array[path]) -> 0;
begin
  if r ? 'e' or not r ? 'd' then
    raise exception 'permission-denied' using errcode = '42501';
  end if;
  return (select coalesce(jsonb_object_agg(f, r -> 'd' -> f), '{}')
    from unnest(fields) f where r -> 'd' ? f);
end $$;
revoke all on function public.db_peek(text, text[]) from public, anon;
grant execute on function public.db_peek(text, text[]) to authenticated;

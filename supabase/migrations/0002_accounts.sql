-- Lets people delete their own account, after the app deleted everything else.
create function public.delete_my_account() returns void
language plpgsql volatile security definer set search_path = '' as $$
begin
  if auth.uid() is null then
    raise exception 'unauthenticated' using errcode = '42501';
  end if;
  if ping.now_at('users/' || ping.me()) is not null then
    raise exception 'failed-precondition' using errcode = '22023';
  end if;
  delete from auth.users where id = auth.uid();
end $$;
revoke all on function public.delete_my_account() from public, anon;
grant execute on function public.delete_my_account() to authenticated;

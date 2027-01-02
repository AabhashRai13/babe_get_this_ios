-- delete_user() refuses a call without a signed-in user.
-- An app whose token refresh failed sends the public key instead of the
-- user's token. auth.uid() is then null, so the function deleted nothing and
-- answered success, and the app told the user their account was gone.
-- Run AFTER 006. Written in the iOS repo first (supabase/ios-first-migrations.txt).
-- Compatible with every app version: a signed-in call behaves as before, and
-- both apps already show an error when the call fails.

create or replace function public.delete_user()
returns void
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  -- Solo lists first, while the caller's membership rows still exist to
  -- identify them (they cascade away with auth.users).
  delete from public.lists l
  where exists (
          select 1 from public.list_members m
          where m.list_id = l.id and m.user_id = v_uid
        )
    and not exists (
          select 1 from public.list_members m
          where m.list_id = l.id and m.user_id <> v_uid
        );

  delete from auth.users where id = v_uid;
end;
$function$;

revoke execute on function public.delete_user() from public, anon;
grant  execute on function public.delete_user() to authenticated;

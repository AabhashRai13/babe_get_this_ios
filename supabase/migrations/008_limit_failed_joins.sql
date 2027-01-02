-- An account may enter at most 10 wrong share codes an hour, so that codes
-- cannot be found by trying them all.
-- Run AFTER 007. Written in the iOS repo first (supabase/ios-first-migrations.txt).
-- Compatible with every app version: a join that works and a wrong code get
-- the same answers as before. Over the limit the call fails with
-- 'too_many_attempts', which older versions show as a failed request.

create schema sharing_private;
revoke all on schema sharing_private from public, anon, authenticated;

create table sharing_private.failed_joins (
  user_id   uuid not null references auth.users (id) on delete cascade,
  failed_at timestamptz not null default now()
);

create index failed_joins_user_idx on sharing_private.failed_joins (user_id, failed_at);

alter table sharing_private.failed_joins enable row level security;
revoke all on sharing_private.failed_joins from public, anon, authenticated;

-- A wrong code must be recorded, and raising an error would roll the record
-- back. So the function returns the error PostgREST would have sent for
-- "raise exception 'invalid_code'", with the same status. That needs a json
-- result; a joined list's id still reaches the client as the same JSON string.
drop function public.join_list_by_code(text);

create function public.join_list_by_code(p_code text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  c_max_failures constant int := 10;
  c_window       constant interval := interval '1 hour';
  v_uid          uuid := auth.uid();
  v_list_id      uuid;
begin
  if v_uid is null then
    raise exception 'not_authenticated';
  end if;

  -- One join at a time per account: parallel guesses would all pass the count.
  perform pg_advisory_xact_lock(hashtextextended('join_list_by_code:' || v_uid::text, 0));

  delete from sharing_private.failed_joins
  where user_id = v_uid and failed_at <= now() - c_window;

  if (select count(*) from sharing_private.failed_joins where user_id = v_uid) >= c_max_failures then
    raise exception 'too_many_attempts';
  end if;

  select l.id into v_list_id
  from public.lists l
  where l.share_code = upper(trim(p_code)) and l.deleted_at is null;

  if v_list_id is null then
    insert into sharing_private.failed_joins (user_id) values (v_uid);
    perform set_config('response.status', '400', true);
    return jsonb_build_object(
      'code', 'P0001', 'message', 'invalid_code', 'details', null, 'hint', null);
  end if;

  insert into public.list_members (list_id, user_id)
  values (v_list_id, v_uid)
  on conflict do nothing;   -- joining twice is idempotent

  return to_jsonb(v_list_id);
end;
$$;

revoke execute on function public.join_list_by_code(text) from public, anon;
grant  execute on function public.join_list_by_code(text) to authenticated;

notify pgrst, 'reload schema';

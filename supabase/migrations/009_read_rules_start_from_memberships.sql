-- Reading lists and items starts from the reader's own memberships.
-- The rules called is_list_member() once per row of the whole table, so every
-- app open got slower with every list anyone made. Now the reader's list ids
-- are looked up once and the indexes on lists and items do the rest.
-- Run AFTER 008. Written in the iOS repo first (supabase/ios-first-migrations.txt).
-- Who can read what does not change. The write rules keep is_list_member():
-- they check only the rows being written.

create index if not exists list_members_user_list_idx
  on public.list_members (user_id, list_id);

alter policy lists_select on public.lists
  using (id = any (array(
    select m.list_id from public.list_members m where m.user_id = (select auth.uid())
  )));

alter policy items_select on public.items
  using (list_id = any (array(
    select m.list_id from public.list_members m where m.user_id = (select auth.uid())
  )));

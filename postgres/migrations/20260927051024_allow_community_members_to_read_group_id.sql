-- The community directory separates members by group participation, so authenticated
-- community members need read access to this non-sensitive relationship column.
-- Row visibility remains restricted by community_members_member_select RLS.
grant select (group_id)
  on public.community_members
  to authenticated;


-- Let a signed-in member read only the community spaces they have joined.
-- Use a private SECURITY DEFINER predicate to avoid recursion between the
-- communities and community_members RLS policies.
create schema if not exists private;
revoke all on schema private from public, anon, authenticated;
grant usage on schema private to authenticated;

create or replace function private.is_community_member(p_community_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1
    from public.community_members as member
    where member.community_id = p_community_id
      and member.user_id = (select auth.uid())
  );
$$;

revoke all on function private.is_community_member(uuid) from public, anon, authenticated;
grant execute on function private.is_community_member(uuid) to authenticated;

create policy communities_member_select
  on public.communities
  for select
  to authenticated
  using (private.is_community_member(id));

create policy community_group_types_member_select
  on public.community_group_types
  for select
  to authenticated
  using (private.is_community_member(community_id));

create policy community_questions_member_select
  on public.community_questions
  for select
  to authenticated
  using (private.is_community_member(community_id));

create policy community_members_member_select
  on public.community_members
  for select
  to authenticated
  using (private.is_community_member(community_id));

-- Keep internal auth user IDs out of the participant-facing Data API while
-- allowing the profile fields that community members are meant to see.
revoke select on public.community_members from authenticated;
grant select (id, community_id, role, display_name, age_range, note, created_at)
  on public.community_members to authenticated;

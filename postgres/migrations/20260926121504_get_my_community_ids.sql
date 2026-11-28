-- Return only the caller's own memberships without granting SELECT on user_id.
create or replace function public.get_my_community_ids()
returns setof uuid
language sql
stable
security definer
set search_path = ''
as $$
  select member.community_id
  from public.community_members as member
  where member.user_id = (select auth.uid());
$$;

revoke all on function public.get_my_community_ids() from public, anon, authenticated;
grant execute on function public.get_my_community_ids() to authenticated;

notify pgrst, 'reload schema';

create or replace function public.get_my_group_invite_token(p_group_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select g.invite_token
  from public.community_groups as g
  join public.communities as c on c.id = g.community_id
  join public.community_members as leader on leader.id = g.leader_member_id
  where g.id = p_group_id
    and g.join_policy = 'invite'
    and (
      leader.user_id = (select auth.uid())
      or c.owner_id = (select auth.uid())
    );
$$;

revoke all on function public.get_my_group_invite_token(uuid) from public, anon, authenticated;
grant execute on function public.get_my_group_invite_token(uuid) to authenticated;

notify pgrst, 'reload schema';

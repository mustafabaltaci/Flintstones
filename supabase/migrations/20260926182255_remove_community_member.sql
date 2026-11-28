create or replace function public.remove_community_member(p_community_id uuid, p_member_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_owner_id uuid;
  v_member public.community_members%rowtype;
  v_successor_id uuid;
  v_removed_group_id uuid;
  v_group_deleted boolean := false;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select c.owner_id into v_owner_id
  from public.communities as c
  where c.id = p_community_id
  for update;
  if not found then
    raise exception 'community not found' using errcode = 'P0002';
  end if;
  if v_owner_id <> v_user_id then
    raise exception 'only the community owner can remove a member' using errcode = '42501';
  end if;

  select m.* into v_member
  from public.community_members as m
  where m.id = p_member_id and m.community_id = p_community_id
  for update;
  if not found then
    raise exception 'member not found' using errcode = 'P0002';
  end if;
  if v_member.role = 'owner' or v_member.user_id = v_owner_id then
    raise exception 'the community owner cannot be removed' using errcode = '42501';
  end if;

  v_removed_group_id := v_member.group_id;
  if v_removed_group_id is not null and exists (
    select 1 from public.community_groups as g
    where g.id = v_removed_group_id and g.community_id = p_community_id and g.leader_member_id = v_member.id
  ) then
    perform 1 from public.community_groups as g where g.id = v_removed_group_id for update;

    select m.id into v_successor_id
    from public.community_members as m
    where m.community_id = p_community_id and m.group_id = v_removed_group_id and m.id <> v_member.id
    order by m.created_at, m.id
    limit 1
    for update;

    if v_successor_id is null then
      delete from public.community_groups as g where g.id = v_removed_group_id;
      v_group_deleted := true;
    else
      update public.community_groups as g
      set leader_member_id = v_successor_id
      where g.id = v_removed_group_id;
      update public.community_group_questions as q
      set created_by_member_id = v_successor_id
      where q.group_id = v_removed_group_id and q.created_by_member_id = v_member.id;
    end if;
  end if;

  delete from public.community_membership_requests as r
  where r.community_id = p_community_id and r.user_id = v_member.user_id;
  delete from public.community_members as m where m.id = v_member.id;

  return jsonb_build_object(
    'removedMemberId', v_member.id,
    'removedFromGroupId', v_removed_group_id,
    'successorMemberId', v_successor_id,
    'groupDeleted', v_group_deleted
  );
end;
$$;

revoke all on function public.remove_community_member(uuid, uuid) from public, anon, authenticated;
grant execute on function public.remove_community_member(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

create or replace function public.leave_community_membership(
  p_community_id uuid,
  p_leave_community boolean default false
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_member public.community_members%rowtype;
  v_successor_id uuid;
  v_group_id uuid;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select member.* into v_member
  from public.community_members member
  where member.community_id = p_community_id and member.user_id = v_user_id
  for update;
  if not found then
    raise exception 'community membership not found' using errcode = 'P0002';
  end if;
  if p_leave_community and v_member.role = 'owner' then
    raise exception 'community owner must transfer ownership before leaving' using errcode = '23514';
  end if;

  v_group_id := v_member.group_id;
  if v_group_id is not null then
    perform 1 from public.community_groups group_row where group_row.id = v_group_id for update;

    if exists (
      select 1 from public.community_groups group_row
      where group_row.id = v_group_id and group_row.leader_member_id = v_member.id
    ) then
      select member.id into v_successor_id
      from public.community_members member
      where member.community_id = p_community_id
        and member.group_id = v_group_id
        and member.id <> v_member.id
      order by member.created_at asc, member.id asc
      limit 1
      for update;

      if v_successor_id is not null then
        update public.community_groups
        set leader_member_id = v_successor_id
        where id = v_group_id;

        update public.community_group_questions
        set created_by_member_id = v_successor_id
        where group_id = v_group_id and created_by_member_id = v_member.id;
      elsif not p_leave_community then
        delete from public.community_groups where id = v_group_id;
      end if;
    end if;
  end if;

  if p_leave_community then
    delete from public.community_membership_requests
    where community_id = p_community_id and user_id = v_user_id;
    delete from public.community_members where id = v_member.id;
    return jsonb_build_object('leftCommunity', true, 'leftGroup', v_group_id is not null, 'successorMemberId', v_successor_id);
  end if;

  if v_group_id is not null then
    update public.community_members
    set group_id = null
    where id = v_member.id;
  end if;

  return jsonb_build_object('leftCommunity', false, 'leftGroup', v_group_id is not null, 'successorMemberId', v_successor_id);
end;
$$;

revoke all on function public.leave_community_membership(uuid, boolean) from public, anon, authenticated;
grant execute on function public.leave_community_membership(uuid, boolean) to authenticated;

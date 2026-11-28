create or replace function public.update_community_group_access(
  p_group_id uuid,
  p_join_policy text,
  p_is_open boolean
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_group public.community_groups%rowtype;
  v_max_members integer;
  v_member_count integer;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_join_policy not in ('open','approval','invite') then
    raise exception 'invalid join policy' using errcode = '22023';
  end if;
  select g.* into v_group from public.community_groups g where g.id=p_group_id for update;
  if not found then raise exception 'group not found' using errcode = 'P0002'; end if;
  if not exists (
    select 1 from public.communities c
    where c.id=v_group.community_id and c.owner_id=v_user_id
  ) and not exists (
    select 1 from public.community_members m
    where m.id=v_group.leader_member_id and m.user_id=v_user_id
  ) then
    raise exception 'only the community owner or group leader can edit group access' using errcode = '42501';
  end if;
  select gt.max_members into v_max_members from public.community_group_types gt where gt.id=v_group.group_type_id;
  select count(*) into v_member_count from public.community_members m where m.group_id=v_group.id;
  if p_is_open and v_member_count >= v_max_members then
    raise exception 'group is at capacity' using errcode = '23514';
  end if;
  update public.community_groups set join_policy=p_join_policy, is_open=p_is_open where id=v_group.id;
  return jsonb_build_object('id',v_group.id,'joinPolicy',p_join_policy,'isOpen',p_is_open);
end;
$$;
revoke all on function public.update_community_group_access(uuid,text,boolean) from public, anon, authenticated;
grant execute on function public.update_community_group_access(uuid,text,boolean) to authenticated;

create or replace function public.get_my_group_invite_token(p_group_id uuid)
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select g.invite_token
  from public.community_groups g
  where g.id=p_group_id and g.join_policy='invite'
    and (
      exists (select 1 from public.community_members leader where leader.id=g.leader_member_id and leader.user_id=(select auth.uid()))
      or exists (select 1 from public.communities c where c.id=g.community_id and c.owner_id=(select auth.uid()))
    );
$$;
revoke all on function public.get_my_group_invite_token(uuid) from public, anon, authenticated;
grant execute on function public.get_my_group_invite_token(uuid) to authenticated;

notify pgrst, 'reload schema';

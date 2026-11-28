alter table public.community_members add column current_group_joined_at timestamptz;

update public.community_members m
set current_group_joined_at = coalesce((
  select max(r.reviewed_at) from public.community_group_join_requests r
  where r.member_id = m.id and r.group_id = m.group_id and r.status = 'approved'
), m.created_at)
where m.group_id is not null;

create function private.record_group_join_time()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.current_group_joined_at := case when new.group_id is not null then statement_timestamp() end;
  elsif new.group_id is distinct from old.group_id then
    new.current_group_joined_at := case when new.group_id is not null then statement_timestamp() end;
  end if;
  return new;
end;
$$;

revoke all on function private.record_group_join_time() from public;
create trigger record_group_join_time
before insert or update of group_id on public.community_members
for each row execute function private.record_group_join_time();

create function public.end_community_membership(
  p_community_id uuid, p_member_id uuid, p_action text, p_group_id uuid
)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_owner uuid;
  v_member public.community_members%rowtype;
  v_initial_group uuid;
  v_groups uuid[];
  v_group record;
  v_successor uuid;
begin
  if v_actor is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_action is null or p_action not in ('leave_group', 'leave_community', 'remove_member')
    or (p_group_id is not null) <> (p_action = 'leave_group') then
    raise exception 'invalid membership action' using errcode = '22023';
  end if;

  select m.* into v_member from public.community_members m
  where m.id = p_member_id and m.community_id = p_community_id;
  if not found then raise exception 'membership not found' using errcode = 'P0002'; end if;

  if p_action <> 'leave_group' then
    -- Serialize departure with admission through the community invitation.
    select c.owner_id into v_owner from public.communities c
    where c.id = p_community_id for no key update nowait;
  end if;
  if p_action = 'remove_member' then
    if v_actor is distinct from v_owner or v_member.user_id = v_actor then
      raise exception 'only the owner can remove other members' using errcode = '42501';
    end if;
  elsif v_member.user_id is distinct from v_actor then
    raise exception 'members can only leave for themselves' using errcode = '42501';
  end if;
  if p_action <> 'leave_group' and (v_member.user_id = v_owner or v_member.role = 'owner') then
    raise exception 'the community owner cannot leave' using errcode = '42501';
  end if;

  v_initial_group := v_member.group_id;
  if p_action = 'leave_group' and v_initial_group is distinct from p_group_id then
    raise exception 'group membership changed' using errcode = '23514';
  end if;

  -- Some older groups were led by a manager who did not occupy a seat.
  select array(
    select g.id from public.community_groups g
    where g.community_id = p_community_id
      and (g.id = v_initial_group or (p_action <> 'leave_group' and g.leader_member_id = p_member_id))
    order by g.id for update nowait
  ) into v_groups;

  select m.* into v_member from public.community_members m
  where m.id = p_member_id and m.community_id = p_community_id
  for update nowait;
  if not found or v_member.group_id is distinct from v_initial_group
    or exists (select 1 from public.community_groups g
               where g.community_id = p_community_id and g.leader_member_id = p_member_id
                 and p_action <> 'leave_group' and not (g.id = any(v_groups))) then
    raise exception 'membership changed' using errcode = '23514';
  end if;

  for v_group in
    select g.id, g.leader_member_id from public.community_groups g where g.id = any(v_groups) order by g.id
  loop
    select m.id into v_successor from public.community_members m
    where m.group_id = v_group.id and m.id <> p_member_id
    order by m.current_group_joined_at nulls last, m.created_at, m.id limit 1;

    if v_successor is null then
      update public.community_members set group_id = null where id = p_member_id and group_id = v_group.id;
      delete from public.community_groups where id = v_group.id;
    elsif v_group.leader_member_id = p_member_id then
      update public.community_groups set leader_member_id = v_successor where id = v_group.id;
      update public.community_group_questions set created_by_member_id = v_successor
      where group_id = v_group.id and created_by_member_id = p_member_id;
    end if;
  end loop;

  if p_action = 'leave_group' then
    update public.community_members set group_id = null where id = p_member_id and group_id = p_group_id;
  else
    -- An old approved request would otherwise be returned as active membership on a subsequent join.
    delete from public.community_membership_requests
    where community_id = p_community_id and user_id = v_member.user_id;
    delete from public.community_members where id = p_member_id;
  end if;
end;
$$;

revoke all on function public.end_community_membership(uuid, uuid, text, uuid) from public;
grant execute on function public.end_community_membership(uuid, uuid, text, uuid) to authenticated;

notify pgrst, 'reload schema';

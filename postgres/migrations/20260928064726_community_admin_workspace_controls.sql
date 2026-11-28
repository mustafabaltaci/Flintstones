create or replace function private.can_manage_community_group_workspace(p_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select (select auth.uid()) is not null and exists (
    select 1
    from public.community_groups as group_row
    join public.communities as community on community.id = group_row.community_id
    where group_row.id = p_group_id
      and (
        community.owner_id = (select auth.uid())
        or private.is_community_manager(group_row.community_id)
      )
  );
$$;
revoke all on function private.can_manage_community_group_workspace(uuid) from public, anon, authenticated;
grant execute on function private.can_manage_community_group_workspace(uuid) to authenticated;

drop policy group_workspaces_select on public.community_group_workspaces;
create policy group_workspaces_select on public.community_group_workspaces
  for select to authenticated using (
    private.is_group_board_member(group_id)
    or private.can_manage_community_group_workspace(group_id)
  );

drop policy group_workspaces_insert on public.community_group_workspaces;
create policy group_workspaces_insert on public.community_group_workspaces
  for insert to authenticated with check (
    (private.is_group_board_member(group_id) or private.can_manage_community_group_workspace(group_id))
    and (created_by_member_id is null or private.is_group_board_actor(group_id, created_by_member_id))
  );

drop policy group_workspaces_archive on public.community_group_workspaces;
create policy group_workspaces_archive on public.community_group_workspaces
  for update to authenticated
  using (private.is_group_board_leader(group_id) or private.can_manage_community_group_workspace(group_id))
  with check (private.is_group_board_leader(group_id) or private.can_manage_community_group_workspace(group_id));

create or replace function public.add_community_group_workspaces(p_group_id uuid, p_workspace_types text[])
returns setof public.community_group_workspaces
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_member_id uuid;
  v_next_order integer;
  v_type text;
  v_workspace public.community_group_workspaces%rowtype;
begin
  if (select auth.uid()) is null or not (
    private.is_group_board_member(p_group_id)
    or private.can_manage_community_group_workspace(p_group_id)
  ) then
    raise exception 'only group members or community managers can add workspaces' using errcode = '42501';
  end if;
  if coalesce(cardinality(p_workspace_types), 0) < 1 or cardinality(p_workspace_types) > 4
    or exists (select 1 from unnest(p_workspace_types) as requested(kind)
      where requested.kind not in ('todo', 'board', 'calendar', 'meeting_notes'))
    or (select count(*) from unnest(p_workspace_types) as requested(kind)) <>
       (select count(distinct requested.kind) from unnest(p_workspace_types) as requested(kind)) then
    raise exception 'choose unique available workspace types' using errcode = '22023';
  end if;

  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(p_group_id::text, 0));
  select member.id into v_member_id from public.community_members member
    where member.group_id = p_group_id and member.user_id = (select auth.uid());
  select coalesce(max(workspace.sort_order), -1) + 1 into v_next_order
    from public.community_group_workspaces workspace
    where workspace.group_id = p_group_id and workspace.archived_at is null;

  foreach v_type in array p_workspace_types loop
    insert into public.community_group_workspaces (group_id, workspace_type, sort_order, created_by_member_id)
    values (p_group_id, v_type, v_next_order, v_member_id)
    on conflict (group_id, workspace_type) where archived_at is null do nothing
    returning * into v_workspace;
    if found then
      v_next_order := v_next_order + 1;
      return next v_workspace;
    end if;
  end loop;
  return;
end;
$$;

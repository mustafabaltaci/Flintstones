create or replace function public.can_manage_community_group_workspace(p_group_id uuid)
returns boolean
language sql
stable
security invoker
set search_path = ''
as $$
  select private.can_manage_community_group_workspace(p_group_id);
$$;
revoke all on function public.can_manage_community_group_workspace(uuid) from public, anon, authenticated;
grant execute on function public.can_manage_community_group_workspace(uuid) to authenticated;

create or replace function public.add_community_group_workspaces(p_group_id uuid, p_workspace_types text[])
returns setof public.community_group_workspaces
language plpgsql
security invoker
set search_path = ''
as $$
declare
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
  select coalesce(max(workspace.sort_order), -1) + 1 into v_next_order
    from public.community_group_workspaces workspace
    where workspace.group_id = p_group_id and workspace.archived_at is null;

  foreach v_type in array p_workspace_types loop
    insert into public.community_group_workspaces (group_id, workspace_type, sort_order)
    values (p_group_id, v_type, v_next_order)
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

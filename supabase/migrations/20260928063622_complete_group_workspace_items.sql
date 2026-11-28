alter table public.community_group_workspaces
  drop constraint community_group_workspaces_group_id_workspace_type_key,
  drop constraint community_group_workspaces_group_id_sort_order_key;

create unique index community_group_workspaces_active_type_uidx
  on public.community_group_workspaces (group_id, workspace_type) where archived_at is null;
create unique index community_group_workspaces_active_order_uidx
  on public.community_group_workspaces (group_id, sort_order) where archived_at is null;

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
  if (select auth.uid()) is null or not private.is_group_board_member(p_group_id) then
    raise exception 'only group members can add workspaces' using errcode = '42501';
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

grant update (archived_at) on public.community_group_workspaces to authenticated;
create policy group_workspaces_archive on public.community_group_workspaces
  for update to authenticated using (private.is_group_board_leader(group_id))
  with check (private.is_group_board_leader(group_id));

alter table public.community_group_meeting_notes
  add column participant_member_ids uuid[] not null default '{}'::uuid[]
  check (cardinality(participant_member_ids) <= 100);

drop policy group_meeting_notes_insert on public.community_group_meeting_notes;
create policy group_meeting_notes_insert on public.community_group_meeting_notes
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and private.is_group_board_actor(group_id, created_by_member_id)
    and not exists (
      select 1 from unnest(participant_member_ids) as participant(member_id)
      where not private.is_group_board_member_id(group_id, participant.member_id)
    )
    and exists (select 1 from public.community_group_workspaces w where w.id = workspace_id and w.group_id = community_group_meeting_notes.group_id and w.workspace_type = 'meeting_notes' and w.archived_at is null)
  );

drop policy group_meeting_notes_update on public.community_group_meeting_notes;
create policy group_meeting_notes_update on public.community_group_meeting_notes
  for update to authenticated using (private.is_group_board_member(group_id)) with check (
    private.is_group_board_member(group_id)
    and not exists (
      select 1 from unnest(participant_member_ids) as participant(member_id)
      where not private.is_group_board_member_id(group_id, participant.member_id)
    )
  );

create index community_group_workspaces_creator_idx
  on public.community_group_workspaces (created_by_member_id) where created_by_member_id is not null;
create index community_group_tasks_group_workspace_idx
  on public.community_group_tasks (group_id, workspace_id);
create index community_group_tasks_assignee_idx
  on public.community_group_tasks (assignee_member_id) where assignee_member_id is not null;
create index community_group_tasks_creator_idx
  on public.community_group_tasks (created_by_member_id) where created_by_member_id is not null;
create index community_group_events_group_workspace_idx
  on public.community_group_events (group_id, workspace_id);
create index community_group_events_creator_idx
  on public.community_group_events (created_by_member_id) where created_by_member_id is not null;
create index community_group_meeting_notes_group_workspace_idx
  on public.community_group_meeting_notes (group_id, workspace_id);
create index community_group_meeting_notes_creator_idx
  on public.community_group_meeting_notes (created_by_member_id) where created_by_member_id is not null;

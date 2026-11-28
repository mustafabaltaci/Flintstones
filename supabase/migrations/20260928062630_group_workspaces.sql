create table public.community_group_workspaces (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  workspace_type text not null check (workspace_type in ('todo', 'board', 'calendar', 'meeting_notes')),
  sort_order integer not null check (sort_order >= 0),
  created_by_member_id uuid references public.community_members(id) on delete set null,
  created_at timestamptz not null default now(),
  archived_at timestamptz,
  unique (group_id, workspace_type),
  unique (group_id, sort_order),
  unique (group_id, id)
);

create index community_group_workspaces_group_order_idx
  on public.community_group_workspaces (group_id, sort_order) where archived_at is null;

create table public.community_group_tasks (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  workspace_id uuid not null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  status text not null default 'open' check (status in ('open', 'done')),
  assignee_member_id uuid references public.community_members(id) on delete set null,
  due_date date,
  sort_order integer not null default 0 check (sort_order >= 0),
  created_by_member_id uuid references public.community_members(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (group_id, workspace_id) references public.community_group_workspaces(group_id, id) on delete cascade
);

create index community_group_tasks_workspace_order_idx
  on public.community_group_tasks (workspace_id, status, sort_order, created_at desc);

create table public.community_group_events (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  workspace_id uuid not null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  description text not null default '' check (char_length(description) <= 4000),
  starts_at timestamptz not null,
  ends_at timestamptz,
  location text not null default '' check (char_length(location) <= 300),
  created_by_member_id uuid references public.community_members(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  check (ends_at is null or ends_at >= starts_at),
  foreign key (group_id, workspace_id) references public.community_group_workspaces(group_id, id) on delete cascade
);

create index community_group_events_workspace_start_idx
  on public.community_group_events (workspace_id, starts_at);

create table public.community_group_meeting_notes (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  workspace_id uuid not null,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  meeting_at timestamptz not null default now(),
  agenda text not null default '' check (char_length(agenda) <= 4000),
  notes text not null default '' check (char_length(notes) <= 12000),
  decisions text not null default '' check (char_length(decisions) <= 6000),
  actions text not null default '' check (char_length(actions) <= 6000),
  created_by_member_id uuid references public.community_members(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  foreign key (group_id, workspace_id) references public.community_group_workspaces(group_id, id) on delete cascade
);

create index community_group_meeting_notes_workspace_date_idx
  on public.community_group_meeting_notes (workspace_id, meeting_at desc);

alter table public.community_group_workspaces enable row level security;
alter table public.community_group_tasks enable row level security;
alter table public.community_group_events enable row level security;
alter table public.community_group_meeting_notes enable row level security;

revoke all on public.community_group_workspaces, public.community_group_tasks,
  public.community_group_events, public.community_group_meeting_notes from anon, authenticated;
grant select, insert on public.community_group_workspaces to authenticated;
grant select, insert, update, delete on public.community_group_tasks to authenticated;
grant select, insert, update, delete on public.community_group_events to authenticated;
grant select, insert, update, delete on public.community_group_meeting_notes to authenticated;

create policy group_workspaces_select on public.community_group_workspaces
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_workspaces_insert on public.community_group_workspaces
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and (created_by_member_id is null or private.is_group_board_actor(group_id, created_by_member_id))
  );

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
    on conflict (group_id, workspace_type) do nothing
    returning * into v_workspace;
    if found then
      v_next_order := v_next_order + 1;
      return next v_workspace;
    end if;
  end loop;
  return;
end;
$$;

revoke all on function public.add_community_group_workspaces(uuid, text[]) from public, anon, authenticated;
grant execute on function public.add_community_group_workspaces(uuid, text[]) to authenticated;

create policy group_tasks_select on public.community_group_tasks
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_tasks_insert on public.community_group_tasks
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and private.is_group_board_actor(group_id, created_by_member_id)
    and (assignee_member_id is null or private.is_group_board_member_id(group_id, assignee_member_id))
    and exists (select 1 from public.community_group_workspaces w where w.id = workspace_id and w.group_id = community_group_tasks.group_id and w.workspace_type = 'todo' and w.archived_at is null)
  );
create policy group_tasks_update on public.community_group_tasks
  for update to authenticated using (private.is_group_board_member(group_id)) with check (
    private.is_group_board_member(group_id)
    and (assignee_member_id is null or private.is_group_board_member_id(group_id, assignee_member_id))
  );
create policy group_tasks_delete on public.community_group_tasks
  for delete to authenticated using (private.is_group_board_member(group_id));

create policy group_events_select on public.community_group_events
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_events_insert on public.community_group_events
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and private.is_group_board_actor(group_id, created_by_member_id)
    and exists (select 1 from public.community_group_workspaces w where w.id = workspace_id and w.group_id = community_group_events.group_id and w.workspace_type = 'calendar' and w.archived_at is null)
  );
create policy group_events_update on public.community_group_events
  for update to authenticated using (private.is_group_board_member(group_id)) with check (private.is_group_board_member(group_id));
create policy group_events_delete on public.community_group_events
  for delete to authenticated using (private.is_group_board_member(group_id));

create policy group_meeting_notes_select on public.community_group_meeting_notes
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_meeting_notes_insert on public.community_group_meeting_notes
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and private.is_group_board_actor(group_id, created_by_member_id)
    and exists (select 1 from public.community_group_workspaces w where w.id = workspace_id and w.group_id = community_group_meeting_notes.group_id and w.workspace_type = 'meeting_notes' and w.archived_at is null)
  );
create policy group_meeting_notes_update on public.community_group_meeting_notes
  for update to authenticated using (private.is_group_board_member(group_id)) with check (private.is_group_board_member(group_id));
create policy group_meeting_notes_delete on public.community_group_meeting_notes
  for delete to authenticated using (private.is_group_board_member(group_id));

create or replace function public.create_default_group_board_lists()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.workspace_type = 'board' then
    insert into public.community_group_board_lists (group_id, name, kind, sort_order)
    values
      (new.group_id, 'To do', 'todo', 0),
      (new.group_id, 'In progress', 'doing', 1),
      (new.group_id, 'Done', 'done', 2)
    on conflict (group_id, kind) do nothing;
  end if;
  return new;
end;
$$;

revoke all on function public.create_default_group_board_lists() from public, anon, authenticated;

drop trigger if exists community_groups_create_default_board on public.community_groups;
create trigger group_workspaces_create_default_board
  after insert on public.community_group_workspaces
  for each row execute function public.create_default_group_board_lists();

insert into public.community_group_workspaces (group_id, workspace_type, sort_order)
select g.id, 'board', 0
from public.community_groups g
where exists (select 1 from public.community_group_board_lists l where l.group_id = g.id)
on conflict (group_id, workspace_type) do nothing;

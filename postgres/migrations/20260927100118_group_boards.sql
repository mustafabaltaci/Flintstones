create table public.community_group_board_lists (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  name text not null check (char_length(btrim(name)) between 1 and 50),
  kind text check (kind is null or kind in ('todo', 'doing', 'done')),
  sort_order integer not null check (sort_order >= 0),
  created_at timestamptz not null default now(),
  unique (group_id, id),
  unique (group_id, sort_order),
  unique (group_id, kind)
);

create table public.community_group_board_cards (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  list_id uuid not null,
  title text not null check (char_length(btrim(title)) between 1 and 120),
  description text not null default '' check (char_length(description) <= 4000),
  assignee_member_id uuid references public.community_members(id) on delete set null,
  due_date date,
  sort_order integer not null check (sort_order >= 0),
  created_by_member_id uuid references public.community_members(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (group_id, id),
  foreign key (group_id, list_id) references public.community_group_board_lists(group_id, id) on delete restrict,
  unique (list_id, sort_order)
);

create table public.community_group_board_comments (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null,
  card_id uuid not null,
  author_member_id uuid references public.community_members(id) on delete set null,
  body text not null check (char_length(btrim(body)) between 1 and 2000),
  created_at timestamptz not null default now(),
  foreign key (group_id, card_id) references public.community_group_board_cards(group_id, id) on delete cascade
);

create table public.community_group_board_checklists (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null,
  card_id uuid not null,
  title text not null default 'Checklist' check (char_length(btrim(title)) between 1 and 80),
  sort_order integer not null default 0 check (sort_order >= 0),
  created_at timestamptz not null default now(),
  foreign key (group_id, card_id) references public.community_group_board_cards(group_id, id) on delete cascade,
  unique (group_id, id),
  unique (card_id, sort_order)
);

create table public.community_group_board_checklist_items (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null,
  checklist_id uuid not null references public.community_group_board_checklists(id) on delete cascade,
  title text not null check (char_length(btrim(title)) between 1 and 160),
  is_complete boolean not null default false,
  sort_order integer not null check (sort_order >= 0),
  created_at timestamptz not null default now(),
  foreign key (group_id, checklist_id) references public.community_group_board_checklists(group_id, id) on delete cascade,
  unique (checklist_id, sort_order)
);

create index community_group_board_lists_group_order_idx on public.community_group_board_lists(group_id, sort_order);
create index community_group_board_cards_group_list_order_idx on public.community_group_board_cards(group_id, list_id, sort_order);
create index community_group_board_comments_card_created_idx on public.community_group_board_comments(card_id, created_at);
create index community_group_board_checklists_card_order_idx on public.community_group_board_checklists(card_id, sort_order);
create index community_group_board_items_checklist_order_idx on public.community_group_board_checklist_items(checklist_id, sort_order);

create or replace function private.is_group_board_member(p_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_members m
    where m.group_id = p_group_id and m.user_id = (select auth.uid())
  );
$$;

create or replace function private.is_group_board_leader(p_group_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_groups g
    join public.community_members m on m.id = g.leader_member_id
    where g.id = p_group_id and m.user_id = (select auth.uid())
  );
$$;

create or replace function private.is_group_board_member_id(p_group_id uuid, p_member_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_members m
    where m.id = p_member_id and m.group_id = p_group_id
  );
$$;

create or replace function private.is_group_board_actor(p_group_id uuid, p_member_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_members m
    where m.id = p_member_id and m.group_id = p_group_id and m.user_id = (select auth.uid())
  );
$$;

create or replace function public.reorder_community_group_board_lists(p_group_id uuid, p_list_ids uuid[])
returns boolean
language plpgsql
security invoker
set search_path = ''
as $$
declare
  v_count integer;
  v_offset integer;
begin
  if (select auth.uid()) is null or not private.is_group_board_leader(p_group_id) then
    raise exception 'only the group leader can reorder board lists' using errcode = '42501';
  end if;

  select count(*) into v_count from public.community_group_board_lists where group_id = p_group_id;
  if cardinality(p_list_ids) is distinct from v_count
     or exists (select 1 from unnest(p_list_ids) as submitted(id) group by id having count(*) > 1)
     or exists (select 1 from unnest(p_list_ids) as submitted(id)
                where not exists (select 1 from public.community_group_board_lists l where l.id = submitted.id and l.group_id = p_group_id)) then
    raise exception 'the list order does not match this board' using errcode = '22023';
  end if;

  select coalesce(max(sort_order), 0) + v_count + 1 into v_offset
  from public.community_group_board_lists where group_id = p_group_id;
  update public.community_group_board_lists set sort_order = sort_order + v_offset where group_id = p_group_id;
  update public.community_group_board_lists as l
  set sort_order = submitted.ordinality - 1
  from unnest(p_list_ids) with ordinality as submitted(id, ordinality)
  where l.id = submitted.id and l.group_id = p_group_id;
  return true;
end;
$$;

revoke all on function private.is_group_board_member(uuid) from public, anon, authenticated;
revoke all on function private.is_group_board_leader(uuid) from public, anon, authenticated;
revoke all on function private.is_group_board_member_id(uuid, uuid) from public, anon, authenticated;
revoke all on function private.is_group_board_actor(uuid, uuid) from public, anon, authenticated;
revoke all on function public.reorder_community_group_board_lists(uuid, uuid[]) from public, anon, authenticated;
grant execute on function private.is_group_board_member(uuid) to authenticated;
grant execute on function private.is_group_board_leader(uuid) to authenticated;
grant execute on function private.is_group_board_member_id(uuid, uuid) to authenticated;
grant execute on function private.is_group_board_actor(uuid, uuid) to authenticated;
grant execute on function public.reorder_community_group_board_lists(uuid, uuid[]) to authenticated;

alter table public.community_group_board_lists enable row level security;
alter table public.community_group_board_cards enable row level security;
alter table public.community_group_board_comments enable row level security;
alter table public.community_group_board_checklists enable row level security;
alter table public.community_group_board_checklist_items enable row level security;

revoke all on public.community_group_board_lists, public.community_group_board_cards,
  public.community_group_board_comments, public.community_group_board_checklists,
  public.community_group_board_checklist_items from anon, authenticated;
grant select, insert, delete on public.community_group_board_lists to authenticated;
grant update (name, sort_order) on public.community_group_board_lists to authenticated;
grant select, insert, delete on public.community_group_board_cards to authenticated;
grant update (list_id, title, description, assignee_member_id, due_date, sort_order, updated_at)
  on public.community_group_board_cards to authenticated;
grant select, insert, delete on public.community_group_board_comments to authenticated;
grant select, insert, delete on public.community_group_board_checklists to authenticated;
grant update (title, sort_order) on public.community_group_board_checklists to authenticated;
grant select, insert, delete on public.community_group_board_checklist_items to authenticated;
grant update (title, is_complete, sort_order) on public.community_group_board_checklist_items to authenticated;

create policy group_board_lists_select on public.community_group_board_lists
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_board_lists_insert on public.community_group_board_lists
  for insert to authenticated with check (private.is_group_board_leader(group_id));
create policy group_board_lists_update on public.community_group_board_lists
  for update to authenticated using (private.is_group_board_leader(group_id))
  with check (private.is_group_board_leader(group_id));
create policy group_board_lists_delete on public.community_group_board_lists
  for delete to authenticated using (private.is_group_board_leader(group_id) and kind is null);

create policy group_board_cards_select on public.community_group_board_cards
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_board_cards_insert on public.community_group_board_cards
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and private.is_group_board_actor(group_id, created_by_member_id)
    and (assignee_member_id is null or private.is_group_board_member_id(group_id, assignee_member_id))
  );
create policy group_board_cards_update on public.community_group_board_cards
  for update to authenticated using (private.is_group_board_member(group_id))
  with check (private.is_group_board_member(group_id)
    and (assignee_member_id is null or private.is_group_board_member_id(group_id, assignee_member_id)));
create policy group_board_cards_delete on public.community_group_board_cards
  for delete to authenticated using (private.is_group_board_member(group_id));

create policy group_board_comments_select on public.community_group_board_comments
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_board_comments_insert on public.community_group_board_comments
  for insert to authenticated with check (
    private.is_group_board_member(group_id)
    and private.is_group_board_actor(group_id, author_member_id)
  );
create policy group_board_comments_delete on public.community_group_board_comments
  for delete to authenticated using (private.is_group_board_member(group_id) and private.is_group_board_actor(group_id, author_member_id));

create policy group_board_checklists_select on public.community_group_board_checklists
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_board_checklists_insert on public.community_group_board_checklists
  for insert to authenticated with check (private.is_group_board_member(group_id));
create policy group_board_checklists_update on public.community_group_board_checklists
  for update to authenticated using (private.is_group_board_member(group_id)) with check (private.is_group_board_member(group_id));
create policy group_board_checklists_delete on public.community_group_board_checklists
  for delete to authenticated using (private.is_group_board_member(group_id));

create policy group_board_items_select on public.community_group_board_checklist_items
  for select to authenticated using (private.is_group_board_member(group_id));
create policy group_board_items_insert on public.community_group_board_checklist_items
  for insert to authenticated with check (private.is_group_board_member(group_id));
create policy group_board_items_update on public.community_group_board_checklist_items
  for update to authenticated using (private.is_group_board_member(group_id)) with check (private.is_group_board_member(group_id));
create policy group_board_items_delete on public.community_group_board_checklist_items
  for delete to authenticated using (private.is_group_board_member(group_id));

create or replace function public.create_default_group_board_lists()
returns trigger
language plpgsql
security invoker
set search_path = ''
as $$
begin
  insert into public.community_group_board_lists (group_id, name, kind, sort_order)
  values
    (new.id, 'To do', 'todo', 0),
    (new.id, 'In progress', 'doing', 1),
    (new.id, 'Done', 'done', 2);
  return new;
end;
$$;

create trigger community_groups_create_default_board
  after insert on public.community_groups
  for each row execute function public.create_default_group_board_lists();

revoke all on function public.create_default_group_board_lists() from public, anon, authenticated;

create or replace function private.delete_group_board_before_group_removal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.community_group_board_cards where group_id = old.id;
  delete from public.community_group_board_lists where group_id = old.id;
  return old;
end;
$$;

revoke all on function private.delete_group_board_before_group_removal() from public, anon, authenticated;
create trigger community_groups_delete_board
  before delete on public.community_groups
  for each row execute function private.delete_group_board_before_group_removal();

insert into public.community_group_board_lists (group_id, name, kind, sort_order)
select g.id, defaults.name, defaults.kind, defaults.sort_order
from public.community_groups g
cross join (values ('To do', 'todo', 0), ('In progress', 'doing', 1), ('Done', 'done', 2)) as defaults(name, kind, sort_order)
where not exists (
  select 1 from public.community_group_board_lists existing
  where existing.group_id = g.id and existing.kind = defaults.kind
);

-- Community managers are community members with cross-group management rights.
alter table public.community_members
  drop constraint community_members_role_check,
  add constraint community_members_role_check check (role in ('owner', 'manager', 'member'));
create or replace function private.is_community_manager(p_community_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_members m
    where m.community_id = p_community_id and m.user_id = (select auth.uid())
      and m.role in ('owner', 'manager')
  );
$$;
revoke all on function private.is_community_manager(uuid) from public, anon, authenticated;
grant execute on function private.is_community_manager(uuid) to authenticated;

-- Owners may grant/revoke the manager role, but cannot alter their own owner row.
create or replace function public.set_community_manager(p_community_id uuid, p_member_id uuid, p_is_manager boolean)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_owner_id uuid := (select auth.uid());
  v_target public.community_members%rowtype;
begin
  if v_owner_id is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if not exists (select 1 from public.communities c where c.id = p_community_id and c.owner_id = v_owner_id) then
    raise exception 'only the community owner can assign managers' using errcode = '42501';
  end if;
  select m.* into v_target from public.community_members m
  where m.id = p_member_id and m.community_id = p_community_id for update;
  if not found then raise exception 'member not found' using errcode = 'P0002'; end if;
  if v_target.role = 'owner' then raise exception 'the owner role cannot be changed' using errcode = '42501'; end if;
  update public.community_members set role = case when p_is_manager then 'manager' else 'member' end
  where id = p_member_id;
  if p_is_manager then perform public.set_community_member_group(p_community_id, p_member_id, null); end if;
  return true;
end;
$$;
revoke all on function public.set_community_manager(uuid, uuid, boolean) from public, anon, authenticated;
grant execute on function public.set_community_manager(uuid, uuid, boolean) to authenticated;

create or replace function public.set_community_member_group(p_community_id uuid, p_member_id uuid, p_group_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
declare
  v_member public.community_members%rowtype;
  v_max integer;
  v_count integer;
  v_successor uuid;
begin
  if not private.is_community_manager(p_community_id) then raise exception 'manager role required' using errcode='42501'; end if;
  select * into v_member from public.community_members where id=p_member_id and community_id=p_community_id for update;
  if not found then raise exception 'member not found' using errcode='P0002'; end if;
  if v_member.role = 'owner' or (v_member.role = 'manager' and p_group_id is not null) then
    raise exception 'owners and managers cannot be moved into a group' using errcode='42501';
  end if;
  if p_group_id is not null then
    if not exists (select 1 from public.community_groups where id=p_group_id and community_id=p_community_id) then
      raise exception 'group not found' using errcode='P0002';
    end if;
    select gt.max_members into v_max from public.community_groups g join public.community_group_types gt on gt.id=g.group_type_id where g.id=p_group_id;
    select count(*) into v_count from public.community_members where group_id=p_group_id and id<>p_member_id;
    if v_count>=v_max then raise exception 'group is full' using errcode='23514'; end if;
  end if;
  if v_member.group_id is not null and exists (select 1 from public.community_groups where id=v_member.group_id and leader_member_id=v_member.id) then
    select id into v_successor from public.community_members where group_id=v_member.group_id and id<>v_member.id order by created_at,id limit 1 for update;
    if v_successor is null then
      delete from public.community_groups where id=v_member.group_id;
    else
      update public.community_groups set leader_member_id=v_successor where id=v_member.group_id;
      update public.community_group_questions set created_by_member_id=v_successor where group_id=v_member.group_id and created_by_member_id=v_member.id;
    end if;
  end if;
  update public.community_members set group_id=p_group_id where id=p_member_id;
  return true;
end;
$$;
revoke all on function public.set_community_member_group(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.set_community_member_group(uuid, uuid, uuid) to authenticated;

create or replace function public.delete_community_group(p_community_id uuid, p_group_id uuid)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  if not private.is_community_manager(p_community_id) then raise exception 'manager role required' using errcode='42501'; end if;
  delete from public.community_groups where id=p_group_id and community_id=p_community_id;
  if not found then raise exception 'group not found' using errcode='P0002'; end if;
  return true;
end;
$$;
revoke all on function public.delete_community_group(uuid, uuid) from public, anon, authenticated;
grant execute on function public.delete_community_group(uuid, uuid) to authenticated;

create or replace function public.create_community_group_with_policy(
  p_community_id uuid, p_group_type_id uuid, p_name text, p_answers jsonb, p_extra_questions jsonb, p_join_policy text
)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_user_id uuid := (select auth.uid());
  v_group jsonb;
  v_group_id uuid;
  v_is_manager boolean;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode='42501'; end if;
  if p_join_policy not in ('open','approval','invite') then raise exception 'choose a valid admission mode' using errcode='22023'; end if;
  v_is_manager := private.is_community_manager(p_community_id);
  v_group := public.create_community_group(p_community_id,p_group_type_id,p_name,p_answers,p_extra_questions);
  v_group_id := (v_group->>'id')::uuid;
  update public.community_groups g set join_policy=p_join_policy
  where g.id=v_group_id and g.community_id=p_community_id and exists (
    select 1 from public.community_members m where m.id=g.leader_member_id and m.user_id=v_user_id
  );
  if not found then raise exception 'group creator could not be verified' using errcode='42501'; end if;
  if v_is_manager then update public.community_members set group_id=null where user_id=v_user_id and community_id=p_community_id; end if;
  return v_group || jsonb_build_object('joinPolicy',p_join_policy);
end;
$$;
revoke all on function public.create_community_group_with_policy(uuid,uuid,text,jsonb,jsonb,text) from public, anon, authenticated;
grant execute on function public.create_community_group_with_policy(uuid,uuid,text,jsonb,jsonb,text) to authenticated;

-- Manager role carries no group_id; they remain outside all group capacity counts.
drop policy if exists community_group_types_owner_select on public.community_group_types;
create policy community_group_types_owner_select on public.community_group_types for select to authenticated
  using (private.is_community_manager(community_id));
drop policy if exists community_group_types_owner_insert on public.community_group_types;
create policy community_group_types_owner_insert on public.community_group_types for insert to authenticated
  with check (private.is_community_manager(community_id));
drop policy if exists community_group_types_owner_update on public.community_group_types;
create policy community_group_types_owner_update on public.community_group_types for update to authenticated
  using (private.is_community_manager(community_id)) with check (private.is_community_manager(community_id));
drop policy if exists community_group_types_owner_delete on public.community_group_types;
create policy community_group_types_owner_delete on public.community_group_types for delete to authenticated
  using (private.is_community_manager(community_id));

drop policy if exists community_membership_requests_owner_select on public.community_membership_requests;
create policy community_membership_requests_owner_select on public.community_membership_requests for select to authenticated
  using (private.is_community_manager(community_id));

drop policy if exists community_questions_owner_select on public.community_questions;
create policy community_questions_owner_select on public.community_questions for select to authenticated
  using (private.is_community_manager(community_id));
drop policy if exists community_questions_owner_insert on public.community_questions;
create policy community_questions_owner_insert on public.community_questions for insert to authenticated
  with check (private.is_community_manager(community_id) and
    (group_type_id is null or exists (select 1 from public.community_group_types gt where gt.id = group_type_id and gt.community_id = community_id)));
drop policy if exists community_questions_owner_update on public.community_questions;
create policy community_questions_owner_update on public.community_questions for update to authenticated
  using (private.is_community_manager(community_id)) with check (private.is_community_manager(community_id) and
    (group_type_id is null or exists (select 1 from public.community_group_types gt where gt.id = group_type_id and gt.community_id = community_id)));
drop policy if exists community_questions_owner_delete on public.community_questions;
create policy community_questions_owner_delete on public.community_questions for delete to authenticated
  using (private.is_community_manager(community_id));

-- Group data operations are allowed to the group's community managers.
create or replace function private.is_group_board_member(p_group_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.community_groups g where g.id = p_group_id and private.is_community_manager(g.community_id))
    or exists (select 1 from public.community_members m where m.group_id = p_group_id and m.user_id = (select auth.uid()));
$$;
create or replace function private.is_group_board_leader(p_group_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.community_groups g where g.id = p_group_id and private.is_community_manager(g.community_id))
    or exists (select 1 from public.community_groups g join public.community_members m on m.id = g.leader_member_id
      where g.id = p_group_id and m.user_id = (select auth.uid()));
$$;

create or replace function private.is_community_group_manager(p_group_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.community_groups g where g.id = p_group_id and private.is_community_manager(g.community_id));
$$;
revoke all on function private.is_community_group_manager(uuid) from public, anon, authenticated;
grant execute on function private.is_community_group_manager(uuid) to authenticated;

create or replace function private.is_group_board_actor(p_group_id uuid, p_member_id uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (select 1 from public.community_members m where m.id=p_member_id and m.user_id=(select auth.uid()))
    and private.is_group_board_member(p_group_id);
$$;
revoke all on function private.is_group_board_actor(uuid, uuid) from public, anon, authenticated;
grant execute on function private.is_group_board_actor(uuid, uuid) to authenticated;

create or replace function public.get_my_group_invite_token(p_group_id uuid)
returns text language sql stable security definer set search_path = '' as $$
  select g.invite_token from public.community_groups g
  where g.id=p_group_id and g.join_policy='invite'
    and (private.is_community_manager(g.community_id) or exists (
      select 1 from public.community_members m where m.id=g.leader_member_id and m.user_id=(select auth.uid())
    ));
$$;
revoke all on function public.get_my_group_invite_token(uuid) from public, anon, authenticated;
grant execute on function public.get_my_group_invite_token(uuid) to authenticated;

drop policy if exists community_group_join_requests_member_select on public.community_group_join_requests;
create policy community_group_join_requests_member_select on public.community_group_join_requests for select to authenticated
  using (exists (select 1 from public.community_groups g where g.id=group_id and private.is_community_manager(g.community_id))
    or exists (select 1 from public.community_members m where m.group_id=community_group_join_requests.group_id and m.user_id=(select auth.uid())));

drop policy if exists group_board_comments_delete on public.community_group_board_comments;
create policy group_board_comments_delete on public.community_group_board_comments for delete to authenticated
  using (private.is_group_board_member(group_id) and (private.is_group_board_actor(group_id, author_member_id) or private.is_community_group_manager((select g.id from public.community_groups g where g.id=group_id))));

-- Board reads and writes count as group access, without assigning the manager to the group.
drop policy if exists community_group_questions_member_select on public.community_group_questions;
create policy community_group_questions_member_select on public.community_group_questions for select to authenticated
  using (exists (select 1 from public.community_groups g where g.id=group_id and private.is_community_manager(g.community_id))
    or exists (select 1 from public.community_members m where m.group_id=community_group_questions.group_id and m.user_id=(select auth.uid())));
drop policy if exists community_group_answers_member_select on public.community_group_answers;
create policy community_group_answers_member_select on public.community_group_answers for select to authenticated
  using (exists (select 1 from public.community_groups g where g.id=group_id and private.is_community_manager(g.community_id))
    or exists (select 1 from public.community_members m where m.group_id=community_group_answers.group_id and m.user_id=(select auth.uid())));

create or replace function public.update_community_group_access(p_community_id uuid, p_group_id uuid, p_join_policy text, p_is_open boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_group public.community_groups%rowtype;
  v_max_members integer;
  v_member_count integer;
begin
  if (select auth.uid()) is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_join_policy not in ('open','approval','invite') then raise exception 'invalid join policy' using errcode = '22023'; end if;
  select g.* into v_group from public.community_groups g where g.id=p_group_id and g.community_id=p_community_id for update;
  if not found then raise exception 'group not found' using errcode = 'P0002'; end if;
  if not private.is_community_manager(p_community_id) and not exists (
    select 1 from public.community_members m where m.id=v_group.leader_member_id and m.user_id=(select auth.uid())
  ) then raise exception 'not allowed to edit group access' using errcode = '42501'; end if;
  select gt.max_members into v_max_members from public.community_group_types gt where gt.id=v_group.group_type_id;
  select count(*) into v_member_count from public.community_members m where m.group_id=v_group.id;
  if p_is_open and v_member_count >= v_max_members then raise exception 'group is at capacity' using errcode = '23514'; end if;
  update public.community_groups set join_policy=p_join_policy, is_open=p_is_open where id=v_group.id;
  return jsonb_build_object('id',v_group.id,'joinPolicy',p_join_policy,'isOpen',p_is_open);
end;
$$;
revoke all on function public.update_community_group_access(uuid,uuid,text,boolean) from public, anon, authenticated;
grant execute on function public.update_community_group_access(uuid,uuid,text,boolean) to authenticated;

create or replace function public.remove_community_member(p_community_id uuid, p_member_id uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare
  v_manager_id uuid := (select auth.uid());
  v_owner_id uuid;
  v_member public.community_members%rowtype;
  v_successor_id uuid;
  v_removed_group_id uuid;
  v_group_deleted boolean := false;
begin
  if v_manager_id is null or not private.is_community_manager(p_community_id) then raise exception 'manager role required' using errcode='42501'; end if;
  select c.owner_id into v_owner_id from public.communities c where c.id=p_community_id for update;
  if not found then raise exception 'community not found' using errcode='P0002'; end if;
  select m.* into v_member from public.community_members m where m.id=p_member_id and m.community_id=p_community_id for update;
  if not found then raise exception 'member not found' using errcode='P0002'; end if;
  if v_member.role='owner' or v_member.user_id=v_owner_id then raise exception 'the community owner cannot be removed' using errcode='42501'; end if;
  v_removed_group_id := v_member.group_id;
  if v_removed_group_id is not null and exists (select 1 from public.community_groups g where g.id=v_removed_group_id and g.leader_member_id=v_member.id) then
    perform 1 from public.community_groups g where g.id=v_removed_group_id for update;
    select m.id into v_successor_id from public.community_members m where m.community_id=p_community_id and m.group_id=v_removed_group_id and m.id<>v_member.id order by m.created_at,m.id limit 1 for update;
    if v_successor_id is null then delete from public.community_groups where id=v_removed_group_id; v_group_deleted:=true;
    else
      update public.community_groups set leader_member_id=v_successor_id where id=v_removed_group_id;
      update public.community_group_questions set created_by_member_id=v_successor_id where group_id=v_removed_group_id and created_by_member_id=v_member.id;
    end if;
  end if;
  delete from public.community_membership_requests where community_id=p_community_id and user_id=v_member.user_id;
  delete from public.community_members where id=v_member.id;
  return jsonb_build_object('removedMemberId',v_member.id,'removedFromGroupId',v_removed_group_id,'successorMemberId',v_successor_id,'groupDeleted',v_group_deleted);
end;
$$;
revoke all on function public.remove_community_member(uuid, uuid) from public, anon, authenticated;
grant execute on function public.remove_community_member(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

create or replace function public.manage_community_group_types(
  p_community_id uuid,
  p_group_types jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_community_owner uuid;
  v_type public.community_group_types%rowtype;
  v_type_id uuid;
  v_question_id uuid;
  v_old_questions jsonb;
  v_question jsonb;
  v_item jsonb;
  v_existing public.community_questions%rowtype;
  v_label text;
  v_answer_type text;
  v_options jsonb;
  v_order smallint;
  v_group_count integer;
  v_has_old boolean;
  v_referenced boolean;
  v_changed boolean;
  v_result jsonb;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_community_id is null or jsonb_typeof(p_group_types) <> 'array'
     or jsonb_array_length(p_group_types) not between 1 and 8 then
    raise exception 'provide between one and eight group types' using errcode = '22023';
  end if;

  select c.owner_id into v_community_owner
  from public.communities c
  where c.id = p_community_id
  for update;
  if not found or not private.is_community_manager(p_community_id) then
    raise exception 'only a community manager can manage group types' using errcode = '42501';
  end if;

  if (select count(*) from jsonb_array_elements(p_group_types) e
      where nullif(e.value->>'id', '') is not null)
     <> (select count(distinct e.value->>'id') from jsonb_array_elements(p_group_types) e
         where nullif(e.value->>'id', '') is not null) then
    raise exception 'a group type is listed more than once' using errcode = '22023';
  end if;

  perform 1 from public.community_group_types gt
  where gt.community_id = p_community_id
  order by gt.sort_order
  for update;

  -- A type may be removed only before anyone has created a group with it.
  for v_type in
    select gt.* from public.community_group_types gt
    where gt.community_id = p_community_id
      and not exists (
        select 1 from jsonb_array_elements(p_group_types) e
        where e.value->>'id' = gt.id::text
      )
    for update
  loop
    if exists (select 1 from public.community_groups g where g.group_type_id = v_type.id) then
      raise exception 'a group type with existing groups cannot be removed' using errcode = '23503';
    end if;
    delete from public.community_group_types where id = v_type.id;
  end loop;

  -- Initial and supported later ordering uses slots 0–7. Move existing rows
  -- into a vacant range first so changing the order cannot hit the unique key.
  if exists (
    select 1 from public.community_group_types gt
    where gt.community_id = p_community_id and gt.sort_order > 7
  ) then
    raise exception 'group type order is outside the supported range; contact support' using errcode = '22023';
  end if;
  update public.community_group_types gt
  set sort_order = gt.sort_order + 8
  where gt.community_id = p_community_id;

  for v_item, v_order in
    select e.value, (e.ordinality - 1)::smallint
    from jsonb_array_elements(p_group_types) with ordinality e(value, ordinality)
    order by e.ordinality
  loop
    if jsonb_typeof(v_item) <> 'object' then
      raise exception 'group type must be an object' using errcode = '22023';
    end if;
    if nullif(btrim(v_item->>'name'), '') is null or char_length(btrim(v_item->>'name')) > 40
       or coalesce((v_item->>'min')::integer, 0) not between 1 and 100
       or coalesce((v_item->>'max')::integer, 0) not between 1 and 100
       or coalesce((v_item->>'valid')::integer, 0) not between 1 and 100
       or (v_item->>'min')::integer > (v_item->>'valid')::integer
       or (v_item->>'valid')::integer > (v_item->>'max')::integer
       or coalesce((v_item->>'extraQuestionLimit')::integer, 0) not between 0 and 10
       or coalesce(v_item->>'naming', 'optional') not in ('optional', 'numbered')
       or coalesce(v_item->>'icon', '✳') not in ('✳', '◈', '⌘', '⌂', '⚡', '◎')
       or coalesce(v_item->>'color', '#b8d8bd') !~ '^#[0-9A-Fa-f]{6}$'
       or (nullif(v_item->>'bannerPath', '') is not null and
           nullif(v_item->>'bannerPath', '') !~ ('^' || v_user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}[.]webp$'))
       or jsonb_typeof(coalesce(v_item->'questions', '[]'::jsonb)) <> 'array'
       or jsonb_array_length(coalesce(v_item->'questions', '[]'::jsonb)) > 50 then
      raise exception 'check the group type name, limits, appearance, and question count' using errcode = '22023';
    end if;

    v_type_id := nullif(v_item->>'id', '')::uuid;
    if v_type_id is null then
      insert into public.community_group_types (
        community_id, name, min_members, max_members, valid_from, naming_mode,
        creator_extra_question_limit, icon, color, banner_path, sort_order
      ) values (
        p_community_id, btrim(v_item->>'name'), (v_item->>'min')::smallint,
        (v_item->>'max')::smallint, (v_item->>'valid')::smallint,
        coalesce(v_item->>'naming', 'optional'),
        coalesce((v_item->>'extraQuestionLimit')::smallint, 0),
        coalesce(v_item->>'icon', '✳'), coalesce(v_item->>'color', '#b8d8bd'),
        nullif(v_item->>'bannerPath', ''), v_order
      ) returning id into v_type_id;
    else
      select gt.* into v_type from public.community_group_types gt
      where gt.id = v_type_id and gt.community_id = p_community_id
      for update;
      if not found then
        raise exception 'group type does not belong to this community' using errcode = '22023';
      end if;
      perform 1 from public.community_groups g
      where g.group_type_id = v_type_id
      order by g.id
      for update;
      select count(*) into v_group_count
      from public.community_groups g
      where g.group_type_id = v_type_id
        and (select count(*) from public.community_members m where m.group_id = g.id) > (v_item->>'max')::integer;
      if v_group_count > 0 then
        raise exception 'maximum size cannot be lower than an existing group membership' using errcode = '23514';
      end if;
      update public.community_group_types gt set
        name = btrim(v_item->>'name'), min_members = (v_item->>'min')::smallint,
        max_members = (v_item->>'max')::smallint, valid_from = (v_item->>'valid')::smallint,
        naming_mode = coalesce(v_item->>'naming', 'optional'),
        creator_extra_question_limit = coalesce((v_item->>'extraQuestionLimit')::smallint, 0),
        icon = coalesce(v_item->>'icon', '✳'), color = coalesce(v_item->>'color', '#b8d8bd'),
        banner_path = nullif(v_item->>'bannerPath', ''), sort_order = v_order
      where gt.id = v_type_id;
    end if;

    v_question := coalesce(v_item->'questions', '[]'::jsonb);
    if (select count(*) from jsonb_array_elements(v_question) e
        where nullif(e.value->>'id', '') is not null)
       <> (select count(distinct e.value->>'id') from jsonb_array_elements(v_question) e
           where nullif(e.value->>'id', '') is not null) then
      raise exception 'a question is listed more than once' using errcode = '22023';
    end if;

    select coalesce(jsonb_agg(to_jsonb(q)), '[]'::jsonb) into v_old_questions
    from public.community_questions q
    where q.group_type_id = v_type_id and q.audience = 'shared' and q.is_active;
    update public.community_questions q
    set is_active = false, archived_at = now()
    where q.group_type_id = v_type_id and q.audience = 'shared' and q.is_active;

    for v_item, v_order in
      select e.value, (e.ordinality - 1)::smallint
      from jsonb_array_elements(v_question) with ordinality e(value, ordinality)
      order by e.ordinality
    loop
      v_label := btrim(coalesce(v_item->>'label', ''));
      v_answer_type := v_item->>'answerType';
      if jsonb_typeof(v_item) <> 'object' or char_length(v_label) not between 1 and 160
         or v_answer_type not in ('short_text', 'single_choice', 'multi_choice', 'scale') then
        raise exception 'check each question and answer type' using errcode = '22023';
      end if;
      v_options := coalesce(v_item->'options', '[]'::jsonb);
      if jsonb_typeof(v_options) <> 'array' then
        raise exception 'question options must be a list' using errcode = '22023';
      end if;
      if v_answer_type in ('single_choice', 'multi_choice') then
        if jsonb_array_length(v_options) not between 2 and 20
           or exists (select 1 from jsonb_array_elements(v_options) o(value)
                      where jsonb_typeof(o.value) <> 'string'
                         or char_length(btrim(o.value #>> '{}')) not between 1 and 80)
           or (select count(*) from jsonb_array_elements(v_options)) <>
              (select count(distinct btrim(o.value #>> '{}')) from jsonb_array_elements(v_options) o(value)) then
          raise exception 'choice questions need two to twenty unique options (up to 80 characters)' using errcode = '22023';
        end if;
        select jsonb_agg(to_jsonb(btrim(o.value #>> '{}')) order by o.ordinality)
        into v_options
        from jsonb_array_elements(v_options) with ordinality o(value, ordinality);
      else
        v_options := '[]'::jsonb;
      end if;

      v_question_id := nullif(v_item->>'id', '')::uuid;
      v_has_old := false;
      if v_question_id is not null then
        select exists (select 1 from jsonb_array_elements(v_old_questions) old(value)
                       where old.value->>'id' = v_question_id::text) into v_has_old;
        if not v_has_old then
          raise exception 'question does not belong to this active form' using errcode = '22023';
        end if;
        select q.* into v_existing from public.community_questions q where q.id = v_question_id;
        v_changed := v_existing.label is distinct from v_label
          or v_existing.answer_type is distinct from v_answer_type
          or v_existing.options is distinct from v_options
          or v_existing.is_required is distinct from coalesce((v_item->>'required')::boolean, false);
        select exists (select 1 from public.community_group_answers a where a.question_id = v_question_id)
          or exists (
            select 1 from public.community_group_join_requests r
            cross join lateral jsonb_array_elements(r.answers) answer(value)
            where answer.value->>'questionId' = v_question_id::text
          ) into v_referenced;
        if v_changed and v_referenced then
          insert into public.community_questions (
            community_id, group_type_id, audience, label, answer_type, options,
            is_required, sort_order, is_active, archived_at
          ) values (
            p_community_id, v_type_id, 'shared', v_label, v_answer_type, v_options,
            coalesce((v_item->>'required')::boolean, false), v_order, true, null
          );
        else
          update public.community_questions q set
            label = v_label, answer_type = v_answer_type, options = v_options,
            is_required = coalesce((v_item->>'required')::boolean, false),
            sort_order = v_order, is_active = true, archived_at = null
          where q.id = v_question_id;
        end if;
      else
        insert into public.community_questions (
          community_id, group_type_id, audience, label, answer_type, options,
          is_required, sort_order, is_active
        ) values (
          p_community_id, v_type_id, 'shared', v_label, v_answer_type, v_options,
          coalesce((v_item->>'required')::boolean, false), v_order, true
        );
      end if;
    end loop;
  end loop;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', gt.id, 'name', gt.name, 'min', gt.min_members, 'max', gt.max_members,
    'valid', gt.valid_from, 'sortOrder', gt.sort_order
  ) order by gt.sort_order), '[]'::jsonb)
  into v_result
  from public.community_group_types gt
  where gt.community_id = p_community_id;
  return jsonb_build_object('groupTypes', v_result);
end;
$$;

create or replace function public.review_community_membership_request(p_request_id uuid, p_decision text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_request public.community_membership_requests%rowtype;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_decision not in ('approved','rejected') then raise exception 'invalid decision' using errcode = '22023'; end if;
  select r.* into v_request from public.community_membership_requests r where r.id = p_request_id for update;
  if not found or v_request.status <> 'pending' then raise exception 'request is no longer pending' using errcode = '22023'; end if;
  if not private.is_community_manager(v_request.community_id) then
    raise exception 'only a community manager can review this request' using errcode = '42501';
  end if;
  if p_decision = 'approved' then
    insert into public.community_members (community_id,user_id,role,display_name,age_range,note)
    values (v_request.community_id,v_request.user_id,'member',v_request.display_name,v_request.age_range,v_request.note)
    on conflict (community_id,user_id) do nothing;
  end if;
  update public.community_membership_requests set status = p_decision, reviewed_at = now() where id = p_request_id;
  return jsonb_build_object('id',p_request_id,'status',p_decision);
end;
$$;

create or replace function public.review_community_group_join_request(p_request_id uuid, p_decision text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_request public.community_group_join_requests%rowtype;
  v_group public.community_groups%rowtype;
  v_type public.community_group_types%rowtype;
  v_member public.community_members%rowtype;
  v_member_count integer;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_decision not in ('approved', 'rejected') then
    raise exception 'decision must be approved or rejected' using errcode = '22023';
  end if;

  select r.* into v_request from public.community_group_join_requests r
  where r.id = p_request_id for update;
  if not found or v_request.status <> 'pending' then
    raise exception 'this request is no longer pending' using errcode = '22023';
  end if;
  select g.* into v_group from public.community_groups g
  where g.id = v_request.group_id for update;
  if not found then
    raise exception 'group not found' using errcode = '22023';
  end if;
  if not private.is_community_manager(v_group.community_id) and not exists (
    select 1 from public.community_members leader
    where leader.id = v_group.leader_member_id and leader.user_id = v_user_id
  ) then
    raise exception 'only a group leader or community manager can review requests' using errcode = '42501';
  end if;

  if p_decision = 'approved' then
    select gt.* into v_type from public.community_group_types gt where gt.id = v_group.group_type_id;
    select count(*) into v_member_count from public.community_members m
    where m.group_id = v_group.id;
    if not v_group.is_open or v_member_count >= v_type.max_members then
      raise exception 'this group has reached capacity' using errcode = '23514';
    end if;
    select m.* into v_member from public.community_members m where m.id = v_request.member_id for update;
    if not found or v_member.group_id is not null then
      raise exception 'this person already belongs to a group' using errcode = '23505';
    end if;
    update public.community_members set group_id = v_group.id where id = v_member.id;
    update public.community_group_join_requests set status = 'rejected', reviewed_at = now()
    where member_id = v_member.id and status = 'pending' and id <> v_request.id;
  end if;

  update public.community_group_join_requests set status = p_decision, reviewed_at = now()
  where id = v_request.id;
  return jsonb_build_object('id', v_request.id, 'status', p_decision);
end;
$$;


create or replace function public.rotate_community_group_invitation(p_community_id uuid, p_group_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_token text;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  update public.community_groups as g
  set invite_token = replace(gen_random_uuid()::text, '-', '')
  where g.id = p_group_id
    and g.community_id = p_community_id
    and g.join_policy = 'invite'
    and (
      private.is_community_manager(g.community_id)
      or exists (select 1 from public.community_members as m where m.id = g.leader_member_id and m.user_id = v_user_id)
      or exists (select 1 from public.communities as c where c.id = g.community_id and c.owner_id = v_user_id)
    )
  returning g.invite_token into v_token;

  if v_token is null then
    raise exception 'group not found or invitation management is not allowed' using errcode = '42501';
  end if;

  return v_token;
end;
$$;

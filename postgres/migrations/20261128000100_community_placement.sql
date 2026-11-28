create function private.community_placement_members(p_community_id uuid)
returns table (id uuid, display_name text, created_at timestamptz)
language sql stable
set search_path = ''
as $$
  select m.id, m.display_name, m.created_at
  from public.community_members m
  where m.community_id = p_community_id
    and m.group_id is null
    and m.age_range in ('18_24', '25_34', '35_44', '45_54', '55_plus')
    and not exists (select 1 from public.community_groups g
                    where g.community_id = p_community_id and g.leader_member_id = m.id)
    and not exists (select 1 from public.community_group_join_requests r
                    where r.member_id = m.id and r.status = 'pending')
    and not exists (select 1 from public.community_group_invitations i
                    where i.member_id = m.id and i.status = 'pending')
$$;

revoke all on function private.community_placement_members(uuid) from public;

create function public.get_community_placement_options(p_community_id uuid)
returns jsonb
language plpgsql stable security definer
set search_path = ''
as $$
declare
  v_members jsonb;
  v_groups jsonb;
  v_types jsonb;
begin
  if (select auth.uid()) is null or private.is_community_manager(p_community_id) is not true then
    raise exception 'community manager required' using errcode = '42501';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object('id', m.id, 'name', m.display_name)
                           order by m.created_at, m.id), '[]'::jsonb)
  into v_members from private.community_placement_members(p_community_id) m;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', g.id, 'name', coalesce(nullif(g.name, ''), gt.name || ' ' || g.group_number),
    'seats', gt.max_members - occupancy.member_count
  ) order by g.group_number), '[]'::jsonb)
  into v_groups
  from public.community_groups g
  join public.community_group_types gt on gt.id = g.group_type_id and gt.community_id = g.community_id
  cross join lateral (
    select count(*) as member_count from public.community_members m where m.group_id = g.id
  ) occupancy
  where g.community_id = p_community_id and g.is_open and g.join_policy = 'open'
    and occupancy.member_count < gt.max_members
    and not (private.workspace_questions(p_community_id, gt.id, g.id) @> '[{"is_required":true}]'::jsonb);

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', gt.id, 'name', gt.name, 'requiresName', gt.naming_mode <> 'numbered',
    'min', greatest(gt.min_members, gt.valid_from), 'max', gt.max_members
  ) order by gt.sort_order, gt.id), '[]'::jsonb)
  into v_types
  from public.community_group_types gt
  where gt.community_id = p_community_id
    and greatest(gt.min_members, gt.valid_from) <= gt.max_members
    and not (private.workspace_questions(p_community_id, gt.id, null) @> '[{"is_required":true}]'::jsonb);

  return jsonb_build_object('members', v_members, 'groups', v_groups, 'types', v_types);
end;
$$;

create function public.apply_community_placement(p_community_id uuid, p_existing jsonb, p_new jsonb)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
declare
  v_member_ids uuid[];
  v_existing_ids uuid[];
  v_type_ids uuid[];
  v_target record;
  v_type public.community_group_types%rowtype;
  v_count integer;
  v_group_id uuid;
  v_name text;
  v_created uuid[] := array[]::uuid[];
begin
  if (select auth.uid()) is null or private.is_community_manager(p_community_id) is not true then
    raise exception 'community manager required' using errcode = '42501';
  end if;
  if jsonb_typeof(p_existing) is distinct from 'array' or jsonb_typeof(p_new) is distinct from 'array' then
    raise exception 'placement targets must be lists' using errcode = '22023';
  end if;

  select array_agg(target."groupId") into v_existing_ids
  from jsonb_to_recordset(p_existing) as target("groupId" uuid);
  if cardinality(v_existing_ids) <> (select count(distinct id) from unnest(v_existing_ids) as targets(id)) then
    raise exception 'choose each existing group only once' using errcode = '22023';
  end if;

  with targets as (
    select "memberIds" from jsonb_to_recordset(p_existing) as target("memberIds" uuid[])
    union all
    select "memberIds" from jsonb_to_recordset(p_new) as target("memberIds" uuid[])
  )
  select array_agg(member.id), count(*) filter (where coalesce(cardinality(targets."memberIds"), 0) = 0)
  into v_member_ids, v_count
  from targets left join lateral unnest(targets."memberIds") as member(id) on true;
  if v_count > 0 or coalesce(cardinality(v_member_ids), 0) = 0
    or cardinality(v_member_ids) <> (select count(distinct id) from unnest(v_member_ids) as members(id)) then
    raise exception 'choose each member once and leave no targets empty' using errcode = '22023';
  end if;

  -- Match the group → member lock order used by admission and keep competing writes retryable.
  perform g.id from public.community_groups g
  where g.community_id = p_community_id and g.id = any(v_existing_ids)
  order by g.id for update nowait;
  get diagnostics v_count = row_count;
  if v_count <> coalesce(cardinality(v_existing_ids), 0) then
    raise exception 'an existing group changed' using errcode = '23514';
  end if;

  perform m.id from public.community_members m
  where m.community_id = p_community_id and m.id = any(v_member_ids)
  order by m.id for update nowait;
  if (select count(*) from private.community_placement_members(p_community_id) m where m.id = any(v_member_ids))
    <> cardinality(v_member_ids) then
    raise exception 'a member is no longer eligible' using errcode = '23514';
  end if;

  select array_agg(distinct types.id) into v_type_ids
  from (
    select g.group_type_id as id from public.community_groups g where g.id = any(v_existing_ids)
    union all
    select "groupTypeId" from jsonb_to_recordset(p_new) as target("groupTypeId" uuid)
  ) types;
  perform gt.id from public.community_group_types gt
  where gt.community_id = p_community_id and gt.id = any(v_type_ids)
  order by gt.id for update nowait;
  get diagnostics v_count = row_count;
  if v_count <> cardinality(v_type_ids) then
    raise exception 'a group type changed' using errcode = '23514';
  end if;

  for v_target in
    select g.id, g.is_open, g.join_policy, g.group_type_id, gt.max_members, target."memberIds" as member_ids
    from jsonb_to_recordset(p_existing) as target("groupId" uuid, "memberIds" uuid[])
    join public.community_groups g on g.id = target."groupId" and g.community_id = p_community_id
    join public.community_group_types gt on gt.id = g.group_type_id and gt.community_id = g.community_id
  loop
    select count(*) into v_count from public.community_members m where m.group_id = v_target.id;
    v_count := v_count + cardinality(v_target.member_ids);
    if not v_target.is_open or v_target.join_policy <> 'open' or v_count > v_target.max_members
      or private.workspace_questions(p_community_id, v_target.group_type_id, v_target.id) @> '[{"is_required":true}]'::jsonb then
      raise exception 'a group no longer meets the placement rules' using errcode = '23514';
    end if;

    update public.community_members set group_id = v_target.id where id = any(v_target.member_ids);
    if v_count = v_target.max_members then
      update public.community_groups set is_open = false where id = v_target.id;
    end if;
  end loop;

  for v_target in
    select "groupTypeId", name, "memberIds" as member_ids, "leaderId"
    from jsonb_to_recordset(p_new) as target("groupTypeId" uuid, name text, "memberIds" uuid[], "leaderId" uuid)
  loop
    select gt.* into v_type from public.community_group_types gt
    where gt.id = v_target."groupTypeId" and gt.community_id = p_community_id;
    v_count := cardinality(v_target.member_ids);
    if not found or v_count not between greatest(v_type.min_members, v_type.valid_from) and v_type.max_members
      or private.workspace_questions(p_community_id, v_type.id, null) @> '[{"is_required":true}]'::jsonb then
      raise exception 'a new group type no longer meets the placement rules' using errcode = '23514';
    end if;

    v_name := case when v_type.naming_mode <> 'numbered' then nullif(btrim(v_target.name), '') end;
    if (v_type.naming_mode <> 'numbered' and (v_name is null or char_length(v_name) > 60))
      or (v_target."leaderId" = any(v_target.member_ids)) is not true then
      raise exception 'choose a valid name and a leader from the group' using errcode = '22023';
    end if;

    insert into public.community_groups (community_id, group_type_id, leader_member_id, name, join_policy, is_open)
    values (p_community_id, v_type.id, v_target."leaderId", v_name, 'open', v_count < v_type.max_members)
    returning id into v_group_id;
    update public.community_members set group_id = v_group_id where id = any(v_target.member_ids);
    v_created := array_append(v_created, v_group_id);
  end loop;

  return jsonb_build_object('memberCount', cardinality(v_member_ids), 'newGroupIds', v_created);
end;
$$;

revoke all on function public.get_community_placement_options(uuid) from public;
revoke all on function public.apply_community_placement(uuid, jsonb, jsonb) from public;
grant execute on function public.get_community_placement_options(uuid) to authenticated;
grant execute on function public.apply_community_placement(uuid, jsonb, jsonb) to authenticated;

notify pgrst, 'reload schema';

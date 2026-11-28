-- Keep previous question identities intact when an owner changes a form.
alter table public.community_questions
  add column is_active boolean not null default true,
  add column archived_at timestamptz;

alter table public.community_questions
  drop constraint community_questions_community_id_group_type_id_audience_sor_key;

create unique index community_questions_active_order_uq
  on public.community_questions (community_id, group_type_id, audience, sort_order)
  where is_active;

-- Owners must use the validated RPC for edits/deletes; setup still needs INSERT.
revoke update, delete on public.community_group_types from authenticated;
revoke update, delete on public.community_questions from authenticated;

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

revoke all on function public.manage_community_group_types(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.manage_community_group_types(uuid, jsonb) to authenticated;

-- Forms and their anonymous previews expose only the current question version.
do $$
declare
  v_routine record;
  v_definition text;
  v_rewritten text;
begin
  for v_routine in
    select p.oid, p.proname
    from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public' and p.proname in (
      'create_community_group', 'request_community_group_join',
      'accept_community_group_invite', 'get_group_invitation'
    )
  loop
    v_definition := pg_get_functiondef(v_routine.oid);
    v_rewritten := regexp_replace(
      v_definition,
      '([a-zA-Z_][a-zA-Z_0-9]*)[.]audience[[:space:]]*=[[:space:]]*''shared''',
      E'\\1.audience = ''shared'' AND \\1.is_active',
      'g'
    );
    if v_rewritten = v_definition then
      raise exception 'could not add the active-question filter to %', v_routine.proname;
    end if;
    execute v_rewritten;
  end loop;
end;
$$;

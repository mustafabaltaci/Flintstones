alter table public.community_questions
  drop constraint community_questions_answer_type_check,
  add constraint community_questions_answer_type_check check (answer_type in ('short_text', 'long_text', 'single_choice', 'multi_choice', 'dropdown', 'scale', 'number', 'date', 'time')),
  drop constraint community_questions_audience_check,
  drop constraint community_question_audience_type,
  add constraint community_question_audience_type check (
    (audience = 'shared' and group_type_id is not null)
    or (audience = 'profile' and group_type_id is null)
  );

alter table public.community_group_questions
  drop constraint community_group_questions_answer_type_check,
  add constraint community_group_questions_answer_type_check check (answer_type in ('short_text', 'long_text', 'single_choice', 'multi_choice', 'dropdown', 'scale', 'number', 'date', 'time'));

drop index public.community_questions_profile_order_uq;
create unique index community_questions_profile_order_uq
  on public.community_questions (community_id, sort_order)
  where audience = 'profile' and is_active;

-- Standard group types previously had no way to configure a group-specific form.
update public.community_group_types gt set creator_extra_question_limit = 10
from public.communities c
where c.id = gt.community_id and c.setup_mode = 'standard' and gt.creator_extra_question_limit = 0;

create function private.validate_question_definition(p_label text, p_type text, p_options jsonb)
returns void
language plpgsql
immutable
set search_path = ''
as $$
begin
  if p_label is null or char_length(btrim(p_label)) not between 1 and 160
     or p_type is null or p_type not in ('short_text', 'long_text', 'single_choice', 'multi_choice', 'dropdown', 'scale', 'number', 'date', 'time')
     or jsonb_typeof(p_options) is distinct from 'array' then
    raise exception 'invalid question definition' using errcode = '22023';
  end if;
  if p_type in ('single_choice', 'multi_choice', 'dropdown') then
    if jsonb_array_length(p_options) not between 2 and 20
       or exists (
         select 1 from jsonb_array_elements(p_options) option(value)
         where jsonb_typeof(option.value) <> 'string'
           or char_length(btrim(option.value #>> '{}')) not between 1 and 80
           or btrim(option.value #>> '{}') <> (option.value #>> '{}')
       )
       or (select count(distinct option.value) from jsonb_array_elements(p_options) option(value)) <> jsonb_array_length(p_options) then
      raise exception 'choice questions need 2–20 distinct choices' using errcode = '22023';
    end if;
  elsif jsonb_array_length(p_options) <> 0 then
    raise exception 'this question type does not accept choices' using errcode = '22023';
  end if;
end;
$$;

create function private.workspace_questions(p_community_id uuid, p_group_type_id uuid, p_group_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
    'id', q.id, 'label', q.label, 'answer_type', q.answer_type, 'options', q.options,
    'is_required', q.is_required, 'sort_order', q.sort_order
  ) order by q.form_order, q.sort_order), '[]'::jsonb)
  from (
    select cq.id, cq.label, cq.answer_type, cq.options, cq.is_required, cq.sort_order, 0 as form_order
    from public.community_questions cq
    where cq.community_id = p_community_id
      and cq.group_type_id is not distinct from p_group_type_id and cq.is_active
    union all
    select gq.id, gq.label, gq.answer_type, gq.options, gq.is_required, gq.sort_order, 1
    from public.community_group_questions gq
    where gq.group_id = p_group_id
  ) q;
$$;

create function private.valid_question_answer(p_type text, p_value jsonb, p_options jsonb)
returns boolean
language plpgsql
immutable
set search_path = ''
as $$
declare
  v_text text := p_value #>> '{}';
  v_kind text := jsonb_typeof(p_value);
begin
  case p_type
    when 'short_text', 'long_text' then
      return v_kind = 'string' and char_length(btrim(v_text)) between 1 and
        case when p_type = 'short_text' then 300 else 2000 end;
    when 'single_choice', 'dropdown' then
      return v_kind = 'string' and p_options ? v_text;
    when 'multi_choice' then
      if v_kind <> 'array' then return false; end if;
      return jsonb_array_length(p_value) between 1 and 20
        and not exists (
          select 1 from jsonb_array_elements(p_value) item(value)
          where jsonb_typeof(item.value) <> 'string' or not (p_options ? (item.value #>> '{}'))
        )
        and (select count(distinct item.value) from jsonb_array_elements(p_value) item(value)) = jsonb_array_length(p_value);
    when 'scale' then
      if v_kind <> 'number' then return false; end if;
      return v_text::numeric in (1, 2, 3, 4, 5);
    when 'number' then
      return v_kind = 'number';
    when 'date' then
      if v_kind <> 'string' or v_text !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' then return false; end if;
      return to_char(v_text::date, 'YYYY-MM-DD') = v_text;
    when 'time' then
      return v_kind = 'string' and v_text ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$';
    else
      return false;
  end case;
exception when datetime_field_overflow or invalid_datetime_format then
  return false;
end;
$$;

create function private.validate_workspace_answers(p_questions jsonb, p_answers jsonb)
returns void
language plpgsql
set search_path = ''
as $$
declare
  entry jsonb;
  question jsonb;
  answer_by_id jsonb := '{}'::jsonb;
  answer_id text;
begin
  if jsonb_typeof(p_answers) is distinct from 'array' then
    raise exception 'answers must be a list' using errcode = '22023';
  end if;
  if jsonb_array_length(p_answers) > 60 then
    raise exception 'too many answers' using errcode = '22023';
  end if;

  for entry in select item.value from jsonb_array_elements(p_answers) item(value) loop
    answer_id := entry->>'questionId';
    if jsonb_typeof(entry) <> 'object' or answer_id is null
       or entry->'value' is null or answer_by_id ? answer_id then
      raise exception 'invalid or duplicate answer' using errcode = '22023';
    end if;
    answer_by_id := answer_by_id || jsonb_build_object(answer_id, entry->'value');
  end loop;

  for question in select item.value from jsonb_array_elements(p_questions) item(value) loop
    answer_id := question->>'id';
    if not (answer_by_id ? answer_id) then
      if (question->>'is_required')::boolean then
        raise exception 'answer every required question' using errcode = '22023';
      end if;
    elsif not coalesce(private.valid_question_answer(
      question->>'answer_type', answer_by_id->answer_id, question->'options'
    ), false) then
      raise exception 'answer does not match its question' using errcode = '22023';
    end if;
    answer_by_id := answer_by_id - answer_id;
  end loop;
  if answer_by_id <> '{}'::jsonb then
    raise exception 'an answer refers to a question outside this form' using errcode = '22023';
  end if;
end;
$$;

revoke all on function private.validate_question_definition(text, text, jsonb) from public;
revoke all on function private.workspace_questions(uuid, uuid, uuid) from public;
revoke all on function private.valid_question_answer(text, jsonb, jsonb) from public;
revoke all on function private.validate_workspace_answers(jsonb, jsonb) from public;

CREATE OR REPLACE FUNCTION public.create_community_group(p_community_id uuid, p_group_type_id uuid, p_name text, p_answers jsonb, p_extra_questions jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_member_id uuid;
  v_existing_group_id uuid;
  v_group_id uuid;
  v_name text := nullif(btrim(p_name), '');
  v_type record;
  v_extra jsonb;
  v_answer jsonb;
  v_options jsonb;
  v_order smallint;
  v_count integer;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_extra_questions, '[]'::jsonb)) <> 'array' then
    raise exception 'extra questions must be an array' using errcode = '22023';
  end if;

  select member.id, member.group_id into v_member_id, v_existing_group_id
  from public.community_members as member
  where member.community_id = p_community_id and member.user_id = v_user_id
  for update;
  if v_member_id is null then
    raise exception 'join this community before creating a group' using errcode = '42501';
  end if;
  if v_existing_group_id is not null then
    raise exception 'you are already in a group in this community' using errcode = '23505';
  end if;

  select gt.id, gt.name, gt.min_members, gt.max_members, gt.valid_from,
         gt.naming_mode, gt.creator_extra_question_limit
  into v_type
  from public.community_group_types as gt
  where gt.id = p_group_type_id and gt.community_id = p_community_id
  for update;
  if not found then
    raise exception 'choose a group type from this community' using errcode = '22023';
  end if;

  if v_type.naming_mode = 'numbered' then
    v_name := null;
  elsif v_name is null or char_length(v_name) > 60 then
    raise exception 'add a group name (up to 60 characters)' using errcode = '22023';
  end if;

  v_count := jsonb_array_length(coalesce(p_extra_questions, '[]'::jsonb));
  if v_count > v_type.creator_extra_question_limit then
    raise exception 'this group type allows fewer extra questions' using errcode = '22023';
  end if;

  perform private.validate_workspace_answers(
    private.workspace_questions(p_community_id, p_group_type_id, null), coalesce(p_answers, '[]'::jsonb)
  );

  for v_extra in select value from jsonb_array_elements(coalesce(p_extra_questions, '[]'::jsonb))
  loop
    perform private.validate_question_definition(btrim(v_extra->>'label'), v_extra->>'answerType', coalesce(v_extra->'options', '[]'::jsonb));
  end loop;

  insert into public.community_groups (community_id, group_type_id, leader_member_id, name)
  values (p_community_id, p_group_type_id, v_member_id, v_name)
  returning id into v_group_id;

  update public.community_members set group_id = v_group_id where id = v_member_id;

  for v_answer in select value from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb))
  loop
    insert into public.community_group_answers (group_id, member_id, question_id, value)
    values (v_group_id, v_member_id, (v_answer->>'questionId')::uuid, v_answer->'value');
  end loop;

  v_order := 0;
  for v_extra in select value from jsonb_array_elements(coalesce(p_extra_questions, '[]'::jsonb))
  loop
    v_options := coalesce(v_extra->'options', '[]'::jsonb);
    insert into public.community_group_questions (
      group_id, created_by_member_id, label, answer_type, options, is_required, sort_order
    ) values (
      v_group_id, v_member_id, btrim(v_extra->>'label'), v_extra->>'answerType', v_options,
      coalesce((v_extra->>'required')::boolean, false), v_order
    );
    v_order := v_order + 1;
  end loop;

  return jsonb_build_object('id', v_group_id, 'name', v_name, 'maxMembers', v_type.max_members, 'validFrom', v_type.valid_from);
end;
$function$;

CREATE OR REPLACE FUNCTION public.request_community_group_join(p_group_id uuid, p_answers jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_group public.community_groups%rowtype;
  v_member public.community_members%rowtype;
  v_request_id uuid;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '42501'; end if;
  select g.* into v_group from public.community_groups g where g.id=p_group_id for update;
  if not found or not v_group.is_open or v_group.join_policy='invite' then
    raise exception 'this group is not accepting requests' using errcode = '22023';
  end if;
  select m.* into v_member from public.community_members m
  where m.community_id=v_group.community_id and m.user_id=v_user_id for update;
  if not found then raise exception 'join this community before requesting a group' using errcode = '42501'; end if;
  if v_member.group_id is not null then raise exception 'you are already in a group in this community' using errcode = '23505'; end if;
  if exists (select 1 from public.community_group_join_requests r where r.member_id=v_member.id and r.status='pending') then
    raise exception 'you already have a pending group request' using errcode = '23505';
  end if;

  perform private.validate_workspace_answers(
    private.workspace_questions(v_group.community_id, v_group.group_type_id, v_group.id),
    coalesce(p_answers, '[]'::jsonb)
  );

  update public.community_group_join_requests r
  set status='pending',answers=coalesce(p_answers,'[]'::jsonb),created_at=now(),reviewed_at=null
  where r.group_id=p_group_id and r.member_id=v_member.id and r.status in ('rejected','approved','cancelled')
  returning r.id into v_request_id;
  if v_request_id is null then
    insert into public.community_group_join_requests(group_id,member_id,answers)
    values(p_group_id,v_member.id,coalesce(p_answers,'[]'::jsonb)) returning id into v_request_id;
  end if;
  return v_request_id;
end;
$function$;

CREATE OR REPLACE FUNCTION public.create_community_setup(p_payload jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare
  v_user_id uuid := auth.uid();
  v_community_id uuid;
  v_invite_token text;
  v_group_id uuid;
  v_group_map jsonb := '{}'::jsonb;
  v_group jsonb;
  v_question jsonb;
  v_order smallint;
  v_group_type_id uuid;
  v_options jsonb;
  v_category text;
  v_category_detail text;
  v_name text;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if jsonb_typeof(p_payload) <> 'object' then
    raise exception 'invalid community payload' using errcode = '22023';
  end if;

  v_name := btrim(p_payload->>'name');
  v_category := p_payload->>'category';
  v_category_detail := nullif(btrim(p_payload->>'categoryDetail'), '');
  if v_name is null or char_length(v_name) not between 2 and 70 then
    raise exception 'community name must be 2–70 characters' using errcode = '22023';
  end if;
  if v_category not in ('education', 'software_technology', 'sports', 'games_esports', 'nature', 'arts_music', 'work_careers', 'volunteering', 'events', 'other') then
    raise exception 'unsupported community category' using errcode = '22023';
  end if;
  if (v_category = 'other' and (v_category_detail is null or char_length(v_category_detail) not between 2 and 60))
     or (v_category <> 'other' and v_category_detail is not null) then
    raise exception 'other category requires a 2–60 character description' using errcode = '22023';
  end if;
  if jsonb_typeof(p_payload->'groupTypes') <> 'array' then
    raise exception 'group types must be an array' using errcode = '22023';
  end if;
  if jsonb_array_length(p_payload->'groupTypes') not between 1 and 8 then
    raise exception 'a community needs between one and eight group types' using errcode = '22023';
  end if;
  if nullif(p_payload->>'bannerPath', '') is not null
     and nullif(p_payload->>'bannerPath', '') !~ ('^' || v_user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$') then
    raise exception 'invalid community banner path' using errcode = '22023';
  end if;

  insert into public.communities (owner_id, name, category, category_detail, setup_mode, access_policy, banner_path, background_color, accent_color)
  values (
    v_user_id,
    v_name,
    v_category,
    v_category_detail,
    coalesce(p_payload->>'setupMode', 'standard'),
    coalesce(p_payload->>'accessPolicy', 'approval'),
    nullif(p_payload->>'bannerPath', ''),
    coalesce(p_payload->>'backgroundColor', '#f0f3e9'),
    coalesce(p_payload->>'accentColor', '#347a69')
  )
  returning id, invite_token into v_community_id, v_invite_token;

  -- Group-type policies require the founder's owner membership.
  insert into public.community_members (community_id, user_id, role, display_name, age_range, note)
  values (
    v_community_id,
    v_user_id,
    'owner',
    btrim(p_payload->'ownerProfile'->>'displayName'),
    nullif(p_payload->'ownerProfile'->>'ageRange', ''),
    nullif(btrim(p_payload->'ownerProfile'->>'note'), '')
  );

  for v_group in
    select value from jsonb_array_elements(p_payload->'groupTypes') with ordinality as items(value, ordinality) order by ordinality
  loop
    if nullif(v_group->>'bannerPath', '') is not null
       and nullif(v_group->>'bannerPath', '') !~ ('^' || v_user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$') then
      raise exception 'invalid group banner path' using errcode = '22023';
    end if;
    insert into public.community_group_types (
      community_id, name, min_members, max_members, valid_from, naming_mode,
      creator_extra_question_limit, icon, color, banner_path, sort_order
    ) values (
      v_community_id,
      btrim(v_group->>'name'),
      (v_group->>'min')::smallint,
      (v_group->>'max')::smallint,
      (v_group->>'valid')::smallint,
      coalesce(v_group->>'naming', 'optional'),
      coalesce((v_group->>'extraQuestionLimit')::smallint, 0),
      coalesce(v_group->>'icon', '✳'),
      coalesce(v_group->>'color', '#b8d8bd'),
      nullif(v_group->>'bannerPath', ''),
      ((v_group->>'order')::smallint)
    ) returning id into v_group_id;
    v_group_map := v_group_map || jsonb_build_object(v_group->>'clientId', v_group_id::text);
  end loop;

  if jsonb_typeof(p_payload->'questions') = 'array' then
    for v_question in select value from jsonb_array_elements(p_payload->'questions') loop
      if v_question->>'audience' <> 'shared' then
        raise exception 'group type questions must use the shared audience' using errcode = '22023';
      end if;
      v_group_type_id := (v_group_map->>(v_question->>'groupClientId'))::uuid;
      if v_group_type_id is null then
        raise exception 'question references an unknown group type' using errcode = '22023';
      end if;
      v_order := coalesce((v_question->>'order')::smallint, 0);
      if v_question->>'answerType' in ('single_choice', 'multi_choice', 'dropdown') then
        select coalesce(jsonb_agg(btrim(value)), '[]'::jsonb)
        into v_options
        from jsonb_array_elements_text(coalesce(v_question->'options', '[]'::jsonb)) as choices(value)
        where char_length(btrim(value)) between 1 and 80;
      else
        v_options := '[]'::jsonb;
      end if;
      insert into public.community_questions (
        community_id, group_type_id, audience, label, answer_type, options, is_required, sort_order
      ) values (
        v_community_id,
        v_group_type_id,
        'shared',
        btrim(v_question->>'label'),
        v_question->>'answerType',
        v_options,
        coalesce((v_question->>'required')::boolean, false),
        v_order
      );
    end loop;
  end if;

  return jsonb_build_object('id', v_community_id, 'inviteToken', v_invite_token);
end;
$function$;

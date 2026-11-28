alter table public.community_members
  add column profile_answers jsonb not null default '[]'::jsonb
  check (jsonb_typeof(profile_answers) = 'array');
alter table public.community_membership_requests
  add column profile_answers jsonb not null default '[]'::jsonb
  check (jsonb_typeof(profile_answers) = 'array');

-- Access is still limited by each table's membership and reviewer policies.
grant select (profile_answers) on public.community_membership_requests to authenticated;

create function public.update_community_questions(
  p_community_id uuid,
  p_group_type_id uuid,
  p_expected jsonb,
  p_questions jsonb,
  p_extra_question_limit integer
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  current_limit integer;
  v_audience text := case when p_group_type_id is null then 'profile' else 'shared' end;
  current_questions jsonb;
  current_ids uuid[];
  entry record;
  v_question_id uuid;
  question_ids uuid[] := '{}';
  old_question public.community_questions%rowtype;
  v_label text;
  v_answer_type text;
  v_options jsonb;
  v_required boolean;
begin
  if not private.is_community_manager(p_community_id) then
    raise exception 'only a community manager can edit questions' using errcode = '42501';
  end if;
  if jsonb_typeof(p_questions) is distinct from 'array'
     or (p_group_type_id is null and p_extra_question_limit is not null)
     or (p_group_type_id is not null and (p_extra_question_limit is null or p_extra_question_limit not between 0 and 10)) then
    raise exception 'invalid question settings' using errcode = '22023';
  end if;
  if jsonb_array_length(p_questions) > 50 then
    raise exception 'group types allow up to 50 questions' using errcode = '22023';
  end if;

  -- Match the community-to-type lock order used by the group type settings.
  perform 1 from public.communities c where c.id = p_community_id for no key update;
  if not private.is_community_manager(p_community_id) then
    raise exception 'only a community manager can edit questions' using errcode = '42501';
  end if;

  if p_group_type_id is not null then
    select gt.creator_extra_question_limit into current_limit
    from public.community_group_types gt
    where gt.id = p_group_type_id and gt.community_id = p_community_id
    for update;
    if not found then
      raise exception 'group type not found' using errcode = 'P0002';
    end if;
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', q.id, 'label', q.label, 'answerType', q.answer_type,
    'options', q.options, 'required', q.is_required
  ) order by q.sort_order), '[]'::jsonb),
  coalesce(array_agg(q.id), '{}'::uuid[])
  into current_questions, current_ids
  from public.community_questions q
  where q.community_id = p_community_id
    and q.group_type_id is not distinct from p_group_type_id and q.is_active;

  if p_expected is distinct from jsonb_build_object('questions', current_questions, 'extraQuestionLimit', current_limit) then
    raise exception 'the form was updated while it was being edited' using errcode = '40001';
  end if;

  -- Vacate active slots so reorder operations do not collide on the unique index.
  update public.community_questions q set is_active = false, archived_at = now()
  where q.id = any(current_ids);

  for entry in select item.value as data, item.ordinality - 1 as position
    from jsonb_array_elements(p_questions) with ordinality item(value, ordinality) order by item.ordinality
  loop
    v_question_id := nullif(entry.data->>'id', '')::uuid;
    v_label := btrim(entry.data->>'label');
    v_answer_type := entry.data->>'answerType';
    v_options := entry.data->'options';
    v_required := (entry.data->>'required')::boolean;

    perform private.validate_question_definition(v_label, v_answer_type, v_options);
    if v_required is null then
      raise exception 'required flag is missing' using errcode = '22023';
    end if;

    if v_question_id is not null then
      if not (v_question_id = any(current_ids)) or v_question_id = any(question_ids) then
        raise exception 'question does not belong to this form or is repeated' using errcode = '22023';
      end if;
      question_ids := array_append(question_ids, v_question_id);
      select q.* into old_question from public.community_questions q where q.id = v_question_id;
      if (old_question.label, old_question.answer_type, old_question.options, old_question.is_required)
         is distinct from (v_label, v_answer_type, v_options, v_required) then
        -- Existing and concurrently submitted answers keep their original question text.
        v_question_id := null;
      end if;
    end if;

    if v_question_id is null then
      insert into public.community_questions (
        community_id, group_type_id, audience, label, answer_type, options, is_required, sort_order
      ) values (
        p_community_id, p_group_type_id, v_audience, v_label, v_answer_type, v_options, v_required, entry.position
      );
    else
      update public.community_questions q set
        label = v_label,
        answer_type = v_answer_type,
        options = v_options,
        is_required = v_required, sort_order = entry.position, is_active = true, archived_at = null
      where q.id = v_question_id;
    end if;
  end loop;

  update public.community_group_types gt set creator_extra_question_limit = p_extra_question_limit
  where gt.id = p_group_type_id;
  if p_group_type_id is not null and (jsonb_array_length(p_questions) > 0 or p_extra_question_limit > 0) then
    update public.communities c set setup_mode = 'custom', updated_at = now()
    where c.id = p_community_id and c.setup_mode = 'standard';
  end if;
end;
$$;
revoke all on function public.update_community_questions(uuid, uuid, jsonb, jsonb, integer) from public;
grant execute on function public.update_community_questions(uuid, uuid, jsonb, jsonb, integer) to authenticated;

create or replace function public.update_community_group_type_questions(
  p_community_id uuid, p_group_type_id uuid, p_expected jsonb,
  p_questions jsonb, p_extra_question_limit integer
)
returns void
language sql
set search_path = ''
as $$
  select public.update_community_questions(p_community_id, p_group_type_id, p_expected, p_questions, p_extra_question_limit);
$$;

create function public.create_community_with_profile_questions(
  p_payload jsonb, p_questions jsonb, p_profile_answers jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_community jsonb;
  v_id uuid;
  entry record;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if jsonb_typeof(p_questions) is distinct from 'array' then
    raise exception 'community questions must be a list' using errcode = '22023';
  end if;
  if jsonb_array_length(p_questions) > 50 then
    raise exception 'community forms allow up to 50 questions' using errcode = '22023';
  end if;

  v_community := public.create_community_setup(p_payload);
  v_id := (v_community->>'id')::uuid;

  for entry in select item.value as data, item.ordinality - 1 as position
    from jsonb_array_elements(p_questions) with ordinality item(value, ordinality)
  loop
    perform private.validate_question_definition(btrim(entry.data->>'label'), entry.data->>'answerType', entry.data->'options');
    insert into public.community_questions (id, community_id, audience, label, answer_type, options, is_required, sort_order)
    values (
      (entry.data->>'id')::uuid, v_id, 'profile', btrim(entry.data->>'label'),
      entry.data->>'answerType', entry.data->'options', (entry.data->>'required')::boolean, entry.position
    );
  end loop;

  perform private.validate_workspace_answers(private.workspace_questions(v_id, null, null), p_profile_answers);
  update public.community_members m set profile_answers = p_profile_answers
  where m.community_id = v_id and m.user_id = v_user_id;
  return v_community;
end;
$$;
revoke all on function public.create_community_with_profile_questions(jsonb, jsonb, jsonb) from public;
grant execute on function public.create_community_with_profile_questions(jsonb, jsonb, jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.join_community_by_invite(p_token text, p_display_name text, p_age_range text, p_note text, p_profile_answers jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_community public.communities%rowtype;
  v_name text := nullif(btrim(p_display_name), '');
  v_age text := nullif(p_age_range, '');
  v_note text := nullif(btrim(p_note), '');
  v_status text;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if p_token !~ '^[0-9a-fA-F]{32}$' or v_name is null or char_length(v_name) > 60
     or (v_age is not null and v_age not in ('under_18','18_24','25_34','35_44','45_54','55_plus'))
     or char_length(coalesce(v_note, '')) > 160 then
    raise exception 'invalid community profile' using errcode = '22023';
  end if;
  select c.* into v_community from public.communities c where c.invite_token = p_token for no key update;
  if not found then raise exception 'invitation not found' using errcode = 'P0002'; end if;
  if exists (select 1 from public.community_members m where m.community_id = v_community.id and m.user_id = v_user_id) then
    return jsonb_build_object('status','member','communityId',v_community.id);
  end if;

  perform private.validate_workspace_answers(
    private.workspace_questions(v_community.id, null, null), coalesce(p_profile_answers, '[]'::jsonb)
  );

  if v_community.access_policy = 'approval' then
    insert into public.community_membership_requests (community_id,user_id,display_name,age_range,note,profile_answers,status,reviewed_at)
    values (v_community.id,v_user_id,v_name,v_age,v_note,coalesce(p_profile_answers, '[]'::jsonb),'pending',null)
    on conflict (community_id,user_id) do update set
      display_name = excluded.display_name, age_range = excluded.age_range, note = excluded.note, profile_answers = excluded.profile_answers,
      status = case when public.community_membership_requests.status = 'approved' then 'approved' else 'pending' end,
      reviewed_at = case when public.community_membership_requests.status = 'approved' then public.community_membership_requests.reviewed_at else null end
    returning status into v_status;
    if v_status = 'approved' then return jsonb_build_object('status','member','communityId',v_community.id); end if;
    return jsonb_build_object('status','pending','communityId',v_community.id);
  end if;

  -- The community's high-entropy invitation URL is the admission credential
  -- for invite-only communities. Open communities also admit via their link.
  insert into public.community_members (community_id,user_id,role,display_name,age_range,note,profile_answers)
  values (v_community.id,v_user_id,'member',v_name,v_age,v_note,coalesce(p_profile_answers, '[]'::jsonb));
  return jsonb_build_object('status','member','communityId',v_community.id);
end;
$function$;

create or replace function public.join_community_by_invite(
  p_token text, p_display_name text, p_age_range text, p_note text
)
returns jsonb
language sql
set search_path = ''
as $$
  select public.join_community_by_invite(p_token, p_display_name, p_age_range, p_note, '[]'::jsonb);
$$;
revoke all on function public.join_community_by_invite(text, text, text, text, jsonb) from public;
grant execute on function public.join_community_by_invite(text, text, text, text, jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.review_community_membership_request(p_request_id uuid, p_decision text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
    insert into public.community_members (community_id,user_id,role,display_name,age_range,note,profile_answers)
    values (v_request.community_id,v_request.user_id,'member',v_request.display_name,v_request.age_range,v_request.note,v_request.profile_answers)
    on conflict (community_id,user_id) do nothing;
  end if;
  update public.community_membership_requests set status = p_decision, reviewed_at = now() where id = p_request_id;
  return jsonb_build_object('id',p_request_id,'status',p_decision);
end;
$function$;

CREATE OR REPLACE FUNCTION public.accept_community_group_invite(p_token text, p_display_name text, p_age_range text, p_note text, p_answers jsonb, p_profile_answers jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_group public.community_groups%rowtype;
  v_community public.communities%rowtype;
  v_type public.community_group_types%rowtype;
  v_member_id uuid;
  v_existing_group uuid;
  v_name text := nullif(btrim(p_display_name), '');
  v_age text := nullif(p_age_range, '');
  v_note text := nullif(btrim(p_note), '');
  v_count integer;
  v_request_id uuid;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_answers,'[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_answers,'[]'::jsonb)) > 60
     or v_name is null or char_length(v_name)>60 or char_length(coalesce(v_note,''))>160
     or (v_age is not null and v_age not in ('under_18','18_24','25_34','35_44','45_54','55_plus')) then
    raise exception 'invalid profile or answers' using errcode = '22023';
  end if;
  select g.* into v_group from public.community_groups g where g.invite_token=p_token for update;
  if not found or v_group.join_policy <> 'invite' or not v_group.is_open then raise exception 'invitation is closed or invalid' using errcode = 'P0002'; end if;
  select c.* into v_community from public.communities c where c.id=v_group.community_id;
  select gt.* into v_type from public.community_group_types gt where gt.id=v_group.group_type_id;
  select m.id,m.group_id into v_member_id,v_existing_group from public.community_members m where m.community_id=v_group.community_id and m.user_id=v_user_id for update;
  if v_member_id is null then
    if v_community.access_policy = 'approval' then
      raise exception 'community approval required before joining the group' using errcode = '42501';
    end if;
    perform private.validate_workspace_answers(
      private.workspace_questions(v_community.id, null, null), coalesce(p_profile_answers, '[]'::jsonb)
    );
    insert into public.community_members(community_id,user_id,role,display_name,age_range,note,profile_answers)
    values(v_group.community_id,v_user_id,'member',v_name,v_age,v_note,coalesce(p_profile_answers, '[]'::jsonb)) returning id into v_member_id;
  elsif v_existing_group is not null then
    if v_existing_group=v_group.id then return jsonb_build_object('status','member','groupId',v_group.id); end if;
    raise exception 'already in another group' using errcode = '23505';
  else
    update public.community_members set display_name=v_name,age_range=v_age,note=v_note where id=v_member_id;
  end if;
  select count(*) into v_count from public.community_members m where m.group_id=v_group.id;
  if v_count >= v_type.max_members then raise exception 'group is full' using errcode = '23514'; end if;

  perform private.validate_workspace_answers(
    private.workspace_questions(v_group.community_id, v_group.group_type_id, v_group.id),
    coalesce(p_answers, '[]'::jsonb)
  );
  insert into public.community_group_join_requests(group_id,member_id,status,answers,reviewed_at)
  values(v_group.id,v_member_id,'approved',coalesce(p_answers,'[]'::jsonb),now())
  on conflict (group_id,member_id) do update set status='approved',answers=excluded.answers,reviewed_at=now()
  returning id into v_request_id;
  update public.community_members set group_id=v_group.id where id=v_member_id;
  if v_count+1>=v_type.max_members then update public.community_groups set is_open=false where id=v_group.id; end if;
  update public.community_group_join_requests set status='rejected',reviewed_at=now() where member_id=v_member_id and status='pending';
  return jsonb_build_object('status','member','communityId',v_group.community_id,'groupId',v_group.id,'requestId',v_request_id);
end;
$function$;

create or replace function public.accept_community_group_invite(
  p_token text, p_display_name text, p_age_range text, p_note text, p_answers jsonb
)
returns jsonb
language sql
set search_path = ''
as $$
  select public.accept_community_group_invite(p_token, p_display_name, p_age_range, p_note, p_answers, '[]'::jsonb);
$$;
revoke all on function public.accept_community_group_invite(text, text, text, text, jsonb, jsonb) from public;
grant execute on function public.accept_community_group_invite(text, text, text, text, jsonb, jsonb) to authenticated;

CREATE OR REPLACE FUNCTION public.get_community_invitation(p_token text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  select jsonb_build_object(
    'id', c.id,
    'name', c.name,
    'category', c.category,
    'categoryDetail', c.category_detail,
    'accessPolicy', c.access_policy,
    'bannerPath', c.banner_path,
    'backgroundColor', c.background_color,
    'accentColor', c.accent_color,
    'createdAt', c.created_at,
    'profileQuestions', private.workspace_questions(c.id, null, null),
    'groupTypes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', gt.id,
        'name', gt.name,
        'min', gt.min_members,
        'max', gt.max_members,
        'valid', gt.valid_from,
        'naming', gt.naming_mode,
        'icon', gt.icon,
        'color', gt.color,
        'bannerPath', gt.banner_path,
        'order', gt.sort_order
      ) order by gt.sort_order)
      from public.community_group_types gt where gt.community_id = c.id
    ), '[]'::jsonb)
  )
  from public.communities c
  where c.invite_token = p_token;
$function$;

CREATE OR REPLACE FUNCTION public.get_group_invitation(p_token text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  select jsonb_build_object(
    'id', g.id,
    'communityId', c.id,
    'communityName', c.name,
    'communityToken', case when c.access_policy = 'invite' then null else c.invite_token end,
    'groupName', g.name,
    'groupNumber', g.group_number,
    'joinPolicy', g.join_policy,
    'isOpen', g.is_open,
    'groupType', jsonb_build_object(
      'id', gt.id,
      'name', gt.name,
      'min', gt.min_members,
      'max', gt.max_members,
      'valid', gt.valid_from,
      'icon', gt.icon,
      'color', gt.color
    ),
    'memberCount', (select count(*) from public.community_members m where m.group_id = g.id),
    'communityAccessPolicy', c.access_policy,
    'profileQuestions', private.workspace_questions(c.id, null, null),
    'questions', private.workspace_questions(c.id, gt.id, g.id)
  )
  from public.community_groups g
  join public.communities c on c.id = g.community_id
  join public.community_group_types gt on gt.id = g.group_type_id
  where g.invite_token = p_token and g.join_policy = 'invite';
$function$;

create function public.save_community_profile_answers(p_community_id uuid, p_answers jsonb)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_member_id uuid;
begin
  perform 1 from public.communities c where c.id = p_community_id for share;
  select m.id into v_member_id from public.community_members m
  where m.community_id = p_community_id and m.user_id = (select auth.uid()) for update;
  if not found then
    raise exception 'community membership required' using errcode = '42501';
  end if;
  perform private.validate_workspace_answers(private.workspace_questions(p_community_id, null, null), p_answers);
  update public.community_members set profile_answers = p_answers where id = v_member_id;
end;
$$;
revoke all on function public.save_community_profile_answers(uuid, jsonb) from public;
grant execute on function public.save_community_profile_answers(uuid, jsonb) to authenticated;

create function public.get_community_member_profile_answers(p_community_id uuid, p_member_id uuid)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select case
    when m.age_range = 'under_18' and m.user_id is distinct from (select auth.uid()) then '[]'::jsonb
    else m.profile_answers
  end
  from public.community_members m
  where m.community_id = p_community_id and m.id = p_member_id and private.is_community_member(p_community_id);
$$;
revoke all on function public.get_community_member_profile_answers(uuid, uuid) from public;
grant execute on function public.get_community_member_profile_answers(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

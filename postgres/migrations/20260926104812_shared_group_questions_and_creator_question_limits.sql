alter table public.community_group_types
  add column creator_extra_question_limit smallint not null default 0
  constraint community_group_types_extra_question_limit_check check (creator_extra_question_limit between 0 and 5);

alter table public.community_questions
  drop constraint community_question_audience_type;

alter table public.community_questions
  add constraint community_question_audience_type check (
    (audience = 'profile' and group_type_id is null)
    or (audience in ('shared', 'create_group', 'join_group') and group_type_id is not null)
  );

create or replace function public.create_community_setup(p_payload jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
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
  if v_name is null or char_length(v_name) not between 2 and 70 then
    raise exception 'community name must be 2–70 characters' using errcode = '22023';
  end if;
  if v_category not in ('education', 'software_technology', 'sports', 'games_esports', 'arts_music', 'work_careers', 'volunteering', 'events', 'other') then
    raise exception 'unsupported community category' using errcode = '22023';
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

  insert into public.communities (owner_id, name, category, setup_mode, access_policy, banner_path, background_color, accent_color)
  values (
    v_user_id,
    v_name,
    v_category,
    coalesce(p_payload->>'setupMode', 'standard'),
    coalesce(p_payload->>'accessPolicy', 'approval'),
    nullif(p_payload->>'bannerPath', ''),
    coalesce(p_payload->>'backgroundColor', '#f0f3e9'),
    coalesce(p_payload->>'accentColor', '#347a69')
  )
  returning id, invite_token into v_community_id, v_invite_token;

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
      if v_question->>'answerType' in ('single_choice', 'multi_choice') then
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

  insert into public.community_members (community_id, user_id, role, display_name, age_range, note)
  values (
    v_community_id,
    v_user_id,
    'owner',
    btrim(p_payload->'ownerProfile'->>'displayName'),
    nullif(p_payload->'ownerProfile'->>'ageRange', ''),
    nullif(btrim(p_payload->'ownerProfile'->>'note'), '')
  );

  return jsonb_build_object('id', v_community_id, 'inviteToken', v_invite_token);
end;
$$;

revoke all on function public.create_community_setup(jsonb) from public, anon;
grant execute on function public.create_community_setup(jsonb) to authenticated;

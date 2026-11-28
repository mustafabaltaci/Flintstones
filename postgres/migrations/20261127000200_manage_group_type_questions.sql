create function public.update_community_group_type_questions(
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
     or p_extra_question_limit is null or p_extra_question_limit not between 0 and 10 then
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

  select gt.creator_extra_question_limit into current_limit
  from public.community_group_types gt
  where gt.id = p_group_type_id and gt.community_id = p_community_id
  for update;
  if not found then
    raise exception 'group type not found' using errcode = 'P0002';
  end if;

  select coalesce(jsonb_agg(jsonb_build_object(
    'id', q.id, 'label', q.label, 'answerType', q.answer_type,
    'options', q.options, 'required', q.is_required
  ) order by q.sort_order), '[]'::jsonb),
  coalesce(array_agg(q.id), '{}'::uuid[])
  into current_questions, current_ids
  from public.community_questions q
  where q.group_type_id = p_group_type_id and q.is_active;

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

    if v_label is null or char_length(v_label) not between 1 and 160
       or v_answer_type is null or v_answer_type not in ('short_text', 'single_choice', 'multi_choice', 'scale')
       or v_required is null or jsonb_typeof(v_options) is distinct from 'array' then
      raise exception 'invalid group question' using errcode = '22023';
    end if;
    if v_answer_type in ('single_choice', 'multi_choice') then
      if jsonb_array_length(v_options) not between 2 and 20
         or exists (select 1 from jsonb_array_elements(v_options) option(value)
                    where jsonb_typeof(option.value) <> 'string'
                       or char_length(btrim(option.value #>> '{}')) not between 1 and 80
                       or btrim(option.value #>> '{}') <> option.value #>> '{}')
         or (select count(distinct option.value) from jsonb_array_elements(v_options) option(value)) <> jsonb_array_length(v_options) then
        raise exception 'choice questions need 2–20 distinct choices' using errcode = '22023';
      end if;
    else
      v_options := '[]'::jsonb;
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
        p_community_id, p_group_type_id, 'shared', v_label, v_answer_type, v_options, v_required, entry.position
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
  if jsonb_array_length(p_questions) > 0 or p_extra_question_limit > 0 then
    update public.communities c set setup_mode = 'custom', updated_at = now()
    where c.id = p_community_id and c.setup_mode = 'standard';
  end if;
end;
$$;

revoke all on function public.update_community_group_type_questions(uuid, uuid, jsonb, jsonb, integer) from public;
grant execute on function public.update_community_group_type_questions(uuid, uuid, jsonb, jsonb, integer) to authenticated;

notify pgrst, 'reload schema';

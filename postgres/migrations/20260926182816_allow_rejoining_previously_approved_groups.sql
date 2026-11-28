create or replace function public.request_community_group_join(p_group_id uuid, p_answers jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_group public.community_groups%rowtype;
  v_member public.community_members%rowtype;
  v_question record;
  v_answer jsonb;
  v_value jsonb;
  v_request_id uuid;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode = '42501'; end if;
  if jsonb_typeof(coalesce(p_answers, '[]'::jsonb)) <> 'array' or jsonb_array_length(coalesce(p_answers, '[]'::jsonb)) > 60 then
    raise exception 'answers must be an array with at most 60 entries' using errcode = '22023';
  end if;
  if jsonb_array_length(coalesce(p_answers, '[]'::jsonb)) <> (
    select count(distinct item.value->>'questionId') from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb)) item(value)
  ) then raise exception 'each question can only be answered once' using errcode = '22023'; end if;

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

  for v_question in
    select q.id,q.answer_type,q.options,q.is_required from public.community_questions q
    where q.community_id=v_group.community_id and q.group_type_id=v_group.group_type_id and q.audience='shared'
    union all select q.id,q.answer_type,q.options,q.is_required from public.community_group_questions q where q.group_id=p_group_id
  loop
    v_value := null;
    select a.value->'value' into v_value from jsonb_array_elements(coalesce(p_answers,'[]'::jsonb)) a(value)
    where a.value->>'questionId'=v_question.id::text limit 1;
    if v_value is null or v_value='null'::jsonb or v_value='""'::jsonb or v_value='[]'::jsonb then
      if v_question.is_required then raise exception 'answer every required question' using errcode='22023'; end if;
      continue;
    end if;
    if v_question.answer_type='short_text' and (jsonb_typeof(v_value)<>'string' or char_length(v_value #>> '{}')>300) then raise exception 'invalid short-text answer' using errcode='22023';
    elsif v_question.answer_type='single_choice' and (jsonb_typeof(v_value)<>'string' or not (v_question.options ? (v_value #>> '{}'))) then raise exception 'invalid single-choice answer' using errcode='22023';
    elsif v_question.answer_type='multi_choice' and (jsonb_typeof(v_value)<>'array' or exists(select 1 from jsonb_array_elements_text(v_value) selected(value) where not (v_question.options ? selected.value))) then raise exception 'invalid multiple-choice answer' using errcode='22023';
    elsif v_question.answer_type='scale' and (jsonb_typeof(v_value)<>'number' or (v_value #>> '{}')::numeric not between 1 and 5) then raise exception 'invalid scale answer' using errcode='22023'; end if;
  end loop;
  for v_answer in select value from jsonb_array_elements(coalesce(p_answers,'[]'::jsonb)) loop
    if jsonb_typeof(v_answer)<>'object' or v_answer->>'questionId' is null or v_answer->'value' is null then raise exception 'invalid answer entry' using errcode='22023'; end if;
    if not exists (
      select 1 from public.community_questions q where q.id=(v_answer->>'questionId')::uuid and q.community_id=v_group.community_id and q.group_type_id=v_group.group_type_id and q.audience='shared'
      union all select 1 from public.community_group_questions q where q.id=(v_answer->>'questionId')::uuid and q.group_id=p_group_id
    ) then raise exception 'answer refers to a question outside this group' using errcode='22023'; end if;
  end loop;

  update public.community_group_join_requests r
  set status='pending',answers=coalesce(p_answers,'[]'::jsonb),created_at=now(),reviewed_at=null
  where r.group_id=p_group_id and r.member_id=v_member.id and r.status in ('rejected','approved')
  returning r.id into v_request_id;
  if v_request_id is null then
    insert into public.community_group_join_requests(group_id,member_id,answers)
    values(p_group_id,v_member.id,coalesce(p_answers,'[]'::jsonb)) returning id into v_request_id;
  end if;
  return v_request_id;
end;
$$;
revoke all on function public.request_community_group_join(uuid,jsonb) from public, anon, authenticated;
grant execute on function public.request_community_group_join(uuid,jsonb) to authenticated;
notify pgrst, 'reload schema';

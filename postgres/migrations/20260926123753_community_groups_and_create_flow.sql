create table public.community_groups (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  group_type_id uuid not null references public.community_group_types(id) on delete restrict,
  leader_member_id uuid not null references public.community_members(id) on delete cascade,
  name text check (name is null or char_length(name) between 1 and 60),
  is_open boolean not null default true,
  created_at timestamptz not null default now(),
  unique (community_id, id)
);

alter table public.community_members
  add column group_id uuid references public.community_groups(id) on delete set null;

create index community_groups_community_created_idx on public.community_groups (community_id, created_at);
create index community_groups_type_open_idx on public.community_groups (group_type_id, is_open);
create index community_members_group_idx on public.community_members (group_id) where group_id is not null;

create table public.community_group_questions (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  created_by_member_id uuid not null references public.community_members(id) on delete cascade,
  label text not null check (char_length(label) between 1 and 160),
  answer_type text not null check (answer_type in ('short_text', 'single_choice', 'multi_choice', 'scale')),
  options jsonb not null default '[]'::jsonb check (jsonb_typeof(options) = 'array'),
  is_required boolean not null default false,
  sort_order smallint not null check (sort_order between 0 and 9),
  created_at timestamptz not null default now(),
  unique (group_id, sort_order)
);

create table public.community_group_answers (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  member_id uuid not null references public.community_members(id) on delete cascade,
  question_id uuid not null references public.community_questions(id) on delete cascade,
  value jsonb not null,
  created_at timestamptz not null default now(),
  unique (member_id, question_id)
);

alter table public.community_groups enable row level security;
alter table public.community_group_questions enable row level security;
alter table public.community_group_answers enable row level security;

revoke all on public.community_groups, public.community_group_questions, public.community_group_answers from anon, authenticated;
grant select on public.community_groups, public.community_group_questions, public.community_group_answers to authenticated;
revoke update on public.community_members from authenticated;
grant update (display_name, age_range, note) on public.community_members to authenticated;

create policy community_groups_member_select on public.community_groups
  for select to authenticated using (private.is_community_member(community_id));
create policy community_group_questions_member_select on public.community_group_questions
  for select to authenticated using (
    exists (select 1 from public.community_groups g where g.id = group_id and private.is_community_member(g.community_id))
  );
create policy community_group_answers_member_select on public.community_group_answers
  for select to authenticated using (
    exists (select 1 from public.community_groups g where g.id = group_id and private.is_community_member(g.community_id))
  );

create or replace function public.get_my_community_membership(p_community_id uuid)
returns table (member_id uuid, group_id uuid)
language sql
stable
security definer
set search_path = ''
as $$
  select member.id, member.group_id
  from public.community_members as member
  where member.community_id = p_community_id
    and member.user_id = (select auth.uid());
$$;
revoke all on function public.get_my_community_membership(uuid) from public, anon, authenticated;
grant execute on function public.get_my_community_membership(uuid) to authenticated;

create or replace function public.create_community_group(
  p_community_id uuid,
  p_group_type_id uuid,
  p_name text,
  p_answers jsonb,
  p_extra_questions jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_member_id uuid;
  v_existing_group_id uuid;
  v_group_id uuid;
  v_name text := nullif(btrim(p_name), '');
  v_type record;
  v_question record;
  v_extra jsonb;
  v_answer jsonb;
  v_options jsonb;
  v_order smallint;
  v_count integer;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if jsonb_typeof(coalesce(p_answers, '[]'::jsonb)) <> 'array'
     or jsonb_typeof(coalesce(p_extra_questions, '[]'::jsonb)) <> 'array' then
    raise exception 'answers and extra questions must be arrays' using errcode = '22023';
  end if;
  if jsonb_array_length(coalesce(p_answers, '[]'::jsonb)) > 50 then
    raise exception 'too many answers' using errcode = '22023';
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

  for v_question in
    select q.id, q.answer_type, q.options, q.is_required
    from public.community_questions as q
    where q.community_id = p_community_id and q.group_type_id = p_group_type_id and q.audience = 'shared'
    order by q.sort_order
  loop
    v_answer := null;
    select item.value->'value' into v_answer
    from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb)) as item(value)
    where item.value->>'questionId' = v_question.id::text
    limit 1;

    if v_answer is null or v_answer = 'null'::jsonb or v_answer = '""'::jsonb or v_answer = '[]'::jsonb then
      if v_question.is_required then
        raise exception 'answer every required community question' using errcode = '22023';
      end if;
      continue;
    end if;

    if v_question.answer_type = 'short_text' then
      if jsonb_typeof(v_answer) <> 'string' or char_length(v_answer #>> '{}') > 300 then
        raise exception 'invalid short-text answer' using errcode = '22023';
      end if;
    elsif v_question.answer_type = 'single_choice' then
      if jsonb_typeof(v_answer) <> 'string' or not (v_question.options ? (v_answer #>> '{}')) then
        raise exception 'invalid single-choice answer' using errcode = '22023';
      end if;
    elsif v_question.answer_type = 'multi_choice' then
      if jsonb_typeof(v_answer) <> 'array' or exists (
        select 1 from jsonb_array_elements_text(v_answer) as selected(value)
        where not (v_question.options ? selected.value)
      ) then
        raise exception 'invalid multiple-choice answer' using errcode = '22023';
      end if;
    elsif v_question.answer_type = 'scale' then
      if jsonb_typeof(v_answer) <> 'number' or (v_answer #>> '{}')::numeric not between 1 and 5 then
        raise exception 'invalid scale answer' using errcode = '22023';
      end if;
    end if;
  end loop;

  for v_extra in select value from jsonb_array_elements(coalesce(p_extra_questions, '[]'::jsonb))
  loop
    if nullif(btrim(v_extra->>'label'), '') is null or char_length(btrim(v_extra->>'label')) > 160
       or v_extra->>'answerType' not in ('short_text', 'single_choice', 'multi_choice', 'scale') then
      raise exception 'extra question has invalid text or answer type' using errcode = '22023';
    end if;
    v_options := coalesce(v_extra->'options', '[]'::jsonb);
    if jsonb_typeof(v_options) <> 'array' then
      raise exception 'question choices must be an array' using errcode = '22023';
    end if;
    if v_extra->>'answerType' in ('single_choice', 'multi_choice')
       and (jsonb_array_length(v_options) not between 2 and 20) then
      raise exception 'choice questions need between two and twenty options' using errcode = '22023';
    end if;
  end loop;

  insert into public.community_groups (community_id, group_type_id, leader_member_id, name)
  values (p_community_id, p_group_type_id, v_member_id, v_name)
  returning id into v_group_id;

  update public.community_members set group_id = v_group_id where id = v_member_id;

  for v_answer in select value from jsonb_array_elements(coalesce(p_answers, '[]'::jsonb))
  loop
    if not exists (
      select 1 from public.community_questions q
      where q.id = (v_answer->>'questionId')::uuid
        and q.community_id = p_community_id and q.group_type_id = p_group_type_id and q.audience = 'shared'
    ) then
      raise exception 'an answer refers to a question outside this group type' using errcode = '22023';
    end if;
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
$$;

revoke all on function public.create_community_group(uuid, uuid, text, jsonb, jsonb) from public, anon, authenticated;
grant execute on function public.create_community_group(uuid, uuid, text, jsonb, jsonb) to authenticated;

notify pgrst, 'reload schema';

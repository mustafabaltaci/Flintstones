alter table public.community_groups
  add column invite_token text not null default replace(gen_random_uuid()::text, '-', '') unique;
revoke select on public.community_groups from authenticated;
grant select (id, community_id, group_type_id, name, leader_member_id, is_open, join_policy, created_at)
  on public.community_groups to authenticated;

create or replace function public.get_my_group_invite_token(p_group_id uuid)
returns text language sql stable security definer
set search_path = ''
as $$
  select g.invite_token from public.community_groups g
  join public.community_members m on m.id=g.leader_member_id
  where g.id=p_group_id and m.user_id=(select auth.uid()) and g.join_policy='invite';
$$;
revoke all on function public.get_my_group_invite_token(uuid) from public, anon, authenticated;
grant execute on function public.get_my_group_invite_token(uuid) to authenticated;

create table public.community_membership_requests (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 60),
  age_range text check (age_range is null or age_range in ('under_18','18_24','25_34','35_44','45_54','55_plus')),
  note text check (note is null or char_length(note) <= 160),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  created_at timestamptz not null default now(),
  reviewed_at timestamptz,
  unique (community_id, user_id)
);

alter table public.community_membership_requests enable row level security;
revoke all on public.community_membership_requests from anon, authenticated;
grant select (id, community_id, display_name, age_range, note, status, created_at)
  on public.community_membership_requests to authenticated;

create policy community_membership_requests_owner_select on public.community_membership_requests
  for select to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_membership_requests_member_select on public.community_membership_requests
  for select to authenticated using (user_id = (select auth.uid()));

create or replace function public.join_community_by_invite(
  p_token text, p_display_name text, p_age_range text, p_note text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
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
  select c.* into v_community from public.communities c where c.invite_token = p_token for update;
  if not found then raise exception 'invitation not found' using errcode = 'P0002'; end if;
  if exists (select 1 from public.community_members m where m.community_id = v_community.id and m.user_id = v_user_id) then
    return jsonb_build_object('status','member','communityId',v_community.id);
  end if;

  if v_community.access_policy = 'approval' then
    insert into public.community_membership_requests (community_id,user_id,display_name,age_range,note,status,reviewed_at)
    values (v_community.id,v_user_id,v_name,v_age,v_note,'pending',null)
    on conflict (community_id,user_id) do update set
      display_name = excluded.display_name, age_range = excluded.age_range, note = excluded.note,
      status = case when public.community_membership_requests.status = 'approved' then 'approved' else 'pending' end,
      reviewed_at = case when public.community_membership_requests.status = 'approved' then public.community_membership_requests.reviewed_at else null end
    returning status into v_status;
    if v_status = 'approved' then return jsonb_build_object('status','member','communityId',v_community.id); end if;
    return jsonb_build_object('status','pending','communityId',v_community.id);
  end if;

  -- The community's high-entropy invitation URL is the admission credential
  -- for invite-only communities. Open communities also admit via their link.
  insert into public.community_members (community_id,user_id,role,display_name,age_range,note)
  values (v_community.id,v_user_id,'member',v_name,v_age,v_note);
  return jsonb_build_object('status','member','communityId',v_community.id);
end;
$$;
revoke all on function public.join_community_by_invite(text,text,text,text) from public, anon, authenticated;
grant execute on function public.join_community_by_invite(text,text,text,text) to authenticated;

create or replace function public.get_my_community_invite_status(p_token text)
returns text
language sql stable security definer
set search_path = ''
as $$
  select case
    when exists (select 1 from public.communities c join public.community_members m on m.community_id=c.id where c.invite_token=p_token and m.user_id=(select auth.uid())) then 'member'
    else (select r.status from public.communities c join public.community_membership_requests r on r.community_id=c.id where c.invite_token=p_token and r.user_id=(select auth.uid()))
  end;
$$;
revoke all on function public.get_my_community_invite_status(text) from public, anon, authenticated;
grant execute on function public.get_my_community_invite_status(text) to authenticated;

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
  if not exists (select 1 from public.communities c where c.id = v_request.community_id and c.owner_id = v_user_id) then
    raise exception 'only the community owner can review this request' using errcode = '42501';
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
revoke all on function public.review_community_membership_request(uuid,text) from public, anon, authenticated;
grant execute on function public.review_community_membership_request(uuid,text) to authenticated;

create or replace function public.get_group_invitation(p_token text)
returns jsonb
language sql stable security definer
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'id',g.id,'communityId',c.id,'communityName',c.name,'communityToken',c.invite_token,
    'groupName',g.name,'joinPolicy',g.join_policy,'isOpen',g.is_open,
    'groupType',jsonb_build_object('id',gt.id,'name',gt.name,'min',gt.min_members,'max',gt.max_members,'valid',gt.valid_from,'icon',gt.icon,'color',gt.color),
    'memberCount',(select count(*) from public.community_members m where m.group_id=g.id),
    'questions',coalesce((
      select jsonb_agg(jsonb_build_object('id',q.id,'label',q.label,'answer_type',q.answer_type,'options',q.options,'is_required',q.is_required,'sort_order',q.sort_order) order by q.sort_order)
      from (
        select cq.id,cq.label,cq.answer_type,cq.options,cq.is_required,cq.sort_order from public.community_questions cq
        where cq.community_id=c.id and cq.group_type_id=gt.id and cq.audience='shared'
        union all
        select gq.id,gq.label,gq.answer_type,gq.options,gq.is_required,gq.sort_order from public.community_group_questions gq where gq.group_id=g.id
      ) q
    ),'[]'::jsonb)
  )
  from public.community_groups g
  join public.communities c on c.id=g.community_id
  join public.community_group_types gt on gt.id=g.group_type_id
  where g.invite_token=p_token and g.join_policy='invite';
$$;
revoke all on function public.get_group_invitation(text) from public;
grant execute on function public.get_group_invitation(text) to anon, authenticated;

create or replace function public.accept_community_group_invite(
  p_token text, p_display_name text, p_age_range text, p_note text, p_answers jsonb
)
returns jsonb
language plpgsql security definer
set search_path = ''
as $$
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
  v_question record;
  v_value jsonb;
  v_entry jsonb;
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
    insert into public.community_members(community_id,user_id,role,display_name,age_range,note)
    values(v_group.community_id,v_user_id,'member',v_name,v_age,v_note) returning id into v_member_id;
  elsif v_existing_group is not null then
    if v_existing_group=v_group.id then return jsonb_build_object('status','member','groupId',v_group.id); end if;
    raise exception 'already in another group' using errcode = '23505';
  else
    update public.community_members set display_name=v_name,age_range=v_age,note=v_note where id=v_member_id;
  end if;
  select count(*) into v_count from public.community_members m where m.group_id=v_group.id;
  if v_count >= v_type.max_members then raise exception 'group is full' using errcode = '23514'; end if;

  for v_question in
    select q.id,q.answer_type,q.options,q.is_required from public.community_questions q
    where q.community_id=v_group.community_id and q.group_type_id=v_group.group_type_id and q.audience='shared'
    union all
    select q.id,q.answer_type,q.options,q.is_required from public.community_group_questions q where q.group_id=v_group.id
  loop
    select a.value->'value' into v_value from jsonb_array_elements(coalesce(p_answers,'[]'::jsonb)) a(value)
    where a.value->>'questionId'=v_question.id::text limit 1;
    if v_value is null or v_value='null'::jsonb or v_value='""'::jsonb or v_value='[]'::jsonb then
      if v_question.is_required then raise exception 'answer every required question' using errcode = '22023'; end if;
      continue;
    end if;
    if v_question.answer_type='short_text' and (jsonb_typeof(v_value)<>'string' or char_length(v_value #>> '{}')>300) then raise exception 'invalid text answer' using errcode='22023';
    elsif v_question.answer_type='single_choice' and (jsonb_typeof(v_value)<>'string' or not (v_question.options ? (v_value #>> '{}'))) then raise exception 'invalid choice answer' using errcode='22023';
    elsif v_question.answer_type='multi_choice' and (jsonb_typeof(v_value)<>'array' or exists(select 1 from jsonb_array_elements_text(v_value) a(value) where not (v_question.options ? a.value))) then raise exception 'invalid multiple choice answer' using errcode='22023';
    elsif v_question.answer_type='scale' and (jsonb_typeof(v_value)<>'number' or (v_value #>> '{}')::numeric not between 1 and 5) then raise exception 'invalid scale answer' using errcode='22023'; end if;
  end loop;
  for v_entry in select value from jsonb_array_elements(coalesce(p_answers,'[]'::jsonb)) loop
    if not exists (select 1 from public.community_questions q where q.id=(v_entry->>'questionId')::uuid and q.community_id=v_group.community_id and q.group_type_id=v_group.group_type_id and q.audience='shared'
      union all select 1 from public.community_group_questions q where q.id=(v_entry->>'questionId')::uuid and q.group_id=v_group.id) then
      raise exception 'answer refers to another group question' using errcode='22023';
    end if;
  end loop;
  insert into public.community_group_join_requests(group_id,member_id,status,answers,reviewed_at)
  values(v_group.id,v_member_id,'approved',coalesce(p_answers,'[]'::jsonb),now())
  on conflict (group_id,member_id) do update set status='approved',answers=excluded.answers,reviewed_at=now()
  returning id into v_request_id;
  update public.community_members set group_id=v_group.id where id=v_member_id;
  if v_count+1>=v_type.max_members then update public.community_groups set is_open=false where id=v_group.id; end if;
  update public.community_group_join_requests set status='rejected',reviewed_at=now() where member_id=v_member_id and status='pending';
  return jsonb_build_object('status','member','communityId',v_group.community_id,'groupId',v_group.id,'requestId',v_request_id);
end;
$$;
revoke all on function public.accept_community_group_invite(text,text,text,text,jsonb) from public, anon, authenticated;
grant execute on function public.accept_community_group_invite(text,text,text,text,jsonb) to authenticated;

create or replace function public.prevent_invite_only_group_requests()
returns trigger language plpgsql set search_path = '' as $$
begin
  if new.status = 'pending' and exists (select 1 from public.community_groups g where g.id=new.group_id and g.join_policy='invite') then
    raise exception 'this group only accepts invitation links' using errcode = '42501';
  end if;
  return new;
end;
$$;
revoke all on function public.prevent_invite_only_group_requests() from public, anon, authenticated;

notify pgrst, 'reload schema';

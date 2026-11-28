alter table public.community_groups
  add column join_policy text not null default 'approval'
  check (join_policy in ('open', 'approval', 'invite'));

create or replace function public.prevent_invite_only_group_requests()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if exists (
    select 1 from public.community_groups as g
    where g.id = new.group_id and g.join_policy = 'invite'
  ) then
    raise exception 'this group only accepts invitation links' using errcode = '42501';
  end if;
  return new;
end;
$$;

create trigger community_group_join_requests_invite_only_guard
before insert on public.community_group_join_requests
for each row execute function public.prevent_invite_only_group_requests();
revoke all on function public.prevent_invite_only_group_requests() from public, anon, authenticated;

-- Keep the existing create function as the source of truth for membership,
-- question validation, capacity rules, and group creation. This wrapper only
-- adds the admission choice and binds it to the group created by the caller.
create or replace function public.create_community_group_with_policy(
  p_community_id uuid,
  p_group_type_id uuid,
  p_name text,
  p_answers jsonb,
  p_extra_questions jsonb,
  p_join_policy text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_group jsonb;
  v_group_id uuid;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_join_policy not in ('open', 'approval', 'invite') then
    raise exception 'choose a valid admission mode' using errcode = '22023';
  end if;

  v_group := public.create_community_group(
    p_community_id, p_group_type_id, p_name, p_answers, p_extra_questions
  );
  v_group_id := (v_group->>'id')::uuid;

  update public.community_groups as g
  set join_policy = p_join_policy
  where g.id = v_group_id
    and g.community_id = p_community_id
    and exists (
      select 1 from public.community_members as m
      where m.id = g.leader_member_id and m.user_id = v_user_id
    );
  if not found then
    raise exception 'group creator could not be verified' using errcode = '42501';
  end if;

  return v_group || jsonb_build_object('joinPolicy', p_join_policy);
end;
$$;

create or replace function public.join_open_community_group(p_group_id uuid, p_answers jsonb)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_request_id uuid;
  v_request public.community_group_join_requests%rowtype;
  v_policy text;
  v_max_members integer;
  v_count integer;
begin
  -- The existing validator locks the group and member rows, checks all
  -- required answers, and creates the request within this same transaction.
  v_request_id := public.request_community_group_join(p_group_id, p_answers);

  select g.join_policy, gt.max_members
    into v_policy, v_max_members
  from public.community_groups as g
  join public.community_group_types as gt on gt.id = g.group_type_id
  where g.id = p_group_id;
  if v_policy <> 'open' then
    raise exception 'this group requires leader approval or an invitation' using errcode = '42501';
  end if;

  select r.* into v_request
  from public.community_group_join_requests as r
  where r.id = v_request_id and r.status = 'pending'
  for update;
  if not found then
    raise exception 'the join request could not be confirmed' using errcode = '23505';
  end if;

  select count(*) into v_count
  from public.community_members as m
  where m.group_id = p_group_id;
  if v_count >= v_max_members then
    raise exception 'this group has reached capacity' using errcode = '23514';
  end if;

  update public.community_members as m
  set group_id = p_group_id
  where m.id = v_request.member_id and m.group_id is null;
  if not found then
    raise exception 'you already belong to a group in this community' using errcode = '23505';
  end if;

  update public.community_group_join_requests
  set status = 'approved', reviewed_at = now()
  where id = v_request_id;
  return v_request_id;
end;
$$;

revoke all on function public.create_community_group_with_policy(uuid, uuid, text, jsonb, jsonb, text) from public, anon, authenticated;
grant execute on function public.create_community_group_with_policy(uuid, uuid, text, jsonb, jsonb, text) to authenticated;
revoke all on function public.join_open_community_group(uuid, jsonb) from public, anon, authenticated;
grant execute on function public.join_open_community_group(uuid, jsonb) to authenticated;

notify pgrst, 'reload schema';

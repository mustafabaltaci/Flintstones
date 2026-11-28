create table public.community_group_invitations (
  id uuid primary key default gen_random_uuid(),
  group_id uuid not null references public.community_groups(id) on delete cascade,
  member_id uuid not null references public.community_members(id) on delete cascade,
  invited_by_member_id uuid not null references public.community_members(id) on delete cascade,
  status text not null default 'pending' check (status in ('pending', 'accepted', 'declined')),
  created_at timestamptz not null default now(),
  responded_at timestamptz,
  unique (group_id, member_id)
);

create index community_group_invitations_member_status_idx
  on public.community_group_invitations (member_id, status, created_at desc);

alter table public.community_group_invitations enable row level security;
revoke all on public.community_group_invitations from anon, authenticated;
grant select (id, group_id, member_id, invited_by_member_id, status, created_at, responded_at)
  on public.community_group_invitations to authenticated;

create or replace function private.is_group_invitation_recipient(p_member_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.community_members member
    where member.id = p_member_id and member.user_id = (select auth.uid())
  );
$$;
revoke all on function private.is_group_invitation_recipient(uuid) from public, anon, authenticated;
grant execute on function private.is_group_invitation_recipient(uuid) to authenticated;

create policy community_group_invitations_recipient_select
  on public.community_group_invitations for select to authenticated
  using (private.is_group_invitation_recipient(member_id));

create or replace function private.close_pending_group_invitations_after_join()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.group_id is null and new.group_id is not null then
    update public.community_group_invitations
    set status = 'declined', responded_at = now()
    where member_id = new.id and status = 'pending';
  end if;
  return new;
end;
$$;
revoke all on function private.close_pending_group_invitations_after_join() from public, anon, authenticated;

create trigger community_members_close_pending_group_invitations
  after update of group_id on public.community_members
  for each row execute function private.close_pending_group_invitations_after_join();

create or replace function public.send_community_group_invitation(p_group_id uuid, p_member_id uuid)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_group public.community_groups%rowtype;
  v_leader public.community_members%rowtype;
  v_member public.community_members%rowtype;
  v_type public.community_group_types%rowtype;
  v_member_count integer;
  v_invitation_id uuid;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  select group_row.* into v_group
  from public.community_groups group_row
  where group_row.id = p_group_id
  for update;
  if not found then
    raise exception 'group not found' using errcode = 'P0002';
  end if;

  select member.* into v_leader
  from public.community_members member
  where member.id = v_group.leader_member_id
    and member.user_id = v_user_id
    and member.group_id = v_group.id
  for update;
  if not found then
    raise exception 'only this group leader can invite members' using errcode = '42501';
  end if;

  select member.* into v_member
  from public.community_members member
  where member.id = p_member_id
    and member.community_id = v_group.community_id
  for update;
  if not found then
    raise exception 'community member not found' using errcode = 'P0002';
  end if;
  if v_member.id = v_leader.id then
    raise exception 'you cannot invite yourself' using errcode = '22023';
  end if;
  if v_member.group_id is not null then
    raise exception 'this person already belongs to a group' using errcode = '23505';
  end if;

  select group_type.* into v_type
  from public.community_group_types group_type
  where group_type.id = v_group.group_type_id;
  select count(*) into v_member_count
  from public.community_members member
  where member.group_id = v_group.id;
  if not v_group.is_open or v_member_count >= v_type.max_members then
    raise exception 'this group is not accepting members' using errcode = '23514';
  end if;

  insert into public.community_group_invitations as invitation
    (group_id, member_id, invited_by_member_id, status, created_at, responded_at)
  values (v_group.id, v_member.id, v_leader.id, 'pending', now(), null)
  on conflict (group_id, member_id) do update
    set invited_by_member_id = excluded.invited_by_member_id,
        status = 'pending',
        created_at = now(),
        responded_at = null
    where invitation.status <> 'pending'
  returning id into v_invitation_id;

  if v_invitation_id is null then
    select invitation.id into v_invitation_id
    from public.community_group_invitations invitation
    where invitation.group_id = v_group.id
      and invitation.member_id = v_member.id
      and invitation.status = 'pending';
  end if;
  return v_invitation_id;
end;
$$;

create or replace function public.respond_to_community_group_invitation(p_invitation_id uuid, p_community_id uuid, p_decision text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_group_id uuid;
  v_member_id uuid;
  v_invitation public.community_group_invitations%rowtype;
  v_group public.community_groups%rowtype;
  v_member public.community_members%rowtype;
  v_type public.community_group_types%rowtype;
  v_member_count integer;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if p_decision not in ('accepted', 'declined') then
    raise exception 'decision must be accepted or declined' using errcode = '22023';
  end if;

  select invitation.group_id, invitation.member_id
  into v_group_id, v_member_id
  from public.community_group_invitations invitation
  where invitation.id = p_invitation_id;
  if not found then
    raise exception 'invitation not found' using errcode = 'P0002';
  end if;

  select group_row.* into v_group
  from public.community_groups group_row
  where group_row.id = v_group_id and group_row.community_id = p_community_id
  for update;
  if not found then
    raise exception 'group not found' using errcode = 'P0002';
  end if;

  select member.* into v_member
  from public.community_members member
  where member.id = v_member_id
    and member.user_id = v_user_id
    and member.community_id = v_group.community_id
  for update;
  if not found then
    raise exception 'this invitation is not for you' using errcode = '42501';
  end if;

  select invitation.* into v_invitation
  from public.community_group_invitations invitation
  where invitation.id = p_invitation_id
    and invitation.group_id = v_group.id
    and invitation.member_id = v_member.id
  for update;
  if not found or v_invitation.status <> 'pending' then
    raise exception 'this invitation is no longer pending' using errcode = '22023';
  end if;

  if p_decision = 'declined' then
    update public.community_group_invitations
    set status = 'declined', responded_at = now()
    where id = v_invitation.id;
    return jsonb_build_object('id', v_invitation.id, 'status', 'declined');
  end if;

  if v_member.group_id is not null then
    raise exception 'you already belong to a group' using errcode = '23505';
  end if;
  select group_type.* into v_type
  from public.community_group_types group_type
  where group_type.id = v_group.group_type_id;
  select count(*) into v_member_count
  from public.community_members member
  where member.group_id = v_group.id;
  if not v_group.is_open or v_member_count >= v_type.max_members then
    raise exception 'this group is no longer accepting members' using errcode = '23514';
  end if;

  update public.community_group_invitations
  set status = 'accepted', responded_at = now()
  where id = v_invitation.id;
  update public.community_members set group_id = v_group.id where id = v_member.id;
  update public.community_group_join_requests
  set status = 'rejected', reviewed_at = now()
  where member_id = v_member.id and status = 'pending';

  return jsonb_build_object('id', v_invitation.id, 'status', 'accepted', 'groupId', v_group.id);
end;
$$;

revoke all on function public.send_community_group_invitation(uuid, uuid) from public, anon, authenticated;
grant execute on function public.send_community_group_invitation(uuid, uuid) to authenticated;
revoke all on function public.respond_to_community_group_invitation(uuid, uuid, text) from public, anon, authenticated;
grant execute on function public.respond_to_community_group_invitation(uuid, uuid, text) to authenticated;

notify pgrst, 'reload schema';

alter table public.community_group_join_requests
  drop constraint community_group_join_requests_status_check;

alter table public.community_group_join_requests
  add constraint community_group_join_requests_status_check
  check (status in ('pending', 'approved', 'rejected', 'cancelled'));

create or replace function public.sync_group_join_requests_after_invitation_acceptance()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if old.status = 'pending' and new.status = 'accepted' then
    update public.community_group_join_requests
    set status = 'approved', reviewed_at = now()
    where member_id = new.member_id
      and group_id = new.group_id
      and status = 'pending';

    update public.community_group_join_requests
    set status = 'cancelled', reviewed_at = now()
    where member_id = new.member_id
      and group_id <> new.group_id
      and status = 'pending';
  end if;
  return new;
end;
$$;

revoke all on function public.sync_group_join_requests_after_invitation_acceptance() from public, anon, authenticated;

create trigger community_group_invitation_sync_join_requests
after update of status on public.community_group_invitations
for each row
when (old.status is distinct from new.status)
execute function public.sync_group_join_requests_after_invitation_acceptance();

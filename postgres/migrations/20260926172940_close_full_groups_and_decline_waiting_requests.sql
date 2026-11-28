create or replace function public.close_group_when_capacity_reached()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_max_members integer;
  v_member_count integer;
begin
  if new.group_id is null then return new; end if;
  if tg_op = 'UPDATE' and new.group_id is not distinct from old.group_id then return new; end if;
  select gt.max_members into v_max_members
  from public.community_groups g
  join public.community_group_types gt on gt.id=g.group_type_id
  where g.id=new.group_id for update of g;
  if v_max_members is null then return new; end if;
  select count(*) into v_member_count from public.community_members m where m.group_id=new.group_id;
  if v_member_count >= v_max_members then
    update public.community_groups set is_open=false where id=new.group_id and is_open=true;
    update public.community_group_join_requests
    set status='rejected',reviewed_at=now()
    where group_id=new.group_id and status='pending' and member_id<>new.id;
  end if;
  return new;
end;
$$;
revoke all on function public.close_group_when_capacity_reached() from public, anon, authenticated;
drop trigger if exists community_members_close_full_group on public.community_members;
create trigger community_members_close_full_group
after insert or update of group_id on public.community_members
for each row execute function public.close_group_when_capacity_reached();
notify pgrst, 'reload schema';

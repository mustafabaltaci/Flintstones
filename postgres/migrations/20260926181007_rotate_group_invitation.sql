create or replace function public.rotate_community_group_invitation(p_community_id uuid, p_group_id uuid)
returns text
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_user_id uuid := (select auth.uid());
  v_token text;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;

  update public.community_groups as g
  set invite_token = replace(gen_random_uuid()::text, '-', '')
  where g.id = p_group_id
    and g.community_id = p_community_id
    and g.join_policy = 'invite'
    and (
      exists (select 1 from public.community_members as m where m.id = g.leader_member_id and m.user_id = v_user_id)
      or exists (select 1 from public.communities as c where c.id = g.community_id and c.owner_id = v_user_id)
    )
  returning g.invite_token into v_token;

  if v_token is null then
    raise exception 'group not found or invitation management is not allowed' using errcode = '42501';
  end if;

  return v_token;
end;
$$;

revoke all on function public.rotate_community_group_invitation(uuid, uuid) from public, anon, authenticated;
grant execute on function public.rotate_community_group_invitation(uuid, uuid) to authenticated;

notify pgrst, 'reload schema';

create or replace function public.rotate_community_invitation(p_community_id uuid)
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

  update public.communities as c
  set invite_token = replace(gen_random_uuid()::text, '-', ''),
      updated_at = now()
  where c.id = p_community_id and c.owner_id = v_user_id
  returning c.invite_token into v_token;

  if v_token is null then
    raise exception 'only the community owner can rotate its invitation' using errcode = '42501';
  end if;

  return v_token;
end;
$$;

revoke all on function public.rotate_community_invitation(uuid) from public, anon, authenticated;
grant execute on function public.rotate_community_invitation(uuid) to authenticated;

notify pgrst, 'reload schema';

create function public.delete_owned_community(p_community_id uuid)
returns void
language plpgsql security definer
set search_path = ''
as $$
declare
  v_actor uuid := (select auth.uid());
  v_banner_path text;
  v_banner_paths text[];
begin
  if v_actor is null then raise exception 'authentication required' using errcode = '42501'; end if;

  select c.banner_path into v_banner_path
  from public.communities c
  where c.id = p_community_id and c.owner_id = v_actor
  for update nowait;
  if not found then
    if exists (select 1 from public.communities c where c.id = p_community_id) then
      raise exception 'only the community owner can delete it' using errcode = '42501';
    end if;
    raise exception 'community not found' using errcode = 'P0002';
  end if;

  select array(
    select t.banner_path from public.community_group_types t
    where t.community_id = p_community_id and t.banner_path is not null
    union
    select v_banner_path where v_banner_path is not null
  ) into v_banner_paths;

  -- Group types use ON DELETE RESTRICT while their groups exist.
  delete from public.community_groups where community_id = p_community_id;
  delete from public.communities where id = p_community_id;

  -- Uploads can be reused by another community or group type in the same account.
  with assets as (
    select a.id, a.owner_id::text || '/' || a.id::text || '.webp' as path
    from auth.community_assets a
    where a.owner_id = v_actor
  )
  delete from auth.community_assets a using assets
  where a.id = assets.id and assets.path = any(v_banner_paths)
    and not exists (select 1 from public.communities c where c.banner_path = assets.path)
    and not exists (select 1 from public.community_group_types t where t.banner_path = assets.path);
end;
$$;

revoke all on function public.delete_owned_community(uuid) from public, anon, authenticated;
grant execute on function public.delete_owned_community(uuid) to authenticated;

notify pgrst, 'reload schema';

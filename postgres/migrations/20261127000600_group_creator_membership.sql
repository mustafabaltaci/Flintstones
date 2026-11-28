create function public.create_group_as_participant(
  p_community_id uuid, p_group_type_id uuid, p_name text,
  p_answers jsonb, p_extra_questions jsonb, p_join_policy text
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_group jsonb;
begin
  if p_join_policy is null or p_join_policy not in ('open','approval','invite') then
    raise exception 'choose a valid admission mode' using errcode = '22023';
  end if;

  -- The shared creator routine verifies membership and assigns the leader a seat.
  v_group := public.create_community_group(p_community_id, p_group_type_id, p_name, p_answers, p_extra_questions);
  update public.community_groups g set join_policy = p_join_policy
  where g.id = (v_group->>'id')::uuid and g.community_id = p_community_id;
  return v_group || jsonb_build_object('joinPolicy', p_join_policy);
end;
$$;

revoke all on function public.create_group_as_participant(uuid, uuid, text, jsonb, jsonb, text) from public;
grant execute on function public.create_group_as_participant(uuid, uuid, text, jsonb, jsonb, text) to authenticated;

notify pgrst, 'reload schema';

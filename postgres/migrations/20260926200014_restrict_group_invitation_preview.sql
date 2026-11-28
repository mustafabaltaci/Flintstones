-- Keep a group-only invite from disclosing an invite-only community credential.
-- Also ensure the public preview matches the active question versions accepted by the join RPC.
create or replace function public.get_group_invitation(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'id', g.id,
    'communityId', c.id,
    'communityName', c.name,
    'communityToken', case when c.access_policy = 'invite' then null else c.invite_token end,
    'groupName', g.name,
    'joinPolicy', g.join_policy,
    'isOpen', g.is_open,
    'groupType', jsonb_build_object(
      'id', gt.id,
      'name', gt.name,
      'min', gt.min_members,
      'max', gt.max_members,
      'valid', gt.valid_from,
      'icon', gt.icon,
      'color', gt.color
    ),
    'memberCount', (select count(*) from public.community_members m where m.group_id = g.id),
    'questions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', q.id,
        'label', q.label,
        'answer_type', q.answer_type,
        'options', q.options,
        'is_required', q.is_required,
        'sort_order', q.sort_order
      ) order by q.sort_order)
      from (
        select cq.id, cq.label, cq.answer_type, cq.options, cq.is_required, cq.sort_order
        from public.community_questions cq
        where cq.community_id = c.id
          and cq.group_type_id = gt.id
          and cq.audience = 'shared'
          and cq.is_active
        union all
        select gq.id, gq.label, gq.answer_type, gq.options, gq.is_required, gq.sort_order
        from public.community_group_questions gq
        where gq.group_id = g.id
      ) q
    ), '[]'::jsonb)
  )
  from public.community_groups g
  join public.communities c on c.id = g.community_id
  join public.community_group_types gt on gt.id = g.group_type_id
  where g.invite_token = p_token and g.join_policy = 'invite';
$$;

revoke all on function public.get_group_invitation(text) from public;
grant execute on function public.get_group_invitation(text) to anon, authenticated;
notify pgrst, 'reload schema';

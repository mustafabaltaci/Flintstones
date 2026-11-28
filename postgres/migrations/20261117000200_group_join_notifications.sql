create function auth.group_join_notification(actor_id uuid, request_id uuid, event text)
returns table (email text, locale text, actor_name text, group_name text, type_name text, community_name text, community_id uuid, request_version text)
language sql stable security definer
set search_path = ''
as $$
  select recipient.email, coalesce(profile.preferred_locale, recipient."preferredLocale"),
    case when event = 'requested' then applicant.display_name else leader.display_name end,
    team.name, group_type.name, community.name, community.id,
    coalesce(join_request.reviewed_at, join_request.created_at)::text
  from public.community_group_join_requests join_request
  join public.community_groups team on team.id = join_request.group_id
  join public.communities community on community.id = team.community_id
  join public.community_group_types group_type on group_type.id = team.group_type_id
  join public.community_members leader on leader.id = team.leader_member_id
  join public.community_members applicant on applicant.id = join_request.member_id
  join auth.users recipient on recipient.id =
    case when event = 'requested' then leader.user_id else applicant.user_id end
  left join public.account_profiles profile on profile.user_id = recipient.id
  where join_request.id = request_id
    and recipient."emailVerified"
    and (
      (event = 'requested' and join_request.status = 'pending' and applicant.user_id = actor_id)
      or (event in ('approved', 'rejected') and join_request.status = event and (
        leader.user_id = actor_id
        or community.owner_id = actor_id
        or exists (select from public.community_members manager
          where manager.community_id = community.id and manager.user_id = actor_id and manager.role = 'manager')
      ))
      or (event = 'approved' and join_request.status = 'approved' and team.join_policy = 'open'
        and applicant.user_id = actor_id and applicant.group_id = team.id)
      or (event = 'group-full' and join_request.status = 'rejected' and not team.is_open
        and (select count(*) from public.community_members member where member.group_id = team.id) >= group_type.max_members
        and (leader.user_id = actor_id or exists (select from public.community_members member
          where member.group_id = team.id and member.user_id = actor_id)))
    );
$$;
revoke all on function auth.group_join_notification(uuid, uuid, text) from public;
grant execute on function auth.group_join_notification(uuid, uuid, text) to birarada_account;

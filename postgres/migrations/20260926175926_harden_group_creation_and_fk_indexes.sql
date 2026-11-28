-- Group creation must go through the policy-aware wrapper. The wrapper is
-- SECURITY DEFINER and its owner retains permission to call this legacy core.
revoke all on function public.create_community_group(uuid, uuid, text, jsonb, jsonb)
  from public, anon, authenticated;

-- Index referencing columns used by joins, cascades, and leader/member lookups.
create index if not exists community_group_answers_group_id_idx
  on public.community_group_answers (group_id);
create index if not exists community_group_answers_question_id_idx
  on public.community_group_answers (question_id);
create index if not exists community_group_questions_created_by_member_id_idx
  on public.community_group_questions (created_by_member_id);
create index if not exists community_groups_leader_member_id_idx
  on public.community_groups (leader_member_id);
create index if not exists community_membership_requests_user_id_idx
  on public.community_membership_requests (user_id);

notify pgrst, 'reload schema';

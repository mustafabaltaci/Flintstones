create index communities_owner_id_idx
  on public.communities (owner_id);

create index community_questions_group_type_id_idx
  on public.community_questions (group_type_id);

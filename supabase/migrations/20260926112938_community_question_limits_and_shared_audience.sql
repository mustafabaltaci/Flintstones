-- Group-type questions are one shared set used during group creation and join requests.
alter table public.community_questions
  drop constraint community_questions_audience_check;
alter table public.community_questions
  add constraint community_questions_audience_check check (audience = 'shared');

-- A group type can define up to 50 baseline questions, numbered 0 through 49.
alter table public.community_questions
  drop constraint community_questions_sort_order_check;
alter table public.community_questions
  add constraint community_questions_sort_order_check check (sort_order between 0 and 49);

-- The community owner can allow up to 10 additional questions from a group creator.
alter table public.community_group_types
  drop constraint community_group_types_extra_question_limit_check;
alter table public.community_group_types
  add constraint community_group_types_extra_question_limit_check check (creator_extra_question_limit between 0 and 10);

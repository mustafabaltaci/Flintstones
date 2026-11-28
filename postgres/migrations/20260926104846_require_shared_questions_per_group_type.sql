alter table public.community_questions
  drop constraint community_question_audience_type;

alter table public.community_questions
  add constraint community_question_audience_type check (
    audience = 'shared' and group_type_id is not null
  );

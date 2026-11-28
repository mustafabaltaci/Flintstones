set local lock_timeout = '5s';

-- Keep the number stable after members delete or rename a group.
lock table public.community_groups in access exclusive mode;
alter table public.community_groups add column group_number bigint;
grant select (group_number) on public.community_groups to authenticated;

with numbered as (
  select id, row_number() over (partition by community_id order by created_at, id) as group_number
  from public.community_groups
)
update public.community_groups g
set group_number = numbered.group_number
from numbered
where numbered.id = g.id;

alter table public.community_groups
  alter column group_number set not null,
  add constraint community_groups_community_group_number_key unique (community_id, group_number);

create table private.community_group_counters (
  community_id uuid primary key references public.communities(id) on delete cascade,
  last_number bigint not null
);

insert into private.community_group_counters (community_id, last_number)
select community_id, max(group_number) from public.community_groups group by community_id;

create function private.assign_community_group_number()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  insert into private.community_group_counters as counter (community_id, last_number)
  values (new.community_id, 1)
  on conflict (community_id) do update set last_number = counter.last_number + 1
  returning last_number into new.group_number;
  return new;
end;
$$;

revoke all on function private.assign_community_group_number() from public;
create trigger assign_community_group_number
before insert on public.community_groups
for each row execute function private.assign_community_group_number();

-- Prospective members need the group's questions before applying.
drop policy community_group_questions_member_select on public.community_group_questions;
create policy community_group_questions_community_select
on public.community_group_questions for select to authenticated
using (exists (
  select 1 from public.community_groups g
  where g.id = community_group_questions.group_id and private.is_community_member(g.community_id)
));

-- The membership RPC checks identity without granting access to member account IDs.
drop policy community_group_join_requests_member_select on public.community_group_join_requests;
create policy community_group_join_requests_member_select
on public.community_group_join_requests for select to authenticated
using (exists (
  select 1
  from public.community_groups g
  cross join lateral public.get_my_community_membership(g.community_id) membership
  where g.id = community_group_join_requests.group_id
    and (
      private.is_community_manager(g.community_id)
      or membership.group_id = g.id
      or membership.member_id = g.leader_member_id
      or membership.member_id = community_group_join_requests.member_id
    )
));

CREATE OR REPLACE FUNCTION public.get_group_invitation(p_token text)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
  select jsonb_build_object(
    'id', g.id,
    'communityId', c.id,
    'communityName', c.name,
    'communityToken', case when c.access_policy = 'invite' then null else c.invite_token end,
    'groupName', g.name,
    'groupNumber', g.group_number,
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
$function$;

-- A leader can answer the same type's questions independently for each group.
alter table public.community_group_answers
  drop constraint community_group_answers_member_id_question_id_key,
  add constraint community_group_answers_group_member_question_key unique (group_id, member_id, question_id);

CREATE OR REPLACE FUNCTION public.create_community_group_with_policy(p_community_id uuid, p_group_type_id uuid, p_name text, p_answers jsonb, p_extra_questions jsonb, p_join_policy text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_user_id uuid := (select auth.uid());
  v_group jsonb;
  v_group_id uuid;
  v_is_manager boolean;
begin
  if v_user_id is null then raise exception 'authentication required' using errcode='42501'; end if;
  if p_join_policy not in ('open','approval','invite') then raise exception 'choose a valid admission mode' using errcode='22023'; end if;
  v_is_manager := private.is_community_manager(p_community_id);
  v_group := public.create_community_group(p_community_id,p_group_type_id,p_name,p_answers,p_extra_questions);
  v_group_id := (v_group->>'id')::uuid;
  update public.community_groups g set join_policy=p_join_policy
  where g.id=v_group_id and g.community_id=p_community_id and exists (
    select 1 from public.community_members m where m.id=g.leader_member_id and m.user_id=v_user_id
  );
  if not found then raise exception 'group creator could not be verified' using errcode='42501'; end if;
  if v_is_manager then
    update public.community_members set group_id=null where user_id=v_user_id and community_id=p_community_id;
    -- A manager creates and leads the group without taking a member seat.
    update public.community_groups set is_open=true where id=v_group_id;
  end if;
  return v_group || jsonb_build_object('joinPolicy',p_join_policy);
end;
$function$;

notify pgrst, 'reload schema';


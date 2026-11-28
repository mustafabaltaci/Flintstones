create table public.communities (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  invite_token text not null unique default replace(gen_random_uuid()::text, '-', ''),
  name text not null check (char_length(name) between 2 and 70),
  category text not null check (category in (
    'education', 'software_technology', 'sports', 'games_esports',
    'arts_music', 'work_careers', 'volunteering', 'events', 'other'
  )),
  setup_mode text not null default 'standard' check (setup_mode in ('standard', 'custom')),
  access_policy text not null default 'approval' check (access_policy in ('open', 'approval', 'invite')),
  banner_path text,
  background_color text not null default '#f0f3e9' check (background_color ~ '^#[0-9A-Fa-f]{6}$'),
  accent_color text not null default '#347a69' check (accent_color ~ '^#[0-9A-Fa-f]{6}$'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint communities_banner_path_owner check (
    banner_path is null or banner_path ~ ('^' || owner_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$')
  )
);

create table public.community_group_types (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  name text not null check (char_length(name) between 1 and 40),
  min_members smallint not null check (min_members between 1 and 100),
  max_members smallint not null check (max_members between 1 and 100),
  valid_from smallint not null check (valid_from between 1 and 100),
  naming_mode text not null default 'optional' check (naming_mode in ('optional', 'numbered')),
  icon text not null default '✳' check (icon in ('✳', '◈', '⌘', '⌂', '⚡', '◎')),
  color text not null default '#b8d8bd' check (color ~ '^#[0-9A-Fa-f]{6}$'),
  banner_path text,
  sort_order smallint not null default 0 check (sort_order between 0 and 20),
  created_at timestamptz not null default now(),
  constraint community_group_type_member_range check (min_members <= valid_from and valid_from <= max_members),
  constraint community_group_type_banner_path_owner check (
    banner_path is null or banner_path ~ ('^[0-9a-f-]{36}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$')
  ),
  unique (community_id, sort_order)
);

create table public.community_questions (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  group_type_id uuid references public.community_group_types(id) on delete cascade,
  audience text not null check (audience in ('profile', 'create_group', 'join_group')),
  label text not null check (char_length(label) between 1 and 160),
  answer_type text not null check (answer_type in ('short_text', 'single_choice', 'multi_choice', 'scale')),
  options jsonb not null default '[]'::jsonb check (jsonb_typeof(options) = 'array'),
  is_required boolean not null default false,
  sort_order smallint not null default 0 check (sort_order between 0 and 7),
  created_at timestamptz not null default now(),
  constraint community_question_audience_type check (
    (audience = 'profile' and group_type_id is null)
    or (audience in ('create_group', 'join_group') and group_type_id is not null)
  ),
  unique (community_id, group_type_id, audience, sort_order)
);

create table public.community_members (
  id uuid primary key default gen_random_uuid(),
  community_id uuid not null references public.communities(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  display_name text not null check (char_length(display_name) between 1 and 60),
  age_range text check (age_range is null or age_range in ('under_18', '18_24', '25_34', '35_44', '45_54', '55_plus')),
  note text check (note is null or char_length(note) <= 160),
  created_at timestamptz not null default now(),
  unique (community_id, user_id),
  constraint community_member_owner_role check (role <> 'owner' or user_id is not null)
);

create index community_group_types_community_order_idx on public.community_group_types (community_id, sort_order);
create index community_questions_community_audience_idx on public.community_questions (community_id, audience, sort_order);
create unique index community_questions_profile_order_uq on public.community_questions (community_id, sort_order)
  where group_type_id is null and audience = 'profile';
create index community_members_user_created_idx on public.community_members (user_id, created_at desc);

alter table public.communities enable row level security;
alter table public.community_group_types enable row level security;
alter table public.community_questions enable row level security;
alter table public.community_members enable row level security;

revoke all on public.communities, public.community_group_types, public.community_questions, public.community_members from anon, authenticated;
grant select, insert, update on public.communities to authenticated;
grant select, insert, update, delete on public.community_group_types to authenticated;
grant select, insert, update, delete on public.community_questions to authenticated;
grant select, insert, update on public.community_members to authenticated;

create policy communities_owner_select on public.communities
  for select to authenticated using (owner_id = (select auth.uid()));
create policy communities_owner_insert on public.communities
  for insert to authenticated with check (owner_id = (select auth.uid()));
create policy communities_owner_update on public.communities
  for update to authenticated using (owner_id = (select auth.uid())) with check (owner_id = (select auth.uid()));

create policy community_group_types_owner_select on public.community_group_types
  for select to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_group_types_owner_insert on public.community_group_types
  for insert to authenticated with check (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_group_types_owner_update on public.community_group_types
  for update to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  ) with check (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_group_types_owner_delete on public.community_group_types
  for delete to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );

create policy community_questions_owner_select on public.community_questions
  for select to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_questions_owner_insert on public.community_questions
  for insert to authenticated with check (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
    and (group_type_id is null or exists (
      select 1 from public.community_group_types gt where gt.id = group_type_id and gt.community_id = community_id
    ))
  );
create policy community_questions_owner_update on public.community_questions
  for update to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  ) with check (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
    and (group_type_id is null or exists (
      select 1 from public.community_group_types gt where gt.id = group_type_id and gt.community_id = community_id
    ))
  );
create policy community_questions_owner_delete on public.community_questions
  for delete to authenticated using (
    exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );

create policy community_members_owner_select on public.community_members
  for select to authenticated using (
    user_id = (select auth.uid())
    or exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_members_owner_insert on public.community_members
  for insert to authenticated with check (
    user_id = (select auth.uid())
    and role = 'owner'
    and exists (select 1 from public.communities c where c.id = community_id and c.owner_id = (select auth.uid()))
  );
create policy community_members_owner_update on public.community_members
  for update to authenticated using (user_id = (select auth.uid()) and role = 'owner')
  with check (user_id = (select auth.uid()) and role = 'owner');

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('community-assets', 'community-assets', true, 5242880, array['image/webp'])
on conflict (id) do nothing;

create policy community_assets_upload_own_folder on storage.objects
  for insert to authenticated with check (
    bucket_id = 'community-assets'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and lower(storage.filename(name)) ~ '^[0-9a-f-]{36}\.webp$'
  );
create policy community_assets_delete_own_folder on storage.objects
  for delete to authenticated using (
    bucket_id = 'community-assets'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

create or replace function public.create_community_setup(p_payload jsonb)
returns jsonb
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  v_user_id uuid := auth.uid();
  v_community_id uuid;
  v_invite_token text;
  v_group_id uuid;
  v_group_map jsonb := '{}'::jsonb;
  v_group jsonb;
  v_question jsonb;
  v_order smallint;
  v_group_type_id uuid;
  v_options jsonb;
  v_category text;
  v_name text;
begin
  if v_user_id is null then
    raise exception 'authentication required' using errcode = '42501';
  end if;
  if jsonb_typeof(p_payload) <> 'object' then
    raise exception 'invalid community payload' using errcode = '22023';
  end if;

  v_name := btrim(p_payload->>'name');
  v_category := p_payload->>'category';
  if v_name is null or char_length(v_name) not between 2 and 70 then
    raise exception 'community name must be 2–70 characters' using errcode = '22023';
  end if;
  if v_category not in ('education', 'software_technology', 'sports', 'games_esports', 'arts_music', 'work_careers', 'volunteering', 'events', 'other') then
    raise exception 'unsupported community category' using errcode = '22023';
  end if;
  if jsonb_typeof(p_payload->'groupTypes') <> 'array' then
    raise exception 'group types must be an array' using errcode = '22023';
  end if;
  if jsonb_array_length(p_payload->'groupTypes') not between 1 and 8 then
    raise exception 'a community needs between one and eight group types' using errcode = '22023';
  end if;
  if nullif(p_payload->>'bannerPath', '') is not null
     and nullif(p_payload->>'bannerPath', '') !~ ('^' || v_user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$') then
    raise exception 'invalid community banner path' using errcode = '22023';
  end if;

  insert into public.communities (owner_id, name, category, setup_mode, access_policy, banner_path, background_color, accent_color)
  values (
    v_user_id,
    v_name,
    v_category,
    coalesce(p_payload->>'setupMode', 'standard'),
    coalesce(p_payload->>'accessPolicy', 'approval'),
    nullif(p_payload->>'bannerPath', ''),
    coalesce(p_payload->>'backgroundColor', '#f0f3e9'),
    coalesce(p_payload->>'accentColor', '#347a69')
  )
  returning id, invite_token into v_community_id, v_invite_token;

  for v_group in
    select value from jsonb_array_elements(p_payload->'groupTypes') with ordinality as items(value, ordinality) order by ordinality
  loop
    if nullif(v_group->>'bannerPath', '') is not null
       and nullif(v_group->>'bannerPath', '') !~ ('^' || v_user_id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.webp$') then
      raise exception 'invalid group banner path' using errcode = '22023';
    end if;
    insert into public.community_group_types (
      community_id, name, min_members, max_members, valid_from, naming_mode, icon, color, banner_path, sort_order
    ) values (
      v_community_id,
      btrim(v_group->>'name'),
      (v_group->>'min')::smallint,
      (v_group->>'max')::smallint,
      (v_group->>'valid')::smallint,
      coalesce(v_group->>'naming', 'optional'),
      coalesce(v_group->>'icon', '✳'),
      coalesce(v_group->>'color', '#b8d8bd'),
      nullif(v_group->>'bannerPath', ''),
      ((v_group->>'order')::smallint)
    ) returning id into v_group_id;
    v_group_map := v_group_map || jsonb_build_object(v_group->>'clientId', v_group_id::text);
  end loop;

  if jsonb_typeof(p_payload->'questions') = 'array' then
    for v_question in select value from jsonb_array_elements(p_payload->'questions') loop
      v_order := coalesce((v_question->>'order')::smallint, 0);
      v_group_type_id := null;
      if v_question->>'audience' in ('create_group', 'join_group') then
        v_group_type_id := (v_group_map->>(v_question->>'groupClientId'))::uuid;
        if v_group_type_id is null then
          raise exception 'question references an unknown group type' using errcode = '22023';
        end if;
      end if;
      if v_question->>'answerType' in ('single_choice', 'multi_choice') then
        select coalesce(jsonb_agg(btrim(value)), '[]'::jsonb)
        into v_options
        from jsonb_array_elements_text(coalesce(v_question->'options', '[]'::jsonb)) as choices(value)
        where char_length(btrim(value)) between 1 and 80;
      else
        v_options := '[]'::jsonb;
      end if;
      insert into public.community_questions (
        community_id, group_type_id, audience, label, answer_type, options, is_required, sort_order
      ) values (
        v_community_id,
        v_group_type_id,
        v_question->>'audience',
        btrim(v_question->>'label'),
        v_question->>'answerType',
        v_options,
        coalesce((v_question->>'required')::boolean, false),
        v_order
      );
    end loop;
  end if;

  insert into public.community_members (community_id, user_id, role, display_name, age_range, note)
  values (
    v_community_id,
    v_user_id,
    'owner',
    btrim(p_payload->'ownerProfile'->>'displayName'),
    nullif(p_payload->'ownerProfile'->>'ageRange', ''),
    nullif(btrim(p_payload->'ownerProfile'->>'note'), '')
  );

  return jsonb_build_object('id', v_community_id, 'inviteToken', v_invite_token);
end;
$$;

revoke all on function public.create_community_setup(jsonb) from public, anon;
grant execute on function public.create_community_setup(jsonb) to authenticated;

create or replace function public.get_community_invitation(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = pg_catalog
as $$
  select jsonb_build_object(
    'id', c.id,
    'name', c.name,
    'category', c.category,
    'accessPolicy', c.access_policy,
    'bannerPath', c.banner_path,
    'backgroundColor', c.background_color,
    'accentColor', c.accent_color,
    'createdAt', c.created_at,
    'groupTypes', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', gt.id,
        'name', gt.name,
        'min', gt.min_members,
        'max', gt.max_members,
        'valid', gt.valid_from,
        'naming', gt.naming_mode,
        'icon', gt.icon,
        'color', gt.color,
        'bannerPath', gt.banner_path,
        'order', gt.sort_order
      ) order by gt.sort_order)
      from public.community_group_types gt where gt.community_id = c.id
    ), '[]'::jsonb)
  )
  from public.communities c
  where c.invite_token = p_token;
$$;

revoke all on function public.get_community_invitation(text) from public;
grant execute on function public.get_community_invitation(text) to anon, authenticated;

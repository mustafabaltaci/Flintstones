create table public.account_profiles (
  user_id uuid primary key references auth.users(id) on delete cascade,
  display_name text not null check (char_length(display_name) between 1 and 60),
  preferred_locale text not null default 'en' check (preferred_locale in ('en', 'tr')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.account_profiles enable row level security;
revoke all on public.account_profiles from anon, authenticated;
grant select, insert, update on public.account_profiles to authenticated;

create policy account_profiles_select_own on public.account_profiles
  for select to authenticated
  using (user_id = (select auth.uid()));

create policy account_profiles_insert_own on public.account_profiles
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy account_profiles_update_own on public.account_profiles
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

notify pgrst, 'reload schema';

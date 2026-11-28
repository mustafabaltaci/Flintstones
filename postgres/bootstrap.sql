\getenv account_password BIRARADA_ACCOUNT_PASSWORD
\getenv rest_password BIRARADA_REST_PASSWORD

select 'create role anon nologin' where not exists (select from pg_roles where rolname = 'anon') \gexec
select 'create role authenticated nologin' where not exists (select from pg_roles where rolname = 'authenticated') \gexec
select 'create role birarada_account login' where not exists (select from pg_roles where rolname = 'birarada_account') \gexec
select 'create role birarada_rest login noinherit' where not exists (select from pg_roles where rolname = 'birarada_rest') \gexec
alter role birarada_account password :'account_password';
alter role birarada_rest password :'rest_password';
grant anon, authenticated to birarada_rest;
revoke create on schema public from public;
grant usage on schema public to anon, authenticated;
alter default privileges revoke execute on functions from public;

create schema auth;
revoke all on schema auth from public;
grant usage on schema auth to anon, authenticated, birarada_account;

create function auth.uid()
returns uuid
language sql stable
set search_path = ''
as $$
  select (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')::uuid;
$$;
grant execute on function auth.uid() to anon, authenticated;

create table auth.users (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  email text not null unique,
  "emailVerified" boolean not null default false,
  image text,
  "preferredLocale" text not null default 'en' check ("preferredLocale" in ('en', 'tr')),
  "createdAt" timestamptz not null default now(),
  "updatedAt" timestamptz not null default now()
);

create table auth.session (
  id uuid primary key default gen_random_uuid(),
  "expiresAt" timestamptz not null,
  token text not null unique,
  "createdAt" timestamptz not null default now(),
  "updatedAt" timestamptz not null,
  "ipAddress" text,
  "userAgent" text,
  "userId" uuid not null references auth.users(id) on delete cascade
);
create index auth_session_user_idx on auth.session ("userId");
create index auth_session_expires_idx on auth.session ("expiresAt");

create table auth.account (
  id uuid primary key default gen_random_uuid(),
  "accountId" text not null,
  "providerId" text not null,
  "userId" uuid not null references auth.users(id) on delete cascade,
  "accessToken" text,
  "refreshToken" text,
  "idToken" text,
  "accessTokenExpiresAt" timestamptz,
  "refreshTokenExpiresAt" timestamptz,
  scope text,
  password text,
  "createdAt" timestamptz not null default now(),
  "updatedAt" timestamptz not null,
  unique ("providerId", "accountId")
);
create index auth_account_user_idx on auth.account ("userId");

create table auth.verification (
  id uuid primary key default gen_random_uuid(),
  identifier text not null,
  value text not null,
  "expiresAt" timestamptz not null,
  "createdAt" timestamptz not null default now(),
  "updatedAt" timestamptz not null default now()
);
create index auth_verification_identifier_idx on auth.verification (identifier);

create table auth.rate_limit (
  id uuid primary key default gen_random_uuid(),
  key text not null unique,
  count integer not null,
  "lastRequest" bigint not null
);
grant select, insert, update, delete on auth.users, auth.session, auth.account, auth.verification, auth.rate_limit to birarada_account;

-- Compatibility objects for reapplying the original migrations on plain PostgreSQL.
-- The application reads/writes assets in auth.community_assets.
create schema storage;
create table storage.buckets (
  id text primary key,
  name text not null,
  public boolean not null default false,
  file_size_limit bigint,
  allowed_mime_types text[]
);
create table storage.objects (
  id uuid primary key default gen_random_uuid(),
  bucket_id text references storage.buckets(id),
  name text not null
);
alter table storage.objects enable row level security;
create function storage.foldername(text) returns text[]
language sql immutable set search_path = '' as $$
  select (string_to_array($1, '/'))[1:cardinality(string_to_array($1, '/')) - 1];
$$;
create function storage.filename(text) returns text
language sql immutable set search_path = '' as $$
  select (string_to_array($1, '/'))[cardinality(string_to_array($1, '/'))];
$$;
create function public.rls_auto_enable() returns void
language sql set search_path = '' as $$ select null::void; $$;

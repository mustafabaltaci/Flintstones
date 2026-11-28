create table auth.community_assets (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references auth.users(id) on delete cascade,
  content bytea not null check (octet_length(content) between 1 and 5242880)
);
create index community_assets_owner_idx on auth.community_assets (owner_id);
grant select, insert, delete on auth.community_assets to birarada_account;

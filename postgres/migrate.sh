#!/bin/sh
set -eu

: "${DATABASE_URL:?Migration database URL required}"
: "${BIRARADA_ACCOUNT_PASSWORD:?Account database password required}"
: "${BIRARADA_REST_PASSWORD:?PostgREST database password required}"

cd "$(dirname "$0")/.."

{
  cat <<'SQL'
select pg_advisory_lock(612361184);
create schema if not exists birarada_migrations;
create table if not exists birarada_migrations.applied (name text primary key);
SQL

  for migration in postgres/bootstrap.sql postgres/migrations/*.sql; do
    # Match by filename so moving SQL files does not rerun previously applied migrations.
    printf '\\set migration_path %s\n\\set migration_filename %s\n' "$migration" "${migration##*/}"
    cat <<'SQL'
select not exists (
  select 1 from birarada_migrations.applied
  where regexp_replace(name, '^.*/', '') = :'migration_filename'
) as pending \gset
\if :pending
begin;
\i :migration_path
insert into birarada_migrations.applied values (:'migration_path');
commit;
\endif
SQL
  done
} | psql -X -q --set ON_ERROR_STOP=1 "$DATABASE_URL"

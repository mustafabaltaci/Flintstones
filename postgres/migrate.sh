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

  for migration in postgres/bootstrap.sql supabase/migrations/*.sql postgres/migrations/*.sql; do
    printf '\nselect not exists (select 1 from birarada_migrations.applied where name = '\''%s'\'') as pending \\gset\n' "$migration"
    printf '\\if :pending\nbegin;\n\\i %s\n' "$migration"
    printf 'insert into birarada_migrations.applied values ('\''%s'\'');\ncommit;\n\\endif\n' "$migration"
  done
} | psql -X -q --set ON_ERROR_STOP=1 "$DATABASE_URL"

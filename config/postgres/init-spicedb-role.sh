#!/usr/bin/env bash
# Creates the least-privilege SpiceDB database role and database on first init.
# Runs inside the PostgreSQL image during cluster initialization.

set -euo pipefail

app_user="${SPICEDB_POSTGRES_USER:?SPICEDB_POSTGRES_USER is required}"
app_db="${SPICEDB_POSTGRES_DB:?SPICEDB_POSTGRES_DB is required}"
admin_user="${POSTGRES_USER:?POSTGRES_USER is required}"
password_file="/run/secrets/spicedb_db_password"

if [[ ! -r "${password_file}" ]]; then
  echo "spicedb database password file is missing or unreadable" >&2
  exit 1
fi

app_password="$(tr -d '\n' < "${password_file}")"
if [[ -z "${app_password}" ]]; then
  echo "spicedb database password file is empty" >&2
  exit 1
fi

psql -v ON_ERROR_STOP=1 -U "${admin_user}" -d postgres << SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = '${app_user}') THEN
    CREATE ROLE "${app_user}" LOGIN PASSWORD '${app_password}' NOSUPERUSER NOCREATEDB NOCREATEROLE;
  ELSE
    ALTER ROLE "${app_user}" WITH LOGIN PASSWORD '${app_password}' NOSUPERUSER NOCREATEDB NOCREATEROLE;
  END IF;
END
\$\$;
SELECT 'CREATE DATABASE "${app_db}" OWNER "${app_user}"'
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = '${app_db}')\gexec
ALTER DATABASE "${app_db}" OWNER TO "${app_user}";
SQL

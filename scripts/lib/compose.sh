#!/usr/bin/env bash
# Docker Compose helpers.

# compose_project_name returns configured project name.
# Args: none
compose_project_name() {
  printf '%s' "${SPICEDB_PROJECT_NAME:-spicedb-validation-sdd}"
}

# compose_cmd runs docker compose with project config.
# Args: compose args...
compose_cmd() {
  require_cmd docker
  docker compose -f "${SPICEDB_REPO_ROOT}/compose.yaml" --env-file "${SPICEDB_ENV_FILE_EFFECTIVE}" "$@"
}

# write_service_env_files writes restricted service env files from secret files.
# The SpiceDB API key is delivered from a secret file into the server process
# environment (OVR-001) through the generated env file, never via CLI arguments.
# Args: none
write_service_env_files() {
  local db_name db_user uri migrate_env serve_env
  db_name="${SPICEDB_POSTGRES_DB:-spicedb}"
  db_user="${SPICEDB_POSTGRES_USER:-spicedb}"
  [[ -s "${SPICEDB_SECRETS}/spicedb_db_password" ]] || die 7 "Missing database password secret"
  [[ -s "${SPICEDB_SECRETS}/spicedb_api_key" ]] || die 7 "Missing SpiceDB API key secret"
  uri="postgres://${db_user}@postgres:5432/${db_name}?sslmode=verify-full&sslrootcert=/run/certs/ca.cert.pem&passfile=/run/secrets/pgpass"
  migrate_env="${SPICEDB_SECRETS}/spicedb_migrate.env"
  serve_env="${SPICEDB_SECRETS}/spicedb.env"
  umask 077
  {
    printf 'SPICEDB_DATASTORE_ENGINE=postgres\n'
    printf 'SPICEDB_DATASTORE_CONN_URI=%s\n' "${uri}"
    printf 'PGPASSFILE=/run/secrets/pgpass\n'
  } > "${migrate_env}"
  {
    printf 'SPICEDB_DATASTORE_ENGINE=postgres\n'
    printf 'SPICEDB_DATASTORE_CONN_URI=%s\n' "${uri}"
    printf 'PGPASSFILE=/run/secrets/pgpass\n'
    printf 'SPICEDB_GRPC_PRESHARED_KEY=%s\n' "$(tr -d '\n' < "${SPICEDB_SECRETS}/spicedb_api_key")"
    printf 'SPICEDB_GRPC_ADDR=:50051\n'
    printf 'SPICEDB_HTTP_ADDR=:8443\n'
    printf 'SPICEDB_GRPC_TLS_CERT_PATH=/run/certs/spicedb.cert.pem\n'
    printf 'SPICEDB_GRPC_TLS_KEY_PATH=/run/certs/spicedb.key.pem\n'
    printf 'SPICEDB_HTTP_TLS_CERT_PATH=/run/certs/spicedb.cert.pem\n'
    printf 'SPICEDB_HTTP_TLS_KEY_PATH=/run/certs/spicedb.key.pem\n'
    printf 'SPICEDB_TELEMETRY_ENDPOINT=\n'
  } > "${serve_env}"
  chmod 600 "${migrate_env}" "${serve_env}" || true
}

# compose_config_json renders the resolved compose configuration as JSON.
# Args: none
compose_config_json() {
  compose_cmd config --format json
}

# wait_for_postgres waits for postgres healthcheck.
# Args: timeout_seconds
wait_for_postgres() {
  local timeout="$1"
  local i admin_user admin_db
  admin_user="${SPICEDB_POSTGRES_ADMIN_USER:-postgres}"
  admin_db="${SPICEDB_POSTGRES_ADMIN_DB:-postgres}"
  for ((i = 0; i < timeout; i++)); do
    if compose_cmd exec -T postgres pg_isready -U "${admin_user}" -d "${admin_db}" > /dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# wait_for_spicedb waits for the SpiceDB HTTP health endpoint on loopback.
# Args: timeout_seconds
wait_for_spicedb() {
  local timeout="$1"
  local i addr port
  addr="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  port="${SPICEDB_HTTP_PORT:-8443}"
  for ((i = 0; i < timeout; i++)); do
    if curl -fsS --cacert "${SPICEDB_CERTS}/ca.cert.pem" \
      --resolve "spicedb:${port}:${addr}" "https://spicedb:${port}/healthz" > /dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# verify_project_ownership confirms running project resources carry the ownership label.
# Args: none
verify_project_ownership() {
  local project manifest
  project="$(compose_project_name)"
  manifest="$(manifest_file)"
  if [[ ! -r "${manifest}" ]]; then
    return 0
  fi
  local names name labels
  names="$(jq -r '.containers[]' "${manifest}" 2> /dev/null || true)"
  for name in ${names}; do
    if docker inspect "${name}" > /dev/null 2>&1; then
      labels="$(docker inspect -f '{{ index .Config.Labels "com.spicedb-validation.project" }}' "${name}" 2> /dev/null || true)"
      [[ "${labels}" == "${project}" ]] || return 1
    fi
  done
  local network
  network="$(jq -r '.network // empty' "${manifest}" 2> /dev/null || true)"
  if [[ -n "${network}" ]] && docker network inspect "${network}" > /dev/null 2>&1; then
    local net_label
    net_label="$(docker network inspect -f '{{ index .Labels "com.spicedb-validation.project" }}' "${network}" 2> /dev/null || true)"
    [[ "${net_label}" == "${project}" ]] || return 1
  fi
  return 0
}

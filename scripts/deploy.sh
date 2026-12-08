#!/usr/bin/env bash
# Deploys the standalone SpiceDB validation environment.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=scripts/lib/config.sh
source "${SCRIPT_DIR}/lib/config.sh"
# shellcheck source=scripts/lib/runtime.sh
source "${SCRIPT_DIR}/lib/runtime.sh"
# shellcheck source=scripts/lib/tls.sh
source "${SCRIPT_DIR}/lib/tls.sh"
# shellcheck source=scripts/lib/secrets.sh
source "${SCRIPT_DIR}/lib/secrets.sh"
# shellcheck source=scripts/lib/compose.sh
source "${SCRIPT_DIR}/lib/compose.sh"

SPICEDB_REPO_ROOT="${REPO_ROOT}"
SPICEDB_ENV_FILE_EFFECTIVE=""

# copy_runtime_config stages non-secret deployment config under SPICEDB_CONFIG.
# Args: none
copy_runtime_config() {
  mkdir -p "${SPICEDB_CONFIG}/postgres"
  cp "${REPO_ROOT}/config/postgres/pg_hba.conf" "${SPICEDB_CONFIG}/postgres/pg_hba.conf"
  cp "${REPO_ROOT}/config/postgres/init-spicedb-role.sh" "${SPICEDB_CONFIG}/postgres/init-spicedb-role.sh"
  chmod 600 "${SPICEDB_CONFIG}/postgres/pg_hba.conf" || true
  chmod 700 "${SPICEDB_CONFIG}/postgres/init-spicedb-role.sh" || true
}

# prepare_runtime materializes directories, secrets, TLS material, and state.
# Args: none
prepare_runtime() {
  ensure_runtime_dirs
  ensure_secrets
  write_pgpass_file "${SPICEDB_POSTGRES_DB:-spicedb}" "${SPICEDB_POSTGRES_USER:-spicedb}"
  write_service_env_files
  ensure_tls_materials
  verify_tls_files
  copy_runtime_config
  write_state
  write_resource_manifest
}

# check_prereqs verifies required commands before any mutation.
# Args: none
check_prereqs() {
  require_cmd docker
  require_cmd openssl
  require_cmd curl
  require_cmd jq
  docker compose version > /dev/null 2>&1 || die 127 "docker compose is required"
}

# main runs the deployment lifecycle.
# Args: CLI args
main() {
  parse_args "deploy.sh" "$@"
  SPICEDB_ENV_FILE_EFFECTIVE="${ENV_FILE}"
  check_prereqs
  load_and_validate_config "${ENV_FILE}"
  validate_runtime_location "${REPO_ROOT}"
  log_info "Validated configuration (runtime uid=${SPICEDB_RUNTIME_UID} gid=${SPICEDB_RUNTIME_GID})"
  prepare_runtime
  log_info "Starting PostgreSQL"
  compose_cmd up -d postgres
  wait_for_postgres 60 || {
    compose_cmd logs postgres | redact_stream >&2 || true
    die 8 "PostgreSQL did not become ready"
  }
  log_info "Running SpiceDB datastore migration"
  if ! compose_cmd run --rm --no-deps spicedb-migrate; then
    compose_cmd logs postgres spicedb-migrate | redact_stream >&2 || true
    die 9 "SpiceDB datastore migration failed"
  fi
  log_info "Starting SpiceDB"
  compose_cmd up -d spicedb
  wait_for_spicedb 60 || {
    compose_cmd logs spicedb | redact_stream >&2 || true
    die 10 "SpiceDB did not become ready"
  }
  log_info "Deployment ready (loopback only)"
}

main "$@"

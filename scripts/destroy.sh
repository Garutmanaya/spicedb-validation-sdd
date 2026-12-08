#!/usr/bin/env bash
# Destroys project-owned SpiceDB validation resources.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "${SCRIPT_DIR}/lib/common.sh"
# shellcheck source=scripts/lib/config.sh
source "${SCRIPT_DIR}/lib/config.sh"
# shellcheck source=scripts/lib/runtime.sh
source "${SCRIPT_DIR}/lib/runtime.sh"
# shellcheck source=scripts/lib/compose.sh
source "${SCRIPT_DIR}/lib/compose.sh"

SPICEDB_REPO_ROOT="${REPO_ROOT}"
SPICEDB_ENV_FILE_EFFECTIVE=""

# confirm_destroy requires explicit confirmation.
# Args: none
confirm_destroy() {
  if [[ "${DESTROY_CONFIRM}" != "true" ]]; then
    die 2 "Destructive action requires explicit confirmation: rerun with --yes"
  fi
}

# refuse_unowned_resources aborts when project-scoped resources are not owned.
# Args: none
refuse_unowned_resources() {
  local project labeled
  project="$(compose_project_name)"
  labeled="$(docker ps -a --filter "label=com.spicedb-validation.project=${project}" --format '{{.Names}}' 2> /dev/null || true)"
  if [[ -n "${labeled}" ]] && ! verify_project_ownership; then
    die 11 "Refusing to destroy resources that do not carry the expected ownership label"
  fi
}

# verify_no_owned_resources confirms project-labeled resources are gone.
# Args: none
verify_no_owned_resources() {
  local project remaining
  project="$(compose_project_name)"
  remaining="$(docker ps -a --filter "label=com.spicedb-validation.project=${project}" --format '{{.Names}}' 2> /dev/null || true)"
  [[ -z "${remaining}" ]] || die 12 "Project-labeled containers remain after destruction: ${remaining}"
  if docker network inspect "${project}_net" > /dev/null 2>&1; then
    die 12 "Project network remains after destruction: ${project}_net"
  fi
}

# safe_remove_runtime removes only validated runtime directories.
# Args: none
safe_remove_runtime() {
  local dir
  for dir in "${SPICEDB_CONFIG}" "${SPICEDB_CERTS}" "${SPICEDB_DATA}" "${SPICEDB_SECRETS}" "${SPICEDB_LOGS}" "${SPICEDB_REPORTS}" "${SPICEDB_STATE}" "${SPICEDB_TMP}"; do
    ensure_safe_runtime_target "${dir}"
    if [[ -d "${dir}" ]]; then
      rm -rf -- "${dir}"
    fi
  done
  ensure_safe_runtime_target "${SPICEDB_HOME}"
  if [[ -d "${SPICEDB_HOME}" ]]; then
    rmdir "${SPICEDB_HOME}" 2> /dev/null || true
  fi
}

# main runs the destruction lifecycle.
# Args: CLI args
main() {
  parse_args "destroy.sh" "$@"
  SPICEDB_ENV_FILE_EFFECTIVE="${ENV_FILE}"
  load_and_validate_config "${ENV_FILE}"
  validate_runtime_location "${REPO_ROOT}"
  confirm_destroy
  refuse_unowned_resources
  log_info "Destroying project-owned compose resources"
  compose_cmd down --remove-orphans --volumes || die 12 "Compose teardown failed"
  verify_no_owned_resources
  safe_remove_runtime
  log_info "Destroy completed for project-owned resources"
}

main "$@"

#!/usr/bin/env bash
# Validation scenario runner (invoked by verify.sh).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "${REPO_ROOT}/scripts/lib/common.sh"
# shellcheck source=scripts/lib/config.sh
source "${REPO_ROOT}/scripts/lib/config.sh"
# shellcheck source=scripts/lib/runtime.sh
source "${REPO_ROOT}/scripts/lib/runtime.sh"
# shellcheck source=scripts/lib/secrets.sh
source "${REPO_ROOT}/scripts/lib/secrets.sh"
# shellcheck source=scripts/lib/compose.sh
source "${REPO_ROOT}/scripts/lib/compose.sh"
# shellcheck source=scripts/lib/report.sh
source "${REPO_ROOT}/scripts/lib/report.sh"

SPICEDB_REPO_ROOT="${REPO_ROOT}"
SPICEDB_ENV_FILE_EFFECTIVE=""

usage_checks() {
  cat >&2 << USAGE
Usage: run_checks.sh --env-file /absolute/path/to/env
USAGE
}

zed_in_container() {
  local key
  key="$(tr -d '\n' < "${SPICEDB_SECRETS}/spicedb_api_key")"
  [[ -n "${key}" ]] || return 1
  compose_cmd exec -T spicedb zed --endpoint localhost:50051 --token "${key}" --certificate-path /run/certs/ca.cert.pem "$@"
}

run_case() {
  local id="$1" expected="$2"
  shift 2
  local out
  if out="$("$@" 2>&1)"; then
    report_record "${id}" "PASS" "${expected}" "${out//$'\n'/; }"
  else
    local rc=$?
    if [[ ${rc} -eq 20 ]]; then
      report_record "${id}" "BLOCKED" "${expected}" "${out//$'\n'/; }"
    else
      report_record "${id}" "FAIL" "${expected}" "${out//$'\n'/; }"
    fi
  fi
}

case_schema_load() {
  compose_cmd exec -T spicedb sh -c 'cat > /tmp/schema.zed' < "${REPO_ROOT}/schemas/authorization.zed"
  zed_in_container schema write /tmp/schema.zed > /dev/null
  printf 'schema loaded'
}

case_relationship_load() {
  # load base relationships using zed relationship create
  while IFS= read -r line || [[ -n "${line}" ]]; do
    [[ -z "${line}" ]] && continue
    :
  done < /dev/null
  # simple explicit creates for determinism
  zed_in_container relationship create organization:travel-mobility member user:user-a > /dev/null
  zed_in_container relationship create organization:travel-mobility member user:user-b > /dev/null
  zed_in_container relationship create organization:travel-mobility member user:user-c > /dev/null
  zed_in_container relationship create agent:travel-orchestrator organization organization:travel-mobility > /dev/null
  zed_in_container relationship create agent:airline-agent organization organization:travel-mobility > /dev/null
  zed_in_container relationship create agent:hotel-agent organization organization:travel-mobility > /dev/null
  zed_in_container relationship create agent:inventory-orchestrator organization organization:inventory-replenishment > /dev/null
  zed_in_container relationship create agent:supplier-agent organization organization:inventory-replenishment > /dev/null
  zed_in_container relationship create agent:airline-agent can_invoke agent:travel-orchestrator > /dev/null
  zed_in_container relationship create agent:hotel-agent can_invoke agent:travel-orchestrator > /dev/null
  zed_in_container relationship create agent:supplier-agent can_invoke agent:inventory-orchestrator > /dev/null
  zed_in_container relationship create airline_service:airline-search searcher user:user-a > /dev/null
  zed_in_container relationship create airline_service:airline-search searcher user:user-b > /dev/null
  zed_in_container relationship create airline_service:airline-search searcher user:user-c > /dev/null
  zed_in_container relationship create airline_service:airline-booking purchaser user:user-a > /dev/null
  zed_in_container relationship create airline_service:airline-booking purchaser user:user-b --caveat purchase_limit --caveat-context '{"max_cents":500000}' > /dev/null
  printf 'relationships loaded'
}

expect_permission() {
  local resource="$1" permission="$2" subject="$3" expected="$4"
  shift 4
  local out
  out="$(zed_in_container permission check "${resource}" "${permission}" "${subject}" "$@" 2>&1)" || true
  printf '%s' "${out}" | grep -Eqi "${expected}" || {
    printf 'expected %s got: %s' "${expected}" "${out}" >&2
    return 1
  }
  printf '%s' "${out}" | tr '\n' ' '
}

case_agent_same_org() { expect_permission "agent:airline-agent" "invoke" "agent:travel-orchestrator" "true|allowed|has_permission"; }
case_agent_cross_org_denied() { expect_permission "agent:supplier-agent" "invoke" "agent:travel-orchestrator" "false|denied|no_permission"; }
case_user_search_a() { expect_permission "airline_service:airline-search" "search" "user:user-a" "true|allowed|has_permission"; }
case_user_search_b() { expect_permission "airline_service:airline-search" "search" "user:user-b" "true|allowed|has_permission"; }
case_user_search_c() { expect_permission "airline_service:airline-search" "search" "user:user-c" "true|allowed|has_permission"; }
case_user_a_purchase() { expect_permission "airline_service:airline-booking" "purchase" "user:user-a" "true|allowed|has_permission"; }
case_user_c_purchase_denied() { expect_permission "airline_service:airline-booking" "purchase" "user:user-c" "false|denied|no_permission"; }
case_user_b_purchase_ok() { expect_permission "airline_service:airline-booking" "purchase" "user:user-b" "true|allowed|has_permission" --caveat-context '{"amount_cents":500000}'; }
case_user_b_purchase_over() { expect_permission "airline_service:airline-booking" "purchase" "user:user-b" "false|denied|no_permission" --caveat-context '{"amount_cents":500001}'; }

main() {
  local env_file=""
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --env-file)
      env_file="$2"
      shift 2
      ;;
    -h | --help)
      usage_checks
      exit 0
      ;;
    *) die 2 "Unknown argument: $1" ;;
    esac
  done
  [[ -n "${env_file}" ]] || die 2 "--env-file is required"
  SPICEDB_ENV_FILE_EFFECTIVE="${env_file}"
  load_and_validate_config "${env_file}"
  secret_paths
  if ! docker info > /dev/null 2>&1; then
    die 20 "docker daemon not accessible"
  fi
  report_init "${SPICEDB_REPORTS}"
  run_case "schema.load" "schema loads" case_schema_load
  run_case "rels.load" "base relationships load" case_relationship_load
  run_case "agent.same_org" "same-org invoke allowed" case_agent_same_org
  run_case "agent.cross_org_denied" "cross-org invoke denied by default" case_agent_cross_org_denied
  run_case "user.search.a" "user-a can search" case_user_search_a
  run_case "user.search.b" "user-b can search" case_user_search_b
  run_case "user.search.c" "user-c can search" case_user_search_c
  run_case "user.purchase.a" "user-a purchase allowed" case_user_a_purchase
  run_case "user.purchase.c_denied" "user-c purchase denied" case_user_c_purchase_denied
  run_case "user.purchase.b_ok" "user-b purchase at limit allowed" case_user_b_purchase_ok
  run_case "user.purchase.b_over" "user-b purchase over limit denied" case_user_b_purchase_over
  report_summary
}

main "$@"

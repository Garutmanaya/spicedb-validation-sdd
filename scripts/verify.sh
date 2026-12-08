#!/usr/bin/env bash
# shellcheck disable=SC2329
# Single verification entrypoint for phase1-spicedb-validation.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
SPICEDB_REPO_ROOT="${REPO_ROOT}"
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
# shellcheck source=scripts/lib/api.sh
source "${SCRIPT_DIR}/lib/api.sh"
# shellcheck source=scripts/lib/report.sh
source "${SCRIPT_DIR}/lib/report.sh"
# shellcheck source=scripts/lib/scenarios.sh
source "${SCRIPT_DIR}/lib/scenarios.sh"

SPICEDB_ENV_FILE_EFFECTIVE=""

REPORT_FILE=""
RESULTS_TSV=""
REPORT_JSON=""
REPORT_MD=""
META_TSV=""
BENCHMARK_FILE=""

# cleanup tears down isolated test resources and client material.
cleanup() {
  api_cleanup || true
  cleanup_isolated || true
}

# record_result records a case result with redaction.
# Args: id status expected actual
record_result() {
  local id="$1" status="$2" expected="$3" actual="$4" redacted
  if ! redacted="$(printf '%s' "${actual}" | report_redact 2> /dev/null)"; then
    status="FAIL"
    redacted="Redaction failed; diagnostic output withheld"
  fi
  report_record "${id}" "${status}" "${expected}" "${redacted}"
}

# run_case executes a case function and records PASS/FAIL/BLOCKED.
# Args: id expected function [args...]
run_case() {
  local id="$1" expected="$2"
  shift 2
  local out rc
  set +e
  out="$("$@" 2>&1)"
  rc=$?
  set -e
  if [[ ${rc} -eq 0 ]]; then
    record_result "${id}" "PASS" "${expected}" "${out}"
  elif [[ ${rc} -eq 20 ]]; then
    record_result "${id}" "BLOCKED" "${expected}" "${out}"
  else
    record_result "${id}" "FAIL" "${expected}" "${out:-exit ${rc}}"
  fi
  return 0
}

# run_inline executes a case in the current shell so state is preserved.
# Args: id expected function [args...]
run_inline() {
  local id="$1" expected="$2"
  shift 2
  local tmp out rc
  tmp="${SPICEDB_TMP}/inline-$$.out"
  set +e
  "$@" > "${tmp}" 2>&1
  rc=$?
  set -e
  out="$(cat "${tmp}" 2> /dev/null || true)"
  rm -f "${tmp}"
  if [[ ${rc} -eq 0 ]]; then
    record_result "${id}" "PASS" "${expected}" "${out}"
  elif [[ ${rc} -eq 20 ]]; then
    record_result "${id}" "BLOCKED" "${expected}" "${out}"
  else
    record_result "${id}" "FAIL" "${expected}" "${out:-exit ${rc}}"
  fi
  return 0
}

# collect_metadata records runtime and component context.
# Args: none
collect_metadata() {
  local docker_version spicedb_image postgres_image
  report_meta "generated_utc" "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  report_meta "repo" "${REPO_ROOT}"
  report_meta "env_file" "${SPICEDB_ENV_FILE_EFFECTIVE}"
  report_meta "runtime_uid_gid" "$(id -u):$(id -g)"
  report_meta "kernel" "$(uname -srm)"
  report_meta "cpu_model" "$(awk -F': ' '/model name/{print $2; exit}' /proc/cpuinfo 2> /dev/null || printf unknown)"
  report_meta "cpu_count" "$(nproc 2> /dev/null || printf unknown)"
  report_meta "memory_total_kb" "$(awk '/MemTotal/{print $2}' /proc/meminfo 2> /dev/null || printf unknown)"
  docker_version="$(docker version --format '{{.Server.Version}}' 2> /dev/null || printf unknown)"
  report_meta "docker_server" "${docker_version}"
  spicedb_image="$(docker image inspect authzed/spicedb:v1.57.0 --format '{{index .RepoDigests 0}}' 2> /dev/null || printf authzed/spicedb:v1.57.0)"
  postgres_image="$(docker image inspect postgres:17.12 --format '{{index .RepoDigests 0}}' 2> /dev/null || printf postgres:17.12)"
  report_meta "spicedb_image" "${spicedb_image}"
  report_meta "postgres_image" "${postgres_image}"
  report_meta "dataset_relationships" "$(jq '.relationships | length' "${RELATIONSHIPS_FILE}" 2> /dev/null || printf unknown)"
  report_meta "dataset_agents" "$(jq '.agents | length' "${IDENTITIES_FILE}" 2> /dev/null || printf unknown)"
  report_meta "dataset_users" "$(jq '.users | length' "${IDENTITIES_FILE}" 2> /dev/null || printf unknown)"
}

# case_runtime_dirs verifies runtime directory least privilege.
case_runtime_dirs() {
  local mode
  ensure_runtime_dirs
  mode="$(stat -c '%a' "${SPICEDB_SECRETS}")"
  [[ "${mode}" == "700" ]] || {
    printf 'secrets dir mode %s' "${mode}"
    return 1
  }
  mode="$(stat -c '%a' "${SPICEDB_CONFIG}")"
  [[ "${mode}" == "755" ]] || {
    printf 'config dir mode %s' "${mode}"
    return 1
  }
  printf 'runtime directories present with least-privilege modes'
}

# case_env_contract validates the documented env contract.
case_env_contract() {
  local var missing=0
  for var in "${SPICEDB_REQUIRED_VARS[@]}"; do
    if ! grep -Eq "^${var}=" "${REPO_ROOT}/.env.example"; then
      printf 'missing %s from .env.example; ' "${var}"
      missing=1
    fi
  done
  [[ ${missing} -eq 0 ]] || return 1
  printf 'all required variables documented in .env.example'
}

# case_bash_syntax runs bash -n against all shell sources.
case_bash_syntax() {
  local file count=0
  while IFS= read -r file; do
    bash -n "${file}" || return 1
    count=$((count + 1))
  done < <(find "${REPO_ROOT}" -path "${REPO_ROOT}/.git" -prune -o -type f -name '*.sh' -print)
  printf 'bash -n passed for %s files' "${count}"
}

# case_shellcheck runs ShellCheck against all shell sources.
case_shellcheck() {
  require_cmd shellcheck || return 20
  local files
  mapfile -t files < <(find "${REPO_ROOT}" -path "${REPO_ROOT}/.git" -prune -o -type f -name '*.sh' -print)
  shellcheck -x "${files[@]}" || return 1
  printf 'ShellCheck passed for %s files' "${#files[@]}"
}

# case_shfmt verifies shell formatting.
case_shfmt() {
  require_cmd shfmt || return 20
  local files
  mapfile -t files < <(find "${REPO_ROOT}" -path "${REPO_ROOT}/.git" -prune -o -type f -name '*.sh' -print)
  shfmt -d -i 2 -sr "${files[@]}" || return 1
  printf 'shfmt check passed for %s files' "${#files[@]}"
}

# case_python_quality runs applicable Python checks.
case_python_quality() {
  local files
  mapfile -t files < <(find "${REPO_ROOT}" -path "${REPO_ROOT}/.git" -prune -o -type f -name '*.py' -print)
  if [[ ${#files[@]} -eq 0 ]]; then
    printf 'no Python sources present'
    return 0
  fi
  python3 -m py_compile "${files[@]}" || return 1
  if command -v ruff > /dev/null 2>&1; then
    ruff check "${files[@]}" || return 1
  fi
  printf 'Python checks passed for %s files' "${#files[@]}"
}

# case_compose_static validates resolved compose security and pinning.
case_compose_static() {
  local cfg
  cfg="$(compose_config_json)" || {
    printf 'compose config failed'
    return 1
  }
  jq -e '.services.spicedb.image | contains("authzed/spicedb:v1.57.0")' <<< "${cfg}" > /dev/null || {
    printf 'SpiceDB image not pinned'
    return 1
  }
  jq -e '.services.postgres.image | contains("postgres:17.12")' <<< "${cfg}" > /dev/null || {
    printf 'PostgreSQL image not pinned'
    return 1
  }
  jq -e '.services["spicedb-migrate"].command == ["datastore","migrate","head"]' <<< "${cfg}" > /dev/null || {
    printf 'migration command is not version-correct'
    return 1
  }
  jq -e '.services.spicedb.user == ((env.SPICEDB_RUNTIME_UID // "") + ":" + (env.SPICEDB_RUNTIME_GID // ""))' <<< "${cfg}" > /dev/null || {
    printf 'services do not run as the invoking runtime uid/gid'
    return 1
  }
  jq -e '.services.spicedb.environment.SPICEDB_GRPC_PRESHARED_KEY != null' <<< "${cfg}" > /dev/null || {
    printf 'SpiceDB API key env delivery not configured'
    return 1
  }
  jq -e '.services.spicedb.environment.SPICEDB_DATASTORE_CONN_URI | contains("sslmode=verify-full")' <<< "${cfg}" > /dev/null || {
    printf 'SpiceDB datastore DSN is not verify-full'
    return 1
  }
  jq -e '(.services.postgres.ports // []) | length == 0' <<< "${cfg}" > /dev/null || {
    printf 'PostgreSQL publishes ports'
    return 1
  }
  jq -e '[.services[].volumes[]? | (.source // empty)] | map(select(endswith("ca.key.pem"))) | length == 0' <<< "${cfg}" > /dev/null || {
    printf 'CA private key is mounted'
    return 1
  }
  if jq -r '.services.spicedb.command | tostring' <<< "${cfg}" | stdin_contains_secret "${SPICEDB_SECRETS}/spicedb_api_key"; then :; else
    printf 'API key appears in rendered command'
    return 1
  fi
  printf 'compose renders pinned images, uid mapping, env_file delivery, loopback ports, and no CA key mount'
}

# ensure_deployment ensures a healthy stack exists for live checks.
ensure_deployment() {
  if wait_for_spicedb 3; then
    printf 'existing deployment is healthy'
    return 0
  fi
  if ! "${REPO_ROOT}/scripts/deploy.sh" --env-file "${SPICEDB_ENV_FILE_EFFECTIVE}" > "${SPICEDB_TMP}/verify-deploy.log" 2>&1; then
    printf 'deploy failed: %s' "$(tail -n 8 "${SPICEDB_TMP}/verify-deploy.log")"
    return 1
  fi
  wait_for_spicedb 60 || {
    printf 'deployed stack did not become ready'
    return 1
  }
  printf 'deployment completed and ready'
}

# case_deploy_ready verifies readiness after deployment.
case_deploy_ready() {
  wait_for_spicedb 60 || return 1
  printf 'SpiceDB HTTPS health endpoint ready'
}

# case_service_status verifies required services are running.
case_service_status() {
  local services
  services="$(compose_cmd ps --status running --services 2> /dev/null)" || return 1
  grep -qx postgres <<< "${services}" || {
    printf 'postgres not running'
    return 1
  }
  grep -qx spicedb <<< "${services}" || {
    printf 'spicedb not running'
    return 1
  }
  printf 'postgres and spicedb running'
}

# benchmark_body_file builds a benchmark check request body.
# Args: output_path
benchmark_body_file() {
  local output="$1"
  jq -cn '{resource:{object_type:"airline_service",object_id:"airline-search"},permission:"search",subject:{object:{object_type:"user",object_id:"user-a"}},consistency:{fully_consistent:true}}' > "${output}"
}

# benchmark_run executes warmup and measured requests.
# Args: requests concurrency warmup output_file
benchmark_run() {
  local requests="$1" concurrency="$2" warmup="$3" output="$4"
  local ca port addr header body script
  ca="${SPICEDB_CERTS}/ca.cert.pem"
  port="${SPICEDB_HTTP_PORT:-8443}"
  addr="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  header="${API_AUTH_HEADER_FILE}"
  body="${SPICEDB_TMP}/bench-body.json"
  benchmark_body_file "${body}"
  # shellcheck disable=SC2016
  script='curl -sS -o /dev/null --max-time 10 --cacert "$1" --resolve "spicedb:$2:$3" -H "@$4" -H "content-type: application/json" --data-binary "@$5" -w "%{http_code} %{time_total}\n" "https://spicedb:$2/v1/permissions/check"'
  if [[ ${warmup} -gt 0 ]]; then
    seq 1 "${warmup}" | xargs -P "${concurrency}" -n1 bash -c "${script}" _ "${ca}" "${port}" "${addr}" "${header}" "${body}" > /dev/null 2>&1 || true
  fi
  seq 1 "${requests}" | xargs -P "${concurrency}" -n1 bash -c "${script}" _ "${ca}" "${port}" "${addr}" "${header}" "${body}" > "${output}" 2> "${output}.err" || true
}

# run_benchmark measures throughput and latency and writes benchmark evidence.
# Args: none
run_benchmark() {
  if [[ "${SKIP_BENCHMARK}" == "true" ]]; then
    printf 'Benchmark skipped by flag.\n' > "${BENCHMARK_FILE}"
    record_result "benchmark.run" "PASS" "benchmark executes or is explicitly skipped" "skipped by --skip-benchmark"
    return 0
  fi
  local requests concurrency warmup output start end wall errors=0
  requests="${BENCHMARK_REQUESTS}"
  concurrency="${BENCHMARK_CONCURRENCY}"
  warmup="${BENCHMARK_WARMUP}"
  [[ "${requests}" =~ ^[1-9][0-9]*$ ]] || {
    record_result "benchmark.run" "FAIL" "valid benchmark request count" "invalid --benchmark-requests"
    return 0
  }
  [[ "${concurrency}" =~ ^[1-9][0-9]*$ ]] || {
    record_result "benchmark.run" "FAIL" "valid benchmark concurrency" "invalid --benchmark-concurrency"
    return 0
  }
  [[ "${warmup}" =~ ^[0-9]+$ ]] || {
    record_result "benchmark.run" "FAIL" "valid benchmark warmup" "invalid --benchmark-warmup"
    return 0
  }
  output="${SPICEDB_TMP}/bench-results.txt"
  start="$(now_seconds)"
  benchmark_run "${requests}" "${concurrency}" "${warmup}" "${output}"
  end="$(now_seconds)"
  wall="$(python3 -c 'import sys; print(max(float(sys.argv[2])-float(sys.argv[1]),0.000001))' "${start}" "${end}")"
  errors="$(awk '$1 != "200"{c++} END{print c+0}' "${output}")"
  python3 - "${output}" "${BENCHMARK_FILE}" "${requests}" "${concurrency}" "${warmup}" "${wall}" "${errors}" << 'PY'
import sys
results_path, out_path, requests, concurrency, warmup, wall, errors = sys.argv[1:8]
latencies=[]
codes=[]
with open(results_path, encoding="utf-8", errors="ignore") as handle:
    for line in handle:
        parts=line.split()
        if len(parts) >= 2:
            codes.append(parts[0])
            try:
                latencies.append(float(parts[1]))
            except ValueError:
                pass
latencies.sort()
def pct(p):
    if not latencies:
        return 0.0
    if len(latencies) == 1:
        return latencies[0]
    idx=(len(latencies)-1)*p
    lower=int(idx)
    upper=min(lower+1, len(latencies)-1)
    frac=idx-lower
    return latencies[lower]*(1-frac)+latencies[upper]*frac
throughput=float(requests)/float(wall)
success=sum(1 for c in codes if c == "200")
lines=[]
lines.append("Benchmark context:")
lines.append(f"- requests: {requests}")
lines.append(f"- concurrency: {concurrency}")
lines.append(f"- warmup_requests: {warmup}")
lines.append(f"- consistency_mode: fully_consistent")
lines.append(f"- duration_seconds: {float(wall):.6f}")
lines.append(f"- dataset_relationships: {__import__('os').environ.get('BENCH_DATASET','unknown')}")
lines.append(f"- hardware: {__import__('os').environ.get('BENCH_HARDWARE','unknown')}")
lines.append(f"- errors: {errors} (successful_200={success}, samples={len(latencies)})")
lines.append("")
lines.append("| Metric | Value |")
lines.append("| --- | --- |")
lines.append(f"| Throughput (req/s) | {throughput:.2f} |")
lines.append(f"| Latency p50 (s) | {pct(0.50):.6f} |")
lines.append(f"| Latency p95 (s) | {pct(0.95):.6f} |")
lines.append(f"| Latency p99 (s) | {pct(0.99):.6f} |")
lines.append("")
lines.append("No thresholds are defined; values are observational.")
with open(out_path, "w", encoding="utf-8") as handle:
    handle.write("\n".join(lines) + "\n")
PY
  if [[ "${errors}" -eq 0 ]]; then
    record_result "benchmark.run" "PASS" "benchmark records throughput and latency without thresholds" "requests=${requests} concurrency=${concurrency} wall=${wall}s errors=0"
  else
    record_result "benchmark.run" "FAIL" "benchmark completes without request errors" "errors=${errors} wall=${wall}s"
  fi
}

# main orchestrates static checks, deployment, live suites, and reporting.
# Args: CLI args
main() {
  parse_args "verify.sh" "$@"
  SPICEDB_ENV_FILE_EFFECTIVE="${ENV_FILE}"
  require_cmd docker
  require_cmd jq
  require_cmd curl
  require_cmd python3
  require_cmd openssl
  load_and_validate_config "${ENV_FILE}"
  validate_runtime_location "${REPO_ROOT}"
  secret_paths
  ensure_runtime_dirs
  report_init "${SPICEDB_REPORTS}"
  trap cleanup EXIT
  collect_metadata
  BENCH_DATASET="$(jq '.relationships | length' "${RELATIONSHIPS_FILE}" 2> /dev/null || printf unknown)"
  BENCH_HARDWARE="$(nproc 2> /dev/null || printf unknown)vcpu/$(awk '/MemTotal/{printf "%dMB", $2/1024}' /proc/meminfo 2> /dev/null || printf unknown)/$(uname -sm)"
  export BENCH_DATASET BENCH_HARDWARE

  run_case "config.env" "external env loads and validates" case_env_contract
  run_case "config.negative_paths" "unsafe and incomplete configuration rejected" bash "${REPO_ROOT}/tests/shell/test_config.sh"
  run_case "runtime.bootstrap" "runtime bootstrap is idempotent and restricted" bash "${REPO_ROOT}/tests/shell/test_runtime.sh"
  run_case "secrets.redaction" "redaction does not expose secrets in process arguments" bash "${REPO_ROOT}/tests/shell/test_secrets.sh"
  run_case "quality.bash_n" "bash -n passes" case_bash_syntax
  run_case "quality.shellcheck" "ShellCheck passes" case_shellcheck
  run_case "quality.shfmt" "shfmt formatting passes" case_shfmt
  run_case "quality.python" "applicable Python checks pass" case_python_quality
  run_case "runtime.dirs" "runtime directories exist with least privilege" case_runtime_dirs
  run_case "deploy.ready" "deployment becomes ready" ensure_deployment
  run_case "compose.static" "compose renders secure pinned configuration" case_compose_static
  run_case "deploy.services" "postgres and spicedb are running" case_service_status
  run_case "deploy.ready_check" "readiness endpoint responds" case_deploy_ready
  run_case "migration.completed" "migration exits 0 before serving" case_migration_completed
  run_case "versions" "SpiceDB 1.57.0 and PostgreSQL 17.12" case_versions

  api_init
  run_case "schema.load" "schema loads" case_schema_load
  run_case "relationships.load" "base relationships load" case_relationships_load

  run_case "agent.identities" "known agents and org ownership" case_agent_identities
  run_case "agent.same_org.airline" "travel orchestrator invokes airline agent" case_agent_same_org_travel_airline
  run_case "agent.same_org.hotel" "travel orchestrator invokes hotel agent" case_agent_same_org_travel_hotel
  run_case "agent.same_org.supplier" "inventory orchestrator invokes supplier agent" case_agent_same_org_inventory_supplier
  run_case "agent.cross_org.denied" "cross-org invocation denied by default" case_agent_cross_org_denied
  run_case "agent.unknown" "unknown agent identity denied" case_unknown_identity_denied
  run_inline "agent.cross_grant.setup" "explicit cross-org grant created" setup_agent_cross_grant
  run_case "agent.explicit_grant" "explicit grant allows invocation" case_agent_explicit_grant
  run_case "agent.not_reciprocal" "grant is not reciprocal" case_agent_not_reciprocal
  run_case "agent.not_transitive" "grant is not transitive" case_agent_not_transitive
  run_case "agent.dynamic_revoke" "revocation applies without restart" case_agent_dynamic_revoke

  run_case "user.search_all" "all users can search" case_user_search_all
  run_case "user.a_purchase" "user-a purchase allowed" case_user_a_purchase
  run_case "user.b_at_limit" "user-b at 500000 cents allowed" case_user_b_at_limit
  run_case "user.b_over_limit" "user-b at 500001 cents denied" case_user_b_over_limit
  run_case "user.b_conditional" "missing amount is conditional, not allow" case_user_b_conditional
  run_case "user.b_zero" "zero amount not authorized" case_user_b_zero
  run_case "user.b_negative" "negative amount not authorized" case_user_b_negative
  run_case "user.b_malformed" "malformed amount rejected" case_user_b_malformed
  run_case "user.b_currency" "unsupported currency not authorized" case_user_b_unsupported_currency
  run_case "user.b_no_override" "request cannot raise stored limit" case_user_b_request_cannot_raise
  run_case "user.c_purchase" "user-c purchase denied" case_user_c_purchase_denied
  run_case "user.scoped" "out-of-scope resource denied" case_user_scoped_denied
  run_case "user.b_dynamic_limit" "purchase limit update applies dynamically" case_user_b_dynamic_limit
  run_case "user.dynamic_revoke" "user entitlement revocation applies dynamically" case_user_dynamic_revoke

  run_inline "snapshot.setup" "valid snapshot token captured" setup_snapshot_token
  run_case "combined.common_snapshot" "both checks share one exact snapshot" case_combined_common_snapshot
  run_case "combined.both_allow" "both decisions allow" case_combined_both_allow
  run_case "combined.agent_denied" "agent denial blocks purchase" case_combined_agent_denied
  run_case "combined.user_denied" "user denial blocks purchase" case_combined_user_denied
  run_case "combined.conditional" "conditional user result blocks purchase" case_combined_conditional_denied

  run_case "consistency.explicit" "explicit consistency returns checkedAt" case_consistency_explicit
  run_case "consistency.invalid_snapshot" "invalid snapshot fails closed" case_consistency_invalid_snapshot

  run_case "persistence.restart" "restart preserves schema and decisions" case_persistence_restart
  run_case "persistence.redeploy" "redeploy preserves certs, secrets, and data" case_redeploy_preserves
  run_case "db.least_privilege" "database role is least-privilege" case_db_least_privilege

  run_case "network.loopback" "API ports loopback-only; PostgreSQL private" case_loopback_binds
  run_case "network.aux_disabled" "metrics and telemetry disabled" case_aux_listeners
  run_case "tls.ca_key_isolation" "CA private key not mounted" case_ca_key_not_mounted
  run_case "tls.service_key_isolation" "service private keys scoped" case_service_key_isolation
  run_case "secrets.permissions" "secret and key files least-privilege" case_secret_permissions
  run_case "secrets.not_in_args" "no secrets in container arguments" case_secret_not_in_args
  run_case "secrets.not_in_repo" "no secrets in repository files" case_secret_not_in_repo
  run_case "secrets.not_in_logs" "no secrets in service logs" case_secret_not_in_logs
  run_case "auth.api_valid" "valid credential accepted" case_api_auth_valid
  run_case "auth.api_missing" "missing credential rejected" case_api_auth_missing
  run_case "auth.api_invalid" "invalid credential rejected" case_api_auth_invalid
  run_case "auth.credential_no_permissions" "credential does not grant authorization" case_credential_no_permissions
  run_case "tls.trusted" "trusted TLS connection succeeds" case_tls_trusted
  run_case "tls.plaintext" "plaintext connection rejected" case_tls_plaintext_rejected
  run_case "tls.untrusted_ca" "untrusted CA rejected" case_tls_untrusted_ca_rejected
  run_case "tls.hostname_mismatch" "hostname mismatch rejected" case_tls_hostname_mismatch_rejected
  run_case "tls.expired" "expired certificate rejected" case_tls_expired_rejected

  run_benchmark

  run_inline "isolated.datastore_unavailable" "datastore outage fails closed" case_isolated_datastore_unavailable
  run_inline "destroy.unconfirmed" "unconfirmed destroy is non-destructive" case_destroy_unconfirmed_isolated
  run_inline "isolated.migration_failure" "incompatible migration blocks startup" case_isolated_migration_failure
  run_inline "destroy.confirmed" "confirmed destroy removes only project resources" case_destroy_confirmed_isolated

  report_benchmark "${BENCHMARK_FILE}"
  report_summary || true
  if report_finalize; then
    log_info "Verification passed. Report: ${REPORT_MD}"
    exit 0
  fi
  log_error "Verification failed or blocked. Report: ${REPORT_MD}"
  exit 1
}

main "$@"

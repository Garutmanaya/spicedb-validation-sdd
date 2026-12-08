#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "${ROOT}/scripts/lib/common.sh"
# shellcheck source=scripts/lib/runtime.sh
source "${ROOT}/scripts/lib/runtime.sh"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT
export SPICEDB_HOME="${tmp}/home"
export SPICEDB_CONFIG="${SPICEDB_HOME}/config"
export SPICEDB_CERTS="${SPICEDB_HOME}/certs"
export SPICEDB_DATA="${SPICEDB_HOME}/data"
export SPICEDB_SECRETS="${SPICEDB_HOME}/secrets"
export SPICEDB_LOGS="${SPICEDB_HOME}/logs"
export SPICEDB_REPORTS="${SPICEDB_HOME}/reports"
export SPICEDB_STATE="${SPICEDB_HOME}/state"
export SPICEDB_TMP="${SPICEDB_HOME}/tmp"

ensure_runtime_dirs
ensure_runtime_dirs
[[ -d "${SPICEDB_SECRETS}" ]] || fail "missing secrets dir"
perm=$(stat -c %a "${SPICEDB_SECRETS}")
[[ "${perm}" == "700" ]] || fail "secrets perms ${perm}"
perm=$(stat -c %a "${SPICEDB_CONFIG}")
[[ "${perm}" == "755" ]] || fail "config perms ${perm}"
echo "PASS"

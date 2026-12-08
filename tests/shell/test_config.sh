#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/common.sh
source "${ROOT}/scripts/lib/common.sh"
# shellcheck source=scripts/lib/config.sh
source "${ROOT}/scripts/lib/config.sh"

# Test only the supplied env file, even when launched from a configured verifier.
unset "${SPICEDB_REQUIRED_VARS[@]}"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}
assert_ok() { ("$@") || fail "expected success: $*"; }
assert_fail() { if ("$@"); then fail "expected failure: $*"; fi; }

tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

good_env="${tmp}/good.env"
cat > "${good_env}" << ENV
SPICEDB_HOME=${tmp}/home
SPICEDB_CONFIG=${tmp}/home/config
SPICEDB_CERTS=${tmp}/home/certs
SPICEDB_DATA=${tmp}/home/data
SPICEDB_SECRETS=${tmp}/home/secrets
SPICEDB_LOGS=${tmp}/home/logs
SPICEDB_REPORTS=${tmp}/home/reports
SPICEDB_STATE=${tmp}/home/state
SPICEDB_TMP=${tmp}/home/tmp
SPICEDB_PROJECT_NAME=spicedb-validation-sdd
SPICEDB_LOOPBACK_ADDR=127.0.0.1
SPICEDB_GRPC_PORT=50051
SPICEDB_HTTP_PORT=8443
ENV

assert_ok load_and_validate_config "${good_env}"

bad_missing="${tmp}/missing.env"
grep -v '^SPICEDB_REPORTS=' "${good_env}" > "${bad_missing}"
assert_fail load_and_validate_config "${bad_missing}"

bad_path="${tmp}/badpath.env"
sed 's|^SPICEDB_CONFIG=.*|SPICEDB_CONFIG=/tmp/outside|' "${good_env}" > "${bad_path}"
assert_fail load_and_validate_config "${bad_path}"

bad_unsafe="${tmp}/unsafe.env"
cp "${good_env}" "${bad_unsafe}"
# shellcheck disable=SC2016
printf '%s\n' 'SPICEDB_PROJECT_NAME=$(whoami)' >> "${bad_unsafe}"
assert_fail load_env_file "${bad_unsafe}"

echo "PASS"

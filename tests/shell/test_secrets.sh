#!/usr/bin/env bash
# Regression checks for redaction output, argument isolation, and read failures.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=scripts/lib/secrets.sh
source "${ROOT}/scripts/lib/secrets.sh"

# python3 checks the actual redactor invocation before executing Python.
# Args: Python arguments; returns nonzero if any secret is exposed in argv.
python3() {
  local arg value file
  for file in "${SPICEDB_SECRETS}"/*; do
    [[ -f "${file}" ]] || continue
    value="$(< "${file}")"
    [[ -n "${value}" ]] || continue
    for arg in "$@"; do
      if [[ "${arg}" == *"${value}"* ]]; then
        printf 'FAIL: secret exposed in redactor arguments\n' >&2
        return 1
      fi
    done
  done
  command python3 "$@"
}

# main verifies real redaction with synthetic file-based credentials.
main() {
  local tmp result
  tmp="$(mktemp -d)"
  trap 'rm -rf -- "${SPICEDB_SECRETS}"' EXIT
  export SPICEDB_SECRETS="${tmp}"
  printf 'synthetic-admin-value\n' > "${tmp}/postgres_admin_password"
  printf 'synthetic-db-value\n' > "${tmp}/spicedb_db_password"
  printf 'synthetic-api-value\n' > "${tmp}/spicedb_api_key"
  result="$(printf 'admin=synthetic-admin-value db=synthetic-db-value api=synthetic-api-value safe' | redact_stream)"
  [[ "${result}" == 'admin=<redacted> db=<redacted> api=<redacted> safe' ]] || return 1
  rm "${tmp}/spicedb_api_key"
  result="$(printf 'safe before credential generation' | redact_stream)"
  [[ "${result}" == 'safe before credential generation' ]] || return 1
  mkdir "${tmp}/spicedb_api_key"
  if result="$(printf 'sensitive diagnostic' | redact_stream 2> /dev/null)"; then
    printf 'FAIL: unreadable secret did not fail closed\n' >&2
    return 1
  fi
  [[ -z "${result}" ]] || return 1
  printf 'PASS: redaction, argv isolation, and fail-closed read errors\n'
}

main "$@"

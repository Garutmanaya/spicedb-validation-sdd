#!/usr/bin/env bash
# Helpers for invoking zed/spicedb CLI via docker compose.

# zed_cmd runs zed against the local SpiceDB endpoint using mounted CA and secret key.
# Args: zed args...
zed_cmd() {
  local key
  key="$(tr -d '\n' < "${SPICEDB_SECRETS}/spicedb_api_key")"
  [[ -n "${key}" ]] || die 7 "Missing SpiceDB API key"
  docker compose -f "${SPICEDB_REPO_ROOT}/compose.yaml" --env-file "${SPICEDB_ENV_FILE_EFFECTIVE}" exec -T spicedb \
    /bin/sh -c 'zed "$@"' zed --endpoint "localhost:50051" --token "${key}" --certificate-path /run/certs/ca.cert.pem "$@"
}

# spicedb_cmd runs spicedb CLI command in the spicedb container.
# Args: command args...
spicedb_cmd() {
  docker compose -f "${SPICEDB_REPO_ROOT}/compose.yaml" --env-file "${SPICEDB_ENV_FILE_EFFECTIVE}" exec -T spicedb "$@"
}

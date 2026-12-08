#!/usr/bin/env bash
# Native SpiceDB HTTP API helpers (TLS, preshared-key auth, consistency).

# api_init prepares the HTTP API client state and a restricted auth header file.
# Args: none
api_init() {
  require_cmd curl
  require_cmd jq
  : "${SPICEDB_CERTS:?SPICEDB_CERTS must be set}"
  : "${SPICEDB_SECRETS:?SPICEDB_SECRETS must be set}"
  : "${SPICEDB_TMP:?SPICEDB_TMP must be set}"
  API_HOST="spicedb"
  API_RESOLVE_IP="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  API_PORT="${SPICEDB_HTTP_PORT:-8443}"
  API_CA="${SPICEDB_CERTS}/ca.cert.pem"
  API_BASE_URL="https://${API_HOST}:${API_PORT}"
  api_write_auth_header
}

# api_write_auth_header writes the bearer credential to a restricted header file.
# Args: none
api_write_auth_header() {
  local key
  key="$(tr -d '\n' < "${SPICEDB_SECRETS}/spicedb_api_key")"
  [[ -n "${key}" ]] || die 7 "Missing SpiceDB API key for HTTP client"
  API_AUTH_HEADER_FILE="${SPICEDB_TMP}/http-auth-$$.header"
  umask 077
  printf 'Authorization: Bearer %s\n' "${key}" > "${API_AUTH_HEADER_FILE}"
  chmod 600 "${API_AUTH_HEADER_FILE}" || true
}

# api_cleanup removes temporary client material.
# Args: none
api_cleanup() {
  if [[ -n "${API_AUTH_HEADER_FILE:-}" && -f "${API_AUTH_HEADER_FILE}" ]]; then
    rm -f -- "${API_AUTH_HEADER_FILE}"
  fi
}

# api_call performs an HTTPS request against SpiceDB and captures status/body.
# Args: method path [json_body] [auth: yes|no]
# Sets: API_LAST_STATUS, API_LAST_BODY
api_call() {
  local method="$1"
  local path="$2"
  local body="${3:-}"
  local auth="${4:-yes}"
  local tmp args
  tmp="$(mktemp "${SPICEDB_TMP}/api-body.XXXXXX")"
  args=(
    -sS
    -X "${method}"
    --cacert "${API_CA}"
    --resolve "${API_HOST}:${API_PORT}:${API_RESOLVE_IP}"
    -o "${tmp}"
    -w '%{http_code}'
  )
  if [[ "${auth}" == "yes" ]]; then
    args+=(-H "@${API_AUTH_HEADER_FILE}")
  fi
  if [[ -n "${body}" ]]; then
    args+=(-H 'content-type: application/json' --data-binary "${body}")
  fi
  API_LAST_STATUS="$(curl "${args[@]}" "${API_BASE_URL}${path}" 2> /dev/null || true)"
  API_LAST_BODY="$(cat "${tmp}" 2> /dev/null || true)"
  rm -f -- "${tmp}"
  printf '%s' "${API_LAST_BODY}"
  [[ "${API_LAST_STATUS}" =~ ^2[0-9][0-9]$ ]]
}

# api_urlencoded_object converts object "type:id" into an API object reference.
# Args: object_ref
# Outputs: JSON object
api_object_json() {
  local ref="$1"
  local obj_type="${ref%%:*}"
  local obj_id="${ref#*:}"
  jq -cn --arg t "${obj_type}" --arg i "${obj_id}" '{object_type:$t,object_id:$i}'
}

# api_relationship_json builds a relationship object.
# Args: resource relation subject [caveat_name] [caveat_context_json]
api_relationship_json() {
  local resource="$1"
  local relation="$2"
  local subject="$3"
  local caveat_name="${4:-}"
  local caveat_context="${5:-{\}}"
  local res_json sub_json
  res_json="$(api_object_json "${resource}")"
  sub_json="$(api_object_json "${subject}")"
  jq -cn \
    --argjson res "${res_json}" \
    --arg rel "${relation}" \
    --argjson sub "${sub_json}" \
    --arg cav "${caveat_name}" \
    --argjson ctx "${caveat_context}" \
    '{
      resource:$res,
      relation:$rel,
      subject:{object:$sub}
    } + (if $cav == "" then {} else {optional_caveat:{caveat_name:$cav,context:$ctx}} end)'
}

# api_relationship_touch creates or updates a relationship idempotently.
# Args: resource relation subject [caveat_name] [caveat_context_json]
# Outputs: written ZedToken (empty if unavailable)
api_relationship_touch() {
  local rel_json payload
  rel_json="$(api_relationship_json "$@")"
  payload="$(jq -cn --argjson r "${rel_json}" '{updates:[{operation:"OPERATION_TOUCH",relationship:$r}]}')"
  if ! api_call POST /v1/relationships/write "${payload}" > /dev/null; then
    return 1
  fi
  jq -r '.writtenAt.token // empty' <<< "${API_LAST_BODY}"
}

# api_relationship_delete deletes a relationship.
# Args: resource relation subject [caveat_name] [caveat_context_json]
# Outputs: deleted ZedToken (empty if unavailable)
api_relationship_delete() {
  local rel_json payload
  rel_json="$(api_relationship_json "$@")"
  payload="$(jq -cn --argjson r "${rel_json}" '{updates:[{operation:"OPERATION_DELETE",relationship:$r}]}')"
  if ! api_call POST /v1/relationships/write "${payload}" > /dev/null; then
    return 1
  fi
  jq -r '.writtenAt.token // .deletedAt.token // empty' <<< "${API_LAST_BODY}"
}

# api_schema_write writes the schema file to SpiceDB.
# Args: schema_file
# Outputs: written ZedToken
api_schema_write() {
  local schema_file="$1"
  local payload
  [[ -r "${schema_file}" ]] || return 1
  payload="$(jq -Rs '{schema:.}' < "${schema_file}")"
  if ! api_call POST /v1/schema/write "${payload}" > /dev/null; then
    return 1
  fi
  jq -r '.writtenAt.token // .written_at.token // empty' <<< "${API_LAST_BODY}"
}

# api_schema_read reads the current schema.
# Args: consistency_json
# Outputs: JSON response
api_schema_read() {
  local consistency="${1:-{\"fully_consistent\":true\}}"
  local payload
  payload="$(jq -cn --argjson c "${consistency}" '{consistency:$c}')"
  if ! api_call POST /v1/schema/read "${payload}" > /dev/null; then
    return 1
  fi
  printf '%s' "${API_LAST_BODY}"
}

# api_relationship_read reads relationships matching a filter.
# Args: resource_type [resource_id] [relation] [subject_type] [subject_id] [consistency_json]
# Outputs: JSON response
api_relationship_read() {
  local resource_type="$1"
  local resource_id="${2:-}"
  local relation="${3:-}"
  local subject_type="${4:-}"
  local subject_id="${5:-}"
  local consistency="${6:-}"
  local payload
  [[ -n "${consistency}" ]] || consistency='{"fully_consistent":true}'
  payload="$(jq -cn \
    --arg rt "${resource_type}" \
    --arg rid "${resource_id}" \
    --arg rel "${relation}" \
    --arg st "${subject_type}" \
    --arg sid "${subject_id}" \
    --argjson cons "${consistency}" \
    '{
      consistency:$cons,
      relationship_filter: ({resource_type:$rt}
        + (if $rid == "" then {} else {optional_resource_id:$rid} end)
        + (if $rel == "" then {} else {optional_relation:$rel} end)
        + (if $st == "" then {} else {optional_subject_filter:{subject_type:$st}} end)
      )
    }
    | if $st == "" then . else
        .relationship_filter.optional_subject_filter += (if $sid == "" then {} else {optional_subject_id:$sid} end)
      end')"
  local raw
  if ! raw="$(api_call POST /v1/relationships/read "${payload}")"; then
    return 1
  fi
  jq -s '{relationships: [.[] | .result.relationship]}' <<< "${raw}"
}

# api_check performs a permission check and returns the JSON response.
# Args: resource permission subject [context_json] [consistency_json]
api_check() {
  local resource="$1"
  local permission="$2"
  local subject="$3"
  local context="${4:-{\}}"
  local consistency="${5:-{\"fully_consistent\":true\}}"
  local res_json sub_json payload
  res_json="$(api_object_json "${resource}")"
  sub_json="$(api_object_json "${subject}")"
  payload="$(jq -cn \
    --argjson res "${res_json}" \
    --arg perm "${permission}" \
    --argjson sub "${sub_json}" \
    --argjson ctx "${context}" \
    --argjson cons "${consistency}" \
    '{resource:$res,permission:$perm,subject:{object:$sub},context:$ctx,consistency:$cons}')"
  if ! api_call POST /v1/permissions/check "${payload}" > /dev/null; then
    return 1
  fi
  printf '%s' "${API_LAST_BODY}"
}

# api_permissionship extracts the permissionship value from a check response.
# Args: check_response_json
api_permissionship() {
  jq -r '.permissionship // .permission_ship // empty' <<< "$1"
}

# api_checked_at returns the checkedAt ZedToken from a check response.
# Args: check_response_json
api_checked_at() {
  jq -r '.checkedAt.token // .checked_at.token // empty' <<< "$1"
}

# api_health checks the HTTP health endpoint over TLS.
# Args: none
api_health() {
  if ! api_call GET /healthz "" yes > /dev/null; then
    return 1
  fi
  printf '%s' "${API_LAST_BODY}"
}

# consistency_fully_consistent returns the fully-consistent mode JSON.
consistency_fully_consistent() {
  printf '{"fully_consistent":true}'
}

# consistency_at_least_as_fresh returns an at-least-as-fresh mode JSON.
# Args: token
consistency_at_least_as_fresh() {
  jq -cn --arg t "$1" '{at_least_as_fresh:{token:$t}}'
}

# consistency_at_exact_snapshot returns an exact-snapshot mode JSON.
# Args: token
consistency_at_exact_snapshot() {
  jq -cn --arg t "$1" '{at_exact_snapshot:{token:$t}}'
}

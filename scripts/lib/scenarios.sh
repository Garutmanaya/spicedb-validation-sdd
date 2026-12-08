#!/usr/bin/env bash
# shellcheck disable=SC2034
# Authorization, security, persistence, and isolated lifecycle scenarios.
# Case functions return 0 on pass and nonzero on failure; they print evidence.

SCHEMA_FILE="${SPICEDB_REPO_ROOT}/schemas/authorization.zed"
RELATIONSHIPS_FILE="${SPICEDB_REPO_ROOT}/relationships/base_relationships.json"
IDENTITIES_FILE="${SPICEDB_REPO_ROOT}/tests/fixtures/identities.json"

ISO_DIR=""
ISO_HOME=""
ISO_ENV=""
ISO_PROJECT=""
ISO_HTTP_PORT=""
ISO_GRPC_PORT=""
SENTINEL_CONTAINER_ID=""
SENTINEL_OWNER=""

# permission_of prints the permissionship for a check.
# Args: resource permission subject [context_json] [consistency_json]
permission_of() {
  local body
  if ! body="$(api_check "$@")"; then
    printf 'request failed status=%s body=%s' "${API_LAST_STATUS:-}" "${API_LAST_BODY:-}"
    return 1
  fi
  api_permissionship "${body}"
}

# expect_perm asserts an expected permissionship.
# Args: expected resource permission subject [context_json] [consistency_json]
expect_perm() {
  local expected="$1"
  shift
  local actual
  if ! actual="$(permission_of "$@")"; then
    return 1
  fi
  if [[ "${actual}" != "${expected}" ]]; then
    printf 'expected %s got %s (status=%s body=%s)' "${expected}" "${actual}" "${API_LAST_STATUS:-}" "${API_LAST_BODY:-}"
    return 1
  fi
  printf '%s' "${actual}"
}

# expect_check_error asserts an HTTP error status for a check.
# Args: expected_status resource permission subject [context_json] [consistency_json]
expect_check_error() {
  local expected="$1"
  shift
  if api_check "$@" > /dev/null; then
    printf 'expected HTTP %s got %s body=%s' "${expected}" "${API_LAST_STATUS}" "${API_LAST_BODY}"
    return 1
  fi
  if [[ "${API_LAST_STATUS}" != "${expected}" ]]; then
    printf 'expected HTTP %s got %s body=%s' "${expected}" "${API_LAST_STATUS}" "${API_LAST_BODY}"
    return 1
  fi
  printf 'HTTP %s as expected' "${API_LAST_STATUS}"
}

# now_seconds prints a monotonic-ish epoch timestamp.
now_seconds() {
  date +%s.%N
}

# case_schema_load writes the schema through the HTTP API.
case_schema_load() {
  local token
  token="$(api_schema_write "${SCHEMA_FILE}")" || {
    printf 'schema write failed status=%s body=%s' "${API_LAST_STATUS:-}" "${API_LAST_BODY:-}"
    return 1
  }
  [[ -n "${token}" ]] || {
    printf 'schema write returned no ZedToken'
    return 1
  }
  printf 'schema written token=%s' "${token}"
}

# case_relationships_load touches all base relationships idempotently.
case_relationships_load() {
  local rel resource relation subject caveat context count=0
  while IFS= read -r rel; do
    resource="$(jq -r '.resource' <<< "${rel}")"
    relation="$(jq -r '.relation' <<< "${rel}")"
    subject="$(jq -r '.subject' <<< "${rel}")"
    caveat="$(jq -r '.caveat.name // empty' <<< "${rel}")"
    context="$(jq -c '.caveat.context // {}' <<< "${rel}")"
    if [[ -n "${caveat}" ]]; then
      api_relationship_touch "${resource}" "${relation}" "${subject}" "${caveat}" "${context}" > /dev/null || {
        printf 'failed loading %s#%s@%s' "${resource}" "${relation}" "${subject}"
        return 1
      }
    else
      api_relationship_touch "${resource}" "${relation}" "${subject}" > /dev/null || {
        printf 'failed loading %s#%s@%s' "${resource}" "${relation}" "${subject}"
        return 1
      }
    fi
    count=$((count + 1))
  done < <(jq -c '.relationships[]' "${RELATIONSHIPS_FILE}")
  printf 'loaded %s base relationships' "${count}"
}

# case_agent_identities verifies known agent identities and org ownership.
case_agent_identities() {
  local body id
  body="$(api_relationship_read agent)" || return 1
  for id in travel-orchestrator airline-agent hotel-agent inventory-orchestrator supplier-agent; do
    if ! jq -e --arg id "${id}" '.relationships[] | select(.resource.objectId == $id and .relation == "organization")' <<< "${body}" > /dev/null; then
      printf 'missing organization relationship for agent:%s' "${id}"
      return 1
    fi
  done
  printf 'all five agents recognized with organization ownership'
}

# case_agent_same_org_travel_airline verifies same-org invocation.
case_agent_same_org_travel_airline() {
  expect_perm PERMISSIONSHIP_HAS_PERMISSION agent:airline-agent invoke agent:travel-orchestrator
}

# case_agent_same_org_travel_hotel verifies same-org invocation.
case_agent_same_org_travel_hotel() {
  expect_perm PERMISSIONSHIP_HAS_PERMISSION agent:hotel-agent invoke agent:travel-orchestrator
}

# case_agent_same_org_inventory_supplier verifies same-org invocation.
case_agent_same_org_inventory_supplier() {
  expect_perm PERMISSIONSHIP_HAS_PERMISSION agent:supplier-agent invoke agent:inventory-orchestrator
}

# case_agent_cross_org_denied verifies default denial without a grant.
case_agent_cross_org_denied() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION agent:supplier-agent invoke agent:travel-orchestrator
}

# case_unknown_identity_denied verifies unknown identities are denied.
case_unknown_identity_denied() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION agent:airline-agent invoke agent:unknown-agent
}

# setup_agent_cross_grant creates the explicit cross-organization grant.
setup_agent_cross_grant() {
  CROSS_GRANT_TOKEN="$(api_relationship_touch agent:supplier-agent can_invoke agent:travel-orchestrator)" || return 1
  [[ -n "${CROSS_GRANT_TOKEN}" ]]
}

# case_agent_explicit_grant verifies the explicit grant allows invocation.
case_agent_explicit_grant() {
  expect_perm PERMISSIONSHIP_HAS_PERMISSION agent:supplier-agent invoke agent:travel-orchestrator
}

# case_agent_not_reciprocal verifies the grant is directional.
case_agent_not_reciprocal() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION agent:travel-orchestrator invoke agent:supplier-agent
}

# case_agent_not_transitive verifies the grant does not imply other invocations.
case_agent_not_transitive() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION agent:inventory-orchestrator invoke agent:travel-orchestrator
}

# case_agent_dynamic_revoke revokes the grant and verifies freshness-aware denial.
case_agent_dynamic_revoke() {
  local token
  token="$(api_relationship_delete agent:supplier-agent can_invoke agent:travel-orchestrator)" || return 1
  [[ -n "${token}" ]] || {
    printf 'delete returned no ZedToken'
    return 1
  }
  expect_perm PERMISSIONSHIP_NO_PERMISSION agent:supplier-agent invoke agent:travel-orchestrator '{}' "$(consistency_at_least_as_fresh "${token}")"
}

# case_user_search_all verifies all synthetic users can search.
case_user_search_all() {
  local user
  for user in user-a user-b user-c; do
    expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-search search "user:${user}" > /dev/null || return 1
  done
  printf 'user-a, user-b, user-c can search airline-search'
}

# case_user_a_purchase verifies unrestricted purchase.
case_user_a_purchase() {
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-booking purchase user:user-a
}

# case_user_b_at_limit verifies boundary amount is allowed.
case_user_b_at_limit() {
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":500000,"currency":"USD"}'
}

# case_user_b_over_limit verifies over-limit amount is denied.
case_user_b_over_limit() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":500001,"currency":"USD"}'
}

# case_user_b_conditional verifies missing amount yields conditional, not allow.
case_user_b_conditional() {
  expect_perm PERMISSIONSHIP_CONDITIONAL_PERMISSION airline_service:airline-booking purchase user:user-b '{"currency":"USD"}'
}

# case_user_b_zero verifies zero amount is not authorized.
case_user_b_zero() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":0,"currency":"USD"}'
}

# case_user_b_negative verifies negative amount is not authorized.
case_user_b_negative() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":-1,"currency":"USD"}'
}

# case_user_b_malformed verifies malformed amount is rejected.
case_user_b_malformed() {
  expect_check_error 400 airline_service:airline-booking purchase user:user-b '{"amount_cents":"abc","currency":"USD"}'
}

# case_user_b_unsupported_currency verifies unsupported currency is not authorized.
case_user_b_unsupported_currency() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":100,"currency":"EUR"}'
}

# case_user_b_request_cannot_raise verifies request context cannot raise the stored limit.
case_user_b_request_cannot_raise() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":600000,"max_cents":900000,"currency":"USD"}'
}

# case_user_c_purchase_denied verifies user-c has no purchase entitlement.
case_user_c_purchase_denied() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-c '{"amount_cents":100,"currency":"USD"}'
}

# case_user_scoped_denied verifies resource scoping.
case_user_scoped_denied() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:restricted-search search user:user-a
}

# case_user_b_dynamic_limit updates the caveat context and restores it.
case_user_b_dynamic_limit() {
  local token
  token="$(api_relationship_touch airline_service:airline-booking purchaser user:user-b purchase_limit '{"max_cents":600000}')" || return 1
  [[ -n "${token}" ]] || {
    printf 'limit update returned no ZedToken'
    return 1
  }
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":550000,"currency":"USD"}' > /dev/null || return 1
  api_relationship_touch airline_service:airline-booking purchaser user:user-b purchase_limit '{"max_cents":500000}' > /dev/null || return 1
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-b '{"amount_cents":550000,"currency":"USD"}'
}

# case_user_dynamic_revoke revokes and restores a user entitlement.
case_user_dynamic_revoke() {
  local token
  token="$(api_relationship_delete airline_service:airline-search searcher user:user-c)" || return 1
  [[ -n "${token}" ]] || {
    printf 'revoke returned no ZedToken'
    return 1
  }
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-search search user:user-c '{}' "$(consistency_at_least_as_fresh "${token}")" > /dev/null || return 1
  api_relationship_touch airline_service:airline-search searcher user:user-c > /dev/null || return 1
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-search search user:user-c
}

# setup_snapshot_token captures a valid snapshot token for combined checks.
setup_snapshot_token() {
  SNAPSHOT_TOKEN="$(api_relationship_touch airline_service:airline-search searcher user:user-a)" || return 1
  [[ -n "${SNAPSHOT_TOKEN}" ]]
}

# case_combined_common_snapshot verifies both checks use the same exact snapshot.
case_combined_common_snapshot() {
  local agent_body user_body agent_token user_token
  agent_body="$(api_check agent:airline-agent invoke agent:travel-orchestrator '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  user_body="$(api_check airline_service:airline-booking purchase user:user-a '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  agent_token="$(api_checked_at "${agent_body}")"
  user_token="$(api_checked_at "${user_body}")"
  [[ -n "${agent_token}" && "${agent_token}" == "${user_token}" ]] || {
    printf 'snapshot mismatch agent=%s user=%s' "${agent_token}" "${user_token}"
    return 1
  }
  printf 'both checks evaluated at snapshot %s' "${agent_token}"
}

# case_combined_both_allow verifies both decisions allow.
case_combined_both_allow() {
  local agent user
  agent="$(permission_of agent:airline-agent invoke agent:travel-orchestrator '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  user="$(permission_of airline_service:airline-booking purchase user:user-a '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  [[ "${agent}" == PERMISSIONSHIP_HAS_PERMISSION && "${user}" == PERMISSIONSHIP_HAS_PERMISSION ]] || {
    printf 'agent=%s user=%s' "${agent}" "${user}"
    return 1
  }
  printf 'agent=HAS user=HAS combined=allow'
}

# case_combined_agent_denied verifies agent denial blocks purchase.
case_combined_agent_denied() {
  local agent user
  agent="$(permission_of agent:airline-agent invoke agent:inventory-orchestrator '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  user="$(permission_of airline_service:airline-booking purchase user:user-a '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  [[ "${agent}" != PERMISSIONSHIP_HAS_PERMISSION && "${user}" == PERMISSIONSHIP_HAS_PERMISSION ]] || {
    printf 'agent=%s user=%s' "${agent}" "${user}"
    return 1
  }
  printf 'agent=NO user=HAS combined=deny'
}

# case_combined_user_denied verifies user denial blocks purchase.
case_combined_user_denied() {
  local agent user
  agent="$(permission_of agent:airline-agent invoke agent:travel-orchestrator '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  user="$(permission_of airline_service:airline-booking purchase user:user-c '{"amount_cents":100,"currency":"USD"}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  [[ "${agent}" == PERMISSIONSHIP_HAS_PERMISSION && "${user}" != PERMISSIONSHIP_HAS_PERMISSION ]] || {
    printf 'agent=%s user=%s' "${agent}" "${user}"
    return 1
  }
  printf 'agent=HAS user=%s combined=deny' "${user}"
}

# case_combined_conditional_denied verifies conditional results do not authorize.
case_combined_conditional_denied() {
  local agent user
  agent="$(permission_of agent:airline-agent invoke agent:travel-orchestrator '{}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  user="$(permission_of airline_service:airline-booking purchase user:user-b '{"currency":"USD"}' "$(consistency_at_exact_snapshot "${SNAPSHOT_TOKEN}")")" || return 1
  [[ "${agent}" == PERMISSIONSHIP_HAS_PERMISSION && "${user}" == PERMISSIONSHIP_CONDITIONAL_PERMISSION ]] || {
    printf 'agent=%s user=%s' "${agent}" "${user}"
    return 1
  }
  printf 'agent=HAS user=CONDITIONAL combined=deny'
}

# case_consistency_explicit verifies explicit consistency produces a checkedAt token.
case_consistency_explicit() {
  local body token
  body="$(api_check airline_service:airline-search search user:user-a '{}' "$(consistency_fully_consistent)")" || return 1
  token="$(api_checked_at "${body}")"
  [[ -n "${token}" ]] || {
    printf 'no checkedAt token returned'
    return 1
  }
  printf 'fully_consistent check returned checkedAt=%s' "${token}"
}

# case_consistency_invalid_snapshot verifies invalid snapshots fail closed.
case_consistency_invalid_snapshot() {
  expect_check_error 400 airline_service:airline-search search user:user-a '{}' "$(consistency_at_exact_snapshot "invalid-token")"
}

# case_persistence_restart verifies restarts preserve schema and relationships.
case_persistence_restart() {
  local body
  body="$(api_schema_read "$(consistency_fully_consistent)")" || return 1
  jq -e '.schemaText | contains("definition user")' <<< "${body}" > /dev/null || {
    printf 'schema missing before restart'
    return 1
  }
  compose_cmd restart postgres > /dev/null || return 1
  wait_for_postgres 60 || {
    printf 'postgres did not recover after restart'
    return 1
  }
  compose_cmd restart spicedb > /dev/null || return 1
  wait_for_spicedb 60 || {
    printf 'spicedb did not recover after restart'
    return 1
  }
  body="$(api_schema_read "$(consistency_fully_consistent)")" || return 1
  jq -e '.schemaText | contains("definition user")' <<< "${body}" > /dev/null || {
    printf 'schema missing after restart'
    return 1
  }
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-search search user:user-c > /dev/null || return 1
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-booking purchase user:user-a > /dev/null || return 1
  printf 'schema and authorization decisions preserved across restart'
}

# case_redeploy_preserves verifies idempotent redeploy preserves secrets/certs/data.
case_redeploy_preserves() {
  local before_ca before_schema before_api before_db project names count
  project="$(compose_project_name)"
  before_ca="$(sha256sum "${SPICEDB_CERTS}/ca.cert.pem" | awk '{print $1}')"
  before_schema="$(sha256sum "${SPICEDB_CERTS}/spicedb.cert.pem" | awk '{print $1}')"
  before_api="$(sha256sum "${SPICEDB_SECRETS}/spicedb_api_key" | awk '{print $1}')"
  before_db="$(sha256sum "${SPICEDB_SECRETS}/spicedb_db_password" | awk '{print $1}')"
  api_relationship_touch airline_service:airline-search searcher user:user-b > /dev/null || return 1
  if ! "${SPICEDB_REPO_ROOT}/scripts/deploy.sh" --env-file "${SPICEDB_ENV_FILE_EFFECTIVE}" > "${SPICEDB_TMP}/redeploy.log" 2>&1; then
    printf 'redeploy failed: %s' "$(tail -n 5 "${SPICEDB_TMP}/redeploy.log")"
    return 1
  fi
  [[ "$(sha256sum "${SPICEDB_CERTS}/ca.cert.pem" | awk '{print $1}')" == "${before_ca}" ]] || {
    printf 'CA certificate was unexpectedly replaced'
    return 1
  }
  [[ "$(sha256sum "${SPICEDB_CERTS}/spicedb.cert.pem" | awk '{print $1}')" == "${before_schema}" ]] || {
    printf 'service certificate was unexpectedly replaced'
    return 1
  }
  [[ "$(sha256sum "${SPICEDB_SECRETS}/spicedb_api_key" | awk '{print $1}')" == "${before_api}" ]] || {
    printf 'API key was unexpectedly replaced'
    return 1
  }
  [[ "$(sha256sum "${SPICEDB_SECRETS}/spicedb_db_password" | awk '{print $1}')" == "${before_db}" ]] || {
    printf 'database password was unexpectedly replaced'
    return 1
  }
  wait_for_spicedb 60 || {
    printf 'spicedb not ready after redeploy'
    return 1
  }
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-search search user:user-b > /dev/null || return 1
  expect_perm PERMISSIONSHIP_HAS_PERMISSION airline_service:airline-booking purchase user:user-a > /dev/null || return 1
  names="$(docker ps -a --filter "label=com.spicedb-validation.project=${project}" --format '{{.Names}}')"
  count="$(printf '%s\n' "${names}" | sed '/^$/d' | wc -l)"
  [[ "${count}" -eq 3 ]] || {
    printf 'expected 3 project containers, found %s: %s' "${count}" "${names}"
    return 1
  }
  printf 'redeploy preserved certs, secrets, and data with 3 project containers'
}

# case_db_least_privilege verifies the SpiceDB DB role is least-privilege.
case_db_least_privilege() {
  local roles
  roles="$(compose_cmd exec -T postgres psql -h localhost -U spicedb -d spicedb -A -t -c "select rolsuper, rolcreatedb, rolcreaterole from pg_roles where rolname = current_user" 2> /dev/null)" || {
    printf 'unable to query database role'
    return 1
  }
  [[ "${roles// /}" == "f|f|f" ]] || {
    printf 'unexpected role flags: %s' "${roles}"
    return 1
  }
  if compose_cmd exec -T postgres psql -h localhost -U spicedb -d spicedb -v ON_ERROR_STOP=1 -c "CREATE DATABASE forbidden_db" > /dev/null 2>&1; then
    printf 'database role unexpectedly created a database'
    return 1
  fi
  if compose_cmd exec -T postgres psql -h localhost -U spicedb -d spicedb -v ON_ERROR_STOP=1 -c "CREATE ROLE forbidden_role" > /dev/null 2>&1; then
    printf 'database role unexpectedly created a role'
    return 1
  fi
  api_relationship_touch airline_service:restricted-search searcher user:user-b > /dev/null || return 1
  api_relationship_delete airline_service:restricted-search searcher user:user-b > /dev/null || return 1
  printf 'role is NOSUPERUSER/NOCREATEDB/NOCREATEROLE and required operations succeed'
}

# case_migration_completed verifies the migration gate completed successfully.
case_migration_completed() {
  local project code
  project="$(compose_project_name)"
  code="$(docker inspect -f '{{.State.ExitCode}}' "${project}-migrate" 2> /dev/null)" || {
    printf 'migration container not found'
    return 1
  }
  [[ "${code}" == "0" ]] || {
    printf 'migration exit code %s' "${code}"
    return 1
  }
  printf 'migration exited 0 and SpiceDB started'
}

# case_versions records component versions.
case_versions() {
  local project spicedb_image postgres_image
  project="$(compose_project_name)"
  spicedb_image="$(docker inspect -f '{{.Config.Image}}' "${project}-spicedb" 2> /dev/null)" || return 1
  postgres_image="$(docker inspect -f '{{.Config.Image}}' "${project}-postgres" 2> /dev/null)" || return 1
  [[ "${spicedb_image}" == *"v1.57.0"* ]] || {
    printf 'unexpected SpiceDB image: %s' "${spicedb_image}"
    return 1
  }
  [[ "${postgres_image}" == *"17.12"* ]] || {
    printf 'unexpected PostgreSQL image: %s' "${postgres_image}"
    return 1
  }
  printf 'spicedb=%s postgres=%s' "${spicedb_image}" "${postgres_image}"
}

# case_loopback_binds verifies API ports are loopback-only and Postgres is private.
case_loopback_binds() {
  local project ports line count
  project="$(compose_project_name)"
  ports="$(docker port "${project}-spicedb" 2> /dev/null)" || {
    printf 'unable to inspect SpiceDB ports'
    return 1
  }
  count="$(printf '%s\n' "${ports}" | sed '/^$/d' | wc -l)"
  [[ "${count}" -eq 2 ]] || {
    printf 'expected 2 published API ports, found %s' "${count}"
    return 1
  }
  while IFS= read -r line; do
    [[ -z "${line}" ]] && continue
    if [[ ! "${line}" =~ \ -\>\ 127\. && ! "${line}" =~ \ -\>\ \[::1\] ]]; then
      printf 'non-loopback bind: %s' "${line}"
      return 1
    fi
  done <<< "${ports}"
  if [[ -n "$(docker port "${project}-postgres" 2> /dev/null)" ]]; then
    printf 'PostgreSQL port is published'
    return 1
  fi
  printf 'API ports loopback-only; PostgreSQL unpublished'
}

# case_aux_listeners verifies auxiliary listeners are disabled.
case_aux_listeners() {
  local project cmd env ports
  project="$(compose_project_name)"
  cmd="$(docker inspect -f '{{json .Config.Cmd}}' "${project}-spicedb" 2> /dev/null)" || return 1
  env="$(docker inspect -f '{{json .Config.Env}}' "${project}-spicedb" 2> /dev/null)" || return 1
  [[ "${cmd}" == *"--metrics-enabled=false"* ]] || {
    printf 'metrics not disabled in command'
    return 1
  }
  [[ "${cmd}" == *"--telemetry-endpoint="* ]] || {
    printf 'telemetry not disabled in command'
    return 1
  }
  if printf '%s' "${env}" | jq -e 'any(.[]; startswith("SPICEDB_TELEMETRY_ENDPOINT=") and . != "SPICEDB_TELEMETRY_ENDPOINT=")' > /dev/null; then
    printf 'telemetry endpoint env is non-empty'
    return 1
  fi
  ports="$(docker port "${project}-spicedb" 2> /dev/null)"
  [[ "${ports}" != *"9090"* ]] || {
    printf 'metrics listener exposed'
    return 1
  }
  printf 'metrics and telemetry disabled; only gRPC/HTTP exposed'
}

# case_ca_key_not_mounted verifies CA private key isolation.
case_ca_key_not_mounted() {
  local cfg project svc mounts
  cfg="$(compose_config_json)" || return 1
  if ! jq -e '[.services[].volumes[]? | (.source // empty)] | map(select(endswith("ca.key.pem"))) | length == 0' <<< "${cfg}" > /dev/null; then
    printf 'CA private key appears in compose mounts'
    return 1
  fi
  project="$(compose_project_name)"
  for svc in postgres spicedb-migrate spicedb; do
    mounts="$(docker inspect -f '{{range .Mounts}}{{.Source}}{{"\n"}}{{end}}' "${project}-${svc}" 2> /dev/null || true)"
    if printf '%s' "${mounts}" | grep -Fq 'ca.key.pem'; then
      printf 'CA private key mounted into %s' "${svc}"
      return 1
    fi
  done
  printf 'CA private key is not mounted into service containers'
}

# case_service_key_isolation verifies service keys are scoped to their service.
case_service_key_isolation() {
  local cfg
  cfg="$(compose_config_json)" || return 1
  jq -e '[.services.spicedb.volumes[]? | (.source // empty)] | map(select(endswith("spicedb.key.pem"))) | length == 1' <<< "${cfg}" > /dev/null || {
    printf 'spicedb key missing from spicedb service'
    return 1
  }
  jq -e '[.services.postgres.volumes[]? | (.source // empty)] | map(select(endswith("spicedb.key.pem"))) | length == 0' <<< "${cfg}" > /dev/null || {
    printf 'spicedb key mounted into postgres'
    return 1
  }
  jq -e '[.services.spicedb.volumes[]? | (.source // empty)] | map(select(endswith("postgres.key.pem"))) | length == 0' <<< "${cfg}" > /dev/null || {
    printf 'postgres key mounted into spicedb'
    return 1
  }
  jq -e '[.services["spicedb-migrate"].volumes[]? | (.source // empty)] | map(select(endswith(".key.pem"))) | length == 0' <<< "${cfg}" > /dev/null || {
    printf 'private key mounted into migration service'
    return 1
  }
  printf 'service private keys are scoped to their owning service'
}

# case_secret_permissions verifies secret and key file modes.
case_secret_permissions() {
  local file mode
  for file in "${SPICEDB_SECRETS}/postgres_admin_password" "${SPICEDB_SECRETS}/spicedb_db_password" "${SPICEDB_SECRETS}/spicedb_api_key" "${SPICEDB_SECRETS}/pgpass" "${SPICEDB_SECRETS}/spicedb.env" "${SPICEDB_SECRETS}/spicedb_migrate.env" "${SPICEDB_CERTS}/ca.key.pem" "${SPICEDB_CERTS}/postgres.key.pem" "${SPICEDB_CERTS}/spicedb.key.pem"; do
    [[ -f "${file}" ]] || {
      printf 'missing file %s' "${file}"
      return 1
    }
    mode="$(stat -c '%a' "${file}")"
    [[ "${mode}" == "600" ]] || {
      printf '%s has mode %s' "${file}" "${mode}"
      return 1
    }
  done
  for dir in "${SPICEDB_SECRETS}" "${SPICEDB_CERTS}"; do
    mode="$(stat -c '%a' "${dir}")"
    [[ "${mode}" == "700" ]] || {
      printf '%s has mode %s' "${dir}" "${mode}"
      return 1
    }
  done
  printf 'secret/key files are 600 and secret/cert directories are 700'
}

# stdin_contains_secret checks stdin for any secret file value.
# Args: secret_file...
stdin_contains_secret() {
  python3 -c 'import sys
secrets=[]
for path in sys.argv[1:]:
    try:
        with open(path, encoding="utf-8") as handle:
            value=handle.read().strip()
        if value:
            secrets.append(value)
    except OSError:
        pass
data=sys.stdin.read()
for value in secrets:
    if value in data:
        sys.exit(1)
sys.exit(0)' "$@"
}

# case_secret_not_in_args verifies secrets are absent from process arguments.
case_secret_not_in_args() {
  local project container
  project="$(compose_project_name)"
  for container in "${project}-postgres" "${project}-migrate" "${project}-spicedb"; do
    if ! docker inspect "${container}" > /dev/null 2>&1; then
      printf 'missing container %s' "${container}"
      return 1
    fi
    if ! docker inspect "${container}" | jq -r '.[0] | (.Config.Cmd // []) + (.Config.Entrypoint // []) + (.Args // []) | tostring' | stdin_contains_secret "${SPICEDB_SECRETS}/spicedb_api_key" "${SPICEDB_SECRETS}/spicedb_db_password" "${SPICEDB_SECRETS}/postgres_admin_password"; then
      printf 'secret found in arguments for %s' "${container}"
      return 1
    fi
  done
  printf 'no secret material appears in container command arguments'
}

# case_secret_not_in_repo verifies secrets are absent from repository files.
case_secret_not_in_repo() {
  if ! python3 - "${SPICEDB_REPO_ROOT}" "${SPICEDB_SECRETS}" << 'PY'; then
import os, sys
root, secrets_dir = sys.argv[1:3]
secrets=[]
for name in ("postgres_admin_password","spicedb_db_password","spicedb_api_key"):
    path=os.path.join(secrets_dir, name)
    try:
        with open(path, encoding="utf-8") as handle:
            value=handle.read().strip()
    except OSError:
        continue
    if value:
        secrets.append(value)
skip_dirs={".git"}
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in skip_dirs]
    for filename in filenames:
        path=os.path.join(dirpath, filename)
        try:
            with open(path, "rb") as handle:
                data=handle.read()
        except OSError:
            continue
        for value in secrets:
            if value.encode() in data:
                print(f"secret found in {path}")
                sys.exit(1)
sys.exit(0)
PY
    return 1
  fi
  printf 'no secret material found in repository files'
}

# case_secret_not_in_logs verifies secrets are absent from service logs.
case_secret_not_in_logs() {
  local project logfile
  project="$(compose_project_name)"
  logfile="${SPICEDB_TMP}/compose-logs-$$.log"
  docker logs "${project}-spicedb" > "${logfile}" 2>&1 || true
  docker logs "${project}-postgres" >> "${logfile}" 2>&1 || true
  docker logs "${project}-migrate" >> "${logfile}" 2>&1 || true
  if ! stdin_contains_secret "${SPICEDB_SECRETS}/spicedb_api_key" "${SPICEDB_SECRETS}/spicedb_db_password" "${SPICEDB_SECRETS}/postgres_admin_password" < "${logfile}"; then
    rm -f "${logfile}"
    printf 'secret found in service logs'
    return 1
  fi
  rm -f "${logfile}"
  printf 'no secret material found in service logs'
}

# case_api_auth_valid verifies a valid credential is accepted.
case_api_auth_valid() {
  if ! api_call POST /v1/schema/read '{"consistency":{"fully_consistent":true}}' yes > /dev/null; then
    printf 'valid credential rejected status=%s body=%s' "${API_LAST_STATUS}" "${API_LAST_BODY}"
    return 1
  fi
  printf 'valid credential accepted'
}

# case_api_auth_missing verifies missing credentials are rejected.
case_api_auth_missing() {
  if api_call POST /v1/schema/read '{"consistency":{"fully_consistent":true}}' no > /dev/null; then
    printf 'missing credential unexpectedly accepted'
    return 1
  fi
  [[ "${API_LAST_STATUS}" == "401" ]] || {
    printf 'expected 401 got %s' "${API_LAST_STATUS}"
    return 1
  }
  printf 'missing credential rejected with 401'
}

# case_api_auth_invalid verifies invalid credentials are rejected.
case_api_auth_invalid() {
  local saved header
  saved="${API_AUTH_HEADER_FILE}"
  header="${SPICEDB_TMP}/invalid-auth-$$.header"
  umask 077
  printf 'Authorization: Bearer invalid-key\n' > "${header}"
  API_AUTH_HEADER_FILE="${header}"
  api_call POST /v1/schema/read '{"consistency":{"fully_consistent":true}}' yes > /dev/null || true
  local status="${API_LAST_STATUS}"
  API_AUTH_HEADER_FILE="${saved}"
  rm -f "${header}"
  [[ "${status}" == "401" || "${status}" == "403" ]] || {
    printf 'expected 401/403 got %s' "${status}"
    return 1
  }
  printf 'invalid credential rejected with %s' "${status}"
}

# case_credential_no_permissions verifies credential possession grants no authorization.
case_credential_no_permissions() {
  expect_perm PERMISSIONSHIP_NO_PERMISSION airline_service:airline-booking purchase user:user-c '{"amount_cents":100,"currency":"USD"}'
}

# case_tls_trusted verifies trusted TLS succeeds.
case_tls_trusted() {
  local addr port
  addr="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  port="${SPICEDB_HTTP_PORT:-8443}"
  curl -fsS --cacert "${SPICEDB_CERTS}/ca.cert.pem" --resolve "spicedb:${port}:${addr}" "https://spicedb:${port}/healthz" > /dev/null || {
    printf 'trusted TLS health check failed'
    return 1
  }
  printf 'trusted TLS connection succeeded'
}

# case_tls_plaintext_rejected verifies plaintext is rejected.
case_tls_plaintext_rejected() {
  local addr port
  addr="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  port="${SPICEDB_HTTP_PORT:-8443}"
  if curl -fsS --max-time 5 "http://${addr}:${port}/healthz" > /dev/null 2>&1; then
    printf 'plaintext connection unexpectedly succeeded'
    return 1
  fi
  printf 'plaintext connection rejected'
}

# case_tls_untrusted_ca_rejected verifies an untrusted CA is rejected.
case_tls_untrusted_ca_rejected() {
  local addr port bad_ca
  addr="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  port="${SPICEDB_HTTP_PORT:-8443}"
  bad_ca="${SPICEDB_TMP}/untrusted-ca-$$.pem"
  openssl req -x509 -newkey rsa:2048 -nodes -keyout "${SPICEDB_TMP}/untrusted-ca-$$.key" -out "${bad_ca}" -subj "/CN=untrusted-ca" -days 1 > /dev/null 2>&1 || return 1
  if curl -fsS --cacert "${bad_ca}" --resolve "spicedb:${port}:${addr}" "https://spicedb:${port}/healthz" > /dev/null 2>&1; then
    rm -f "${bad_ca}" "${SPICEDB_TMP}/untrusted-ca-$$.key"
    printf 'connection with untrusted CA unexpectedly succeeded'
    return 1
  fi
  rm -f "${bad_ca}" "${SPICEDB_TMP}/untrusted-ca-$$.key"
  printf 'untrusted CA rejected'
}

# case_tls_hostname_mismatch_rejected verifies hostname verification.
case_tls_hostname_mismatch_rejected() {
  local addr port
  addr="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  port="${SPICEDB_HTTP_PORT:-8443}"
  if curl -fsS --cacert "${SPICEDB_CERTS}/ca.cert.pem" --resolve "wrong-host:${port}:${addr}" "https://wrong-host:${port}/healthz" > /dev/null 2>&1; then
    printf 'hostname mismatch unexpectedly succeeded'
    return 1
  fi
  printf 'hostname mismatch rejected'
}

# free_loopback_port prints an available loopback TCP port.
free_loopback_port() {
  python3 - << 'PY'
import socket
sock=socket.socket()
sock.bind(("127.0.0.1",0))
print(sock.getsockname()[1])
sock.close()
PY
}

# case_tls_expired_rejected verifies expired certificates are rejected.
case_tls_expired_rejected() {
  local dir port pid rc=0
  dir="${SPICEDB_TMP}/expired-cert-$$"
  mkdir -p "${dir}"
  umask 077
  openssl req -new -newkey rsa:2048 -nodes -keyout "${dir}/expired.key" -out "${dir}/expired.csr" -subj "/CN=localhost" > /dev/null 2>&1 || return 1
  openssl x509 -req -in "${dir}/expired.csr" -CA "${SPICEDB_CERTS}/ca.cert.pem" -CAkey "${SPICEDB_CERTS}/ca.key.pem" -set_serial "0x$(openssl rand -hex 8)" -out "${dir}/expired.crt" -days 0 -sha256 -extfile <(printf 'subjectAltName=DNS:localhost\n') > /dev/null 2>&1 || {
    rm -rf "${dir}"
    printf 'unable to generate expired certificate'
    return 1
  }
  if openssl verify -CAfile "${SPICEDB_CERTS}/ca.cert.pem" "${dir}/expired.crt" > /dev/null 2>&1; then
    rm -rf "${dir}"
    printf 'expired certificate unexpectedly verified'
    return 1
  fi
  port="$(free_loopback_port)"
  openssl s_server -accept "127.0.0.1:${port}" -cert "${dir}/expired.crt" -key "${dir}/expired.key" -www -quiet > /dev/null 2>&1 &
  pid=$!
  sleep 1
  if curl -fsS --cacert "${SPICEDB_CERTS}/ca.cert.pem" --max-time 5 "https://localhost:${port}/" > /dev/null 2>&1; then
    rc=1
  fi
  kill "${pid}" 2> /dev/null || true
  wait "${pid}" 2> /dev/null || true
  rm -rf "${dir}"
  [[ ${rc} -eq 0 ]] || {
    printf 'expired certificate connection unexpectedly succeeded'
    return 1
  }
  printf 'expired certificate rejected by TLS client verification'
}

# iso_pick_ports assigns non-conflicting loopback ports to the isolated stack.
iso_pick_ports() {
  ISO_GRPC_PORT="$(free_loopback_port)"
  ISO_HTTP_PORT="$(free_loopback_port)"
  while [[ "${ISO_HTTP_PORT}" == "${ISO_GRPC_PORT}" ]]; do
    ISO_HTTP_PORT="$(free_loopback_port)"
  done
}

# isolated_init prepares an isolated env file for disruptive/destructive tests.
isolated_init() {
  ISO_DIR="${SPICEDB_TMP}/isolated-lifecycle"
  ISO_HOME="${ISO_DIR}/home"
  ISO_ENV="${ISO_DIR}/env"
  ISO_PROJECT="$(compose_project_name)-iso"
  mkdir -p "${ISO_DIR}"
  chmod 700 "${ISO_DIR}"
  iso_pick_ports
  cat > "${ISO_ENV}" << ENV
SPICEDB_HOME=${ISO_HOME}
SPICEDB_CONFIG=${ISO_HOME}/config
SPICEDB_CERTS=${ISO_HOME}/certs
SPICEDB_DATA=${ISO_HOME}/data
SPICEDB_SECRETS=${ISO_HOME}/secrets
SPICEDB_LOGS=${ISO_HOME}/logs
SPICEDB_REPORTS=${ISO_HOME}/reports
SPICEDB_STATE=${ISO_HOME}/state
SPICEDB_TMP=${ISO_HOME}/tmp
SPICEDB_PROJECT_NAME=${ISO_PROJECT}
SPICEDB_LOOPBACK_ADDR=127.0.0.1
SPICEDB_GRPC_PORT=${ISO_GRPC_PORT}
SPICEDB_HTTP_PORT=${ISO_HTTP_PORT}
SPICEDB_POSTGRES_ADMIN_USER=postgres
SPICEDB_POSTGRES_ADMIN_DB=postgres
SPICEDB_POSTGRES_DB=spicedb
SPICEDB_POSTGRES_USER=spicedb
ENV
  chmod 600 "${ISO_ENV}"
}

# iso_compose runs docker compose against the isolated env.
iso_compose() {
  (
    load_env_file "${ISO_ENV}"
    resolve_runtime_identity
    docker compose -f "${SPICEDB_REPO_ROOT}/compose.yaml" --env-file "${ISO_ENV}" "$@"
  )
}

# iso_wait_health waits for the isolated SpiceDB HTTPS endpoint.
iso_wait_health() {
  local timeout="$1" i
  for ((i = 0; i < timeout; i++)); do
    if curl -fsS --cacert "${ISO_HOME}/certs/ca.cert.pem" --resolve "spicedb:${ISO_HTTP_PORT}:127.0.0.1" "https://spicedb:${ISO_HTTP_PORT}/healthz" > /dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  return 1
}

# iso_check_status performs an authenticated isolated check and prints HTTP status.
iso_check_status() {
  local header body
  header="${ISO_DIR}/auth.header"
  body="${ISO_DIR}/check.body"
  umask 077
  printf 'Authorization: Bearer %s\n' "$(tr -d '\n' < "${ISO_HOME}/secrets/spicedb_api_key")" > "${header}"
  jq -cn '{resource:{object_type:"airline_service",object_id:"airline-search"},permission:"search",subject:{object:{object_type:"user",object_id:"user-a"}},consistency:{fully_consistent:true}}' > "${body}"
  curl -sS -o "${ISO_DIR}/check.out" -w '%{http_code}' \
    --cacert "${ISO_HOME}/certs/ca.cert.pem" \
    --resolve "spicedb:${ISO_HTTP_PORT}:127.0.0.1" \
    -H "@${header}" -H 'content-type: application/json' \
    --data-binary "@${body}" \
    "https://spicedb:${ISO_HTTP_PORT}/v1/permissions/check" 2> /dev/null || printf '000'
}

# case_isolated_datastore_unavailable verifies fail-closed datastore failure.
case_isolated_datastore_unavailable() {
  local status
  isolated_init
  if ! "${SPICEDB_REPO_ROOT}/scripts/deploy.sh" --env-file "${ISO_ENV}" > "${ISO_DIR}/deploy.log" 2>&1; then
    printf 'isolated deploy failed: %s' "$(tail -n 5 "${ISO_DIR}/deploy.log")"
    return 1
  fi
  iso_wait_health 60 || {
    printf 'isolated SpiceDB did not become ready'
    return 1
  }
  docker stop "${ISO_PROJECT}-postgres" > /dev/null || return 1
  status="$(iso_check_status)"
  docker start "${ISO_PROJECT}-postgres" > /dev/null || return 1
  if [[ "${status}" =~ ^2 ]]; then
    jq -r '.permissionship // empty' "${ISO_DIR}/check.out" 2> /dev/null | grep -q 'HAS_PERMISSION' && {
      printf 'check allowed while datastore unavailable (status=%s)' "${status}"
      return 1
    }
  fi
  [[ "${status}" == "000" || "${status}" =~ ^5 ]] || {
    printf 'unexpected status during datastore outage: %s' "${status}"
    return 1
  }
  iso_wait_health 60 || {
    printf 'isolated SpiceDB did not recover after datastore restart'
    return 1
  }
  printf 'datastore outage failed closed with status %s and recovered' "${status}"
}

# case_isolated_migration_failure verifies migration failure blocks startup.
case_isolated_migration_failure() {
  local table version_col
  iso_compose stop spicedb > /dev/null || return 1
  table="$(iso_compose exec -T postgres psql -h localhost -U spicedb -d spicedb -A -t -c "select tablename from pg_tables where schemaname='public' and (tablename like '%migration%' or tablename like '%version%') limit 1" 2> /dev/null | tr -d '[:space:]')"
  [[ -n "${table}" ]] || {
    printf 'unable to locate migration version table'
    return 1
  }
  version_col="$(iso_compose exec -T postgres psql -h localhost -U spicedb -d spicedb -A -t -c "select column_name from information_schema.columns where table_name='${table}' and (column_name like '%version%' or column_name like '%revision%') limit 1" 2> /dev/null | tr -d '[:space:]')"
  [[ -n "${version_col}" ]] || {
    printf 'unable to locate migration version column'
    return 1
  }
  iso_compose exec -T postgres psql -h localhost -U spicedb -d spicedb -v ON_ERROR_STOP=1 -c "update ${table} set ${version_col} = '999999999'" > /dev/null 2>&1 || {
    printf 'unable to corrupt migration version'
    return 1
  }
  if "${SPICEDB_REPO_ROOT}/scripts/deploy.sh" --env-file "${ISO_ENV}" > "${ISO_DIR}/migration-failure.log" 2>&1; then
    printf 'deploy unexpectedly succeeded with incompatible migration state'
    return 1
  fi
  if docker ps --filter "name=${ISO_PROJECT}-spicedb" --format '{{.Names}}' | grep -q .; then
    printf 'SpiceDB started despite migration failure'
    return 1
  fi
  printf 'incompatible migration blocked deploy and SpiceDB startup (table=%s)' "${table}"
}

# case_destroy_unconfirmed_isolated verifies unconfirmed destroy is non-destructive.
case_destroy_unconfirmed_isolated() {
  if "${SPICEDB_REPO_ROOT}/scripts/destroy.sh" --env-file "${ISO_ENV}" > "${ISO_DIR}/unconfirmed.log" 2>&1; then
    printf 'unconfirmed destroy unexpectedly succeeded'
    return 1
  fi
  docker ps --filter "name=${ISO_PROJECT}-postgres" --format '{{.Names}}' | grep -q . || {
    printf 'unconfirmed destroy removed project resources'
    return 1
  }
  printf 'unconfirmed destroy exited nonzero and left resources intact'
}

# case_destroy_confirmed_isolated verifies confirmed destroy removes only owned resources.
case_destroy_confirmed_isolated() {
  local sentinel
  sentinel="${SPICEDB_TMP}/unrelated-sentinel-$$.txt"
  printf 'preserve-me\n' > "${sentinel}"
  SENTINEL_OWNER="${ISO_PROJECT}:$$"
  SENTINEL_CONTAINER_ID="$(docker run -d --label "com.spicedb-validation.test-run=${SENTINEL_OWNER}" --entrypoint sh postgres:17.12 -c 'sleep 600')" || {
    printf 'unable to start unrelated sentinel container'
    return 1
  }
  if ! "${SPICEDB_REPO_ROOT}/scripts/destroy.sh" --env-file "${ISO_ENV}" --yes > "${ISO_DIR}/confirmed.log" 2>&1; then
    cleanup_sentinel || true
    rm -f "${sentinel}"
    printf 'confirmed destroy failed: %s' "$(tail -n 5 "${ISO_DIR}/confirmed.log")"
    return 1
  fi
  local rc=0
  if docker ps -a --filter "name=${ISO_PROJECT}-" --format '{{.Names}}' | grep -q .; then
    printf 'project containers remain after destroy'
    rc=1
  fi
  if docker network inspect "${ISO_PROJECT}_net" > /dev/null 2>&1; then
    printf 'project network remains after destroy'
    rc=1
  fi
  [[ -f "${sentinel}" ]] || {
    printf 'unrelated sentinel file was removed'
    rc=1
  }
  if [[ "$(docker inspect -f '{{.State.Running}}' "${SENTINEL_CONTAINER_ID}" 2> /dev/null)" != "true" ]]; then
    printf 'unrelated container was removed'
    rc=1
  fi
  cleanup_sentinel || rc=1
  rm -f "${sentinel}"
  [[ ${rc} -eq 0 ]] || return 1
  printf 'confirmed destroy removed project resources and preserved unrelated resources'
}

# cleanup_sentinel removes only the test-owned container by its recorded ID.
# Returns nonzero if the ownership label does not match this verification run.
cleanup_sentinel() {
  [[ -n "${SENTINEL_CONTAINER_ID}" ]] || return 0
  local owner
  owner="$(docker inspect -f '{{ index .Config.Labels "com.spicedb-validation.test-run" }}' "${SENTINEL_CONTAINER_ID}" 2> /dev/null)" || return 1
  [[ -n "${SENTINEL_OWNER}" && "${owner}" == "${SENTINEL_OWNER}" ]] || return 1
  docker rm -f "${SENTINEL_CONTAINER_ID}" > /dev/null || return 1
  SENTINEL_CONTAINER_ID=""
  SENTINEL_OWNER=""
}

# cleanup_isolated removes isolated test resources on any exit path.
cleanup_isolated() {
  if [[ -n "${ISO_ENV}" && -f "${ISO_ENV}" ]]; then
    "${SPICEDB_REPO_ROOT}/scripts/destroy.sh" --env-file "${ISO_ENV}" --yes > /dev/null 2>&1 || true
  fi
  cleanup_sentinel || true
  if [[ -n "${ISO_DIR}" && -d "${ISO_DIR}" ]]; then
    rm -rf -- "${ISO_DIR}"
  fi
}

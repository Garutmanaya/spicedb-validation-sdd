#!/usr/bin/env bash
# Runtime directory, state, and ownership helpers.

# ensure_runtime_dirs creates required runtime directories under SPICEDB_HOME.
# Args: none
ensure_runtime_dirs() {
  local dir
  umask 077
  mkdir -p "${SPICEDB_HOME}"
  for dir in "${SPICEDB_CONFIG}" "${SPICEDB_CERTS}" "${SPICEDB_DATA}" "${SPICEDB_SECRETS}" "${SPICEDB_LOGS}" "${SPICEDB_REPORTS}" "${SPICEDB_STATE}" "${SPICEDB_TMP}"; do
    mkdir -p "${dir}"
  done
  chmod 700 "${SPICEDB_SECRETS}" "${SPICEDB_CERTS}" "${SPICEDB_DATA}" "${SPICEDB_STATE}" "${SPICEDB_TMP}" || true
  chmod 750 "${SPICEDB_LOGS}" "${SPICEDB_REPORTS}" || true
  chmod 755 "${SPICEDB_CONFIG}" || true
}

# validate_runtime_location refuses runtime state inside the repository.
# Args: repo_root
validate_runtime_location() {
  local repo_root="${1%/}"
  local home="${SPICEDB_HOME%/}"
  [[ -n "${repo_root}" ]] || die 5 "Repository root must not be empty"
  if [[ "${home}" == "${repo_root}" || "${home}" == "${repo_root}/"* ]]; then
    die 5 "Generated runtime files must live outside the repository: ${home}"
  fi
  if [[ "${repo_root}" == "${home}/"* ]]; then
    die 5 "SPICEDB_HOME must not contain the repository: ${home}"
  fi
}

# state_file returns the deployment state file path.
# Args: none
state_file() {
  printf '%s/deployment.env\n' "${SPICEDB_STATE}"
}

# manifest_file returns the project-owned resource manifest path.
# Args: none
manifest_file() {
  printf '%s/resources.json\n' "${SPICEDB_STATE}"
}

# write_state writes project-owned deployment metadata.
# Args: none
write_state() {
  local file
  file="$(state_file)"
  cat > "${file}" << STATE
SPICEDB_PROJECT_NAME=${SPICEDB_PROJECT_NAME:-spicedb-validation-sdd}
SPICEDB_RUNTIME_UID=${SPICEDB_RUNTIME_UID:-}
SPICEDB_RUNTIME_GID=${SPICEDB_RUNTIME_GID:-}
SPICEDB_HOME=${SPICEDB_HOME}
SPICEDB_CONFIG=${SPICEDB_CONFIG}
SPICEDB_CERTS=${SPICEDB_CERTS}
SPICEDB_DATA=${SPICEDB_DATA}
SPICEDB_SECRETS=${SPICEDB_SECRETS}
SPICEDB_LOGS=${SPICEDB_LOGS}
SPICEDB_REPORTS=${SPICEDB_REPORTS}
SPICEDB_STATE=${SPICEDB_STATE}
SPICEDB_TMP=${SPICEDB_TMP}
STATE
  chmod 600 "${file}" || true
}

# write_resource_manifest records the project-owned Docker resource identifiers.
# Args: none
write_resource_manifest() {
  local project file
  project="${SPICEDB_PROJECT_NAME:-spicedb-validation-sdd}"
  file="$(manifest_file)"
  jq -n \
    --arg project "${project}" \
    --arg label_key "com.spicedb-validation.project" \
    --arg label_value "${project}" \
    --arg network "${project}_net" \
    --arg postgres "${project}-postgres" \
    --arg migrate "${project}-migrate" \
    --arg spicedb "${project}-spicedb" \
    '{
      project:$project,
      label_key:$label_key,
      label_value:$label_value,
      network:$network,
      containers:[$postgres,$migrate,$spicedb]
    }' > "${file}"
  chmod 600 "${file}" || true
}

# ensure_safe_runtime_target validates a path is under SPICEDB_HOME before deletion.
# Args: path
ensure_safe_runtime_target() {
  local target="$1"
  local home="${SPICEDB_HOME%/}"
  local p="${target%/}"
  [[ -n "${p}" ]] || die 5 "Refusing to operate on empty path"
  [[ "${p}" != *".."* ]] || die 5 "Refusing to operate on path containing '..': ${p}"
  [[ ! -L "${p}" ]] || die 5 "Refusing to operate on symlink path: ${p}"
  [[ "${p}" == "${home}" || "${p}" == "${home}/"* ]] || die 5 "Refusing to operate outside SPICEDB_HOME: ${p}"
}

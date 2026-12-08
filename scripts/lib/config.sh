#!/usr/bin/env bash
# Configuration loading and validation helpers.

# shellcheck source=scripts/lib/common.sh
# (sourced by caller)

SPICEDB_REQUIRED_VARS=(
  SPICEDB_HOME
  SPICEDB_CONFIG
  SPICEDB_CERTS
  SPICEDB_DATA
  SPICEDB_SECRETS
  SPICEDB_LOGS
  SPICEDB_REPORTS
  SPICEDB_STATE
  SPICEDB_TMP
)

# parse_args parses common script arguments.
# Args: script_name "$@"
# Sets: ENV_FILE, DESTROY_CONFIRM, and optional benchmark controls.
parse_args() {
  local script_name="$1"
  shift
  ENV_FILE=""
  export DESTROY_CONFIRM="false"
  BENCHMARK_REQUESTS="${BENCHMARK_REQUESTS:-200}"
  BENCHMARK_CONCURRENCY="${BENCHMARK_CONCURRENCY:-8}"
  BENCHMARK_WARMUP="${BENCHMARK_WARMUP:-20}"
  SKIP_BENCHMARK="${SKIP_BENCHMARK:-false}"
  SKIP_DESTRUCTIVE="${SKIP_DESTRUCTIVE:-false}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
    --env-file)
      [[ $# -ge 2 ]] || die 2 "Missing value for --env-file"
      ENV_FILE="$2"
      shift 2
      ;;
    --yes)
      export DESTROY_CONFIRM="true"
      shift
      ;;
    --benchmark-requests)
      [[ $# -ge 2 ]] || die 2 "Missing value for --benchmark-requests"
      BENCHMARK_REQUESTS="$2"
      shift 2
      ;;
    --benchmark-concurrency)
      [[ $# -ge 2 ]] || die 2 "Missing value for --benchmark-concurrency"
      BENCHMARK_CONCURRENCY="$2"
      shift 2
      ;;
    --benchmark-warmup)
      [[ $# -ge 2 ]] || die 2 "Missing value for --benchmark-warmup"
      BENCHMARK_WARMUP="$2"
      shift 2
      ;;
    --skip-benchmark)
      SKIP_BENCHMARK="true"
      shift
      ;;
    --skip-destructive)
      SKIP_DESTRUCTIVE="true"
      shift
      ;;
    -h | --help)
      usage "${script_name}"
      exit 0
      ;;
    *)
      die 2 "Unknown argument: $1"
      ;;
    esac
  done
  [[ -n "${ENV_FILE}" ]] || die 2 "--env-file is required"
}

# usage prints basic usage.
# Args: script_name
usage() {
  local script_name="$1"
  cat >&2 << USAGE
Usage: ${script_name} --env-file /absolute/path/to/env [options]

Options:
  --yes                          Confirm destructive actions (destroy.sh)
  --benchmark-requests N         Benchmark request count (verify.sh)
  --benchmark-concurrency N      Benchmark concurrency (verify.sh)
  --benchmark-warmup N           Benchmark warmup requests (verify.sh)
  --skip-benchmark               Skip benchmark measurement (verify.sh)
  --skip-destructive             Skip isolated destruction verification (verify.sh)
USAGE
}

# load_env_file safely loads KEY=VALUE assignments from an env file.
# Args: env_file_path
load_env_file() {
  local env_file="$1"
  [[ -f "${env_file}" ]] || die 3 "Env file not found or not a regular file: ${env_file}"
  [[ -r "${env_file}" ]] || die 3 "Env file not readable: ${env_file}"
  is_abs_path "${env_file}" || die 3 "Env file path must be absolute: ${env_file}"

  local line raw key value lineno=0
  while IFS= read -r raw || [[ -n "${raw}" ]]; do
    lineno=$((lineno + 1))
    line="${raw%$'\r'}"
    [[ -z "$(trim "${line}")" ]] && continue
    [[ "${line}" =~ ^[[:space:]]*# ]] && continue
    if [[ ! "${line}" =~ ^[A-Za-z_][A-Za-z0-9_]*= ]]; then
      die 3 "Invalid env line ${lineno}: expected KEY=VALUE"
    fi
    key="${line%%=*}"
    value="${line#*=}"
    # Reject unsafe shell metacharacters and control chars in values; values are treated as literals.
    if [[ "${value}" =~ [\$\`\;\|\&\>\<\(\)\{\}] ]]; then
      die 3 "Unsafe characters in env value for ${key} at line ${lineno}"
    fi
    if [[ "${value}" =~ [[:cntrl:]] ]]; then
      die 3 "Control characters not allowed in env value for ${key} at line ${lineno}"
    fi
    # Strip surrounding single/double quotes if present (literal content only).
    if [[ "${value}" =~ ^\".*\"$ ]]; then
      value="${value:1:${#value}-2}"
    elif [[ "${value}" =~ ^\'.*\'$ ]]; then
      value="${value:1:${#value}-2}"
    fi
    printf -v "${key}" '%s' "${value}"
    export "${key?}"
  done < "${env_file}"
}

# validate_required_vars ensures required SPICEDB_* vars are set and absolute.
# Args: none
validate_required_vars() {
  local var value
  for var in "${SPICEDB_REQUIRED_VARS[@]}"; do
    value="${!var:-}"
    [[ -n "${value}" ]] || die 4 "Required variable is missing: ${var}"
    is_abs_path "${value}" || die 4 "Required variable must be an absolute path: ${var}"
  done
}

# validate_runtime_paths ensures configured paths are under SPICEDB_HOME.
# Args: none
validate_runtime_paths() {
  local home="${SPICEDB_HOME%/}"
  local var value
  [[ -n "${home}" && "${home}" != "/" ]] || die 4 "SPICEDB_HOME must not be the filesystem root"
  [[ -d "${home}" || ! -e "${home}" ]] || die 4 "SPICEDB_HOME exists but is not a directory: ${home}"
  for var in SPICEDB_CONFIG SPICEDB_CERTS SPICEDB_DATA SPICEDB_SECRETS SPICEDB_LOGS SPICEDB_REPORTS SPICEDB_STATE SPICEDB_TMP; do
    value="${!var%/}"
    if [[ "${value}" != "${home}" && "${value}" != "${home}/"* ]]; then
      die 4 "${var} must be under SPICEDB_HOME (${home}): ${value}"
    fi
  done
}

# validate_optional_settings validates optional non-secret settings when present.
# Args: none
validate_optional_settings() {
  local loopback="${SPICEDB_LOOPBACK_ADDR:-127.0.0.1}"
  local grpc_port="${SPICEDB_GRPC_PORT:-50051}"
  local http_port="${SPICEDB_HTTP_PORT:-8443}"
  [[ "${loopback}" == "127.0.0.1" || "${loopback}" == "::1" || "${loopback}" =~ ^127\. ]] || die 4 "SPICEDB_LOOPBACK_ADDR must be loopback"
  [[ "${grpc_port}" =~ ^[0-9]+$ && "${grpc_port}" -ge 1 && "${grpc_port}" -le 65535 ]] || die 4 "SPICEDB_GRPC_PORT must be a valid TCP port"
  [[ "${http_port}" =~ ^[0-9]+$ && "${http_port}" -ge 1 && "${http_port}" -le 65535 ]] || die 4 "SPICEDB_HTTP_PORT must be a valid TCP port"
  [[ "${grpc_port}" != "${http_port}" ]] || die 4 "SPICEDB_GRPC_PORT and SPICEDB_HTTP_PORT must differ"
  if [[ -n "${SPICEDB_PROJECT_NAME:-}" ]]; then
    [[ "${SPICEDB_PROJECT_NAME}" =~ ^[a-z0-9][a-z0-9_.-]*$ ]] || die 4 "SPICEDB_PROJECT_NAME contains invalid characters"
  fi
  if [[ -n "${SPICEDB_POSTGRES_DB:-}" ]]; then
    [[ "${SPICEDB_POSTGRES_DB}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] || die 4 "SPICEDB_POSTGRES_DB contains invalid characters"
  fi
  if [[ -n "${SPICEDB_POSTGRES_USER:-}" ]]; then
    [[ "${SPICEDB_POSTGRES_USER}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] || die 4 "SPICEDB_POSTGRES_USER contains invalid characters"
  fi
  if [[ -n "${SPICEDB_POSTGRES_ADMIN_USER:-}" ]]; then
    [[ "${SPICEDB_POSTGRES_ADMIN_USER}" =~ ^[a-zA-Z_][a-zA-Z0-9_]*$ ]] || die 4 "SPICEDB_POSTGRES_ADMIN_USER contains invalid characters"
  fi
}

# resolve_runtime_identity derives the uid/gid used by service containers.
# Running services as the invoking user lets mounted key files stay least-privilege
# without requiring privileged ownership changes.
# Args: none
resolve_runtime_identity() {
  SPICEDB_RUNTIME_UID="$(id -u)"
  SPICEDB_RUNTIME_GID="$(id -g)"
  [[ "${SPICEDB_RUNTIME_UID}" =~ ^[0-9]+$ ]] || die 4 "Unable to determine runtime uid"
  [[ "${SPICEDB_RUNTIME_GID}" =~ ^[0-9]+$ ]] || die 4 "Unable to determine runtime gid"
  export SPICEDB_RUNTIME_UID SPICEDB_RUNTIME_GID
}

# load_and_validate_config loads env file and validates config.
# Args: env_file_path
load_and_validate_config() {
  local env_file="$1"
  load_env_file "${env_file}"
  validate_required_vars
  validate_runtime_paths
  validate_optional_settings
  resolve_runtime_identity
}

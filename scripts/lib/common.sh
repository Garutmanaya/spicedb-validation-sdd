#!/usr/bin/env bash
# Common shell helpers for spicedb-validation-sdd.

# log_info prints an informational message to stderr.
# Args: message...
log_info() {
  printf '[INFO] %s\n' "$*" >&2
}

# log_error prints an error message to stderr.
# Args: message...
log_error() {
  printf '[ERROR] %s\n' "$*" >&2
}

# die prints an error and exits with provided code (default 1).
# Args: [exit_code] message...
die() {
  local exit_code=1
  if [[ $# -gt 1 && "$1" =~ ^[0-9]+$ ]]; then
    exit_code="$1"
    shift
  fi
  log_error "$*"
  exit "${exit_code}"
}

# require_cmd verifies a command exists in PATH.
# Args: command_name
require_cmd() {
  local cmd="$1"
  command -v "${cmd}" > /dev/null 2>&1 || die 127 "Required command not found: ${cmd}"
}

# is_abs_path checks whether a path is absolute.
# Args: path
is_abs_path() {
  [[ "$1" == /* ]]
}

# redact_value returns a redacted marker for sensitive output.
# Args: value
redact_value() {
  local value="$1"
  if [[ -z "${value}" ]]; then
    printf '<empty>'
  else
    printf '<redacted>'
  fi
}

# trim removes leading/trailing ASCII whitespace.
# Args: value
trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "${s}"
}

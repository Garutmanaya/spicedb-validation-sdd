#!/usr/bin/env bash
# Secret generation and redaction helpers.

# secret_paths initializes secret-related globals.
# Args: none
secret_paths() {
  POSTGRES_ADMIN_PASSWORD_FILE="${SPICEDB_SECRETS}/postgres_admin_password"
  POSTGRES_PASSWORD_FILE="${SPICEDB_SECRETS}/spicedb_db_password"
  SPICEDB_API_KEY_FILE="${SPICEDB_SECRETS}/spicedb_api_key"
  PGPASSFILE_PATH="${SPICEDB_SECRETS}/pgpass"
}

# generate_secret creates a random secret value.
# Args: none
generate_secret() {
  if command -v openssl > /dev/null 2>&1; then
    openssl rand -hex 32
  else
    python3 - << 'PY'
import secrets
print(secrets.token_hex(32))
PY
  fi
}

# ensure_secret_file creates a secret file if missing.
# Args: file_path
ensure_secret_file() {
  local file="$1"
  if [[ -f "${file}" ]]; then
    [[ -s "${file}" ]] || die 7 "Secret file exists but is empty: ${file}"
    chmod 600 "${file}" || true
    return 0
  fi
  local value
  value="$(generate_secret)"
  umask 077
  printf '%s' "${value}" > "${file}"
  chmod 600 "${file}" || true
}

# ensure_secrets creates required secret files without printing values.
# Args: none
ensure_secrets() {
  secret_paths
  ensure_secret_file "${POSTGRES_ADMIN_PASSWORD_FILE}"
  ensure_secret_file "${POSTGRES_PASSWORD_FILE}"
  ensure_secret_file "${SPICEDB_API_KEY_FILE}"
}

# write_pgpass_file writes a PGPASSFILE for the SpiceDB database role.
# Args: db_name db_user
write_pgpass_file() {
  local db_name="$1"
  local db_user="$2"
  local password
  secret_paths
  password="$(tr -d '\n' < "${POSTGRES_PASSWORD_FILE}")"
  [[ -n "${password}" ]] || die 7 "Database password secret is empty"
  umask 077
  printf '%s:%s:%s:%s:%s\n' "postgres" "5432" "${db_name}" "${db_user}" "${password}" > "${PGPASSFILE_PATH}"
  printf '%s:%s:%s:%s:%s\n' "localhost" "5432" "${db_name}" "${db_user}" "${password}" >> "${PGPASSFILE_PATH}"
  printf '%s:%s:%s:%s:%s\n' "127.0.0.1" "5432" "${db_name}" "${db_user}" "${password}" >> "${PGPASSFILE_PATH}"
  chmod 600 "${PGPASSFILE_PATH}" || true
}

# redact_stream redacts known secret values from stdin.
# Args: none (reads secrets from files if present)
redact_stream() {
  secret_paths
  python3 -c 'import sys
from pathlib import Path
secrets=[]
for name in sys.argv[1:]:
    try:
        secret=Path(name).read_text(encoding="utf-8").strip()
    except FileNotFoundError:
        continue
    except (OSError, UnicodeError):
        sys.stderr.write("Unable to read secret material for redaction\n")
        sys.exit(1)
    if secret:
        secrets.append(secret)
data=sys.stdin.read()
for secret in secrets:
    data=data.replace(secret,"<redacted>")
sys.stdout.write(data)' "${POSTGRES_ADMIN_PASSWORD_FILE}" "${POSTGRES_PASSWORD_FILE}" "${SPICEDB_API_KEY_FILE}"
}

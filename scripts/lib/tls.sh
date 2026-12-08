#!/usr/bin/env bash
# TLS/certificate helpers for local CA and service certs.

# tls_paths initializes TLS-related path globals.
# Args: none
tls_paths() {
  : "${SPICEDB_CERTS:?SPICEDB_CERTS must be set}"
  CA_KEY="${SPICEDB_CERTS}/ca.key.pem"
  CA_CERT="${SPICEDB_CERTS}/ca.cert.pem"
  POSTGRES_KEY="${SPICEDB_CERTS}/postgres.key.pem"
  POSTGRES_CERT="${SPICEDB_CERTS}/postgres.cert.pem"
  SPICEDB_KEY="${SPICEDB_CERTS}/spicedb.key.pem"
  SPICEDB_CERT="${SPICEDB_CERTS}/spicedb.cert.pem"
}

# cert_is_valid checks cert exists, is not expired, and matches key if provided.
# Args: cert_path [key_path] [expected_cn]
cert_is_valid() {
  local cert="$1"
  local key="${2:-}"
  local cn="${3:-}"
  [[ -f "${cert}" ]] || return 1
  openssl x509 -in "${cert}" -noout > /dev/null 2>&1 || return 1
  openssl x509 -checkend 0 -noout -in "${cert}" > /dev/null 2>&1 || return 1
  if [[ -n "${cn}" ]]; then
    openssl x509 -in "${cert}" -noout -subject -nameopt RFC2253 | grep -F "CN=${cn}" > /dev/null 2>&1 || return 1
  fi
  if [[ -n "${key}" ]]; then
    [[ -f "${key}" ]] || return 1
    local cert_pub key_pub
    cert_pub="$(openssl x509 -in "${cert}" -noout -pubkey 2> /dev/null | openssl pkey -pubin -outform pem 2> /dev/null | sha256sum | awk '{print $1}')" || return 1
    key_pub="$(openssl pkey -in "${key}" -pubout -outform pem 2> /dev/null | sha256sum | awk '{print $1}')" || return 1
    [[ "${cert_pub}" == "${key_pub}" ]] || return 1
  fi
  return 0
}

# ensure_local_ca creates a local CA when missing/invalid.
# Args: none
ensure_local_ca() {
  tls_paths
  if cert_is_valid "${CA_CERT}" "${CA_KEY}" "spicedb-validation-local-ca"; then
    return 0
  fi
  log_info "Generating local CA certificate"
  openssl req -x509 -newkey rsa:4096 -sha256 -days 365 -nodes \
    -keyout "${CA_KEY}" -out "${CA_CERT}" \
    -subj "/CN=spicedb-validation-local-ca" > /dev/null 2>&1
  chmod 600 "${CA_KEY}" || true
  chmod 644 "${CA_CERT}" || true
}

# _openssl_extfile writes a temp extfile for SAN/cert usage.
# Args: dns_csv
_openssl_extfile() {
  local dns_csv="$1"
  local file
  file="$(mktemp "${SPICEDB_TMP}/tls-ext.XXXXXX")"
  {
    printf 'basicConstraints=CA:FALSE\n'
    printf 'keyUsage=digitalSignature,keyEncipherment\n'
    printf 'extendedKeyUsage=serverAuth,clientAuth\n'
    printf 'subjectAltName='
    local IFS=,
    local item first=1
    for item in ${dns_csv}; do
      if [[ ${first} -eq 0 ]]; then printf ','; fi
      printf 'DNS:%s' "${item}"
      first=0
    done
    printf '\n'
  } > "${file}"
  printf '%s' "${file}"
}

# ensure_service_cert creates or preserves a service cert.
# Args: service_name cert_path key_path cn dns_csv
ensure_service_cert() {
  local service_name="$1"
  local cert="$2"
  local key="$3"
  local cn="$4"
  local dns_csv="$5"
  local ext
  if cert_is_valid "${cert}" "${key}" "${cn}"; then
    return 0
  fi
  log_info "Generating TLS certificate for ${service_name}"
  ext="$(_openssl_extfile "${dns_csv}")"
  local csr
  csr="$(mktemp "${SPICEDB_TMP}/${service_name}.csr.XXXXXX")"
  openssl req -new -newkey rsa:2048 -nodes -keyout "${key}" -out "${csr}" -subj "/CN=${cn}" > /dev/null 2>&1
  openssl x509 -req -in "${csr}" -CA "${CA_CERT}" -CAkey "${CA_KEY}" -CAcreateserial \
    -out "${cert}" -days 365 -sha256 -extfile "${ext}" > /dev/null 2>&1
  rm -f "${csr}" "${ext}" "${SPICEDB_CERTS}/ca.srl"
  chmod 600 "${key}" || true
  chmod 644 "${cert}" || true
}

# ensure_tls_materials ensures CA and service certs exist and are valid.
# Args: none
ensure_tls_materials() {
  tls_paths
  require_cmd openssl
  ensure_local_ca
  ensure_service_cert "postgres" "${POSTGRES_CERT}" "${POSTGRES_KEY}" "postgres" "postgres,localhost"
  ensure_service_cert "spicedb" "${SPICEDB_CERT}" "${SPICEDB_KEY}" "spicedb" "spicedb,localhost"
}

# verify_tls_files validates required TLS files for deployment.
# Args: none
verify_tls_files() {
  tls_paths
  cert_is_valid "${CA_CERT}" "${CA_KEY}" "spicedb-validation-local-ca" || die 6 "Invalid CA certificate/key"
  cert_is_valid "${POSTGRES_CERT}" "${POSTGRES_KEY}" "postgres" || die 6 "Invalid postgres certificate/key"
  cert_is_valid "${SPICEDB_CERT}" "${SPICEDB_KEY}" "spicedb" || die 6 "Invalid spicedb certificate/key"
}

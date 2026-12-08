# Security Standards

## Transport and Identity
- TLS is required for all service network communications.
- Verify certificate chains and endpoint identity for every client connection.
- Use a local CA and separate service certificates; document trust chain.
- Never mount the CA private key into service containers.

## Service Hardening
- PostgreSQL connections use `sslmode=verify-full`; PostgreSQL port is not published.
- SpiceDB API ports bind to loopback only.
- Run version-matched migration before startup; do not start on migration/config failure.
- Do not execute `sudo` or modify host infrastructure.

## Secrets and Sensitive Data
- No plaintext secrets in Git, config files, DSNs, command arguments, logs, or reports.
- Store credentials in dedicated files under `SPICEDB_SECRETS` with least-privilege permissions.
- Use `PGPASSFILE` with password-free PostgreSQL DSNs.
- Do not print secrets in diagnostics; redact sensitive values.
- OVR-001 (documented exception only): SpiceDB API key may be delivered from a secret file into the server process environment. Document scope, justification, and handling; prefer stronger native mechanisms when available.

## Authorization Safety
- Fail closed on authorization, authentication, TLS, or validation errors.
- Use synthetic identities/data only; no production credentials or PII.
- Preserve unrelated resources during validation and cleanup.

## Configuration and Execution
- Load runtime config from external `--env-file`; `.env.example` is the contract only.
- Validate required vars and paths before mutation; no silent defaults.
- Never execute arbitrary shell expressions from configuration.

## Exceptions and Reporting
- Record unsupported or unavailable security mechanisms in `issues.md` with impact and mitigation.
- Mark affected verification as BLOCKED/FAIL when a required security control cannot be enforced.

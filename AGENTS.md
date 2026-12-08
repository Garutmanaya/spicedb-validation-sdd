# AGENTS.md

## Purpose
Global guidance for `spicedb-validation-sdd`, a standalone SpiceDB authorization validation project using synthetic identities.

## Read First
- `docs/standards/architecture.md`
- `docs/standards/project-structure.md`
- `docs/standards/security-standards.md`
- `docs/standards/shell-coding-standards.md`
- `docs/standards/python-coding-standards.md`
- `docs/standards/testing-standards.md`
- `openspec/config.yaml`

## Project Rules
- Keep global conventions in `docs/standards/`; keep capability requirements in OpenSpec specs.
- Do not create implementation code or phase specifications unless explicitly requested.
- Do not add functionality outside the approved scope.
- Create implementation directories only when required by an approved task.

## Runtime and Config
- Use external env file via `--env-file`; treat `.env.example` as the contract only.
- Required runtime vars: `SPICEDB_HOME`, `SPICEDB_CONFIG`, `SPICEDB_CERTS`, `SPICEDB_DATA`, `SPICEDB_SECRETS`, `SPICEDB_LOGS`, `SPICEDB_REPORTS`, `SPICEDB_STATE`, `SPICEDB_TMP`.
- Keep generated runtime files outside the repository.
- No hardcoded deployment values or silent defaults. Validate config and paths before mutation.
- Never execute arbitrary shell expressions from configuration.

## Security
- TLS for all service network communications; verify cert chains and endpoint identity.
- PostgreSQL uses `sslmode=verify-full`; do not publish PostgreSQL port.
- Bind SpiceDB API ports to loopback only.
- No plaintext secrets in Git, config, DSNs, args, logs, or reports.
- Never mount the CA private key into service containers.
- Use `PGPASSFILE` with password-free PostgreSQL DSNs.
- OVR-001 (documented exception only): SpiceDB API key may be delivered from a secret file into server process environment.
- Fail closed on authorization errors. Do not run `sudo` or modify host infrastructure.
- Record unsupported security mechanisms in `issues.md`.

## Engineering
- Shell: Google Shell Style Guide, 2-space indent, functions + `main()`, reuse `scripts/lib/`, quote expansions, meaningful exit codes, run `bash -n`, ShellCheck, `shfmt`.
- Python: uv + Python 3.12, `pyproject.toml`/lock when needed, venv outside repo, `pathlib`, explicit errors, no secrets in diagnostics.
- Tests: automate positive/negative/boundary cases with synthetic data; record PASS/FAIL/BLOCKED in `SPICEDB_REPORTS`; preserve unrelated resources; mark complete only after verification.

## OpenSpec
- Follow native OpenSpec templates and schema-driven workflow.
- Do not duplicate requirements across artifacts.

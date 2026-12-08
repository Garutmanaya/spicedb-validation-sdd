# Architecture Standards

## Objective
- Provide a standalone SpiceDB authorization validation environment using synthetic agent and user identities.

## Approved Stack
- Linux, Docker Compose, SpiceDB 1.57.0, PostgreSQL 17.12.
- Bash for operations; Python 3.12 with uv only when required.
- OpenSpec 2.3.0 for specification workflow.

## System Shape
- Single standalone SpiceDB service backed by persistent PostgreSQL.
- Run version-matched datastore migration before SpiceDB startup; fail startup on migration failure.
- Use native SpiceDB HTTPS and gRPC APIs only.
- Use native relationship-based authorization and caveats only.
- No external authorization gateway, no LLM integration, no custom policy engine.

## Boundaries
- `compose.yaml` defines services/networks/volumes; runtime values come from external env.
- `schemas/` holds SpiceDB schema; `relationships/` holds synthetic relationship data.
- `scripts/` holds operational and validation entrypoints; reusable logic lives in `scripts/lib/`.
- `tests/fixtures/` holds synthetic identities and deterministic test inputs.

## Runtime and Data
- All mutable runtime state lives under `SPICEDB_HOME` subpaths (`CONFIG/CERTS/DATA/SECRETS/LOGS/REPORTS/STATE/TMP`).
- PostgreSQL data is persistent and outside the repository.
- Validation is repeatable: setup, execute, verify, and report without manual host mutation.

## Safety Invariants
- Validate configuration and paths before any mutation.
- Fail closed on missing config, invalid paths, TLS/auth errors, or migration errors.
- Do not add components or capabilities outside approved scope.

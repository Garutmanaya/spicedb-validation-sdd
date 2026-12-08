# Design

## Context

This change defines the phase-1 validation baseline for a standalone SpiceDB deployment (see `proposal.md` - Why/What Changes). The project is standards-driven: global conventions live in `docs/standards/`, and capability behavior is defined in `openspec/changes/phase1-spicedb-validation/specs/`. The environment is local-only, uses synthetic identities, and must be secure-by-default with auditable evidence.

Constraints that shape the design:
- External runtime config only (`--env-file`); `.env.example` is contract; required `SPICEDB_*` paths validated before mutation.
- TLS everywhere with chain/hostname verification; PostgreSQL `sslmode=verify-full`; PostgreSQL unpublished; SpiceDB APIs loopback-only.
- No plaintext secrets in repo/args/logs/reports; CA private key never mounted into services; PGPASSFILE for password-free DSNs.
- OVR-001 is the only allowed exception (API key from secret file into server process environment), documented with evidence.
- Fail closed; no sudo; no host infrastructure changes; preserve unrelated resources.

## Goals / Non-Goals

**Goals:**
- Define a deterministic deploy/verify/destroy lifecycle for pinned SpiceDB 1.57.0 + PostgreSQL 17.12.
- Define security controls that make insecure operation fail closed and observable.
- Define a synthetic authorization model covering agent delegation, user entitlements, caveats, and consistency semantics.
- Define automated verification that produces redacted, repeatable evidence and benchmark measurements.

**Non-Goals:**
- Production hardening, HA/clustering, external gateway/UI, real identities/transactions, or AgentNebula integration.
- Inventing performance acceptance thresholds or unsupported native security capabilities.

## Decisions

### 1. Compose-based standalone topology with explicit lifecycle gates
- **Decision:** Use Docker Compose as the only runtime orchestrator with pinned images, named project-owned resources, and three entrypoints (`deploy.sh`, `verify.sh`, `destroy.sh`). `deploy.sh` performs preflight -> runtime-dir/cert/secret preparation -> datastore migration job -> SpiceDB startup -> readiness checks.
- **Rationale:** Meets repeatability and migration-before-startup requirements with minimal moving parts.
- **Alternatives considered:** Manual docker commands (rejected: error-prone, weak repeatability); Kubernetes/kind (rejected: out of scope/complex).

### 2. Strict external config loader with safe parsing
- **Decision:** Require `--env-file <path>` for lifecycle scripts; load via a controlled parser (allow only `KEY=VALUE` assignments for known keys, no command substitution, no shell execution). Validate required `SPICEDB_*` vars, absolute/allowed paths, and writable/expected directory properties before any mutation. Generate missing runtime subdirectories only under configured `SPICEDB_HOME`.
- **Rationale:** Prevents config injection and accidental host mutation; enforces "no silent defaults".
- **Alternatives considered:** `source`ing env file (rejected: executes arbitrary shell); implicit `.env` (rejected: hidden defaults).

### 3. Local PKI and TLS-first service wiring
- **Decision:** Generate a local CA and separate certs/keys for PostgreSQL and SpiceDB (server identity + client where needed). Store materials under `SPICEDB_CERTS`/`SPICEDB_SECRETS` with least-privilege modes. Mount only required cert/key material per service; CA private key remains outside containers. Configure SpiceDB with native TLS for gRPC/HTTPS; configure PostgreSQL TLS and require clients to use `sslmode=verify-full` and hostname verification. Bind SpiceDB API ports to `127.0.0.1`; do not publish PostgreSQL.
- **Rationale:** Satisfies end-to-end TLS, identity verification, and key isolation requirements.
- **Alternatives considered:** Self-signed per-service certs without CA (rejected: weaker trust model); published DB port for debugging (rejected: violates security requirement).

### 4. Secret handling with file-based credentials and OVR-001 boundary
- **Decision:** Store PostgreSQL password and SpiceDB API key as dedicated secret files; use `PGPASSFILE` and password-free DSNs. For SpiceDB, prefer native file-based key loading if verified for 1.57.0; otherwise use OVR-001: read secret file and inject into the SpiceDB server process environment at container start without logging value. Never pass secrets via CLI args. Redact sensitive values in all command output and reports.
- **Rationale:** Minimizes exposure while allowing a documented, bounded exception.
- **Alternatives considered:** DSN with embedded password (rejected); mounting key into arbitrary env files in repo (rejected).

### 5. Authorization model uses native schema, relationships, and caveats
- **Decision:** Define a schema with organization/agent/service/resource/user relations and caveated purchase permission. Model synthetic orgs/agents (Travel Mobility, Inventory Replenishment) and users (`user-a/b/c`). Enforce: same-org allow; cross-org default deny; explicit directional grants (no reciprocity/transitivity). User search/purchase entitlements are resource-scoped; `user-a` unconditional valid purchase; `user-b` caveated by `amount_cents <= 500000` stored in relationship context; `user-c` denied. Purchase requires agent allow AND user allow.
- **Rationale:** Directly exercises native SpiceDB relationships/caveats with clear positive/negative/boundary cases.
- **Alternatives considered:** App-side filtering (rejected: not native authorization); multiple caveat params (rejected: adds ambiguity).

### 6. Consistency-aware verification and fail-closed handling
- **Decision:** Verification selects consistency explicitly: `fully_consistent` or `at_least_as_fresh` (with write/delete ZedToken) for freshness-sensitive checks; `at_exact_snapshot` for combined agent+user decisions using a common snapshot token. Tests capture ZedTokens from mutations and verify revocation effects. Any expired/invalid snapshot, datastore unavailability, or missing consistency guarantee is recorded as error/BLOCKED/FAIL (never allow).
- **Rationale:** Makes correctness and freshness observable and prevents false positives.
- **Alternatives considered:** `minimize_latency` for all checks (rejected: nondeterministic freshness).

### 7. Automated verification as evidence-producing harness
- **Decision:** `verify.sh` is the single entrypoint. It runs ordered suites: config/path safety, static quality (`bash -n`, ShellCheck, shfmt; Python checks only if Python artifacts exist), deployment/TLS/auth checks, schema/relationship load, authorization/consistency scenarios, persistence/restart, and destruction safety. Disruptive tests run against isolated project-owned instances/namespaces. Reports (JSON/markdown/text as implemented later) go to `SPICEDB_REPORTS` with timestamp, case IDs, expected/actual, PASS/FAIL/BLOCKED, versions, and redacted logs. Benchmark mode measures throughput and p50/p95/p99 with configurable dataset/concurrency/consistency/warmup/duration and records hardware/errors; no thresholds.
- **Rationale:** Single auditable gate with safe isolation and no secret leakage.
- **Alternatives considered:** Manual checklist (rejected); running disruptive tests on main instance (rejected: unsafe).

### 8. Safe cleanup and rollback behavior
- **Decision:** Track project-owned resources via labels/names and a state record under `SPICEDB_STATE`. `destroy.sh` requires explicit confirmation (`--yes` or equivalent) and removes only recorded project-owned resources; it validates ownership before dependency removal. Rollback on failed deploy is "fail closed + report + optional destroy of partial project-owned resources"; no automatic destructive rollback without confirmation. Unrelated files/resources are never touched.
- **Rationale:** Prevents accidental data loss and satisfies preservation requirements.
- **Alternatives considered:** best-effort `docker compose down` without ownership checks (rejected: unsafe).

## Risks / Trade-offs

- [OVR-001 process-env key exposure within container] -> Use secret file source, minimal scope, no logging, document exception; prefer native file-based mechanism if verified.
- [Certificate rotation/reload may be unsupported] -> Investigate and record evidence; if unsupported, document in `issues.md` and treat as limitation (not claimed).
- [SpiceDB/Postgres version-specific TLS/auth flags differ] -> Pin versions and validate with automated negative tests; fail closed on misconfiguration.
- [Benchmark noise on shared hosts] -> Record hardware/load/context, use warmup/configurable runs, report measurements only.
- [Destructive test could harm unrelated resources] -> Isolated instances, ownership markers, explicit confirmation, dry-run/idempotent checks.
- [Port collisions on loopback] -> Preflight checks with actionable errors; no silent port remapping.

## Migration Plan

1. Preflight: validate external env file, required vars, paths, tools, and loopback port availability.
2. Prepare runtime dirs under `SPICEDB_HOME`; generate/load CA, certs, and secret files with safe permissions.
3. Start PostgreSQL (TLS-enabled, private); run version-matched SpiceDB datastore migration; fail on error.
4. Start SpiceDB with TLS and configured auth; run readiness and security smoke checks.
5. Load schema/relationships fixtures; run `verify.sh` suites and write redacted reports to `SPICEDB_REPORTS`.
6. Rollback/cleanup: on failure keep evidence, exit nonzero; operator may run confirmed `destroy.sh` to remove only project-owned resources.

## Open Questions

- None that block this plan. Native support for credential-file loading, mTLS, credential rotation, and API privilege separation will be verified during implementation and recorded (including `issues.md` when unsupported).

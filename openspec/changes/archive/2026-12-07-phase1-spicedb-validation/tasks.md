# Tasks

## 1. Configuration contract and safe scaffolding

- [x] 1.1 Create `.env.example` with required `SPICEDB_*` variables and comments-only contract (no secrets/default deployment values) and verify required keys match `docs/standards` and spec expectations.
- [x] 1.2 Implement shared shell preflight in `scripts/lib/` for argument parsing, safe env-file loading (no shell eval), required-var checks, and path validation under `SPICEDB_HOME`; verify positive/negative shell tests cover missing vars, invalid paths, and unsafe input rejection.
- [x] 1.3 Implement runtime directory bootstrap for `CONFIG/CERTS/DATA/SECRETS/LOGS/REPORTS/STATE/TMP` with least-privilege handling and no-repo mutation; verify idempotent creation and permission checks pass.

## 2. Deployment lifecycle and persistence

- [x] 2.1 Create `compose.yaml` and deployment config templates for pinned SpiceDB 1.57.0/PostgreSQL 17.12 with private DB networking, loopback API binds, and externalized runtime paths; verify `docker compose config` (with test env) renders expected pinned services/ports/mounts.
- [x] 2.2 Implement `deploy.sh` to run preflight, generate missing secrets/certs, start PostgreSQL, run version-matched SpiceDB migration, then start SpiceDB with readiness checks; verify deploy succeeds on clean env and fails closed when migration/readiness fails.
- [x] 2.3 Implement project-owned resource/state tracking and idempotent redeploy behavior that preserves valid certs/data; verify repeated deploy does not duplicate resources and preserves existing authorization data.
- [x] 2.4 Implement `destroy.sh` with explicit confirmation, ownership checks, and dependency-removal safety gates; verify unconfirmed runs are non-destructive and confirmed runs remove only project-owned resources.

## 3. TLS, credentials, and security verification

- [x] 3.1 Implement local CA/service certificate generation and validation helpers (separate certs, hostname/SAN coverage, expiry checks) with cert reuse on valid redeploy; verify cert inspection and negative cases reject untrusted/expired/hostname-mismatch connections.
- [x] 3.2 Implement secure PostgreSQL and SpiceDB TLS wiring (`sslmode=verify-full`, CA trust, no plaintext) and key isolation checks (CA private key never mounted into services); verify TLS-positive tests pass and plaintext/misconfigured-TLS tests fail closed.
- [x] 3.3 Implement file-based API credential generation/preservation and OVR-001-compliant server key delivery path with redaction safeguards; verify valid/missing/invalid credential tests pass and no secret appears in args/logs/reports.
- [x] 3.4 Add security investigation/reporting for native credential-file loading, mTLS, credential rotation, and API privilege separation; verify `issues.md` records unsupported/unverified mechanisms with evidence and impact.

## 4. Authorization model and scenario fixtures

- [x] 4.1 Create SpiceDB schema and deterministic fixtures for organizations, agents, users (`user-a/b/c`), resources, and relationships; verify schema/fixture load succeeds and represents required identities/scopes.
- [x] 4.2 Implement agent-authorization test cases (same-org allow, cross-org default deny, explicit directional grant, non-reciprocal/non-transitive, unknown identity deny, dynamic revoke); verify automated PASS/FAIL/BLOCKED results.
- [x] 4.3 Implement user and contextual authorization test cases (all-user search, user-a allow, user-b caveat boundary at 500000 cents, user-c deny, scoped-resource deny, invalid/missing/malformed/unsupported context reject, request-context cannot override limit, dynamic limit update); verify automated results.
- [x] 4.4 Implement combined agent+user authorization checks at a common snapshot and fail-closed handling for conditional/incomplete decisions; verify both-decision-required scenarios and denial paths.

## 5. Consistency, reporting, and verification entrypoint

- [x] 5.1 Implement consistency-aware test helpers that select explicit consistency modes, capture write/delete ZedTokens, and use `at_exact_snapshot` for combined decisions; verify freshness-sensitive revocation checks observe expected state.
- [x] 5.2 Implement negative consistency tests for expired/invalid snapshots and datastore-unavailable conditions (isolated/disruptive instance); verify errors fail closed and are reported as BLOCKED/FAIL, not allow.
- [x] 5.3 Implement `verify.sh` as the single entrypoint orchestrating config/path safety, quality checks (`bash -n`, ShellCheck, shfmt, and applicable Python checks when present), security/authz/persistence/destruction suites, and benchmark measurement; verify nonzero exit on failed/blocked mandatory checks.
- [x] 5.4 Implement redacted report generation under `SPICEDB_REPORTS` capturing expected/actual, PASS/FAIL/BLOCKED, versions, and benchmark metrics/context (throughput, p50/p95/p99, dataset/concurrency/consistency/warmup/duration/hardware/errors) with no thresholds; verify report contains required fields and no secrets.

## 6. Final validation and handoff readiness

- [x] 6.1 Run project quality gates for changed artifacts (`bash -n` on shell scripts, ShellCheck, shfmt check) and fix issues; verify commands exit successfully.
- [x] 6.2 Execute `verify.sh` against a clean environment using an external env file and confirm evidence/report paths under `SPICEDB_REPORTS`; verify all mandatory checks pass or blocked/failures are explicitly reported.
- [x] 6.3 Validate the OpenSpec change with strict mode and ensure artifacts/specs are consistent; verify `openspec validate phase1-spicedb-validation --strict` passes.

## Workflow follow-up

- After implementation, run the apply/verification workflow and archive the change only when review/verification requirements are satisfied.
- Record any unsupported security mechanisms discovered during implementation in `issues.md` before archive.

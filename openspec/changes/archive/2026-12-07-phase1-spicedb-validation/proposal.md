# Proposal

## Why

The project needs a secure, repeatable way to validate native SpiceDB authorization behavior before any broader integration. This change establishes a standalone, persistent validation baseline using synthetic identities so security and authorization semantics can be verified deterministically.

## What Changes

- Add a standalone Docker Compose deployment for SpiceDB 1.57.0 and PostgreSQL 17.12 with pinned images, external env-file configuration, validated runtime paths, and migration-before-startup lifecycle.
- Add operational entrypoints for deploy, verify, and destroy with safe resource tracking, confirmation-gated cleanup, and preservation of unrelated resources.
- Add secure-communication controls: local CA/service certificates, native TLS for SpiceDB HTTPS/gRPC and PostgreSQL (`sslmode=verify-full`), loopback-only API exposure, private PostgreSQL, and certificate/key isolation checks.
- Add file-based SpiceDB API credential handling and authentication validation (valid/missing/invalid), with credential leakage prevention and documented OVR-001 handling.
- Add persistent schema/relationship storage and authorization scenarios for synthetic agent/user identities, including delegation, scoped entitlements, caveated purchase limits, consistency-token checks, and dynamic grant/revocation behavior.
- Add automated verification and reporting (security, authorization, persistence, consistency, destruction safety, quality checks, and benchmark measurement without invented thresholds).

## Capabilities

### New Capabilities
- `standalone-deployment`: Secure standalone SpiceDB+PostgreSQL deployment lifecycle, configuration validation, migration gating, readiness, and safe cleanup.
- `secure-communication`: End-to-end TLS, certificate lifecycle/validation behavior, private networking, and key isolation for service communication.
- `api-authentication`: File-based SpiceDB API credential management and caller authentication behavior, independent of authorization identities.
- `authorization-persistence`: Durable schema/relationship storage, restart/redeploy preservation, migration compatibility, and restricted database operations.
- `agent-authorization`: Synthetic organization/agent relationship model for same-org, cross-org grant, denial, and dynamic revocation behavior.
- `user-authorization`: Synthetic user entitlement model requiring combined agent and user authorization at a common snapshot.
- `contextual-authorization`: Native caveat-based purchase-limit enforcement with strict context validation and dynamic limit updates.
- `authorization-consistency`: Explicit consistency-mode selection, ZedToken/snapshot usage, and fail-closed handling for freshness/consistency errors.
- `automated-validation`: Single-entry verification covering security/authorization/persistence/destruction checks, quality gates, and benchmark measurement/reporting.

### Modified Capabilities
<!-- None. No existing specs. -->

## Impact

- Affected areas (planned): `compose.yaml`, `.env.example`, `config/`, `scripts/` (`lib/`, `validation/`), `schemas/`, `relationships/`, `tests/fixtures/`, `docs/standards/` references, `issues.md`, and runtime artifacts under external `SPICEDB_*` paths.
- Dependencies/systems: Docker Compose, SpiceDB 1.57.0, PostgreSQL 17.12, Bash tooling, Python 3.12+uv (only if needed), TLS tooling, OpenSpec.
- Security/runtime constraints: external `--env-file` only; required `SPICEDB_*` vars validated before mutation; no hardcoded defaults; no arbitrary shell eval from config; TLS everywhere with endpoint verification; PostgreSQL `sslmode=verify-full` and unpublished port; SpiceDB APIs loopback-only; no plaintext secrets; no CA key mount; `PGPASSFILE`/password-free DSNs; OVR-001 only as documented exception; fail closed; no sudo/host infra changes; unsupported mechanisms recorded in `issues.md`.
- Out of scope: production deployment, distributed SpiceDB clusters, external authorization gateway, administration UI, real user data/transactions, and AgentNebula integration.

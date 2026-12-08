# Testing Standards

## Scope
- Automate verification for all in-scope behavior; no manual-only acceptance.
- Cover positive, negative, and boundary cases, including authorization deny/fail-closed paths.

## Test Data and Isolation
- Use synthetic agent/user identities and deterministic fixtures only.
- Store fixtures under `tests/fixtures/`; keep tests independent and repeatable.
- Preserve unrelated resources and data; clean up only test-owned artifacts.

## Execution and Evidence
- Validate runtime config/paths before tests mutate state.
- Run tests via documented scripts/commands; capture command, outcome, and relevant context.
- Record each case as `PASS`, `FAIL`, or `BLOCKED` with reason/evidence.
- Store verification reports under `SPICEDB_REPORTS` (outside repo) with timestamps and scope.

## Security in Tests
- No plaintext secrets in fixtures, logs, command arguments, or reports.
- Use TLS/secure connection settings required by security standards during integration tests.
- Treat missing required security controls as `BLOCKED` or `FAIL`, not skipped success.

## Completion Criteria
- A task is complete only after required verification passes.
- Failed or blocked tests must include actionable diagnostics and next steps.
- Do not claim coverage for unexecuted scenarios.

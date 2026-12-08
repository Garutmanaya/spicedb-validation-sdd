# automated-validation Specification

## Purpose

Provide a single automated verification entrypoint that proves security, authorization, persistence, consistency, and safe cleanup behavior with auditable evidence.

## Requirements

### Requirement: verify.sh is the single validation entrypoint
The system SHALL provide a single `verify.sh` entrypoint that orchestrates automated validation and returns nonzero status for failed or blocked mandatory checks.

#### Scenario: All mandatory checks pass
- **WHEN** `verify.sh` completes and all mandatory checks pass
- **THEN** the command exits with status code 0

#### Scenario: Mandatory check fails or is blocked
- **WHEN** any mandatory check fails or is blocked
- **THEN** `verify.sh` exits nonzero and reports the failing or blocked check

### Requirement: Validation covers security and authorization behavior
The system SHALL automate positive, negative, and boundary tests for deployment, secure communication, API authentication, persistence, authorization scenarios, and consistency behavior.

#### Scenario: Security controls verified
- **WHEN** verification runs
- **THEN** it validates TLS enforcement, certificate rejection cases, loopback/private exposure, credential handling, and secret-leakage prevention

#### Scenario: Authorization scenarios verified
- **WHEN** verification runs
- **THEN** it validates same-org allow, cross-org deny/default/grant rules, unknown identity denial, user entitlement boundaries, caveat limits, and dynamic revocation effects

### Requirement: Disruptive and destructive checks are isolated and safe
The system SHALL run disruptive tests against isolated test instances and SHALL verify destruction safety without harming unrelated resources.

#### Scenario: Disruptive test isolation
- **WHEN** a test requires restart, failure injection, or destructive cleanup
- **THEN** the test uses an isolated project-owned instance and records cleanup status

#### Scenario: Destroy verification preserves unrelated resources
- **WHEN** destruction verification runs
- **THEN** it confirms only project-owned resources are removed and unrelated files/resources remain

### Requirement: Quality checks and evidence are recorded
The system SHALL run configuration/path safety validation, ShellCheck, shfmt, and applicable project quality checks, and SHALL record auditable evidence without secrets.

#### Scenario: Quality gates executed
- **WHEN** verification runs in a prepared environment
- **THEN** required quality checks execute and their results are captured in the report

#### Scenario: Evidence report is complete
- **WHEN** verification completes
- **THEN** a report under `SPICEDB_REPORTS` records expected/actual results, PASS/FAIL/BLOCKED status, component versions, and relevant evidence with secrets redacted

### Requirement: Benchmark measurement is reported without thresholds
The system SHALL measure permission-check throughput and p50/p95/p99 latency using configurable workloads and SHALL report measurement context without inventing acceptance thresholds.

#### Scenario: Benchmark metrics recorded
- **WHEN** benchmark verification runs
- **THEN** the report records throughput, p50/p95/p99 latency, dataset size, concurrency, consistency mode, warmup, duration, hardware context, and errors

#### Scenario: No invented threshold
- **WHEN** benchmark results are reported
- **THEN** the report presents measurements and observations without pass/fail performance thresholds unless an approved threshold is later specified

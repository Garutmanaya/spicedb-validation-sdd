# authorization-consistency Specification

## Purpose

Ensure authorization decisions use explicit consistency controls so freshness-sensitive checks and combined decisions are deterministic and fail closed.

## Requirements

### Requirement: Consistency modes are selected explicitly
The system SHALL select consistency modes explicitly for authorization operations and SHALL NOT rely on unspecified defaults for freshness-sensitive checks.

#### Scenario: Explicit mode is recorded
- **WHEN** a validation performs permission checks or reads requiring freshness guarantees
- **THEN** the request specifies the consistency mode used

### Requirement: Freshness-sensitive checks use strong consistency
The system SHALL use `fully_consistent` or `at_least_as_fresh` for freshness-sensitive permission checks.

#### Scenario: Post-write freshness check
- **WHEN** a permission check must observe a completed relationship write or deletion
- **THEN** the check uses `fully_consistent` or `at_least_as_fresh` with the relevant ZedToken

### Requirement: Combined decisions use exact snapshots
The system SHALL evaluate combined agent and user authorization decisions at an `at_exact_snapshot` token.

#### Scenario: Shared snapshot for combined decision
- **WHEN** a combined purchase decision is evaluated
- **THEN** both agent and user checks use the same `at_exact_snapshot` token

### Requirement: Revocation effects are verified with tokens
The system SHALL verify permission changes after relationship revocation using write/deletion ZedTokens and freshness-aware reads.

#### Scenario: Revocation observed
- **WHEN** a relationship is revoked and a ZedToken is obtained
- **THEN** a subsequent check using an appropriate freshness mode confirms access is denied

### Requirement: Consistency failures fail closed
The system SHALL treat expired snapshots, datastore failures, and unavailable consistency guarantees as errors and SHALL NOT return permission grants.

#### Scenario: Expired snapshot
- **WHEN** an authorization check uses an expired or invalid snapshot token
- **THEN** the operation returns an error and no allow decision is accepted

#### Scenario: Datastore unavailable
- **WHEN** consistency cannot be guaranteed because the datastore is unavailable
- **THEN** the operation fails closed with an error

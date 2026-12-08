# authorization-persistence Specification

## Purpose

Persist SpiceDB authorization state in PostgreSQL so validation data survives restarts and remains protected by least-privilege access.

## Requirements

### Requirement: Schemas and relationships persist across restarts
The system SHALL store SpiceDB schemas and relationships in PostgreSQL and SHALL preserve them across service restarts.

#### Scenario: Restart preserves authorization state
- **WHEN** schemas and relationships are written and SpiceDB/PostgreSQL services are restarted
- **THEN** previously written schemas and relationships remain readable and enforce the same authorization decisions

### Requirement: Redeploy preserves persistent authorization data
The system SHALL preserve existing PostgreSQL-backed authorization data during repeated deployment when persistent data is intact.

#### Scenario: Repeated deployment retains data
- **WHEN** the operator runs deployment again without requesting destructive cleanup
- **THEN** existing authorization data remains available after deployment completes

### Requirement: Datastore migration is version-compatible
The system SHALL run datastore migration compatible with the deployed SpiceDB version before serving requests.

#### Scenario: Compatible migration
- **WHEN** the datastore schema version is compatible with SpiceDB 1.57.0
- **THEN** migration completes and the service becomes ready

#### Scenario: Incompatible migration
- **WHEN** datastore migration detects an incompatible or failed migration state
- **THEN** startup is blocked and the failure is reported

### Requirement: Database privileges are least-privilege
The system SHALL configure database credentials used by SpiceDB with only privileges required for operation.

#### Scenario: Required operations succeed
- **WHEN** SpiceDB performs schema and relationship read/write operations needed for validation
- **THEN** the operations succeed using the configured database identity

#### Scenario: Unauthorized database operation is denied
- **WHEN** the SpiceDB database identity attempts an operation outside its required privileges
- **THEN** the operation is denied and the denial is recorded as evidence

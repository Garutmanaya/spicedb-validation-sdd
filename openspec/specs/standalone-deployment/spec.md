# standalone-deployment Specification

## Purpose

Provide a repeatable, secure standalone SpiceDB and PostgreSQL deployment lifecycle for authorization validation.

## Requirements

### Requirement: External configuration is validated before mutation
The system SHALL load runtime configuration only from an operator-supplied external environment file and SHALL validate required `SPICEDB_*` variables and runtime paths before creating or modifying resources.

#### Scenario: Valid external configuration
- **WHEN** the operator runs a deployment command with a valid external env file containing all required `SPICEDB_*` variables and valid paths
- **THEN** the system accepts the configuration and proceeds with preflight checks

#### Scenario: Missing required configuration
- **WHEN** a required `SPICEDB_*` variable is missing or a referenced path is invalid
- **THEN** the system fails closed with an actionable error and performs no destructive mutation

#### Scenario: Unsafe configuration input is rejected
- **WHEN** configuration contains unexpected executable content or values that cannot be safely parsed
- **THEN** the system rejects the configuration without executing the content

### Requirement: Deployment is deterministic and version-pinned
The system SHALL deploy SpiceDB and PostgreSQL using Docker Compose with pinned image versions and project-owned resource identifiers.

#### Scenario: Pinned deployment
- **WHEN** deployment is executed with the approved configuration
- **THEN** the system starts SpiceDB 1.57.0 and PostgreSQL 17.12 images defined by the project configuration

#### Scenario: Repeatable deployment
- **WHEN** the operator runs deployment again against an already deployed environment
- **THEN** the system reconciles project-owned resources to the declared state without creating duplicate project resources

### Requirement: Datastore migration gates service startup
The system SHALL complete version-compatible SpiceDB datastore migration before exposing SpiceDB for validation.

#### Scenario: Migration succeeds before startup
- **WHEN** deployment starts and datastore migration completes successfully
- **THEN** SpiceDB starts only after migration success and readiness checks pass

#### Scenario: Migration failure blocks startup
- **WHEN** datastore migration fails or compatibility cannot be confirmed
- **THEN** SpiceDB is not started for validation and the deployment reports a failed state

### Requirement: Lifecycle commands are safe and verifiable
The system SHALL provide `deploy.sh`, `verify.sh`, and `destroy.sh` entrypoints that track project-owned resources and protect unrelated resources.

#### Scenario: Readiness verification
- **WHEN** `verify.sh` checks a healthy deployment
- **THEN** it confirms required services are ready and reports a passing deployment result

#### Scenario: Destructive cleanup requires confirmation
- **WHEN** an operator invokes `destroy.sh` without explicit confirmation
- **THEN** no destructive action is performed and the command exits nonzero

#### Scenario: Cleanup preserves unrelated resources
- **WHEN** confirmed destruction runs in an environment containing unrelated files and Docker resources
- **THEN** only project-owned resources are removed and unrelated resources remain untouched

#### Scenario: Dependency removal is ownership-gated
- **WHEN** cleanup considers removing a dependency installed for the project
- **THEN** the dependency is removed only when project ownership and dependency safety are established

# api-authentication Specification

## Purpose

Control SpiceDB API caller authentication using file-based credentials while keeping caller identity separate from authorization subjects.

## Requirements

### Requirement: File-based API credentials are managed securely
The system SHALL generate file-based SpiceDB API credentials when missing, preserve them across redeployments, and store them with restricted access.

#### Scenario: Credential generation
- **WHEN** deployment runs and no API credential file exists
- **THEN** the system generates a credential file in the configured secrets location with least-privilege access

#### Scenario: Credential preservation
- **WHEN** deployment runs and a valid credential file already exists
- **THEN** the system preserves the existing credential and does not expose it in output

### Requirement: API authentication enforces valid credentials
The system SHALL accept requests with a valid API credential and SHALL reject requests with missing or invalid credentials.

#### Scenario: Valid credential accepted
- **WHEN** a caller invokes a protected SpiceDB API with the valid credential
- **THEN** the request is authenticated

#### Scenario: Missing credential rejected
- **WHEN** a caller invokes a protected SpiceDB API without a credential
- **THEN** the request is rejected with an authentication error

#### Scenario: Invalid credential rejected
- **WHEN** a caller invokes a protected SpiceDB API with an invalid credential
- **THEN** the request is rejected with an authentication error

### Requirement: API authentication is independent of authorization identities
The system SHALL treat API caller credentials as transport/API access control only and SHALL NOT grant agent or user authorization based solely on credential possession.

#### Scenario: Credential does not imply subject permissions
- **WHEN** a caller presents a valid API credential but references an unauthorized synthetic subject
- **THEN** authorization checks for that subject are evaluated by relationships and are denied when no permission exists

### Requirement: Credential handling prevents leakage and follows approved exception
The system SHALL prevent credential leakage and SHALL follow OVR-001 for any secret-file-to-process-environment delivery.

#### Scenario: No credential leakage in artifacts
- **WHEN** deployment, verification, or logs are produced
- **THEN** plaintext credentials do not appear in Git-tracked files, command arguments, logs, or reports

#### Scenario: OVR-001 exception is controlled
- **WHEN** SpiceDB requires API key delivery through process environment
- **THEN** the key is sourced from a secret file, the exception is documented, and no stronger native file-based mechanism is claimed without evidence

### Requirement: Native authentication capabilities are investigated
The system SHALL investigate native credential-file loading, mTLS, credential rotation, and API privilege separation and SHALL report unsupported capabilities.

#### Scenario: Capability is unsupported or unverified
- **WHEN** a native capability cannot be verified in the selected versions
- **THEN** the system records the limitation in `issues.md` and does not claim the capability as supported

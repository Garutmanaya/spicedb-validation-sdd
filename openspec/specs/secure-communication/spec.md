# secure-communication Specification

## Purpose

Ensure all service communication for the validation environment is authenticated by TLS and isolated to trusted local endpoints.

## Requirements

### Requirement: Service endpoints enforce TLS with verified identity
The system SHALL enforce TLS for SpiceDB HTTPS, SpiceDB gRPC, and PostgreSQL connections and SHALL verify certificate chains and endpoint identity.

#### Scenario: Trusted TLS connection succeeds
- **WHEN** a client connects using the local CA trust chain and a valid service hostname
- **THEN** the connection is established successfully

#### Scenario: Plaintext connection is rejected
- **WHEN** a client attempts a plaintext connection to a protected service endpoint
- **THEN** the connection is rejected

#### Scenario: Untrusted or mismatched certificate is rejected
- **WHEN** a client presents or receives an untrusted certificate or a hostname that does not match the endpoint identity
- **THEN** the connection is rejected

#### Scenario: Expired certificate is rejected
- **WHEN** a service certificate has expired
- **THEN** new TLS connections using that certificate are rejected

### Requirement: PostgreSQL uses verify-full TLS and remains private
The system SHALL configure PostgreSQL clients with `sslmode=verify-full` and SHALL NOT publish the PostgreSQL port outside the project network.

#### Scenario: PostgreSQL TLS verification
- **WHEN** SpiceDB connects to PostgreSQL
- **THEN** the connection uses TLS with full certificate and hostname verification

#### Scenario: PostgreSQL network isolation
- **WHEN** deployment is inspected from the host network perspective
- **THEN** no PostgreSQL port is published to the host

### Requirement: Certificate material is managed securely
The system SHALL generate a local CA and separate service certificates, preserve valid certificates during redeployment, and isolate private key material.

#### Scenario: Initial certificate generation
- **WHEN** deployment runs without existing valid certificate material
- **THEN** the system generates a local CA and separate service certificates required for operation

#### Scenario: Redeploy preserves valid certificates
- **WHEN** deployment runs and existing certificates are valid
- **THEN** the system reuses the existing certificates without unnecessary replacement

#### Scenario: Private key isolation is enforced
- **WHEN** service containers and runtime mounts are inspected
- **THEN** the CA private key is not mounted into service containers and service private keys are accessible only where required

### Requirement: Network exposure is minimized
The system SHALL bind SpiceDB API ports to loopback only and SHALL disable unused auxiliary network listeners.

#### Scenario: API ports are loopback-only
- **WHEN** SpiceDB services are running
- **THEN** HTTPS and gRPC API ports are reachable only from loopback

#### Scenario: Unused listeners are disabled
- **WHEN** service configuration is verified
- **THEN** auxiliary listeners not required for validation are disabled or not exposed

### Requirement: Certificate rotation support is investigated
The system SHALL document whether certificate rotation and reload are supported by the selected components and record unsupported mechanisms.

#### Scenario: Rotation capability is evidenced
- **WHEN** certificate rotation or reload is tested or vendor behavior is verified
- **THEN** the result is recorded as supported with evidence or unsupported in `issues.md` with impact

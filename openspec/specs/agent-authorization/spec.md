# agent-authorization Specification

## Purpose

Model and enforce synthetic agent-to-agent authorization boundaries across organizations using native SpiceDB relationships.

## Requirements

### Requirement: Synthetic organization and agent identities are represented
The system SHALL define synthetic organizations and agents for Travel Mobility and Inventory Replenishment with explicit membership and ownership relationships.

#### Scenario: Known identities are recognized
- **WHEN** the schema and relationships are loaded
- **THEN** `travel-orchestrator`, `airline-agent`, `hotel-agent`, `inventory-orchestrator`, and `supplier-agent` are recognized with their organization ownership

#### Scenario: Unknown identity is denied
- **WHEN** an authorization check references an identity not present in the model
- **THEN** the check returns no permission

### Requirement: Same-organization invocation is permitted
The system SHALL allow agent invocation within the same organization when the relationship model grants that permission.

#### Scenario: Travel orchestrator invokes airline agent
- **WHEN** `travel-orchestrator` requests invocation of `airline-agent` in Travel Mobility
- **THEN** the permission check returns allowed

#### Scenario: Travel orchestrator invokes hotel agent
- **WHEN** `travel-orchestrator` requests invocation of `hotel-agent` in Travel Mobility
- **THEN** the permission check returns allowed

#### Scenario: Inventory orchestrator invokes supplier agent
- **WHEN** `inventory-orchestrator` requests invocation of `supplier-agent` in Inventory Replenishment
- **THEN** the permission check returns allowed

### Requirement: Cross-organization invocation is denied by default
The system SHALL deny cross-organization agent invocation unless an explicit grant exists.

#### Scenario: Cross-organization default denial
- **WHEN** `travel-orchestrator` requests invocation of `supplier-agent` without an explicit grant
- **THEN** the permission check returns denied

### Requirement: Cross-organization grants are explicit and non-transitive
The system SHALL allow cross-organization invocation only through explicit, directional relationship grants that do not imply reciprocity or transitivity.

#### Scenario: Explicit grant allows invocation
- **WHEN** an explicit grant allows `travel-orchestrator` to invoke `supplier-agent`
- **THEN** the permission check returns allowed

#### Scenario: Grant is not reciprocal
- **WHEN** only `travel-orchestrator` to `supplier-agent` is granted
- **THEN** `supplier-agent` invoking `travel-orchestrator` remains denied

#### Scenario: Grant is not transitive
- **WHEN** an explicit grant allows one cross-organization invocation
- **THEN** no additional cross-organization invocation is permitted beyond the granted relationship

### Requirement: Agent relationship changes apply dynamically
The system SHALL apply agent relationship creation and revocation without restarting SpiceDB.

#### Scenario: Revocation removes access
- **WHEN** an existing cross-organization grant is revoked
- **THEN** a subsequent permission check denies the previously granted invocation without a service restart

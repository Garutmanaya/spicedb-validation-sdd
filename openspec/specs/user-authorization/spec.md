# user-authorization Specification

## Purpose

Enforce synthetic user entitlements for agent-mediated actions with scoped resources and combined agent-user authorization decisions.

## Requirements

### Requirement: Synthetic users have defined search and purchase entitlements
The system SHALL represent synthetic users `user-a`, `user-b`, and `user-c` with scoped search and purchase entitlements.

#### Scenario: All users can search airline services
- **WHEN** `user-a`, `user-b`, or `user-c` requests airline search permission for an authorized airline-search resource
- **THEN** the permission check returns allowed

#### Scenario: User A has unrestricted valid purchase entitlement
- **WHEN** `user-a` requests purchase permission for an authorized purchase resource with a valid transaction amount
- **THEN** the user-permission portion returns allowed

#### Scenario: User B has conditional purchase entitlement
- **WHEN** `user-b` requests purchase permission for an authorized purchase resource
- **THEN** the result is conditional on caveat evaluation rather than unconditional allow

#### Scenario: User C has no purchase entitlement
- **WHEN** `user-c` requests purchase permission for a purchase resource
- **THEN** the permission check returns denied

### Requirement: User permissions are resource-scoped
The system SHALL evaluate user permissions only for resources the user is authorized to access.

#### Scenario: Unauthorized resource is denied
- **WHEN** a user requests an action on a resource outside their authorized scope
- **THEN** the permission check returns denied

### Requirement: Purchase requires combined agent and user authorization
The system SHALL require both agent authorization and user authorization for purchase actions.

#### Scenario: Both decisions allow
- **WHEN** the invoking agent is authorized and the user is authorized for the purchase
- **THEN** the combined purchase decision allows the action

#### Scenario: Agent denied blocks purchase
- **WHEN** the user is authorized but the invoking agent is not authorized
- **THEN** the combined purchase decision denies the action

#### Scenario: User denied blocks purchase
- **WHEN** the invoking agent is authorized but the user is not authorized
- **THEN** the combined purchase decision denies the action

### Requirement: Combined decisions use a common snapshot
The system SHALL evaluate combined agent and user authorization decisions at a common consistency snapshot.

#### Scenario: Common snapshot evaluation
- **WHEN** a purchase decision requires both agent and user checks
- **THEN** both checks are evaluated at the same explicit snapshot token

### Requirement: User entitlement revocation applies dynamically
The system SHALL apply user entitlement revocation without restarting SpiceDB.

#### Scenario: Revoked entitlement denies access
- **WHEN** a previously granted user entitlement is revoked
- **THEN** a subsequent permission check denies the action without a service restart

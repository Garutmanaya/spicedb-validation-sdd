# contextual-authorization Specification

## Purpose

Apply native SpiceDB caveats to enforce bounded, context-validated purchase limits for conditional user entitlements.

## Requirements

### Requirement: Purchase limits are enforced by native caveats
The system SHALL represent purchase amounts as positive integer USD cents and SHALL enforce User B's purchase limit using a native SpiceDB caveat.

#### Scenario: Amount within limit is allowed
- **WHEN** `user-b` requests purchase authorization with `amount_cents=500000` and supported context
- **THEN** the caveated permission evaluates to allowed

#### Scenario: Amount above limit is denied
- **WHEN** `user-b` requests purchase authorization with `amount_cents=500001`
- **THEN** the caveated permission evaluates to denied

### Requirement: Invalid purchase context is rejected
The system SHALL reject purchase authorization requests with missing, zero, negative, malformed, or unsupported-currency amount context.

#### Scenario: Missing amount is rejected
- **WHEN** `user-b` requests purchase authorization without `amount_cents`
- **THEN** the request fails validation or returns a non-allow decision and is not treated as authorized

#### Scenario: Non-positive amount is rejected
- **WHEN** `user-b` requests purchase authorization with `amount_cents=0` or a negative value
- **THEN** the request fails validation or returns a non-allow decision

#### Scenario: Malformed or unsupported currency context is rejected
- **WHEN** `user-b` requests purchase authorization with a malformed amount or unsupported currency context
- **THEN** the request fails validation or returns a non-allow decision

### Requirement: Caveat limits come from trusted relationship context
The system SHALL store the purchase limit in relationship context and SHALL NOT allow request context to override the configured limit.

#### Scenario: Request cannot raise configured limit
- **WHEN** request context attempts to supply a higher limit than the stored relationship context
- **THEN** authorization is evaluated using the stored relationship limit and the over-limit purchase is denied

### Requirement: Conditional results do not authorize purchase
The system SHALL treat conditional or incomplete caveat results as not authorized for purchase execution.

#### Scenario: Missing context yields no authorization
- **WHEN** caveat evaluation cannot produce a deterministic allow decision due to missing required context
- **THEN** the purchase action is denied

### Requirement: Purchase limits can be updated dynamically
The system SHALL support dynamic purchase limit updates through relationship changes without restarting SpiceDB.

#### Scenario: Updated limit takes effect
- **WHEN** the stored purchase limit for `user-b` is updated and a subsequent check is performed
- **THEN** the new limit is enforced without a service restart

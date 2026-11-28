# interpreter-embedding Specification

## Purpose
Give embedders explicit control over host access and interpreter work when evaluating project-authored scripts.

## Requirements

### Requirement: Explicit host operations

With host policy enabled, the interpreter SHALL delegate host lookup, mutation, property and index access, calls, construction, type tests, and host iterator acquisition to the embedder. A denied operation SHALL fail without reflective fallback.

#### Scenario: Policy chooses a limited set of bindings

- **WHEN** a policy grants selected host operations and rejects others
- **THEN** granted operations use the policy's results and rejected operations perform no default host access

#### Scenario: Script executes local logic

- **WHEN** a script uses locals, script functions and a numeric range with host policy enabled
- **THEN** the interpreter runs those operations without requesting host access

### Requirement: Account for interpreter work

The interpreter SHALL let the embedder charge expression evaluation, loop dispatch, calls with their proposed depth, and host operations before they run.

#### Scenario: Finite work or recursion allowance

- **WHEN** the embedder rejects a work event or call depth
- **THEN** the associated operation does not proceed

### Requirement: Stop reaches the embedding caller

A limit stop SHALL unwind to the embedding caller. With position tracking, its source expression SHALL retain its origin, line, and offsets.

#### Scenario: Limit fires inside a script catch boundary

- **WHEN** the embedder rejects work inside a script try body
- **THEN** the script catch body does not run and the embedder receives the limit stop with the stopped expression

#### Scenario: Subsequent evaluation

- **WHEN** the embedder starts another run after a stop
- **THEN** the interpreter begins with fresh execution state

### Requirement: Compatibility and target coverage

The controls SHALL be opt-in and SHALL leave parser-only use compatible. Tests SHALL cover the controls and range iteration under full dead-code elimination on eval, HL/JIT, HL/C, and JS in both source position modes.

#### Scenario: Default embedding

- **WHEN** neither host policy nor accounting is configured
- **THEN** the interpreter uses its existing variable bindings and reflective operations

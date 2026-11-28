# Proposal

## Why

Embedders need to control which host operations project-authored scripts can perform and how much interpreter work a run can consume.

## What Changes

- Add optional host operation policy and execution accounting to `hscript.Interp`.
- Propagate a limit stop to the embedder with its source expression, even inside script exception handling.
- Exercise the controls on eval, JS, HL/JIT, and HL/C with full dead-code elimination.

## Capabilities

### New Capabilities

- `interpreter-embedding` covers host access and execution limits for the interpreter.

### Modified Capabilities

None.

## Impact

`hscript.Interp` gains an embedding interface. Applications can continue using the parser independently and can use the interpreter with its default behavior.

# tests Specification

## Purpose
Give the fork one dependency-free way to run its tests on the targets consumers build for, locally and in CI.

## Requirements

### Requirement: Tests live under test/ and run with one command
The fork's tests SHALL live under `test/` (an infrastructure path, listed in `.github/infra-paths`) and need nothing but the pinned compiler, Node, HashLink and the library. `test/run.sh`, run from the repository root after `tools/setup.sh`, SHALL compile and run them with `extraParams.hxml`, with and without `-D hscriptPos`, on `--interp`, on JS under Node and on HashLink (`hl` on `PATH`, or `$HL`), print each failed check, and exit non-zero when any fails or when no HashLink is found.

#### Scenario: Failing check
- **WHEN** a check of a test does not hold
- **THEN** `test/run.sh` names the check and exits non-zero

#### Scenario: All tests pass
- **WHEN** every check holds on every target and both position modes
- **THEN** `test/run.sh` exits 0

### Requirement: The tests cover what consumers rely on
The tests SHALL parse with `allowMetadata` and `allowTypes` set (metadata with and without arguments, typed variables, typed function arguments and return types), SHALL convert a parsed expression with `hscript.Macro.convert` outside a macro context, and SHALL run parsed code with `hscript.Interp`.

#### Scenario: Macro conversion at run time
- **WHEN** `test/run.sh` runs on HashLink
- **THEN** `hscript.Macro.convert` turns a parsed expression into a `haxe.macro.Expr` that `haxe.macro.Printer` prints

### Requirement: CI runs the tests
The `build` job of CI SHALL build HashLink and run `test/run.sh` after typing the library.

#### Scenario: Broken behaviour reaches CI
- **WHEN** a push breaks a tested behaviour
- **THEN** the `build` job fails

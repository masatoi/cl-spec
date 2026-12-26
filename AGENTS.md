# Repository Guidelines

@prompts/repl-driven-development.md
@prompts/common-lisp-expert.md

**Current status: MVP vertical slice.** Normalization, validation, structured
explain, spec introspection, the check-it generator backend, `defproperty` and
the property runner with seed, replay and shrinking are implemented, as are
function specs (`defspec-function`, `check-function`, `check-call`,
`function-spec-data`) in
their expanded §73.1 D1 range: required/optional positional, keyword and rest arguments,
primary or fixed multiple return values, and explicit `:post-values` bindings,
or a required error outcome via `:signals`. A function spec may instead declare
named `:cases`, each with one `:when` condition and one of `:returns`, `:signals`
or `:either`. Use `:either` to specify both outcomes when the documentation
allows either. The checker calls the target once and checks the outcome that
occurred. Exactly one case must match each input the common `:pre` admits.
Zero matches, several matches or a signalling guard produce a contract-side
`:case-selection` error without calling the target. Reports include per-case
calls and never-called cases, plus `:returned` and `:signaled` counts for
`:either` cases. The selected case name joins the failure identity.
Case-carrying contracts refuse instrumentation. Expected-error contracts are not
supported by runtime instrumentation. A function spec may also declare a
top-level `:capture` of ordered `(NAME FORM)` bindings observed before the call
and a `:state-post` (top-level for a case-less contract, or inside each case)
checked after a passed outcome; a capture variable is not a target argument, a
capture or state-post failure keeps the recorded phase and evidence rather than
inferring either from a condition's class, and such a state-observing contract without an explicit fixture
is not shrunk, replayed from a past result, persisted as a counterexample
artifact or instrumented in this version. Capture observes a value and does not
copy it, and this feature does not restore anything. A direct one-shot check
(`check-call`, `call-check-result`, `call-check-data`) validates one
caller-supplied raw argument list through the same single-trial path -- binding,
`:pre`, `:capture`, exclusive case selection, one target call, outcome and
`:state-post` classification -- with no generation, shrinking or replay, and it
works in the core system without check-it.
Custom generators (`defgenerator`, no-argument bodies), whole-argument generators,
and scoped runtime instrumentation (`:input`, `:output`, `:post`) are implemented.
Field-aware keyword plist specs support required/optional keys, closed records,
structured errors, introspection and check-it generation/shrinking. Field metadata
is separated from storage representation in `src/field-spec.lisp`. Alist and
hash-table field specs share that base through a `:test` clause that fixes key
comparison, presence-versus-NIL and alist duplicate-key semantics. Struct and
CLOS field specs (`object-of`) observe instances through explicit readers; they
validate and introspect but need a custom generator to construct values. Tagged
unions (`tagged-by`) dispatch on an explicit tag reader, validate only the
matching branch, name it in errors, and let `sample :branch` target one branch.
Homogeneous maps (`hash-table-of`, `alist-of`) constrain every key with one spec
and every value with another under a declared `:test`, with optional
`:min-count`/`:max-count`; they validate, report key and value violations through
`:entry-path`, introspect, and generate and shrink with keys distinct under the
test, where a key redraw consumes the request's generation budget.
AND generation selects one source by a fixed policy — a unique custom conjunct,
numeric folding, or the first ordinarily constructible conjunct — and enforces
the remaining conjuncts through a request-shared bounded filter whose attempts,
rejections and exhaustion are reported. Exhausting the finite budget signals
`generation-budget-exhausted` and is never a claim that the spec is
unsatisfiable. Validation predicates and readers are contractually
non-destructive — they must not modify their input or anything reachable from it
— and cl-spec neither detects nor restores a violation. Human-readable views
(`describe-spec`, `describe-property`, `describe-function`,
`describe-requirements`) render registered declarations and supplied evidence.
A form in `:pre`, `:post`, `:post-values` or `:state-post` can be named with
`((KEYWORD [DOCSTRING]) FORM)`. Its label appears in the `:condition-names`
field of `function-spec-data`. Failure identity follows the form position.
The cl-mcp adapter lives in cl-mcp.

## Project Structure & Module Organization

`src/` holds the implementation, one responsibility per file, under ASDF
`package-inferred-system`: the package name equals the file path, so
`src/ir.lisp` defines `cl-spec/src/ir`. Dependencies are inferred from
`:import-from`, so adding a source file needs no `.asd` edit. `main.lisp`
re-exports the public API under the nickname `cl-spec` and contains no logic.
Tests mirror the sources in `tests/` as `*-test.lisp` and **must** be listed in
`tests.lisp` — an unlisted suite never runs.
Executable self-specifications mirror the relevant sources in `specs/`, for
example `specs/registry.lisp` and `specs/validator.lisp`. The entry point in
`specs.lisp` controls registration order. Module packages provide the inferred
ASDF dependencies and registration functions. Declaration bodies use the shared
`cl-spec/specs` namespace so registered names retain their symbol identity.

Systems beside the core are `cl-spec/check-it` (generation and shrinking),
`cl-spec/instrument` (runtime contract wrappers), `cl-spec/mutation` (comparison of
pure implementations), `cl-spec/specs` and `cl-spec/specs/mutation` (executable
self-specifications), `cl-spec/tests`, `cl-spec/examples/structured-data`,
`cl-spec/examples/function-spec-cases` and
`cl-spec/examples/stateful-withdraw`.
The core system must never load `check-it` or cl-mcp.

`examples/structured-data.lisp` is the executable integration example for the
structured-data and AND-generation features; its guide is
`docs/guides/structured-data-walkthrough.md` and its suite is
`tests/examples-test.lisp`. It is an inferred subsystem of the package-inferred
primary, not a `cl-spec.asd` entry, and its only dependency beyond `cl-spec/main`
is the check-it generator backend, declared by the bare
`:import-from #:cl-spec/src/backends/check-it` in its `defpackage`. Loading the
example therefore installs the backend while the core system stays free of
check-it. Loading the example defines functions and one class only: spec
registration and each demo are explicit entry points that use a dedicated
registry, so loading it never draws a value, runs a demo or changes `*registry*`.

`examples/function-spec-cases.lisp` is the same shape of executable example for
named per-condition cases; its guide is
`docs/guides/function-spec-cases-walkthrough.md` and its suite is
`tests/function-spec-cases-example-test.lisp`. It registers its own generator and
contracts only in `register-example!`, and each `demo-*` runs a controlled input
sequence, so neither loading nor reading it depends on what a seed draws.

`examples/stateful-withdraw.lisp` is the same shape of executable example for
`:capture` and `:state-post`; its guide is
`docs/guides/state-observation-walkthrough.md` and its suite is
`tests/stateful-withdraw-example-test.lisp`. Its generator builds a fresh
account per draw from a scripted `(BALANCE ID AMOUNT)` triple, and its
`demo-limits` entry point reports the unsupported shrinking, replay and
artifact paths rather than hiding them.

## Build, Test, and Development Commands

Develop through cl-mcp's REPL tools; run individual suites with `run-tests` so
tests execute inside the agent without shelling out. `rove cl-spec.asd` runs
the full suite in a clean process and is the fallback when the image is stale.

## Coding Style & Naming Conventions

Google Common Lisp Style Guide: 2-space indent, ≤100 columns, blank line
between top-level forms. Each `*.lisp` starts with `;;;; <path>`, then
`defpackage`, then `(in-package ...)`. Use `(:use #:cl)` and nothing else;
import every other symbol explicitly. Lower-case lisp-case, `-p` predicates,
`+constants+`, `*specials*`. Public functions, macros and classes require
docstrings — stubs included. Avoid runtime `eval` and dynamic interning.

## Testing Guidelines

Write Rove tests before implementations. Name suites after the unit under test.
Remaining stubs are tested by asserting they signal `not-implemented` with the
right operator; replace those assertions with behavioural tests as each module
is implemented. Executable public API contracts and semantic laws (specification
§68.1) live in `specs/` with scenarios and generation fixtures in
`specs/fixtures/`, loaded through `cl-spec/specs` and checked by
`tests/self-specs-test.lisp`. Extend these when adding covered APIs.
`tests/self-properties-test.lisp` additionally checks generation and replay
through `run-property` itself.
`tests/self-api-contracts-test.lisp` keeps the declared contract/property lists,
the execution set and the registry listings in agreement and checks validation
cases and projection records against hand-written expectations. The registry
contract tests in `tests/self-specs/registry-test.lisp` share
`specs/fixtures/registry.lisp` with the registry self-specification.
The state-observation schema checks live in `tests/self-specs/state-observation-test.lisp`.
The conventional suite in `tests/state-observation-test.lisp` runs without the bundle.
New test files must be listed in `tests.lisp`.
The fault-injection and repair-comparison tasks are separate from the suite and
live in `eval/`; they never run during a normal `cl-spec` load or test run.
CI runs `cl-spec/eval/function-mutations-test` separately for the worked
comparisons. The optional evaluator's own tests are in `tests/mutation-test.lisp`.

## Commit & Pull Request Guidelines

Commits are imperative and scoped (`module: action`). PRs describe the
capability change, list the commands run (`rove cl-spec.asd`, `mallet ...`,
`(asdf:compile-system :cl-spec :force :all)`) and link the specification
section they implement.

## Security & Configuration Notes

`cl-spec/instrument` rewrites fdefinitions; it is a separate system so that
production images can load cl-spec without that capability. Property bodies and
generators run arbitrary user code — treat a registry populated from untrusted
input as untrusted code (specification §45, §49). Specification-validation
predicates and readers are held to the non-destructive contract: they must not
modify their input or anything reachable from it, and cl-spec neither detects nor
repairs a violation, so a generated value's admissibility, a shrink result, and
replay determinism are not guaranteed after one.


## Verification protocol additions

Counterexample artifacts and direct stateless rechecks live in `src/counterexample.lisp`;
`src/utils/artifact-values.lisp` owns the bounded, reader-free wire codec.
`src/definition-validation.lisp` supplies object validation and explicit extension-slot
rollback hooks. Property/function/generator construction and registry writes use them.
Instrumentation status and explicit refresh remain in the separate `cl-spec/instrument`
system. Optional status self-contract registration is exposed by
`cl-spec/specs:register-instrumentation-specifications` after that system is loaded.

## Reproducible fixture contracts

Function Specs may declare inline `:fixture` with `:isolation :fresh` or
`:isolation :around`, a positive `:version`, one `:recipe` binding and compiled
`:setup` / `:cleanup` hooks. Around isolation calls a one-shot thunk inside the
caller's wrapper, including setup, call checks and cleanup.
`src/fixture.lisp` owns definition validation; `src/fixture-execution.lisp` owns
the callback lifecycle. `check-fixture` / `fixture-check-data` are core one-shot
recipe checks. Generated trials and shrink candidates rebuild state independently.
Fixture results and counterexample artifacts use v2; stateless v1 is preserved.
Recheck uses `:state-policy :fixture`. A cleanup failure aborts the run and
retains prior counterexamples separately from its run error. `check-call` never
runs fixture hooks. Fixtures remain unsupported by instrumentation.
Fresh isolation constructs in-memory state. Around isolation can use
application-defined transaction and mocking macros.
`examples/reproducible-withdraw.lisp` and its mirrored test exercise construction,
rollback, shrinking, artifact roundtrip and generator-free recheck.

The check-it runner on threaded SBCL supports the replayable run options
`:timeout`, `:trial-timeout` and `:cleanup-timeout`. Timeout evidence records the
trial and phase, keeps a retained counterexample, and records bounded fixture
cleanup separately. Worker supervision is a host responsibility.

## Evidence sufficiency protocol

`src/evidence.lisp` projects saved facts and assesses explicit version-one policies;
it never resolves the registry or executes user code. `src/trial-report.lisp` owns
normal-trial counting and backend report validation. Checked means passed + failed,
excluding rejected/error trials and all shrink candidates. Missing measurement is
not zero. Execution status and evidence assessment remain independent. Generated
and direct result projections include additive `:evidence` summaries; outer
schema/artifact versions are unchanged. See
`docs/guides/evidence-sufficiency.md` for the policy and backend protocols.

## State-machine properties

`src/state-machine.lisp` defines `defstate-machine` and the core direct checker
`check-state-machine`. A property binding contains a list of commands. The model
and target start afresh on each execution. Each step returns its next state and
an observation. Failure identity follows the command name and violation kind,
with phase and condition type for callback errors. Standard property runs,
shrinking, seed replay and v1 artifacts use the same evaluator. See
`docs/guides/state-machine-walkthrough.md` and the executable
`cl-spec/examples/withdraw-cancellation` example.

## Coverage protocol

Opt-in coverage lives in `src/coverage.lisp`, `src/coverage-report.lisp` and
`src/coverage-plist.lisp`. The check-it targeting provider is separate in
`src/backends/check-it-coverage.lisp`. Coverage counts ordinary trials only, does
not add predicate calls and saves bucket snapshots before target mutation.
Both modes record plist field coverage. The `:observe` mode also records signs
and boundaries for required positional arguments with inline integer ranges.
The `:exercise` plan still targets only plist dimensions.
Missing measurement is not zero. Fixture recipes are not call-argument coverage;
checked coverage waits for cleanup. See `docs/guides/coverage.md` and the approved
`docs/superpowers/specs/2026-09-27-coverage-protocol-design.md`.

# Changelog

## Unreleased

- Draw larger numbers from open numeric domains. `(range integer 0 *)` never
  exceeded 80 and `integer` never exceeded 10, so a function that breaks at 100
  passed with every seed. About one draw in four now widens to a power of two, up
  to 16384 from the bound, or from zero without a bound. The rest are as small as
  before. This covers `integer`, `fixnum`, `real`, `rational`, the float types
  and their one-sided ranges. Integer counterexamples still shrink towards zero
  by bisection, so that function now reports 100.
  [Issue #255](https://github.com/masatoi/cl-spec/issues/255)

### Upgrading from 1.4.1

- The same seed draws different inputs for these domains, and for any argument
  drawn after one of them. Ranges with two finite bounds and one-sided ranges
  whose bound is 2048 or more from zero draw as before on their own. Saved
  counterexamples store their input and can still be rechecked.
- A check that passed can now fail, run longer or reject more inputs in `:pre`.
  If the function supports only smaller inputs, declare its upper bound, for
  example `(range integer 0 1000)`. 16384 limits the wider draws, not every
  value: as before, a large finite range elsewhere in the same run also enlarges
  `integer` and `real` draws.
- Real and float counterexamples are simplified but not searched for a threshold,
  so they can be larger than before.

## v1.4.1

- Keep the caller's `*registry*` visible to callbacks in
  `cl-spec/mutation:check-mutations`. With a different `:registry`, a predicate
  that reads the dynamic default could reverse `:detected`, `:missed` and
  `:false-rejection`. The selected registry still supplies the contract. Rerun
  comparisons that passed `:registry` and used such a predicate.
  [PR #267](https://github.com/masatoi/cl-spec/pull/267)
- Report an implementation that exhausts the control stack in its own row of a
  mutation report. The condition escaped `check-mutations` and discarded the
  results of every other implementation. If it happens while shrinking, the
  original failure still decides the verdict and `:interruption` records the
  candidate. [Mutation guide](docs/guides/mutation.md)
  [PR #267](https://github.com/masatoi/cl-spec/pull/267)
- Correct guides that called the `describe-*` views unimplemented, and add the
  upgrade notes missing from 1.3.0 and 1.4.0 below.

### Upgrading from 1.4.0

- No declaration or call needs to change. Mutation reports keep schema version 1.
  A generated run stopped while shrinking adds the optional `:interruption` key.
- The ASDF versions of `cl-spec`, `cl-spec/check-it` and `cl-spec/instrument`,
  generated-run provenance and mutation reports now identify cl-spec 1.4.1.

## v1.4.0

- Compare pure functions against one contract with the optional
  `cl-spec/mutation` system. Declare the contract on `cl-spec/mutation:target`
  and pass a reference, valid alternatives and hand-written mutants to
  `cl-spec/mutation:check-mutations`. A detection requires a passing reference
  and a repeatable failure at the expected clause on the original input.
  Use scalar arguments and results. Fixed examples work without `check-it`.
  [Mutation guide](docs/guides/mutation.md)
  [PR #253](https://github.com/masatoi/cl-spec/pull/253)
- Inspect signs and boundaries separately for required positional arguments
  declared inline as `(range integer ...)`. Pass
  `:options '(:coverage (:mode :observe))` to `check-function` or
  `:coverage '(:mode :observe)` to `check-call`. Compare counts across stages
  to see which inputs reached the target. `format-check-summary` shows the
  saved counts for completed checks.
  [Integer coverage](docs/guides/coverage.md#required-integer-arguments)
  [PR #252](https://github.com/masatoi/cl-spec/pull/252)
- Run the [worked comparisons](eval/README.md#function-contract-mutants) to
  distinguish a weak postcondition from a generator that rarely reaches a
  useful input. The examples compare fixed inputs, shared generated inputs
  and ordinary runs that stop at the first failure.
  [PR #251](https://github.com/masatoi/cl-spec/pull/251)

### Upgrading from 1.3.0

- Coverage schema version 1 now supports both `:plist-v1` and `:arguments-v2`.
  If a required positional argument has an inline integer range, the same
  `:observe` call can now report `:arguments-v2` and extra dimensions.
  Read `:provider-version` and `:dimensions` from the saved schema. A missing
  dimension means the report has no measurement for it. The `:exercise` plan
  still uses `:plist-v1`. Evidence policy v1 and both saved counterexample
  formats are unchanged.
- `(getf (schema-info) :coverage-protocol)` reports `:arguments-v2` as its
  `:provider-version`, where 1.3.0 reported `:plist-v1`. Compare a report with
  the new `:provider-versions` list. The new dimensions count towards
  `:dimension-limit`, so discovery that was `:complete` can become `:partial`.
  A range without an integer, such as `(range integer 1/3 2/3)`, is also
  reported as unexpanded.
- The ASDF versions of `cl-spec`, `cl-spec/check-it` and `cl-spec/instrument`,
  generated-run provenance and mutation reports now identify cl-spec 1.4.0.

## v1.3.0

- A named case of a function spec can accept either a return value or a
  specified error when the documentation leaves the outcome open. Write
  `(:either (:returns SPEC) (:signals SPEC))` inside the case. The checker
  calls the target once and checks the outcome that occurred. A `:post` or
  `:post-values` inside `:either` applies only to a return. The case report
  adds `:returned` and `:signaled` counts for that case, and
  `function-spec-data` reports `:outcome :either`. Existing cases keep their
  digests, report fields and failure identities.
  [Example](docs/guides/function-spec-cases-walkthrough.md#when-the-document-leaves-the-outcome-open)
  [Issue #244](https://github.com/masatoi/cl-spec/issues/244)
- Draw numeric ranges with one open end from a wider span. Such a range drew
  only within `max(|bound|, size)` of its bound: `(range real 100 *)` stayed
  between 100 and 200, and `(range integer -100 *)` never produced a positive
  number, so a fault that needs one passed with every seed. Each value now
  multiplies that span by 1, 2, 4 or 8, chosen with equal probability. About
  half of the values stay in the former window and the rest reach up to eight
  times as far, on both sides of zero when the range contains it. This applies
  to integer, real, fixnum, rational and float ranges, including
  `(type (single-float 100.0 *))`. A seed now draws different values from
  these ranges than it did in v1.2.0.
  [Issue #89](https://github.com/masatoi/cl-spec/issues/89)
- Shrink a failure from a one-sided integer range by a search towards zero
  inside the range. A range that contains zero could not shrink to a value
  whose magnitude was 12 or more and reported the original draw instead.
- Say where a property's trial count comes from when `run-property`,
  `run-properties` or `replay-property` is given `:trials`, which
  `check-function` takes. The refusal now points at the `(:trials ...)` clause
  of `defproperty` and at `:profile`. These runners still take no `:trials`
  argument, and the README, the tutorial and their docstrings now say so.
  [Issue #43](https://github.com/masatoi/cl-spec/issues/43)
- Reword the report for a keyword argument an entry point does not take. It
  read `RUN-PROPERTY was given :TRIAL as :TRIAL, which is not of type (MEMBER
  ...)`, and now reads `RUN-PROPERTY does not accept the keyword argument
  :TRIAL, only (:PROFILE :SEED :OPTIONS :REGISTRY)`. The condition class and
  its operator, argument, datum and expected type are unchanged, so a recorded
  failure identity stays the same. Its `invalid-argument-reason` is now NIL
  unless the entry point has advice for that keyword.
- Bind the primary return value when a local macro or symbol macro introduces
  `result` in `:post` or `:post-values`, including inside a case. An enclosing
  variable could reverse the verdict. Recompile affected `defspec-function`
  declarations to pick up the fix.
- Preserve diagnostics through `not` when the only reason for a mismatch is
  an error in a predicate, an `object-of` field reader or a `tagged-by` reader
  function. These errors could make a `:signals` or `:either` check pass.
  An independent mismatch still suffices. A keyword tag such as `:kind` still
  requires a readable plist, so `(not (tagged-by :kind (:a t)))` accepts 42.
  The `:reader-errored` diagnostic for a tag now identifies its `:tag-reader`.
  This changes the result of `validp`, `validate` and `explain` as well as
  contract verdicts.
- Keep the caller's `*registry*` visible to callbacks in `check-requirements`,
  as in `check-contracts`. The selected registry still supplies the declarations.
- Use the registry selected by `generator-for` for nested references and custom
  generators even when a compilation context is supplied. Pass the registry
  with `:registry` on `generator-for` if it differs from `*registry*`.
- The ASDF system versions and generated-run provenance report `1.3.0`.

## v1.2.0

- After fixture rollback redirects an outward exit back into a property,
  check for a held run or trial deadline before the next top-level predicate
  form. Recompile `defproperty` declarations to pick up these checks. Inside
  a single form, use an explicit [deadline checkpoint](README.md#generated-run-time-limits).
  [Issue #225](https://github.com/masatoi/cl-spec/issues/225)

- Export a Markdown specification catalog with `export-specification`. It
  lists registered declarations, links their references, and can show saved
  results and law requirement evidence with separate counts and verdicts.

- Read a registered specification as text. `describe-function` gathers a
  function's contract, the properties about it and its law requirements, and
  says so when the contract is missing. `describe-spec`, `describe-property`
  and `describe-requirements` cover the other definitions. `:detail` selects
  the contract summary, the full declaration, how it is verified, or the
  evidence in supplied results and requirement records. The views run no
  check and print every status keyword as recorded.
  `describe-spec` and `describe-property` now take `&key stream registry detail`
  instead of an optional stream; they were stubs that always signalled
  `not-implemented`.
  [Design](docs/superpowers/specs/2026-12-06-human-readable-specs-design.md)
- Name individual conditions. A form in `:pre`, `:post`, `:post-values` or
  `:state-post` may be written `((NAME) FORM)` or
  `((NAME "description") FORM)`, with a keyword name unique within its clause.
  No valid Lisp form has that shape, so every existing contract keeps its
  meaning, including a call to a function defined on a keyword. The forms run
  as before and a failure keeps its position-based identity.
  `function-spec-data` lists the names under `:condition-names`, and
  `describe-function` shows them and the failed condition. Names and
  descriptions are part of the declaration digest.
  [Design](docs/superpowers/specs/2026-12-06-human-readable-specs-design.md)
- Declare laws, law sets and scoped requirements with `deflaw`, `deflaw-set`
  and `defrequirements`. The macros use the existing registration, diagnostics
  and evidence policies.
  [Law requirements guide](docs/guides/law-requirements.md)
- Add a [Coalton discount example](docs/guides/coalton-discount.md) and
  extend executable self-specifications for contract suites and law requirements.
- The ASDF system versions and generated-run provenance report `1.2.0`.

## v1.1.1

- Use law requirements and state frames to verify property registration.
  The executable self-specifications check that new and replacement writes
  keep the registry's indexes consistent and preserve unrelated entries, and
  that rejected writes preserve observed state.
  [Self-specification guide](docs/guides/self-specification-guide.md) ·
  [PR #231](https://github.com/masatoi/cl-spec/pull/231)
- Organize executable specifications, fixtures, and tests by module. The
  evaluation can run the conventional test suite independently of the
  executable specifications. Clean up outdated implementation comments.
  [PR #232](https://github.com/masatoi/cl-spec/pull/232)
- The ASDF system versions and generated-run provenance report `1.1.1`.

## v1.1.0

- Register reusable laws, compose named law sets, and declare requirements for
  operations. Requirement reports distinguish missing specifications, failed
  checks, insufficient evidence, and changes to tracked declarations. The
  optional `cl-spec/laws` system provides reusable Common Lisp predicates.
  [Law requirements guide](docs/guides/law-requirements.md) ·
  [PR #228](https://github.com/masatoi/cl-spec/pull/228)
- Run groups of function contracts and properties with `check-contracts`, and
  integrate a contract suite into Rove with `cl-spec/rove:deftest-contract`.
  Applications can load `cl-spec/definitions` to register contracts without
  loading the checker.
  [Contract runner](docs/guides/contract-runner.md) ·
  [Loading definitions](README.md#load-contract-definitions)
- Check which observed state a function may change with state frames. Fixture
  `:around` isolation lets an application wrap a check and its fixture lifecycle
  in a transaction or another isolation boundary.
  [State frames](docs/guides/state-frames.md) ·
  [Reproducible fixtures](docs/guides/reproducible-stateful-contracts.md)
- On threaded SBCL, set run, trial, and fixture cleanup time limits. Use
  `check-deadline` or `with-deadline-checkpoint` where execution resumes
  inside a check after rollback. A checkpoint delivers a deadline still awaiting
  notification and retains collected cleanup evidence. A locally caught fixture
  exit on 32-bit x86 Windows SBCL can use the same checkpoint, verified under Wine.
  [Time limits](README.md#generated-run-time-limits) ·
  [PR #229](https://github.com/masatoi/cl-spec/pull/229)
- Counterexample rechecks report whether the same declared clause failed.
  New declaration digests are stable across compiler coalescing of identical
  acyclic literals. Rechecks use the digest algorithm recorded in the saved artifact.
  [Artifact compatibility](docs/compatibility.md#saved-counterexamples-and-replay)
- Replace `(range nil 0 1)` with `(range 0 1)` or `(range real 0 1)` when
  upgrading. The old spelling now signals `invalid-spec-form`. Rewriting a
  declaration changes its digest for counterexample rechecks.
  [Compatibility policy](docs/compatibility.md#cl-spec)
- The ASDF system versions and generated-run provenance report `1.1.0`.

## v1.0.0

The first stable release adopts the published 1.x compatibility policy for
public APIs, structured data, counterexamples, and seed replay.
[Compatibility policy](docs/compatibility.md)

- The ASDF system versions and generated-run provenance report `1.0.0`.
- Counterexample artifact loading rejects function-case signatures on property records.
  [Issue #95](https://github.com/masatoi/cl-spec/issues/95)

## v1.0.0-rc.2

- `run-property`, `run-properties`, `replay-property`, `check-function` and
  `check-function-with-examples` report invalid explicit generation and shrink
  budgets in `:options` as `cl-spec:invalid-argument`, with the public caller
  and option name.
- The API reference explains how capture failures affect case counts, how to
  pass a registry, and which recheck policies return a verdict or signal an
  argument error.
- The README case and direct-check examples now include their setup. The
  fixture guide shows a saved failure through serialization and recheck.
  The tutorials and structured-data walkthrough use verified output examples.

## v1.0.0-rc.1

This candidate defines the public API and data compatibility rules for the
1.x series. The Git tag identifies the candidate. Its ASDF and run-provenance
version is `0.1.0`. [Compatibility policy](docs/compatibility.md)

- Case guards can read an unrelated package's `RESULT` variable when the first
  parameter comes from Common Lisp or an imported package. Guard references to
  the contract's return bindings are still refused. [Issue #132](https://github.com/masatoi/cl-spec/issues/132)
- Artifact loading checks that a saved symbol resolves to its recorded home
  package. The regression suite also reads and rechecks v1 and v2 artifacts
  written by an earlier revision.
- The README documents installation and Linux CI coverage. The API reference
  identifies the check-it backend package and describes output checks for
  fixed multiple return values.

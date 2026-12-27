# cl-spec
[![CI](https://github.com/masatoi/cl-spec/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/masatoi/cl-spec/actions/workflows/ci.yml)
[![Lint](https://github.com/masatoi/cl-spec/actions/workflows/lint.yml/badge.svg?branch=main)](https://github.com/masatoi/cl-spec/actions/workflows/lint.yml)
[![API docs](https://github.com/masatoi/cl-spec/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/masatoi/cl-spec/actions/workflows/docs.yml)

An executable semantic IR and property framework for Common Lisp programs,
designed for both humans and LLM coding agents.

**cl-spec 1.4.1.** The [1.x compatibility policy](docs/compatibility.md)
defines the supported API, data formats, and replay guarantees.

Normalization, validation, structured explain,
spec introspection, the check-it generator backend, `defproperty` and the
property runner with seed, replay and shrinking are implemented, as are
function specs (`defspec-function`, `check-function`, `check-call`,
`function-spec-data`) for
required/optional positional, keyword and rest arguments, primary or fixed multiple
return values, or a required error outcome,
named per-condition `:cases`, and explicit pre-observation (`:capture`) plus
post-run state constraints (`:state-post`),
including custom generators
for whole argument sets. `check-call` checks one caller-supplied invocation
through the same single-trial path, with no generation. Custom generators are
implemented for functions of no arguments. Runtime instrumentation supports input,
output and postcondition scopes through the optional `cl-spec/instrument` system;
a state-observing contract refuses instrumentation.
The `describe-*` functions print human-readable views of the same data. The cl-mcp adapter lives in cl-mcp, not here.

## Evidence and execution results

`evidence-summary` reports saved measurements without an implicit policy;
`assess-evidence` evaluates explicit trial-count and declared-case requirements.
A `:passed` execution may have `:insufficient` evidence, and missing measurements
remain `:unknown` rather than zero. Both APIs work in the core system.

`format-check-summary` renders the saved verdict and evidence gaps on one line
for the REPL or a CI stream.

A check can pass even if the target never saw a positive number.
[Integer argument coverage](docs/guides/coverage.md#required-integer-arguments)
shows which signs and boundaries reached each stage. The optional
[mutation evaluator](docs/guides/mutation.md) tests whether a contract
can distinguish a correct implementation from a known mistake.

See the [evidence sufficiency guide](docs/guides/evidence-sufficiency.md) for
policies, direct checks and backend participation.

`check-contracts` runs a selection of registered Function Specs and properties
and returns a structured CI verdict with the decimal seed for every generated
check. Load `cl-spec/rove` and a generator backend such as `cl-spec/check-it`
to turn a contract into a Rove test.
[Contract runner guide](docs/guides/contract-runner.md)

`deflaw`, `deflaw-set` and `defrequirements` declare which scoped laws an
operation must check. `check-requirements` runs explicitly bound properties or
Function Specs and reports missing specifications, finite evidence and
declaration freshness. [Law requirements guide](docs/guides/law-requirements.md)

`export-specification` writes a Markdown catalog of registered definitions,
their references, and law requirements. Supply saved results and requirement
evidence to include their current assessment. [Exporting a catalog](docs/guides/law-requirements.md#export-a-markdown-catalog)

## Systems

| System | Contents | Extra dependency |
|---|---|---|
| `cl-spec/definitions` | declaration macros, definition validation, semantic IR, registry | none |
| `cl-spec` | Semantic IR, registry, validation, structured explain, introspection, DSL | none |
| `cl-spec/check-it` | generator compilation, property execution, shrinking | `check-it` |
| `cl-spec/instrument` | runtime function instrumentation | none |
| `cl-spec/mutation` | compare pure implementations under one function spec | none for fixed inputs |
| `cl-spec/specs/mutation` | executable checks of mutation reports and clause identity | none |
| `cl-spec/laws` | reusable Common Lisp law predicates | none |
| `cl-spec/rove` | assertions using the shared contract verdict | `rove` |
| `cl-spec/specs` | executable specifications of cl-spec's own APIs and semantic laws | none |
| `cl-spec/tests` | test suite | `rove` |
| `cl-spec/examples/payment-laws` | pure and stateful payment law properties | `check-it` |
| `cl-spec/examples/payment-requirements` | composed law requirements and evidence for four operations | `check-it` |
| `cl-spec/examples/structured-data` | executable structured-data integration example | `check-it` |
| `cl-spec/examples/function-spec-cases` | executable named-case Function Spec example | `check-it` |
| `cl-spec/examples/stateful-withdraw` | executable capture/state-post Function Spec example | `check-it` |
| `cl-spec/examples/reproducible-withdraw` | fresh-state shrinking, artifact recheck and rollback example | `check-it` |
| `cl-spec/examples/withdraw-cancellation` | model-based checks for a double cancellation | `check-it` |

`cl-spec` never loads `check-it`. Load `cl-spec/check-it` to install a generator
backend into `cl-spec:*generator-backend*`.

## Installation

Clone the release tag and start a fresh Lisp session in the checkout.
See the [1.4.1 changes](CHANGELOG.md#v141) for migration details.

```sh
git clone --branch v1.4.1 https://github.com/masatoi/cl-spec.git
cd cl-spec
```

The core requires ASDF.

```lisp
(require :asdf)
(asdf:load-asd (truename "cl-spec.asd"))
(asdf:load-system "cl-spec")
```

For generation and shrinking, install `check-it` and load
`(asdf:load-system "cl-spec/check-it")`. With Quicklisp loaded,
`(ql:quickload "cl-spec/check-it")` handles the dependency.

| Runtime on Linux | CI runs |
|---|---|
| SBCL 2.1.10 and 2.5.0 | Full suite, including generation, shrinking, integer seed replay, and instrumentation |
| Clozure CL 1.12.2 | Core load, range validation, and a direct multiple-value contract check |
| CLISP | Real-range checks in default and ANSI modes |
| ECL | Function-spec case-guard regressions |

## Load contract definitions

Applications can depend on `cl-spec/definitions` for declaring and registering
specs, function contracts, properties, and generators alongside their code.
Import the declaration macros and registry operations from the
`cl-spec/definitions` package.

```lisp
(asdf:load-system "cl-spec/definitions")
(cl-spec/definitions:defspec positive-count (range integer 1 *))
```

Load `cl-spec` in the same image to check the registered definitions. The full
system uses the same definition objects and registry. For generated checks,
load `cl-spec/check-it` in the image running the checks.

In one fresh Roswell SBCL 2.1.10 image on Linux, these were the retained
increments from the ASDF and Quicklisp startup baseline after a full GC at
each stage, using cached FASLs.

| Loaded system | `CODE` increment | Immobile space increment |
|---|---:|---:|
| `cl-spec/definitions` | 0.31 MiB | 0.33 MiB |
| `cl-spec`, including definitions | 0.86 MiB | 0.93 MiB |

## Usage

For a runnable tour of the structured-data and AND-generation features, see the
[structured-data walkthrough](docs/guides/structured-data-walkthrough.md). Its
system is an inferred subsystem of the package-inferred primary, and its own
`defpackage` declares the check-it backend, so loading it on its own is enough
to run every demo:

```lisp
(asdf:load-system "cl-spec/examples/structured-data")
```

## cl-spec's own executable specifications

Load the optional specification bundle to register contracts for public functions and semantic Properties. The definitions live under
[`specs/`](specs/), with [`specs.lisp`](specs.lisp) as the registration entry point and fixtures in
[`specs/fixtures/`](specs/fixtures/), independently of Rove, and
are discoverable through the same structured APIs used by cl-mcp:

```lisp
(asdf:load-system "cl-spec/specs")
(cl-spec:function-spec-data 'cl-spec:validate)
(cl-spec:properties-for 'cl-spec:validp)

(asdf:load-system "cl-spec/check-it")
(cl-spec:check-function 'cl-spec:validate :trials 100 :seed 42)
(mapcar (lambda (name)
          (cl-spec:result-data (cl-spec:run-property name :profile :normal :seed 42)))
        (cl-spec/specs:property-names))
```

Loading this bundle registers definitions in the current registry; it does not
instrument functions. After clearing or replacing the registry, call
`cl-spec/specs:register-specifications` to reinstall them. Normal `cl-spec` loads
do not load the bundle. Generation is needed only to execute the checks.

The contracts cover normal operation of `validp`, `validate`, `explain-data`,
`compile-validator`, `compile-explainer`, `spec-data`, `semantic-data`,
`definition-digest`, `find-spec`, `custom-generator-shrinker`,
`trial-observation-outcome`, `schema-info`, `make-hash-table-registry`,
`function-spec-data`, `property-data`, `definition-description`, the
property/function argument-schema and raw-call projection APIs, `result-data`,
`observation-failure-p`, `make-counterexample-artifact` and
`recheck-counterexample`, using their required arguments and default or declared
keyword options. A required-error contract covers `normalize-spec-form` on a
finite malformed-DSL corpus, and malformed surface declarations are refused at
macroexpansion. Properties check the relations between validation and
explanation (structured, compiled and rendered), registry round trips and reverse
indexes, collection and plist semantics, runner seed replay, artifact round trips
and failure-identity reflexivity. Two laws run the generators themselves over a
small built-in spec corpus: every generated value must satisfy its own spec, and
every retained shrunk counterexample must be a schema-valid input that still
fails identically when rechecked. Loading `cl-spec/instrument` and calling
`cl-spec/specs:register-instrumentation-specifications` adds the optional
instrumentation contracts and two install/uninstall laws. Generators exercise a
finite scalar/composite DSL subset, including keyed fields, homogeneous maps with
all four key tests, tagged unions and numeric/bounded-filter AND composition.
Structured shrinking laws directly recheck saved inputs (including hash tables);
separate laws exercise explicit branch targeting and generation exhaustion.
This is not exhaustive API coverage; identity-sensitive string MEMBER domains
are covered for generation, not successful snapshot rechecks. Custom shrinkers
can reduce a property's sole argument, a function's whole argument list, or a
fixture recipe. See
[the self-specification guide](docs/guides/self-specification-guide.md) for how
to isolate the bundle's registry, find a symbol's contract and laws, read
`:case-report`/`:capture`/`:state-post` evidence, and run the fault-injection
and repair-comparison tasks, and specification §68.1 for the coverage and
remaining work.

The `validate` self-contract distinguishes admission from ordinary refusal.
`validate`, `validp` and `explain-data` also have cases for exceeding the
reference limit, following a nonproductive reference cycle, and reaching a
missing definition. Each case requires its documented condition. The `registry-register-property`
contract captures the target registry's public
readers before a new, replacement or refused write and checks the after-state
with `:state-post` (its state is rebuilt by a `:fresh` fixture from a scenario
keyword, so a failing scenario is saved as an artifact and rechecked), and two laws keep the `function-spec-data` and `result-data`
projections faithful to the declared cases, captures and state evidence. Two more
laws cover `check-call`: one pins the passing, failing-return and
precondition-rejected classifications and the `call-check-data` envelope against
anonymous contracts, and one declares a named case with capture and state-post on
the counting fixture and checks both the passing and the violating one-shot
result. The self-spec suites compare each run against the property's declared
`:trials` budget instead of assuming a shared trial count, and require every run's
saved evidence to be `:satisfied` under `cl-spec/specs:evidence-policy`, so a
passing run that never reached a declared case is reported instead of accepted.

The registry contracts and laws double as a conformance suite for other
implementations of the `REGISTRY-*` protocol:
`(cl-spec/specs:check-registry-implementation #'make-my-registry)` runs them
against registries that constructor returns and answers whether every run passed
with satisfied evidence.

### Persisting and directly rechecking a counterexample

```lisp
(let* ((artifact (cl-spec:make-counterexample-artifact result))
       (wire (cl-spec:serialize-counterexample-artifact artifact))
       (saved (cl-spec:deserialize-counterexample-artifact wire)))
  ;; After repairing the target implementation:
  (cl-spec:recheck-counterexample saved :state-policy :stateless))
```

The default `:selection :selected` prefers an accepted shrunk observation;
`:original` and `:shrunk` explicitly select either saved input. Recheck checks a
complete matching declaration digest, validates arguments and preconditions,
then invokes the current property/function once, without generation or shrinking.
Its `:status` distinguishes `:same-failure`, `:different-failure`, `:passed`,
`:definition-missing`, `:definition-mismatch`, `:incomparable-definition`,
`:input-invalid`, `:precondition-rejected`, `:unsupported` and `:contract-error`.

For both stateless and fixture rechecks, `:clause-match` compares the selected
saved function failure with the new observation. For example, if a target that
must return a nonnegative integer used to return `nil` and now returns `-1`,
an integer `:returns` failure can become a `:post` failure. The record then has
`:status :same-failure` under the legacy primary-return comparison and
`:clause-match :different`.

- `:same` means both violations identify the same declaration location within
  the same named case, or within a case-less contract. A primary `:returns` or
  `:signals` clause has one location. Fixed multiple returns distinguish arity
  from the set of failed return positions. Postconditions and state postconditions
  use the failed form's index, and `:modifies` uses the declared observer name.
- `:different` means the identified locations differ. A change in actual values,
  or in the diagnostic for a single return position, can leave the location the same.
- `:unknown` means either observation lacks an identifiable violated function
  clause. Examples include property artifacts, passing or refused rechecks and
  a postcondition that signals an error. A saved case, return position or form
  index must exist in the matched declaration. For a nested position, the recorded
  field, map side and tagged branch must lead to that position. For a fixed-arity
  failure, the recorded expected count must agree with the declaration if present.
  Missing evidence, conflicting selectors or a repeated location field yield `:unknown`.

A predicate in a `:returns` spec can signal an error that validation records as
`:predicate-errored`. This still identifies the violated `:returns` clause, so a
recheck at the same return location can report `:same`. Clause comparison uses
the recorded evidence and the matched declaration without rerunning callbacks.

Generated checks, direct checks and artifact rechecks use the supplied
`:registry` to resolve the contract and its declared specs. User code runs with
the caller's dynamic `cl-spec:*registry*`. For example, a postcondition that
calls `validp` without `:registry` uses that dynamic registry. A recheck inside
a property body leaves coverage counting to the enclosing property trial.

`:state-policy :stateless` asserts that external state needs no restoration;
without it execution is refused. Recorded or newly detected input mutation is
unsupported. Arbitrary external state is neither detected nor restored.
`result-data` captures digest omissions/exclusions, `:options` and `:provenance`
before execution. Provenance's `:collection-states` plist distinguishes `:known`,
`:unknown` (collection attempted but unavailable), and `:not-collected`. An omitted
target revision retains its legacy `:unknown` value with collection state
`:not-collected`; optional
`:target-revision` in runner options records a caller-supplied implementation
label, independent of the declaration digest. A recheck accepts its own optional
`:target-revision` label.

Artifact version 1 uses a bounded `AV1` format without the Lisp reader or symbol
interning. It supports existing package symbols, characters, integers, ratios,
finite single/double floats, simple strings with element type `character` or
`base-char`, cons trees and simple general vectors. Float type, signed zero and
string element type are preserved. Older AV1 strings used a single tag and
decode as simple `character` arrays. Shared or cyclic input and fixture recipe
values signal `invalid-counterexample-artifact`. When several errors reuse the
same schema descriptor, the writer stores a copy at each occurrence and counts
each copy against the artifact limits. Cyclic descriptors, opaque objects, other
arrays and absent packages or symbols also signal `invalid-counterexample-artifact`.
Defaults limit each value to 10,000 nodes,
nesting depth 128 and 1,000,000 wire characters; an integer is limited to 13,000
bits as `integer-length` counts them (so -2^13000 is in range and 2^13000 is
not) and a string to 1,000,000 characters. A symbol is written with its package's
own name. Decoding resolves that exact package name and requires the symbol to
have that home package. A missing symbol or a name visible only through import
or inheritance signals `invalid-counterexample-artifact` with `:missing-symbol`.
A flat list consumes the node budget rather than one depth level per
cons cell; traversal and parsing use bounded iterative work lists.
Nonfinite floats are refused through the same artifact condition as other
unsupported evidence. Unsupported or excessive optional `:options`, `:provenance`
and `:capabilities` metadata is replaced with `(:unavailable t :reason REASON)`;
`:metadata-omissions` records the affected fields and reasons. These omissions
never change saved arguments, failure identity or declaration digest. If combined
optional metadata exceeds the artifact budget, it is omitted and evidence encoding
is retried. `:invalid-selection` and `:missing-shrunk-evidence` identify selection
errors directly.

Artifact v1 also preserves `:digest-omissions` and `:digest-exclusions`. The data
reader reports `:not-collected` for these fields when absent from older v1 artifacts;
absence does not mean a known empty omission list. The wire version remains unchanged.

Load the defining packages before deserialization. Artifacts are evidence records,
not authenticated data or a mechanism for restoring application state.

## Required error contracts

`:signals` requires an error escaping the target to satisfy an existing spec:

```lisp
(defun checked-integer (value)
  (cl-spec:validate (cl-spec:normalize-spec-form 'integer) value))

(cl-spec:defspec-function checked-integer
  (:args (value string))
  (:signals (type cl-spec:spec-violation)))

(cl-spec:check-function 'checked-integer :trials 50 :seed 42) ; => passed
```

Use `(and (type my-error) (satisfies my-error-details-p))` to check condition
slots, or reference a named spec. Custom condition class names require explicit
`type` or `instance-of`; a bare user symbol names a registered spec.

Normal return produces `:failed / :missing-condition`; an error that does not
match produces `:error / :condition-spec`, retaining its condition object and
structured explanation. Status distinguishes normal return from an error outcome;
use `failure-reason` to distinguish a contract mismatch from `:contract-error`.
Preconditions still gate invocation. Warnings and
non-error signals retain their ordinary behavior and do not satisfy the contract.
Internally handled errors do not satisfy it either. `program-error` and
`undefined-function`, including subclasses, always remain `:error / :condition`;
even an explicit spec accepting these classes cannot certify a broken invocation.
Predicate errors follow
the existing explainer rules; they cannot become expected target errors.

`:signals` takes one non-NIL spec and cannot coexist with `:returns` or `:post`.
`function-spec-signal-spec` returns normalized IR, and `function-spec-data`
includes its `:signals` projection. Declaration digests include the expected
condition spec and named dependencies. Shrinking preserves mismatch class and
spec-derived failure shape, and cannot cross between missing and mismatching errors.

Runtime instrumentation of `:signals` contracts is unavailable.
`instrument-function` refuses them with `unsupported-instrumentation-target`
and reason `:expected-condition-contract`, before changing the function.
This applies even to input-only or empty scopes. If an already instrumented
function's contract is changed to `:signals`, explicitly call `uninstrument-function`:
contract edits do not refresh captured checks, and a refused reinstall leaves
the existing wrapper intact.

## Named per-condition cases

`:cases` requires a different behaviour per input condition, instead of one
outcome for every admitted input. The common `:pre` still bounds the region; the
case conditions select the required behaviour inside it.

```lisp
(define-condition insufficient-funds (error) ())

(defun remaining-balance (balance amount)
  (if (<= amount balance)
      (- balance amount)
      (error 'insufficient-funds)))

(cl-spec:defspec-function remaining-balance
  (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
  (:cases
    (:sufficient-funds
      (:when (<= amount balance))
      (:returns (range integer 0 *))
      (:post (= result (- balance amount))))
    (:insufficient-funds
      (:when (> amount balance))
      (:signals (type insufficient-funds)))))

(cl-spec:check-function 'remaining-balance :trials 100 :seed 42)
```

Keep known boundaries in the test suite with `check-function-with-examples`.
Each row names the expected case and supplies one raw argument list. The runner
checks all rows in order and then runs the ordinary generator with the given seed.

```lisp
(let ((report (cl-spec:check-function-with-examples
               'remaining-balance
               '((:sufficient-funds (100 100)) (:insufficient-funds (100 101)))
               :trials 100 :seed 42)))
  (list (getf report :status) (getf report :example-count) (getf report :generated-trials)))
;; => (:PASSED 2 100)
```

A fixed row must select its expected case and satisfy that case's outcome.
`:examples` retains each row's verdict and direct evidence. `:generated` holds
the ordinary function-check result with its own case counts and replay seed.

Each case is a unique keyword name, an optional docstring, exactly one
`(:when FORM)` and exactly one of `(:returns SPEC)`, `(:signals SPEC)` or
`(:either (:returns SPEC) (:signals SPEC))`; a `:returns` case may add `:post` or `:post-values`, a `:signals` case may not in
this version. That refusal is judged by clause occurrence, so an empty `(:post)`
is refused too, and `:post`/`:post-values` are mutually exclusive inside a case
just as they are at the contract level. `:args`, `:args-generator` and the common
`:pre` stay top-level.
`:cases` cannot be combined with a top-level `:returns`, `:signals`, `:post`,
`:post-values` or `:state-post`; there is no inherited common outcome. A case
cannot declare its own arguments or precondition, nest `:cases`, or use `:else`
or a priority.

`:either` is for an input whose outcome the documentation leaves open: returning
and signalling are both correct, but each still has something to promise.

```lisp
(:other-digits
  "The document does not say whether digits outside ASCII count."
  (:when (other-digits-p text))
  (:either
    (:returns integer)
    (:post (= result (seconds-of text)))    ; checked only after a return
    (:signals (type invalid-duration))))    ; checked only after an error
```

The target is called once, and the outcome that occurred selects the half that
judges it. A `:post` or `:post-values` for the returned value goes inside
`:either`; `:state-post` stays outside and follows both outcomes. `program-error`
and `undefined-function` are failures here as everywhere. The case report entry of
an `:either` case adds `:returned` and `:signaled` counts. `:either` weakens a
contract, so do not use it to accept an error that a check reported. Do not call
the target inside a guard to find out which outcome to require either: the guard
runs before the real call and would change the state of a stateful target.

Selection requires exactly one match. After the common `:pre` admits an input
and any declared `:capture` succeeds, guards run in declaration order, including
after a match. A guard error stops selection.
`:when t` is always true and participates in the same exclusivity rule. Zero
matches, several matches and a guard that signals are contract-side errors
reported as `:error` / `:contract-error` with `:failure-phase :case-selection`.
The target is not called, no case is counted, the run is not shrunk, and no
target counterexample is saved. A guard that signals `spec-violation` also
produces a selection error. The common `:pre` treats that condition as a
refusal. The phase is recorded by the classifier where
selection failed, never inferred from a condition's class, so a target that
signals the public `case-selection-error` itself stays an ordinary target failure
whose evidence may be shrunk and persisted.

`function-check-result-case-report` and `result-data`'s `:case-report` report the
declared cases, the calls and outcomes actually observed per case, the selection
errors, and the cases no trial reached. The seeded run above produced these
counts on SBCL 2.5.0 with check-it.

```lisp
(:selection :exclusive :unit :normal-trials
 :declared-cases (:sufficient-funds :insufficient-funds)
 :cases ((:name :sufficient-funds ... :called 52 :passed 52 :failed 0 :error 0)
         (:name :insufficient-funds ... :called 48 :passed 48 :failed 0 :error 0))
 :case-selection-errors 0 :capture-errors 0 :never-called nil)
```

A successful expected-error trial counts as a pass for its case. `:passed` means
no violation was observed in the trials that ran, not that every case ran: read
`:never-called`. Counters cover ordinary trials only, so shrinking and
precondition refusals are not counted. `trials - rejected` also includes trials
that stop before case selection, such as a capture failure. Use each case's
`:called` for target calls and `:case-selection-errors` for selection failures.
A contract error while classifying a selected case counts as that case's
`:error` and keeps the case in its evidence and identity because the target was
called. A participating backend opens the report before its first draw, so zero
trials and a first draw that exhausts the generation budget report known zeros.
The exhaustion is recorded under `:failure-phase :generation`. Results from
outside a function-check run have a `:not-collected` report. That also applies
when a backend neither opens reporting nor records an observation.
The selected case's name is
part of the failure identity (`(:case NAME . existing-signature)`), so shrinking,
replay and counterexample artifacts stay inside that case;
`function-spec-data` exposes ordered `:cases` with `:case-selection :exclusive`,
and the digest covers them.

Runtime instrumentation of a case-carrying contract is unavailable:
`instrument-function` refuses with `unsupported-instrumentation-target` and
reason `:named-cases-unsupported`, before changing the function.

For a runnable tour of both behaviours, the duplicate and missing conditions, and
an unchecked case, see the
[cases walkthrough](docs/guides/function-spec-cases-walkthrough.md).

## Named conditions

Any form in `:pre`, `:post`, `:post-values` or `:state-post`, at the top level or
inside a case, can carry a keyword name and an optional description:

```lisp
(cl-spec:defspec-function withdraw
  (:args (balance (range integer 0 *)) (amount (range integer 1 *)))
  (:pre ((:covered "The balance covers the amount.") (<= amount balance)))
  (:returns integer)
  (:post ((:non-negative) (>= result 0))
         ((:exact-deduction "The balance decreases by exactly the amount.")
          (= result (- balance amount)))))
```

A named condition is `((NAME) FORM)` or `((NAME "description") FORM)`. Named and
plain forms can be mixed. A name is unique within its clause; the same name may
appear in another clause or another case. No Lisp form starts with a list such
as `(:covered ...)`, so a plain form, including a call to a function defined on a
keyword, is never read as a name.
Writing a name without its keyword colon signals `invalid-function-spec-form`
during macroexpansion.

The name only labels the form. The forms run exactly as they would without names,
in the same order and stopping at the first false one. A failure is still
identified by the position of the form, so the failure signature is the same
with or without names. Adding or changing a name does change the declaration
digest, so `recheck-counterexample` reports `:definition-mismatch` for an
artifact saved before the change.
`function-spec-data` adds `:condition-names`, which lists one entry per form, in
form order, and is present only when something is named:

```lisp
(getf (cl-spec:function-spec-data 'withdraw) :condition-names)
;; => (:pre ((:name :covered :documentation "The balance covers the amount."))
;;     :post ((:name :non-negative)
;;            (:name :exact-deduction
;;             :documentation "The balance decreases by exactly the amount.")))
```

`describe-function` shows each name with its form. With `:detail :evidence`, it
shows the condition that failed by clause and position, and adds its name when
the result was produced for the current declaration.
For fixture-backed results, it shows saved condition messages from the target
call or contract evaluation alongside any separate fixture lifecycle errors.

Names and descriptions are part of the declaration digest, so changing either
marks earlier evidence as stale. `defproperty` bodies do not take names.

## Checking one concrete invocation

`check-call` checks one caller-supplied argument list against a registered
Function Spec without generating, shrinking or replaying anything:

```lisp
(defstruct checking-account balance)

(defun withdraw (account amount)
  (decf (checking-account-balance account) amount)
  amount)

(cl-spec:defspec-function withdraw
  (:args (account (satisfies checking-account-p)) (amount (range integer 1 200)))
  (:capture (balance-before (checking-account-balance account)))
  (:returns integer)
  (:post (= result amount))
  (:state-post (= (checking-account-balance account) (- balance-before amount))))

(let* ((account (make-checking-account :balance 100))
       (result (cl-spec:check-call 'withdraw (list account 40))))
  (list (cl-spec:call-check-result-status result)
        (cl-spec:call-check-result-failure-phase result)
        (getf (cl-spec:call-check-data result) :schema-version)
        (checking-account-balance account)))
;; => (:PASSED NIL 1 60)
```

`check-call` takes a Function Spec designator (a name or the `function-spec`
object), the explicit raw argument list exactly as `apply` on the target would
receive it, and `:registry` (default `cl-spec:*registry*`). The list follows the
declared call layout, so required, `&optional`, explicit `&key`,
`&allow-other-keys` and `&rest` all bind as they do in generated checking, and
present values are validated against the declared argument specs before the
target is reached. The reason is decided by the call layout, not by the error
kind: `:shape` means the call itself was malformed, while `:argument-spec` means
the layout was fine but a value missed a declared spec (including a composite
spec's own arity, key or sequence errors). Unknown names signal
`unknown-function-spec`, a missing function signals `unbound-target`, and an
inadmissible call signals `invalid-call-arguments` with a `:reason` of `:shape`
or `:argument-spec` and standard EXPLAIN-DATA `:errors` (`:kind`, `:path`,
`:actual`, `:expected`) even for a non-list, vector, dotted or circular list.

A `:pre` refusal is not an error: it is a result whose status is `:rejected`,
using the same `precondition-refuses-p` semantics as generated checking. Beyond
the shared validation, `check-call` uses the same single-trial path as
`check-function` -- case selection, one target invocation, `:returns` /
`:signals` / `:post` / `:post-values` classification and `:state-post` -- so both
entry points classify the same invocation identically. The target is called
exactly once when the input reaches the invocation, and zero times when the
shape is invalid, a declared argument spec fails, `:pre` refuses the input,
`:capture` signals or case selection fails. Error handling is the shared
evaluator's, unchanged: `:capture`, case guards and `:state-post` observe every
error (including `undefined-function` and `program-error`) and report their own
structured contract errors (`capture-error`, `case-selection-error`,
`state-post-error`), while a broken `:pre`, `:post` or spec predicate lets those
conditions propagate to the caller rather than becoming a target finding. A
target that signals either is an ordinary `:error` / `:condition` observation.

The result is a `call-check-result`, not a `property-result`: there is no seed,
trial budget, profile, shrink report or generation report to report, and
`call-check-data` reuses only the version 1 schema envelope, the declaration
digest and the existing observation projection. A state-observing contract may
be checked once because the caller supplies the fresh state, but this does not
make that state restorable, reproducible or persistable, and it relaxes none of
the existing stateful restrictions. No generator backend is required: `check-call`
works with only the core `cl-spec` system loaded.

## State observation and post-run constraints

`:capture` observes values before the call; `:state-post` checks after the call
that state relates, as declared, to the inputs and the captured values. This is
state **observation**, not state restoration: it detects that a declared
observation changed and that a declared relation failed, and it does not freeze,
deep-copy, restore or prove anything stayed unchanged during the call.

```lisp
(define-condition insufficient-funds (error) ())
(defstruct (account (:constructor make-account (balance id))) balance id)
(cl-spec:defspec positive-money (range integer 1 *))
(cl-spec:defspec receipt-spec (plist (:required (:amount positive-money))))

(defun withdraw! (account amount)
  (when (> amount (account-balance account))
    (error 'insufficient-funds))
  (decf (account-balance account) amount)
  (list :amount amount))

(cl-spec:defspec-function withdraw!
  (:args (account (satisfies account-p)) (amount positive-money))
  (:capture
    (balance-before (account-balance account))
    (id-before      (account-id account)))
  (:cases
    (:sufficient-funds
      (:when (<= amount balance-before))
      (:returns receipt-spec)
      (:state-post
        (= (account-balance account) (- balance-before amount))
        (eql (account-id account) id-before)))
    (:insufficient-funds
      (:when (> amount balance-before))
      (:signals (type insufficient-funds))
      (:state-post
        (= (account-balance account) balance-before)
        (eql (account-id account) id-before)))))
```

- `:capture` is top-level, at most once, and takes one or more exact
  `(NAME FORM)` bindings. Each form runs once in declaration order and sees the
  arguments and the earlier capture values; only the primary value is bound, and
  a captured `NIL` is a value rather than an absence. A capture variable is
  **not** a target argument: the argument schema, generator and actual call are
  unchanged. Capture observes a value, so `(:capture (before account))` does not
  preserve the account's earlier contents.
- `:state-post` is one clause with one or more forms, top-level for a case-less
  contract or inside each case (never both). It runs only after the outcome
  contract passed, treats `NIL` as a violation and a signalled error as a
  contract error, and binds no implicit `RESULT`, condition or raw outcome. Its
  failure identity is `(:state-postcondition INDEX)`, or
  `(:case NAME :state-postcondition INDEX)` inside a case.
- A capture failure calls no target and is `:error` / `:contract-error` with
  `:failure-phase :capture`. A state-post violation is `:failed` /
  `:state-postcondition`; a state-post form that signals is `:error` /
  `:contract-error` with `:failure-phase :state-post`. Both keep the raw target
  outcome and count the call against the selected case. A `:signals` case may
  carry `:state-post`; the existing `:signals` / `:post` exclusivity is
  unchanged.
- An outcome that failed first keeps its existing classification and leaves
  state-post `:not-evaluated` with a reason; an unrun check is never reported as
  passed.

The trial's state evidence is on `trial-observation-state` and in `result-data`
under `:state`; `function-spec-data` exposes the declaration under `:capture`
and `:state-post`; `definition-digest` covers names, order, source and the case
association. Each completed capture binding is an explicit record
`(:name NAME :availability :collected :value VALUE)` or
`(:name NAME :availability :unavailable :reason :opaque-value :type TYPE)`.
`:availability` is framework metadata and is never inferred from the shape of
the value, so an application value may legally equal any plist — including the
unavailable shape itself — and stays `:collected`; `:value` is application data
and appears only for `:collected`, where a captured `NIL` is
`(:name NAME :availability :collected :value nil)`. A value the evidence
snapshot cannot preserve is reported `:unavailable` and claims no value rather
than exposing a live reference. Its `:type` is ordinary data: a named type
symbol such as `account` or `hash-table`,
`(:kind :anonymous-class :metaclass standard-class)` for a CLOS class with no
name, or the `:unknown` fallback when a type specifier names nothing this
projection can use, so no live class object ever enters the record. This tagged
representation is schema version 1;
the earlier raw `((name . value) ...)` alist was a pre-release implementation
shape, never a published v1 contract. Without an explicit fixture,
`check-function` runs such a contract, but does not shrink it
(`:shrink-report` says `:state-restoration-unavailable`), replay a past
result into it (`unsupported-stateful-operation`, through `check-function` or the
property runner's `run-property`/`replay-property`), save it as a counterexample
artifact (`:stateful-contract-unsupported`) or instrument it
(`:state-constraints-unsupported`); a new run with an integer seed is allowed and
the author supplies the fresh initial state. Observing equal before and after is
not a proof that nothing changed in between, and this feature does not claim
atomicity, concurrency safety, crash safety or the absence of external I/O.

For a runnable tour — a correct update, a forgotten update, a refusal after a
partial update, a changed identifier, a verification error and the first-version
limits — see the
[state observation walkthrough](docs/guides/state-observation-walkthrough.md).

Use [state frames](docs/guides/state-frames.md) to declare which keys a
function may change. Registered observers take snapshots, compare their keys
and project before/after evidence for a violation.

### Reconstruct state for repeatable checks

An explicit `:fixture` adds recipe-driven `:setup` / `:cleanup` to Function
Specs. With `:isolation :fresh`, each trial and shrink candidate receives fresh
in-memory state. `check-fixture` checks one recipe without a generator;
`check-function` generates and shrinks recipes. Fixture artifact v2 persists a
recipe and rechecks it with `recheck-counterexample :state-policy :fixture`.
Cleanup failures stop the run and remain separate from target failure evidence.

With `:isolation :around`, a caller-supplied `:around` hook wraps each
setup, call and cleanup in a dynamic extent such as a rollback transaction.
`check-call` checks caller-owned raw arguments without executing fixture hooks.
See the
[reproducible stateful contract guide](docs/guides/reproducible-stateful-contracts.md)
and [executable example](examples/reproducible-withdraw.lisp).

### Check a sequence of commands against a model

`defstate-machine` registers a property over command sequences. On each step it
compares an observation from the model with one from the target. Each trial,
shrink candidate and direct recheck starts from freshly initialized states.

```lisp
(asdf:load-system "cl-spec/examples/withdraw-cancellation")
(cl-spec/examples/withdraw-cancellation:demo-double-cancellation :seed 2)
```

The generated eight-command trace shrinks to `(:withdraw :cancel :cancel)`.
The model expects a balance of 100 after the second cancellation and the
implementation reports 110. The repaired account passes the saved trace.
[State-machine walkthrough](docs/guides/state-machine-walkthrough.md)

## Example

The vertical slice from specification §67, working end to end:

```lisp
(cl-spec:defspec positive-integer
  (and integer (range 1 *)))

(cl-spec:find-spec 'positive-integer)
(cl-spec:spec-data 'positive-integer)
(cl-spec:validp 'positive-integer 10)          ; => T
(cl-spec:explain-data 'positive-integer -1)    ; => (:VALID NIL :ERRORS (...))
(cl-spec:sample 'positive-integer)             ; => (3 17 1 42 ...)

(cl-spec:defproperty addition-preserves-order
    ((x positive-integer)
     (y positive-integer))
  (:about +)
  (:kind :monotonicity)
  (> (+ x y) x))

(cl-spec:properties-for '+)
(cl-spec:run-property 'addition-preserves-order)
```

`run-property` takes no `:trials` argument. A property runs the backend's
default of 100 trials unless its `defproperty` declares a count per profile:

```lisp
(cl-spec:defproperty addition-preserves-order
    ((x positive-integer)
     (y positive-integer))
  (:about +)
  (:kind :monotonicity)
  (:trials (:smoke 10 :normal 200 :extended 2000))
  (> (+ x y) x))

(cl-spec:run-property 'addition-preserves-order)                    ; 200 trials
(cl-spec:run-property 'addition-preserves-order :profile :extended) ; 2000 trials
```

The profiles are `:smoke`, `:normal`, `:extended` and `:stress`, and `:normal`
is the default. A profile the table omits runs the backend default.
`run-properties` and `replay-property` choose the count the same way, and each
refuses `:trials` with a message that points at this clause. `check-function`
takes its count directly as `:trials`.

## Structured plist specifications

Declare required and optional fields, with unknown keys allowed by default:

```lisp
(cl-spec:defspec user-record
  (plist
    (:required (:id integer))
    (:optional (:nickname (nullable string)))
    (:closed t)))

(cl-spec:validp 'user-record '(:id 1 :nickname nil)) ; => T
(cl-spec:validp 'user-record '(:nickname nil))       ; => NIL
(cl-spec:explain-data 'user-record '(:id "bad"))
;; The field error has :PATH (:ID).
(cl-spec:sample 'user-record :count 10 :seed 42)
```

Plists must be finite proper lists of keyword/value pairs with unique keys.
Missing fields differ from fields whose value is NIL. Order does not matter.
Use `:closed t` to reject unknown keys; the default is NIL. Empty `(plist)`
accepts any structurally valid keyword plist. Clauses and declared keys must
not repeat.

Field errors identify their key in `:path`. Structural errors use
`:not-a-plist`, `:duplicate-key`, `:missing-key`, and `:unknown-key`.
Introspection exposes `:closed` and ordered `:fields` descriptors with
`:key`, `:required`, and `:child-index` pointing into `:children`.
Declaration digests include field keys, presence requirements and child specs.

The check-it backend generates required fields and randomly includes optional
fields. It generates no unknown keys, even for open specs. Shrinking can remove
optional fields and shrink values while retaining required keys. Every child
must have a generator, including optional fields; custom generators still have
no automatic value shrink strategy.

Cross-field constraints use ordinary `and` / `satisfies`:
`(and (plist ...) (satisfies ordered-p))` validates and generates. Field metadata
is independent of storage format, and the same fields can be declared as an
`alist`, a `hash-table`, an `object-of`, or dispatched by a `tagged-by` union.
See the [structured-data walkthrough](docs/guides/structured-data-walkthrough.md)
and the AND rules under [Known limitations](#known-limitations).

## Collection length and uniqueness

`list-of` and `vector-of` accept length and uniqueness options:

```lisp
(cl-spec:defspec small-batch
  (list-of integer :min-length 1 :max-length 100))

(cl-spec:defspec distinct-ids
  (vector-of (range integer 0 1000) :min-length 2 :unique t))
```

`:min-length` defaults to 0, `:max-length` defaults to unbounded and accepts `*`
as the unbounded marker, and `:unique` defaults to NIL. `:unique` compares
elements with `EQL`. Length violations explain as `:too-short` / `:too-long`
with `:minimum-length` / `:maximum-length` and `:actual-length`; a repeat
explains as `:duplicate-element` at the later element's `:path`, with
`:first-index` naming the earlier occurrence.

The constraints reach generation and shrinking: lengths are drawn inside the
declared range, at most `check-it:*list-size*` (20 by default) above
`:min-length`, so `(list-of integer :max-length 100)` draws up to 20 elements and
`(list-of integer :min-length 50)` from 50 to 70; a shrink never removes past
`:min-length`. `:unique`
generation draws distinct elements from a finite element domain. A finite
integer `range` is sampled directly, so any width works and does not widen the
generated collection length; fractional endpoints admit the integers between
them, as validation reads them; `member`,
`boolean`/`null`, `nullable` and `or` domains are materialized and are limited to
1000 values, and a larger domain signals `generator-unavailable`. A `:unique`
element spec with no finite enumeration, or one whose custom generator owns its
distribution — including a custom generator nested inside a `nullable` or `or`
node — signals `generator-unavailable` rather than retrying collisions
forever. A collection whose `:max-length` is 0 generates
the empty collection without compiling its element spec, and so does a `:unique`
collection whose finite element domain is empty when `:min-length` is 0. Element-wise shrinking
replaces an element only with a value the element shrinker reported through the
shrink callback, so a value that passes the property or fails the element spec
never becomes part of the recorded counterexample.

## Generate related arguments together

Use `:args-generator` when independently generated arguments would mostly be
rejected by `:pre`. A registered generator returns the whole positional argument
list in one draw:

```lisp
(defun bounded-value (low high value)
  (declare (ignore low high))
  value)

(cl-spec:defgenerator bounded-arguments ()
  (let* ((low (random 10))
         (high (+ low 1 (random 10)))
         (value (+ low (random (1+ (- high low))))))
    (list low high value)))

(cl-spec:defspec-function bounded-value
  (:args (low (range integer 0 20))
         (high (range integer 0 20))
         (value (range integer 0 20)))
  (:args-generator bounded-arguments)
  (:pre (< low high) (<= low value high))
  (:returns integer))

(let ((result (cl-spec:check-function 'bounded-value :trials 100 :seed 42)))
  (list :generated (cl-spec:property-result-trials result)
        :rejected (cl-spec:function-check-result-rejected result)))
;; => (:GENERATED 100 :REJECTED 0) — all 100 draws checked the function.
```

In the regression example, independent generation checked 20 of 100 draws;
the coordinated generator checked all 100. Each custom draw must be a proper
list of the declared arity and satisfy every argument spec before `:pre` or the
target runs. Invalid output signals `invalid-generated-arguments`, without retries.
`:pre` still rejects valid tuples that fail its additional constraints.

With independent property bindings or required function arguments, check-it also
validates the generated tuple before calling the body, `:pre`, or the target.
An invalid draw stops the run with `:status :error`, `:failure-phase :generation`
and `:failure-reason :invalid-generated-arguments`. In `result-data`,
`:generation-error` contains the rejected `:arguments` and the local schema
`:errors` with their paths. Only earlier completed trials contribute to
`:trials` and checked evidence. `check-contracts` fails the run. Use `sample`
to inspect the generator's raw output, including the rejected value.

For a signalled `invalid-generated-arguments` condition, the
`invalid-generated-arguments-errors` reader returns the same kind of local errors.
Rest-driven and length-constrained keyword generators reuse the admission check
performed during the draw.

Use the run's random state, as above, for seeded replay. Without an explicit
shrinker, custom argument tuples retain their original observation.
The CLOS equivalent is `:argument-generator`; `function-spec-data` includes
`:argument-generator` and the derived tuple `:argument-schema`.

Function checks record the target outcome separately from the contract verdict.
`trial-observation-outcome` and each `result-data` failure expose either
`(:kind :returned :values (...))` or
`(:kind :signaled :condition-type ... :condition-report ...)`. Returned conses and
arrays are captured before contract predicates can change them. The existing
`:value` remains the primary value; zero values and one `NIL` stay distinct in
`:outcome`. Older six-value evaluator extensions report `:not-collected`.
Artifact v1 still persists concrete arguments and failure identity, so opaque
returned objects do not prevent direct rechecking.

### Fixed multiple return values

```lisp
(defun divide-with-remainder (numerator denominator)
  (floor numerator denominator))
(cl-spec:defspec-function divide-with-remainder
  (:args (numerator integer) (denominator (range integer 1 20)))
  (:returns (values integer integer))
  (:post-values (quotient remainder)
    (= numerator (+ (* quotient denominator) remainder))
    (<= 0 remainder (1- denominator))))
```

`(:returns (values SPEC...))` checks the exact count and each value in order.
`(:returns (values))` accepts zero values, while `(values null)` requires one NIL.
Ordinary `(:returns SPEC)` still checks only the primary value, treating zero
values as NIL. The `values` declaration is specific to Function Spec returns.

`:post-values` explicitly names every return and cannot coexist with `:post` or
`:signals`. It requires a fixed return declaration, a body, and distinct bindable
names that do not collide with arguments, suppliedness variables, or `RESULT`.
`RESULT` still means the primary value in either post clause. Existing `:post`
also works with a fixed return declaration. CLOS construction accepts
`:return-spec '(values ...)` and `:post-value-variables '(...)`; its compiled
post predicate receives the full value list before the bound arguments.
`function-spec-post-value-variables` returns `:primary` for an ordinary post.

Count failures distinguish `:missing-values` and `:extra-values`; per-value
errors retain their zero-based position in `:tuple-path`. Shrinking preserves
that position and does not cross a fixed return violation into a post violation.
Results retain primary `:value` and all frozen values in `:outcome`. Artifact v1
persists the new `:return-values` failure identity for direct recheck; it still
requires only the concrete inputs to be serializable. Definition/result schema
v1 gains the `:values` IR kind and explicit `:post-value-variables` metadata.

### Optional positional arguments

```lisp
(defun optional-value (&optional (value 42)) value)
(cl-spec:defspec-function optional-value
  (:args &optional (value (nullable integer) supplied))
  (:returns (nullable integer))
  (:post (if supplied (eql result value) (= result 42))))
```

After `&optional`, each declaration is `(NAME SPEC)` or `(NAME SPEC SUPPLIED-P)`.
Contract predicates receive `NIL` for an omitted value and false suppliedness;
explicit `NIL` has true suppliedness and must satisfy its spec. The target's
default forms run only in the actual call. There are no contract default forms.
Multiple optional parameters are positional: supplying a later one also supplies
every preceding one. Required parameters precede the single `&optional` marker.

The generator chooses an optional prefix, and shrinking can remove its suffix.
Saved evidence retains the raw call list, while named counterexamples include
contract values and declared suppliedness flags. Function introspection adds
`:kind :optional` and `:supplied-p` to optional entries. `defproperty` bindings
remain required pairs.

### Keyword arguments

```lisp
(cl-spec:defspec-function lookup-page
  (:args (query string) &key ((:limit limit) integer supplied))
  (:returns list)
  (:pre (or (not supplied) (plusp limit))))
```

Each keyword declaration explicitly pairs the external keyword with its variable:
`((:KEYWORD VARIABLE) SPEC [SUPPLIED-P])`. This supports aliases and requires no
runtime symbol interning. Omitted values bind `NIL`; suppliedness distinguishes
explicit `NIL`. Repeated call keys bind and validate their first value, as Common
Lisp does; later duplicate values are ignored. Argument order is passed unchanged
to the target and retained in artifacts.

The keyword tail must have an even length and keyword keys. Unknown keys are
refused unless the declaration ends in `&allow-other-keys` or the first call-side
`:allow-other-keys` value is true. That control keyword is reserved and cannot be
declared as a parameter. Optional parameters consume their positions before the
keyword tail: all optionals must be supplied to reach keyword arguments.
Generation includes declared key pairs; shrinking can remove whole pairs.

### Rest arguments

```lisp
(defun total (&rest items) (reduce #'+ items :initial-value 0))
(cl-spec:defspec-function total
  (:args &rest (items (list-of integer)))
  (:returns integer)
  (:post (= result (reduce #'+ items :initial-value 0))))
```

`&rest (NAME WHOLE-LIST-SPEC)` declares exactly one parameter without a suppliedness
flag. Its spec validates the entire remaining list, including the empty list;
use `(list-of integer)` for homogeneous elements or `(tuple integer string)`
for a fixed heterogeneous tail. Required and optional parameters consume their
positions first. Predicates receive the original remaining list, preserving its
objects and identity, and the rest binding is always present.

An `&key` section may follow the rest declaration. Both see the same tail,
including duplicate keys and control pairs: the whole-list rest spec and the
keyword rules must both hold. Without `&key`, generation uses the whole-list rest
spec's generator. With `&key`, an exact, unannotated `(list-of t)` rest spec uses
keyword generation, and a length-constrained universal one — `(list-of t
:min-length N [:max-length M])` — is filled with keyword pairs whose total length
stays inside those bounds; a minimum longer than the distinct keyword count reuses
declared keywords, which a raw call allows because the first occurrence binds, and
an empty `&key` section is filled with the standard `:allow-other-keys` control
pair rather than signalling that no keyword can be generated. A rest spec
registered under a name is classified like the same spec written inline —
reference chains are followed — while a name annotated with a custom generator
keeps that generator instead of the keyword shortcut. Every pair —
declared or control — is drawn through the backend's one generator protocol, so a
keyword whose value spec compiles to a constant receives that constant: `null`,
`(member nil)` and a reference to either generate `NIL`, never `T`.
Other rest specs use their own generator and check each candidate call against
the complete argument schema. Each candidate is reserved from the run's
generation budget and each refusal is counted in the generation report, as a
bounded `and` filter's are; exhausting the budget ends the run with status
`:error` and the report's `:termination :budget-exhausted`, which is not a claim
that no valid call exists. Custom generator annotations do not bypass this check.
Rejected generated candidates never reach the target. Shrinking also checks both
constraints before execution, and removes a keyword pair — including the
`:allow-other-keys` control pair — only while the call still satisfies the whole
argument schema, so the advertised shrinking capability matches what shrinking
can actually propose. Raw calls must remain finite proper lists. Introspection marks the parameter `:kind :rest`; rest declaration changes
participate in the definition digest.

### Shrinking correlated arguments

A leading `:shrink` clause receives the current argument list and returns a proper
list of candidate argument lists, in preference order:

```lisp
(cl-spec:defgenerator interval-arguments ()
  (:shrink (arguments)
    (unless (equal arguments '(0 2 1))
      (list '(0 2 1))))
  (list 10000 20000 15001))
```

Use it through `(:args-generator interval-arguments)`. The runner checks each
candidate against the argument schema, then the precondition, then calls the
target. It accepts only a changed input with the original failure identity and
restarts from that input. It does not independently shrink fields. Visited inputs
are skipped, and the original observation is retained throughout.

For an ordinary property with one binding, the argument spec's own generator
can supply a shrinker over individual values.

```lisp
(cl-spec:defgenerator halves ()
  (:shrink (n) (list (floor n 2)))
  200)
(cl-spec:defspec big-integer integer (:generator halves))
(cl-spec:defproperty small-integer ((n big-integer)) (< n 50))
(cl-spec:property-result-shrunk-counterexample
 (cl-spec:run-property 'small-integer :seed 42))  ; => (N 50)
```

The property fails on 200, 100 and 50, then passes on 25. Each candidate must
satisfy the argument spec and produce the original failure to be accepted.
The runner copies conses and arrays before calling the shrinker. Other objects
retain their identity, so a shrinker for a CLOS instance should construct its
candidates without modifying the instance.
Both forms of custom shrinking accept `:options '(:shrink-budget 100)` on the run.
The default is 100 and the supported range is 0–100000. Candidate batches must be
finite proper lists within the remaining budget. An oversized batch stops the
search before invoking its candidates. Duplicates and rejected candidates consume
budget.

Malformed candidate lists, shrinker errors, and detected cons/array mutation stop
the search while preserving previous evidence. User shrinker code must terminate;
cl-spec does not interrupt arbitrary code or restore external state. Deterministic
candidate order is needed for replay, and the result is not a global minimum.
The CLOS equivalent is `:shrinker`, read by `custom-generator-shrinker`; changing
it on a source-backed generator requires matching source and draw-function updates.
The source declaration participates in the definition digest. A custom value in
a multi-argument property, an individual function-spec `:args` binding, a field,
a collection element or an AND conjunct is held fixed during shrinking.

### Shrink reports

For a fresh generated run, `property-result-shrink-report` and the
`:shrink-report` key of `result-data` return `:not-collected` or a plist with
required keys `:candidates`, `:budget` and `:termination`, and optional
`:timed-out-candidates`. Each key occurs at most once. The counts are
nonnegative integers, and `:timed-out-candidates` cannot exceed
`:candidates`. The budget is an integer from 0 to 100000 or `:unbounded`.
With an integer budget, `:candidates` cannot exceed it.
Termination is a keyword and can be backend-specific. `:budget-exhausted`
requires an integer budget.

Check-it reports an integer budget for custom and fixture shrinking and for
zero-candidate reports that explain why it skipped a search, such as
`:disabled`, `:no-shrinker`, `:not-a-target-failure` and
`:state-restoration-unavailable`. A native search outside a fixture reports
`:budget :unbounded` when `:trial-timeout` is set. It reports `:not-collected`
without `:trial-timeout`, including when only the whole-run `:timeout` is set.

When a search runs with `:trial-timeout`, check-it includes
`:timed-out-candidates`, even if the count of candidates rejected after a
recoverable trial timeout is zero. Check-it omits the key on skipped-search
reports and on searches without `:trial-timeout`. An absent key means the
count was unmeasured.

Check-it tracks `:candidates` separately from ordinary `:trials`:

- Custom shrinking counts each candidate it considers, including duplicates
  and candidates rejected by schema validation or a precondition. If the
  search refuses a candidate list during its proper-list and remaining-budget
  check, the inspected prefix counts against that budget. For a fixture recipe
  shrinker, check-it first requires the raw recipe batch to be a proper list
  within the full configured budget. A refusal at this stage ends the search
  with `:shrinker-error` and adds zero candidates. A list that passes then
  proceeds to the remaining-budget check.
- Native shrinking counts each candidate the backend starts testing as a
  whole input, including candidates the test rejects before invoking the
  target. A recoverable trial timeout before that test starts also adds one
  candidate. Generator-internal prefilter rejections that complete before
  the trial deadline are excluded. Native shrinking for fixtures stops
  at its integer budget before counting another candidate.

For a fixture recipe that uses native tuple shrinking, check-it can revisit
earlier fields after a later field has shrunk. The passes share the candidate
budget and the run deadline. A pass can continue from a newly observed matching
failure. An unchanged or previously visited starting recipe ends the revisits.

Counterexample artifacts retain the report as historical metadata when
available, including stored combinations that fresh backend validation would
refuse. Older artifacts that omit the report project `:not-collected`.

## Runtime instrumentation

Load the optional system, then select the checks to enforce at call sites:

```lisp
(asdf:load-system :cl-spec/instrument)

(defun positive-step (x) (1+ x))
(cl-spec:defspec-function positive-step
  (:args (x integer))
  (:pre (plusp x))
  (:returns integer)
  (:post (> result x)))

(cl-spec/instrument:instrument-function
 'positive-step :scopes '(:input :output :post))
(positive-step 1) ; => 2
;; (positive-step 0) signals an input/precondition violation before running the target.

(cl-spec/instrument:instrumented-function-p 'positive-step) ; => T
(cl-spec/instrument:uninstrument-function 'positive-step)   ; => T
```

All three scopes are enabled by default. `:input` checks arity, argument specs and
`:pre`; `:output` checks the primary or fixed multiple-value return contract; `:post` checks postconditions.
Checks use no generator. Violations are `cl-spec/instrument:instrumentation-violation`
conditions, a subtype of `cl-spec:spec-violation`, with function, scope and reason
readers in the instrumentation package. Existing spec-violation readers expose
structured paths and errors. The target executes once; all its return values and
conditions pass through when checks succeed. A `spec-violation` from `:pre` is an input refusal, as in `check-function`;
other precondition errors and all postcondition errors propagate. Argument and return
specs retain the ordinary validation/explanation behavior.

Use `:registry` to select a registry; the earlier positional registry argument
also works; NIL selects the current default registry. Reinstall to refresh captured
contracts or change scopes. Named spec
references resolve in the selected registry on each call. Postconditions see the
arguments after any target mutations, as in `check-function`.

Uninstrumenting restores the original only if the current definition is still
the installed wrapper. A later redefinition or `fmakunbound` is preserved. `instrumented-function-p` also drops detached
installation entries; that boolean query or uninstrumenting releases that state.
`instrumentation-status` preserves it so repeated diagnostic queries remain useful.
Only ordinary symbol-named functions outside `COMMON-LISP` are supported; macros,
special operators and generic functions are refused. Captured function objects,
lexical calls and inlined calls bypass the wrapper. Undefined targets signal
`unbound-target`; unsupported definitions signal `unsupported-instrumentation-target`
with name and reason readers. Both belong to `cl-spec-error`.

`(cl-spec/instrument:instrumentation-status 'positive-step)` returns a record
with `:status` (`:not-installed`, `:current`, `:stale`, `:indeterminate`),
`:reasons`, installed/current declaration digests and `:scopes`. It also returns
`:installed-digest-omissions`, `:current-digest-omissions` and `:digest-exclusions`.
Installed details are snapshots; current omissions come from the current query.
`:not-collected` means no corresponding inspection was performed. It does not call
the target, refresh the wrapper or discard installation evidence. Use `:registry`
when comparing against a registry other than the current default.

`(cl-spec/instrument:refresh-instrumentation 'positive-step)` explicitly refreshes
an active installation, using its stored registry and scopes unless overridden.
It compiles the new checks and captures metadata before replacing the wrapper;
a refusal preserves the old installation. Detached or absent installations are
refused, and an external redefinition is never overwritten by refresh.

Status compares captured declarations and predicate identities separately from
registered dependencies. Reinitialization, replacement, removal and a new compiled
pre/post predicate are detected. Named spec references continue resolving dynamically:
a dependency-only digest change is reported as `:dependency-status :changed`
without declaring the captured checks stale. When the local declaration also
changes, dependency comparison is indeterminate because the full digest includes
both. Incomplete digests yield
`:indeterminate` unless a known difference already establishes staleness. No
extra digest computation is added to ordinary function calls. Status cannot
prove that a closure's captured state or external application state is unchanged.
`:signals` remains unsupported for installation/refresh; after such an edit,
status detects the stale contract and explicit uninstrumentation remains required.

The argument contract describes the whole call, not just a prefix of the target's
lambda list. For example, `(:args (a integer))` admits exactly one argument even if
the target accepts optional extras. Optional contracts preserve omission; rest contracts validate the whole remaining list.

Violation specs are the actual argument/return IR, an argument tuple for arity, or
a predicate spec for pre/post. Precondition values are the argument list; postcondition
values are `(primary-value . arguments)` for `:post` and
`(returned-values-list . arguments)` for `:post-values`. With only `:post` scope
enabled, explicit value bindings use NIL for absent values and ignore extra values;
return count enforcement belongs to `:output`. Error records use the usual `:actual`,
`:expected`, and explainer `:kind` vocabulary.

Serialize installation/removal
with function redefinition in concurrent applications.

## Generated run time limits

Pass wall-clock limits in seconds to either `run-property` or `check-function`
through `:options`.

```lisp
(cl-spec:run-property 'addition-preserves-order :seed 42
  :options '(:timeout 5 :trial-timeout 1 :cleanup-timeout 1/2))

(cl-spec:check-function 'bounded-value :trials 100 :seed 42
  :options '(:timeout 5 :trial-timeout 1))
```

- `:timeout` bounds preparation, generation, shrinking and finalization under
  one deadline. Preparation includes registry lookup and metadata.
- `:trial-timeout` starts a fresh deadline for each ordinary trial and each
  shrink candidate. It covers input generation, validation and the call for
  an ordinary trial, and preparation and evaluation of a shrink candidate.
  A candidate that reaches its trial deadline is rejected after any required
  fixture cleanup completes. If the deadline arrives during its cleanup hook,
  the hook can finish within its cleanup budget and any enclosing deadlines.
  Shrinking can continue with the best observed failure. The
  [shrink report](#shrink-reports) counts these rejections in
  `:timed-out-candidates`. A cleanup error or cleanup timeout still stops the
  run. A custom shrinker invocation also gets a fresh limit and stops the run
  if that limit expires.
- `:cleanup-timeout` bounds the fixture's cleanup hook. When any timeout is
  enabled and no cleanup limit is supplied, cleanup gets one second at most.
  If a run or trial deadline interrupts setup or evaluation, cleanup gets
  that bounded grace period even after the deadline. A timeout can therefore
  take longer than the requested run or trial limit. During ordinary trial
  cleanup, the remaining trial time also bounds the hook.
  Ordinary cleanup in an untimed nested fixture uses the enclosing clocks
  already running. If an enclosing run or trial deadline interrupts the
  nested setup or evaluation, the expired run supplies the cleanup grace for
  each hook. Several hooks can take more than one cleanup period in total.

The limits accept positive finite real numbers below 2³¹ seconds. A result's
`:options` records the supplied limits, which are inherited when replaying
from the result. A replay uses fresh clocks, so elapsed times and the phase
reached can vary.

`run-properties` and `check-contracts` apply `:options` to each generated run.
Each property or generated suite entry gets its own `:timeout`.

When a deadline stops the run, `result-data` reports `:status :timeout` and a
`:timeout` record with `:limit` (`:run`, `:trial` or `:cleanup`), a one-based `:trial`
and the `:phase` reached. A timeout during `:preparation` records zero
completed trials and leaves uncollected metadata unavailable. A fixture's
cleanup outcome is recorded under `:timeout :cleanup`, separately from the
primary timeout. When several hooks run for one cancellation, the record
keeps the first incomplete cleanup or `:completed` if all hooks complete.
Counts and coverage reflect completed ordinary trials. The original failure and
any accepted reduction remain available if shrinking times out. A timeout in
`:finalization` retains completed counterexample projections. Verified
inputs whose naming timed out use their saved raw arguments. An observation
whose argument check timed out remains available as failure evidence.

Time limits use current-thread timers on threaded SBCL with the check-it
backend. Other Lisp implementations and backends reject time limit options.
The runner arms the earlier of the applicable run and trial deadlines.
Once an ordinary trial deadline starts an unwind, arbitrary application
`unwind-protect` cleanup can run past the overall `:timeout` before the runner
regains control. An application cleanup that performs its own non-local exit
can replace the timeout transfer and let application execution continue. If
control reaches the runner, the recorded timeout remains the result.

When a non-local exit crosses a timed fixture cleanup, its destination matters.
If a property catches the exit within its run or trial, a deadline that expired
during the hook stops the property before work after the catch can continue.
The same rule applies to a catch inside an enclosing timed cleanup hook.
If the exit leaves the clock's scope, a deadline that elapsed during the hook
allows rollback to finish and the original transfer to reach the caller.
A deadline still in the future stays armed. It can expire during later
application rollback or after that rollback redirects control into the run.
If the deadline has already expired, the runner holds it during the outward
unwind so the original transfer can complete. When rollback redirects that exit
back into a generated `defproperty` predicate, the predicate checks between
top-level body forms for deadlines held since entry, including deadlines of
enclosing runs. For example, if a top-level `catch`
returns after the redirect, the next form will not start. Recompile existing
`defproperty` declarations to enable these checks.

Use an explicit checkpoint when work resumes inside a single form, such as
another iteration of a loop, or in a hand-written predicate. A direct call to
a predicate during rollback leaves the enclosing property's held deadline alone.

`with-deadline-checkpoint` evaluates its body, checks the earliest applicable
deadline on return, and preserves all values if execution can continue.
For example, wrap both the local catch and the surrounding rollback when work
resumes after both have completed.

```lisp
(cl-spec:with-deadline-checkpoint
  (catch 'resume-property
    (unwind-protect (check-operation)
      (when (rollback-and-continue-p)
        (throw 'resume-property :rolled-back)))))
```

An outward transfer through this form proceeds through ordinary Lisp unwinding.
Call `check-deadline` directly at other safe continuation points. It returns
NIL when execution can continue. Checkpoints examine deadlines still awaiting
delivery. An expired deadline uses the current check's timeout path and the
original absolute deadline, with collected fixture cleanup evidence. A
checkpoint inside a timed cleanup observes the cleanup's own clock while
enclosing clocks are paused.

On 32-bit x86 Windows, SBCL does not expose the destination to cleanup code,
so a locally caught fixture exit can need an explicit checkpoint before the
property resumes work.

Foreign calls and code that defers asynchronous interrupts can postpone delivery.
Fixture hooks and wrapper unwind code still own application resource release.
Use process supervision when a caller needs a hard bound on the entire image.

## Verification evidence

Property and function checks record each failing invocation with its input,
failure identity, condition and explanation. Shrinking accepts only observations
with the original failure identity: a false result cannot shrink into an error,
and an error cannot shrink into another condition type. Within each function
contract clause, return-spec failure shapes and post-form positions must match;
the existing rule still permits crossings between return-spec and postcondition
failures with known identities. Unknown post-form identities cannot match.
Classification never calls the target again; shrinking itself executes candidates
only after checking their argument specs.

```lisp
(cl-spec:defproperty under-five ((value (range integer 0 10)))
  (< value 5))

(let ((result (cl-spec:run-property 'under-five :seed 42)))
  (list (cl-spec:property-result-shrunk-outcome result)
        (cl-spec:trial-observation-arguments
         (cl-spec:property-result-failure-evidence result))
        (cl-spec:trial-observation-arguments
         (cl-spec:property-result-shrunk-evidence result))))
;; => (:USED (6) (5))
```

A shrunk result is an observed reduction, not a guarantee of global minimality.
If none is accepted, the original observation remains available. Conses and
arrays are copied for evidence while the target receives the actual generated
objects. Detected argument mutation or a shrinker error stops the search while
preserving any earlier accepted observation. Arbitrary object state and external
state are not checkpointed. Copies and comparisons use iterative graph traversal,
and invocation provenance does not retain all trial observations.

Some check-it shrink callbacks expose internal representations, such as character
lists for strings. These are rejected when they do not satisfy the argument spec;
the original counterexample remains available if no valid reduction was observed.

Introspection records have `:entity-kind` (`:spec`, `:property`, or
`:function-spec`); existing `:kind` fields retain their node or author
classification. `schema-info` describes the versioned Lisp protocol. All three
definition readers include `:schema-version 1`, `:record-kind :definition`,
`:definition-digest`, `:definition-digest-complete`, `:definition-digest-covers`,
`:digest-omissions`, `:digest-exclusions` and `:capabilities` on the root record. Nested specs remain ordinary IR projections.
Consumers should ignore unknown keys and explicitly handle
unsupported versions. `result-data` returns the same metadata with
`:record-kind :result`, captured before execution, plus trials, budget and the
original/selected failure evidence. Results also expose `property-result-entity-kind`.

The digest tracks stored declarations and their registered spec/generator
dependencies, including whole-argument generators. It excludes target/helper
implementations, captured/external state, source locations and backend settings.
It is a bounded, non-cryptographic change detector; it does not prove that a run
is reproducible. Missing dependencies, opaque values or exceeded limits produce
NIL with `:definition-digest-complete NIL`, never a trusted partial digest.
`definition-digest` returns `(values digest complete-p omissions)`. New digests
use `fnv1a64-v2:`. Acyclic declaration substructures are hashed by content, so
coalescing them during compilation preserves the digest. Cycles use deterministic
references to ancestors. Each omission is
`(:kind KIND :path PATH :target SYMBOL-OR-NIL :reason REASON)`. Kinds are
`:unresolved-reference`, `:opaque-definition`, `:missing-source`, `:opaque-value`,
`:uninterned-symbol` and `:resource-limit`. Stable traversal paths identify the
first occurrence; independent omissions are collected within the traversal limits.
`:digest-exclusions` lists the intentional scope exclusions above and does not make
an otherwise complete digest incomplete.

`backend-capabilities` takes a spec object (for a registered name, use
`find-spec`) and describes that spec as the root. `property-data` describes
the property's input schema, and `result-data` records the capabilities used
by the run. With the currently installed backend, generator construction
may be `:available`, `:unavailable` or `:unknown`; shrinking can additionally be
`:none` when disabled, when the root custom generator has no shrinker, or when
all tuple elements lack a shrink strategy. Empty plists and plists containing only
required constant/custom fields also have no shrink strategy; optional field
removal is a strategy even when field values cannot shrink.
Legacy non-plist constants retain the backend's coarse `:available` shrinking
report; the plist-specific check excludes constant children from its strategy.
Construction availability does not promise a valid draw or an accepted reduction.
No trials, targets or custom generator bodies run during built-in introspection.
Runs reuse capabilities captured from the actual compiled generator; older
backends that omit this report produce `:unknown` capabilities in results.
Instrumentation is `:available` for supported function targets after loading
`cl-spec/instrument`, independently of the generator backend. This denotes support,
not active wrapping; use `cl-spec/instrument:instrumented-function-p` for active state.
See specification §38.1 for the full contract.

Backend implementers must supply explicit nonnegative `:trials` counts and
observations for failures. Missing counts or contradictory evidence signal
`invalid-backend-result`; see specification §14 for the outcome protocol.

## Reading a specification

The `describe-*` functions print human-readable views of the data that
`spec-data`, `property-data`, `function-spec-data` and `requirements-data`
return. They run no check, call no predicate or target, and write nothing to
the registry. The names below stand for definitions registered in your
application. The `:evidence` line also needs a contract whose arguments can be
generated.

```lisp
(cl-spec:describe-function 'withdraw!)                       ; contract summary
(cl-spec:describe-function 'withdraw! :detail :full)         ; + IR, dependencies, digest
(cl-spec:describe-function 'withdraw! :detail :verification) ; generators, fixture, policy
(cl-spec:describe-function 'withdraw! :detail :evidence
                           :results (list (cl-spec:check-function 'withdraw! :trials 50))
                           :evidence (getf (cl-spec:check-requirements 'withdraw!) :evidence))
(cl-spec:describe-property 'withdraw-preserves-total)
(cl-spec:describe-spec 'account :detail :full)
(cl-spec:describe-requirements 'withdraw!)
```

`describe-function` takes the function's name. It lists the function's contract,
the properties `:about` it and its law requirements. If no contract is
registered, it says so and still lists the other two. With `:detail :evidence`,
it shows only the results and evidence records you pass. A definition or
obligation with nothing supplied is reported as unverified.

Every status is printed as the keyword the data carries, followed by a fixed
explanation in brackets, for example
`:bound [bound to a registered definition (this is not evidence)]`.
A result is compared with the current definition through its saved digest
(`:declaration-matches` or `:declaration-changed`). Implementation bodies are
outside the digest, and the view says so. All keywords accept `:stream` (a
stream, or `t`) and `:registry`. The text layout is for people; programs should
read the structured data.

## Input coverage

Opt-in coverage separates generated inputs, validated inputs, precondition admission,
target observations and completed checks. `coverage-schema` describes dimensions;
`coverage-data` reads saved facts. For a required positional argument declared
as `(range integer ...)`, `:observe` records boundaries and signs separately.
It preserves seeded draws. Plist optional keys, extra keys and finite integer
field boundaries also support a bounded `:exercise` plan. Neither mode changes
`:passed` or evidence policy version 1. See the [coverage guide](docs/guides/coverage.md).

## Testing

```bash
rove cl-spec.asd
```

## Known limitations

`cl-spec/check-it` cannot generate values for every spec it can validate and
explain:

- The built-in type generators cover `integer`, `fixnum`, `rational`, `real`,
  `float` and its four standard formats, `character`, `string`, `null`,
  `boolean`, `keyword`, `symbol`, `list` and `vector`. Compound integer and
  float intervals such as `(type (integer 0 (10)))` generate within their bounds.
  A bound of `*` leaves that end unbounded and `(10)` excludes 10. Very large
  or tiny float endpoints can be refused with kind `:range-too-wide`.
  Bare `rational` and `real` are supported. The compound type forms
  `(rational a b)` and `(real a b)` have no built-in generator. Use
  `(range real a b)` for a real interval and
  `(and (type rational) (range real a b))` for a rational interval.
- The default `keyword` generator draws from `:a` through `:z`. The default
  `symbol` generator also draws eight writable symbols from its own package.
  Unique collections and map counts use those finite vocabularies. Keywords
  are constants. Use `(member ...)` for application symbols.
- Default lists and vectors contain up to eight small integers. Use
  `list-of` or `vector-of` to describe the elements.
- A numeric domain with an open end, such as `integer` or `(range integer 0 *)`,
  draws mostly small values. About one draw in four is wider, up to 16384 from
  the bound, or from zero without a bound. A fault that needs a larger input can
  pass. Declare the largest input that the function supports, for example
  `(range integer 0 1000000)`. That range draws evenly across its width, so add
  small inputs as fixed examples.
- 16384 limits the wider draws, not every value. An ordinary draw goes further
  when the bound is far from zero. For `integer` and `real`, it also does so
  when the same run contains a large finite `integer` range or `:min-length`:
  next to `(range integer 0 1000000)`, `(range integer 0 *)` reaches several
  million. If an argument is a length or a recursion depth, give that argument
  its own upper bound.
- With neither endpoint specified, rational generation uses denominators up
  to 10. With at least one endpoint specified, the generator fills any missing
  endpoint and interpolates in steps of `1/2^24` of that finite interval's
  width. Denominators can grow with the endpoints and interval width.
- Built-in numeric shrinking preserves the declared type and bounds and keeps
  the magnitude within that of the original value. Real ranges preserve the
  floating-point format of float candidates. Run this one-trial example on
  SBCL with `cl-spec/check-it` loaded.

  ```lisp
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defproperty negative-real ((n (range real 2/3 10/3)))
      (:trials (:normal 1))
      (< n 0))
    (let ((result (cl-spec:run-property 'negative-real :seed 42)))
      (list (cl-spec:property-result-counterexample result)
            (cl-spec:property-result-shrunk-counterexample result))))
  ;; => ((N 2.664214) (N 1.0))
  ```
- Other types such as `number`, `cons`, `t`, `hash-table` and `(vector integer 2)`
  signal `generator-unavailable` with kind `:unsupported-type` and name the
  type. Attach a custom generator with `defgenerator` and `(:generator NAME)`
  to generate values for those specs.
- `(not ...)`, a bare `(satisfies ...)`, `(instance-of ...)`, and a spec that
  refers back to itself (directly, or through `list-of`/`vector-of`/`tuple`)
  have no generator; `sample`/`generator-for` signal `generator-unavailable`.
  Validation and `explain` still work on these, with three limits. A spec that
  reaches itself again on the same value without descending into it (two aliases
  naming each other, or `(and integer self)`) signals `invalid-spec-form` when
  checked. A value that contains itself is not admitted by a recursive spec; it is
  reported as a `:cyclic-value` error instead of being followed, and a `not`
  does not turn that refusal into an admission, so an alias and its target agree.
  A value nested more than `*reference-depth-limit*` (default 1000) references
  deep — a linked structure validated through a recursive spec — signals
  `validation-depth-exceeded` instead of exhausting the control stack; it is
  neither admitted nor refused, also when a predicate or a reader started the
  nested check. Bind the limit higher for a larger control stack. Explaining a
  refusal d levels deep costs O(d²), because every nested error carries its
  path from the root.
- Real-range generation widens to double-float when a width or draw could
  overflow a single-float. When the host signals `floating-point-underflow` while
  converting the width or computing a finite draw, the generator uses exact
  rational arithmetic for that operation. If a finite width or endpoint exceeds double-float
  range, as in `(range real -1d308 1d308)` or a range bounded by `(expt 10 400)`,
  generation signals `generator-unavailable` with kind `:range-too-wide`.
- An infinite lower bound of −∞ or upper bound of +∞ allows finite draws on that
  side. A lower bound of +∞ or upper bound of −∞ admits no integer. When a real
  interval admits only that infinity, its generator returns the endpoint.
  A reversed interval signals `generator-unavailable` with kind `:empty-domain`.
  UNIQUE treats an empty integer interval as an empty element domain. Real
  ranges, including those limited to an infinity, have no UNIQUE enumeration.
- `(and ...)` generates from one source chosen by a fixed policy: the AND's own
  `(:generator NAME)`, else a unique conjunct carrying a custom generator, else
  the folded `(type ...)`/`(range ...)` base, else the first conjunct whose
  ordinary construction succeeds. An `and` of predicates alone (e.g.
  `(and (satisfies oddp) (satisfies plusp))`) signals `generator-unavailable`.
  Folding treats `(range * *)` as a real constraint and `(type nil)` as an
  empty type, including inside nested or named conjuncts.
- A conjunct the source cannot discharge is enforced by a bounded filter that
  re-checks the whole `and`. One generation request shares a budget of
  `1000 × N` candidate reservations (`N` is the requested value or trial count;
  `sample ... :generation-budget` overrides it), and running out signals
  `generation-budget-exhausted` with the attempt, rejection and phase counts.
  That means this strategy did not find a value within its budget; it does not
  prove the spec is unsatisfiable.
- Validation predicates and readers must not modify the value they are given or
  anything reachable from it (plist/alist entries, hash-table entries,
  array/vector elements, CLOS or structure slots, or a mutable object shared
  inside the input). cl-spec neither detects nor restores a violation, so an
  admissibility, shrinking or replay guarantee that depends on such validation is
  void after one.
- A `(range integer ...)` with fractional endpoints generates the integers
  between them, as validation reads them: `(range integer 1/2 7/2)` draws 1, 2
  and 3. A range that admits nothing — no integer between its endpoints, or a
  minimum above its maximum — signals `generator-unavailable`.
- `member` compares with `eql`, so a value generated from it is one of the
  literal objects written in the spec: for a string, list or array literal there
  is no other object that satisfies the spec. Two consequences follow. A target
  that destructively modifies such a value modifies the registered spec, whose
  source form and digest then change. And a generated value holding the same
  literal twice, such as `("a" "a")` from `(list-of (member "a" "b"))`, shares
  structure, which a counterexample artifact refuses as `:sharing-or-cycle`. A
  saved string would not be `eql` to the literal anyway, so such an artifact could
  not recheck. Prefer symbols, numbers or characters in a `member` spec.
- Replaying a property run from an integer seed requires SBCL; other
  implementations signal `unsupported-seed`.

## Documentation

- [`docs/tutorial.md`](docs/tutorial.md) — introductory tutorial: value specs,
  properties, shrinking and replay, function contracts, `:signals`, `:cases` and
  `check-call` on a shopping cart; a Japanese edition is in
  [`docs/tutorial.ja.md`](docs/tutorial.ja.md)
- [`docs/api/`](docs/api/README.md) — API reference for the public packages,
  generated from their docstrings
- [Law requirements](docs/guides/law-requirements.md) for the public API,
  saved evidence and the payment examples
- [Evaluating a function contract](docs/guides/mutation.md) with hand-written
  mistakes and valid alternatives. The [worked comparisons](eval/README.md#function-contract-mutants)
  separate fixed examples, common inputs and ordinary first-failure runs.
- [`docs/guides/structured-data-walkthrough.md`](docs/guides/structured-data-walkthrough.md)
  — runnable structured-data integration walkthrough
- [`docs/guides/function-spec-cases-walkthrough.md`](docs/guides/function-spec-cases-walkthrough.md)
  — runnable named per-condition Function Spec walkthrough
- [`docs/guides/state-observation-walkthrough.md`](docs/guides/state-observation-walkthrough.md)
  — runnable capture and post-run state constraint walkthrough
- [Coalton and cl-spec](docs/guides/coalton-discount.md) for a typed discount
  function checked with a function contract and a property
- [`docs/guides/self-specification-guide.md`](docs/guides/self-specification-guide.md)
  — loading, isolating, exploring and running the executable self-specifications,
  and the fault-injection and repair-comparison tasks in [`eval/`](eval/README.md)
- [`docs/cl-spec-specification-v0.2-draft.md`](docs/cl-spec-specification-v0.2-draft.md)
  — the specification
- [`docs/superpowers/specs/`](docs/superpowers/specs/) — design documents, including
  historical proposals; read them as records of when they were written, not as
  the current usage guide
- [`examples/structured-data.lisp`](examples/structured-data.lisp) and
  [`examples/function-spec-cases.lisp`](examples/function-spec-cases.lisp) — the
  executable examples the guides run
- [`examples/stateful-withdraw.lisp`](examples/stateful-withdraw.lisp) — the
  executable capture/state-post example the state observation guide runs
- [`examples/tutorial-cart.lisp`](examples/tutorial-cart.lisp) — the executable
  example the tutorial runs

The API reference is regenerated and committed by CI after every push to
`main`. Regenerate it locally with:

```lisp
(asdf:load-system "cl-spec/api-docs")
(cl-spec/api-docs:generate-api-docs)
```

## License

MIT

### Programmatic definition invariants

The CLOS construction and evaluator extension points below are development
interfaces. See the [1.x compatibility policy](docs/compatibility.md) for the
supported registry protocol and read APIs.

`property`, `function-spec` and `custom-generator` validate construction,
reinitialization and class-update initialization. Arguments normalize to IR;
names, bindings, trial budgets, callable predicates, source and metadata shapes
are checked even without a DSL macro. Properties require a compiled function;
custom evaluator subclasses specialize `cl-spec/src/property:validate-property-executable`.
Direct closures without source are supported, with incomplete declaration digests.
Body/function updates and source-bearing generator source/function updates must
supply both halves together. Function pre/post forms and predicates also change
together. These checks enforce representation consistency, not equivalence
between arbitrary supplied code and source text.

Registry writes call `validate-definition` before replacing definitions or
changing reverse indexes. Refused updates restore participating slot bindings,
including previously unbound slots. Subclasses extend
`definition-validation-slots` with an `append` method, and specialize
`validate-definition` (calling the next method) for their own invariants.
Successful changes to a registered property's targets/tags require explicit
re-registration to update indexes. Arbitrary destructive mutation inside slot
values and raw `slot-value` writes are outside automatic update validation;
registration validates again. The generic registry protocol still permits opaque
backend values through the default validation method.

After loading `cl-spec/instrument`, call
`cl-spec/specs:register-instrumentation-specifications` to register the optional
status API shape contract. The normal self-spec bundle does not load instrumentation.

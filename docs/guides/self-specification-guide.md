# Working with the executable self-specifications

`cl-spec/specs` is an optional bundle of executable contracts and semantic laws
about cl-spec's own public API. This guide shows how to load it in a fresh image,
keep it away from the registry under test, find the contract and properties that
describe a symbol, run one check or all of them, and read the structured result.
It also points at the fault-injection and repair-comparison procedure in
`eval/README.md`.

Find definitions in [`specs/`](../../specs/), which mirrors the relevant
source modules. For example, registry writes are in
[`specs/registry.lisp`](../../specs/registry.lisp) and validation in
[`specs/validator.lisp`](../../specs/validator.lisp). The root
[`specs.lisp`](../../specs.lisp) is the registration entry point.

Everything named here exists in the current implementation; the `describe-*`
printers are still stubs and no convenience API is invented for this guide.

## 1. Load the bundle in a fresh image

The core system never loads the bundle, check-it or Rove. Load the generator
backend first (it is what executes generated checks), then the bundle:

```lisp
(asdf:load-system "cl-spec/check-it")   ; installs the generator backend
(asdf:load-system "cl-spec/specs")      ; registers the self-specifications
```

Loading `cl-spec/specs` registers the bundle in the currently bound
`cl-spec:*registry*` and runs nothing. If you clear the registry or bind a fresh
one, register again:

```lisp
(cl-spec/specs:register-specifications)
```

Re-running it replaces the bundle's entries by name; it does not duplicate a
name or an index entry. Loading the core `cl-spec` system alone does not pull in
the bundle, check-it or Rove.

## 2. Keep the bundle's registry separate from the registry under test

A contract that exercises a registry-mutating API must not share its registry
with the definitions being checked. Bind a fresh registry, register the bundle
there, and pass the registry under test explicitly where the API takes one:

```lisp
(let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
  (cl-spec/specs:register-specifications)
  (cl-spec:check-function 'cl-spec:validate :trials 50 :seed 42))
```

The projection checks draw names already registered by the bundle. Artifact
checks create their failing property in a private registry. The round-trip law
rechecks the deserialized artifact against that registry and requires
`:same-failure`. A recheck against an empty registry returns `:definition-missing`.

The self-contract for `cl-spec:registry-register-property` takes a scenario
keyword as its fixture recipe (`:new`, `:replace`, `:refused-targets` or
`:refused-tags`). Setup builds a fresh target registry and pre-registers a
sentinel property for every trial. The `:around` wrapper scopes the frame
observer to that registry. The observer and the `:capture` and `:state-post`
forms use the public registry readers.

## 3. Find the contract and properties for a symbol

```lisp
(cl-spec:find-function-spec 'cl-spec:validate)   ; (values contract present-p)
(cl-spec:properties-for 'cl-spec:validate)       ; sorted property names
(cl-spec:function-spec-data 'cl-spec:validate)   ; declaration projection
(cl-spec:property-data 'cl-spec/specs::validate-cases-classify-admitted-and-refused)
```

`cl-spec:function-spec-data` returns a v1 envelope plus the contract's clauses.
A case-carrying contract adds `:case-selection :exclusive` and an ordered
`:cases`; a contract that declares `:capture` adds an ordered `:capture` of
`(:name NAME :form FORM)`; a contract or case that declares `:state-post` adds
its forms. A contract that declares none of these omits the keys, so a consumer
sees no fabricated clause. Producing the projection runs no guard, capture,
state-post or target.

`cl-spec/specs:contract-names` and `cl-spec/specs:property-names` are the
bundle's declared execution set. In a fresh registry that just ran
`register-specifications`, each list has exactly the same elements as the
corresponding registry listing (`cl-spec:list-function-specs`,
`cl-spec:list-properties`), with no duplicates; the order may differ, so
compare them as sets rather than with `equal`.

The `check-state-machine` self-contract covers machine objects and command lists
accepted by that machine's declared sequence spec. Its postcondition checks the
saved input and the observation's verdict and failure signature. The property
`counter-machine-reports-first-dropped-increment` checks a particular faulty
counter against an independent expectation. For `(:tick :drop :drop)` the
first discrepancy occurs at index 1, with expected count 2 and actual count 1.

## 4. Run one check or all of them

Individual contract (generated trials):

```lisp
(cl-spec:check-function 'cl-spec:validate :trials 50 :seed 42)
```

Individual property:

```lisp
(cl-spec:run-property 'cl-spec/specs::sample-reports-its-generation-request :seed 42)
```

Bulk, over the bundle's declared set:

```lisp
(let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
  (cl-spec/specs:register-specifications)
  (dolist (name (cl-spec/specs:contract-names))
    (format t "~A ~A~%" name
            (cl-spec:property-result-status
             (cl-spec:check-function name :trials 50 :seed 42))))
  (dolist (name (cl-spec/specs:property-names))
    (format t "~A ~A~%" name
            (cl-spec:property-result-status
             (cl-spec:run-property name :seed 42)))))
```

A property's trial count comes from its own `:trials` table under the selected
profile (`:normal` by default), not from a shared constant. Read
`(cl-spec:property-trials (cl-spec:find-property name))` for the declared budget
and compare the run's `cl-spec:property-result-trials` against it. `:skipped`,
`:pending`, generation exhaustion and an all-rejected run are not passes.

The Rove suites `cl-spec/tests/self-specs-test`,
`cl-spec/tests/self-properties-test` and
`cl-spec/tests/self-api-contracts-test` run the bundle through the normal test
path; `tests/self-api-contracts-test.lisp` adds the concrete boundary and
negative-data expectations.

### Generation and shrinking coverage

The generation law now visits every entry in a finite structured corpus on each
iteration: keyed alists and hash tables; homogeneous maps under EQ, EQL, EQUAL and
EQUALP; empty, exact-count and nested maps; both tagged-union alternatives; and
numeric and bounded-filter AND composition. A separate branch-targeting law uses
`sample :branch` for each tag, so reaching both branches does not depend on a seed.

`structured-retained-counterexamples-stay-valid` checks original and accepted
shrunk observations against the argument schema, compares failure identities, and
calls `check-call` on each saved input. Its targets are pure identity functions
with deliberately impossible return specs. The acceptance tests require actual
retained shrinks for the nonempty seed-1 fixtures, including a structural change
under EQUALP (hash-table contents included), and no claimed shrink for empty-map
fixtures. General generated runs may already start at a minimal input; unchanged
accepted candidates remain valid evidence but do not satisfy this additional
fixed-seed reduction check. These are finite examples, not a guarantee of global
minimality or a check of every intermediate shrink candidate.

Hash tables are checked directly in memory; this does not add hash-table artifact
support or state restoration. String-valued MEMBER keys are used in generation
checks but replaced by STRING in the recheck corpus: MEMBER compares with EQL,
and copying strings into saved cons/array evidence loses that identity. A negative
test records this limitation rather than accepting the copied input. EQ map
fixtures use symbols. The existing `retained-counterexamples-stay-valid` law
continues to check artifact rechecks for its serializable list/keyword domains.

`generation-exhaustion-preserves-budget-evidence` deliberately exhausts a
refusing AND filter and constant map-key generators in an isolated registry. It
checks the budget, reservation/rejection counts and absence of generated values;
boundary tests exercise budgets 0, 1 and 5 and verify the exhaustion location.
Exhaustion is never interpreted as evidence that the domain is unsatisfiable.
Generation fixtures live in
[`specs/fixtures/structured-generation.lisp`](../../specs/fixtures/structured-generation.lisp),
which depends only on the core.

## 5. Read a run

For a contract run:

```lisp
(let ((result (cl-spec:check-function 'cl-spec:registry-register-property
                                      :trials 20 :seed 42)))
  (cl-spec:property-result-status result)                 ; :passed :failed :error ...
  (cl-spec:function-check-result-case-report result)      ; per-case counts
  (cl-spec:property-result-failure-phase result)          ; :case-selection :capture :state-post ...
  (cl-spec:property-result-failure-reason result)
  (getf (cl-spec:result-data result) :failure))           ; structured observation
```

- The case report lists the declared cases in order, the target calls, passed,
  failed and error counts, `:case-selection-errors`, `:capture-errors` and
  `:never-called`, plus `:fixture-errors` for a contract with a `:fixture` such
  as `registry-register-property`. A backend that did not report leaves the report
  `:not-collected`, which is different from measured zeros.
- `:failure-phase` says where the trial stopped: `:case-selection` before the
  target, `:capture` before the target, `:state-post` after a passed outcome.
- `:failure :state` carries `:capture` (`:status`, `:declared`, `:values` as an
  ordered list of per-binding records, and `:error`, which is `NIL` unless a
  binding signalled) and `:state-post` (`:status`, `:reason`, `:case`, `:index`,
  `:form`, `:condition-type`). Each
  record is `(:name NAME :availability :collected :value VALUE)` or
  `(:name NAME :availability :unavailable :reason :opaque-value :type TYPE)`.
  A captured NIL is a `:collected` record with a NIL `:value`; a binding whose
  form never ran is absent from `:values` but still listed in `:declared`.
- A capture value that is or contains an opaque object is projected as
  `(:name NAME :availability :unavailable :reason :opaque-value :type TYPE)`,
  claiming no `:value`, rather than as frozen evidence. `TYPE` is ordinary data:
  a named type symbol, `(:kind :anonymous-class :metaclass NAME)` for a class
  with no name, or the `:unknown` fallback, so no live class object is
  published. Availability is
  framework metadata and is never inferred from the shape of the value, so an
  application value may legally equal any plist — including the unavailable
  shape itself. Capture observes a value and does not copy or restore it.

### Passed is not the same as sufficient

`:passed` says only that the observed trials found no violation. The bundle's
suites also assess every run's saved evidence against
`(cl-spec/specs:evidence-policy trials)`: the run completed its budget, every
trial reached a passed or failed verdict, and each declared case reached at least
one verdict.

```lisp
(let ((result (cl-spec:check-function 'cl-spec:validate :trials 50 :seed 42)))
  (getf (cl-spec:assess-evidence result (cl-spec/specs:evidence-policy 50))
        :assessment))
;; => :SATISFIED
```

A run fed only admitted `validate` inputs still passes, but its assessment is
`:insufficient` with a gap naming the `:refused` case. The assessment reads saved
facts only; it neither reruns the check nor claims the domain was covered.

## 6. What the state-observing self-contracts do not do

`cl-spec:registry-register-property`'s contract is a sequential-execution
contract. It does not claim atomicity under concurrency, and it does not claim
rollback from an arbitrary backend error.

Because its state comes from a fixture recipe, a past result replays onto it,
and a failing scenario keyword is saved as a version 2 counterexample artifact
and rechecked once with `:state-policy :fixture`:

```lisp
(let* ((result (cl-spec:check-function 'cl-spec:registry-register-property
                                       :trials 20 :seed 42))
       (artifact (cl-spec:make-counterexample-artifact result)))  ; failures only
  (cl-spec:recheck-counterexample artifact :state-policy :fixture))
```

Against the shipped registry this contract passes, so `make-counterexample-artifact`
refuses the passed result with `invalid-counterexample-artifact`; the snippet
needs a faulty registry, as described next.

The recipe generator keeps the exact scenario on failure. The two malformed
arguments share the `:refused` case and have distinct recipes.
`tests/self-specs/registry-test.lisp` shows the whole path by binding
`cl-spec/specs:*registry-constructor*` to a faulty
registry subclass: the saved recipe reports `:same-failure` under the fault and
`:passed` without it. Case-carrying contracts refuse runtime instrumentation. Do
not work around these limits to run a self-specification.

## 7. Check your own registry implementation

The registry is a protocol (§8): fifteen `REGISTRY-*` generic functions. The
bundle's registry contracts and laws build every registry they check with
`*registry-constructor*`, so the same checks run against another implementation:

```lisp
(asdf:load-system "cl-spec/check-it")
(asdf:load-system "cl-spec/specs")
(multiple-value-bind (conforming records)
    (cl-spec/specs:check-registry-implementation #'make-my-registry)
  (values conforming
          (remove-if (lambda (record) (eq :satisfied (getf record :assessment)))
                     records)))
```

The constructor returns a fresh, empty registry. It is refused with a
`type-error` before any check unless `registry-implementation-p` finds a primary
method for every protocol function (dispatching on the registry with NIL for the
other arguments). The checks run in a private registry, once per seed, and a run
counts only when it passed with `:satisfied` evidence under `evidence-policy`.
`registry-conformance-names` lists what runs. The core's validating `:around`
methods apply to every implementation, so malformed index arguments are refused
before your primary method is called.

`tests/registry-conformance-test.lisp` runs the suite against an independent
alist registry, which conforms, and against a variant that keeps stale index
entries on re-registration, which fails exactly the registration contract and
the two re-registration laws. The suite checks sequential behaviour only; it does
not test concurrency or recovery from an error inside your methods.

The registry contract tests in
[`tests/self-specs/registry-test.lisp`](../../tests/self-specs/registry-test.lisp)
share the recipe builders and frame observer in
[`specs/fixtures/registry.lisp`](../../specs/fixtures/registry.lisp).

### Inspect and check property registration requirements

With a standard hash-table registry for the bundle, `register-specifications`
also installs the law set for property registration. Its two obligations bind
the expected registration outcomes to the Function Spec and preservation of
unrelated indexes to the existing replacement property. The evidence policy
requires completion of the requested trials, at least two checked trials per
run, and at least one checked trial in each declared contract case.

```lisp
(let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
      (target 'cl-spec:registry-register-property))
  (cl-spec/specs:register-specifications)
  (let ((report (cl-spec:check-requirements target :seeds '(42) :trials 50)))
    (values (getf report :verdict) (getf report :obligations))))
```

`requirements-data` inspects the bindings before a run. Pass the report's
`:evidence` to `assess-requirements` to judge the saved evidence against the
current declarations. The Rove test runs all four fixture recipes in order and
checks both the requirement verdict and the suite status.

The fixture frame observes property definitions by identity and individual
memberships under the scenarios' target and tag keys in both indexes. Successful
writes may change the subject and its submitted or replaced memberships.
Refused writes allow no observed key to change. `:state-post` still checks the
exact outcome of each write. Use `check-fixture` to check the frame for one
recipe. `check-call` with raw arguments checks the case and `:state-post` outside
the fixture observer's scope. A passed frame in a raw call reflects that empty
observer scope.

## 8. Finite corpus, public domain and unverified scope

The `validate`, `validp` and `explain-data` contracts accept resolved spec
names or objects and arbitrary values. A compiled validator selects the case.
For `validate`, `:conforming` requires the original value and `:refused`
requires `spec-violation`. For `validp` and `explain-data`, `:checked` covers
both validity verdicts. All three contracts require `validation-depth-exceeded`
when validation would exceed its reference limit, `invalid-spec-form` when it
reenters a reference at the same value and path, and `unknown-spec` when it
reaches a missing definition. A short-circuiting branch can complete normally
before validation follows a problematic reference.

The shared generator draws DSL forms and values, admitted and refused pairs
from `*validate-corpus*`, and three reference-error inputs. The fixture uses a
private registry and binds the reference limit to four. Its inputs exercise a
five-link chain, a nonproductive cycle, and a missing reference. The direct boundary tests check
caller-defined recursive specs with budgets of zero and eight. The explicit
`*scripted-validate-inputs*` sequence exercises every declared case under the
bundle's evidence policy. The registry write contract **declares** its input
domain as exactly the finite scenario set `registration-scenario-arguments` builds,
through `registration-scenario-targets-p` and `registration-scenario-tags-p` in
its `:args`: its state-post names those scenarios' fixed target and tag symbols,
so a valid index list outside the scenarios is outside the contract, not a
counterexample to it. When a check passes, it says the sampled inputs passed; it
does not say the whole domain was verified. The small-domain oracle in
`tests/self-api-contracts-test.lisp` states verdicts by hand from `integerp`,
`stringp`, `eql` and `member` so that `validp` and `validate` are not their own
authority.

### Optional mutation checks

Load `cl-spec/specs/mutation` explicitly to check the optional
[mutation evaluator](mutation.md). Registration creates a comparison contract
and a law that varies the expected clause while keeping the candidate fixed.
The evaluation target lives in its own registry.

```lisp
(asdf:load-system "cl-spec/check-it")
(asdf:load-system "cl-spec/specs/mutation")
(let* ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
       (law (cl-spec/specs/mutation:register-mutation-specifications)))
  (list (cl-spec:property-result-status
         (cl-spec:check-function 'cl-spec/mutation:check-mutations :seed 42 :trials 10))
        (cl-spec:property-result-status (cl-spec:run-property law :seed 42))))
```

## 9. Fault detection and repair comparison

`eval/run-detection.sh` applies one limited fault at a time to a throwaway
source snapshot, runs the fixed self-specification and an evaluator-owned
acceptance check in fresh processes, and requires the correct baseline to pass
and the faulty copy to report the task's declared status, reason and phase and
to fail acceptance. A missing or mismatched record, an unhandled error or a
timeout is a harness failure, not a detection. It never modifies the checkout
and never uses git to restore anything. The three tasks, their allowed paths,
the fixed-file hashes and the fresh-process procedure are documented in
`eval/README.md`; `eval/check-integrity.sh` requires every delivered file outside
the task's allowed paths to be present and unchanged, and
`eval/run-acceptance.sh` judges a candidate work copy.

The comparison between an agent that may use the fixed self-specifications
(condition B) and one that may not (condition A) is **prepared but not run**.
No model was invoked, so no efficiency or quality improvement is reported. The
record shape in `eval/record-template.json` records unmeasured values as
`null`, never `0`, and marks `comparison_status` `not-run` until both conditions
have actually been executed. Condition A retains the conventional registry
and state-observation suites. It excludes the API documentation generator and
tests that rely on the bundle, as described in [the evaluation guide](../../eval/README.md).

## 10. Spec → API → property → test → eval task

| Self-specification | Public API | Related property | Test | Eval task |
|---|---|---|---|---|
| Validation verdicts and reference errors | `validate`, `validp`, `explain-data` | `validate-cases-classify-admitted-and-refused`, `validation-preserves-values-or-explains-refusal` | `self-specs-test`, `self-api-contracts-test` | — |
| `:capture`/`:state-post` registration contract | `registry-register-property` | `registration-replacement-preserves-unrelated-indexes` | `self-specs-test`, `self-specs/registry-test` | `registry-stale-index` |
| Function Spec projection | `function-spec-data` | `function-spec-projection-retains-declared-state` | `self-specs-test`, `self-api-contracts-test` | `function-spec-capture-drop` |
| Result projection | `result-data` | `result-projection-retains-state-evidence` | `self-specs-test`, `self-api-contracts-test` | `result-state-evidence-drop` |
| One-shot concrete invocation | `check-call` | `one-shot-check-reuses-the-single-trial-classifier`, `one-shot-check-observes-a-named-case-and-state-once` | `check-call-test`, `self-specs-test`, `self-api-contracts-test` | — |
| Fixed case examples | `check-function-with-examples` | `validate-cases-classify-admitted-and-refused` | `function-examples-test`, `self-api-contracts-test` | — |
| Generated suite rows and fixed examples | `check-contracts`, `judge-contract-result` | `suite-preserves-kind-seed-and-result`, `suite-examples-do-not-supply-generated-evidence` | `self-specs-test`, `self-api-contracts-test` | — |
| Deadline checkpoints and timed cleanup | `check-deadline`, `with-deadline-checkpoint`, `result-data` | `checkpoint-preserves-values-and-nonlocal-exits`, `checkpoint-delivers-expired-clock-and-observes-cleanup` | `self-specs-test`, `self-api-contracts-test`, `time-limits-test` | — |
| Ordered custom shrinking | `check-function`, `property-result-shrink-report` | `custom-shrink-search-honors-identity-and-budget` | `self-specs-test`, `self-api-contracts-test`, `custom-shrinker-test` | — |
| State frame violations | `register-hash-table-state-observer`, `check-call`, `call-check-data` | `state-frames-report-only-forbidden-changes` | `self-specs-test`, `self-api-contracts-test`, `state-frame-test` | — |
| Coverage of ordinary generated trials | `coverage-data`, `result-data`, `evidence-summary` | `generated-coverage-counts-only-ordinary-trials` | `self-specs-test`, `self-api-contracts-test`, `coverage-run-test` | — |
| Integer argument coverage | `coverage-schema`, `coverage-data` | `integer-coverage-distinguishes-boundary-and-sign` | `self-api-contracts-test`, `integer-coverage-test` | — |
| Law requirement resolution and saved evidence | `requirements-data`, `check-requirements`, `assess-requirements` | `requirement-check-distinguishes-missing-specification-and-violation`, `requirement-evidence-follows-policy-and-law-revision` | `self-specs-test`, `self-api-contracts-test` | — |

The suite properties register a contract and property under the same name and
check their generated rows in seed order. A separate case test reaches an
otherwise unobserved branch through a fixed example and still requires the
generated row to report insufficient evidence.

The requirement properties use one scoped obligation. They distinguish a
missing property from a failing property, then compare saved evidence against
a stricter policy and a new law revision. A call count verifies that assessing
saved evidence leaves the target uncalled.

The deadline properties exercise return values and outward transfers. On
threaded SBCL, the fixture makes the current clock due immediately before a
checkpoint. It checks the reported run, trial or cleanup limit against the
observed setup, target and cleanup sequence. The shrink property compares a
scripted search with hand-written expectations for candidate counts, target
calls and retained inputs under four budgets.

The frame property compares an allowed write with forbidden insertions,
replacements and removals. Its expected records distinguish an absent entry
from one holding `nil`, even after the live table changes again. The coverage
property checks a failing ordinary input with an optional key present and a
retained shrink with that key absent. Every measured stage reports one hit
for the present bucket and zero for the absent bucket, in all three projections.

What is not covered by the bundle today: every keyword-option combination, custom
backend implementations, registry concurrency and recovery from an error inside
registry methods, a malformed `defspec` form itself, other native and custom
shrink search paths, and the `describe-*` printers. A custom registry implementation's
sequential behaviour is covered by `check-registry-implementation`
([section 7](#7-check-your-own-registry-implementation)).

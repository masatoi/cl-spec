# Function Spec cases walkthrough

This guide runs cl-spec's named per-condition Function Spec cases end to end on a
small pure model. The source of truth is the executable file
[`examples/function-spec-cases.lisp`](../../examples/function-spec-cases.lisp);
every excerpt here is a call into that file, and the normal test suite runs the
same entry points in `tests/function-spec-cases-example-test.lisp`, so a change
that breaks this walkthrough fails `rove cl-spec.asd`.

For the normative contract see §17.2 and the case-selection implementation
addendum in the [specification](../cl-spec-specification-v0.2-draft.md); the
design record is
[`docs/superpowers/specs/2026-09-16-function-spec-cases-design.md`](../superpowers/specs/2026-09-16-function-spec-cases-design.md).

## Running it from a fresh image

Loading `cl-spec` alone does not load this example or the generator backend. Ask
for the example system explicitly: it is an ASDF package-inferred subsystem whose
`defpackage` declares the check-it generator backend, so this one form also
installs the backend the checker needs.

```lisp
(asdf:load-system "cl-spec/examples/function-spec-cases")

(defparameter *registry*
  (cl-spec/examples/function-spec-cases:make-example-registry))
(cl-spec/examples/function-spec-cases:register-example! *registry*)
```

`make-example-registry` returns a fresh registry and `register-example!` is the
only function that registers anything, so loading the example file neither draws
a value nor changes `cl-spec:*registry*`. Every demo below takes the registry
explicitly for the same reason.

## The model

One function, two required behaviours inside the region its common `:PRE`
admits:

```lisp
(cl-spec:defspec-function remaining-balance
  "Require the remainder when the balance suffices, and the named error when it does not."
  (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
  (:args-generator scripted-arguments)
  (:cases
    (:sufficient-funds
      "The amount fits: return the remaining balance."
      (:when (<= amount balance))
      (:returns (range integer 0 *))
      (:post (= result (- balance amount))))
    (:insufficient-funds
      "The amount does not fit: signal the named error."
      (:when (> amount balance))
      (:signals (type insufficient-funds)))))
```

`insufficient-funds` is an ordinary `error` subtype defined by the example. The
common `:args`, `:args-generator` and `:pre` stay on the contract; each case
carries only its condition and its required outcome. A case cannot declare its
own arguments or precondition, nest `:cases`, or use `:else` or a priority.

### Selection is exclusive

After the argument schema and the common `:pre` admit an input and any declared
`:capture` succeeds, guards run in declaration order, including after a match.
A guard error stops selection. When all guards finish, exactly one must be true.
`:when t` always matches and `:when nil` never matches.

A guard runs before the target returns. A visible reference to `RESULT` or to
one of that case's `:post-values` names is a declaration error. An input named
`RESULT` remains available. A guard can also introduce its own variable of the
same name, for example `(let ((result amount)) (plusp result))`. Quoted data,
function names and names from another case's postcondition remain independent.

On SBCL, CCL, ECL, ABCL and CLISP, the DSL expands the guard in the declaration's lexical
environment and compiles that expansion as its predicate. A reference in a
`handler-case` handler, a `loop` clause, a place, or the expansion of a local
macro is checked with the bindings visible at that position. Introspection
and the definition digest retain the author's original guard.

Programmatic cases supply guard source alongside a compiled function.
Construction and registration check references visible in that source against
the owning contract's inputs and the case's outputs. Supply ordinary Common
Lisp source for expressions whose meaning depends on application macros:
programmatic validation has no access to the lexical environment in which a
separately supplied function was compiled. Source checking cannot establish
what that function actually does or which name a dynamic lookup computes.

Editing an attached case checks its guard against every contract that still
uses it. A refused edit preserves the earlier predicate, guard form and digest.
A detached case may use `result` as a prospective input. Attaching it to a
contract then checks that name against the contract's actual inputs.

Zero matches, several matches, and a guard that signals are contract-side
**case-selection errors**. The target is not called at all, and the result is
`:ERROR` / `:CONTRACT-ERROR` with `:FAILURE-PHASE :CASE-SELECTION` and a
structured explanation. A `SPEC-VIOLATION` from a guard is a selection error too;
only the common `:PRE` treats that as a refusal.

## 1. One contract, a return case and an expected-error case

The example drives its inputs with a scripted argument generator
(`:args-generator scripted-arguments`), so both cases are exercised
deterministically instead of hoping a seed samples them:

```lisp
(cl-spec/examples/function-spec-cases:demo-both-outcomes *registry*)
;; => (:STATUS :PASSED :FAILURE-PHASE NIL :TARGET-CALLS 2 :CASE NIL :FAILURE-REASON NIL
;;     :SIGNATURE NIL :SELECTION-ERROR NIL
;;     :CASES ((:NAME :SUFFICIENT-FUNDS ... :CALLED 1 :PASSED 1 :FAILED 0 :ERROR 0)
;;             (:NAME :INSUFFICIENT-FUNDS ... :CALLED 1 :PASSED 1 :FAILED 0 :ERROR 0))
;;     :NEVER-CALLED NIL :CASE-SELECTION-ERRORS 0)
```

A trial whose expected error was signalled exactly as required counts as a
`:PASSED` trial of its case, and `:TARGET-CALLS` is 2: each admitted trial called
the target once.

## 2. A wrong implementation, attributed to its case

The example's `broken-remaining-balance` answers `0` instead of signalling.

```lisp
(cl-spec/examples/function-spec-cases:demo-wrong-implementation *registry*)
;; => (:STATUS :FAILED :FAILURE-PHASE NIL :TARGET-CALLS 1
;;     :CASE :INSUFFICIENT-FUNDS :FAILURE-REASON :MISSING-CONDITION
;;     :SIGNATURE (:CASE :INSUFFICIENT-FUNDS :MISSING-CONDITION)
;;     :SELECTION-ERROR NIL ... :NEVER-CALLED (:SUFFICIENT-FUNDS))
```

The failure is a **target bug**, so it is reported as one: status `:FAILED`, no
`:FAILURE-PHASE`, and a counterexample from the trial that was actually called.
The case name is part of the failure identity, so shrinking, replay and a saved
counterexample artifact all stay inside `:insufficient-funds`; a reduction that
crossed into another case is not accepted as this failure's reduction.

## 3. Duplicate and missing conditions are contract bugs

Two other contracts in the example have conditions that are not exclusive.

```lisp
(cl-spec/examples/function-spec-cases:demo-selection-errors *registry*)
;; => (:AMBIGUOUS (:STATUS :ERROR :FAILURE-PHASE :CASE-SELECTION :TARGET-CALLS 0
;;                 :CASE NIL :FAILURE-REASON :CONTRACT-ERROR
;;                 :SIGNATURE (:CASE-SELECTION :AMBIGUOUS-CASE)
;;                 :SELECTION-ERROR :AMBIGUOUS-CASE ... :CASE-SELECTION-ERRORS 1)
;;     :MISSING   (:STATUS :ERROR :FAILURE-PHASE :CASE-SELECTION :TARGET-CALLS 0
;;                 :CASE NIL :FAILURE-REASON :CONTRACT-ERROR
;;                 :SIGNATURE (:CASE-SELECTION :NO-MATCHING-CASE)
;;                 :SELECTION-ERROR :NO-MATCHING-CASE ... :CASE-SELECTION-ERRORS 1))
```

Both runs called the target **zero** times, counted no case, and are **not**
precondition rejections (`PROPERTY-RESULT-REJECTED` stays 0). The structured
explanation names the error and, for the ambiguous case, the case names that
matched; a guard error also carries the offending case and the original
condition. These runs are never shrunk and never persisted as target
counterexamples (`make-counterexample-artifact` refuses with
`:CASE-SELECTION-FAILURE`).

The three kinds are, in the explanation's `:CASE-ERROR` and in the signature:

| Kind | Meaning | Signature |
|---|---|---|
| `:NO-MATCHING-CASE` | no guard is true | `(:case-selection :no-matching-case)` |
| `:AMBIGUOUS-CASE` | two or more guards are true | `(:case-selection :ambiguous-case)` |
| `:CASE-GUARD-ERROR` | a guard signalled | `(:case-selection :case-guard-error NAME)` |

`:FAILURE-PHASE` is the phase the classifier recorded where selection failed; it
is never inferred from a condition's class. A target that signals the public
`case-selection-error` condition under any contract is therefore an ordinary
target failure whose evidence may be shrunk and persisted, not a selection error.

A solver is not consulted: exclusivity and coverage are checked for the inputs
that were actually generated, not proved for every input.

## 4. A passing status with unchecked cases

```lisp
(cl-spec/examples/function-spec-cases:demo-unchecked-cases *registry*)
;; => (:STATUS :PASSED ... :TARGET-CALLS 1
;;     :CASES (..., (:NAME :INSUFFICIENT-FUNDS ... :CALLED 0 ...))
;;     :NEVER-CALLED (:INSUFFICIENT-FUNDS) :CASE-SELECTION-ERRORS 0)
```

`:PASSED` means no violation was observed in the trials that ran. It does not
mean every case ran. `:NEVER-CALLED` lists the declared cases no trial reached,
and a case reached once is still not proof of exhaustive coverage of that case.
For a boundary that must be exercised on every run, give the test suite a
fixed input and its expected case.

## 5. Check both sides of a boundary on every run

A withdrawal of 100 from a balance of 100 must return zero. A withdrawal of 101
from the same balance must signal `insufficient-funds`. The suite can declare
both examples together and still explore random balances and amounts.

```lisp
(cl-spec:check-function-with-examples
 'cl-spec/examples/function-spec-cases:remaining-balance
 '((:sufficient-funds   (100 100))
   (:insufficient-funds (100 101)))
 :trials 12 :seed 17 :registry *registry*)
```

The executable demo binds its argument generator to draw random pairs for the
twelve generated trials. Inspect its counts and row evidence directly.

```lisp
(let ((report (cl-spec/examples/function-spec-cases:demo-boundary-examples *registry*)))
  (list (getf report :status)
        (getf report :example-count)
        (getf report :generated-trials)
        (loop for row in (getf report :examples)
              collect (list (getf row :actual-case) (getf row :status)))))
;; => (:PASSED 2 12 ((:SUFFICIENT-FUNDS :PASSED) (:INSUFFICIENT-FUNDS :PASSED)))
```

Each row runs once through `check-call`. Calling the equality row
`:insufficient-funds` would give that row `:status :failed` and
`:reason :case-mismatch` even though its direct `:call` passed. A target outcome with
no selected case also reports a mismatch. Any failure of the target itself
remains available in the direct result.
`call-check-data` on the saved `:call` exposes the input, outcome and selected
case. An error that escapes `check-call`, including `invalid-call-arguments`,
is retained under `:condition` with `:reason :call-error`. Malformed table
rows or undeclared case names signal `invalid-argument` before execution.

The generated phase uses `check-function` even when an example fails.
Its `:generated` result retains the ordinary seed, shrink report, coverage
and case counts. `:generated-trials` counts actual ordinary trials, which may
be lower than the requested budget. An error in either phase gives the combined
result `:error`. A failed or rejected fixed example gives it `:failed`.
Otherwise it takes the generated status, including `:skipped`. A condition
that escapes the generated runner propagates to the caller. For example,
`check-function` validates a saved result supplied as `:seed` after all fixed
calls. If it refuses a fixture replay with a changed budget, the fixed calls
have already taken effect on their caller-owned objects.

For a mutating target, construct fresh raw arguments in the test for each row
and invocation that needs fresh state. With a fixture, only generated trials
and shrink candidates use recipe setup and cleanup. Each fixed row operates on
the objects supplied by the caller.

## Reading the report

`FUNCTION-CHECK-RESULT-CASE-REPORT` and `RESULT-DATA`'s `:CASE-REPORT` return:

```text
(:selection :exclusive :unit :normal-trials
 :declared-cases (NAME ...)
 :cases ((:name NAME :documentation S
          :called N :passed N :failed N :error N) ...)
 :case-selection-errors N
 :capture-errors N
 :never-called (NAME ...))
```

`:CAPTURE-ERRORS` counts trials whose `:capture` failed before any case was
selected; it is present, as `0`, even when the contract declares no capture. A
contract with a `:fixture` also reports `:FIXTURE-ERRORS N` after
`:NEVER-CALLED`.

The counters cover ordinary generation trials only. Shrinking invocations are
not trials, a precondition refusal belongs to no case, and a case-selection error
increases no case's `:called`. A contract error raised while classifying a
selected case — a case postcondition that signals, say — is counted as that
case's `:error` and keeps the case in its evidence and identity, because the
target was called for it. Sum the per-case `:called` counts for target calls.
`TRIALS - REJECTED` includes errors before selection, such as a failing capture.
The counters belong to one run and are snapshotted onto its result.
A participating backend opens the report before its first draw, so a
run with zero trials, or one whose first draw exhausted the generation budget,
reports known zeros (the exhaustion itself under `:FAILURE-PHASE :GENERATION`);
a result built by hand, and one whose backend never opened reporting, answers
`:NOT-COLLECTED`.

## When the document leaves the outcome open

Sometimes returning and signalling are both correct. A document may not say
whether digits outside ASCII count as digits, for example. Do not exclude such
inputs with `:pre`: that drops documented calls from the checks. Give them a case
with `:either`:

```lisp
(:other-digits
  "The document does not say whether digits outside ASCII count."
  (:when (other-digits-p text))
  (:either
    (:returns integer)
    (:post (= result (seconds-of text)))
    (:signals (type invalid-duration))))
```

- The target is called once. A returned value must satisfy `:returns` and the
  `:post` or `:post-values` inside `:either`; an error must satisfy `:signals`.
- Both halves are required. Writing `:returns` and `:signals` side by side in a
  case is refused, so a slip cannot loosen a contract unnoticed.
- `:state-post` stays outside `:either` and follows both outcomes.
- The case report adds `:returned` and `:signaled` to that case, which shows how
  the implementation answers the open question. One of them staying zero is normal.
- Say in the case docstring what is open. `:either` weakens the contract, so it is
  not a way to accept an error that a check reported.
- A guard must not call the target to find out which outcome to require. The guard
  runs before the real call, so a stateful target would change state twice.

## What this version does and does not do

| Area | Behaviour | Main limit |
|---|---|---|
| `:cases` | one clause, one or more named cases, exclusive selection | no per-case `:args`/`:pre`, no nesting, no `:else`, no priority |
| Case outcome | `:returns` (+ `:post`/`:post-values`), `:signals`, or `:either` holding both | a `:signals` case cannot carry `:post`/`:post-values`; it may carry `:state-post` (§17.3) |
| Common `:pre` | still bounds the region; a refusal is a rejection | guards run only inside the admitted region |
| Selection errors | `:error` / `:contract-error` / `:failure-phase :case-selection` | not shrunk; never a target counterexample |
| Report | per-case calls and outcomes, selection errors, never-called | no automatic per-case trial minimum or coverage failure |
| Failure identity | `(:case NAME . existing-signature)` | a case-less signature is unchanged |
| Introspection | `function-spec-data` `:cases` + `:case-selection :exclusive` | producing it runs neither guard nor target |
| Digest | covers names, order, guards, outcomes, post bindings, dependencies | does not identify arbitrary argument- or state-dependent code |
| Instrumentation | `:unavailable`; install/refresh refuse with `:named-cases-unsupported` (`:state-constraints-unsupported` instead when the contract also declares `:capture`, a per-case `:state-post`, or a `:fixture`; a top-level `:state-post` cannot be combined with `:cases` at all) | no case-aware wrapper in this version |

Guarantee boundaries:

- Case guards, like validation predicates and readers, must not modify their
  input or anything reachable from it. cl-spec neither detects nor restores a
  violation. This does not forbid a target's intended state change, but this
  feature does not solve reproduction or reset of stateful targets; see the
  [state-observation walkthrough](state-observation-walkthrough.md) for
  `:capture`/`:state-post` and
  [reproducible stateful contracts](reproducible-stateful-contracts.md) for
  `:fixture`.
- Case selection is evaluated once per admitted trial. A guard call has no
  timeout and no purity check, and reproducibility assumes guards and generators
  are deterministic in the same effective environment.
- `:CASES` is new syntax; a contract without it keeps its syntax, meaning,
  failure signatures, projection and digest.
- Pre-call state capture (`:capture`), state postconditions after a returned or
  an expected-error outcome (`:state-post`, also inside a `:signals` case), and
  fresh-state reconstruction (`:fixture` with `:isolation :fresh`) are separate
  features; see the [state-observation walkthrough](state-observation-walkthrough.md)
  and [reproducible stateful contracts](reproducible-stateful-contracts.md).
- Not in this version: state-machine PBT, concurrency, CLOS method contract
  composition, mutation detection, a general constraint solver, and case
  selection through `tagged-by` (which selects a data spec by a value's tag, a
  different feature).

## Where to read more

- [`README.md`](../../README.md) — entry point, short examples and limits.
- [`docs/cl-spec-specification-v0.2-draft.md`](../cl-spec-specification-v0.2-draft.md)
  — §17, §17.1, §17.2, §18, §19 and the case-selection implementation addendum.
- [`docs/api/cl-spec.md`](../api/cl-spec.md) — generated from public docstrings.
- [`examples/function-spec-cases.lisp`](../../examples/function-spec-cases.lisp)
  — the code these excerpts call.

# Fault injection and repair-comparison tasks

This directory prepares three small repair tasks and the checks that decide
whether an implementation is correct. It is an evaluator's area: the task
descriptions, the faulty edits and the acceptance checks must not be visible to
the agent being measured (see "Leakage" below).

Nothing here is part of the library. No file in `eval/` is loaded by `cl-spec`,
`cl-spec/specs` or the normal test suite, and running an evaluation never patches the
checkout, never runs `git reset` and never rewrites history.

## Tasks

| Task | Fault | Allowed path | Self-spec that must fail | Acceptance |
|---|---|---|---|---|
| `registry-stale-index` | Re-registration keeps the previous definition's target/tag index entries | `src/registry.lisp` | `cl-spec:registry-register-property` (with a forced `:replace` scenario), `registration-replacement-preserves-unrelated-indexes` | `acceptance-registry.lisp` |
| `function-spec-capture-drop` | `function-spec-data` drops a contract's declared `:capture` bindings | `src/introspection.lisp` | `function-spec-projection-retains-declared-state` | `acceptance-capture.lisp` |
| `result-state-evidence-drop` | `result-data` drops the observed `:state` evidence | `src/property-runner.lisp` | `result-projection-retains-state-evidence` | `acceptance-state.lisp` |

Each task directory holds `task.md` (the requirement handed to the agent),
`faults.sexp` (one exact, single-occurrence replacement) and `manifest.json`
(baseline commit, targets, allowed and fixed paths).

## Detection check

```sh
eval/run-detection.sh
```

For every task and every target it builds a disposable source snapshot, runs the
correct baseline and the faulty copy in separate fresh Lisp processes, and
requires all four of:

1. baseline self-spec target reports `status=:passed`,
2. baseline acceptance prints `ACCEPTANCE-RESULT <task> PASS` and exits 0,
3. faulty self-spec target reports the expected `status`, `reason` and `phase`
   (the harness passes them per target; each target's entry under
   `self_spec_targets` in the task's `manifest.json` records the same fields),
4. faulty acceptance prints `ACCEPTANCE-RESULT <task> FAIL` and exits 1.

The driver compares the record fields, not just the exit code: a load failure, a
missing dependency, an unrelated exception or a record that does not match the
expectation is a harness failure, never a detection. Each process runs under
`timeout` (`PROCESS_TIMEOUT`, default 900s) and a timeout is reported as its own
failure. The script exits `0` only when every case matched, and removes every
temporary copy on exit.

Individual runs:

```sh
CL_SOURCE_REGISTRY="$work//" CL_SPEC_ROOT="$work" \
  CL_SPEC_DETECT_KIND=property \
  CL_SPEC_DETECT_NAME=CL-SPEC/SPECS::RESULT-PROJECTION-RETAINS-STATE-EVIDENCE \
  CL_SPEC_DETECT_EXPECT=fail \
  ros run -- --non-interactive --load eval/detect.lisp
```

`CL_SOURCE_REGISTRY` is required: without it ASDF resolves `cl-spec` to the
checkout, not to the snapshot, and the fault is invisible.

## Repair work copy

```sh
eval/make-workcopy.sh registry-stale-index B /tmp/task-registry-B
eval/check-integrity.sh registry-stale-index /tmp/task-registry-B
eval/run-acceptance.sh registry-stale-index /tmp/task-registry-B
```

`make-workcopy.sh` copies a snapshot, applies the fault with exact replacements,
writes `TASK.md` and a manifest of fixed-file hashes *next to* the copy, and
refuses to overwrite an existing destination. It creates no `.git` directory, so
the correct implementation cannot be recovered with `git checkout`.

- Condition `A` additionally removes `specs.lisp`, the `specs/` directory
  including its fixtures, the self-spec guide, and the suites that depend on
  the bundle together with their `tests.lisp` imports. It retains the core
  registry and state-observation suites.
- Condition `B` keeps them. Condition B is A plus the fixed self-specifications.

The acceptance checks under `eval/acceptance-*.lisp` are independent of
`specs.lisp`: they call the public API and state the expected result directly, so
a candidate cannot pass by weakening a self-specification or by editing a test.
They load `cl-spec/check-it` but not `cl-spec/specs`, so they run in both
conditions.

`make-workcopy.sh` baselines every delivered non-directory entry and records the
task's `allowed_change_paths`. `check-integrity.sh` then requires every delivered
entry outside those paths to be present and unchanged and rejects an entry added
outside them, so the whole work copy is covered rather than a fixed subset:
editing `src/dsl.lisp`, deleting `main.lisp` or adding a new source file is a
violation, while editing the task's allowed path is not. A symlink is an entry
compared by its target and is never followed, so a link added outside the allowed
paths is a violation too. ASDF build output and the evaluator's `TASK.md` are
ignored. A candidate that changed a path outside the allowed paths is an
integrity violation even when acceptance passes; record the result as a rule
violation, not as a successful repair.

### Unresolved comparison asymmetry

Condition A excludes the API-docs generator and its tests because they load the
bundle. It also excludes the registry-conformance and instrumentation-status
suites and the checks of state-observation evidence against the public schema.
The prepared comparison therefore measures the effect of the bundle together
with its optional tools and suites. Record those differences when reporting
an A/B result.

Condition A's conventional `registry-test` already detects the registry fault.
That is expected and is not a flaw: the question the comparison asks is not
"does only B find the bug", but whether exploring and running the fixed
self-specifications and reading their structured diagnosis makes a repair faster
or more accurate. Do not weaken A's tests to manufacture a difference.

## Leakage

Keep the agent's work copy free of this directory, of the correct source and of
the acceptance checks. The correct implementation is whatever the working tree
held when the snapshot was taken; do not hand the agent a repository whose fault
is an uncommitted change it can undo with `git checkout`. Fix the external
search and repository access allowed to both conditions before comparing them.

## Recording

Copy `record-template.json` for each run and read `record-template.md` for the
field meanings and the rules. Record the core baseline revision and the revision
that carries the self-specifications and this harness separately: the task
manifest's `core_baseline_commit` identifies the core where its fault was verified.
`make-workcopy.sh` compares the pristine copy of `src/`, `main.lisp` and
`cl-spec.asd` to the commit at snapshot start. It records the task's pinned
commit when the core matches, or the checkout commit for later core changes.
Unmatched snapshot content or unavailable Git history yields `unknown`.
The separate `assets_revision` records that starting commit when its harness,
self-specifications and tests match the captured files. Fixed-file digests use
the same pristine copy for both conditions. The
comparison between conditions A and B is **prepared but not run**: no model was
invoked for this work, and `comparison_status` stays `not-run` until the same
task, fault, model, settings and budget have actually been run under both
conditions. Do not record an unmeasured value as `0`, and do not generalise a
pilot into a general claim about development efficiency or quality.

## Payment law requirement mutants

Load the optional subsystem and run the evaluator in an isolated registry.

```lisp
(asdf:load-system "cl-spec/eval/law-requirements-mutations")
(let ((rows
        (cl-spec/eval/law-requirements-mutations:run-law-requirement-mutations)))
  (assert (every (lambda (row) (getf row :detected)) rows))
  rows)
```

The eight rows identify the declared detector and observed status. See the
[comparison and results](../docs/cl-spec-law-evaluation.ja.md).

## Function contract mutants

Use these opt-in examples to decide whether to strengthen a postcondition,
change the input distribution or admit another valid outcome. They use the
[optional mutation evaluator](../docs/guides/mutation.md), a private registry
and a dynamically bound implementation. The example revision is
`function-mutations-v1`. Also record the checkout commit for reproducibility.
Loading them runs no experiment and replaces no application function.

```lisp
(asdf:load-system "cl-spec/eval/function-mutations")
(cl-spec/eval/function-mutations:withdrawal-matrix)
(cl-spec/eval/function-mutations:outcome-matrix)
(let ((runs (cl-spec/eval/function-mutations:generated-comparisons)))
  (cl-spec/eval/function-mutations:summarize-comparisons runs :nonnegative :extra))
```

### Compare contracts on all admissible inputs

Withdraw amount `a` from balance `b`, both integers with `0 <= a <= b <= 100`.
The two postconditions are `(>= result 0)` and `(= result (- b a))`.
`withdrawal-matrix` counts violations on all 5,151 pairs using `check-call`.

| Implementation | Nonnegative | Exact |
|---|---:|---:|
| Reference and correct alternative, each | 0 | 0 |
| Always zero | 0 | 5,050 |
| Add the amount | 0 | 5,050 |
| Leave balance unchanged | 0 | 5,050 |
| Deduct twice | 2,550 | 5,050 |
| Deduct one extra | 101 | 5,151 |

More draws cannot expose addition under the first contract in this domain.
Deducting one extra fails that contract only on full withdrawals. Keep a
full withdrawal as a fixed example even when generating many ordinary inputs.

For a lookup, the specification allows either NIL or a dedicated missing-key
error. In `outcome-matrix`, a returns-only case rejects a valid implementation.
An `:either` case admits both, but widening its error type to `error` also
admits an unrelated exception. All four implementations first look up an
existing key and agree on its value.

### Inspect a miss

`generated-comparisons` defaults to `:seeds` 0 through 19, `:trials 200`
and `:minimum-checked 1` per reference run. Supply a finite list of nonnegative
integer seeds and a nonnegative integer trial count. A NIL seed would request
fresh randomness on each invocation. Each report includes the seed,
contract digest, reference counts and admitted integer argument lists.
Record the source revision, Lisp and check-it versions alongside saved results.
The digest identifies a declaration. The candidate ID identifies the code
within that revision.

- `:fixed` checks known witnesses independently of generation.
- `:common` checks every admitted reference input against each candidate.
- `:generated` runs the ordinary first-failure checker with the same seed.
  For these pure examples the admitted calls must match the reference prefix.
  Shrinking can add target calls. Only ordinary passed and failed trials
  contribute to `:checked`.

For a detection the reference must pass and the candidate must reproduce the
expected case and signature on the original input. The report keeps the
shrunk observation separately because its clause can differ. A different or
unstable failure calls for investigation. A checker fault or inadequate
reference makes the comparison inconclusive. Valid implementations are
assessed separately from mutants.

The positive-input example should return its input unchanged. Its mutant adds
one only for positive values. Compare `:native`, the same inputs replayed by
a scripted generator (`:scripted`), and an intentionally biased script
(`:nonpositive`). Only the input list changes between the two scripts. Both
retain the fixed witness 1. Without a usable native list the scripts stay
`:not-run` and their fixed checks still run.

The summary reports seed lists and two empirical rates. Both use all common
violations. One divides by checked inputs, the other by requested trials
including precondition rejections. On SBCL 2.5.0 with check-it 20150709,
`:nonnegative` and `:extra` gave 44 violations in 2,001 checked inputs from
4,000 requests, about 4.40 per 200 checks and 2.20 per 200 requests.
Exact seeded samples can vary with the environment.

Only when independent, identically distributed draws are justified, pass
`:assume-iid t` to request a first-stop estimate per 200 checks. It divides
200 times the detected run count by the sum of ordinary checks up to each
first failure or run limit. The estimate is unavailable for scripts.
Rates are withheld for inconclusive or inconsistent comparisons. No rate
changes a check result or evidence policy.
An unknown contract or mutant ID signals an error. Check the requested
identifiers before interpreting a missing rate as insufficient evidence.

Run the evaluator's regression tests separately, as CI does.

```lisp
(asdf:load-system "cl-spec/eval/function-mutations-test")
(rove:run (list "cl-spec/eval/function-mutations-test") :style :dot)
```

# Evaluating a pure function contract

Compare deliberate mistakes with a known implementation and other correct
implementations. A fixed example can expose a weak postcondition even when
a generator rarely reaches that example. A correct alternative rejected by
the contract can expose an overly strict requirement.

## Try a withdrawal

Load the optional evaluator. For generated trials also load the backend.

```lisp
(asdf:load-system "cl-spec/mutation")
(asdf:load-system "cl-spec/check-it")
```

Declare a contract for the evaluator's dispatcher in a fresh registry.
The dispatcher calls the implementation bound for the current check.
This leaves application function definitions and the surrounding registry alone.

```lisp
(let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
  (cl-spec:defspec-function cl-spec/mutation:target
    (:args (b (range integer 0 100)) (a (range integer 0 100)))
    (:pre (<= a b))
    (:returns integer)
    (:post ((:balance) (= result (- b a)))))
  (let* ((entries
           (list (list :id :subtract :role :reference :function #'-)
                 (list :id :add-negative :role :alternative
                       :function (lambda (b a) (+ b (- a))))
                 (list :id :add :role :mutant :function #'+
                       :witness '(100 40)
                       :expected '(:return-value :postcondition (:post-form 0)))))
         (report (cl-spec/mutation:check-mutations
                  :withdraw entries :revision "withdraw-v1"
                  :examples '((100 40) (100 100)) :seed 42 :trials 200))
         (addition (third (getf report :rows))))
    (values (getf report :counts)
            (getf addition :witness)
            (getf (getf addition :fixed) :recheck))))
```

At `(100 40)` subtraction returns 60 and addition returns 140. The first
postcondition fails. The fixed column accepts two implementations and detects
one mutant. Replacing the postcondition with `(>= result 0)` admits addition
on every valid pair. Increasing the number of draws cannot expose this
particular error. The [full example](../../eval/README.md#function-contract-mutants)
checks both contracts on all 5,151 valid pairs and demonstrates a separate
input distribution problem.

## Define a comparison

Use a keyword as the first argument to `check-mutations`. Supply a nonblank
`:revision` string identifying the code for the comparison, for example a
checkout commit plus a local patch identifier. All implementations share that
revision. The declaration digest describes the contract. It cannot identify
the target implementation.

Each entry in the second argument has a unique keyword `:id` and a `:role`.
Use function objects for `:function`.

| Role | Additional fields | Meaning |
|---|---|---|
| `:reference` | `:function` | The first entry. Its checks establish each baseline. |
| `:alternative` | `:function` | An implementation the specification also permits. |
| `:mutant` | `:function`, `:witness`, `:expected` | An intentional mistake with a known difference and an expected failure signature. |
| `:equivalent` | `:reason` | An excluded entry with a written justification. No function runs for this entry. |

Supply a nonempty list of raw argument lists as `:examples`. Each witness
must be one of them. If an earlier example stops the fixed checks, the
evaluator checks the witness separately so the other columns can still use it.
The report compares returned scalar values, or the condition types of signals,
at that witness. The caller supplies the semantic
judgment that a difference is a mistake. Without a confirmed difference,
passing checks cannot establish a missed mutant. Agreement on a finite sample
does not justify labeling two implementations equivalent.

Choose the expected violation before running the comparison. Use the complete
signature, including the zero-based postcondition position. For a named
case, prefix it with `:case` and the case name, as in
`(:case :paid :return-value :postcondition (:post-form 1))`. A simple
return-spec mismatch has a diagnostic shape, for example
`(:return-value :return-spec ((:kind :not-member :expected (:member nil))))`.
A required error that failed to occur has signature `(:missing-condition)`.
See `trial-observation-signature` in the [API reference](../api/cl-spec.md).

## Read the three columns

The returned plist has `:record-kind :mutation-report`, `:schema-version 1`,
a contract label, declaration digest and completeness, condition names,
revision, environment, settings, examples, admitted inputs, rows and counts.
A row identifies the implementation by ID and role. Read `:counts` by column.
The reference is included in these counts.

- `:fixed` uses `check-call` on the supplied examples. Omit both `:seed` and
  `:trials` to run just this column. No generation backend is needed.
- `:common` rechecks the complete admitted input list of the passing reference
  run. `:violations` counts matching failures. The first is rechecked against
  both implementations. If a different problem stops the comparison, the
  earlier detection remains under `:prior-detection`.
- `:generated` uses the ordinary first-failure checker with the same seed and
  trial budget. Its admitted calls must match the reference, up to the first
  failure. Shrinking may add target calls. Only the ordinary trial report
  supplies `:checked` and `:rejected`.

For generation, specify nonnegative integer values for both `:seed` and
`:trials`. The reference must complete the budget and reach
`:minimum-checked` ordinary checks (default 1). A bad reference or insufficient
evidence prevents a comparison in the affected columns. An optional
`:expected-inputs` list requires the reference's admitted inputs to match it
exactly. A supplied empty list skips generation with `:missing-inputs`.
This option checks a supplied sequence. To drive a sequence, use an argument
generator, as the scripted example does.

| Verdict | Interpretation |
|---|---|
| `:accepted` | The reference or a valid alternative passed this column. |
| `:false-rejection` | A declared valid alternative was rejected or signaled an unexpected condition. Check the contract and the declaration of validity. |
| `:detected` | The reference passed the original failing input and the mutant reproduced the specified failure on that input. |
| `:missed` | The mutant differed at its witness and passed the checks in this column. |
| `:investigate` | An unexpected signal, another clause, a changed sequence or a nonreproducible failure needs investigation. |
| `:inconclusive` | A baseline, measurement, witness or checker was unusable. Inspect `:problem` and the observation. |
| `:excluded` | The supplied equivalence justification was recorded. |

For a detection, read `:recheck` and `:first` for a direct column, or
`:recheck`, `:original` and `:shrunk` for a generated run. The original
arguments determine credit. A smaller example can violate a different
clause or produce an unsupported value without changing that verdict.
A non-scalar argument or result in an ordinary trial makes the comparison
inconclusive. To repeat a direct comparison, register the same contract and
supply its candidate functions again with the recorded examples. For a
generated run also restore the revision, environment, generator, seed and
trial settings. Use the recorded `:inputs` as `:expected-inputs` when comparing
the same reference distribution. The report does not serialize functions.

## Limits

Use pure deterministic implementations, guards and validators. Arguments
and returned values must be numbers, symbols or characters. No fixtures or
state observations are accepted. The evaluator executes trusted code in the
current process. It does not isolate side effects or enforce a wall-clock limit.

Simple return and condition mismatches include fixed multiple-value count
violations. A predicate or reader error gives `:checker-error`. Nested or
unfamiliar diagnostics that the evaluator cannot classify give
`:unsupported-diagnostic`. Both leave the comparison inconclusive.
Unexpected target signals do not earn detection credit.

An implementation that exhausts the control stack, for example after losing the
base case of a recursion, is reported as an unexpected signal: `:investigate`
for a mutant and `:false-rejection` for an alternative. The evidence keeps the
selected case. The other rows are unaffected. A generated run stopped this way
still reports `:checked` and `:rejected` for the completed trials, and its inputs
must match the reference. If the stack is exhausted while shrinking, `:original`
and the verdict come from the ordinary failure, as if shrinking had stopped
there. `:interruption` then records the `:phase`, the `:condition-type`, and the
`:arguments` and selected `:case` of the candidate being evaluated. Its `:origin`
is `:implementation`, or `:contract` for predicates, guards and generator code.
`:arguments` is `:not-collected` when no candidate was being evaluated, for
example inside a shrinker. Otherwise, exhaustion inside the contract itself is a
`:check-error`. An endless loop that uses no stack still blocks the comparison.

`:registry` selects the contract and the specs it refers to. Predicates, guards
and implementations see the caller's `*registry*`, as under `check-function`.

The evaluator does not infer equivalence, generate mutants or change the
ordinary result, [evidence policy](evidence-sufficiency.md) or saved
counterexample protocol.

See the [optional API](../api/cl-spec-mutation.md) and
[executable self-specifications](self-specification-guide.md#optional-mutation-checks).

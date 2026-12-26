# Input coverage

Coverage records what was tried, independently of whether execution passed.
It is opt-in and does not change `:passed` or evidence policy version 1.

```lisp
(ql:quickload :cl-spec/check-it)
(cl-spec:defproperty record-roundtrip
    ((payload (plist (:required (:n (range integer 1 3)))
                     (:optional (:memo integer)))))
  (:trials (:normal 7))
  (listp payload))

(cl-spec:coverage-schema (cl-spec:find-property 'record-roundtrip))
(let ((result (cl-spec:run-property 'record-roundtrip :seed 7
                :options '(:coverage (:mode :exercise)))))
  (cl-spec:coverage-data result))
```

Use `(:mode :observe)` to retain the ordinary generator's seeded input stream.
Use `(:mode :exercise)` to attempt supported buckets once in schema order, then
resume ordinary generation. This is a bounded plan, not a combinatorial solver.
Each attempt targets one argument and field path. Two arguments or sibling fields
can use the same named plist spec and receive independent draws.
The trial budget remains authoritative; unattempted entries stay `:pending`.
An `:attempted` entry does not claim that its bucket reached the target.

## Required integer arguments

Use `:observe` to see whether a generator reaches a useful sign or endpoint,
and whether a precondition keeps that input from reaching the target.

```lisp
(let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
  (cl-spec:defspec-function identity
    (:args (x (range integer -2 3))) (:pre (not (zerop x))) (:returns integer))
  (let* ((run (cl-spec:check-function 'identity :seed 42 :trials 100
                :options '(:coverage (:mode :observe))))
         (coverage (cl-spec:coverage-data run)))
    (values (cl-spec:format-check-summary run)
            (getf coverage :dimensions))))
```

Compare the `:zero` counts at `:generated`, `:domain-valid` and `:checked`.
The last is zero even when the generator drew zero. For a deterministic
check, call `(cl-spec:check-call 'identity '(0) :coverage '(:mode :observe))`
inside the registry binding. That call reaches `:domain-valid`, then stops.

Only a required positional parameter with an inline integer range gains
these dimensions. Named references, optional, rest and keyword parameters
and ordinary property bindings keep their earlier behavior.

| Range | Boundary buckets | Applicable sign buckets |
|---|---|---|
| `(range integer -2 3)` | lower, upper, interior | negative, zero, positive |
| `(range integer -100 *)` | lower | negative, zero, positive |
| `(range integer * 0)` | upper | negative, zero |
| `(range integer 2 2)` | lower and upper on the same input | positive |
| `(range integer * *)` | none | negative, zero, positive |

The two structural IDs for argument `x` end in `:numeric-boundary` and
`:numeric-sign`, for example `(:call-arguments (:argument x) :numeric-sign)`.
Each has an empty field path. A missing endpoint is NIL in the dimension.
The generator's draw window cannot create an endpoint. Lower bounds round up
and upper bounds round down. An empty integer interval or an explicit
non-finite number is recorded as `:unsupported-boundary`. Use `*` for an
unbounded end. An impossible sign or interior appears in
`:inapplicable-buckets`. Read that metadata before interpreting a zero count.
`format-check-summary` shows the saved checked counts and prints `n/a` for
inapplicable buckets. The individual stages remain available in `coverage-data`.

Observation adds no predicate, reader or target calls. Integer arguments have
`:targetable nil` and `:targeting-reason :observation-only`. Plist discovery
uses the dimension budget first. Remaining slots go to integer arguments in
declaration order, boundary before sign. `:exercise` retains the plist-only
schema, plan and trial budget. Integer counts cannot establish how frequently
two arguments are equal. Keep a fixed example for a relation such as
withdrawing the entire balance.

## Plist fields

Plist discovery covers optional-key presence, open-plist extra-key presence
and lower/upper/interior buckets for finite integer ranges declared as fields.
Integer endpoints are rounded inward. Singleton ranges hit both lower and upper;
ranges with no interior integers declare the interior bucket inapplicable.
Nested plists and finite references are followed. Absent parents and omitted
arguments are inapplicable, distinct from a present key whose value is NIL.
Unsupported composites, including empty alist, hash-table, object and call-argument
schemas (`:unsupported-composite`), field ranges with an open or infinite endpoint,
a non-integer base type or no admissible integer (`:unsupported-boundary`),
recursive references (`:recursive-reference`) and discovery limits
(`:depth-limit`, `:dimension-limit`) are reported under `:unexpanded`; discovery
is then `:partial`.

## Reading a report

Each dimension has a structural `:id`, argument/field path, kind and buckets.
The schema records provider `:arguments-v2` when discovering inline integer
arguments. Plist-only schemas retain `:plist-v1`. Both use schema version 1.
Reports save the starting definition digest, schema, capabilities, options and
per-stage counters. Reading `coverage-data` returns a copy without executing code
or consulting the current registry. Result projections and `evidence-summary`
include the same `:coverage` record.

| Stage | Meaning |
| --- | --- |
| `:generated` | The ordinary root draw was observed. |
| `:domain-valid` | Existing domain validation actually accepted the input. |
| `:pre-admitted` | Existing precondition checking admitted it. |
| `:target-observed` | The target returned or signalled an observed condition. |
| `:checked` | Final trial classification was passed or failed. |

The check-it runner records `:domain-valid` for admitted independent argument
tuples as well as calls validated by their generator.
Coverage never adds validation/predicate calls. Where domain validation is not
performed, its stage is `:not-collected`, not a numeric zero. Stage records with
`:collected` distinguish `:observed-trials`, `:unknown-trials`,
`:not-applicable-trials` and bucket counts. Buckets need not be mutually exclusive.
Shrink candidates do not contribute. Coverage checks each distinct plist's
structure once while classifying an input, sharing its field index across
dimensions. The indexes expire before the target runs. The report retains
bucket names and counters, so later mutation leaves those observations intact.

`check-call` and `check-fixture` accept `:coverage '(:mode :observe)` directly and
report `:single-call` scope. Exercise is refused because these APIs do not generate.
Fixture reports describe reconstructed call arguments, never recipe fields;
their generated stage is inapplicable and checked counts wait for cleanup.
Fixture recipes and custom generator output are not rewritten for targeting.
Plist fields beneath optional or keyword arguments are observable but their
targeting is unsupported (`:argument-supply-not-targeted`): this provider does not
force the outer argument to be supplied.
`:input-unavailable` counts trials without observable input; the bounded
`:input-unavailable-reasons` counters distinguish recipe validation, setup, argument binding and
unknown reasons.

Exercise's extra-key pool defaults to `(:coverage-extra :probe-extra)`. Override
it with `:extra-keys`, a unique list of at most 64 keywords. The first key absent
from declared fields is added with NIL value. An exhausted pool is unsupported,
not a retry loop. Ordinary observe-mode generation never adds extra keys.
Capabilities describe generation and targeting separately from observed hits.

Options are closed: `:mode`, exercise-only `:extra-keys`, `:dimension-limit`
(default 1024, maximum 65536), and `:depth-limit` (default 32, maximum 256).
Discovery stops when dimensions exceed the limit or omitted-path metadata reaches
that limit. The last omission identifies the truncation point, not every omitted
path. Invalid options signal `invalid-coverage-options`.

Disabled and older result objects explicitly report missing measurement. A backend
must opt into `:coverage-v1` for generation-stage observation and exercise.
Legacy backends retain core checkpoints when they use `observe-trial` and report
ordinary trials with `note-trial-outcome`; unreported trials produce a partial
collection, and unmeasured stages remain unknown. Shrink observations without an
ordinary-trial report never contribute. Legacy backends refuse exercise.
Participating backends must open/close one run-owned collector
and account for exactly the ordinary trial count, or signal `invalid-backend-result`.

The internal extension protocol separates `definition-coverage-schema` and
`observe-coverage-dimension` from `backend-coverage-capabilities` and targeting.
Providers must emit bounded, copyable protocol data and never call application
predicates/readers. Future providers can use the same stages and saved-report shape.
This release does not measure argument supply, tagged branches, collection lengths
or combinations, and it introduces no coverage sufficiency policy. Measured
dimensions remain partial evidence, never a correctness proof.

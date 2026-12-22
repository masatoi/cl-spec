# A case that admits a return or an error

Status: **design record; approved 2026-12-22, issue #244.**
Baseline: `5cd2371`.
Extends: `2026-09-16-function-spec-cases-design.md` and §17.2 of
`docs/cl-spec-specification-v0.2-draft.md`.

## 1. Purpose

A document sometimes leaves open whether an input is answered or refused: whether
"decimal digits" means only ASCII, or whether an overflowing sum is an error. Both
outcomes are then correct, yet each still has something to promise: the value, if one is
returned, and the condition type, if one is signalled.

A case holds one `:returns` or one `:signals`, so this cannot be written. The ways around
it all cost something. A `:pre` that excludes the input narrows the domain below the
document. A property leaves `check-call` and `check-function` blind. A guard that calls
the target to find out which outcome to require is evaluated before the real call, so it
changes the state of a stateful target: both guards can then match, and the target is
never checked.

## 2. Syntax

```lisp
(:other-digits
  "The document does not say whether digits outside ASCII count."
  (:when (other-digits-p text))
  (:either
    (:returns integer)
    (:post (= result (seconds-of text)))
    (:signals (type invalid-duration)))
  (:state-post (string= text before)))
```

```text
OUTCOME := (:returns SPEC) [POST] | (:signals SPEC) | (:either (:returns SPEC) [POST] (:signals SPEC))
POST    := (:post FORM ...) | (:post-values (NAME ...) FORM ...)
```

- `:either` contains exactly one `:returns` and exactly one `:signals`, in any order, and
  at most one of `:post` and `:post-values`. Nothing else is accepted inside it.
- The rules of each inner clause are those of the same clause directly in a case.
- `:either` is exclusive with `:returns`, `:signals`, `:post` and `:post-values` directly
  in the same case. `:when` and `:state-post` stay outside it.
- `:either` is accepted only in a case. A contract without a condition writes one case
  with `(:when t)`.

Writing `:returns` and `:signals` side by side stays an error. Accepting that would turn a
slip that is refused today into a silently weaker contract, and a reader could not see
where a contract was loosened on purpose. An open-ended list of alternatives was rejected:
a failure would belong to no particular alternative, so it would have no stable identity
for shrinking and replay.

## 3. Classification

Selection and the single target call are unchanged. The kind of the captured outcome then
decides which half applies:

| Observed | Checked against | Failure |
|---|---|---|
| return | `:returns`, then `:post` or `:post-values` | `:return-spec`, `:postcondition` |
| error | `:signals` | `:condition-spec` |
| `program-error`, `undefined-function` | nothing; never admitted | `:condition` |

`:missing-condition` and an unexpected `:condition` cannot occur, because both kinds are
admitted. The failure identities are the existing ones wrapped in the case name, so
shrinking, replay, artifacts and rechecks need no new form. `:state-post` and `:modifies`
run after either outcome.

## 4. Model

`function-case-outcome-kind` gains `:either`. For such a case `function-case-outcome-spec`
is the return spec, as for `:returns`, and the new slot and reader
`function-case-signal-spec` holds the required condition spec. The slot is NIL for every
other kind, and construction refuses any other combination. `function-case-outcome-parts`
answers both specs for an `:either` case; the classifier needs no other input.

## 5. Reports and projections

- The case report adds `:returned` and `:signaled` to the entry of an `:either` case: how
  many target calls ended each way, whatever their verdict. Each call whose outcome was
  captured adds one.
- A side that never occurred is **not** an evidence gap. An implementation normally
  answers an open question one way, so a gap would mark every correct run.
- `function-spec-data` answers `:outcome :either` with both `:returns` and `:signals`.
- The declaration digest covers the condition spec as a second child of the case.
- `describe-function` shows a "returns" and a "signals" line under "either".

Nothing is added for other cases: their projections, digests, reports and signatures stay
byte for byte the same. Contracts with cases still refuse instrumentation.

## 6. Use

`:either` weakens a contract. It is for an outcome the document leaves open, and the case
docstring should name what is open. It is not a way to accept an error that a check
reported.

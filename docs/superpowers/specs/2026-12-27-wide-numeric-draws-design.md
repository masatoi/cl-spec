# Wider draws for open numeric domains

Status: **design record; approved 2026-12-27, issue #255.**
Baseline: `8558013` (v1.4.1).
Target release: v1.5.0.
Changes: the open-range paragraph of the generation rules in
`docs/cl-spec-specification-v0.2-draft.md`.

## 1. Purpose

`(range integer 0 *)` is the natural way to write "a nonnegative integer", yet no draw
from it exceeds 80. A function that breaks at 100 passes with every seed and any number
of trials:

```lisp
(defun discount (total) (if (>= total 100) -1 total))
(cl-spec:defspec-function discount
  (:args (total (range integer 0 *))) (:returns (range integer 0 *)))
(cl-spec:check-function 'discount :trials 1000 :seed 1) ; => :passed
(cl-spec:check-call 'discount '(100))                   ; => :failed
```

The reach of a one-sided range is 1, 2, 4 or 8 times `S = max(|bound|, *size*)`, so a
bound at 0 or 1 stops near 80. A type with no bound, such as `integer`, stops at 10.

Most draws should stay small, because small inputs find most faults and are easy to read.
A few should be large enough to cross ordinary thresholds.

## 2. The rule

Each draw first picks a *reach*, then a value uniformly within it.

| Domain | Three draws in four | One draw in four (*wide draw*) |
|---|---|---|
| One bound | reach `S * k`, `k` one of 1, 2, 4, 8 (unchanged) | reach `2^b`, `b` uniform in 1..14 |
| No bound | reach `S` (unchanged) | reach `2^b`, `b` uniform in 1..14 |

- One bound: the value lies between the bound and the bound plus or minus the reach.
- No bound: the value lies between minus the reach and the reach.
- `S` keeps its current meaning. It is `max(|bound|, 10)`, or 10 without a bound.
  `integer`, `real` and one-sided `integer` and `real` ranges use the current
  `check-it:*size*` in place of 10.
- **Wide draws apply only where they reach further.** A one-sided range with
  `8S >= 2^14` and an unbounded type with `S >= 2^14` draw exactly as today. Otherwise a
  float range with a distant bound would collapse wide draws onto that bound, since the
  step is smaller than the spacing of the floats there.
- A declared bound, a float format and the fixnum limits still clip every draw.

Choosing the exponent uniformly gives every order of magnitude the same share. The
largest draw no longer depends on how close the bound is to zero: it is
`max(8S, 16384)` away from the bound.

### Domains covered

- `integer`, `fixnum`, `real`, `rational` and the float types without bounds.
- Every one-sided numeric range over those types, however it is written:
  `(range integer 0 *)`, `(type (integer 0 *))`, or an `AND` folded into one.
- `rational` without bounds keeps its denominator of 1 to 10. Only the numerator widens.

### Unchanged

- Ranges with two finite bounds.
- The elements of a bare `list` or `vector`, which stay within 10.
- Collection lengths and map entry counts.
- `:exercise` plans, custom generators, spec digests and saved counterexamples.

## 3. Why the cap is 2^14

cl-spec cannot tell an amount from a count. A correct function may build a list of `n`
elements, loop `n` times or recurse `n` deep, so the cap decides which correct functions
can still be checked.

The first table uses a prototype of the integer rule with 100 trials. Detection is the
share of 50 seeds that find a fault at or above the threshold for `(range integer 0 *)`.

| Cap | 1,000 | 10,000 | 100,000 | `n`-deep recursion | Nested `n * n` loop |
|---|---:|---:|---:|---|---|
| today | 0% | 0% | 0% | passes | instant |
| 2^12 | 90% | 0% | 0% | passes | 0.2 s |
| **2^14** | 100% | 54% | 0% | passes | 1.4 s |
| 2^16 | 100% | 98% | 0% | near the limit | over 6 s |
| 2^20 | 100% | 100% | 94% | stack exhausted | over 6 s |

With `most-positive-fixnum` as the cap, `(make-list n)` exhausted the heap and ended the
Lisp process. A loop of `n` steps did not finish in 8 seconds. Mid-sized values also
thin out: a fault confined to 100..1000 was found by 75% of 200 seeds instead of 100%.

A simple recursion reached a depth of about 63,000 on the default SBCL control stack. One
that sets up a handler at each level reached about 11,000, which is below the cap. Such a
function can exhaust the stack, and `check-function` then returns no result (#259).
**Fix #259 in the same release.**

A contract that needs larger inputs declares an upper bound:
`(range integer 0 1000000)`. That range draws uniformly, so small values become rare.
Add fixed examples for them.

## 4. Expected effect

A prototype of the complete rule gave these shares of 50 seeds, at 100 trials.

| Domain | at least 100 | at least 1,000 | at least 10,000 |
|---|---:|---:|---:|
| `(range integer 0 *)` | 100% | 98% | 62% |
| `(range integer -100 *)` | 100% | 98% | 50% |
| `integer`, `fixnum` | 100% | 100% | 60% |
| `(range real 0 *)` | 100% | 100% | 64% |
| `double-float` | 100% | 100% | 50% |
| `rational` | 100% | 90% | 10% |

- For `(range integer 0 *)`, draws of 10 or less go from 48% to 45% of 10,000.
- For `integer` they go from all to 83%. Two independent `integer` arguments are
  therefore equal less often. A contract that needs equal arguments should keep using a
  custom generator or a small finite range.
- About 5% of the draws exceed 1,000 (2% for `rational`).
- The cl-gbdt contracts and properties passed their CI checks, which also refuse
  rejected inputs and uncalled cases, before and after the change.

## 5. Shrinking

- **Integers** shrink to the value of least magnitude that still fails, by the existing
  search towards zero. Every failing seed above reached its threshold exactly.
- **Reals, rationals and floats** keep their finite set of simpler candidates. They do not
  search for a threshold, so a fault at 100 can be reported with a large value. This is
  the current behavior, but larger draws make it more visible. A threshold search for
  reals is out of scope and should be a separate issue.

## 6. Implementation

`src/backends/check-it-numbers.lisp` owns the rule:

- `+wide-draw-bits+` (14) and `+wide-draw-odds+` (4) name the two constants.
- `(one-sided-reach span)` and `(unbounded-reach span)` draw a reach. They replace every
  direct use of `one-sided-span-factor`, which becomes internal.
- `relative-numeric-bounds` widens its window to `max(8S, 2^14)` on a missing side, so
  that floats and fixnums can use the reach.

`src/backends/check-it-generators.lisp` uses it:

- One-sided integer and real generators take their reach from `one-sided-reach`.
- A new `zero-centred-integer-generator` replaces check-it's `int-generator` for
  `integer` and `fixnum` without bounds. It shrinks as `one-sided-integer-generator` does.
- The unbounded `real` generator takes its scale from `unbounded-reach`.
- The default collection element keeps `default-fixnum-generator`.

A domain that qualifies for wide draws consumes one more random number per draw. Others
consume the same sequence as before.

There is no new option and no new exported name.

## 7. Compatibility

- **The same seed draws different inputs** for the domains in §2, and for any argument
  drawn after one of them. This is why the change belongs in a minor release. The
  compatibility policy already limits seed replay to the same cl-spec version.
- A saved counterexample stores its input, not only its seed, so `recheck-counterexample`
  is unaffected.
- A suite that passed may now fail. That is the purpose of the change, but a function may
  also be slower or reject more inputs in `:pre`. The changelog says so and names the
  remedy: declare the upper bound the function supports.

## 8. Tests

Written first, and seen to fail:

1. `discount` above is `:failed` at 100 trials for seeds 0..19 and shrinks to 100.
2. For each domain in §2: draws are valid, reach past 1,000, stay within
   `max(8S, 2^14)` of the bound, and at least 40% stay within `S` of it.
3. Unbounded and zero-crossing domains draw both signs beyond 1,000.
4. A range with `8S >= 2^14` draws the same values as v1.4.1 for a fixed seed.
5. Fixnum and float ranges near their format limits neither overflow nor pile up on an
   endpoint.
6. An unbounded `integer` failure at 700 shrinks to 700 or -700.
7. Bare `list` and `vector` elements stay within 10.

Five existing tests state the old rule or a seed's old output and must change:

- `one-sided-ranges-spread-over-eight-spans`
- `one-sided-ranges-bounded-at-zero-follow-the-size`
- `one-sided-integer-ranges-draw-more-than-their-bound`, whose neighbouring `integer` may
  now reach 2^14 but must still not follow the neighbour's bound
- `standard-types-draw-reproducible-admitted-values`, for `fixnum` and `float`
- `function-shrink-timeout-preserves-original-and-accepted-bindings`, by choosing a seed
  or expected values again

No other test in the suite failed with the prototype.

## 9. Documentation

- The specification's open-range paragraph states the rule in §2.
- The README and the tutorials say how large the default inputs are, and how to declare a
  larger domain. Today only the specification says this.
- `docs/api/` is regenerated from the docstrings.
- The changelog's "Upgrading from 1.4.1" covers §7.

## 10. Alternatives rejected

- **More doublings of `S`.** A distant bound would reach far larger values, and a bound at
  zero would still depend on `S`.
- **Growing the size with the trial number.** Short runs would never reach large values,
  and `sample` has no trial number.
- **A caller-supplied size option.** It adds API that nobody has needed yet. A finite
  upper bound already covers contracts that know their domain.

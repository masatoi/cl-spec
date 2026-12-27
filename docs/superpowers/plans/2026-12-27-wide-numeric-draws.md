# Wider Draws for Open Numeric Domains Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `(range integer 0 *)`, `integer` and the other open numeric domains draw values up to 2^14 now and then, so a fault at 100 or 1,000 no longer passes every run (issue #255).

**Architecture:** Every open domain picks a reach for each value and draws uniformly within it. Three draws in four use today's reach. One in four uses a power of two from 2^1 to 2^14. Two small functions in `check-it-numbers.lisp` own that choice, and every generator of an open domain calls one of them.

**Tech Stack:** Common Lisp (SBCL 2.5.0 and 2.1.10), check-it, Rove, cl-mcp.

**Design:** `docs/superpowers/specs/2026-12-27-wide-numeric-draws-design.md`. Branch: `feat/issue-255-wide-draws`.

## Global Constraints

- Wide draws have odds of 1 in 4 and a reach of `2^b`, `b` uniform in 1..14.
- A one-sided range with `8S >= 2^14`, and an unbounded type with `S >= 2^14`, draw exactly as in v1.4.1 and consume the same random numbers.
- Ranges with two finite bounds, bare `list` and `vector` elements, and collection lengths do not change.
- No new option and no new name exported from `cl-spec`.
- The core system must never load `check-it`.
- Never reference the `cl-spec` nickname inside `src/`.
- Edit `.lisp` files with `lisp-edit-form` or `lisp-patch-form`. Lines are at most 100 columns.
- New test files must be listed in `tests.lisp`.
- Do not edit `docs/api/` by hand.
- Leave the untracked `docs/cl-spec-*audit*.md` files alone. Stage files by name.
- End commit messages with `Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>`.

The code below was run in a scratch copy. The diffs apply cleanly to `15d62e3`. The full suite passes after Task 1 on SBCL 2.5.0, and after Task 2 on SBCL 2.5.0 and 2.1.10.

## File Structure

| File | Change |
|---|---|
| `src/backends/check-it-numbers.lisp` | Owns the reach rule. Rational and float generators use it. |
| `src/backends/check-it-generators.lisp` | Integer, fixnum and real generators use it. New `zero-centred-integer-generator`. |
| `tests/backends/one-sided-range-test.lisp` | One-sided rule, unchanged ranges, `discount`. |
| `tests/backends/unbounded-number-test.lisp` | New. Domains without bounds. |
| `tests/backends/type-generator-test.lisp`, `tests/backends/check-it-test.lisp`, `tests/time-limits-test.lisp` | Expectations that state the old sizes. |
| Specification, README, tutorials, changelog | The rule, and how to ask for larger inputs. |

---

### Task 1: One-sided ranges

**Files:**
- Modify: `src/backends/check-it-numbers.lisp`, `src/backends/check-it-generators.lisp`
- Test: `tests/backends/one-sided-range-test.lisp`

**Interfaces:**
- Produces, exported from `cl-spec/src/backends/check-it-numbers`: `(one-sided-reach span)` returns a positive real, the reach for one draw. `span` is a positive real.
- Produces, internal to that package and used by Task 2: `(wide-draw-p widest)` returns a boolean. `(wide-reach)` returns an integer from 2 to 16384. `+wide-draw-bits+` is 14.
- Removes the export of `one-sided-span-factor`.

- [ ] **Step 1: Write the failing tests**

```diff
--- a/tests/backends/one-sided-range-test.lisp
+++ b/tests/backends/one-sided-range-test.lisp
@@ -2,7 +2,8 @@
 ;;;;
 ;;;; A numeric range with one open end draws from a span anchored at its finite
-;;;; bound.  The span is max(|bound|, CHECK-IT:*SIZE*) times a factor of 1, 2, 4
-;;;; or 8, each equally likely, so draws stay dense near the bound and still
-;;;; reach the far side of zero and values several spans away.
+;;;; bound.  Three draws in four reach S = max(|bound|, CHECK-IT:*SIZE*) times 1, 2,
+;;;; 4 or 8, so draws stay dense near the bound.  One draw in four is wide and reaches
+;;;; up to 2^14 = 16384 from the bound, however small S is.  A range that already
+;;;; reaches that far, at S = 2048 and above, has no wide draws.
 
 (defpackage #:cl-spec/tests/backends/one-sided-range-test
@@ -35,8 +36,4 @@
   (sample (normalize-spec-form form) :count count :seed seed))
 
-(defun distances (form bound &key (count 400))
-  "Return how far each of COUNT draws from FORM lies from BOUND."
-  (mapcar (lambda (value) (abs (- value bound))) (draws form :count count)))
-
 (deftest one-sided-ranges-containing-zero-reach-the-other-sign
   (dolist (row '(((range integer -100 *) plusp)
@@ -56,42 +53,45 @@
           (ok (some other-sign-p values)))))))
 
-(deftest one-sided-ranges-spread-over-eight-spans
-  ;; A bound at 100 or -100 has a span of 100, so the widest window ends 800 away.
-  (dolist (row '(((range integer 100 *) 100)
-                 ((range integer * -100) -100)
-                 ((and (type fixnum) (range integer 100 *)) 100)
-                 ((range real 100 *) 100)
-                 ((range real * -100) -100)
-                 ((and (type rational) (range real 100 *)) 100)
-                 ((type (single-float 100.0 *)) 100)
-                 ((type (double-float * -100d0)) -100)))
+(defparameter *open-domains*
+  '(((range integer 0 *) 0) ((range integer * 0) 0) ((range integer 1 *) 1)
+    ((type (integer 0 *)) 0) ((and integer (range real 0 *)) 0)
+    ((range integer 100 *) 100) ((range integer * -100) -100)
+    ((and (type fixnum) (range integer 0 *)) 0)
+    ((and (type fixnum) (range integer 100 *)) 100)
+    ((range real 0 *) 0) ((range real 100 *) 100) ((range real * -100) -100)
+    ((and (type rational) (range real 0 *)) 0)
+    ((and (type rational) (range real 100 *)) 100)
+    ((type (single-float 0.0 *)) 0) ((type (single-float 100.0 *)) 100)
+    ((type (double-float * -100d0)) -100))
+  "One-sided domains whose draws reach 2^14 from the bound paired with each.")
+
+(deftest one-sided-ranges-stay-dense-near-the-bound-and-reach-far-from-it
+  (dolist (row *open-domains*)
     (destructuring-bind (form bound) row
-      (testing (format nil "~S draws near its bound and up to eight spans away" form)
-        (let ((spec (normalize-spec-form form))
-              (found (distances form bound)))
-          (ok (every (lambda (value) (validp spec value)) (draws form)))
-          (ok (every (lambda (distance) (<= 0 distance 800)) found))
-          (ok (some (lambda (distance) (<= distance 100)) found))
-          (ok (some (lambda (distance) (< 100 distance 200)) found))
-          (ok (some (lambda (distance) (< 200 distance 400)) found))
-          (ok (some (lambda (distance) (< 400 distance)) found)))))))
-
-(deftest about-half-of-the-draws-stay-within-one-span
-  ;; The factors 1, 2, 4 and 8 are equally likely, so a draw lands within one
-  ;; span of its bound with probability (1 + 1/2 + 1/4 + 1/8) / 4 = 0.47.
-  (dolist (form '((range integer 100 *) (range real 100 *) (type (single-float 100.0 *))))
-    (testing (format nil "~S keeps between 40% and 54% of 2000 draws within 100 of its bound" form)
-      (let ((near (count-if (lambda (distance) (<= distance 100))
-                            (distances form 100 :count 2000))))
-        (ok (< 800 near 1080))))))
-
-(deftest one-sided-ranges-bounded-at-zero-follow-the-size
-  ;; A bound at zero has the span of CHECK-IT:*SIZE*, which is 10 by default.
-  (dolist (row '(((range integer 0 *) 1) ((range integer * 0) -1) ((range real 0 *) 1)))
-    (destructuring-bind (form direction) row
-      (testing (format nil "~S draws up to 80 away from zero" form)
-        (let ((offsets (mapcar (lambda (value) (* direction value)) (draws form))))
-          (ok (every (lambda (offset) (<= 0 offset 80)) offsets))
-          (ok (some (lambda (offset) (< 40 offset)) offsets)))))))
+      (testing (format nil "~S draws near its bound and up to 2^14 from it" form)
+        (let* ((spec (normalize-spec-form form))
+               (values (draws form :count 1000))
+               (found (mapcar (lambda (value) (abs (- value bound))) values))
+               (span (max 10 (abs bound))))
+          (ok (every (lambda (value) (validp spec value)) values))
+          (ok (every (lambda (distance) (<= distance 16384)) found))
+          (ok (some (lambda (distance) (< 1000 distance)) found))
+          (ok (some (lambda (distance) (< 8192 distance)) found))
+          ;; An ordinary draw lands within one span with probability
+          ;; (1 + 1/2 + 1/4 + 1/8) / 4 = 0.47, and three draws in four are ordinary.
+          (ok (< 350 (count-if (lambda (distance) (<= distance span)) found) 600)))))))
+
+(deftest ranges-that-already-reach-far-keep-their-draws
+  ;; These are the draws of v1.4.1. A wide draw here would shorten the reach, and would
+  ;; collapse onto the bound where neighbouring floats are farther apart than 2^14.
+  (loop for (form expected) in '(((range integer 2048 *) (2283 3144 13003 4943 2192 4845))
+                                 ((range integer * -1000000)
+                                  (-1491755 -1791624 -6030793 -5267653))
+                                 ((range integer 3 9) (8 6 7 3 4 6)))
+        do (testing (format nil "~S draws as it did in v1.4.1" form)
+             (ok (equal expected (draws form :count (length expected) :seed 1)))))
+  (testing "a float range far from zero does not pile up on its bound"
+    (let ((values (draws '(type (single-float 1e20 *)) :count 1000)))
+      (ok (< (count 1e20 values) 10)))))
 
 (deftest one-sided-ranges-near-a-format-limit-stay-representable
@@ -163,2 +163,18 @@
               (ok (eq :failed status))
               (ok (eql magnitude (abs value))))))))))
+
+(defun discount (total)
+  "Return TOTAL, except that a total of 100 or more comes back as -1."
+  (if (>= total 100) -1 total))
+
+(deftest a-fault-far-from-a-bound-at-zero-is-found-and-shrunk-to-its-threshold
+  (let ((*registry* (make-hash-table-registry)))
+    (defspec-function discount
+      (:args (total (range integer 0 *)))
+      (:returns (range integer 0 *)))
+    (testing "every seed from 0 to 19 reports 100 at the default number of trials"
+      (loop for seed from 0 below 20
+            for data = (result-data (check-function 'discount :seed seed))
+            do (ok (eq :failed (getf data :status)))
+               (ok (equal 100 (second (or (getf data :shrunk-counterexample)
+                                          (getf data :counterexample)))))))))
```

- [ ] **Step 2: Run them and see them fail**

Run: `run-tests` with `{"system": "cl-spec/tests/backends/one-sided-range-test"}`
Expected: FAIL in `one-sided-ranges-stay-dense-near-the-bound-and-reach-far-from-it` (no distance beyond 1000 for a bound at 0) and in `a-fault-far-from-a-bound-at-zero-is-found-and-shrunk-to-its-threshold` (`:passed`). `ranges-that-already-reach-far-keep-their-draws` passes: it records v1.4.1.

- [ ] **Step 3: Add the rule**

```diff
--- a/src/backends/check-it-numbers.lisp
+++ b/src/backends/check-it-numbers.lisp
@@ -12,5 +12,5 @@
            #:+default-type-size+ #:relative-numeric-bounds #:float-range-generator
            #:rational-range-generator #:make-shrinking-number-generator
-           #:one-sided-span-factor))
+           #:one-sided-reach))
 
 (in-package #:cl-spec/src/backends/check-it-numbers)
@@ -22,13 +22,38 @@
   "How many times a one-sided range can double its span: the factor is 1, 2, 4 or 8.")
 
-(defun one-sided-span-factor ()
-  "Draw the factor that widens the span of a one-sided range for one value.
+(defconstant +wide-draw-bits+ 14
+  "Exponent of the farthest reach of a wide draw, 2^14 = 16384.
+A draw may become the length of a list, a loop count or a recursion depth. A larger
+cap finds faults at larger inputs, and makes correct functions of that kind too slow
+or too deep to check.")
+
+(defconstant +wide-draw-odds+ 4
+  "One draw in this many is wide, where the domain qualifies for wide draws.")
 
-A numeric range with one open end draws from a span anchored at its finite
-bound.  The factor is 1, 2, 4 or 8, each equally likely.  About half of the
-draws stay within one span of the bound and the rest reach up to eight spans
-away, so a range that contains zero yields both signs."
+(defun one-sided-span-factor ()
+  "Draw 1, 2, 4 or 8, each equally likely, to multiply the span of a one-sided range."
   (ash 1 (random (1+ +one-sided-doublings+))))
 
+(defun wide-draw-p (widest)
+  "Decide whether this draw is wide, for a domain whose ordinary reach ends at WIDEST.
+A domain that already reaches 2^+WIDE-DRAW-BITS+ never draws wide and consumes no
+random number here."
+  (and (< widest (ash 1 +wide-draw-bits+))
+       (zerop (random +wide-draw-odds+))))
+
+(defun wide-reach ()
+  "Draw 2, 4, ... or 2^+WIDE-DRAW-BITS+, giving every order of magnitude the same share."
+  (ash 1 (1+ (random +wide-draw-bits+))))
+
+(defun one-sided-reach (span)
+  "Draw how far from its finite bound one value of a one-sided range may lie.
+
+Three draws in four reach SPAN times 1, 2, 4 or 8, so many draws stay near the bound
+and a range that contains zero yields both signs.  The rest are wide, so the largest
+input does not depend on how close the bound is to zero (issue #255)."
+  (if (wide-draw-p (* (ash 1 +one-sided-doublings+) span))
+      (wide-reach)
+      (* (one-sided-span-factor) span)))
+
 (defun float-type-p (type)
   "Return true for FLOAT and its standard format names."
@@ -65,11 +90,12 @@
   "Fill missing endpoints near zero or the one given endpoint, using exact arithmetic.
 
-With one endpoint given, the other lies the widest one-sided reach away: eight
-times max(|endpoint|, +DEFAULT-TYPE-SIZE+).  RELATIVE-NUMBER-DRAW draws within
-that window."
-  (flet ((reach (bound)
-           (* (ash 1 +one-sided-doublings+) (max (abs bound) +default-type-size+))))
-    (values (or lower (if upper (- upper (reach upper)) (- +default-type-size+)))
-            (or upper (if lower (+ lower (reach lower)) +default-type-size+)))))
+With one endpoint given, the other lies the farthest reach away: the larger of
+2^+WIDE-DRAW-BITS+ and eight times max(|endpoint|, +DEFAULT-TYPE-SIZE+).  RELATIVE-NUMBER-DRAW draws within that window."
+  (let ((widest (ash 1 +wide-draw-bits+)))
+    (flet ((reach (bound)
+             (max widest (* (ash 1 +one-sided-doublings+)
+                            (max (abs bound) +default-type-size+)))))
+      (values (or lower (if upper (- upper (reach upper)) (- +default-type-size+)))
+              (or upper (if lower (+ lower (reach lower)) +default-type-size+))))))
 
 (defclass shrinking-number-generator (generator)
@@ -161,12 +187,11 @@
 FIRST and LAST delimit the window RELATIVE-NUMERIC-BOUNDS gives LOWER and UPPER,
 after any rounding into a number format.  Two bounds, or none, draw across the
-whole window.  One bound draws within its span times ONE-SIDED-SPAN-FACTOR,
-anchored at that bound and limited to the window, so a window that its number
-format cuts short is still drawn evenly rather than piling up on its far end."
+whole window.  One bound draws within its ONE-SIDED-REACH, anchored at that bound
+and limited to the window, so a window that its number format cuts short is still
+drawn evenly rather than piling up on its far end."
   (let ((width (- last first)))
     (flet ((reach (bound)
              (* (interval-fraction)
-                (min width (* (one-sided-span-factor)
-                              (max (abs bound) +default-type-size+))))))
+                (min width (one-sided-reach (max (abs bound) +default-type-size+))))))
       (cond ((and lower (null upper)) (lambda () (+ first (reach lower))))
             ((and upper (null lower)) (lambda () (- last (reach upper))))
```

- [ ] **Step 4: Use it for integers and reals**

```diff
--- a/src/backends/check-it-generators.lisp
+++ b/src/backends/check-it-generators.lisp
@@ -15,5 +15,5 @@
                 #:+default-type-size+ #:relative-numeric-bounds #:float-range-generator
                 #:rational-range-generator #:make-shrinking-number-generator
-                #:one-sided-span-factor)
+                #:one-sided-reach)
   (:import-from #:check-it
                 #:generator
@@ -587,10 +587,9 @@
   (:documentation "Draw integers on one side of BOUND: above it when DIRECTION is 1, below when -1.
 
-A draw lies within a reach of BOUND.  The reach is S times ONE-SIDED-SPAN-FACTOR,
-drawn afresh for each value, where S is SPAN, or max(|BOUND|, CHECK-IT:*SIZE*)
-without one: a bound far from zero still yields values that differ in proportion
-to it, most of them within S of the bound and the rest up to eight times as far,
-which takes a range that contains zero across it.  LIMIT, when given, is the
-largest reach allowed.  The draw does not go through check-it's INT-GENERATOR,
+A draw lies within a reach of BOUND.  ONE-SIDED-REACH draws the reach afresh for
+each value from S, which is SPAN, or max(|BOUND|, CHECK-IT:*SIZE*) without one: a
+bound far from zero still yields values that differ in proportion to it, and a
+range that contains zero crosses it.  LIMIT, when given, is the largest reach
+allowed.  The draw does not go through check-it's INT-GENERATOR,
 which clamps a bound to *SIZE* and so drew a single value once *SIZE* had been
 raised to |BOUND| (issue #77), and it leaves *SIZE* as other generators see it."))
@@ -600,6 +599,5 @@
   (let* ((bound (one-sided-bound generator))
          (limit (one-sided-limit generator))
-         (reach (* (one-sided-span-factor)
-                   (or (one-sided-span generator) (max *size* (abs bound))))))
+         (reach (one-sided-reach (or (one-sided-span generator) (max *size* (abs bound))))))
     (+ bound (* (one-sided-direction generator)
                 (random (1+ (if limit (min limit reach) reach)))))))
@@ -654,5 +652,5 @@
 depends on neither:
   - finite/finite: LOWER plus [0, 1) of the width;
-  - LOWER/*: LOWER plus [0, 1) of max(|LOWER|, *SIZE*) times ONE-SIDED-SPAN-FACTOR,
+  - LOWER/*: LOWER plus [0, 1) of the ONE-SIDED-REACH of max(|LOWER|, *SIZE*),
     and * /UPPER its mirror image, so a bound far from zero still yields values
     that differ and a range that contains zero yields both signs;
@@ -664,5 +662,5 @@
            ;; Exact, since doubling a float bound near its format's limit overflows.
            ;; SCALED-REAL-GENERATOR then limits the reach to the headroom left.
-           (lambda () (* (one-sided-span-factor) (rational (max (abs bound) *size*)))))
+           (lambda () (one-sided-reach (rational (max (abs bound) *size*)))))
          (too-wide (reason)
            (error 'generator-unavailable :spec spec :kind :range-too-wide :reason reason))
```

- [ ] **Step 5: Run the tests and see them pass**

Run: `run-tests` with `{"system": "cl-spec/tests/backends/one-sided-range-test"}`, then `{"system": "cl-spec/tests"}`
Expected: PASS for both.

- [ ] **Step 6: Commit**

```bash
git add src/backends/check-it-numbers.lisp src/backends/check-it-generators.lisp tests/backends/one-sided-range-test.lisp
git commit -m "generator: reach 2^14 from the bound of a one-sided range" -m "Refs #255." -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 2: Domains without bounds

**Files:**
- Create: `tests/backends/unbounded-number-test.lisp`
- Modify: `src/backends/check-it-numbers.lisp`, `src/backends/check-it-generators.lisp`, `tests.lisp`
- Test: `tests/backends/type-generator-test.lisp`, `tests/backends/check-it-test.lisp`, `tests/time-limits-test.lisp`

**Interfaces:**
- Consumes: `wide-draw-p`, `wide-reach` and `+wide-draw-bits+` from Task 1.
- Produces, exported from `cl-spec/src/backends/check-it-numbers`: `(unbounded-reach span)` returns a positive real.
- Produces, internal to `cl-spec/src/backends/check-it-generators`: class `zero-centred-integer-generator` with initarg `:span`, a positive integer or NIL to follow `check-it:*size*`.

- [ ] **Step 1: Write the failing tests**

Create `tests/backends/unbounded-number-test.lisp`:

```lisp
;;;; tests/backends/unbounded-number-test.lisp
;;;;
;;;; A numeric domain without bounds draws from both sides of zero.  Three draws in
;;;; four stay within CHECK-IT:*SIZE*, or within 10 for the types that ignore it.  One
;;;; draw in four is wide and reaches up to 2^14 = 16384 from zero.

(defpackage #:cl-spec/tests/backends/unbounded-number-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/main
                #:*registry* #:defproperty #:make-hash-table-registry
                #:normalize-spec-form #:property-result-counterexample
                #:property-result-shrunk-counterexample #:property-result-status
                #:run-property #:sample #:validp)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/backends/unbounded-number-test)

(defun draws (form &key (count 2000) (seed 2026))
  "Return COUNT values SAMPLE draws from the spec FORM with SEED."
  (values (sample (normalize-spec-form form) :count count :seed seed)))

(deftest unbounded-domains-stay-dense-near-zero-and-reach-far-from-it
  (dolist (form '(integer (type (integer * *)) (range integer * *)
                  fixnum (and (type fixnum) (range integer * *))
                  real (range real * *) rational
                  float single-float double-float (type (double-float * *))))
    (testing (format nil "~S draws small values of both signs and reaches 2^14" form)
      (let ((spec (normalize-spec-form form))
            (values (draws form)))
        (ok (every (lambda (value) (validp spec value)) values))
        (ok (every (lambda (value) (<= (abs value) 16384)) values))
        (ok (some (lambda (value) (< 1000 value)) values))
        (ok (some (lambda (value) (< value -1000)) values))
        ;; All ordinary draws and some wide ones are within 10.
        (ok (< 1500 (count-if (lambda (value) (<= (abs value) 10)) values) 1840))))))

(deftest unbounded-rationals-keep-small-denominators
  (ok (every (lambda (value) (<= (denominator value) 10)) (draws 'rational)))
  (ok (some (lambda (value) (not (integerp value))) (draws 'rational))))

(deftest a-far-neighbour-does-not-widen-an-unbounded-number
  (testing "a one-sided range far from zero leaves the reach of its neighbours alone"
    (dolist (form '(integer fixnum real rational double-float))
      (let ((neighbours (mapcar #'second (draws `(tuple (range integer 1000000 *) ,form)))))
        (ok (every (lambda (value) (<= (abs value) 16384)) neighbours))
        (ok (< 1500 (count-if (lambda (value) (<= (abs value) 10)) neighbours)))))))

(deftest undeclared-collection-elements-stay-small
  (dolist (form '(list vector))
    (testing (format nil "every element of a bare ~S lies within 10 of zero" form)
      (ok (every (lambda (sequence) (every (lambda (value) (<= (abs value) 10)) sequence))
                 (draws form :count 500))))))

(deftest unbounded-integer-failures-shrink-to-the-least-magnitude
  (let ((*registry* (make-hash-table-registry)))
    (defproperty integers-below-700 ((n integer)) (< (abs n) 700))
    (defproperty fixnums-below-700 ((n fixnum)) (< (abs n) 700))
    (dolist (name '(integers-below-700 fixnums-below-700))
      (testing (format nil "~S fails for seeds 0 to 7 and shrinks to 700 or -700" name)
        (dotimes (seed 8)
          (let ((result (run-property name :seed seed)))
            (ok (eq :failed (property-result-status result)))
            (ok (eql 700 (abs (second (or (property-result-shrunk-counterexample result)
                                          (property-result-counterexample result))))))))))))
```

Register it:

```diff
--- a/tests.lisp
+++ b/tests.lisp
@@ -99,4 +99,5 @@
   (:import-from #:cl-spec/tests/backends/real-range-test)
   (:import-from #:cl-spec/tests/backends/type-generator-test)
+  (:import-from #:cl-spec/tests/backends/unbounded-number-test)
   (:import-from #:cl-spec/tests/backends/plist-generator-test)
   (:import-from #:cl-spec/tests/backends/keyed-generator-test)
```

- [ ] **Step 2: Run them and see them fail**

Run: `run-tests` with `{"system": "cl-spec/tests/backends/unbounded-number-test"}`
Expected: FAIL in `unbounded-domains-stay-dense-near-zero-and-reach-far-from-it` and `unbounded-integer-failures-shrink-to-the-least-magnitude`. The tests for denominators, neighbours and undeclared elements pass: they guard behavior that must survive.

- [ ] **Step 3: Extend the rule**

```diff
--- a/src/backends/check-it-numbers.lisp
+++ b/src/backends/check-it-numbers.lisp
@@ -12,5 +12,5 @@
            #:+default-type-size+ #:relative-numeric-bounds #:float-range-generator
            #:rational-range-generator #:make-shrinking-number-generator
-           #:one-sided-reach))
+           #:one-sided-reach #:unbounded-reach))
 
 (in-package #:cl-spec/src/backends/check-it-numbers)
@@ -56,4 +56,9 @@
       (* (one-sided-span-factor) span)))
 
+(defun unbounded-reach (span)
+  "Draw how far from zero one value of a domain without bounds may lie.
+Three draws in four reach SPAN and the rest are wide."
+  (if (wide-draw-p span) (wide-reach) span))
+
 (defun float-type-p (type)
   "Return true for FLOAT and its standard format names."
@@ -90,12 +95,13 @@
   "Fill missing endpoints near zero or the one given endpoint, using exact arithmetic.
 
-With one endpoint given, the other lies the farthest reach away: the larger of
-2^+WIDE-DRAW-BITS+ and eight times max(|endpoint|, +DEFAULT-TYPE-SIZE+).  RELATIVE-NUMBER-DRAW draws within that window."
+A missing endpoint lies the farthest reach away: 2^+WIDE-DRAW-BITS+ from zero, or
+from the given endpoint the larger of that and eight times max(|endpoint|,
++DEFAULT-TYPE-SIZE+).  RELATIVE-NUMBER-DRAW draws within that window."
   (let ((widest (ash 1 +wide-draw-bits+)))
     (flet ((reach (bound)
              (max widest (* (ash 1 +one-sided-doublings+)
                             (max (abs bound) +default-type-size+)))))
-      (values (or lower (if upper (- upper (reach upper)) (- +default-type-size+)))
-              (or upper (if lower (+ lower (reach lower)) +default-type-size+))))))
+      (values (or lower (if upper (- upper (reach upper)) (- widest)))
+              (or upper (if lower (+ lower (reach lower)) widest))))))
 
 (defclass shrinking-number-generator (generator)
@@ -186,8 +192,8 @@
 
 FIRST and LAST delimit the window RELATIVE-NUMERIC-BOUNDS gives LOWER and UPPER,
-after any rounding into a number format.  Two bounds, or none, draw across the
-whole window.  One bound draws within its ONE-SIDED-REACH, anchored at that bound
-and limited to the window, so a window that its number format cuts short is still
-drawn evenly rather than piling up on its far end."
+after any rounding into a number format.  Two bounds draw across the whole window.
+One bound draws within its ONE-SIDED-REACH, anchored at that bound and limited to
+the window, so a window that its number format cuts short is still drawn evenly
+rather than piling up on its far end.  No bound draws within UNBOUNDED-REACH of zero."
   (let ((width (- last first)))
     (flet ((reach (bound)
@@ -196,8 +202,11 @@
       (cond ((and lower (null upper)) (lambda () (+ first (reach lower))))
             ((and upper (null lower)) (lambda () (- last (reach upper))))
-            (t (lambda () (+ first (* (interval-fraction) width))))))))
+            ((and lower upper) (lambda () (+ first (* (interval-fraction) width))))
+            (t (lambda ()
+                 (* (1- (* 2 (interval-fraction))) (unbounded-reach +default-type-size+))))))))
 
 (defun rational-range-generator (lower upper spec)
-  "Generate exact rationals, using small numerators and denominators by default."
+  "Generate exact rationals between LOWER and UPPER, either of which may be NIL.
+Without bounds the denominator is 1 to 10 and the numerator follows UNBOUNDED-REACH."
   (let ((lower (and lower (exact-float-endpoint lower spec)))
         (upper (and upper (exact-float-endpoint upper spec))))
@@ -208,6 +217,8 @@
              (multiple-value-bind (start end) (relative-numeric-bounds lower upper)
                (relative-number-draw lower upper start end))
-             (lambda () (/ (- (random (1+ (* 2 +default-type-size+))) +default-type-size+)
-                           (1+ (random +default-type-size+)))))
+             (lambda ()
+               (let ((reach (unbounded-reach +default-type-size+)))
+                 (/ (- (random (1+ (* 2 reach))) reach)
+                    (1+ (random +default-type-size+))))))
          lower upper))))
 
```

- [ ] **Step 4: Use it for integers, fixnums and reals**

A fixnum range whose two bounds are both open must take the new branch. Without it, the wider window of `relative-numeric-bounds` would be drawn evenly and small values would disappear.

```diff
--- a/src/backends/check-it-generators.lisp
+++ b/src/backends/check-it-generators.lisp
@@ -15,5 +15,5 @@
                 #:+default-type-size+ #:relative-numeric-bounds #:float-range-generator
                 #:rational-range-generator #:make-shrinking-number-generator
-                #:one-sided-reach)
+                #:one-sided-reach #:unbounded-reach)
   (:import-from #:check-it
                 #:generator
@@ -481,6 +481,23 @@
   (cached-value generator))
 
+(defclass zero-centred-integer-generator (generator)
+  ((span :initarg :span :initform nil :reader zero-centred-span))
+  (:documentation "Draw integers of either sign within UNBOUNDED-REACH of zero.
+The ordinary reach is SPAN, or CHECK-IT:*SIZE* without one."))
+
+(defmethod generate ((generator zero-centred-integer-generator))
+  "Draw a reach for this value, then an integer no farther than that from zero."
+  (let ((reach (unbounded-reach (or (zero-centred-span generator) *size*))))
+    (- (random (1+ (* 2 reach))) reach)))
+
+(defmethod regenerate ((generator zero-centred-integer-generator))
+  (cached-value generator))
+
+(defmethod shrink ((generator zero-centred-integer-generator) test)
+  "Search towards zero for the integer of least magnitude that still fails TEST."
+  (setf (cached-value generator) (shrink (cached-value generator) test)))
+
 (defun default-fixnum-generator ()
-  "Draw small fixnums regardless of how large the other arguments in a run are."
+  "Draw the fixnums within 10 that fill a collection whose elements are not declared."
   (make-instance 'int-generator :lower-limit (- +default-type-size+)
                                 :upper-limit +default-type-size+))
@@ -494,8 +511,8 @@
       (t
        (case type
-         (integer (make-instance 'int-generator))
+         (integer (make-instance 'zero-centred-integer-generator))
          (real (real-range-generator '* '* spec))
          (rational (rational-range-generator nil nil spec))
-         (fixnum (default-fixnum-generator))
+         (fixnum (make-instance 'zero-centred-integer-generator :span +default-type-size+))
          (character (make-instance 'char-generator))
          (string (make-instance 'string-generator))
@@ -655,5 +672,5 @@
     and * /UPPER its mirror image, so a bound far from zero still yields values
     that differ and a range that contains zero yields both signs;
-  - * / *: [-1, 1) of *SIZE*, as check-it's own unbounded REAL draws.
+  - * / *: [-1, 1) of the UNBOUNDED-REACH of *SIZE*.
 A real range draws without raising *SIZE*, so it neither needs nor inflates the
 size other generators see.  A bound or width beyond double-float range cannot be
@@ -674,5 +691,5 @@
     (cond
       ((and (eq lower '*) (eq upper '*))
-       (shrinkable (scaled-real-generator 0 (lambda () *size*) :symmetric-p t)))
+       (shrinkable (scaled-real-generator 0 (lambda () (unbounded-reach *size*)) :symmetric-p t)))
       ((eq upper '*)
        (shrinkable (scaled-real-generator lower (one-sided-reach lower) :minimum lower)))
@@ -744,4 +761,6 @@
                   :reason "no fixnum lies between the range's endpoints"))
           ((= minimum maximum) minimum)
+          ((not (or lower upper))
+           (make-instance 'zero-centred-integer-generator :span +default-type-size+))
           ((and lower (null upper)) (one-sided minimum 1 lower))
           ((and upper (null lower)) (one-sided maximum -1 upper))
@@ -784,5 +803,6 @@
       (case base-type
         (integer
-         (cond ((and (null lower) (null upper)) (make-instance 'int-generator))
+         (cond ((and (null lower) (null upper))
+                (make-instance 'zero-centred-integer-generator))
                ((null upper)
                 (make-instance 'one-sided-integer-generator :bound lower :direction 1))
```

- [ ] **Step 5: Update the tests that state the old sizes**

The neighbouring `integer` in `check-it-test.lisp` may reach 2^14. It must still not follow the 1000000 beside it. Seed 42 now draws 9 and 1724 in the timeout test.

```diff
--- a/tests/backends/check-it-test.lisp
+++ b/tests/backends/check-it-test.lisp
@@ -271,5 +271,5 @@
               (sample (normalize-spec-form '(range integer * -1000000)) :count 50 :seed 1))))
   (testing "a one-sided range does not widen a neighbouring unconstrained integer"
-    (ok (every (lambda (pair) (<= (abs (second pair)) 1000))
+    (ok (every (lambda (pair) (<= (abs (second pair)) 16384))
                (sample (normalize-spec-form '(tuple (range integer 1000000 *) integer))
                        :count 50 :seed 1))))
```

```diff
--- a/tests/backends/type-generator-test.lisp
+++ b/tests/backends/type-generator-test.lisp
@@ -28,5 +28,5 @@
           (rational (ok (some (lambda (value) (not (integerp value))) draws)))
           ((list vector) (ok (every (lambda (value) (<= (length value) 20)) draws)))
-          ((float fixnum) (ok (every (lambda (value) (<= (abs value) 100)) draws)))))))
+          ((float fixnum) (ok (every (lambda (value) (<= (abs value) 16384)) draws)))))))
   (testing "a neighbouring wide integer range does not make a default fixnum or float invalid"
     (let* ((spec (normalize-spec-form
@@ -34,6 +34,6 @@
            (draws (sample spec :count 12 :seed 26)))
       (ok (every (lambda (value) (validp spec value)) draws))
-      (ok (every (lambda (value) (<= (abs (second value)) 100)) draws))
-      (ok (every (lambda (value) (<= (abs (third value)) 100)) draws)))))
+      (ok (every (lambda (value) (<= (abs (second value)) 16384)) draws))
+      (ok (every (lambda (value) (<= (abs (third value)) 16384)) draws)))))
 
 (deftest interval-types-fold-their-bounds
```

```diff
--- a/tests/time-limits-test.lisp
+++ b/tests/time-limits-test.lisp
@@ -116,6 +116,6 @@
       (ok (equal '(:limit :run :trial 1 :phase :shrinking) (getf data :timeout)))
       (ok (eq :used (getf data :shrunk-outcome)))
-      (ok (equal '(left -4 right 9) (getf data :counterexample)))
-      (ok (equal '(left -2 right 9) (getf data :shrunk-counterexample))))))
+      (ok (equal '(left 9 right 1724) (getf data :counterexample)))
+      (ok (equal '(left 4 right 1724) (getf data :shrunk-counterexample))))))
 
 #+(and sbcl sb-thread)
```

- [ ] **Step 6: Run the tests and see them pass**

Run: `run-tests` with `{"system": "cl-spec/tests/backends/unbounded-number-test"}`, then `{"system": "cl-spec/tests"}`
Expected: PASS for both. The full suite lists one more suite than before.

- [ ] **Step 7: Commit**

```bash
git add src/backends/check-it-numbers.lisp src/backends/check-it-generators.lisp tests.lisp \
  tests/backends/unbounded-number-test.lisp tests/backends/type-generator-test.lisp \
  tests/backends/check-it-test.lisp tests/time-limits-test.lisp
git commit -m "generator: reach 2^14 from zero in numeric domains without bounds" -m "Refs #255." -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

### Task 3: Documentation and release checks

**Files:**
- Modify: `docs/cl-spec-specification-v0.2-draft.md:1228-1236`, `README.md` (Known limitations), `docs/tutorial.ja.md` and `docs/tutorial.md` (end of chapter 3), `CHANGELOG.md`

**Interfaces:**
- Consumes: the behavior of Tasks 1 and 2.

- [ ] **Step 1: State the rule in the specification**

Replace the text from `片側が無制限の区間（` through `片側が無制限の整数区間で見つかった反例は、区間内を0に向かう二分探索で縮小する。` with:

```text
片側が無制限の区間（`(range integer 50 *)`、`(range real * -100)`など）は、有限の端点から
幅`r`以内の値を一様に引く。`S`を`max(|端点|, check-it:*size*)`とすると、4回に3回は`r`を
`S`・`2S`・`4S`・`8S`から等確率で選ぶ。残りの1回は大きい抽選で、`r`を2^1から2^14（16384）までの
2の累乗から等確率で選ぶ。このため端点が0に近くても、桁の大きい値を少しずつ引く。`8S`が
2^14以上の区間は、もともとそこまで届くので大きい抽選をしない。端点が0から遠くても値は端点
1つに潰れず、端点の大きさに比例して散らばる。0を含む区間は正負の両方を生成する。
端点のない`integer`・`fixnum`・`real`・`rational`・浮動小数点型は、4回に3回は0から
`check-it:*size*`以内、残りの1回は同じ大きい抽選の幅以内の値を正負の両側から引く。
`rational`の分母は1から10に限り、分子だけを広げる。`fixnum`・`rational`・浮動小数点型
（`(type (single-float 100.0 *))`やANDの数値foldで得たものを含む）は、`check-it:*size*`の
代わりに固定値10を使い、その型で表せる範囲を超えない。
2^14を超える値が必要な契約は、`(range integer 0 1000000)`のように上限を書く。両端が有限な
区間は全体から一様に引くため、小さい値は固定例で補う。
片側または両側が無制限の整数で見つかった反例は、区間内を0に向かう二分探索で縮小する。
```

- [ ] **Step 2: Say how large default inputs are in the README**

In "Known limitations", replace the sentence `With neither endpoint specified, rational generation uses small numerators and denominators.` with `With neither endpoint specified, rational generation uses denominators up to 10.` and insert this item before the item that starts with "With neither endpoint specified":

```markdown
- A numeric domain with an open end, such as `integer` or `(range integer 0 *)`,
  draws mostly small values. About one draw in four is wider, up to 16384 from
  the bound, or from zero without a bound. A fault that needs a larger input can
  pass. Declare the largest input that the function supports, for example
  `(range integer 0 1000000)`. That range draws evenly across its width, so add
  small inputs as fixed examples.
```

- [ ] **Step 3: Say it in the tutorials**

In `docs/tutorial.ja.md`, insert after the paragraph that ends with `見ます）。` in chapter 3:

```markdown
生成される数値の大きさにも限りがあります。`integer` や `(range integer 0 *)` のように端が
開いた範囲では、主に小さい値を引き、およそ 4 回に 1 回は最大 16384 まで幅を広げます。
それより大きい値で試すには、`(range integer 0 1000000)` のように上限を書きます。
```

In `docs/tutorial.md`, insert after the paragraph that ends with `(chapter 8 shows a real example).`:

```markdown
Generated numbers are limited in size too. A range with an open end, such as `integer`
or `(range integer 0 *)`, draws mostly small values and widens about one draw in four,
up to 16384. To try larger values, declare an upper bound, as in
`(range integer 0 1000000)`.
```

- [ ] **Step 4: Add the changelog entry**

Insert above `## v1.4.1` in `CHANGELOG.md`:

```markdown
## Unreleased

- Draw larger numbers from open numeric domains. `(range integer 0 *)` never
  exceeded 80 and `integer` never exceeded 10, so a function that breaks at 100
  passed with every seed. About one draw in four now widens to a power of two, up
  to 16384 from the bound, or from zero without a bound. The rest are as small as
  before. This covers `integer`, `fixnum`, `real`, `rational`, the float types
  and their one-sided ranges. Integer counterexamples still shrink to the
  smallest failing value.
  [Issue #255](https://github.com/masatoi/cl-spec/issues/255)

### Upgrading from 1.4.1

- The same seed draws different inputs for these domains, and for any argument
  drawn after one of them. Ranges with two finite bounds and one-sided ranges
  whose bound is 2048 or more from zero draw as before on their own. Saved
  counterexamples store their input and can still be rechecked.
- A check that passed can now fail, run longer or reject more inputs in `:pre`.
  If the function supports only smaller inputs, declare its upper bound, for
  example `(range integer 0 1000)`.
- Real and float counterexamples are simplified but not searched for a threshold,
  so they can be larger than before.
```

- [ ] **Step 5: Run every check**

Run these independently, in parallel where possible:

- `run-tests` on `cl-spec/tests` and on `cl-spec/eval/function-mutations-test` (framework `rove`). Expected: PASS.
- `mallet main.lisp tests.lisp src/*.lisp src/*/*.lisp tests/*.lisp tests/*/*.lisp`. Expected: no finding that `main` does not have.
- In a fresh process with an empty `XDG_CACHE_HOME`: `ros run -- --non-interactive --eval '(asdf:compile-system :cl-spec :force :all)' --eval '(asdf:compile-system :cl-spec/check-it :force :all)'`. Expected: no warning from a file under `src/`.
- The full suite on SBCL 2.1.10: `ros -L sbcl-bin/2.1.10 run`, with its own `XDG_CACHE_HOME`. Expected: PASS.
- The cl-gbdt contracts, `cl-gbdt/tests/specs/checks`, against this checkout. Expected: PASS. Do not modify that project.
- `git diff --check`.

- [ ] **Step 6: Commit**

```bash
git add docs/cl-spec-specification-v0.2-draft.md README.md docs/tutorial.ja.md docs/tutorial.md CHANGELOG.md
git commit -m "docs: describe the size of draws from open numeric domains" -m "Refs #255." -m "Co-Authored-By: Claude Opus 5.6 <noreply@anthropic.com>"
```

---

## Outside this plan

- **#259** (`check-function` returns no result when the target exhausts the stack) needs its own design and plan. The design asks for it in the same v1.5.0 release, before this change ships.
- A threshold search for real and float counterexamples needs a separate issue.

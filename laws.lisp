;;;; laws.lisp

(defpackage #:cl-spec/laws
  (:use #:cl)
  (:import-from #:cl-spec/src/utils/value-snapshot #:snapshot-value)
  (:export #:idempotent-p #:associative-p #:commutative-p
           #:left-identity-p #:right-identity-p #:monotonic-p
           #:round-trip-p #:equivalence-p #:deterministic-p
           #:effect-idempotent-p #:preserves-observation-p #:preserves-invariant-p
           #:allowed-transition-p))

(in-package #:cl-spec/laws)

(defun idempotent-p (function input &key (test #'equal))
  "Compare one and two applications of unary FUNCTION to a pure input."
  (let ((once (funcall function input)))
    (funcall test once (funcall function once))))

(defun associative-p (operation x y z &key (test #'equal))
  "Check both bracketings of binary OPERATION at X, Y and Z."
  (funcall test
           (funcall operation (funcall operation x y) z)
           (funcall operation x (funcall operation y z))))

(defun commutative-p (operation x y &key (test #'equal))
  "Compare binary OPERATION at X, Y and at Y, X."
  (funcall test (funcall operation x y) (funcall operation y x)))

(defun left-identity-p (operation identity input &key (test #'equal))
  "Check that IDENTITY on the left leaves INPUT unchanged under OPERATION."
  (funcall test input (funcall operation identity input)))

(defun right-identity-p (operation identity input &key (test #'equal))
  "Check that IDENTITY on the right leaves INPUT unchanged under OPERATION."
  (funcall test input (funcall operation input identity)))

(defun monotonic-p (function x y input-order output-order)
  "Check that INPUT-ORDER at X and Y implies OUTPUT-ORDER at their images.
Generate ordered inputs to exercise the consequent on every trial."
  (or (not (funcall input-order x y))
      (funcall output-order (funcall function x) (funcall function y))))

(defun round-trip-p (encode decode input &key (test #'equal))
  "Check that decoding the encoding of INPUT recovers INPUT under TEST.
Exchange ENCODE and DECODE to check the other direction on its own domain."
  (funcall test input (funcall decode (funcall encode input))))

(defun equivalence-p (relation x y z)
  "Check reflexivity, symmetry and transitivity of RELATION on the given triple."
  (and (funcall relation x x)
       (funcall relation y y)
       (funcall relation z z)
       (let ((xy (not (null (funcall relation x y))))
             (yz (not (null (funcall relation y z))))
             (xz (not (null (funcall relation x z)))))
         (and (eq xy (not (null (funcall relation y x))))
              (eq yz (not (null (funcall relation z y))))
              (eq xz (not (null (funcall relation z x))))
              (or (not xy) (eq yz xz))
              (or (not yz) (eq xy xz))
              (or (not xz) (eq xy yz))))))

(defun snapshot-equal-value (value)
  ;; EQUAL compares other arrays by identity, including when nested in a cons.
  (snapshot-value value :copy-array-p (lambda (array)
                                      (or (stringp array) (bit-vector-p array)))))

(defun deterministic-p (function arguments
                        &key (test 'equal)
                          (observe (if (or (eq test 'equal) (eq test (symbol-function 'equal)))
                                       #'snapshot-equal-value
                                       #'identity)))
  "Compare observations of two calls to FUNCTION with the same ARGUMENTS.
OBSERVE receives each primary result immediately after its call. EQUAL comparisons
default to snapshots of conses, strings and bit vectors. Other tests default to raw
results. Supply an independent observation for mutable content beyond those snapshots,
or use IDENTITY when the comparison should see the original objects."
  (let ((first-observation (funcall observe (apply function arguments))))
    (funcall test first-observation (funcall observe (apply function arguments)))))

(defun effect-idempotent-p (attempt observe first-effect-p repeat-result-p
                            &key (test #'equal))
  "Check a successful first effect and one sequential repetition in the same state.
OBSERVE returns independent snapshots. FIRST-EFFECT-P receives the initial snapshot,
the snapshot after the first ATTEMPT, and its result. REPEAT-RESULT-P receives the
second result. TEST compares both final snapshots. The caller owns trial isolation."
  (let ((before (funcall observe))
        (first-result (funcall attempt))
        (once (funcall observe)))
    (and (funcall first-effect-p before once first-result)
         (let ((repeat-result (funcall attempt))
               (twice (funcall observe)))
           (and (funcall repeat-result-p repeat-result)
                (funcall test once twice))))))

(defun preserves-observation-p (attempt observe outcome-p &key (test #'equal))
  "Check the expected outcome and unchanged independent snapshots of one observation."
  (let ((before (funcall observe))
        (result (funcall attempt))
        (after (funcall observe)))
    (and (funcall outcome-p result) (funcall test before after))))

(defun preserves-invariant-p (attempt invariant-p outcome-p)
  "Check INVARIANT-P on both sides of one ATTEMPT with the expected outcome."
  (and (funcall invariant-p)
       (funcall outcome-p (funcall attempt))
       (funcall invariant-p)))

(defun allowed-transition-p (attempt observe allowed-p)
  "Check ALLOWED-P on an independent before snapshot, after snapshot and outcome."
  (let ((before (funcall observe))
        (result (funcall attempt))
        (after (funcall observe)))
    (funcall allowed-p before after result)))

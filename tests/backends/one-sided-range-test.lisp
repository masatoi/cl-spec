;;;; tests/backends/one-sided-range-test.lisp
;;;;
;;;; A numeric range with one open end draws from a span anchored at its finite
;;;; bound.  Three draws in four reach S = max(|bound|, CHECK-IT:*SIZE*) times 1, 2,
;;;; 4 or 8, so draws stay dense near the bound.  One draw in four is wide and reaches
;;;; up to 2^14 = 16384 from the bound, however small S is.  A range that already
;;;; reaches that far, at S = 2048 and above, has no wide draws.

(defpackage #:cl-spec/tests/backends/one-sided-range-test
  (:use #:cl)
  (:import-from #:rove
                #:deftest #:testing #:ok)
  (:import-from #:cl-spec/src/generator
                #:sample)
  (:import-from #:cl-spec/src/backends/check-it)
  (:import-from #:cl-spec/src/normalize
                #:normalize-spec-form)
  (:import-from #:cl-spec/src/validator
                #:validp)
  (:import-from #:cl-spec/src/registry
                #:*registry*
                #:make-hash-table-registry)
  (:import-from #:cl-spec/src/dsl
                #:defproperty
                #:defspec-function)
  (:import-from #:cl-spec/src/function-spec
                #:check-function)
  (:import-from #:cl-spec/src/property-runner
                #:run-property
                #:result-data))

(in-package #:cl-spec/tests/backends/one-sided-range-test)

(defun draws (form &key (count 400) (seed 2026))
  "Return COUNT values SAMPLE draws from the spec FORM with SEED."
  (sample (normalize-spec-form form) :count count :seed seed))

(deftest one-sided-ranges-containing-zero-reach-the-other-sign
  (dolist (row '(((range integer -100 *) plusp)
                 ((range integer * 100) minusp)
                 ((type (integer * 100)) minusp)
                 ((and (type fixnum) (range integer -100 *)) plusp)
                 ((range real -100 *) plusp)
                 ((range real * 100) minusp)
                 ((and (type rational) (range real -100 *)) plusp)
                 ((type (single-float -100.0 *)) plusp)
                 ((type (double-float * 100d0)) minusp)))
    (destructuring-bind (form other-sign-p) row
      (testing (format nil "~S draws a value on the far side of zero" form)
        (let ((spec (normalize-spec-form form))
              (values (draws form)))
          (ok (every (lambda (value) (validp spec value)) values))
          (ok (some other-sign-p values)))))))

(defparameter *open-domains*
  '(((range integer 0 *) 0) ((range integer * 0) 0) ((range integer 1 *) 1)
    ((type (integer 0 *)) 0) ((and integer (range real 0 *)) 0)
    ((range integer 100 *) 100) ((range integer * -100) -100)
    ((and (type fixnum) (range integer 0 *)) 0)
    ((and (type fixnum) (range integer 100 *)) 100)
    ((range real 0 *) 0) ((range real 100 *) 100) ((range real * -100) -100)
    ((and (type rational) (range real 0 *)) 0)
    ((and (type rational) (range real 100 *)) 100)
    ((type (single-float 0.0 *)) 0) ((type (single-float 100.0 *)) 100)
    ((type (double-float * -100d0)) -100))
  "One-sided domains whose draws reach 2^14 from the bound paired with each.")

(deftest one-sided-ranges-stay-dense-near-the-bound-and-reach-far-from-it
  (dolist (row *open-domains*)
    (destructuring-bind (form bound) row
      (testing (format nil "~S draws near its bound and up to 2^14 from it" form)
        (let* ((spec (normalize-spec-form form))
               (values (draws form :count 1000))
               (found (mapcar (lambda (value) (abs (- value bound))) values))
               (span (max 10 (abs bound))))
          (ok (every (lambda (value) (validp spec value)) values))
          (ok (every (lambda (distance) (<= distance 16384)) found))
          (ok (some (lambda (distance) (< 1000 distance)) found))
          (ok (some (lambda (distance) (< 8192 distance)) found))
          ;; An ordinary draw lands within one span with probability
          ;; (1 + 1/2 + 1/4 + 1/8) / 4 = 0.47, and three draws in four are ordinary.
          (ok (< 350 (count-if (lambda (distance) (<= distance span)) found) 600)))))))

(deftest ranges-that-already-reach-far-keep-their-draws
  ;; These are the draws of v1.4.1. A wide draw here would shorten the reach, and would
  ;; collapse onto the bound where neighbouring floats are farther apart than 2^14.
  (loop for (form expected) in '(((range integer 2048 *) (2283 3144 13003 4943 2192 4845))
                                 ((range integer * -1000000)
                                  (-1491755 -1791624 -6030793 -5267653))
                                 ((range integer 3 9) (8 6 7 3 4 6)))
        do (testing (format nil "~S draws as it did in v1.4.1" form)
             (ok (equal expected (draws form :count (length expected) :seed 1)))))
  (testing "a float range far from zero does not pile up on its bound"
    (let ((values (draws '(type (single-float 1e20 *)) :count 1000)))
      (ok (< (count 1e20 values) 10)))))

(deftest one-sided-ranges-near-a-format-limit-stay-representable
  (testing "a single-float bound near the largest single-float does not pile up on it"
    (let ((values (draws '(type (single-float 3e38 *)) :count 2000)))
      (ok (every (lambda (value) (and (typep value 'single-float) (<= 3e38 value))) values))
      (ok (< (count most-positive-single-float values) 100))))
  (testing "a fixnum bound near the largest fixnum yields fixnums above it"
    (let ((bound (- most-positive-fixnum 900)))
      (ok (every (lambda (value) (and (typep value 'fixnum) (<= bound value)))
                 (draws `(and (type fixnum) (range integer ,bound *)))))))
  (testing "a real bound near the double-float limit crosses zero without overflowing"
    (let ((values (draws '(range real -1.7d308 *))))
      (ok (every (lambda (value) (<= -1.7d308 value)) values))
      (ok (some #'plusp values)))))

(defun positive-only-fault (n)
  "Return N, except that a positive N comes back one too large."
  (if (plusp n) (1+ n) n))

(deftest a-fault-on-the-far-side-of-zero-is-found
  (let ((*registry* (make-hash-table-registry)))
    (defspec-function positive-only-fault
      (:args (n (range integer -100 *)))
      (:returns integer)
      (:post (= result n)))
    (dolist (seed '(1 2 3 4))
      (testing (format nil "seed ~D reports the fault and shrinks it to 1" seed)
        (let ((data (result-data (check-function 'positive-only-fault :trials 100 :seed seed))))
          (ok (eq :failed (getf data :status)))
          (ok (equal '(n 1) (getf data :shrunk-counterexample))))))))

(defun shrunk-argument (property seed)
  "Run PROPERTY with SEED and return its status and the final value of its one argument."
  (let ((data (result-data (run-property property :seed seed))))
    (values (getf data :status)
            (second (or (getf data :shrunk-counterexample) (getf data :counterexample))))))

(deftest one-sided-integer-failures-shrink-to-the-least-magnitude
  (let ((*registry* (make-hash-table-registry)))
    (defproperty below-700-above-a-bound ((n (range integer 100 *)))
      (:trials (:normal 300))
      (< n 700))
    (defproperty within-50-above-a-bound ((n (range integer -100 *)))
      (:trials (:normal 100))
      (< (abs n) 50))
    (defproperty within-50-below-a-bound ((n (range integer * 100)))
      (:trials (:normal 100))
      (< (abs n) 50))
    (defproperty within-50-among-fixnums ((n (and (type fixnum) (range integer -100 *))))
      (:trials (:normal 100))
      (< (abs n) 50))
    (defproperty never-above-a-bound ((n (range integer 100 *)))
      (:trials (:normal 10))
      (null n))
    (defproperty never-below-a-bound ((n (range integer * -100)))
      (:trials (:normal 10))
      (null n))
    (dolist (row '((below-700-above-a-bound 700)
                   (within-50-above-a-bound 50)
                   (within-50-below-a-bound 50)
                   (within-50-among-fixnums 50)
                   (never-above-a-bound 100)
                   (never-below-a-bound 100)))
      (destructuring-bind (property magnitude) row
        (testing (format nil "~S shrinks to a magnitude of ~D for seeds 1 to 8" property magnitude)
          (dolist (seed '(1 2 3 4 5 6 7 8))
            (multiple-value-bind (status value) (shrunk-argument property seed)
              (ok (eq :failed status))
              (ok (eql magnitude (abs value))))))))))

(defun discount (total)
  "Return TOTAL, except that a total of 100 or more comes back as -1."
  (if (>= total 100) -1 total))

(deftest a-fault-far-from-a-bound-at-zero-is-found-and-shrunk-to-its-threshold
  (let ((*registry* (make-hash-table-registry)))
    (defspec-function discount
      (:args (total (range integer 0 *)))
      (:returns (range integer 0 *)))
    (testing "every seed from 0 to 19 reports 100 at the default number of trials"
      (loop for seed from 0 below 20
            for data = (result-data (check-function 'discount :seed seed))
            do (ok (eq :failed (getf data :status)))
               (ok (equal 100 (second (or (getf data :shrunk-counterexample)
                                          (getf data :counterexample)))))))))

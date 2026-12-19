;;;; tests/backends/one-sided-range-test.lisp
;;;;
;;;; A numeric range with one open end draws from a span anchored at its finite
;;;; bound.  The span is max(|bound|, CHECK-IT:*SIZE*) times a factor of 1, 2, 4
;;;; or 8, each equally likely, so draws stay dense near the bound and still
;;;; reach the far side of zero and values several spans away.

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

(defun distances (form bound &key (count 400))
  "Return how far each of COUNT draws from FORM lies from BOUND."
  (mapcar (lambda (value) (abs (- value bound))) (draws form :count count)))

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

(deftest one-sided-ranges-spread-over-eight-spans
  ;; A bound at 100 or -100 has a span of 100, so the widest window ends 800 away.
  (dolist (row '(((range integer 100 *) 100)
                 ((range integer * -100) -100)
                 ((and (type fixnum) (range integer 100 *)) 100)
                 ((range real 100 *) 100)
                 ((range real * -100) -100)
                 ((and (type rational) (range real 100 *)) 100)
                 ((type (single-float 100.0 *)) 100)
                 ((type (double-float * -100d0)) -100)))
    (destructuring-bind (form bound) row
      (testing (format nil "~S draws near its bound and up to eight spans away" form)
        (let ((spec (normalize-spec-form form))
              (found (distances form bound)))
          (ok (every (lambda (value) (validp spec value)) (draws form)))
          (ok (every (lambda (distance) (<= 0 distance 800)) found))
          (ok (some (lambda (distance) (<= distance 100)) found))
          (ok (some (lambda (distance) (< 100 distance 200)) found))
          (ok (some (lambda (distance) (< 200 distance 400)) found))
          (ok (some (lambda (distance) (< 400 distance)) found)))))))

(deftest about-half-of-the-draws-stay-within-one-span
  ;; The factors 1, 2, 4 and 8 are equally likely, so a draw lands within one
  ;; span of its bound with probability (1 + 1/2 + 1/4 + 1/8) / 4 = 0.47.
  (dolist (form '((range integer 100 *) (range real 100 *) (type (single-float 100.0 *))))
    (testing (format nil "~S keeps between 40% and 54% of 2000 draws within 100 of its bound" form)
      (let ((near (count-if (lambda (distance) (<= distance 100))
                            (distances form 100 :count 2000))))
        (ok (< 800 near 1080))))))

(deftest one-sided-ranges-bounded-at-zero-follow-the-size
  ;; A bound at zero has the span of CHECK-IT:*SIZE*, which is 10 by default.
  (dolist (row '(((range integer 0 *) 1) ((range integer * 0) -1) ((range real 0 *) 1)))
    (destructuring-bind (form direction) row
      (testing (format nil "~S draws up to 80 away from zero" form)
        (let ((offsets (mapcar (lambda (value) (* direction value)) (draws form))))
          (ok (every (lambda (offset) (<= 0 offset 80)) offsets))
          (ok (some (lambda (offset) (< 40 offset)) offsets)))))))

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

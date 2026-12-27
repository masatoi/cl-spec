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

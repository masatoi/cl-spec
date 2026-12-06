;;;; specs/backends/check-it.lisp

(defpackage #:cl-spec/specs/backends/check-it
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-custom-shrink-properties))

(in-package #:cl-spec/specs)

(defvar *self-shrink-target-inputs* nil
  "The ordered target inputs of the current shrink-search fixture, newest first.")

(defun self-shrink-value (value)
  "Record the call and return VALUE."
  (push value *self-shrink-target-inputs*)
  value)

(defun cl-spec/specs/backends/check-it:register-custom-shrink-properties ()
  "Register laws for the bundled backend's scripted custom shrink search."
  (defproperty custom-shrink-search-honors-identity-and-budget ((seed (range integer 0 100000)))
    "A custom search consumes the candidate budget and retains the same failure in order."
    (:about cl-spec:check-function cl-spec:property-result-shrink-report
            cl-spec:property-result-counterexample cl-spec:property-result-shrunk-counterexample)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
          (draws 0)
          (shrinker-inputs nil))
      (defgenerator self-shrink-arguments ()
        (:shrink (arguments)
          (let ((value (first arguments)))
            (push value shrinker-inputs)
            (case value
              (30 '((:outside) (30) (0) (1) (20) (25)))
              (20 '((30) (10)))
              (10 '((0))))))
        (incf draws)
        (list 30))
      (defspec-function self-shrink-value
        (:args (value (range integer 0 30)))
        (:args-generator self-shrink-arguments)
        (:cases
         (:zero (:when (zerop value)) (:returns integer))
         (:one (:when (= value 1)) (:returns (member 0)))
         (:above-one (:when (> value 1)) (:returns integer) (:post (< result 10)))))
      (loop for (budget candidates termination retained target-inputs shrink-inputs) in
            '((0 0 :budget-exhausted nil (30) nil)
              (5 5 :budget-exhausted nil (30) (30))
              (6 6 :budget-exhausted 20 (30 0 1 20) (30 20))
              (10 8 :exhausted 10 (30 0 1 20 10) (30 20 10)))
            always
            (let ((*self-shrink-target-inputs* nil))
              (setf draws 0 shrinker-inputs nil)
              (let* ((run (cl-spec:check-function 'self-shrink-value :trials 1 :seed seed
                                                  :options (list :shrink-budget budget)))
                     (report (cl-spec:property-result-shrink-report run)))
                (and (eq :failed (cl-spec:property-result-status run))
                     (= 1 draws (cl-spec:property-result-trials run))
                     (equal '(value 30) (cl-spec:property-result-counterexample run))
                     (equal (and retained (list 'value retained))
                            (cl-spec:property-result-shrunk-counterexample run))
                     (equal target-inputs (reverse *self-shrink-target-inputs*))
                     (equal shrink-inputs (reverse shrinker-inputs))
                     (eql candidates (getf report :candidates))
                     (eql budget (getf report :budget))
                     (eq termination (getf report :termination)))))))))

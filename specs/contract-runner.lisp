;;;; specs/contract-runner.lisp

(defpackage #:cl-spec/specs/contract-runner
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-contract-suite-properties))

(in-package #:cl-spec/specs)

(defun self-suite-value (value)
  "Return VALUE so contract cases have a known outcome."
  value)

(defun cl-spec/specs/contract-runner:register-contract-suite-properties ()
  "Register laws for suite selection, result identity, and evidence verdicts."
  (defproperty suite-preserves-kind-seed-and-result ((seed (range integer 0 100000)))
    "A bare name selects both kinds and each seed gets one result per kind in order."
    (:about cl-spec:check-contracts)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (defspec-function self-suite-value
        (:args (value (member 0)))
        (:returns (member 0)))
      (defproperty self-suite-value ((value (member 0)))
        (:trials (:normal 2))
        (zerop value))
      (let* ((seeds (list (1+ seed) seed (+ seed 2)))
             (report (cl-spec:check-contracts :names '(self-suite-value) :seeds seeds :trials 1))
             (entries (getf report :entries)))
        (and (eq :contract-suite (getf report :record-kind))
             (eql 1 (getf report :schema-version))
             (eq :passed (getf report :status))
             (null (getf report :problems))
             (equal (loop for seed in seeds
                          append (list (list :function-spec seed 1) (list :property seed 2)))
                    (loop for entry in entries
                          for result = (getf entry :result)
                          collect (list (getf entry :kind) (getf result :seed)
                                        (getf result :trials))))
             (every (lambda (entry)
                      (let ((result (getf entry :result)))
                        (and (eq 'self-suite-value (getf entry :name))
                             (eq 'self-suite-value (getf result :name))
                             (eq (getf entry :kind) (getf result :entity-kind))
                             (equal (write-to-string (getf result :seed) :base 10 :radix nil)
                                    (getf entry :seed))
                             (eq :passed (getf entry :status))
                             (eq :passed (getf entry :verdict))
                             (eq :passed (getf result :status))
                             (eq :satisfied (getf (getf entry :assessment) :assessment)))))
                    entries)))))
  (defproperty suite-examples-do-not-supply-generated-evidence ((seed (range integer 0 100000)))
    "A passing example of an ungenerated case leaves the generated verdict insufficient."
    (:about cl-spec:check-contracts cl-spec:judge-contract-result)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (defgenerator suite-zero-arguments () (list 0))
      (defspec-function self-suite-value
        (:args (value (member 0 1)))
        (:args-generator suite-zero-arguments)
        (:cases
         (:zero (:when (zerop value)) (:returns (member 0)))
         (:one (:when (= value 1)) (:returns (member 1)))))
      (let* ((report (cl-spec:check-contracts
                      :names '((:function-spec self-suite-value)) :seeds (list seed)
                      :trials 2 :examples '((self-suite-value (1) :one))
                      :policy '(:policy-version 1
                                :requirements ((:kind :requested-trials-completed)))))
             (entries (getf report :entries))
             (examples (getf report :examples))
             (entry (first entries))
             (example (first examples))
             (assessment (getf entry :assessment)))
        (and (= 1 (length entries) (length examples))
             (eq :failed (getf report :status))
             (eq :passed (getf entry :status))
             (eq :failed (getf entry :verdict))
             (equal '(:one) (getf (getf (getf entry :result) :case-report) :never-called))
             (eq :insufficient (getf assessment :assessment))
             (equal '(:one) (mapcar (lambda (gap) (getf gap :case)) (getf assessment :gaps)))
             (equal '((:kind :evidence :status :insufficient)) (getf entry :problems))
             (eq :passed (getf example :status))
             (eq :passed (getf example :verdict))
             (eq :one (getf example :actual-case)))))))

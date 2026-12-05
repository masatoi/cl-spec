;;;; specs/coverage.lisp

(defpackage #:cl-spec/specs/coverage
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-coverage-specifications #:register-generated-coverage-properties))

(in-package #:cl-spec/specs)

(defun cl-spec/specs/coverage:register-coverage-specifications ()
  "Register coverage schema and projection contracts."
  (defspec-function cl-spec:coverage-schema
    "For fully described inputs, coverage retains the declaration digest and its completeness."
    (:args (contract fresh-fixture-contract-input))
    (:pre (cl-spec:definition-digest (cl-spec:function-spec-argument-schema contract)))
    (:returns (plist (:required (:schema-version (member 1))
                                (:record-kind (member :coverage-schema))
                                (:subject (plist (:required (:definition-digest (nullable string))
                                                            (:definition-digest-complete boolean))))
                                (:dimensions list) (:unexpanded list))))
    (:post (multiple-value-bind (digest complete) (cl-spec:definition-digest contract)
             (let ((subject (getf result :subject)))
               (and (equal digest (getf subject :definition-digest))
                    (eq complete (getf subject :definition-digest-complete)))))))
  (defspec-function cl-spec:coverage-data
    "A direct fixture retains either its opted-in measurements or its missing-measurement reason."
    (:args (observation fresh-fixture-result))
    (:returns (or (plist (:required (:availability (member :not-collected)) (:reason keyword)))
                  (plist (:required (:schema-version (member 1))
                                    (:record-kind (member :coverage-report))
                                    (:scope (member :single-call))
                                    (:trials (member 1)) (:dimensions list)))))
    (:post (equal (fixture-check-result-coverage observation) result))))

(defun cl-spec/specs/coverage:register-generated-coverage-properties ()
  "Register a check for ordinary-trial counts across coverage projections."
  (defproperty generated-coverage-counts-only-ordinary-trials ((seed (range integer 0 100000)))
    "A retained shrink may change the field's bucket while coverage still counts the original."
    (:about cl-spec:coverage-data cl-spec:result-data cl-spec:evidence-summary)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (defgenerator self-coverage-arguments ()
        (:shrink (arguments)
          (when (getf (first arguments) :memo)
            '((nil))))
        (list (list :memo 7)))
      (defspec-function identity
        (:args (payload (plist (:optional (:memo integer)) (:closed t))))
        (:args-generator self-coverage-arguments)
        (:pre t)
        (:returns integer))
      (let* ((run (cl-spec:check-function 'identity :trials 1 :seed seed
                                          :options '(:coverage (:mode :observe))))
             (report (cl-spec:coverage-data run))
             (dimensions (getf report :dimensions))
             (presence (first dimensions)))
        (and (eq :failed (cl-spec:property-result-status run))
             (= 1 (cl-spec:property-result-trials run))
             (equal '(payload (:memo 7)) (cl-spec:property-result-counterexample run))
             (equal '(payload nil) (cl-spec:property-result-shrunk-counterexample run))
             (eq :single-run (getf report :scope))
             (eq :complete (getf report :collection))
             (eql 1 (getf report :trials))
             (= 1 (length dimensions))
             (eq :field-presence (getf presence :kind))
             (loop for name in '(:generated :domain-valid :pre-admitted :target-observed :checked)
                   for stage = (find name (getf presence :stages)
                                     :key (lambda (row) (getf row :stage)))
                   for buckets = (getf stage :buckets)
                   always (and (eq :collected (getf stage :availability))
                               (eql 1 (getf stage :observed-trials))
                               (eql 1 (second (assoc :present buckets)))
                               (eql 0 (second (assoc :absent buckets)))))
             (equal report (getf (cl-spec:result-data run) :coverage))
             (equal report (getf (cl-spec:evidence-summary run) :coverage)))))))

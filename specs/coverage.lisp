;;;; specs/coverage.lisp

(defpackage #:cl-spec/specs/coverage
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-coverage-specifications))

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

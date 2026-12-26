;;;; specs/package.lisp

;;; Keep the declaration namespace shared by all specification modules.
;;; The nickname lets ASDF load this package before the public bundle.

(defpackage #:cl-spec/specs
  (:nicknames #:cl-spec/specs/package)
  (:use #:cl)
  (:import-from #:cl-spec/src/property #:trial-profile-p)
  (:import-from #:cl-spec/src/registry #:registry-find-spec #:registry-refusal-method-p)
  (:import-from #:cl-spec/src/resolve #:resolve-spec)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/state-machine #:state-machine-property #:command-trace-p)
  (:import-from #:cl-spec/src/execution
                #:same-value-p #:trial-observation-lifecycle #:trial-observation-call-evidence
                #:observation-failure-phase)
  (:import-from #:cl-spec/src/function-spec
                #:fixture-check-result-observation #:fixture-check-result-name
                #:fixture-check-result-coverage)
  (:import-from #:cl-spec/src/utils/artifact-values
                #:serialize-artifact-value #:deserialize-artifact-value #:artifact-value-error)
  (:import-from #:cl-spec/main
                #:compile-explainer
                #:compile-validator
                #:defgenerator
                #:defproperty
                #:defspec
                #:defspec-function
                #:explain-data
                #:find-spec
                #:judge-contract-result
                #:normalize-spec-form
                #:invalid-spec-form #:invalid-spec-form-reason
                #:properties-for
                #:semantic-data
                #:spec
                #:spec-data
                #:spec-kind
                #:spec-source-form
                #:spec-violation
                #:spec-violation-errors
                #:spec-violation-value
                #:validate
                #:validp)
  (:import-from #:cl-spec/self-generation-fixtures
                #:structured-generation-forms #:tagged-generation-form
                #:structured-counterexample-contracts #:retained-counterexample-valid-p
                #:generation-exhaustion-observations)
  (:import-from #:cl-spec/self-spec-fixtures
                #:*function-projection-expectations*
                #:*registration-scenario-kinds*
                #:*scripted-registration-scenarios*
                #:*scripted-state-inputs*
                #:*scripted-validate-inputs*
                #:*state-projection-expectations*
                #:*registry-constructor*
                #:*foreign-duplicate-name*
                #:function-projection-fixtures
                #:make-registry-under-test
                #:next-registration-scenario-kind
                #:registration-index-shape-p
                #:call-with-registration-frame
                #:registration-frame-allowed-keys
                #:registration-frame-arguments
                #:registration-frame-table
                #:registration-scenario-state-p
                #:registration-scenario-tags-p
                #:registration-scenario-targets-p
                #:self-registration-name
                #:self-state-observed-target
                #:*self-state-balance*
                #:*self-state-calls*
                #:*self-state-scenario*
                #:state-projection-fixtures
                #:validate-corpus-entry #:validation-reference-example)
  (:export #:register-instrumentation-specifications #:register-specifications
           #:contract-names #:property-names #:evidence-policy
           #:*registry-constructor* #:registry-implementation-p
           #:registry-conformance-names #:check-registry-implementation))

(in-package #:cl-spec/specs)

(defun contract-names ()
  "Return the public functions covered by this executable specification bundle."
  '(cl-spec:check-state-machine cl-spec:format-check-summary
    cl-spec:coverage-schema cl-spec:coverage-data cl-spec:evidence-summary cl-spec:assess-evidence
    cl-spec:check-fixture cl-spec:fixture-check-data validp validate explain-data compile-validator
    compile-explainer spec-data semantic-data normalize-spec-form
    cl-spec:deserialize-counterexample-artifact cl-spec:validate-definition
     cl-spec:custom-generator-shrinker cl-spec:trial-observation-outcome
     cl-spec:registry-register-property
     cl-spec:find-spec cl-spec:definition-digest
     cl-spec:schema-info cl-spec:make-hash-table-registry
     cl-spec:function-spec-data cl-spec:property-data cl-spec:definition-description
     cl-spec:property-call-arguments-p cl-spec:property-named-arguments
     cl-spec:property-argument-schema cl-spec:function-spec-argument-schema
     cl-spec:result-data cl-spec:observation-failure-p
     cl-spec:make-counterexample-artifact cl-spec:recheck-counterexample))

(defun property-names ()
  "Return the executable semantic laws in this specification bundle."
  '(normalization-is-idempotent normalization-preserves-source
    validation-and-explanation-agree compiled-validation-agrees
    validation-preserves-values-or-explains-refusal boolean-composition
    introspection-preserves-spec-semantics digest-details-agree-with-metadata
    rest-projection-agrees-with-target
    compiled-explanation-agrees explanation-rendering-projects-explain-data
    registry-round-trips-definitions registry-reverse-indexes-track-redefinition
    registry-clear-empties registry-queries-return-sorted-names
    registry-writes-replace-by-name registry-keys-are-symbols-not-names
    member-admits-exactly-its-values
    collection-validation-is-elementwise plist-error-paths-identify-the-field
    malformed-declarations-are-refused
    run-property-is-reproducible-from-its-seed
    failure-identities-match-reflexively counterexample-artifacts-round-trip
    collection-constraints-are-enforced
    generated-values-satisfy-their-specs retained-counterexamples-stay-valid
    artifact-values-restore-exactly tagged-unions-check-only-the-tagged-branch
    sample-reports-its-generation-request
    structured-retained-counterexamples-stay-valid
    tagged-generation-reaches-each-declared-branch
    generation-exhaustion-preserves-budget-evidence
    validate-cases-classify-admitted-and-refused
    registration-replacement-preserves-unrelated-indexes
    function-spec-projection-retains-declared-state
    result-projection-retains-state-evidence
    one-shot-check-reuses-the-single-trial-classifier
    one-shot-check-observes-a-named-case-and-state-once
    fixture-reconstruction-is-independent
    counter-machine-reports-first-dropped-increment
    suite-preserves-kind-seed-and-result
    suite-examples-do-not-supply-generated-evidence
    requirement-check-distinguishes-missing-specification-and-violation
    requirement-evidence-follows-policy-and-law-revision
    checkpoint-preserves-values-and-nonlocal-exits
    #+(and sbcl sb-thread) checkpoint-delivers-expired-clock-and-observes-cleanup
    custom-shrink-search-honors-identity-and-budget
    state-frames-report-only-forbidden-changes
    generated-coverage-counts-only-ordinary-trials
    integer-coverage-distinguishes-boundary-and-sign))

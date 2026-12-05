;;;; specs.lisp

(defpackage #:cl-spec/specs/registration
  (:use #:cl)
  (:import-from #:cl-spec/specs/package
                #:contract-names #:property-names #:evidence-policy
                #:register-specifications #:check-registry-implementation
                #:registry-conformance-names #:registry-implementation-p)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/main #:judge-contract-result)
  (:import-from #:cl-spec/self-spec-fixtures
                #:*registry-constructor* #:*registration-scenario-kinds*
                #:*scripted-registration-scenarios*)
  (:import-from #:cl-spec/specs/state-machine)
  (:import-from #:cl-spec/specs/fixture)
  (:import-from #:cl-spec/specs/coverage)
  (:import-from #:cl-spec/specs/evidence)
  (:import-from #:cl-spec/specs/counterexample)
  (:import-from #:cl-spec/specs/function-spec)
  (:import-from #:cl-spec/specs/definition-validation)
  (:import-from #:cl-spec/specs/validator)
  (:import-from #:cl-spec/specs/schema)
  (:import-from #:cl-spec/specs/registry)
  (:import-from #:cl-spec/specs/introspection)
  (:import-from #:cl-spec/specs/property-runner)
  (:import-from #:cl-spec/specs/contract-runner)
  (:import-from #:cl-spec/specs/requirement-check)
  (:import-from #:cl-spec/specs/time-limits)
  (:import-from #:cl-spec/specs/state-frame)
  (:import-from #:cl-spec/specs/backends/check-it)
  (:import-from #:cl-spec/specs/instrument))

(in-package #:cl-spec/specs/registration)

(defun check-registry-implementation (constructor &key (seeds '(1 42 2026)) (trials 50))
  "Run the registry-protocol contracts and laws against registries CONSTRUCTOR returns.

CONSTRUCTOR is a function of no arguments returning a fresh, empty registry.  It
is called once before any check to confirm REGISTRY-IMPLEMENTATION-P, and a
TYPE-ERROR is signalled otherwise.  SEEDS must be a nonempty list of nonnegative
integers, so a true answer always rests on executed checks.  TRIALS must be at
least the largest number of cases a conformance contract declares, since
EVIDENCE-POLICY requires a verdict in every declared case; a smaller budget is
refused with a TYPE-ERROR before CONSTRUCTOR is called.  The first trials of the
registration contract draw each scenario kind once, in the order that reaches
every case, so that minimum is enough under any seed; later trials draw at
random.  The bundle is registered
in a private registry, so CL-SPEC:*REGISTRY* is left untouched.  Every contract
runs TRIALS trials and every law its declared :NORMAL budget, once per seed in
SEEDS.

Return two values: true when every run passed with :SATISFIED evidence under
EVIDENCE-POLICY, and a list of one plist per run with :KIND, :NAME, :SEED,
:STATUS, :ASSESSMENT and :RESULT.  Executing the checks requires a generator
backend such as CL-SPEC/CHECK-IT to be loaded."
  (check-type constructor function)
  ;; An empty seed list would run nothing, and EVERY over no records is true:
  ;; conformance must always rest on at least one executed check.
  ;; Seeds are validated as the runners require (nonnegative) before any check,
  ;; so a bad later seed cannot surface only after earlier runs have executed.
  (unless (and (consp seeds) (finite-list-p seeds)
               (every (lambda (seed) (typep seed '(integer 0 *))) seeds))
    (error 'type-error :datum seeds :expected-type '(cons (integer 0 *) list)))
  (check-type trials (integer 1))
  (let ((*registry-constructor* constructor)
        (cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (names (registry-conformance-names))
        (records '())
        (passed t))
    (register-specifications)
    ;; A budget below the widest case list can never satisfy EVIDENCE-POLICY, so
    ;; it would report even a correct registry as nonconforming.
    (let ((minimum (loop for name in (getf names :contracts)
                         maximize (max 1 (length (getf (cl-spec:function-spec-data name)
                                                       :cases))))))
      (unless (>= trials minimum)
        (error 'type-error :datum trials :expected-type `(integer ,minimum))))
    (let ((sample (funcall constructor)))
      (unless (registry-implementation-p sample)
        (error 'type-error :datum sample
                           :expected-type '(satisfies registry-implementation-p))))
    (flet ((record (kind name seed result budget)
             (multiple-value-bind (verdict assessment)
                 (judge-contract-result result (evidence-policy budget))
               (unless (eq verdict :passed)
                 (setf passed nil))
               (push (list :kind kind :name name :seed seed
                           :status (cl-spec:property-result-status result)
                           :assessment (getf assessment :assessment)
                           :result result)
                     records))))
      (dolist (seed seeds)
        (dolist (name (getf names :contracts))
          ;; The registration contract's cases are reached through its scenario
          ;; kinds, which are drawn at random; drawing each kind once first is
          ;; what lets the minimum TRIALS reach every case under every seed.
          (let ((*scripted-registration-scenarios* (copy-list *registration-scenario-kinds*)))
            (record :contract name seed
                    (cl-spec:check-function name :trials trials :seed seed) trials)))
        (dolist (name (getf names :properties))
          (record :property name seed (cl-spec:run-property name :seed seed)
                  (getf (cl-spec:property-trials (cl-spec:find-property name)) :normal)))))
    (values passed (nreverse records))))

(defun register-specifications ()
  "Install executable contracts and laws in CL-SPEC:*REGISTRY*.
A HASH-TABLE-REGISTRY also receives the property registration law requirements.
Loading CL-SPEC/SPECS installs these once. Call this function again after
CLEAR-REGISTRY or with a freshly bound registry. It does not instrument functions.
Generators exercise finite subsets. The validation contracts accept resolved
spec designators and arbitrary values. The malformed-normalization and registry
write contracts declare their input corpora."
  (cl-spec/specs/state-machine:register-state-machine-specifications)
  (cl-spec/specs/fixture:register-fixture-specifications)
  (cl-spec/specs/coverage:register-coverage-specifications)
  (cl-spec/specs/evidence:register-evidence-specifications)
  (cl-spec/specs/fixture:register-fixture-properties)
  (cl-spec/specs/counterexample:register-artifact-decoding-specification)
  (cl-spec/specs/function-spec:register-trial-outcome-specifications)
  (cl-spec/specs/definition-validation:register-definition-validation-specifications)
  (cl-spec/specs/validator:register-validation-inputs)
  (cl-spec/specs/schema:register-digest-inputs)
  (cl-spec/specs/registry:register-registry-input)
  (cl-spec/specs/schema:register-definition-digest-specification)
  (cl-spec/specs/registry:register-lookup-specification)
  (cl-spec/specs/validator:register-validation-specifications)
  (cl-spec/specs/introspection:register-spec-projections)
  (cl-spec/specs/schema:register-contract-inputs)
  (cl-spec/specs/counterexample:register-result-and-artifact-inputs)
  (cl-spec/specs/schema:register-definition-and-evidence-schemas)
  (cl-spec/specs/registry:register-registry-specifications)
  (cl-spec/specs/introspection:register-definition-projections)
  (cl-spec/specs/function-spec:register-call-schema-specifications)
  (cl-spec/specs/property-runner:register-result-schemas)
  (cl-spec/specs/counterexample:register-recheck-schema)
  (cl-spec/specs/property-runner:register-result-specifications)
  (cl-spec/specs/counterexample:register-counterexample-specifications)
  (cl-spec/specs/validator:register-validation-properties)
  (cl-spec/specs/introspection:register-introspection-properties)
  (cl-spec/specs/function-spec:register-rest-argument-property)
  (cl-spec/specs/validator:register-explanation-properties)
  (cl-spec/specs/registry:register-registry-properties)
  (cl-spec/specs/validator:register-composite-validation-properties)
  (cl-spec/specs/property-runner:register-replay-properties)
  (cl-spec/specs/counterexample:register-artifact-value-property)
  (cl-spec/specs/validator:register-tagged-validation-property)
  (cl-spec/specs/counterexample:register-artifact-roundtrip-property)
  (cl-spec/specs/validator:register-collection-constraints-property)
  (cl-spec/specs/property-runner:register-generation-and-shrinking-properties)
  (cl-spec/specs/validator:register-validation-case-property)
  (cl-spec/specs/registry:register-registry-replacement-property)
  (cl-spec/specs/introspection:register-function-projection-property)
  (cl-spec/specs/property-runner:register-result-projection-property)
  (cl-spec/specs/function-spec:register-call-check-properties)
  (cl-spec/specs/contract-runner:register-contract-suite-properties)
  (cl-spec/specs/requirement-check:register-requirement-properties)
  (cl-spec/specs/time-limits:register-deadline-properties)
  (cl-spec/specs/backends/check-it:register-custom-shrink-properties)
  (cl-spec/specs/state-frame:register-state-frame-properties)
  (cl-spec/specs/coverage:register-generated-coverage-properties)
  (when (typep cl-spec:*registry* 'cl-spec:hash-table-registry)
    (cl-spec/specs/registry:register-property-registration-requirements))
  (values (contract-names) (property-names)))

(register-specifications)

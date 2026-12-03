;;;; specs/property-runner.lisp

(defpackage #:cl-spec/specs/property-runner
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-result-schemas
           #:register-result-specifications
           #:register-replay-properties
           #:register-generation-and-shrinking-properties
           #:register-result-projection-property))

(in-package #:cl-spec/specs)

(defparameter *generation-corpus*
  (mapcar #'cl-spec:normalize-spec-form
          (append '(integer string (range integer -5 5) (member 1 2 3) (member nil)
                    (nullable integer) (or integer string)
                    (and integer (range * *))
                    (range real 2.0f38 *) (range real -2.0f38 2.0f38)
                    (list-of integer :min-length 1 :max-length 3)
                    (vector-of (member 1 2 3) :min-length 1 :max-length 2 :unique t)
                    (tuple integer string)
                    (plist (:required (:id integer))))
                  (structured-generation-forms)))
  "Finite scalar and structured domains for the generation-soundness law.
Every iteration samples every domain, including all four map key comparisons,
empty and nested maps, keyed fields, both tagged branches and AND composition.
Anonymous spec objects need no registration and loading draws no values.")

(defun self-collection-counterexample-target (items)
  "Identity target for the retained-counterexample law's collection contract."
  items)

(defun self-keyword-counterexample-target (&rest raw &key a)
  "Identity target for the retained-counterexample law's keyword contract."
  (declare (ignore a))
  raw)

(defun cl-spec/specs/property-runner:register-result-schemas ()
  "Register result and timeout record schemas."
  (defspec result-timeout-limit (member :run :trial :cleanup))

  (defspec result-timeout-data
    (plist
     (:required
      (:limit result-timeout-limit)
      (:trial (range integer 1 *))
      (:phase keyword))
     (:optional
      (:cleanup
       (or (plist (:required (:status (member :completed :error))))
           (plist (:required
                   (:status (member :timeout))
                   (:limit result-timeout-limit))))))))

  (defspec result-description-data
    (and
     (plist
      (:required
       (:schema-version (member 1 2))
       (:record-kind (member :result))
       (:entity-kind (member :property :function-spec))
       (:definition-digest (nullable string))
       (:definition-digest-complete boolean)
       (:definition-digest-covers (member :declaration-and-registered-dependencies))
       (:digest-omissions (or (member :not-collected) (list-of t)))
       (:digest-exclusions (or (member :not-collected) (list-of keyword)))
       (:capabilities (plist (:required
                              (:generation (member :available :unavailable :unknown :none))
                              (:shrinking (member :available :unavailable :unknown :none))
                              (:instrumentation (member :available :unavailable :unknown :none)))))
       (:name symbol)
       (:trials (range integer 0 *))
       (:budget (nullable (range integer 0 *)))
       (:rejected (range integer 0 *))
       (:seed integer)
       (:profile (satisfies trial-profile-p))
       (:shrunk-outcome (nullable (member :used :none :different-failure)))
       (:elapsed (nullable number)))
      (:optional
       (:failure (nullable result-observation-data))
       (:shrunk-failure (nullable result-observation-data))
       (:failure-phase (nullable keyword))
       (:failure-reason (nullable keyword))
       (:case-report t)))
     (or (plist (:required (:status (member :timeout))
                           (:timeout result-timeout-data)))
         (plist (:required (:status (member :passed :failed :error :skipped :pending)))
                (:optional (:timeout (member nil))))))))

(defun cl-spec/specs/property-runner:register-result-specifications ()
  "Register the result projection and failure observation contracts."
  (defspec-function cl-spec:result-data
    "A result record carries the versioned result envelope and the run's evidence."
    (:args (result passing-property-result))
    (:returns result-description-data))

  (defspec-function cl-spec:observation-failure-p
    "Only a failed or signalled observation counts as failure evidence."
    (:args (observation observed-trial))
    (:returns boolean)
    (:post (eq result
               (and (member (cl-spec:trial-observation-status observation)
                            '(:failed :error))
                    t)))))

(defun cl-spec/specs/property-runner:register-replay-properties ()
  "Register the seed replay and reflexive failure identity laws."
  (defproperty run-property-is-reproducible-from-its-seed ((seed (range integer 0 100000)))
    "A run records the seed and profile that replay it to the same verdict and counterexample (§15).

The target fails on some inputs only, so runs both pass and fail, and the run uses
a profile other than the default, so a replay that ignored the recorded profile
would run a different budget.  A failure's shrunk counterexample must still lie
in the argument domain and still fail."
    (:about cl-spec:run-property cl-spec:replay-property)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (let* ((property (make-instance 'cl-spec:property :name 'self-replay-target
                                    :arguments '((x (range integer 0 1000)))
                                    :function (lambda (x) (< x 990))
                                    :trials '(:normal 10 :extended 40)))
           (first-run (cl-spec:run-property property :seed seed :profile :extended))
           (replay (cl-spec:replay-property property first-run))
           (status (cl-spec:property-result-status first-run)))
      (and (eq status (cl-spec:property-result-status replay))
           (eq :extended (cl-spec:property-result-profile first-run))
           (eq :extended (cl-spec:property-result-profile replay))
           (= (cl-spec:property-result-trials first-run)
              (cl-spec:property-result-trials replay))
           (eql (cl-spec:property-result-seed first-run)
                (cl-spec:property-result-seed replay))
           (equal (cl-spec:property-result-counterexample first-run)
                  (cl-spec:property-result-counterexample replay))
           (equal (cl-spec:property-result-shrunk-counterexample first-run)
                  (cl-spec:property-result-shrunk-counterexample replay))
           (ecase status
             (:passed (= 40 (cl-spec:property-result-trials first-run)))
             ;; With no smaller failing input there is no shrunk counterexample.
             (:failed (let ((kept (getf (or (cl-spec:property-result-shrunk-counterexample
                                             first-run)
                                            (cl-spec:property-result-counterexample first-run))
                                        'x)))
                        (and (integerp kept) (<= 990 kept 1000))))))))
  (defproperty failure-identities-match-reflexively ((observation observed-trial))
    "An observed failure identity matches itself (§14)."
    (:about cl-spec:failure-identities-match-p)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((signature (cl-spec:trial-observation-signature observation)))
      (or (null signature)
          (cl-spec:failure-identities-match-p signature signature)))))

(defun cl-spec/specs/property-runner:register-generation-and-shrinking-properties ()
  "Register laws for generation, shrinking and retained counterexamples."
  (defproperty generated-values-satisfy-their-specs ()
    "Every value a built-in generator draws satisfies the spec it came from (§9, §12)."
    (:about cl-spec:sample cl-spec:generator-for)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (every (lambda (spec)
             (let ((values (cl-spec:sample spec :count 10)))
               (and (= 10 (length values))
                    (every (lambda (value) (validp spec value)) values))))
           *generation-corpus*))
  (defproperty structured-retained-counterexamples-stay-valid ((seed (range integer 0 1000)))
    "Structured original and retained inputs remain valid and fail identically (§68.1)."
    (:about cl-spec:check-function cl-spec:check-call)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (every (lambda (contract)
             (retained-counterexample-valid-p
              contract (cl-spec:check-function contract :trials 1 :seed seed)))
           (structured-counterexample-contracts)))
  (defproperty tagged-generation-reaches-each-declared-branch ()
    "Explicit branch requests produce admitted values carrying that branch's tag (§9.5)."
    (:about cl-spec:sample cl-spec:tagged-union-branch)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (let ((spec (normalize-spec-form (tagged-generation-form))))
      (every (lambda (branch)
               (let ((values (cl-spec:sample spec :count 5 :branch branch)))
                 (and (= 5 (length values))
                      (every (lambda (value)
                               (and (eq branch (getf value :kind))
                                    (validp spec value)))
                             values))))
             '(:left :right))))
  (defproperty generation-exhaustion-preserves-budget-evidence
      ((budget (range integer 0 5)))
    "Refusing filters and colliding keys report exact bounded exhaustion (§10, §12)."
    (:about cl-spec:sample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (every (lambda (report)
             (and report
                  (eq :budget-exhausted (getf report :termination))
                  (= budget (getf report :budget))
                  (= budget (getf report :attempts))
                  (= budget (getf report :rejections))
                  (= 0 (getf report :generated-values))))
           (generation-exhaustion-observations budget)))
  (defproperty sample-reports-its-generation-request ()
    "SAMPLE returns values plus one coherent report for a shared request (§12, §14)."
    (:about cl-spec:sample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (let ((spec (normalize-spec-form '(and (plist (:required (:v integer)))
                                           (satisfies identity)))))
      (multiple-value-bind (values report) (cl-spec:sample spec :count 8 :seed 11)
        (and (= 8 (length values))
             (every (lambda (value) (validp spec value)) values)
             (eq :request (getf report :scope))
             (eq :bounded-filter-source-call (getf report :unit))
             (eq :completed (getf report :termination))
             (= 8 (getf report :generated-values))
             (= 8 (getf report :requested-values))
             (<= (getf report :rejections) (getf report :attempts))
             (<= (getf report :attempts) (getf report :budget))))))
  (defproperty retained-counterexamples-stay-valid ((seed (range integer 0 1000)))
    "A retained shrunk counterexample is schema-valid and still fails identically (§14, §15)."
    (:about cl-spec:make-counterexample-artifact cl-spec:recheck-counterexample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (cl-spec:defspec-function self-collection-counterexample-target
        (:args (items (list-of (member 1 2 3) :min-length 2 :max-length 3 :unique t)))
        (:returns list)
        (:post (and result (not result))))
      (cl-spec:defspec-function self-keyword-counterexample-target
        (:args &rest (raw (list-of t :min-length 2 :max-length 2))
               &key ((:a a) null))
        (:returns list)
        (:post (and result (not result))))
      (every (lambda (name)
               (let* ((contract (cl-spec:find-function-spec name))
                      (result (cl-spec:check-function name :trials 5 :seed seed))
                      (arguments
                        (cl-spec:trial-observation-arguments
                         (or (cl-spec:property-result-shrunk-evidence result)
                             (cl-spec:property-result-failure-evidence result)))))
                 (and (eq :failed (cl-spec:property-result-status result))
                      (cl-spec:validp (cl-spec:function-spec-argument-schema contract)
                                      arguments)
                      (eq :same-failure
                          (getf (cl-spec:recheck-counterexample
                                 (cl-spec:make-counterexample-artifact result)
                                 :registry cl-spec:*registry*
                                 :state-policy :stateless)
                                :status)))))
             '(self-collection-counterexample-target
               self-keyword-counterexample-target)))))

(defun cl-spec/specs/property-runner:register-result-projection-property ()
  "Register the law for retaining state evidence in result projections."
  (defproperty result-projection-retains-state-evidence ()
    "RESULT-DATA keeps a state-post violation, a capture error and a stopped case."
    (:about cl-spec:result-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((fixtures (state-projection-fixtures))
           (registry (getf fixtures :registry))
           (expected *state-projection-expectations*)
           (*self-state-balance* 10)
           (*self-state-calls* 0)
           (*self-state-scenario* :correct)
           (*scripted-state-inputs* nil))
      (flet ((run (name scenario amount)
               (setf *self-state-balance* 10 *self-state-calls* 0
                     *self-state-scenario* scenario
                     *scripted-state-inputs* (list amount))
               (values (cl-spec:check-function name :trials 1 :seed 1 :registry registry)
                       *self-state-calls*)))
        (multiple-value-bind (violation violation-calls)
            (run (getf fixtures :observed) :forget 3)
          (multiple-value-bind (capture capture-calls)
              (run (getf fixtures :capture) :correct 3)
            (multiple-value-bind (selection selection-calls)
                (run (getf fixtures :uncalled) :correct 3)
              (let* ((violation-data (cl-spec:result-data violation))
                     (violation-state (getf (getf violation-data :failure) :state))
                     (capture-data (cl-spec:result-data capture))
                     (capture-state (getf (getf capture-data :failure) :state))
                     (selection-data (cl-spec:result-data selection))
                     (selection-state (getf (getf selection-data :failure) :state)))
                (and
                 ;; A violated state-post is retained, with its binding and form position.
                 (eq :failed (getf violation-data :status))
                 (eq :state-post (getf violation-data :failure-phase))
                 (eq :state-postcondition (getf violation-data :failure-reason))
                 (eq :violation (getf (getf violation-state :state-post) :status))
                 (eq 0 (getf (getf violation-state :state-post) :index))
                 ;; A captured NIL is present with a NIL value; a binding whose
                 ;; form never ran is declared but absent from :VALUES.  The
                 ;; expectation holds the fixture's own symbols, so EQUAL checks
                 ;; symbol identity, not just the printed name.
                 (equal (getf expected :values)
                        (getf (getf violation-state :capture) :values))
                 (equal (getf expected :declared)
                        (getf (getf violation-state :capture) :declared))
                 (= 1 violation-calls)
                 ;; A capture error keeps the failure, names the binding, calls no target.
                 (eq :error (getf capture-data :status))
                 (eq :capture (getf capture-data :failure-phase))
                 (eq :error (getf (getf capture-state :capture) :status))
                 (equal (getf expected :declared)
                        (getf (getf capture-state :capture) :declared))
                 (null (getf (getf capture-state :capture) :values))
                 (equal (getf expected :capture-error-binding)
                        (getf (getf (getf capture-state :capture) :error) :binding))
                 (null (getf capture-state :state-post))
                 (zerop capture-calls)
                 ;; A stopped case is not a pass: the declared state-post says so.
                 (eq :error (getf selection-data :status))
                 (eq :case-selection (getf selection-data :failure-phase))
                 (eq :not-evaluated (getf (getf selection-state :state-post) :status))
                 (eq :case-selection-failed (getf (getf selection-state :state-post) :reason))
                 (zerop selection-calls)
                 (let ((result-spec
                         (cl-spec:function-spec-return-spec
                          (cl-spec:find-function-spec 'cl-spec:result-data))))
                   (and (cl-spec:validp result-spec violation-data)
                        (cl-spec:validp result-spec capture-data)
                        (cl-spec:validp result-spec selection-data))))))))))))

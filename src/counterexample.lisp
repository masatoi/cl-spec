;;;; src/counterexample.lisp

(defpackage #:cl-spec/src/counterexample
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:cl-spec-error)
  (:import-from #:cl-spec/src/coverage-report #:*coverage-context* #:*coverage-trial*)
  (:import-from #:cl-spec/src/function-spec
                #:fixture-check-result #:fixture-check-result-observation
                #:fixture-check-result-definition #:fixture-check-result-name
                #:check-fixture #:fixture-check-data #:function-spec-fixture
                #:function-spec #:make-function-check-property)
  (:import-from #:cl-spec/src/counterexample-signature
                #:valid-artifact-signature-p #:valid-recipe-signature-p
                #:diagnostic-failure-reason-p #:copy-artifact-diagnostic
                #:artifact-failure-matches-p #:failure-signature-clause)
  (:import-from #:cl-spec/src/fixture #:fixture-version #:fixture-isolation)
  (:import-from #:cl-spec/src/property-runner #:property-result-run-error)
  (:import-from #:cl-spec/src/execution
                #:trial-observation-lifecycle #:trial-observation-state)
  (:import-from #:cl-spec/src/utils/artifact-values
                #:serialize-artifact-value #:deserialize-artifact-value
                #:encode-artifact-value #:decode-artifact-value
                #:artifact-value-error #:artifact-value-error-reason)
  (:import-from #:cl-spec/src/property-runner
                #:property-result #:property-result-schema-metadata
                #:property-result-entity-kind #:property-result-property
                #:property-result-failure-evidence #:property-result-shrunk-evidence
                #:property-result-seed #:property-result-profile #:property-result-budget
                #:property-result-options #:property-result-provenance
                #:property-result-shrink-report #:property-result-status)
  (:import-from #:cl-spec/src/execution
                #:trial-observation-arguments #:trial-observation-arguments-mutated-p
                #:trial-observation-status #:trial-observation-reason
                #:trial-observation-signature #:trial-observation-condition-report
                #:observation-failure-p #:observe-trial #:failure-identities-match-p
                #:observation-failure-phase
                #:snapshot-value #:same-value-p)
  (:import-from #:cl-spec/src/registry #:*registry* #:check-registry)
  (:import-from #:cl-spec/src/utils/arguments #:check-argument)
  (:import-from #:cl-spec/src/schema #:resolve-definition #:definition-digest-for-comparison
                #:definition-state-constraints)
  (:import-from #:cl-spec/src/property #:property-argument-schema)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/validator #:validp)
  (:export #:make-counterexample-artifact #:counterexample-artifact-data
           #:serialize-counterexample-artifact #:deserialize-counterexample-artifact
           #:recheck-counterexample #:counterexample-artifact
           #:invalid-counterexample-artifact #:invalid-counterexample-artifact-reason))

(in-package #:cl-spec/src/counterexample)

(define-condition invalid-counterexample-artifact (cl-spec-error)
  ((reason :initarg :reason
           :reader invalid-counterexample-artifact-reason
           :documentation "Why the serialized artifact cannot be accepted."))
  (:documentation "Malformed, unsupported or excessive persisted counterexample data.")
  (:report (lambda (condition stream)
             (format stream "Invalid counterexample artifact: ~A"
                     (invalid-counterexample-artifact-reason condition)))))

(defstruct (counterexample-artifact (:constructor %make-counterexample-artifact (payload))
                                   (:copier nil))
  "Immutable serialized evidence for one concrete counterexample."
  (payload "" :type string :read-only t))

(defun reject-artifact (reason)
  (error 'invalid-counterexample-artifact :reason reason))

(defun checked-codec (function value)
  (handler-case (funcall function value)
    (artifact-value-error (condition)
      (reject-artifact (artifact-value-error-reason condition)))))

(defun record-p (value keys &optional optional-keys)
  (and (finite-list-p value) (evenp (length value))
       (loop for (key) on value by #'cddr
             always (and (or (member key keys) (member key optional-keys))
                         (not (member key seen)))
             collect key into seen
             finally (return (every (lambda (key) (member key seen)) keys)))))

(defun evidence-data (observation)
  (when observation
    (unless (observation-failure-p observation) (reject-artifact :not-failure-evidence))
    (list :arguments (trial-observation-arguments observation)
          :status (trial-observation-status observation)
          :reason (trial-observation-reason observation)
          :signature (trial-observation-signature observation)
          :mutated-p (trial-observation-arguments-mutated-p observation))))

(defun valid-evidence-p (data)
  (and (record-p data '(:arguments :status :reason :signature :mutated-p))
       (finite-list-p (getf data :arguments))
       (member (getf data :status) '(:failed :error))
       (keywordp (getf data :reason))
       (consp (getf data :signature))
       (finite-list-p (getf data :signature))
       (member (getf data :mutated-p) '(nil t))))

(defun valid-metadata-omissions-p (omissions)
  "Recognize omission records for optional artifact metadata only."
  (and (finite-list-p omissions)
       (every (lambda (omission)
                (and (record-p omission '(:field :reason))
                     (member (getf omission :field)
                             '(:options :provenance :capabilities :digest-omissions
                               :digest-exclusions :shrink-report))
                     (keywordp (getf omission :reason))))
              omissions)))

(defun validate-artifact-data (data)
  (when (and (finite-list-p data) (evenp (length data))
             (eql 2 (getf data :artifact-version)))
    (return-from validate-artifact-data (validate-fixture-artifact-data data)))
  (unless
      (and (record-p data '(:artifact-version :record-kind :entity-kind :name
                           :definition-digest :definition-digest-complete :capabilities
                           :original :shrunk :selection :seed :profile :budget
                           :options :provenance) '(:metadata-omissions
                                                  :digest-omissions :digest-exclusions :shrink-report))
           (valid-metadata-omissions-p (getf data :metadata-omissions))
           (eql (getf data :artifact-version) 1)
           (eq (getf data :record-kind) :counterexample)
           (member (getf data :entity-kind) '(:property :function-spec))
           (getf data :name) (symbolp (getf data :name))
           (member (getf data :definition-digest-complete) '(nil t))
           (if (getf data :definition-digest-complete)
               (stringp (getf data :definition-digest))
               (null (getf data :definition-digest)))
           (valid-evidence-p (getf data :original))
           (valid-artifact-signature-p (getf data :original) (getf data :entity-kind))
           (or (null (getf data :shrunk))
               (and (valid-evidence-p (getf data :shrunk))
                    (valid-artifact-signature-p (getf data :shrunk) (getf data :entity-kind))
                    (failure-identities-match-p (getf (getf data :original) :signature)
                                                (getf (getf data :shrunk) :signature))))
           (member (getf data :selection) '(:original :shrunk))
           (getf data (getf data :selection))
           (typep (getf data :seed) '(or null (integer 0 *)))
           (typep (getf data :budget) '(or null (integer 0 *))))
    (reject-artifact :invalid-record))
  data)

(defun counterexample-artifact-data (artifact)
  "Return fresh data, marking digest details absent in older artifacts as not collected."
  (check-argument artifact 'counterexample-artifact 'counterexample-artifact-data :artifact)
  (let ((data (checked-codec #'deserialize-artifact-value
                             (counterexample-artifact-payload artifact))))
    (dolist (field '(:digest-omissions :digest-exclusions :shrink-report))
      (setf (getf data field) (getf data field :not-collected)))
    data))

(defun serialize-counterexample-artifact (artifact)
  "Return bounded AV1 wire data, never a Lisp reader form."
  (check-argument artifact 'counterexample-artifact 'serialize-counterexample-artifact
                  :artifact)
  (copy-seq (counterexample-artifact-payload artifact)))

(defun deserialize-counterexample-artifact (string)
  "Decode and validate AV1 data without reader evaluation or symbol interning."
  (let ((data (checked-codec #'deserialize-artifact-value string)))
    (validate-artifact-data data)
    (%make-counterexample-artifact (checked-codec #'serialize-artifact-value data))))

(defun persistable-metadata (value field)
  "Copy optional metadata through bounded tags, recording omissions explicitly."
  (handler-case
      (decode-artifact-value (encode-artifact-value value))
    (artifact-value-error (condition)
      (let ((reason (artifact-value-error-reason condition)))
        (values (list :unavailable t :reason reason) (list :field field :reason reason))))))

(defun artifact-record-wire (data)
  "Encode the evidence, expanding diagnostic descriptors within the same wire budget."
  (dolist (selection '(:original :shrunk))
    (let ((evidence (getf data selection)))
      (when (diagnostic-failure-reason-p (getf evidence :reason))
        (setf (getf evidence :signature)
              (checked-codec #'copy-artifact-diagnostic (getf evidence :signature))))))
  (handler-case (serialize-artifact-value data)
    (artifact-value-error (condition)
      (unless (member (artifact-value-error-reason condition)
                      '(:structure-limit :character-limit :text-limit))
        (reject-artifact (artifact-value-error-reason condition)))
      (let ((omissions (getf data :metadata-omissions)))
        (dolist (field '(:options :provenance :capabilities
                          :digest-omissions :digest-exclusions :shrink-report))
          (when (getf data field)
            (setf (getf data field) (list :unavailable t :reason :artifact-budget))
            (setf omissions (remove field omissions :key (lambda (item) (getf item :field))))
            (push (list :field field :reason :artifact-budget) omissions)))
        (setf (getf data :metadata-omissions) omissions)
        ;; Evidence still must fit: this retry never drops arguments or failure identity.
        (checked-codec #'serialize-artifact-value data)))))

(defun completed-fixture-lifecycle-p (data)
  "Recognize a completed, released trial with a recorded target invocation."
  (and (record-p data '(:setup :evaluation :cleanup :state :errors :completion :target-called)
                 '(:isolation :around))
       (case (getf data :isolation :fresh)
         (:fresh (not (get-properties data '(:around))))
         (:around (eq :completed (getf data :around))))
       (eq :completed (getf data :setup))
       (eq :completed (getf data :evaluation))
       (eq :completed (getf data :cleanup))
       (eq :completed (getf data :completion))
       (eq :released (getf data :state))
       (eq t (getf data :target-called))
       (null (getf data :errors))))

(defun fixture-evidence-data (observation)
  "Project a clean fixture counterexample as a saved recipe and failure identity."
  ;; A passed observation completed its lifecycle; what is missing is a failure.
  (unless (and observation (observation-failure-p observation))
    (reject-artifact :not-failure-evidence))
  (unless (and (completed-fixture-lifecycle-p (trial-observation-lifecycle observation))
               (not (eq :fixture (observation-failure-phase observation))))
    (reject-artifact :fixture-lifecycle-incomplete))
  (append (evidence-data observation)
          (list :lifecycle (snapshot-value (trial-observation-lifecycle observation))
                :state (snapshot-value (trial-observation-state observation)))))

(defun valid-fixture-evidence-p (data)
  "Validate one persisted recipe observation independently of live definitions."
  (and (record-p data '(:arguments :status :reason :signature :mutated-p :lifecycle :state))
       (finite-list-p (getf data :arguments)) (= 1 (length (getf data :arguments)))
       (member (getf data :status) '(:failed :error))
       (null (getf data :mutated-p))
       (finite-list-p (getf data :signature))
       (completed-fixture-lifecycle-p (getf data :lifecycle))
       (valid-recipe-signature-p data)))

(defun validate-fixture-artifact-data (data)
  "Validate the fixture-specific v2 record without changing stateless v1."
  (unless
      (and (record-p data '(:artifact-version :record-kind :entity-kind :name
                           :definition-digest :definition-digest-complete
                           :input-kind :fixture-version :capabilities
                           :original :shrunk :selection :seed :profile :budget
                           :options :provenance)
                     '(:metadata-omissions :digest-omissions :digest-exclusions :shrink-report))
           (valid-metadata-omissions-p (getf data :metadata-omissions))
            (eql 2 (getf data :artifact-version))
           (eq :counterexample (getf data :record-kind))
           (eq :function-spec (getf data :entity-kind))
           (eq :fixture-recipe (getf data :input-kind))
           (typep (getf data :fixture-version) '(integer 1 *))
           (symbolp (getf data :name)) (getf data :name)
           (eq t (getf data :definition-digest-complete))
           (stringp (getf data :definition-digest))
           (valid-fixture-evidence-p (getf data :original))
           (or (null (getf data :shrunk))
               (and (valid-fixture-evidence-p (getf data :shrunk))
                    (eq (getf (getf (getf data :original) :lifecycle) :isolation :fresh)
                        (getf (getf (getf data :shrunk) :lifecycle) :isolation :fresh))
                    (failure-identities-match-p
                     (getf (getf data :original) :signature)
                     (getf (getf data :shrunk) :signature))))
           (member (getf data :selection) '(:original :shrunk))
           (getf data (getf data :selection))
           (typep (getf data :seed) '(or null (integer 0 *)))
           (typep (getf data :budget) '(or null (integer 0 *))))
    (reject-artifact :invalid-record))
  data)

(defun make-fixture-artifact (result selection)
  "Freeze fixture recipe evidence from a direct check or a generated run."
  (unless (member selection '(:selected :original :shrunk))
    (reject-artifact :invalid-selection))
  (let* ((direct (typep result 'fixture-check-result))
         (metadata (if direct (fixture-check-result-definition result)
                       (property-result-schema-metadata result)))
         (original (if direct (fixture-check-result-observation result)
                       (property-result-failure-evidence result)))
         (shrunk (unless direct (property-result-shrunk-evidence result)))
         (choice (if (eq :selected selection) (if shrunk :shrunk :original) selection))
         (omissions nil))
    (unless (and (getf metadata :definition-digest-complete)
                 (eq :fixture-recipe (getf metadata :input-kind)))
      (reject-artifact :incomplete-fixture-definition))
    (when (and (not direct) (property-result-run-error result))
      (reject-artifact :fixture-lifecycle-incomplete))
    ;; Generation can end in :ERROR without a trial or a run-error observation.
    ;; Before the selection check: a passed run has no failure to have shrunk.
    (unless (and original (observation-failure-p original))
      (reject-artifact (if (and (not direct) (eq :error (property-result-status result)))
                           :fixture-lifecycle-incomplete
                           :not-failure-evidence)))
    (when (and (eq choice :shrunk) (null shrunk))
      (reject-artifact :missing-shrunk-evidence))
    (labels ((optional-data (value field)
               (multiple-value-bind (copy omission) (persistable-metadata value field)
                 (when omission (push omission omissions))
                 copy)))
      (let ((data
              (list :artifact-version 2 :record-kind :counterexample :entity-kind :function-spec
                    :name (if direct (fixture-check-result-name result)
                              (property-result-property result))
                    :definition-digest (getf metadata :definition-digest)
                    :definition-digest-complete t :input-kind :fixture-recipe
                    :fixture-version (getf (getf metadata :fixture) :version)
                    :digest-omissions (optional-data (getf metadata :digest-omissions)
                                                    :digest-omissions)
                    :digest-exclusions (optional-data (getf metadata :digest-exclusions)
                                                     :digest-exclusions)
                    :capabilities (optional-data (getf metadata :capabilities) :capabilities)
                    :original (fixture-evidence-data original)
                    :shrunk (when shrunk (fixture-evidence-data shrunk))
                    :selection choice
                    :seed (unless direct (property-result-seed result))
                    :profile (unless direct (property-result-profile result))
                    :budget (unless direct (property-result-budget result))
                    :options (optional-data (unless direct (property-result-options result)) :options)
                    :provenance
                    (optional-data
                     (if direct '(:collection-states (:seed :not-collected :profile :not-collected
                                                     :budget :not-collected))
                         (property-result-provenance result))
                     :provenance)
                    :shrink-report
                    (optional-data (if direct :not-collected (property-result-shrink-report result))
                                   :shrink-report))))
        (when omissions (setf (getf data :metadata-omissions) (nreverse omissions)))
        (validate-fixture-artifact-data data)
        (%make-counterexample-artifact (artifact-record-wire data))))))

(defun classify-recheck-observation (definition saved observation registry)
  "Return the recheck status and declaration-location comparison for a call."
  (cond
    ((eq :rejected (trial-observation-status observation))
     (values :precondition-rejected :unknown))
    ((eq :passed (trial-observation-status observation))
     (values :passed :unknown))
    ((eq :contract-error (trial-observation-reason observation))
     (values :contract-error :unknown))
    (t
     (let* ((original (getf saved :signature))
            (current (trial-observation-signature observation))
            (same-failure-p
              (artifact-failure-matches-p original current (trial-observation-reason observation))))
       (values (if same-failure-p :same-failure :different-failure)
               (if (typep definition 'function-spec)
                   (let ((before (failure-signature-clause original definition registry))
                         (after (failure-signature-clause current definition registry)))
                     (cond ((not (and before after)) :unknown)
                           ((equal before after) :same)
                           (t :different)))
                   :unknown))))))

(defun recheck-fixture-artifact (data registry state-policy target-revision)
  "Reconstruct one saved recipe through the core checker, without a generator.

As in a version 1 recheck, an error the recheck meets -- a target that is no
longer defined, say -- is recorded as :CONTRACT-ERROR with the condition's type
as :DETAIL rather than signalled, so a batch of rechecks reports every artifact."
  (let ((saved (getf data (getf data :selection))))
    (labels ((result (status &optional detail observation (clause-match :unknown))
               (list :schema-version 2 :record-kind :recheck :status status
                     :name (getf data :name) :entity-kind :function-spec
                     :input-kind :fixture-recipe :selection (getf data :selection)
                     :target-revision target-revision :detail detail
                     :observation observation
                     :clause-match clause-match)))
      (handler-case
          (let ((definition (resolve-definition (getf data :name) :function-spec registry)))
            (unless definition (return-from recheck-fixture-artifact (result :definition-missing)))
            (unless (function-spec-fixture definition)
              (return-from recheck-fixture-artifact (result :definition-mismatch)))
            (multiple-value-bind (digest complete)
                (definition-digest-for-comparison definition (getf data :definition-digest)
                                                  registry)
              (unless complete
                (return-from recheck-fixture-artifact (result :incomparable-definition)))
              (unless (and (equal digest (getf data :definition-digest))
                           (= (fixture-version (function-spec-fixture definition))
                              (getf data :fixture-version))
                           (eq (fixture-isolation (function-spec-fixture definition))
                               (getf (getf saved :lifecycle) :isolation :fresh)))
                (return-from recheck-fixture-artifact (result :definition-mismatch))))
            (unless (eq state-policy :fixture)
              (return-from recheck-fixture-artifact (result :unsupported :state-unconfirmed)))
            (let* ((check (check-fixture definition (first (getf saved :arguments))
                                         :registry registry))
                   (observation (fixture-check-result-observation check))
                   (projected (fixture-check-data check)))
              (if (eq :fixture (observation-failure-phase observation))
                  (result :fixture-error (trial-observation-reason observation) projected)
                  (multiple-value-bind (status clause-match)
                      (classify-recheck-observation definition saved observation registry)
                    (result status nil projected clause-match)))))
        (error (condition)
          (result :contract-error (type-of condition)))))))

(defun make-counterexample-artifact (result &key (selection :selected))
  "Freeze original and accepted shrunk evidence from RESULT.
SELECTION is :SELECTED (prefer shrunk), :ORIGINAL or :SHRUNK. Unsupported
evidence signals INVALID-COUNTEREXAMPLE-ARTIFACT; unsupported optional metadata
is represented by an unavailable placeholder and :METADATA-OMISSIONS.
A result without trial failure evidence is refused with the reason
:NOT-FAILURE-EVIDENCE when no trial failed and :RUN-ERROR when the run ended in
:ERROR before any trial failed, such as on an exhausted generation budget (a
fixture run reports :FIXTURE-LIFECYCLE-INCOMPLETE for a run error).  A
case-selection error never reached the target, so it is refused here rather
than persisted as a call that never happened."
  (check-argument result '(or fixture-check-result property-result)
                  'make-counterexample-artifact :result)
  (let ((metadata (typecase result
                    (fixture-check-result (fixture-check-result-definition result))
                    (property-result (property-result-schema-metadata result)))))
    (unless (and (finite-list-p metadata) (evenp (length metadata)))
      (reject-artifact :invalid-definition-metadata)))
  (when (or (typep result 'fixture-check-result)
            (and (typep result 'property-result)
                 (eq :fixture-recipe (getf (property-result-schema-metadata result) :input-kind))))
    (return-from make-counterexample-artifact (make-fixture-artifact result selection)))
  (check-type result property-result)
  (unless (member selection '(:selected :original :shrunk))
    (reject-artifact :invalid-selection))
  (let* ((metadata (property-result-schema-metadata result))
         (original (property-result-failure-evidence result))
         (shrunk (property-result-shrunk-evidence result))
         (choice (if (eq selection :selected) (if shrunk :shrunk :original) selection))
         (omissions nil))
    (unless (and (finite-list-p metadata) (evenp (length metadata)))
      (reject-artifact :invalid-definition-metadata))
    ;; A :CAPTURE / :STATE-POST contract observes state and never restores it, so
    ;; a saved input is not a reproducible artifact.  The answer comes from the
    ;; declaration captured before the run, not from the current registry:
    ;; registering a different definition under the same name must not change it.
    (when (eq :present (getf metadata :state-constraints))
      (reject-artifact :stateful-contract-unsupported))
    (when (or (and original (eq :case-selection (observation-failure-phase original)))
              (and shrunk (eq :case-selection (observation-failure-phase shrunk))))
      (reject-artifact :case-selection-failure))
    ;; Without trial failure evidence the record is well formed but has nothing
    ;; to save.  A failing trial always leaves evidence, so an :ERROR status here
    ;; is a run-level error such as an exhausted generation budget.
    (unless original
      (reject-artifact (if (eq :error (property-result-status result))
                           :run-error
                           :not-failure-evidence)))
    (when (and (eq choice :shrunk) (not shrunk)) (reject-artifact :missing-shrunk-evidence))
    (labels ((optional-metadata (value field)
               (multiple-value-bind (copy omission) (persistable-metadata value field)
                 (when omission (push omission omissions))
                 copy)))
      (let ((data
              (list :artifact-version 1 :record-kind :counterexample
                    :entity-kind (property-result-entity-kind result)
                    :name (property-result-property result)
                    :definition-digest (getf metadata :definition-digest)
                    :definition-digest-complete (getf metadata :definition-digest-complete)
                    :digest-omissions
                     (optional-metadata (getf metadata :digest-omissions :not-collected)
                                        :digest-omissions)
                     :digest-exclusions
                     (optional-metadata (getf metadata :digest-exclusions :not-collected)
                                        :digest-exclusions)
                     :capabilities (optional-metadata (getf metadata :capabilities) :capabilities)
                    :original (evidence-data original) :shrunk (evidence-data shrunk)
                    :shrink-report (optional-metadata (property-result-shrink-report result)
                                                       :shrink-report)
                     :selection choice :seed (property-result-seed result)
                    :profile (property-result-profile result)
                    :budget (property-result-budget result)
                    :options (optional-metadata (property-result-options result) :options)
                    :provenance (optional-metadata (property-result-provenance result)
                                                   :provenance))))
        (when omissions (setf (getf data :metadata-omissions) (nreverse omissions)))
        ;; Check the record shape before encoding its evidence within the wire limits.
        (validate-artifact-data data)
        (%make-counterexample-artifact (artifact-record-wire data))))))

(defun recheck-counterexample (artifact &key (registry *registry*)
                                           (state-policy :unconfirmed)
                                           (target-revision :unknown))
  "Recheck saved input once without generation or shrinking.
Definition identity must be complete and matching, including the fixture version
for a fixture artifact. STATE-POLICY accepts :UNCONFIRMED, :STATELESS and :FIXTURE.
:STATELESS asserts that an ordinary (version 1) artifact needs no restoration.
:FIXTURE rebuilds the saved recipe of a fixture (version 2) artifact. After the
definition checks pass, :UNCONFIRMED or the policy for the other artifact
version returns :STATUS :UNSUPPORTED with :DETAIL :STATE-UNCONFIRMED and runs
nothing. A version 1 recheck also refuses a definition that now observes state
(:STATEFUL-CONTRACT-UNSUPPORTED) and recorded or detected input mutation.
REGISTRY resolves the definition and its declared specs. User callbacks retain the
caller's dynamic *REGISTRY*, as in generated and direct checks. Rechecking inside
an observed trial contributes no stages or counts to that trial's coverage.
Returns a :RECHECK record without mutating the saved artifact or original result.
:CLAUSE-MATCH compares the selected saved and observed
function declaration locations (:SAME or :DIFFERENT), or is :UNKNOWN when either
location is unavailable. It is independent of :STATUS and the shrink comparison.
In both versions an error the recheck itself meets, such as a target that is no
longer defined, is recorded as :STATUS :CONTRACT-ERROR rather than signalled.
A non-artifact, a non-registry or an unknown policy is the caller's mistake, not
a finding about the definition, so it is refused with INVALID-ARGUMENT before
anything runs rather than recorded as :CONTRACT-ERROR."
  (check-argument artifact 'counterexample-artifact 'recheck-counterexample :artifact)
  (setf registry (check-registry registry 'recheck-counterexample))
  (check-argument state-policy '(member :unconfirmed :stateless :fixture)
                  'recheck-counterexample :state-policy)
  (let* ((*coverage-trial* nil)
         (*coverage-context* nil)
         (data (counterexample-artifact-data artifact))
         (kind (getf data :entity-kind))
         (saved (getf data (getf data :selection))))
    (when (eql 2 (getf data :artifact-version))
      (return-from recheck-counterexample
        (recheck-fixture-artifact data registry state-policy target-revision)))
    (labels ((outcome (status &optional detail observation (clause-match :unknown))
               (list :schema-version 1 :record-kind :recheck :status status
                     :name (getf data :name) :entity-kind kind
                     :selection (getf data :selection) :detail detail
                     :target-revision target-revision
                     :failure (when observation (evidence-data observation))
                     :clause-match clause-match)))
      (handler-case
          (let ((definition (resolve-definition (getf data :name) kind registry)))
            (unless definition (return-from recheck-counterexample
                                 (outcome :definition-missing)))
            ;; Refuse a state-observing contract before the target is called:
            ;; rechecking would reapply the saved input to unrestored state.
            ;; Checked before the digest so a state-observing definition under a
            ;; saved name reports the real reason rather than a mismatch.
            (when (definition-state-constraints definition)
              (return-from recheck-counterexample
                (outcome :unsupported :stateful-contract-unsupported)))
            (multiple-value-bind (digest complete)
                (definition-digest-for-comparison definition (getf data :definition-digest)
                                                  registry)
              (unless (and complete (getf data :definition-digest-complete))
                (return-from recheck-counterexample (outcome :incomparable-definition)))
              (unless (equal digest (getf data :definition-digest))
                (return-from recheck-counterexample (outcome :definition-mismatch))))
            (unless (eq state-policy :stateless)
              (return-from recheck-counterexample (outcome :unsupported :state-unconfirmed)))
            (when (getf saved :mutated-p)
              (return-from recheck-counterexample (outcome :unsupported :recorded-input-mutation)))
            (let* ((arguments (getf saved :arguments))
                   (before-validation (snapshot-value arguments))
                   (property (if (eq kind :property) definition
                                 (make-function-check-property definition)))
                   (schema (property-argument-schema property)))
              (unless (validp schema arguments :registry registry)
                (return-from recheck-counterexample (outcome :input-invalid)))
              (unless (same-value-p before-validation arguments)
                (return-from recheck-counterexample (outcome :unsupported :input-mutated)))
              (let ((observation (observe-trial property arguments
                                                 :context (list :registry registry))))
                (when (trial-observation-arguments-mutated-p observation)
                  (return-from recheck-counterexample (outcome :unsupported :input-mutated)))
                (multiple-value-bind (status clause-match)
                    (classify-recheck-observation definition saved observation registry)
                  (case status
                    ((:same-failure :different-failure)
                     (outcome status nil observation clause-match))
                    (:contract-error
                     (outcome status (trial-observation-condition-report observation)))
                    (otherwise (outcome status)))))))
        (error (condition)
          (outcome :contract-error (type-of condition)))))))

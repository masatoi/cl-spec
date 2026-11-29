;;;; src/counterexample.lisp

(defpackage #:cl-spec/src/counterexample
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:cl-spec-error)
  (:import-from #:cl-spec/src/coverage-report #:*coverage-context* #:*coverage-trial*)
  (:import-from #:cl-spec/src/function-spec
                #:fixture-check-result #:fixture-check-result-observation
                #:fixture-check-result-definition #:fixture-check-result-name
                #:check-fixture #:fixture-check-data #:function-spec-fixture
                #:function-spec #:function-spec-cases #:function-case-name
                #:function-case-outcome-parts #:function-spec-state-frame)
  (:import-from #:cl-spec/src/ir
                #:tuple-spec #:reference-spec #:reference-spec-target #:spec-children
                #:bounded-collection-spec #:nullable-spec #:not-spec)
  (:import-from #:cl-spec/src/field-spec #:field-spec #:field-spec-fields
                #:field-key #:field-value-spec)
  (:import-from #:cl-spec/src/map-spec #:map-of-spec #:map-spec-key-spec #:map-spec-value-spec)
  (:import-from #:cl-spec/src/tagged-union #:tagged-union-spec #:find-branch #:branch-spec)
  (:import-from #:cl-spec/src/call-schema #:return-values-spec #:call-arguments-spec)
  (:import-from #:cl-spec/src/state-frame-definition #:state-frame-clauses)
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
  (:import-from #:cl-spec/src/function-spec #:make-function-check-property)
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

(defun case-signature-parts (signature)
  "Split SIGNATURE into (values CASE-NAME INNER WRAPPED-P).

A function-spec failure of a selected case wraps the established identity as
(:CASE NAME . INNER).  Anything else is returned unchanged with WRAPPED-P NIL, so
the case-less shapes are read exactly as before."
  (if (and (consp signature) (eq :case (first signature)))
      (values (second signature) (cddr signature) t)
      (values nil signature nil)))

(defun valid-machine-signature-p (signature reason status)
  "Check a state-machine identity without resolving or executing its definition."
  (and (eq (first signature) :state-machine)
       (eq (second signature) reason)
       (case reason
         (:observation-mismatch
          (and (eq status :failed) (= (length signature) 3) (keywordp (third signature))))
         (:invariant-violation
          (and (eq status :failed) (= (length signature) 3)
               (typep (third signature) '(or null keyword))))
         (:machine-error
          (and (eq status :error) (= (length signature) 5) (symbolp (fifth signature))
               (case (third signature)
                 ((:commands :model-setup :target-setup) (null (fourth signature)))
                 (:invariant (typep (fourth signature) '(or null keyword)))
                 ((:enabled :model-step :target-step :compare) (keywordp (fourth signature)))))))))

(defun valid-signature-shape-p (signature reason status kind)
  "Recognize one unwrapped failure identity against its reason and status."
  (and (finite-list-p signature)
       (if (eq kind :property)
           (case reason
             ((:observation-mismatch :invariant-violation :machine-error)
              (valid-machine-signature-p signature reason status))
             (:predicate-false (and (eq status :failed) (equal signature '(:property-false))))
             (:condition (and (eq status :error) (= (length signature) 2)
                              (eq (first signature) :property-condition)
                              (symbolp (second signature)))))
           (case reason
             ((:return-spec :postcondition)
              (and (eq status :failed) (= (length signature) 3)
                   (member (first signature) '(:return-value :return-values))
                    (eq (second signature) reason)))
             (:missing-condition
              (and (eq status :failed) (equal signature '(:missing-condition))))
             (:condition-spec
              (and (eq status :error) (= (length signature) 3)
                   (eq (first signature) :condition-spec) (symbolp (second signature))))
             ((:condition :contract-error)
              (and (eq status :error) (= (length signature) 2)
                   (eq (first signature) (if (eq reason :condition) :target-signal :contract-error))
                   (symbolp (second signature))))))))

(defun valid-signature-p (data kind)
  "Recognize the artifact failure identity for KIND.

Function-spec artifacts can wrap an outcome failure as (:CASE NAME . INNER),
where NAME is a keyword. The inner identity must match the recorded reason
and status."
  (multiple-value-bind (case-name inner wrapped-p)
      (case-signature-parts (getf data :signature))
    (and (finite-list-p (getf data :signature))
         (or (not wrapped-p)
             (and (eq kind :function-spec) (keywordp case-name)))
         (valid-signature-shape-p inner (getf data :reason) (getf data :status) kind))))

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
           (valid-signature-p (getf data :original) (getf data :entity-kind))
           (or (null (getf data :shrunk))
               (and (valid-evidence-p (getf data :shrunk))
                    (valid-signature-p (getf data :shrunk) (getf data :entity-kind))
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

(defun diagnostic-signature-p (reason)
  "Recognize a failure identity that contains schema-owned EXPLAIN descriptors."
  (member reason '(:return-spec :condition-spec)))

(defun artifact-diagnostic-value (value)
  "Represent shared schema-owned diagnostic data as a tree within the artifact limits."
  (decode-artifact-value (encode-artifact-value value :expand-sharing t)))

(defun same-diagnostic-header-p (original current)
  "Check the case, outcome and reason or condition type before copying diagnostic shapes."
  (multiple-value-bind (original-case before) (case-signature-parts original)
    (multiple-value-bind (current-case after) (case-signature-parts current)
      (and (eq original-case current-case)
           (eq (first before) (first after))
           (eq (second before) (second after))))))

(defun saved-failure-matches-p (original current reason)
  "Compare saved evidence with the live identity, including its persisted diagnostic form."
  (or (failure-identities-match-p original current)
      (and (diagnostic-signature-p reason)
           (same-diagnostic-header-p original current)
           (handler-case
               (failure-identities-match-p original (artifact-diagnostic-value current))
             ;; A larger or unsupported new diagnostic cannot equal the saved tree.
             (artifact-value-error () nil)))))

(defun artifact-record-wire (data)
  "Encode the evidence, expanding diagnostic descriptors within the same wire budget."
  (dolist (selection '(:original :shrunk))
    (let ((evidence (getf data selection)))
      (when (diagnostic-signature-p (getf evidence :reason))
        (setf (getf evidence :signature)
              (checked-codec #'artifact-diagnostic-value (getf evidence :signature))))))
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

(defun valid-fixture-signature-p (data)
  "Recognize function, state-post and frame failure identities for version two."
  (or (valid-signature-p data :function-spec)
      (multiple-value-bind (case-name signature wrapped)
          (case-signature-parts (getf data :signature))
        (and (or (not wrapped) (keywordp case-name))
             (finite-list-p signature)
             (case (getf data :reason)
               (:state-postcondition
                (and (eq :failed (getf data :status))
                     (case (first signature)
                       (:state-postcondition
                        (and (= 2 (length signature))
                             (typep (second signature) '(integer 0 *))))
                       (:state-frame
                        (and (= 3 (length signature)) (second signature)
                             (symbolp (second signature)))))))
               (:contract-error
                (and (eq :error (getf data :status))
                     (case (first signature)
                       (:state-post
                        (and (= 4 (length signature))
                             (typep (second signature) '(integer 0 *))
                             (eq :contract-error (third signature))
                             (symbolp (fourth signature))))
                       (:state-frame
                        (and (= 5 (length signature)) (eq :error (second signature))
                             (third signature) (symbolp (third signature))
                             ;; Persisted fixtures require a target call.
                             (member (fourth signature)
                                     '(:after :compare :key :project-before :project-after))
                             (symbolp (fifth signature))))))))))))

(defun valid-fixture-evidence-p (data)
  "Validate one persisted recipe observation independently of live definitions."
  (and (record-p data '(:arguments :status :reason :signature :mutated-p :lifecycle :state))
       (finite-list-p (getf data :arguments)) (= 1 (length (getf data :arguments)))
       (member (getf data :status) '(:failed :error))
       (null (getf data :mutated-p))
       (finite-list-p (getf data :signature))
       (completed-fixture-lifecycle-p (getf data :lifecycle))
       (valid-fixture-signature-p data)))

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

(defun unique-shape-fields-p (shape keys)
  "Check that each of the diagnostic fields used for this decision occurs at most once."
  (let ((seen nil))
    (loop for (key) on shape by #'cddr
          when (member key keys)
            do (when (member key seen) (return nil))
               (push key seen)
          finally (return t))))

(defun declared-arity-error-p (spec kind shape)
  "Check whether a fixed-values declaration could produce the saved arity evidence."
  (let ((arity (length (spec-children spec))))
    (multiple-value-bind (descriptor-p descriptor) (get-properties shape '(:expected))
      (and (or (eq kind :extra-values) (plusp arity))
           (unique-shape-fields-p shape '(:expected-length :expected))
           (eql arity (getf shape :expected-length arity))
           (or (not descriptor-p)
               (and (consp descriptor) (eq :values (first descriptor))
                    (finite-list-p (rest descriptor))
                    (= arity (length (rest descriptor)))))))))

(defun field-at-saved-key (spec key)
  "Return the child when one declared field matches the persisted form of KEY."
  (flet ((key-tree (value)
           (when (or (consp value) (vectorp value))
             (handler-case (artifact-diagnostic-value value)
               (artifact-value-error () nil)))))
    (let ((tree (key-tree key)) (match nil))
      (dolist (field (field-spec-fields spec) match)
        (let ((name (field-key field)))
          ;; AV1 copies compound keys and expands sharing in diagnostic data.
          ;; Even distinct EQ keys may therefore have the same persisted tree.
          (when (or (eql key name) (and tree (same-value-p tree (key-tree name))))
            (when match (return nil))
            (setf match (field-value-spec field))))))))

(defun declared-return-path-p (node tuples shape arity-kind registry)
  "Follow the recorded selectors through the declaration without executing its readers."
  (multiple-value-bind (branch-p branch) (get-properties shape '(:branch))
    (let ((fields (getf shape :field-path))
          (entries (getf shape :entry-path))
          (branches (getf shape :branch-path (when branch-p (list branch))))
          (visited nil))
      (when (and (every #'finite-list-p (list fields entries branches))
                 (or (not branch-p) (and branch (eq branch (car (last branches))))))
        (loop while node
              do (when (and (not (or tuples fields entries branches))
                            (or (null arity-kind) (typep node 'return-values-spec)))
                   (return (or (null arity-kind) (declared-arity-error-p node arity-kind shape))))
                 (cond
                   ;; These validators forward a child's diagnostic without adding a selector.
                   ((typep node '(or reference-spec bounded-collection-spec nullable-spec not-spec))
                    (when (member node visited) (return nil))
                    (push node visited)
                    (setf node (if (typep node 'reference-spec)
                                   (resolve-definition (reference-spec-target node) :spec registry)
                                   (first (spec-children node)))))
                   (t
                    ;; Every edge below consumes a selector. A recursive type may now recur.
                    (setf visited nil
                          node
                          (typecase node
                            ((or tuple-spec call-arguments-spec)
                             (when tuples
                               (let ((index (pop tuples)) (children (spec-children node)))
                                 (when (< index (length children)) (nth index children)))))
                            (field-spec
                             (when fields (field-at-saved-key node (pop fields))))
                            (map-of-spec
                             (case (pop entries)
                               (:key (map-spec-key-spec node))
                               (:value (map-spec-value-spec node))))
                            (tagged-union-spec
                             (when branches
                               (let ((selected (find-branch node (pop branches))))
                                 (when selected (branch-spec selected))))))))))))))

(defun fixed-return-position (shape returns registry)
  "Read a declared outer position or :ARITY from one recorded diagnostic."
  (when (and (finite-list-p shape) (evenp (length shape))
             (unique-shape-fields-p shape '(:tuple-path :field-path :entry-path
                                            :branch-path :branch :kind)))
    (let* ((path (getf shape :tuple-path))
           (kind (getf shape :kind))
           (arity-kind (when (member kind '(:missing-values :extra-values)) kind)))
      (when (and (or path arity-kind)
                 (finite-list-p path) (every (lambda (step) (typep step '(integer 0 *))) path)
                 (declared-return-path-p returns path shape arity-kind registry))
        (if path (first path) :arity)))))

(defun fixed-return-clause (shapes returns registry)
  "Identify a fixed arity failure or the set of declared outer positions that failed."
  (when (finite-list-p shapes)
    (let ((positions nil))
      (dolist (shape shapes)
        (let ((position (fixed-return-position shape returns registry)))
          (case position
            ((nil) (return-from fixed-return-clause nil))
            (:arity (return-from fixed-return-clause (when (null (rest shapes)) :arity)))
            (t (push position positions)))))
      (when positions
        (cons :return-positions
              (loop for (index next) on (sort positions #'<)
                    unless (eql index next) collect index))))))

(defun indexed-clause (kind index forms)
  "Identify a zero-based form in the matched declaration."
  (when (and (typep index '(integer 0 *)) (< index (length forms)))
    (list kind index)))

(defun declared-outcome-clause (inner contract selected-case registry)
  "Locate the unwrapped failure INNER within the outcome declared for SELECTED-CASE."
  (multiple-value-bind (returns signals post post-forms values-post-p state-post state-forms)
      (function-case-outcome-parts contract selected-case)
    (declare (ignore post state-post))
    (case (first inner)
      ((:return-value :return-values)
       (case (second inner)
         (:postcondition
          (let ((detail (third inner)))
            (when (and (eq (first inner) (if values-post-p :return-values :return-value))
                       (record-p detail '(:post-form)))
              (indexed-clause :post (getf detail :post-form) post-forms))))
         (:return-spec
          (typecase returns
            (return-values-spec
             (when (eq (first inner) :return-values)
               (fixed-return-clause (third inner) returns registry)))
            (null nil)
            (t (when (eq (first inner) :return-value) :returns))))))
      ((:missing-condition :condition-spec) (when signals :signals))
      (:state-postcondition (indexed-clause :state-post (second inner) state-forms))
      (:state-frame
       (let ((frame (function-spec-state-frame contract)))
         (when (and frame (= 3 (length inner)) (assoc (second inner) (state-frame-clauses frame)))
           (list :modifies (second inner))))))))

(defun signature-clause (signature contract registry)
  "Identify a declared location from a signature without evaluating the case guards."
  (multiple-value-bind (case-name inner) (case-signature-parts signature)
    (let* ((cases (function-spec-cases contract))
           (selected (find case-name cases :key #'function-case-name)))
      (when (if cases selected (null case-name))
        (let ((clause (declared-outcome-clause inner contract selected registry)))
          (when clause (list case-name clause)))))))

(defun compare-recheck-failure (definition saved observation registry)
  "Return the legacy failure verdict and the independent declaration-location comparison."
  (let* ((original (getf saved :signature))
         (current (trial-observation-signature observation))
         (status (if (saved-failure-matches-p original current
                                              (trial-observation-reason observation))
                     :same-failure :different-failure)))
    (values status
            (if (typep definition 'function-spec)
                (let ((before (signature-clause original definition registry))
                      (after (signature-clause current definition registry)))
                  (cond ((not (and before after)) :unknown)
                        ((equal before after) :same)
                        (t :different)))
                :unknown))))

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
              (cond
                ((eq :fixture (observation-failure-phase observation))
                 (result :fixture-error (trial-observation-reason observation) projected))
                ((eq :rejected (trial-observation-status observation))
                 (result :precondition-rejected nil projected))
                ((eq :passed (trial-observation-status observation)) (result :passed nil projected))
                ((eq :contract-error (trial-observation-reason observation))
                 (result :contract-error nil projected))
                (t (multiple-value-bind (status clause-match)
                       (compare-recheck-failure definition saved observation registry)
                     (result status nil projected clause-match))))))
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
                (cond
                  ((trial-observation-arguments-mutated-p observation)
                   (outcome :unsupported :input-mutated))
                  ((eq (trial-observation-status observation) :rejected)
                   (outcome :precondition-rejected))
                  ((eq (trial-observation-status observation) :passed) (outcome :passed))
                  ((eq (trial-observation-reason observation) :contract-error)
                   (outcome :contract-error (trial-observation-condition-report observation)))
                  (t (multiple-value-bind (status clause-match)
                         (compare-recheck-failure definition saved observation registry)
                       (outcome status nil observation clause-match)))))))
        (error (condition)
          (outcome :contract-error (type-of condition)))))))

;;;; src/requirement-check.lisp

(defpackage #:cl-spec/src/requirement-check
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:import-from #:cl-spec/src/contract-runner #:check-contracts)
  (:import-from #:cl-spec/src/evidence #:assess-evidence-summary)
  (:import-from #:cl-spec/src/execution #:snapshot-value)
  (:import-from #:cl-spec/src/law-requirements #:requirements-data)
  (:import-from #:cl-spec/src/registry
                #:*registry* #:check-registry #:registry-revision #:registry-observation)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:export #:assess-requirements #:check-requirements
           #:assess-requirement-report #:check-requirement-evidence))

(in-package #:cl-spec/src/requirement-check)

(defun declaration-identity (report row)
  (list :law (getf row :law) :roots (getf (getf report :declaration) :law-sets)
        :law-sets (getf report :law-sets)
        :unknown-law-sets (getf report :unknown-law-sets)
        :specification (getf row :specification)))

(defun evidence-record (report row entry registry-observation)
  ;; The suite only assesses result envelopes whose identities match the selector.
  (let ((result (when (getf entry :assessment) (getf entry :result))))
    (list :schema-version 1 :record-kind :requirement-evidence
          :target (getf report :target) :key (getf row :key)
          :identity (declaration-identity report row)
          :planned-digest (getf row :definition-digest)
          :run-digest (getf result :definition-digest)
          :registry-observation registry-observation
          :digest-omissions (getf result :digest-omissions)
          :seed (getf entry :seed) :execution-status (getf entry :status)
          :violation-p (or (eq :failed (getf entry :status))
                           (eq :failed (getf (getf result :failure) :status)))
          :condition-p (not (null (getf entry :condition)))
          :summary (getf result :evidence))))

(defun evidence-record-p (record)
  (and (finite-list-p record) (evenp (length record))
       (eql 1 (getf record :schema-version))
       (eq :requirement-evidence (getf record :record-kind))
       (symbolp (getf record :target)) (consp (getf record :key))
       (getf record :identity)))

(defun evidence-freshness (saved report row)
  (let ((current (getf row :definition-digest))
        (planned (getf saved :planned-digest))
        (observed (getf saved :run-digest)))
    (cond
      ((or (not (equal (getf saved :identity) (declaration-identity report row)))
           (and current planned (not (equal current planned)))
           (and planned observed (not (equal planned observed)))
           (and current observed (not (equal current observed))))
       :stale)
      ((and current planned observed
            (eq :stable (getf saved :registry-observation))
            (eq :stable (getf report :registry-observation)))
       :declarations-match)
      (t :unknown))))

(defun judge-evidence (saved report row policy)
  (let* ((summary (getf saved :summary))
         (assessment (when summary (assess-evidence-summary summary policy)))
         (freshness (evidence-freshness saved report row))
         (status (getf saved :execution-status))
         (verdict (cond
                    ((eq freshness :stale) :stale-evidence)
                    ((and (eq freshness :declarations-match) (getf saved :violation-p))
                     :violation)
                    ((or (getf saved :condition-p)
                         (not (member status '(:passed :failed))))
                     :execution-error)
                    ((eq freshness :unknown) :evidence-unknown)
                    ((eq :satisfied (getf assessment :assessment)) :satisfied)
                    ((eq :insufficient (getf assessment :assessment)) :insufficient-evidence)
                    (t :evidence-unknown))))
    (list :freshness freshness :runtime-freshness :unknown
          :execution-status status :verdict verdict :assessment assessment
          :untracked (getf report :digest-exclusions)
          :declared-helpers (getf (getf row :law) :helpers)
          :saved saved)))

(defun requirement-row-status (row judgements)
  (cond
    ((null (getf row :law)) :unknown-law)
    (t
     (case (getf row :binding-status)
       ((:unmapped :missing) :missing-specification)
       (:not-applicable :not-applicable)
       (:target-mismatch :target-mismatch)
       (:bound
        (if judgements
            (find-if (lambda (candidate)
                       (find candidate judgements :key (lambda (item) (getf item :verdict))))
                     '(:violation :execution-error :satisfied :insufficient-evidence
                       :evidence-unknown :stale-evidence))
            :unverified))))))

(defun requirement-verdict (report rows)
  (cond
    ((getf report :diagnostics) :unsatisfied)
    ((eq :not-required (getf report :status)) :not-required)
    ((null rows) :empty)
    ((every (lambda (row) (eq :not-applicable (getf row :status))) rows) :not-applicable)
    ((every (lambda (row) (member (getf row :status) '(:not-applicable :satisfied))) rows)
     :satisfied)
    (t :unsatisfied)))

(defun assess-requirement-report (report evidence)
  "Add judgements for validated EVIDENCE to a fresh, caller-owned REPORT."
  (let ((index (make-hash-table :test #'equal))
        (used (make-hash-table :test #'equal))
        (policy (getf (getf report :declaration) :policy))
        (target (getf report :target)))
    (dolist (record evidence)
      (when (eq target (getf record :target))
        (push record (gethash (getf record :key) index))))
    (let ((rows
             (loop for row in (getf report :obligations)
                   for key = (getf row :key)
                   for judgements = (loop for record in (reverse (gethash key index))
                                          collect (judge-evidence record report row policy))
                   do (setf (gethash key used) t)
                   collect (append row (list :status (requirement-row-status row judgements)
                                             :evidence judgements))))
           (unused (loop for record in evidence
                         when (and (eq target (getf record :target))
                                   (not (gethash (getf record :key) used)))
                           collect (list :freshness :stale :reason :obligation-removed
                                         :saved record))))
      (setf (getf report :obligations) rows
            (getf report :verdict) (requirement-verdict report rows)
            (getf report :unused-evidence) unused)
      report)))

(defun check-requirement-evidence (evidence &optional (operator 'assess-requirements))
  "Validate saved requirement EVIDENCE and return the original list."
  (unless (and (finite-list-p evidence) (every #'evidence-record-p evidence))
    (error 'invalid-argument :operator operator :argument :evidence
                             :datum evidence :reason "expected version-one requirement evidence"))
  evidence)

(defun assess-requirements (target &key evidence (registry *registry*))
  "Compare saved CHECK-REQUIREMENTS evidence with TARGET's current declaration and policy.
EVIDENCE is a list of trusted version-one records produced by CHECK-REQUIREMENTS.
This query does not execute specifications. Evidence for other targets is ignored."
  (check-requirement-evidence evidence)
  (snapshot-value
   (assess-requirement-report (requirements-data target :registry registry) evidence)))

(defun check-requirements (target &key (seeds '(:fresh)) profile trials options
                                      (registry *registry*))
  "Execute TARGET's bound obligations through CHECK-CONTRACTS and return a requirement report.
REGISTRY selects declarations and their references. Callbacks see the caller's *REGISTRY*.
SEEDS, PROFILE, TRIALS and OPTIONS are forwarded to the suite runner. Keep the Registry
and executable code stable during a check. :SUITE holds its original report and :EVIDENCE
holds saved records for ASSESS-REQUIREMENTS. Each distinct bound definition runs once per seed."
  (let* ((registry (check-registry registry 'check-requirements))
         (revision (registry-revision registry))
         (plan (requirements-data target :registry registry))
         (bound (unless (eq :changed (getf plan :registry-observation))
                  (remove-if-not (lambda (row)
                                   (and (getf row :law) (eq :bound (getf row :binding-status))))
                                 (getf plan :obligations))))
         (names (remove-duplicates (mapcar (lambda (row) (getf row :specification)) bound)
                                   :test #'equal))
         (suite (when names
                  (check-contracts :names names :seeds seeds :profile profile :trials trials
                                   :options options :registry registry
                                   :policy (getf (getf plan :declaration) :policy))))
         (observation (registry-observation registry revision))
         (evidence
           (loop for entry in (getf suite :entries)
                 for selector = (list (getf entry :kind) (getf entry :name))
                 append (loop for row in bound
                              when (equal selector (getf row :specification))
                                collect (evidence-record plan row entry observation))))
         (report (assess-requirements target :evidence evidence :registry registry)))
    (setf (getf report :suite) suite
          (getf report :run-registry-observation) observation
          (getf report :plan-diagnostics) (getf plan :diagnostics)
          (getf report :evidence) (snapshot-value evidence))
    report))

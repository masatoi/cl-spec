;;;; mutation.lisp

(defpackage #:cl-spec/mutation
  (:use #:cl)
  (:import-from #:cl-spec/main
                #:*registry* #:find-function-spec #:function-spec-data #:check-call
                #:call-check-result-observation #:check-function #:property-result-status
                #:property-result-failure-evidence #:property-result-shrunk-evidence
                #:evidence-summary #:invalid-argument
                #:property-result-provenance #:property-result-options)
  (:import-from #:cl-spec/src/utils/arguments #:check-keyword-arguments)
  (:import-from #:cl-spec/src/function-spec-definition #:state-observing-contract-p)
  (:import-from #:cl-spec/src/function-spec #:*target-case*)
  (:import-from #:cl-spec/src/trial-report
                #:*trial-report-context* #:report-counts #:report-original #:report-candidate)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/execution #:snapshot-value)
  (:import-from #:cl-spec/src/definition-validation
                #:finite-definition-form-p #:definition-keyword-plist-p)
  (:import-from #:cl-spec/src/mutation-evidence
                #:scalar-p #:signature-equal-p #:evidence #:witness-data
                #:passing-verdict #:failure-verdict
                #:baseline-problem #:matching-calls-p #:verdict-counts)
  (:export #:target #:check-mutations))

(in-package #:cl-spec/mutation)

(defvar *implementation* nil)

(defvar *record-call* nil)

(defvar *contract-registry* nil
  "The registry supplying the contract. Callbacks keep the caller's *REGISTRY*.")

(defun call-implementation (arguments)
  "Apply the current implementation, leaving the check if it exhausts a resource.

An exhausted stack signals a STORAGE-CONDITION outside ERROR, which the ordinary
checker lets escape. Turning it into an ERROR could satisfy a :SIGNALS clause, so
throw evidence of an unexpected signal to the comparison instead."
  (handler-case (apply *implementation* arguments)
    ((and storage-condition (not error)) (condition)
      (throw 'exhausted
        (list :arguments arguments :status :error :reason :condition
              :case *target-case* :signature nil
              :outcome (list :kind :signaled :condition-type (type-of condition))
              :problem nil)))))

(defun target (&rest arguments)
  "Dispatch the evaluation contract to the current implementation.

Declare a function spec for this symbol in a dedicated registry. CHECK-MUTATIONS
binds the implementation for each check without changing a global definition."
  (unless *implementation* (error "TARGET requires an active mutation check."))
  (cond (*record-call*
         (funcall *record-call* :arguments arguments)
         (let ((results (multiple-value-list (call-implementation arguments))))
           (funcall *record-call* :values results)
           (values-list results)))
        (t (call-implementation arguments))))

(defun inputs-p (inputs)
  (and (finite-list-p inputs)
       (every (lambda (args) (and (finite-list-p args) (every #'scalar-p args))) inputs)))

(defun identifier-p (value)
  (and (stringp value) (plusp (length (string-trim '(#\Space #\Tab #\Newline #\Return) value)))))

(defun refuse (key value reason)
  (error 'invalid-argument :operator 'check-mutations :argument key :datum value :reason reason))

(defun failure-signature-p (signature)
  "Require an explicit clause, optionally preceded by the case name."
  (and (consp signature) (finite-list-p signature) (finite-definition-form-p signature)
       (let ((body (if (eq (first signature) :case)
                       (and (keywordp (second signature)) (cddr signature))
                       signature)))
         (or (equal body '(:missing-condition))
             (and (= (length body) 3)
                  (member (first body) '(:return-value :return-values))
                  (let ((detail (third body)))
                    (and (consp detail) (finite-list-p detail)
                         (case (second body)
                           (:postcondition
                            (and (= (length detail) 2) (eq (car detail) :post-form)
                                 (typep (second detail) '(integer 0 *))))
                           (:return-spec
                            (every (lambda (part)
                                     (and (definition-keyword-plist-p part)
                                          (keywordp (getf part :kind))))
                                   detail))))))))))

(defun validate-implementations (implementations examples)
  "Reject ambiguous labels or incomplete comparisons before invoking any user code."
  (unless (and (finite-list-p implementations) (rest implementations))
    (refuse :implementations implementations "supply a reference and candidates"))
  (let ((seen (make-hash-table :test #'eq)))
    (loop for entry in implementations for first = t then nil
          do (unless (definition-keyword-plist-p entry)
               (refuse :implementations entry "use a plist with unique keyword keys"))
             (let* ((id (getf entry :id)) (role (getf entry :role))
                    (keys (loop for key in entry by #'cddr collect key))
                    (required (case role
                                (:mutant '(:id :role :function :witness :expected))
                                (:equivalent '(:id :role :reason))
                                (otherwise '(:id :role :function)))))
               (unless (and (keywordp id) (not (gethash id seen))
                            (if first (eq role :reference)
                                (member role '(:mutant :alternative :equivalent)))
                            (null (set-exclusive-or keys required))
                            (if (eq role :equivalent)
                                (identifier-p (getf entry :reason))
                                (functionp (getf entry :function))))
                 (refuse :implementations entry "check ID, role and required keys"))
               (setf (gethash id seen) t)
               (when (eq role :mutant)
                 (let ((expected (getf entry :expected)) (witness (getf entry :witness)))
                   (unless (and (failure-signature-p expected)
                                (inputs-p (list witness)) (member witness examples :test #'equal))
                     (refuse :implementations entry "check failure signature and witness"))))))))

(defun observe (implementation arguments)
  (let ((*implementation* implementation))
    (catch 'exhausted
      (handler-case (evidence (call-check-result-observation
                               (check-call 'target arguments :registry *contract-registry*)))
        ((or error storage-condition) (condition)
          (list :arguments arguments :status :error :problem :check-error
                :condition-type (type-of condition)))))))

(defun rechecker (reference implementation)
  (lambda (args)
    (values (observe reference args) (observe implementation args))))

(defun direct-row (inputs entry witness recheck &optional references)
  "Count ordinary checks on the entire fixed or common input list until a comparison breaks."
  (let ((implementation (getf entry :function)) (role (getf entry :role))
        (expected (getf entry :expected))
        (first nil) (decision nil) (checked 0) (violations 0) (prior nil))
    (dolist (args inputs)
      (let* ((observation (observe implementation args))
             (status (getf observation :status)))
        (when references
          (cond ((eq role :reference)
                 (when (nth-value 1 (gethash args references))
                   (setf (gethash args references) observation)))
                ((and (eq role :mutant) (equal args (getf entry :witness)))
                 (setf witness (witness-data args (gethash args references) observation)))))
        (when (member status '(:passed :failed)) (incf checked))
        (unless (and (eq :passed status) (not (getf observation :problem)))
          ;; Retest the first matching witness. Preserve it separately if a later
          ;; call hits a different clause or the checker itself fails.
          (unless (and first (eq :failed status) (not (getf observation :problem))
                       (signature-equal-p expected (getf observation :signature)))
            (setf prior (when first (list :first first :recheck (getf decision :recheck)))
                  first observation
                  decision (failure-verdict observation role expected recheck))
            (unless (eq (getf decision :verdict) :detected) (return)))
          (incf violations))))
    (values (append (list :checked checked :violations violations :first first)
                    (when prior (list :prior-detection prior))
                    (or decision (passing-verdict role witness)))
            witness)))

(defun run-once (implementation seed trials)
  "Run the ordinary checker, keeping all calls separate from its measured trial counts.

Return the run and its calls. A run that exhausted a resource has no result, so
take its counts and any original failure from the report of completed trials."
  (let* ((calls nil) (problem nil) (problem-call nil) (report nil)
         (*implementation* implementation)
         (*record-call*
           (lambda (kind items)
             (when (eq kind :arguments)
               (push items calls)
               (unless report (setf report *trial-report-context*)))
             (unless (or problem (every #'scalar-p items))
               (setf problem (if (eq kind :arguments) :unsupported-input :unsupported-value)
                     problem-call (length calls))))))
    (labels ((finish (status checked rejected &rest details)
               ;; Shrink calls follow the original failure. A signalling call can
               ;; reach the target without increasing the checked count.
               (when (and problem-call checked
                          (case status
                            (:failed (> problem-call checked))
                            (:error (> problem-call (1+ checked)))))
                 (setf problem nil))
               (values (append (list :status status :checked checked :rejected rejected
                                     :calls (length calls))
                               details (list :problem problem))
                       (reverse calls)))
             (interrupted (origin stopped)
               (let ((counts (and report (report-counts report)))
                     (failure (evidence (and report (report-original report)))))
                 (finish (if failure (getf failure :status) :error)
                         (when counts (+ (getf counts :passed) (getf counts :failed)))
                         (getf counts :rejected)
                         :original (or failure stopped)
                         :interruption
                         (when failure
                           (list :phase :shrinking :origin origin
                                 :arguments (getf stopped :arguments) :case (getf stopped :case)
                                 :condition-type
                                 (getf (getf stopped :outcome) :condition-type)))))))
      (interrupted
       :implementation
       (catch 'exhausted
         (return-from run-once
           (handler-case
               (let* ((result (check-function 'target :seed seed :trials trials
                                                      :registry *contract-registry*))
                      (dim (find :checked-trials (getf (evidence-summary result) :dimensions)
                                 :key (lambda (item) (getf item :kind)))))
                 (finish (property-result-status result)
                         (when (eq :collected (getf dim :availability)) (getf dim :value))
                         (getf (getf dim :counts) :rejected)
                         :original (evidence (property-result-failure-evidence result))
                         :shrunk (evidence (property-result-shrunk-evidence result))
                         :options (property-result-options result)
                         :provenance (property-result-provenance result)))
             ((or error storage-condition) (condition)
               ;; A contract callback can also exhaust the stack on a shrink candidate,
               ;; before the target sees it. The last call may have another input.
               (if (and report (report-original report) (not (typep condition 'error)))
                   (interrupted :contract
                                (list* :outcome (list :condition-type (type-of condition))
                                       (or (report-candidate report)
                                           '(:arguments :not-collected))))
                   (list :status :error :problem :check-error
                         :condition-type (type-of condition)))))))))))

(defun generated-row (entry witness recheck inputs seed trials rejected)
  (multiple-value-bind (run calls) (run-once (getf entry :function) seed trials)
    (let* ((status (getf run :status)) (role (getf entry :role))
           (decision
             (cond ((getf run :problem) '(:verdict :inconclusive))
                   ((or (null (getf run :checked)) (null (getf run :rejected))
                        (and (eq status :error) (null (getf run :original))))
                    '(:verdict :inconclusive :problem :incomplete-evidence))
                   ((and (eq status :error) (getf (getf run :original) :problem))
                    (list :verdict :inconclusive :problem (getf (getf run :original) :problem)))
                   ((or (not (matching-calls-p run calls inputs))
                        (and (eq status :passed) (/= rejected (getf run :rejected))))
                    '(:verdict :investigate :problem :input-mismatch))
                   ((eq status :passed) (passing-verdict role witness))
                   (t (failure-verdict (getf run :original) role (getf entry :expected) recheck)))))
      (when (getf decision :problem) (remf run :problem))
      (append decision run))))

(defun implementation-row (entry reference examples references baseline inputs seed trials)
  (let* ((id (getf entry :id)) (role (getf entry :role))
         (recheck (rechecker reference (getf entry :function)))
         (excluded (when (eq role :equivalent) '(:verdict :excluded)))
         (unavailable (when (and baseline (not inputs))
                        (list :verdict :inconclusive :problem (getf baseline :problem)))))
    (multiple-value-bind (fixed witness)
        (cond (excluded excluded)
              (references (direct-row examples entry nil recheck references))
              (t '(:verdict :inconclusive :problem :reference)))
      ;; An unrelated fixed call may have stopped either implementation
      ;; before the witness. Its evidence belongs to all three columns.
      (when (and (eq role :mutant) (not witness))
        (let* ((args (getf entry :witness))
               (ref (observe reference args))
               (other (when (and (eq :passed (getf ref :status)) (not (getf ref :problem)))
                        (observe (getf entry :function) args))))
          (setf witness (witness-data args ref other))))
      (append
       (list :id id :role role)
       (when excluded (list :reason (getf entry :reason)))
       (when (eq role :mutant) (list :witness witness :expected (getf entry :expected)))
       (list :fixed fixed)
       (when baseline
         (list :common (or excluded unavailable (direct-row inputs entry witness recheck))
               :generated (or excluded unavailable
                              (generated-row entry witness recheck inputs seed trials
                                             (getf baseline :rejected)))))))))

(defun compare-implementations (entries examples seed trials minimum expected expected-p)
  (let* ((base (first entries)) (reference (getf base :function))
         (references (make-hash-table :test #'equal))
         (fixed (progn
                  (dolist (entry (rest entries))
                    (when (eq :mutant (getf entry :role))
                      (setf (gethash (getf entry :witness) references) nil)))
                  (direct-row examples base nil nil references)))
         (fixed-ok (eq :accepted (getf fixed :verdict))))
    (multiple-value-bind (baseline calls)
        (when trials
          (if (and expected-p (not expected))
              (list :status :not-run :problem :missing-inputs)
              (run-once reference seed trials)))
      (let* ((problem (when trials
                        (baseline-problem baseline calls trials minimum expected expected-p)))
             (inputs (unless problem calls))
             (result (if problem (list :verdict :inconclusive :problem problem)
                         '(:verdict :accepted))))
        (when problem (setf (getf baseline :problem) problem))
        (values
         (cons (append (list :id (getf base :id) :role :reference :fixed fixed)
                       (when trials
                         (list :common (append result (when inputs (list :checked (length inputs))))
                               :generated (list* :verdict (getf result :verdict) baseline))))
               (loop for entry in (rest entries)
                     collect (implementation-row entry reference examples
                                                 (when fixed-ok references) baseline
                                                 inputs seed trials)))
         baseline inputs)))))

(defun check-mutations (name implementations &rest settings
                        &key revision examples (seed nil seed-p) (trials nil trials-p)
                          (minimum-checked 1) (expected-inputs nil expected-p)
                          (registry *registry*) &allow-other-keys)
  "Compare pure implementations against the function spec for TARGET in REGISTRY.

NAME labels the contract and REVISION identifies the evaluated source. Supply
a nonempty list of raw argument lists as EXAMPLES. IMPLEMENTATIONS contains a
reference followed by alternatives, mutants or documented equivalents. Each
entry has a unique :ID, a :ROLE and a :FUNCTION, except equivalents which
instead require a :REASON. Mutants also need a :WITNESS from EXAMPLES and
the exact :EXPECTED failure signature. Use immutable scalar arguments and values.

Supply both SEED and TRIALS for generated comparisons. MINIMUM-CHECKED applies
to the complete reference run. EXPECTED-INPUTS may pin its admitted call list.
The returned plist keeps fixed checks, common inputs and first-failure runs
separate. No verdict changes execution status, evidence policy or a definition."
  (check-keyword-arguments settings
                           '(:revision :examples :seed :trials :minimum-checked
                             :expected-inputs :registry)
                           'check-mutations)
  (unless (definition-keyword-plist-p settings)
    (refuse :settings settings "use unique keyword arguments"))
  (unless (keywordp name) (refuse :name name "supply a keyword label"))
  (unless (identifier-p revision) (refuse :revision revision "supply a nonblank string"))
  (unless (and examples (inputs-p examples))
    (refuse :examples examples "supply a nonempty list of scalar argument lists"))
  (unless (and (eq seed-p trials-p) (typep minimum-checked '(integer 1 *))
               (or (not seed-p)
                   (and (typep seed '(integer 0 *)) (typep trials '(integer 0 *))))
               (or (not expected-p) (and trials-p (inputs-p expected-inputs))))
    (refuse :settings settings "check seed, trial count, minimum and expected input list"))
  (validate-implementations implementations examples)
  (let ((*contract-registry* registry)
        (contract (find-function-spec 'target registry)))
    (unless (and contract (not (state-observing-contract-p contract)))
      (refuse :registry registry "register a stateless function spec for TARGET"))
    (let ((data (function-spec-data 'target :registry registry)))
      (multiple-value-bind (rows baseline inputs)
          (compare-implementations implementations examples seed trials minimum-checked
                                   expected-inputs expected-p)
        (snapshot-value
         (list :schema-version 1 :record-kind :mutation-report
               :contract name :revision revision
               :definition-digest (getf data :definition-digest)
               :definition-digest-complete (getf data :definition-digest-complete)
               :conditions (getf data :condition-names)
               :cl-spec-version (asdf:component-version (asdf:find-system "cl-spec"))
               :lisp (list (lisp-implementation-type) (lisp-implementation-version))
               :examples examples :seed seed :trials trials :minimum-checked minimum-checked
               :baseline baseline :inputs inputs :rows rows
               :counts (verdict-counts rows
                                       (if trials '(:fixed :common :generated) '(:fixed)))))))))

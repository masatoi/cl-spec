;;;; eval/function-mutations.lisp

(defpackage #:cl-spec/eval/function-mutations
  (:use #:cl)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry #:defspec-function #:defgenerator
                #:function-spec-data #:check-call #:call-check-result-observation
                #:check-function #:property-result-status #:property-result-failure-evidence
                #:property-result-shrunk-evidence #:trial-observation-arguments
                #:trial-observation-status #:trial-observation-case #:trial-observation-reason
                #:trial-observation-signature #:trial-observation-explanation #:evidence-summary)
  (:import-from #:cl-spec/src/backends/check-it)
  (:export #:withdrawal-matrix #:generated-comparisons #:outcome-matrix #:summarize-comparisons))

(in-package #:cl-spec/eval/function-mutations)

;;; Only the pure integer examples below are supported. The target and registry
;;; are local to one evaluation. No existing function definition is replaced.

(defvar *implementation*)
(defvar *record-call* nil)

(defun probe (&rest arguments)
  (when *record-call* (funcall *record-call* arguments))
  (apply *implementation* arguments))

(defun observe (implementation arguments)
  (let ((*implementation* implementation))
    (call-check-result-observation (check-call 'probe arguments))))

(defun evidence (observation)
  (when observation
    (list :arguments (trial-observation-arguments observation)
          :status (trial-observation-status observation)
          :reason (trial-observation-reason observation)
          :case (trial-observation-case observation)
          :signature (trial-observation-signature observation))))

(defun expected-failure-p (observation signature)
  ;; A return-spec failure can also mean the checker itself signalled.
  ;; Accept only our explicit, complete signatures, including case and clause.
  (and (eq :failed (trial-observation-status observation))
       signature
       (equal signature (trial-observation-signature observation))))

(defun adjudicate (observation reference role implementation expected)
  (let ((status (trial-observation-status observation))
        (reason (trial-observation-reason observation)))
    (cond
      ((eq role :reference) :inconclusive)
      ((and (eq reason :return-spec)
            (not (every (lambda (error) (member (getf error :kind) '(:not-member :type-failed)))
                        (getf (trial-observation-explanation observation) :errors))))
       :inconclusive)
      ((and (eq role :alternative)
            (or (eq status :failed) (member reason '(:condition :condition-spec))))
       :false-rejection)
      ((and (eq status :error) (member reason '(:condition :condition-spec))) :investigate)
      ((not (eq status :failed)) :inconclusive)
      ((not (expected-failure-p observation expected)) :investigate)
      (t
       (let ((arguments (trial-observation-arguments observation)))
         (cond
           ((not (eq :passed (trial-observation-status (observe reference arguments))))
            :inconclusive)
           ((expected-failure-p (observe implementation arguments) expected) :detected)
           (t :investigate)))))))

(defun passing-verdict (role)
  (if (eq role :mutant) :missed :accepted))

(defun direct-row (inputs reference id role implementation expected)
  (let ((first nil) (checked 0) (violations 0) (verdict nil))
    (dolist (args inputs)
      (let* ((observation (observe implementation args))
             (status (trial-observation-status observation)))
        (when (member status '(:passed :failed)) (incf checked))
        (unless (eq status :passed)
          (let ((match (expected-failure-p observation expected)))
            ;; Retest the first witness. A different failure invalidates the
            ;; clean comparison even if an earlier input detected the mutant.
            (unless (and first match)
              (setf first (evidence observation)
                    verdict (adjudicate observation reference role implementation expected))
              (unless (eq verdict :detected) (return)))
            (incf violations)))))
    (list :id id :role role :checked checked :violations violations :first first
          :verdict (or verdict (if (plusp checked) (passing-verdict role) :inconclusive)))))

(defun direct-rows (inputs candidates expected)
  (let* ((reference (third (first candidates)))
         (base (direct-row inputs reference :reference :reference reference expected)))
    (cons base
          (loop for (id role implementation) in (rest candidates)
                collect (if (eq :accepted (getf base :verdict))
                            (direct-row inputs reference id role implementation expected)
                            (list :id id :role role :verdict :inconclusive
                                  :problem :reference))))))

(defun withdrawal-candidates ()
  (list (list :reference :reference #'-)
        (list :alternative :alternative (lambda (b a) (+ b (- a))))
        (list :zero :mutant (constantly 0))
        (list :add :mutant #'+)
        (list :unchanged :mutant (lambda (b a) (declare (ignore a)) b))
        (list :double :mutant (lambda (b a) (- b a a)))
        (list :extra :mutant (lambda (b a) (- b a 1)))))

(defun register-withdrawal (contract)
  (ecase contract
    (:nonnegative
     (defspec-function probe
       (:args (b (range integer 0 100)) (a (range integer 0 100)))
       (:pre (<= a b)) (:returns integer)
       (:post ((:nonnegative) (>= result 0)))))
    (:exact
     (defspec-function probe
       (:args (b (range integer 0 100)) (a (range integer 0 100)))
       (:pre (<= a b)) (:returns integer)
       (:post ((:balance) (= result (- b a))))))))

(defparameter *first-post-signature* '(:return-value :postcondition (:post-form 0)))

(defun contract-header (name)
  (let ((data (function-spec-data 'probe)))
    (list :contract name :definition-digest (getf data :definition-digest)
          :definition-digest-complete (getf data :definition-digest-complete)
          :conditions (getf data :condition-names))))

(defun withdrawal-matrix ()
  "Check all 5,151 admissible withdrawals against both postconditions."
  (let ((inputs (loop for b from 0 to 100
                      append (loop for a from 0 to b collect (list b a)))))
    (loop for name in '(:nonnegative :exact)
          for *registry* = (make-hash-table-registry)
          do (register-withdrawal name)
          collect (append (contract-header name)
                          (list :rows (direct-rows inputs (withdrawal-candidates)
                                                   *first-post-signature*))))))

(define-condition absent (error) ())

(defun register-lookup (contract)
  (ecase contract
    (:returns-only
     (defspec-function probe
       (:args (x (range integer 0 1)))
       (:cases (:missing (:when (zerop x)) (:returns (member nil)))
               (:present (:when (plusp x)) (:returns integer)))))
    (:either
     (defspec-function probe
       (:args (x (range integer 0 1)))
       (:cases (:missing (:when (zerop x))
                         (:either (:returns (member nil)) (:signals (type absent))))
               (:present (:when (plusp x)) (:returns integer)))))
    (:broad
     (defspec-function probe
       (:args (x (range integer 0 1)))
       (:cases (:missing (:when (zerop x))
                         (:either (:returns (member nil)) (:signals (type error))))
               (:present (:when (plusp x)) (:returns integer)))))))

(defun outcome-matrix ()
  "Check an existing key, then compare two valid and two invalid results for a missing key."
  (let ((candidates (list (list :reference :reference (lambda (x) (and (plusp x) x)))
                          (list :absent :alternative (lambda (x) (if (zerop x) (error 'absent) x)))
                          (list :one :mutant (constantly 1))
                          (list :unrelated-error :mutant
                                (lambda (x) (if (zerop x) (error "Unexpected error") x)))))
        (signature '(:case :missing :return-value :return-spec
                     ((:kind :not-member :expected (:member nil))))))
    (loop for name in '(:returns-only :either :broad)
          for *registry* = (make-hash-table-registry)
          do (register-lookup name)
          collect (append (contract-header name)
                          (list :rows (direct-rows '((1) (0)) candidates signature))))))

;;; The common inputs are the complete, admitted, integer-only arguments of
;;; a passing reference run. A failing call can be followed by shrink calls.

(defvar *script* nil)

(defun run-once (implementation seed trials script)
  (let* ((calls nil)
         (*implementation* implementation)
         (*script* script)
         (*record-call* (lambda (args) (push args calls)))
         (run (check-function 'probe :seed seed :trials trials))
         (dim (find :checked-trials (getf (evidence-summary run) :dimensions)
                    :key (lambda (item) (getf item :kind))))
         (counts (getf dim :counts)))
    (values (list :status (property-result-status run)
                  :checked (when (eq :collected (getf dim :availability)) (getf dim :value))
                  :rejected (getf counts :rejected) :calls (length calls)
                  :original (evidence (property-result-failure-evidence run))
                  :shrunk (evidence (property-result-shrunk-evidence run)))
            (nreverse calls)
            (property-result-failure-evidence run))))

(defun usable-baseline-p (run inputs trials minimum)
  (and (eq :passed (getf run :status))
       (getf run :checked) (getf run :rejected)
       (<= minimum (getf run :checked))
       (= (length inputs) (getf run :checked))
       (= trials (+ (length inputs) (getf run :rejected)))))

(defun generated-verdict (run calls observation inputs reference role implementation)
  (let ((checked (getf run :checked)) (status (getf run :status)))
    (cond
      ((or (null checked) (null (getf run :rejected))) :inconclusive)
      ((eq status :passed)
       (if (and (= checked (length inputs)) (equal calls inputs))
           (passing-verdict role)
           :investigate))
      ((eq status :failed)
       ;; The prefix assumption is checked, never applied to arbitrary subjects.
       (if (and observation (plusp checked) (<= checked (length calls))
                (<= checked (length inputs))
                (equal (subseq calls 0 checked) (subseq inputs 0 checked))
                (equal (trial-observation-arguments observation) (nth (1- checked) inputs)))
           (adjudicate observation reference role implementation *first-post-signature*)
           :investigate))
      ((and (eq status :error) observation
            (member (trial-observation-reason observation) '(:condition :condition-spec)))
       (adjudicate observation reference role implementation *first-post-signature*))
      (t :inconclusive))))

(defun compare-implementation (candidate reference fixed inputs seed trials script)
  (destructuring-bind (id role implementation) candidate
    (let ((withheld '(:verdict :inconclusive :problem :reference)))
      (list :id id :role role :fixed fixed
            :common
            (if inputs
                (direct-row inputs reference id role implementation *first-post-signature*)
                withheld)
            :generated
            (if inputs
                (multiple-value-bind (run calls original)
                    (run-once implementation seed trials script)
                  (list* :verdict (generated-verdict run calls original inputs reference
                                                     role implementation)
                         run))
                withheld)))))

(defun compare-run (name candidates examples seed trials minimum
                    &optional (script nil scripted-p))
  (let ((reference (third (first candidates)))
        (fixed (direct-rows examples candidates *first-post-signature*)))
    (multiple-value-bind (baseline calls)
        (if (and scripted-p (null script))
            (values (list :status :not-run :problem :missing-inputs) nil)
            (run-once reference seed trials script))
      (let ((inputs (when (and (usable-baseline-p baseline calls trials minimum)
                               (or (null script) (equal calls script)))
                      calls)))
        (append (contract-header name)
                (list :seed seed :trials trials :minimum-checked minimum
                      :baseline baseline :inputs inputs
                      :rows (loop for candidate in candidates for result in fixed
                                  collect (compare-implementation candidate reference result
                                                                  inputs seed trials script))))))))

(defun positive-runs (seed trials minimum)
  (let ((*registry* (make-hash-table-registry))
        (candidates (list (list :reference :reference #'identity)
                          (list :positive :mutant (lambda (x) (if (plusp x) (1+ x) x))))))
    (defspec-function probe
      (:args (x (range integer -100 *))) (:returns integer)
      (:post ((:unchanged) (= result x))))
    (let* ((native (compare-run :native candidates '((1)) seed trials minimum))
           (inputs (getf native :inputs))
           (biased (loop for (x) in inputs collect (list (- (mod (abs x) 101))))))
      (defgenerator scripted-input () (pop *script*))
      (defspec-function probe
        (:args (x (range integer -100 *))) (:args-generator scripted-input)
        (:returns integer) (:post ((:unchanged) (= result x))))
      (list native
            (compare-run :scripted candidates '((1)) seed trials minimum inputs)
            (compare-run :nonpositive candidates '((1)) seed trials minimum biased)))))

(defun generated-comparisons (&key (seeds (loop for seed below 20 collect seed))
                                   (trials 200) (minimum-checked 1))
  "Compare fixed examples, complete common inputs and first-failure runs separately.
SEEDS is a finite list of nonnegative integers. TRIALS is a nonnegative integer.
Each seed produces two withdrawal contracts and the positive-input example.
Replay and biased runs are marked NOT-RUN without usable native inputs. See raw
counts before aggregating. A supplied minimum applies to the reference only."
  (check-type trials (integer 0 *))
  (check-type minimum-checked (integer 1 *))
  (unless (list-length seeds)
    (error "SEEDS must be a finite list."))
  (dolist (seed seeds) (check-type seed (integer 0 *)))
  (loop for seed in seeds
        append
        (append
         (loop for name in '(:nonnegative :exact)
               for *registry* = (make-hash-table-registry)
               do (register-withdrawal name)
               collect (compare-run name (withdrawal-candidates) '((100 40) (100 100))
                                    seed trials minimum-checked))
         (positive-runs seed trials minimum-checked))))

(defun summarize-comparisons (reports contract id &key assume-iid)
  "Summarize a mutant in GENERATED-COMPARISONS. Fixed calls never enter these rates.
Withhold rates on incomplete or inconsistent evidence. ASSUME-IID additionally
requests the first-stop estimate for ordinary independent draws only."
  (let ((hits nil) (misses nil) (unknown nil) (investigate nil)
        (common-checked 0) (violations 0) (requested 0) (checked 0))
    (dolist (report reports)
      (when (eq contract (getf report :contract))
        (let* ((seed (getf report :seed))
               (row (find id (getf report :rows) :key (lambda (r) (getf r :id))))
               (common (getf row :common))
               (run (getf row :generated))
               (verdict (getf run :verdict)))
          (unless (eq :mutant (getf row :role)) (error "Unknown mutant ~S for ~S" id contract))
          (cond
            ((or (eq verdict :inconclusive) (eq (getf common :verdict) :inconclusive))
             (push seed unknown))
            ((or (not (member verdict '(:detected :missed)))
                 (not (eq verdict (getf common :verdict)))
                 (not (equal (getf run :original) (getf common :first))))
             (push seed investigate))
            (t
             (if (eq verdict :detected) (push seed hits) (push seed misses))
             (incf requested (getf report :trials))
             (incf checked (getf run :checked))
             (incf common-checked (getf common :checked))
             (incf violations (getf common :violations)))))))
    (unless (or hits misses unknown investigate)
      (error "No reports for contract ~S" contract))
    (let ((complete (and (null unknown) (null investigate) (plusp checked))))
      (list :contract contract :id id :detected-seeds (reverse hits) :missed-seeds (reverse misses)
            :inconclusive-seeds (reverse unknown) :investigate-seeds (reverse investigate)
            :common-violations (and complete violations)
            :common-checked (and complete common-checked)
            :requested (and complete requested) :first-stop-checked (and complete checked)
            :per-200-checked (and complete (/ (* 200 violations) common-checked))
            :per-200-requested (and complete (/ (* 200 violations) requested))
            :first-stop-estimate
            (when (and complete assume-iid (member contract '(:nonnegative :exact :native)))
              (/ (* 200 (length hits)) checked))))))

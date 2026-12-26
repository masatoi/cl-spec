;;;; eval/function-mutations.lisp

(defpackage #:cl-spec/eval/function-mutations
  (:use #:cl)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry #:defspec-function #:defgenerator)
  (:import-from #:cl-spec/mutation #:target #:check-mutations)
  (:import-from #:cl-spec/src/backends/check-it)
  (:export #:withdrawal-matrix #:generated-comparisons #:outcome-matrix #:summarize-comparisons))

(in-package #:cl-spec/eval/function-mutations)

;;; Only the pure integer examples below are supported. The target and registry
;;; are local to one evaluation. No existing function definition is replaced.

(defun withdrawal-candidates ()
  (list (list :reference :reference #'-)
        (list :alternative :alternative (lambda (b a) (+ b (- a))))
        (list :zero :mutant (constantly 0))
        (list :add :mutant #'+)
        (list :unchanged :mutant (lambda (b a) (declare (ignore a)) b))
        (list :double :mutant (lambda (b a) (- b a a)))
        (list :extra :mutant (lambda (b a) (- b a 1)))))

(defun implementations (candidates witness signature)
  (loop for (id role fn) in candidates
        collect (append (list :id id :role role :function fn)
                        (when (eq role :mutant)
                          (list :witness witness :expected signature)))))

(defun fixed-table (name candidates inputs witness signature)
  "Project the fixed column into the compact comparison table."
  (let ((report (check-mutations name (implementations candidates witness signature)
                                 :examples inputs :revision "function-mutations-v1")))
    (setf (getf report :rows)
          (loop for row in (getf report :rows)
                collect (append (list :id (getf row :id) :role (getf row :role))
                                (getf row :fixed))))
    report))

(defun register-withdrawal (contract)
  (ecase contract
    (:nonnegative
     (defspec-function target
       (:args (b (range integer 0 100)) (a (range integer 0 100)))
       (:pre (<= a b)) (:returns integer)
       (:post ((:nonnegative) (>= result 0)))))
    (:exact
     (defspec-function target
       (:args (b (range integer 0 100)) (a (range integer 0 100)))
       (:pre (<= a b)) (:returns integer)
       (:post ((:balance) (= result (- b a))))))))

(defparameter *first-post-signature* '(:return-value :postcondition (:post-form 0)))

(defun withdrawal-matrix ()
  "Check all 5,151 admissible withdrawals against both postconditions."
  (let ((inputs (loop for b from 0 to 100
                      append (loop for a from 0 to b collect (list b a)))))
    (loop for name in '(:nonnegative :exact)
          for *registry* = (make-hash-table-registry)
          do (register-withdrawal name)
          collect (fixed-table name (withdrawal-candidates) inputs '(100 40)
                               *first-post-signature*))))

(define-condition absent (error) ())

(defun register-lookup (contract)
  (ecase contract
    (:returns-only
     (defspec-function target
       (:args (x (range integer 0 1)))
       (:cases (:missing (:when (zerop x)) (:returns (member nil)))
               (:present (:when (plusp x)) (:returns integer)))))
    (:either
     (defspec-function target
       (:args (x (range integer 0 1)))
       (:cases (:missing (:when (zerop x))
                         (:either (:returns (member nil)) (:signals (type absent))))
               (:present (:when (plusp x)) (:returns integer)))))
    (:broad
     (defspec-function target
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
          collect (fixed-table name candidates '((1) (0)) '(0) signature))))

;;; The common inputs are the complete, admitted, integer-only arguments of
;;; a passing reference run. A failing call can be followed by shrink calls.

(defvar *script* nil)

(defun compare-run (name candidates examples seed trials minimum
                    &optional (script nil scripted-p))
  ;; The scripted example runs one complete reference followed by one mutant.
  ;; Give each the same prefix and validate the reference against the script.
  (let ((*script* (append script script)))
    (apply #'check-mutations name
           (implementations candidates (first examples) *first-post-signature*)
           :revision "function-mutations-v1" :examples examples
           :seed seed :trials trials :minimum-checked minimum
           (when scripted-p (list :expected-inputs script)))))

(defun positive-runs (seed trials minimum)
  (let ((*registry* (make-hash-table-registry))
        (candidates (list (list :reference :reference #'identity)
                          (list :positive :mutant (lambda (x) (if (plusp x) (1+ x) x))))))
    (defspec-function target
      (:args (x (range integer -100 *))) (:returns integer)
      (:post ((:unchanged) (= result x))))
    (let* ((native (compare-run :native candidates '((1)) seed trials minimum))
           (inputs (getf native :inputs))
           (biased (loop for (x) in inputs collect (list (- (mod (abs x) 101))))))
      (defgenerator scripted-input () (pop *script*))
      (defspec-function target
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

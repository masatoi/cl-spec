;;;; eval/function-mutations-test.lisp

(defpackage #:cl-spec/eval/function-mutations-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok)
  (:import-from #:cl-spec/main)
  (:import-from #:cl-spec/mutation #:target #:check-mutations)
  (:import-from #:cl-spec/eval/function-mutations
                #:withdrawal-matrix #:generated-comparisons #:outcome-matrix
                #:summarize-comparisons))

(in-package #:cl-spec/eval/function-mutations-test)

(deftest full-domain-distinguishes-the-two-withdrawal-contracts
  (let ((table (withdrawal-matrix)))
    (ok (equal '(:nonnegative :exact) (mapcar (lambda (r) (getf r :contract)) table)))
    (loop for report in table
          for expected in '((0 0 0 0 0 2550 101) (0 0 5050 5050 5050 5050 5151))
          for rows = (getf report :rows)
          do (ok (equal '(:reference :alternative :zero :add :unchanged :double :extra)
                         (mapcar (lambda (r) (getf r :id)) rows)))
             (ok (equal expected (mapcar (lambda (r) (getf r :violations)) rows)))
             (loop for row in rows for count in expected for index from 0
                   do (ok (= 5151 (getf row :checked)))
                      (ok (eq (cond ((< index 2) :accepted)
                                    ((plusp count) :detected)
                                    (t :missed))
                              (getf row :verdict)))
                      (when (plusp count)
                        (ok (eq :postcondition (getf (getf row :first) :reason))))))))

(defun row (report id)
  (find id (getf report :rows) :key (lambda (r) (getf r :id))))

(deftest the-allowed-error-is-a-valid-alternative
  (let* ((reports (outcome-matrix))
         (narrow (first reports)) (specific (second reports)) (wide (third reports)))
    (ok (equal '(:returns-only :either :broad)
               (mapcar (lambda (r) (getf r :contract)) reports)))
    (ok (eq :false-rejection (getf (row narrow :absent) :verdict)))
    (ok (eq :accepted (getf (row specific :absent) :verdict)))
    (ok (= 2 (getf (row specific :reference) :checked)))
    (ok (= 2 (getf (row specific :absent) :checked)))
    (ok (= 2 (getf (row specific :one) :checked)))
    (ok (eq :detected (getf (row specific :one) :verdict)))
    (ok (eq :mutation-report (getf specific :record-kind)))
    (ok (eq :detected (getf (getf (row specific :one) :fixed) :verdict)))
    (ok (getf (getf (row specific :one) :witness) :different))
    (ok (equal (getf (row specific :one) :expected)
               (getf (getf (row specific :one) :first) :signature)))
    (ok (eq :missing (getf (getf (row specific :one) :first) :case)))
    (ok (eq :investigate (getf (row specific :unrelated-error) :verdict)))
    (ok (eq :missed (getf (row wide :unrelated-error) :verdict)))))

(defun positive-value-p (value)
  (plusp value))

(defun fixed-check (inputs reference implementation signature)
  (let* ((candidates (list (list :id :base :role :reference :function reference)
                           (list :id :changed :role :mutant :function implementation
                                 :witness (first inputs) :expected signature)))
         (report (check-mutations :probe candidates :examples inputs :revision "test")))
    (getf (row report :changed) :fixed)))

(deftest a-checker-error-cannot-kill-a-mutant
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 10))) (:returns (satisfies positive-value-p)))
    (let ((row (fixed-check
                '((4)) #'1+ (constantly :not-numeric)
                '(:return-value :return-spec ((:kind :predicate-failed))))))
      (ok (eq :failed (getf (getf row :first) :status)))
      (ok (eq :inconclusive (getf row :verdict)))
      (ok (zerop (getf row :violations))))))

(deftest an-unusable-reference-or-nonreproducible-violation-cannot-count
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (expected '(:return-value :postcondition (:post-form 0)))
        (calls 0))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 5))) (:returns integer) (:post (= x result)))
    (flet ((decision (reference candidate)
             (getf (fixed-check '((3)) reference candidate expected)
                   :verdict)))
      (ok (eq :inconclusive (decision #'1+ #'1+)))
      (ok (eq :investigate
              (decision #'identity (lambda (x) (if (= 1 (incf calls)) (1+ x) x))))))))

(deftest the-common-input-list-and-first-failure-have-different-denominators
  (let* ((registry cl-spec:*registry*)
         (reports (generated-comparisons :seeds '(0) :trials 60))
         (weak (first reports)) (strong (second reports))
         (inputs (getf weak :inputs))
         (add (row strong :add))
         (common (getf add :common))
         (generated (getf add :generated)))
    (ok (eq registry cl-spec:*registry*))
    (ok (equal '(:nonnegative :exact :native :scripted :nonpositive)
               (mapcar (lambda (r) (getf r :contract)) reports)))
    (ok (equal inputs (getf strong :inputs)))
    (ok (getf strong :definition-digest))
    (ok (eq :missed (getf (getf (row weak :add) :common) :verdict)))
    (ok (eq :detected (getf (getf add :fixed) :verdict)))
    (ok (eq :detected (getf generated :verdict)))
    (ok (= 60 (+ (getf (getf strong :baseline) :rejected) (length inputs))))
    (ok (= (length inputs) (getf common :checked)))
    (ok (= (count-if (lambda (args) (plusp (second args))) inputs)
           (getf common :violations)))
    (ok (< (getf generated :checked) (length inputs)))
    (ok (equal (getf common :first) (getf generated :original)))
    (ok (equal (nth (1- (getf generated :checked)) inputs)
               (getf (getf generated :original) :arguments)))))

(deftest input-bias-can-hide-a-fault-despite-a-known-witness
  (let* ((reports (generated-comparisons :seeds '(42) :trials 40))
         (native (third reports)) (replay (fourth reports)) (biased (fifth reports))
         (candidate (row biased :positive)))
    (ok (equal (getf native :inputs) (getf replay :inputs)))
    (ok (some (lambda (args) (plusp (first args))) (getf replay :inputs)))
    (ok (eq :detected (getf (getf (row replay :positive) :generated) :verdict)))
    (ok (every (lambda (args) (<= -100 (first args) 0)) (getf biased :inputs)))
    (ok (eq :detected (getf (getf candidate :fixed) :verdict)))
    (ok (eq :missed (getf (getf candidate :common) :verdict)))
    (ok (eq :missed (getf (getf candidate :generated) :verdict)))
    (ok (= 40 (getf (getf candidate :generated) :checked)))))

(deftest insufficient-reference-evidence-does-not-invalidate-fixed-examples
  (dolist (budget '(0 2))
    (let* ((reports (generated-comparisons :seeds '(0) :trials budget :minimum-checked 3))
           (add (row (second reports) :add)))
      (ok (eq :detected (getf (getf add :fixed) :verdict)))
      (ok (eq :inconclusive (getf (getf add :common) :verdict)))
      (ok (eq :inconclusive (getf (getf add :generated) :verdict)))
      (ok (eq :inconclusive (getf (getf (row (third reports) :positive) :generated)
                                  :verdict))))))

(deftest shrinkage-never-selects-the-clause-to-credit
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 10))) (:returns integer) (:post (= result x)))
    (let* ((candidate (lambda (x) (if (zerop x) :bad (1+ x))))
           (report (cl-spec/eval/function-mutations::compare-run
                    :drift (list (list :reference :reference #'identity)
                                 (list :changed :mutant candidate))
                    '((1)) 0 30 1))
           (run (getf (row report :changed) :generated)))
      (ok (eq :postcondition (getf (getf run :original) :reason)))
      (ok (eq :return-spec (getf (getf run :shrunk) :reason)))
      (ok (eq :detected (getf run :verdict))))))

(deftest reports-separate-the-requested-and-checked-denominators
  (let* ((data (generated-comparisons :seeds '(0 1) :trials 40))
         (summary (summarize-comparisons data :exact :extra :assume-iid t))
         (ordinary (summarize-comparisons data :exact :extra))
         (script (summarize-comparisons data :nonpositive :positive :assume-iid t))
         (checked (loop for r in data when (eq :exact (getf r :contract))
                        sum (length (getf r :inputs)))))
    (ok (equal '(0 1) (getf summary :detected-seeds)))
    (ok (= checked (getf summary :common-violations)))
    (ok (= 200 (getf summary :per-200-checked)))
    (ok (= (/ (* checked 200) 80) (getf summary :per-200-requested)))
    (ok (= 200 (getf summary :first-stop-estimate)))
    (ok (null (getf ordinary :first-stop-estimate)))
    (ok (null (getf script :first-stop-estimate)))
    (ok (equal '(0 1) (getf script :missed-seeds)))
    (ok (= 0 (getf script :per-200-checked)))
    (let* ((missing (generated-comparisons :seeds '(2) :trials 0))
           (partial (summarize-comparisons (append data missing) :exact :extra :assume-iid t)))
      (ok (equal '(2) (getf partial :inconclusive-seeds)))
      (ok (null (getf partial :per-200-checked)))
      (ok (null (getf partial :first-stop-estimate))))))

(deftest missing-source-inputs-remain-visible-in-scripted-summaries
  (let* ((empty (generated-comparisons :seeds '(7) :trials 0))
         (summary (summarize-comparisons empty :nonpositive :positive)))
    (ok (equal '(7) (getf summary :inconclusive-seeds)))
    (ok (eq :not-run (getf (getf (fifth empty) :baseline) :status)))
    (ok (eq :detected (getf (getf (row (fifth empty) :positive) :fixed) :verdict)))))

(deftest generated-comparisons-require-explicit-numeric-settings
  (dolist (options '((:seeds (nil) :trials 10)
                     (:seeds (0 nil) :trials 10)
                     (:seeds () :trials nil)
                     (:seeds () :trials -1)
                     (:seeds (-1))))
    (ok (handler-case (progn (apply #'generated-comparisons options) nil)
          (type-error () t)))))

(deftest a-signalling-alternative-is-rejected-consistently
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 3 3))) (:returns integer) (:post (= result x)))
    (let* ((signal-fn (lambda (x) (declare (ignore x)) (error "Absent")))
           (report (cl-spec/eval/function-mutations::compare-run
                    :lookup (list (list :reference :reference #'identity)
                                  (list :allowed :alternative signal-fn)
                                  (list :unrelated :mutant signal-fn))
                    '((3)) 0 2 1)))
      (dolist (key '(:fixed :common :generated))
        (ok (eq :false-rejection (getf (getf (row report :allowed) key) :verdict)))
        (ok (eq :investigate (getf (getf (row report :unrelated) key) :verdict)))))))

(deftest a-summary-requires-a-matching-contract-and-mutant
  (let ((reports (generated-comparisons :seeds '(1) :trials 3)))
    (dolist (key '((:misspelled :extra) (:exact :misspelled) (:exact :alternative)))
      (ok (handler-case (progn (apply #'summarize-comparisons reports key) nil)
            (error () t))))))

(deftest a-different-later-failure-invalidates-the-comparison
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 10))) (:returns integer) (:post (= result x)))
    (let ((result (fixed-check
                   '((1) (2)) #'identity
                   (lambda (x) (if (= x 1) 2 :bad))
                   '(:return-value :postcondition (:post-form 0)))))
      (ok (eq :investigate (getf result :verdict)))
      (ok (eq :return-spec (getf (getf result :first) :reason))))))

(deftest a-generated-verdict-requires-the-calls-and-witness-to-match
  (let ((inputs '((1) (2) (3))))
    (flet ((matches (calls witness)
             (cl-spec/src/mutation-evidence:matching-calls-p
              (list :status :failed :checked 2 :rejected 0 :original (list :arguments witness))
              calls inputs)))
      (ok (matches '((1) (2) (0)) '(2)))
      (ok (not (matches '((9) (2)) '(2))))
      (ok (not (matches '((1) (2)) '(3)))))
    (ok (not (cl-spec/src/mutation-evidence:matching-calls-p
              '(:status :passed :checked 3 :rejected 0) '((1) (9) (3)) inputs)))))

(deftest inconsistent-verdicts-or-witnesses-withhold-rates
  (dolist (common '((:verdict :investigate :first (:arguments (1)))
                    (:verdict :detected :first (:arguments (2)))))
    (let* ((row (list :id :add :role :mutant
                      :common (append common '(:checked 3 :violations 2))
                      :generated '(:verdict :detected :original (:arguments (1)) :checked 1)))
           (report (list :contract :exact :seed 1 :trials 3 :rows (list row)))
           (summary (summarize-comparisons (list report) :exact :add :assume-iid t)))
      (ok (equal '(1) (getf summary :investigate-seeds)))
      (ok (null (getf summary :detected-seeds)))
      (ok (null (getf summary :per-200-checked)))
      (ok (null (getf summary :first-stop-estimate))))))

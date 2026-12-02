;;;; tests/fixture-generation-test.lisp
(defpackage #:cl-spec/tests/fixture-generation-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/main)
  (:import-from #:cl-spec/src/backends/check-it)
  (:import-from #:cl-spec/tests/fixture-function-test
                #:with-contract #:withdraw #:*mode* #:*setups* #:*cleanups* #:*calls*
                #:*objects*))
(in-package #:cl-spec/tests/fixture-generation-test)

(deftest generated-fixture-trials-are-independent
  (with-contract
    (let* ((result (cl-spec:check-function 'withdraw :trials 12 :seed 41))
           (data (cl-spec:result-data result)))
      (ok (eq :passed (cl-spec:property-result-status result)))
      (ok (= 12 *setups* *cleanups*))
      (ok (= *calls* (length (remove-duplicates *objects* :test #'eq))))
      (ok (= 2 (getf data :schema-version)))
      (ok (eq :fixture-recipe (getf data :input-kind))))))

(deftest generation-exhaustion-preserves-a-completed-trial
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (property-calls 0) (setups 0) (cleanups 0))
    (cl-spec:defproperty one-budgeted-draw
        ((value (and (member 1) (satisfies oddp))))
      (:trials (:normal 2))
      (incf property-calls)
      (= 1 value))
    (cl-spec:defspec-function identity
      (:args (value integer)) (:returns integer)
      (:fixture (:isolation :fresh) (:version 1)
                (:recipe (recipe (and (member 1) (satisfies oddp))))
                (:setup (context) (incf setups) (list recipe))
                (:cleanup (context) (incf cleanups))))
    (let* ((options '(:generation-budget 1))
           (ordinary (cl-spec:run-property 'one-budgeted-draw :seed 4 :options options))
           (fixture (cl-spec:check-function 'identity :trials 2 :seed 4 :options options)))
      (dolist (result (list ordinary fixture))
        (let* ((data (cl-spec:result-data result))
               (dimensions (getf (getf data :evidence) :dimensions))
               (checked (find :checked-trials dimensions
                              :key (lambda (dimension) (getf dimension :kind)))))
          (ok (eq :error (getf data :status)))
          (ok (eq :generation-budget-exhausted (getf data :failure-reason)))
          (ok (eq :generation (getf data :failure-phase)))
          (ok (eql 1 (getf data :trials)))
          (ok (eql 1 (getf (getf checked :counts) :passed)))
          (ok (eql 1 (getf (getf data :generation-report) :generated-values)))
          (ok (null (getf data :run-error)))))
      (ok (= 1 property-calls setups cleanups)))))

(deftest fixture-state-failure-shrinks-from-fresh-recipe
  (with-contract
    (let* ((*mode* :missing-update)
           (result (cl-spec:check-function 'withdraw :trials 30 :seed 41
                                           :options '(:shrink-budget 30)))
           (data (cl-spec:result-data result)))
      (ok (eq :failed (cl-spec:property-result-status result)))
      (ok (cl-spec:property-result-shrunk-counterexample result))
      (ok (equal '(:state-postcondition 0) (cl-spec:property-result-failure-signature result)))
      (ok (<= (getf (cl-spec:property-result-shrink-report result) :candidates) 30))
      (ok (= *setups* *cleanups*))
      (ok (> *setups* 1))
      (ok (eq :released (getf (getf (getf data :failure) :lifecycle) :state))))))

(deftest native-tuple-fixture-revisits-dependent-fields
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (*mode* :missing-update) (*calls* 0) (*objects* nil)
        (setups nil) (cleanups nil) (delay-minimum-p nil))
    (cl-spec:defspec-function withdraw
      (:args (account (list-of integer)) (amount (range integer 1 10000)))
      (:fixture
        (:isolation :fresh) (:version 1)
        (:recipe (recipe (tuple (range integer 1 10000)
                                (member 1 3562)
                                (member :payment))))
        (:setup (context)
          (push context setups)
          (when (and delay-minimum-p (equal recipe '(1 1 :payment)))
            (sleep 1/4))
          (list (list (first recipe)) (second recipe)))
        (:cleanup (context) (push context cleanups)))
      (:pre (>= (car account) amount))
      (:capture (before (car account)))
      (:returns keyword)
      (:state-post (= (car account) (- before amount))))
    (dolist (budget '(27 100))
      (setf setups nil cleanups nil)
      (let* ((result (cl-spec:check-function 'withdraw :trials 20 :seed 2
                       :options (list :shrink-budget budget)))
             (report (cl-spec:property-result-shrink-report result))
             (candidates (getf report :candidates)))
        (ok (eq :failed (cl-spec:property-result-status result)))
        (ok (equal '(:state-postcondition 0)
                   (cl-spec:property-result-failure-signature result)))
        (ok (equal '(recipe (7337 3562 :payment))
                   (cl-spec:property-result-counterexample result)))
        (ok (eql budget (getf report :budget)))
        (ok (equal setups cleanups))
        (ok (= (length setups) (length (remove-duplicates setups :test #'eq))))
        (ok (< 1 (length setups) (1+ candidates)))
        (if (= budget 27)
            (progn
              (ok (equal '(recipe (3562 1 :payment))
                         (cl-spec:property-result-shrunk-counterexample result)))
              (ok (= budget candidates))
              (ok (eq :budget-exhausted (getf report :termination))))
            (progn
              (ok (equal '(recipe (1 1 :payment))
                         (cl-spec:property-result-shrunk-counterexample result)))
              (ok (< 27 candidates budget))
              (ok (eq :exhausted (getf report :termination)))))))
    #+(and sbcl sb-thread)
    (testing "a timed-out revisit runs cleanup and keeps the failure"
      (setf setups nil cleanups nil delay-minimum-p t)
      (let* ((result (cl-spec:check-function 'withdraw :trials 20 :seed 2
                       :options '(:trial-timeout 1/20 :timeout 4)))
             (report (cl-spec:property-result-shrink-report result)))
        (ok (eq :failed (cl-spec:property-result-status result)))
        (ok (equal '(recipe (2 1 :payment))
                   (cl-spec:property-result-shrunk-counterexample result)))
        (ok (plusp (getf report :timed-out-candidates 0)))
        (ok (equal setups cleanups))))))

(deftest native-tuple-fixture-stops-at-a-repeated-recipe
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (setups nil) (cleanups nil))
    (cl-spec:defspec-function identity
      (:args (state keyword))
      (:returns string)
      (:fixture
        (:isolation :fresh) (:version 1)
        (:recipe (recipe (tuple (member :open :closed :broken) (member :tag))))
        (:setup (context)
          (push recipe setups)
          (list (first recipe)))
        (:cleanup (context) (push recipe cleanups))))
    (let* ((result (cl-spec:check-function 'identity :trials 1 :seed 2))
           (report (cl-spec:property-result-shrink-report result)))
      (ok (eq :failed (cl-spec:property-result-status result)))
      (ok (equal '(recipe (:broken :tag)) (cl-spec:property-result-counterexample result)))
      (ok (equal '(recipe (:closed :tag)) (cl-spec:property-result-shrunk-counterexample result)))
      ;; After visiting :OPEN and then :CLOSED, the shrinker returns to :OPEN.
      (ok (equal '((:open :tag) (:closed :tag) (:open :tag) (:broken :tag)) setups))
      (ok (equal setups cleanups))
      (ok (eql 3 (getf report :candidates)))
      (ok (eq :exhausted (getf report :termination))))))

(deftest generated-cleanup-error-stops-run
  (with-contract
    (let* ((*mode* :cleanup-error)
           (result (cl-spec:check-function 'withdraw :trials 30 :seed 41)))
      (ok (eq :error (cl-spec:property-result-status result)))
      (ok (eq :fixture-cleanup-error (cl-spec:property-result-failure-reason result)))
      (ok (eq :fixture (cl-spec:property-result-failure-phase result)))
      (ok (= 1 *setups* *cleanups*))
      (ok (getf (cl-spec:result-data result) :run-error)))))

(deftest fixture-result-replay
  (with-contract
    (let* ((*mode* :missing-update)
           (first (cl-spec:check-function 'withdraw :trials 30 :seed 41))
           (second (cl-spec:check-function 'withdraw :seed first)))
      (ok (equal (cl-spec:property-result-counterexample first)
                 (cl-spec:property-result-counterexample second)))
      (ok (equal (cl-spec:property-result-shrunk-counterexample first)
                 (cl-spec:property-result-shrunk-counterexample second))))))

(deftest fixture-replay-accepts-a-saved-v1-digest
  (with-contract
    (let* ((first (cl-spec:check-function 'withdraw :trials 1 :seed 41))
           (definition (cl-spec:find-function-spec 'withdraw))
           (metadata (cl-spec:property-result-schema-metadata first)))
      (setf (getf metadata :definition-digest)
            (cl-spec/src/schema::canonical-digest
             (cl-spec/src/schema:definition-graph definition) :fnv1a64-v1))
      (reinitialize-instance first :schema-metadata metadata)
      (ok (eq :passed (cl-spec:property-result-status
                       (cl-spec:check-function 'withdraw :seed first))))
      (ok (= 2 *setups* *cleanups* *calls*)))))

(deftest fixture-replay-refuses-changed-budget-before-setup
  (with-contract
    (let* ((first (cl-spec:check-function 'withdraw :trials 4 :seed 41))
           (before *setups*))
      (ok (handler-case
              (progn (cl-spec:check-function 'withdraw :trials 5 :seed first) nil)
            (cl-spec:unsupported-stateful-operation () t)))
      (ok (= before *setups*)))))

(deftest fixture-replay-compares-the-supplied-options-before-setup
  (with-contract
    (let* ((options (list :probe (vector 1 2)))
           (old (cl-spec:check-function 'withdraw :trials 1 :seed 41 :options options)))
      (flet ((attempt (&rest keys)
               (let ((before *setups*))
                 (list
                  (handler-case
                      (cl-spec:property-result-status
                       (apply #'cl-spec:check-function 'withdraw :seed old keys))
                    (cl-spec:unsupported-stateful-operation (condition)
                      (cl-spec:unsupported-stateful-operation-reason condition)))
                  (- *setups* before)))))
        (ok (equal '(:passed 1) (attempt)))
        (ok (equal '(:run-options-mismatch 0) (attempt :options nil)))
        (ok (equal '(:passed 1) (attempt :options options)))
        (let ((adjustable (make-array 2 :adjustable t :initial-contents '(1 2))))
          (unless (adjustable-array-p (getf options :probe))
            (ok (equal '(:run-options-mismatch 0)
                       (attempt :options (list :probe adjustable))))))
        (setf (aref (getf options :probe) 1) 3)
        (ok (equal '(:run-options-mismatch 0) (attempt :options options)))
        (ok (equal '(:passed 1) (attempt)))))))

(deftest fixture-custom-recipe-shrinking
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (calls 0) (cleanups 0) (seen nil))
    (cl-spec:defgenerator recipes ()
      (:shrink (value) (when (> value 1) (list 1)))
      10)
    (cl-spec:defspec saved-recipe integer (:generator recipes))
    (cl-spec:defspec-function identity
      (:args (value (list-of integer)))
      (:fixture
        (:isolation :fresh) (:version 1) (:recipe (recipe saved-recipe))
        (:setup (context)
          (declare (ignore context))
          (let ((object (list recipe))) (push object seen) (list object)))
        (:cleanup (context) (declare (ignore recipe context)) (incf cleanups)))
      (:returns (list-of integer))
      (:state-post (progn (incf calls) nil)))
    (ok (eq :available (getf (getf (cl-spec:function-spec-data 'identity)
                                    :capabilities) :shrinking)))
    (let ((result (cl-spec:check-function 'identity :trials 1 :seed 3)))
      (ok (equal '(recipe 1) (cl-spec:property-result-shrunk-counterexample result)))
      (ok (= 2 calls cleanups))
      (ok (= 2 (length (remove-duplicates seen :test #'eq)))))))

(deftest shrinking-cleanup-failure-retains-original-and-stops
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (setups 0) (cleanups 0))
    (cl-spec:defgenerator abort-recipes ()
      (:shrink (value) (declare (ignore value)) '(5 1))
      10)
    (cl-spec:defspec abort-recipe integer (:generator abort-recipes))
    (cl-spec:defspec-function identity
      (:args (value integer))
      (:fixture
        (:isolation :fresh) (:version 1) (:recipe (recipe abort-recipe))
        (:setup (context) (declare (ignore context)) (incf setups) (list recipe))
        (:cleanup (context) (declare (ignore context)) (incf cleanups)
                  (when (= recipe 5) (error "cleanup failed"))))
      (:returns integer) (:state-post (error "original failure")))
    (let* ((result (cl-spec:check-function 'identity :trials 1 :seed 3))
           (data (cl-spec:result-data result)))
      (ok (eq :error (cl-spec:property-result-status result)))
      (ok (eq :fixture-cleanup-error (cl-spec:property-result-failure-reason result)))
      (ok (eq :fixture (cl-spec:property-result-failure-phase result)))
      (ok (equal '(recipe 10) (cl-spec:property-result-counterexample result)))
      (ok (eq :error (getf (getf data :failure) :status)))
      (ok (search "cleanup failed" (princ-to-string (cl-spec:property-result-condition result))))
      (ok (getf data :run-error))
      (ok (= 2 setups cleanups))
      (ok (handler-case (progn (cl-spec:make-counterexample-artifact result) nil)
            (cl-spec:invalid-counterexample-artifact () t))))))

(deftest fixture-zero-trials-are-skipped
  (with-contract
    (let ((result (cl-spec:check-function 'withdraw :trials 0 :seed 1)))
      (ok (eq :skipped (cl-spec:property-result-status result)))
      (ok (zerop *setups*))
      (ok (zerop *calls*))
      (ok (zerop *cleanups*)))))

(deftest fixture-case-report-separates-lifecycle-and-contract-errors
  (dolist (mode '(:setup :capture :guard :cleanup))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (cl-spec:defspec-function identity
        (:args (value integer))
        (:fixture
          (:isolation :fresh) (:version 1) (:recipe (recipe integer))
          (:setup (context) (declare (ignore context))
            (when (eq mode :setup) (error "setup")) (list recipe))
          (:cleanup (context) (declare (ignore recipe context)) (error "cleanup")))
        (:capture (before (if (eq mode :capture) (error "capture") value)))
        (:cases (:only (:when (if (eq mode :guard) (error "guard") t))
                       (:returns integer) (:state-post (= value before)))))
      (let* ((result (cl-spec:check-function 'identity :trials 3 :seed 1))
             (report (cl-spec:function-check-result-case-report result))
             (case (first (getf report :cases))))
        (ok (eq :error (cl-spec:property-result-status result)))
        (ok (eql 1 (getf report :fixture-errors)))
        (ok (= (if (eq mode :cleanup) 1 0) (getf case :called)))
        (ok (= (if (eq mode :cleanup) 1 0) (getf case :error)))
        (ok (= (if (eq mode :capture) 1 0) (getf report :capture-errors)))
        (ok (= (if (eq mode :guard) 1 0) (getf report :case-selection-errors)))))))

(deftest fixture-hooks-are-captured-for-the-whole-run
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (fixture nil) (setups 0) (cleanups 0) (replacement-calls 0))
    (cl-spec:defspec-function identity
      (:args (value integer))
      (:fixture
        (:isolation :fresh) (:version 1) (:recipe (recipe integer))
        (:setup (context)
          (declare (ignore context))
          (incf setups)
          (reinitialize-instance
           fixture
           :setup-forms '((replacement-setup))
           :setup-function (lambda (value context)
                             (declare (ignore context))
                             (incf replacement-calls) (list value))
           :cleanup-forms '((replacement-cleanup))
           :cleanup-function (lambda (value context)
                               (declare (ignore value context))
                               (incf replacement-calls)))
          (list recipe))
        (:cleanup (context) (declare (ignore recipe context)) (incf cleanups)))
      (:returns integer))
    (setf fixture (cl-spec:function-spec-fixture
                   (cl-spec/src/function-spec::resolve-function-spec
                    'identity cl-spec:*registry*)))
    (let ((result (cl-spec:check-function 'identity :trials 2 :seed 1)))
      (ok (eq :passed (cl-spec:property-result-status result)))
      (ok (= 2 setups cleanups))
      (ok (zerop replacement-calls)))))

(deftest property-replay-preserves-fixture-result-validation
  (with-contract
    (let* ((contract (cl-spec/src/function-spec::resolve-function-spec
                      'withdraw cl-spec:*registry*))
           (adapter (cl-spec/src/function-spec:make-fixture-check-property
                     contract :budget 2))
           (first (cl-spec:run-property adapter :seed 4 :options '(:shrink-budget 2)))
           (before *setups*))
      (ok (handler-case
              (progn (cl-spec:replay-property adapter first
                                             :options '(:shrink-budget 3)) nil)
            (cl-spec:unsupported-stateful-operation () t)))
      (ok (= before *setups*)))))

(deftest reused-fixture-adapter-captures-each-new-run
  (with-contract
    (let* ((contract (cl-spec:find-function-spec 'withdraw))
           (adapter (cl-spec/src/function-spec:make-fixture-check-property
                     contract :budget 1))
           (fixture (cl-spec:function-spec-fixture contract)))
      (cl-spec:run-property adapter :seed 1)
      (reinitialize-instance
       fixture :version 2
       :setup-forms '((replacement-setup))
       :setup-function (lambda (recipe context)
                         (declare (ignore recipe context))
                         (error "replacement setup")))
      (let* ((result (cl-spec:run-property adapter :seed 1))
             (data (cl-spec:result-data result)))
        (ok (eq :fixture-setup-error (cl-spec:property-result-failure-reason result)))
        (ok (= 2 (getf (getf data :fixture) :version)))
        (ok (search "replacement setup"
                    (princ-to-string (cl-spec:property-result-condition result))))))))

(defun replay-refusal (thunk)
  "Call THUNK; return the refusal's reason and report, or NIL when nothing is refused."
  (handler-case (progn (funcall thunk) nil)
    (cl-spec:unsupported-stateful-operation (condition)
      (list (cl-spec:unsupported-stateful-operation-reason condition)
            (princ-to-string condition)))))

(defun reported-as-unrestorable-p (refusal)
  "True when REFUSAL's report claims no contract rebuilds the initial state."
  (search "no contract for rebuilding" (second refusal)))

(deftest fixture-replay-refusals-name-their-cause
  (with-contract
    (let* ((first (cl-spec:check-function 'withdraw :trials 4 :seed 41))
           (saved (cl-spec:property-result-schema-metadata first)))
      (flet ((replay-with-metadata (key value)
               ;; Replays FIRST with one field of its saved metadata replaced.
               (let ((metadata (copy-list saved)))
                 (setf (getf metadata key) value)
                 (reinitialize-instance first :schema-metadata metadata)
                 (unwind-protect
                      (replay-refusal
                       (lambda () (cl-spec:check-function 'withdraw :seed first)))
                   (reinitialize-instance first :schema-metadata saved)))))
        (testing "a changed trial budget is a run-options mismatch"
          (let ((refusal (replay-refusal
                          (lambda () (cl-spec:check-function 'withdraw :trials 5 :seed first)))))
            (ok (eq :run-options-mismatch (first refusal)))
            (ok (not (reported-as-unrestorable-p refusal)))))
        (testing "a changed definition digest is a definition mismatch"
          (let ((refusal (replay-with-metadata :definition-digest "changed")))
            (ok (eq :definition-mismatch (first refusal)))
            (ok (not (reported-as-unrestorable-p refusal)))))
        (testing "a saved run from a non-fixture definition is a definition mismatch"
          (ok (eq :definition-mismatch
                  (first (replay-with-metadata :input-kind :arguments)))))
        (testing "an incomplete saved digest is incomparable"
          (let ((refusal (replay-with-metadata :definition-digest-complete nil)))
            (ok (eq :incomparable-definition (first refusal)))
            (ok (not (reported-as-unrestorable-p refusal)))))
        (testing "the unchanged result still replays"
          (ok (null (replay-refusal
                     (lambda () (cl-spec:check-function 'withdraw :seed first))))))))))

(deftest replay-refuses-adding-or-removing-a-fixture
  (with-contract
    (let ((contract (cl-spec:find-function-spec 'withdraw))
          (fixture-run (cl-spec:check-function 'withdraw :trials 3 :seed 41)))
      (cl-spec:defspec-function withdraw
        (:args (account (tuple integer)) (amount integer))
        (:returns keyword))
      (flet ((refuses-before-execution-p (run)
               (let ((before (list *setups* *calls* *cleanups*)))
                 (and (eq :definition-mismatch
                          (first (replay-refusal
                                  (lambda () (cl-spec:check-function 'withdraw :seed run)))))
                      (equal before (list *setups* *calls* *cleanups*))))))
        (ok (refuses-before-execution-p fixture-run))
        (let ((stateless-run (cl-spec:check-function 'withdraw :trials 3 :seed 41)))
          (ok (eq :passed (cl-spec:property-result-status stateless-run)))
          (ok (eq :passed (cl-spec:property-result-status
                           (cl-spec:check-function 'withdraw :seed stateless-run))))
          (cl-spec:register-function-spec contract)
          (ok (refuses-before-execution-p stateless-run)))))))

(deftest fixture-property-replay-with-other-options-is-a-run-options-mismatch
  (with-contract
    (let* ((contract (cl-spec:find-function-spec 'withdraw))
           (adapter (cl-spec/src/function-spec:make-fixture-check-property
                     contract :budget 2))
           (first (cl-spec:run-property adapter :seed 4 :options '(:shrink-budget 2)))
           (refusal (replay-refusal
                     (lambda () (cl-spec:replay-property adapter first
                                                        :options '(:shrink-budget 3))))))
      (ok (eq :run-options-mismatch (first refusal)))
      (ok (not (reported-as-unrestorable-p refusal))))))

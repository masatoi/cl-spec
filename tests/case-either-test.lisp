;;;; tests/case-either-test.lisp
;;;;
;;;; A case whose :EITHER outcome admits a return or an error (issue #244).  The
;;;; design is docs/superpowers/specs/2026-12-22-case-either-outcome-design.md.

(defpackage #:cl-spec/tests/case-either-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec
                #:defspec-function #:check-function #:check-call
                #:find-function-spec #:make-hash-table-registry
                #:function-spec-data #:definition-digest #:describe-function
                #:export-specification
                #:function-check-result-case-report
                #:property-result-status #:property-result-failure-evidence
                #:property-result-shrunk-evidence
                #:call-check-result-status #:call-check-result-observation
                #:trial-observation-reason #:trial-observation-signature
                #:trial-observation-case
                #:evidence-summary
                #:make-counterexample-artifact #:recheck-counterexample
                #:serialize-counterexample-artifact #:deserialize-counterexample-artifact
                #:invalid-function-spec-form)
  (:import-from #:cl-spec/src/function-spec
                #:function-case)
  (:import-from #:cl-spec/src/function-spec-definition
                #:function-case-signal-spec #:function-case-outcome-kind)
  (:import-from #:cl-spec/src/backends/check-it)
  (:import-from #:cl-spec/src/instrument
                #:instrument-function #:unsupported-instrumentation-target))

(in-package #:cl-spec/tests/case-either-test)

(define-condition refused (error) ()
  (:documentation "The error the open question admits."))

(defvar *calls* 0 "Target invocations the current test counts.")

(defvar *behavior* :return "How ANSWER ends: see its docstring.")

(defun answer (x)
  "Return twice X, or end as *BEHAVIOR* says."
  (incf *calls*)
  (ecase *behavior*
    (:return (* 2 x))
    (:refuse (error 'refused))
    (:mixed (if (evenp x) (* 2 x) (error 'refused)))
    (:wrong-value (1+ (* 2 x)))
    (:wrong-type "two")
    (:opaque (make-hash-table))
    (:wrong-error (error "not the declared condition"))
    (:broken (funcall 'answer))
    (:undefined (funcall 'no-such-function-anywhere))))

(defmacro with-either-contract (&body body)
  "Run BODY in a fresh registry holding a contract that leaves ANSWER's outcome open."
  `(let ((cl-spec:*registry* (make-hash-table-registry))
         (*calls* 0))
     (defspec-function answer
       (:args (x (range integer 0 50)))
       (:cases
         (:open (:when t)
                (:either (:returns integer)
                         (:post (= result (* 2 x)))
                         (:signals (type refused))))))
     ,@body))

(defun one-call (behavior)
  "Check one call of ANSWER under BEHAVIOR; return status, reason, signature and calls."
  (let* ((*behavior* behavior)
         (*calls* 0)
         (result (check-call 'answer '(3)))
         (observation (call-check-result-observation result)))
    (list (call-check-result-status result)
          (trial-observation-reason observation)
          (subseq (or (trial-observation-signature observation) '(nil nil nil)) 0 3)
          *calls*)))

(defun open-entry (result)
  "Return the case report entry of :OPEN in RESULT."
  (find :open (getf (function-check-result-case-report result) :cases)
        :key (lambda (entry) (getf entry :name))))

(defmacro refuses (form)
  "True when FORM signals INVALID-FUNCTION-SPEC-FORM, at macroexpansion or at run time."
  `(handler-case (progn ,form nil)
     (invalid-function-spec-form () t)))

(defun case-refused-p (&rest clauses)
  "True when DEFSPEC-FUNCTION refuses one case holding CLAUSES after its :WHEN."
  (refuses (macroexpand-1 `(defspec-function answer
                             (:args (x integer))
                             (:cases (:open (:when t) ,@clauses))))))

(deftest either-admits-both-outcomes-with-one-call
  (with-either-contract
    (ok (equal '(:passed nil (nil nil nil) 1) (one-call :return)))
    (ok (equal '(:passed nil (nil nil nil) 1) (one-call :refuse)))))

(deftest either-still-checks-the-outcome-that-occurred
  (with-either-contract
    (testing "a returned value is held to :returns and :post"
      (ok (equal '(:failed :return-spec (:case :open :return-value) 1)
                 (one-call :wrong-type)))
      (ok (equal '(:failed :postcondition (:case :open :return-value) 1)
                 (one-call :wrong-value))))
    (testing "an error is held to :signals"
      (ok (equal '(:error :condition-spec (:case :open :condition-spec) 1)
                 (one-call :wrong-error))))))

(deftest either-never-admits-a-broken-call
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (defspec-function answer
      (:args (x integer))
      (:cases (:open (:when t) (:either (:returns integer) (:signals (type error))))))
    (ok (equal '(:error :condition) (subseq (one-call :broken) 0 2)))
    (ok (equal '(:error :condition) (subseq (one-call :undefined) 0 2)))
    (ok (eq :passed (first (one-call :wrong-error))))))

(deftest either-accepts-its-clauses-in-any-order
  (ok (not (case-refused-p '(:either (:signals error) (:post (= result x)) (:returns integer)))))
  (ok (not (case-refused-p '(:either (:returns (values integer integer))
                                     (:post-values (a b) (< a b))
                                     (:signals error))
                           '(:state-post (plusp x))))))

(deftest malformed-either-clauses-are-refused
  (testing "both halves are required, once each"
    (ok (case-refused-p '(:either)))
    (ok (case-refused-p '(:either (:returns integer))))
    (ok (case-refused-p '(:either (:signals error))))
    (ok (case-refused-p '(:either (:returns integer) (:returns string) (:signals error)))))
  (testing "the inner clauses keep their own rules"
    (ok (case-refused-p '(:either (:returns nil) (:signals error))))
    (ok (case-refused-p '(:either (:returns integer) (:signals nil))))
    (ok (case-refused-p '(:either (:returns integer) (:signals error)
                                  (:post t) (:post-values (a) t))))
    (ok (case-refused-p '(:either (:returns integer) (:signals error) (:post-values (a) t)))))
  (testing "nothing else belongs inside"
    (ok (case-refused-p '(:either (:returns integer) (:signals error) (:when t))))
    (ok (case-refused-p '(:either (:returns integer) (:signals error) (:state-post t))))
    (ok (case-refused-p '(:either (:either (:returns integer) (:signals error)))))
    (ok (case-refused-p '(:either integer error))))
  (testing "it is exclusive with an outcome beside it"
    (dolist (clause '((:returns integer) (:signals error) (:post t) (:post)
                      (:post-values (a) t)))
      (ok (case-refused-p '(:either (:returns integer) (:signals error)) clause))
      (ok (case-refused-p clause '(:either (:returns integer) (:signals error)))))
    (ok (case-refused-p '(:either (:returns integer) (:signals error))
                        '(:either (:returns integer) (:signals error)))))
  (testing "the two halves side by side are still a mistake"
    (ok (case-refused-p '(:returns integer) '(:signals error))))
  (testing "it is not a contract-level clause"
    (ok (refuses (macroexpand-1 '(defspec-function answer
                                  (:args (x integer))
                                  (:either (:returns integer) (:signals error))))))))

(deftest either-guards-cannot-read-the-return-value
  (ok (refuses (macroexpand-1 '(defspec-function answer
                                (:args (x integer))
                                (:cases (:open (:when (plusp result))
                                               (:either (:returns integer)
                                                        (:signals error)))))))))

(deftest programmatic-either-cases-obey-the-same-rules
  (flet ((build (&rest initargs)
           (apply #'make-instance 'function-case
                  :name :a :when-forms '(t)
                  :when-function (lambda (x) (declare (ignore x)) t)
                  :source-form '(:a (:when t)) initargs)))
    (let ((case (build :outcome-kind :either :outcome-spec 'integer :signal-spec 'error)))
      (ok (eq :either (function-case-outcome-kind case)))
      (ok (typep (function-case-signal-spec case) 'cl-spec:spec))
      (testing "a refused edit restores both halves"
        (ok (refuses (reinitialize-instance case :signal-spec nil)))
        (ok (typep (function-case-signal-spec case) 'cl-spec:spec))))
    (ok (refuses (build :outcome-kind :either :outcome-spec 'integer)))
    (ok (refuses (build :outcome-kind :either :signal-spec 'error)))
    (ok (refuses (build :outcome-kind :returns :outcome-spec 'integer :signal-spec 'error)))
    (ok (refuses (build :outcome-kind :signals :outcome-spec 'error :signal-spec 'error)))))

(deftest the-case-report-tells-the-outcomes-apart
  (with-either-contract
    (let* ((*behavior* :mixed)
           (result (check-function 'answer :trials 40 :seed 1))
           (entry (open-entry result)))
      (ok (eq :passed (property-result-status result)))
      (ok (= 40 (getf entry :called) (getf entry :passed) *calls*))
      (ok (plusp (getf entry :returned)))
      (ok (plusp (getf entry :signaled)))
      (ok (= 40 (+ (getf entry :returned) (getf entry :signaled)))))
    (testing "an outcome that never occurred reads as zero and is not an evidence gap"
      (let* ((*behavior* :refuse)
             (result (check-function 'answer :trials 5 :seed 1))
             (entry (open-entry result)))
        (ok (eql 0 (getf entry :returned)))
        (ok (eql 5 (getf entry :signaled)))
        (ok (null (getf (evidence-summary result) :gaps)))))))

(defvar *cleanup-fails* nil "When true, the fixture of OPEN-FIXTURE-ENTRY fails to clean up.")

(defun open-fixture-entry (behavior &key cleanup-fails)
  "Check ANSWER under BEHAVIOR through a fixture; return its report entry's counts.

The counts are :CALLED, :RETURNED and :SIGNALED, then the run's status."
  (let ((cl-spec:*registry* (make-hash-table-registry))
        (*behavior* behavior)
        (*cleanup-fails* cleanup-fails))
    (defspec-function answer
      (:args (x integer))
      (:fixture
        (:isolation :fresh)
        (:version 1)
        (:recipe (recipe (range integer 0 50)))
        (:setup (context) (declare (ignore context)) (list recipe))
        (:cleanup (context)
          (declare (ignore context recipe))
          (when *cleanup-fails* (error "The cleanup failed."))))
      (:cases
        (:open (:when t)
               (:either (:returns (type (or integer hash-table)))
                        (:signals (type refused))))))
    (let* ((result (check-function 'answer :trials 5 :seed 1))
           (entry (open-entry result)))
      (list (getf entry :called) (getf entry :returned) (getf entry :signaled)
            (property-result-status result)))))

(deftest the-case-report-tells-the-outcomes-apart-behind-a-fixture
  (ok (equal '(5 5 0 :passed) (open-fixture-entry :return)))
  (ok (equal '(5 0 5 :passed) (open-fixture-entry :refuse)))
  (testing "a value the evidence cannot retain still counts as returned"
    (ok (equal '(5 5 0 :passed) (open-fixture-entry :opaque))))
  (testing "a call whose cleanup failed still counts as the outcome it had"
    (ok (equal '(1 1 0 :error) (open-fixture-entry :return :cleanup-fails t)))
    (ok (equal '(1 0 1 :error) (open-fixture-entry :refuse :cleanup-fails t)))))

(deftest other-cases-report-and-project-no-new-key
  (let ((cl-spec:*registry* (make-hash-table-registry)) (*behavior* :return))
    (defspec-function answer
      (:args (x (range integer 0 9)))
      (:cases (:open (:when t) (:returns integer))))
    (let ((entry (open-entry (check-function 'answer :trials 3 :seed 1)))
          (data (first (getf (function-spec-data 'answer) :cases))))
      (ok (equal '(:name :documentation :called :passed :failed :error)
                 (loop for (key) on entry by #'cddr collect key)))
      (ok (equal '(:name :documentation :when :outcome :returns :signals :postconditions)
                 (loop for (key) on data by #'cddr collect key))))))

(deftest either-is-projected-digested-and-described
  (with-either-contract
    (let ((data (first (getf (function-spec-data 'answer) :cases)))
          (before (definition-digest (find-function-spec 'answer))))
      (ok (eq :either (getf data :outcome)))
      (ok (consp (getf data :returns)))
      (ok (consp (getf data :signals)))
      (ok (equal '((= result (* 2 x))) (getf data :postconditions)))
      (dolist (text (list (with-output-to-string (stream)
                            (describe-function 'answer :stream stream))
                          (export-specification)))
        (ok (search "a return or an error" text))
        (ok (search "returns" text))
        (ok (search "signals" text)))
      (testing "the condition spec is part of the declaration"
        (defspec-function answer
          (:args (x (range integer 0 50)))
          (:cases
            (:open (:when t)
                   (:either (:returns integer)
                            (:post (= result (* 2 x)))
                            (:signals (type error))))))
        (ok (not (equal before (definition-digest (find-function-spec 'answer)))))))))

(deftest either-failures-shrink-and-persist-in-their-case
  (with-either-contract
    (dolist (behavior '(:wrong-value :wrong-type :wrong-error))
      (testing (format nil "~S" behavior)
        (let* ((*behavior* behavior)
               (result (check-function 'answer :trials 10 :seed 4))
               (artifact (make-counterexample-artifact result))
               (copy (deserialize-counterexample-artifact
                      (serialize-counterexample-artifact artifact))))
          (ok (eq :open (trial-observation-case (property-result-failure-evidence result))))
          (ok (eq :open (trial-observation-case (property-result-shrunk-evidence result))))
          (ok (eq :same-failure
                  (getf (recheck-counterexample copy :state-policy :stateless) :status)))
          (testing "and the failure is gone once the target answers either way"
            (dolist (*behavior* '(:return :refuse))
              (ok (not (eq :same-failure
                           (getf (recheck-counterexample copy :state-policy :stateless)
                                 :status)))))))))))

(defvar *tickets* '() "Tickets TAKE-TICKET has left to hand out.")

(defun take-ticket (key)
  "Return the next ticket, or signal REFUSED when none is left."
  (declare (ignore key))
  (if *tickets* (pop *tickets*) (error 'refused)))

(deftest either-suits-a-target-whose-state-decides
  (let ((cl-spec:*registry* (make-hash-table-registry))
        (*tickets* (list 1 2)))
    (defspec-function take-ticket
      (:args (key symbol))
      (:capture (before (length *tickets*)))
      (:cases
        (:taken-or-sold-out
         "Whether tickets are left is not an input."
         (:when t)
         (:either (:returns integer) (:signals (type refused)))
         (:state-post (= (length *tickets*) (max 0 (1- before)))))))
    (testing "the target runs once per check, and :state-post follows either outcome"
      (dotimes (index 3)
        (ok (eq :passed (call-check-result-status (check-call 'take-ticket '(:a)))))
        (ok (= (max 0 (- 1 index)) (length *tickets*)))))
    (testing "a state violation after an error is found"
      (defspec-function take-ticket
        (:args (key symbol))
        (:cases (:open (:when t)
                       (:either (:returns integer) (:signals (type refused)))
                       (:state-post *tickets*))))
      (let ((result (check-call 'take-ticket '(:a))))
        (ok (eq :failed (call-check-result-status result)))
        (ok (eq :state-postcondition
                (trial-observation-reason (call-check-result-observation result))))))))

(deftest either-binds-fixed-multiple-values
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (defspec-function floor
      (:args (a integer) (b integer))
      (:cases
        (:open (:when t)
               (:either (:returns (values integer integer))
                        (:post-values (quotient remainder)
                          (= a (+ remainder (* b quotient))))
                        (:signals (type division-by-zero))))))
    (ok (eq :passed (call-check-result-status (check-call 'floor '(7 2)))))
    (ok (eq :passed (call-check-result-status (check-call 'floor '(7 0)))))))

(deftest either-refuses-instrumentation-like-other-cases
  (with-either-contract
    (ok (handler-case (progn (instrument-function 'answer) nil)
          (unsupported-instrumentation-target () t)))))

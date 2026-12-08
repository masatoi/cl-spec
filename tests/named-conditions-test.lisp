;;;; tests/named-conditions-test.lisp
;;;;
;;;; Named conditions in :PRE, :POST, :POST-VALUES and :STATE-POST.  A name only
;;;; labels a form: the tests compare a named contract with the same contract
;;;; written bare and require the same verdict, failure identity and
;;;; counterexample, then check where the names surface (FUNCTION-SPEC-DATA, the
;;;; digest, DESCRIBE-FUNCTION) and the refusals of malformed names.

(defpackage #:cl-spec/tests/named-conditions-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry #:defspec-function
                #:check-function #:result-data #:function-spec-data #:definition-digest
                #:describe-function #:invalid-function-spec-form #:invalid-function-spec-form-reason
                #:check-call #:call-check-result-status #:check-fixture #:fixture-check-data
                #:defgenerator #:defspec)
  (:import-from #:cl-spec/src/function-spec
                #:resolve-function-spec)
  (:import-from #:cl-spec/src/function-spec-definition
                #:function-spec-condition-names)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/named-conditions-test)

;;; Targets

(defun nc-debit (balance amount)
  "Return BALANCE less AMOUNT."
  (- balance amount))

(defun nc-wrong-debit (balance amount)
  "Take half the difference: never negative, never more, rarely exact."
  (floor (- balance amount) 2))

(defun nc-bump (cell)
  "Increment the integer in CELL by one."
  (incf (car cell)))

(defun nc-wrong-bump (cell)
  "Increment the integer in CELL by two."
  (incf (car cell) 2))

(defun nc-size (amount)
  "Return :LARGE for every AMOUNT, wrongly."
  (declare (ignore amount))
  :large)

;;; Contracts, each written once with names and once bare.

(defmacro debit-contract (target named)
  "Expand into TARGET's debit contract, with named conditions when NAMED."
  (if named
      `(defspec-function ,target
         (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
         (:pre ((:admitted "The amount fits the balance.") (<= amount balance)))
         (:returns integer)
         (:post ((:non-negative) (>= result 0))
                (<= result balance)
                ((:exact-deduction "Exactly the amount is taken.")
                 (= result (- balance amount)))))
      `(defspec-function ,target
         (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
         (:pre (<= amount balance))
         (:returns integer)
         (:post (>= result 0)
                (<= result balance)
                (= result (- balance amount))))))

(defmacro bump-contract (target named)
  "Expand into TARGET's state-observing contract, with a named state-post when NAMED."
  (if named
      `(defspec-function ,target
         (:args (cell (list-of (range integer 0 10) :min-length 1 :max-length 1)))
         (:capture (before (car cell)))
         (:returns integer)
         (:state-post ((:grew) (> (car cell) before))
                      ((:by-one "The cell grows by exactly one.") (= (car cell) (1+ before)))))
      `(defspec-function ,target
         (:args (cell (list-of (range integer 0 10) :min-length 1 :max-length 1)))
         (:capture (before (car cell)))
         (:returns integer)
         (:state-post (> (car cell) before)
                      (= (car cell) (1+ before))))))

(defun define-debit (target &key named)
  "Register a debit contract on TARGET, with named conditions when NAMED."
  (ecase target
    (nc-debit (if named (debit-contract nc-debit t) (debit-contract nc-debit nil)))
    (nc-wrong-debit (if named
                        (debit-contract nc-wrong-debit t)
                        (debit-contract nc-wrong-debit nil)))))

(defun define-bump (target &key named)
  "Register a state-observing contract on TARGET, with a named state-post when NAMED."
  (ecase target
    (nc-bump (if named (bump-contract nc-bump t) (bump-contract nc-bump nil)))
    (nc-wrong-bump (if named (bump-contract nc-wrong-bump t) (bump-contract nc-wrong-bump nil)))))

(defun define-size (&key named)
  "Register a case contract on NC-SIZE, with a named case postcondition when NAMED."
  (if named
      (defspec-function nc-size
        (:args (amount (range integer 1 200)))
        (:cases
         (:small (:when (< amount 100)) (:returns symbol)
          (:post ((:is-small "Small amounts are :SMALL.") (eq result :small))))
         (:large (:when (>= amount 100)) (:returns symbol) (:post (eq result :large)))))
      (defspec-function nc-size
        (:args (amount (range integer 1 200)))
        (:cases
         (:small (:when (< amount 100)) (:returns symbol) (:post (eq result :small)))
         (:large (:when (>= amount 100)) (:returns symbol) (:post (eq result :large)))))))

(defun failure-identity (data)
  "The parts of a result record that identify its failure and counterexample."
  (list (getf data :status)
        (loop for key in '(:failure :shrunk-failure)
              for failure = (getf data key)
              collect (list (getf failure :reason) (getf failure :signature)
                            (getf failure :explanation) (getf failure :arguments)
                            (getf failure :case)
                            (getf (getf failure :state) :state-post)))))

(defun checked (definer target &rest options)
  "Define TARGET's contract with DEFINER and OPTIONS in a fresh registry; check it."
  (let ((*registry* (make-hash-table-registry)))
    (apply definer target options)
    (result-data (check-function target :trials 20 :seed 11))))

(defun refusal (form)
  "Return the INVALID-FUNCTION-SPEC-FORM FORM's expansion signals, or NIL."
  (handler-case (progn (macroexpand-1 form) nil)
    (invalid-function-spec-form (condition) condition)))

(defun describe-text (name &rest arguments)
  "Return what DESCRIBE-FUNCTION prints for NAME."
  (with-output-to-string (stream)
    (apply #'describe-function name :stream stream arguments)))

(defun field-line-p (text label value)
  "True when a line of TEXT shows LABEL and then VALUE as the value after it."
  (with-input-from-string (stream text)
    (loop for line = (read-line stream nil)
          while line
          thereis (let* ((trimmed (string-left-trim " " line))
                         (rest (and (eql 0 (search label trimmed))
                                    (string-trim " " (subseq trimmed (length label))))))
                    (equal rest value)))))

(defvar *fixture-fault* nil
  "Select a phase of NC-FIXTURE-TARGET that signals during a check.")

(defun nc-fixture-target (cell)
  "Increment the integer in CELL by two, so every result has the cell's parity."
  (when (eq *fixture-fault* :target) (error "fixture target failed"))
  (incf (car cell) 2))

(defun define-faulty-fixture ()
  "Register NC-FIXTURE-TARGET with a fixture whose setup or cleanup fails on request,
and a named postcondition the even results violate."
  (defspec-function nc-fixture-target
    (:args (cell (list-of (range integer 0 100) :min-length 1 :max-length 1)))
    (:fixture (:isolation :fresh) (:version 1)
     (:recipe (start (range integer 0 10)))
     (:setup (context)
       (declare (ignore context))
       (when (eq *fixture-fault* :setup) (error "setup failed"))
       (list (list (+ 10 start))))
     (:cleanup (context)
       (declare (ignore context))
       (when (eq *fixture-fault* :cleanup) (error "cleanup failed"))))
    (:capture (before (if (eq *fixture-fault* :capture)
                          (error "fixture capture failed")
                          (car cell))))
    (:returns integer)
    (:post ((:odd "The result is odd.") (oddp result)))))

(defclass |AccountRow| () ()
  (:documentation "An object a fixture record cannot freeze."))

(defun nc-opaque-target (object)
  "Return 2 for any OBJECT."
  (declare (ignore object))
  2)

(defun define-fixture-bump ()
  "Register NC-WRONG-BUMP with a fixture whose recipe START :SETUP turns into a cell
holding 10 + START, and a named postcondition the even results violate."
  (defspec-function nc-wrong-bump
    (:args (cell (list-of (range integer 0 100) :min-length 1 :max-length 1)))
    (:fixture (:isolation :fresh) (:version 1)
     (:recipe (start (range integer 0 10)))
     (:setup (context) (list (list (+ 10 start))))
     (:cleanup (context) nil))
    (:returns integer)
    (:post (integerp result)
           ((:odd "The result is odd.") (oddp result)))))

;;; Semantics are those of the bare forms.

(deftest named-and-bare-contracts-judge-alike
  (testing "a passing contract passes either way"
    (ok (eq :passed (getf (checked #'define-debit 'nc-debit :named t) :status)))
    (ok (equal (failure-identity (checked #'define-debit 'nc-debit :named t))
               (failure-identity (checked #'define-debit 'nc-debit)))))
  (testing "a postcondition failure keeps its index identity and counterexample"
    (let ((named (checked #'define-debit 'nc-wrong-debit :named t))
          (bare (checked #'define-debit 'nc-wrong-debit)))
      (ok (eq :failed (getf named :status)))
      (ok (equal (failure-identity named) (failure-identity bare)))))
  (testing "a state-post failure keeps its index identity"
    (let ((named (checked #'define-bump 'nc-wrong-bump :named t))
          (bare (checked #'define-bump 'nc-wrong-bump)))
      (ok (eq :failed (getf named :status)))
      (ok (equal (failure-identity named) (failure-identity bare)))))
  (testing "a case postcondition failure keeps its case and index"
    (let ((named (let ((*registry* (make-hash-table-registry)))
                   (define-size :named t)
                   (result-data (check-function 'nc-size :trials 20 :seed 11))))
          (bare (let ((*registry* (make-hash-table-registry)))
                  (define-size)
                  (result-data (check-function 'nc-size :trials 20 :seed 11)))))
      (ok (eq :failed (getf named :status)))
      (ok (equal (failure-identity named) (failure-identity bare))))))

;;; Where names surface

(deftest names-are-projected-aligned-with-the-bare-forms
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-debit :named t)
    (define-size :named t)
    (let ((data (function-spec-data 'nc-debit)))
      (ok (equal '((<= amount balance)) (getf data :preconditions)))
      (ok (equal '((>= result 0) (<= result balance) (= result (- balance amount)))
                 (getf data :postconditions)))
      (ok (equal '(:pre ((:name :admitted :documentation "The amount fits the balance."))
                   :post ((:name :non-negative) nil
                          (:name :exact-deduction
                           :documentation "Exactly the amount is taken.")))
                 (getf data :condition-names))))
    (let ((small (first (getf (function-spec-data 'nc-size) :cases)))
          (large (second (getf (function-spec-data 'nc-size) :cases))))
      (ok (equal '(:post ((:name :is-small :documentation "Small amounts are :SMALL.")))
                 (getf small :condition-names)))
      (ok (eq :absent (getf large :condition-names :absent))))))

(deftest a-table-that-names-nothing-is-dropped
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-debit)
    (let ((contract (resolve-function-spec 'nc-debit *registry*))
          (before (definition-digest 'nc-debit :entity-kind :function-spec)))
      (reinitialize-instance contract :condition-names '(:post (nil nil nil)))
      (ok (null (function-spec-condition-names contract)))
      (ok (eq :absent (getf (function-spec-data 'nc-debit) :condition-names :absent)))
      (ok (equal before (definition-digest 'nc-debit :entity-kind :function-spec)))
      (testing "a clause that names something is kept beside one that does not"
        (reinitialize-instance contract
                               :condition-names '(:pre ((:name :a)) :post (nil nil nil)))
        (ok (equal '(:pre ((:name :a))) (function-spec-condition-names contract)))))))

(deftest a-contract-without-names-projects-as-before
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-debit)
    (ok (eq :absent (getf (function-spec-data 'nc-debit) :condition-names :absent)))))

(deftest names-and-their-documentation-are-in-the-digest
  (flet ((digest (define)
           (let ((*registry* (make-hash-table-registry)))
             (funcall define)
             (definition-digest 'nc-debit :entity-kind :function-spec))))
    (let ((bare (digest (lambda ()
                          (defspec-function nc-debit
                            (:args (balance integer) (amount integer))
                            (:post (= result (- balance amount)))))))
          (named (digest (lambda ()
                           (defspec-function nc-debit
                             (:args (balance integer) (amount integer))
                             (:post ((:exact) (= result (- balance amount))))))))
          (documented (digest (lambda ()
                                (defspec-function nc-debit
                                  (:args (balance integer) (amount integer))
                                  (:post ((:exact "Exact.") (= result (- balance amount)))))))))
      (ok (not (equal bare named)))
      (ok (not (equal named documented))))))

(deftest new-forms-without-new-names-drop-the-stale-names
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-debit :named t)
    (let ((contract (resolve-function-spec 'nc-debit *registry*)))
      (reinitialize-instance contract
                             :postconditions '((integerp result))
                             :postcondition-function
                             (lambda (result balance amount)
                               (declare (ignore balance amount))
                               (integerp result)))
      (ok (eq :absent (getf (function-spec-condition-names contract) :post :absent)))
      (ok (getf (function-spec-condition-names contract) :pre)))))

(deftest a-malformed-name-table-is-refused-and-rolled-back
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-debit :named t)
    (let* ((contract (resolve-function-spec 'nc-debit *registry*))
           (before (function-spec-condition-names contract)))
      (dolist (names '((:post ((:name "not-a-keyword") nil nil))
                       (:post ((:name :a) nil))
                       (:post ((:name :a) (:name :a) nil))
                       (:returns ((:name :a)))))
        (ok (handler-case (progn (reinitialize-instance contract :condition-names names) nil)
              (invalid-function-spec-form () t)))
        (ok (equal before (function-spec-condition-names contract)))))))

;;; Refusals at definition time

(deftest malformed-named-conditions-are-refused
  (dolist (clause '((:post ((:a) (>= result 0)) ((:a) (<= result 9)))
                    (:post ((:lonely)))
                    (:post ((:doc-only "Only documentation.")))
                    (:post ((:two-forms) (>= result 0) (<= result 9)))
                    (:post ((:not-a-doc 1) (>= result 0)))
                    (:post ((:extra "Doc." :more) (>= result 0)))
                    (:post ((:string-form) "Not a form."))
                    (:post ((:dotted) . result))
                    (:post ((:dotted-head . "Doc.") (>= result 0)))))
    (ok (refusal `(defspec-function nc-debit
                    (:args (balance integer) (amount integer))
                    ,clause))))
  (testing "the same rules apply inside a case"
    (ok (refusal '(defspec-function nc-size
                   (:args (amount integer))
                   (:cases (:only (:when t) (:returns symbol)
                            (:post ((:a) (symbolp result)) ((:a) (eq result :x))))))))))

(deftest non-keyword-condition-names-report-a-clause-error
  (dolist (form '((defspec-function nc-debit
                   (:args (balance integer) (amount integer))
                   (:returns integer)
                   (:post ((non-negative) (>= result 0))))
                  (defspec-function nc-size
                   (:args (amount integer))
                   (:cases (:only (:when t) (:returns symbol)
                            (:post ((a-name "A condition.") (symbolp result))))))))
    (let ((condition (refusal form)))
      (ok (and condition (search "condition name must be a keyword"
                                 (princ-to-string condition)))))))

(deftest non-keyword-condition-name-reasons-do-not-print-malformed-values
  (let ((cycle (list 'non-negative))
        ;; Keep the regression safe even if a reason starts printing the value again.
        (*print-circle* t))
    (setf (cdr cycle) cycle)
    (dolist (name (list cycle (format nil "first~%second")))
      (let ((condition (refusal `(defspec-function nc-identity
                                  (:args (x integer))
                                  (:returns integer)
                                  (:post ((,name) t))))))
        (ok (and condition
                 (string= "the condition name must be a keyword"
                          (invalid-function-spec-form-reason condition))))
        (ok (and condition (search "is not a valid function spec clause"
                                   (princ-to-string condition))))))))

(deftest a-lambda-operator-is-an-ordinary-condition-form
  (let ((*registry* (make-hash-table-registry)))
    (defspec-function nc-identity
      (:args (x integer))
      (:pre ((lambda (n) (> n 0)) x))
      (:returns integer))
    (let ((data (function-spec-data 'nc-identity)))
      (ok (equal '(((lambda (n) (> n 0)) x)) (getf data :preconditions)))
      (ok (eq :absent (getf data :condition-names :absent))))
    (ok (eq :rejected (call-check-result-status (check-call 'nc-identity '(0)))))
    (ok (eq :passed (call-check-result-status (check-call 'nc-identity '(1)))))))

;;; A call stays a call

(defun nc-identity (x)
  "Return X."
  x)

(deftest a-call-headed-by-a-keyword-is-not-read-as-a-name
  ;; A list headed by a keyword is an ordinary call, here to a local function;
  ;; only ((NAME ...) FORM) names a condition.
  (let ((*registry* (make-hash-table-registry)))
    (flet ((:positive (value) (plusp value)))
      (defspec-function nc-identity
        (:args (x (range integer -5 5)))
        (:pre (:positive x))
        (:returns integer)))
    (let ((data (function-spec-data 'nc-identity)))
      (ok (equal '((:positive x)) (getf data :preconditions)))
      (ok (eq :absent (getf data :condition-names :absent))))
    (ok (eq :rejected (call-check-result-status (check-call 'nc-identity '(-1)))))
    (ok (eq :passed (call-check-result-status (check-call 'nc-identity '(1)))))))

;;; The human-readable view

(deftest describe-function-shows-names-and-the-failed-condition
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-wrong-debit :named t)
    (let ((text (describe-text 'nc-wrong-debit)))
      (ok (search ":exact-deduction" text))
      (ok (search "Exactly the amount is taken." text))
      (ok (search ":admitted" text)))
    (let* ((result (check-function 'nc-wrong-debit :trials 20 :seed 11))
           (failure (or (getf (result-data result) :shrunk-failure)
                        (getf (result-data result) :failure)))
           (index (second (getf failure :explanation)))
           (expected (getf (nth index (getf (getf (function-spec-data 'nc-wrong-debit)
                                                   :condition-names)
                                             :post))
                           :name))
           (text (describe-text 'nc-wrong-debit :detail :evidence :results (list result))))
      (ok (search (format nil ":post form ~D ~(~S~)" index expected) text))
      (testing "under another declaration the index is shown without a guessed name"
        (define-debit 'nc-wrong-debit)
        (let ((changed (describe-text 'nc-wrong-debit :detail :evidence
                                      :results (list result))))
          (ok (search (format nil ":post form ~D" index) changed))
          (ok (search "name not shown" changed))
          (ok (not (search (format nil "~(~S~)" expected) changed))))))))

(deftest describe-function-names-a-failed-state-post
  (let* ((*registry* (make-hash-table-registry))
         (result (progn (define-bump 'nc-wrong-bump :named t)
                        (check-function 'nc-wrong-bump :trials 20 :seed 11)))
         (text (describe-text 'nc-wrong-bump :detail :evidence :results (list result))))
    (ok (search ":state-post form 1 :by-one" text))
    (ok (search "The cell grows by exactly one." text))))

(deftest describe-function-names-a-failed-case-condition
  (let* ((*registry* (make-hash-table-registry))
         (result (progn (define-size :named t)
                        (check-function 'nc-size :trials 20 :seed 11)))
         (text (describe-text 'nc-size :detail :evidence :results (list result))))
    (ok (search "case              :small" text))
    (ok (search ":post form 0 :is-small" text))
    (ok (search "Small amounts are :SMALL." text))))

(deftest describe-function-separates-a-fixture-recipe-from-the-arguments
  (let ((*registry* (make-hash-table-registry)))
    (define-fixture-bump)
    (testing "a generated run"
      (let ((text (describe-text 'nc-wrong-bump :detail :evidence
                                 :results (list (check-function 'nc-wrong-bump
                                                                :trials 20 :seed 11)))))
        (ok (search ":post form 1 :odd" text))
        (ok (search "The result is odd." text))
        (ok (field-line-p text "recipe" "0"))
        (ok (field-line-p text "setup arguments" "((10))"))))
    (testing "one recipe checked by CHECK-FIXTURE"
      (let ((text (describe-text 'nc-wrong-bump :detail :evidence
                                 :results (list (check-fixture 'nc-wrong-bump 4)))))
        (ok (search ":post form 1 :odd" text))
        (ok (field-line-p text "recipe" "4"))
        (ok (field-line-p text "setup arguments" "((14))"))))
    (testing "one call checked by CHECK-CALL"
      (let ((text (describe-text 'nc-wrong-bump :detail :evidence
                                 :results (list (check-call 'nc-wrong-bump '((30)))))))
        (ok (search ":post form 1 :odd" text))
        (ok (field-line-p text "arguments" "((30))"))
        (ok (not (search "recipe" text)))))))

(deftest a-failed-condition-is-named-from-the-compared-definition
  ;; The name is read from the definition object whose digest was compared, so a
  ;; definition registered under the name afterwards cannot lend it its names.
  (let ((*registry* (make-hash-table-registry)))
    (define-debit 'nc-wrong-debit :named t)
    (let* ((result (check-function 'nc-wrong-debit :trials 20 :seed 11))
           (subject (getf (cl-spec/main:evidence-summary result) :subject)))
      (multiple-value-bind (match compared)
          (cl-spec/src/description/evidence:declaration-match :function-spec subject *registry*)
        (ok (eq :declaration-matches match))
        (ok (eq compared (resolve-function-spec 'nc-wrong-debit *registry*)))
        (defspec-function nc-wrong-debit
          (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
          (:returns integer)
          (:post ((:renamed-zero) (>= result 0))
                 ((:renamed-one) (<= result balance))
                 ((:renamed-two) (= result (- balance amount)))))
        (let ((section (prin1-to-string
                        (cl-spec/src/description/evidence::failure-section
                         result match compared))))
          (ok (search ":exact-deduction" section :test #'char-equal))
          (ok (not (search ":renamed" section :test #'char-equal))))))))

(deftest describe-function-shows-why-a-fixture-recipe-failed
  (let ((*registry* (make-hash-table-registry)))
    (define-faulty-fixture)
    (flet ((text (recipe fault)
             (let ((*fixture-fault* fault))
               (describe-text 'nc-fixture-target :detail :evidence
                              :results (list (check-fixture 'nc-fixture-target recipe))))))
      (testing "a setup that failed before the call"
        (let ((text (text 3 :setup)))
          (ok (field-line-p text "reason" ":fixture-setup-error"))
          (ok (field-line-p text "fixture error" ":setup simple-error setup failed"))
          (ok (field-line-p text "target called" "no"))
          (ok (not (search "call check" text)))
          (ok (field-line-p text "recipe" "3"))))
      (testing "a cleanup that failed after the call passed"
        (let ((text (text 3 :cleanup)))
          (ok (field-line-p text "reason" ":fixture-cleanup-error"))
          (ok (field-line-p text "fixture error" ":cleanup simple-error cleanup failed"))
          (ok (field-line-p text "target called" "yes"))
          (ok (field-line-p text "call check" ":passed"))
          (ok (not (field-line-p text "condition" "cleanup failed")))
          (ok (field-line-p text "setup arguments" "((13))"))))
      (testing "a cleanup that failed after the call broke a named condition"
        (let ((text (text 4 :cleanup)))
          (ok (field-line-p text "reason" ":fixture-cleanup-error"))
          (ok (field-line-p text "target called" "yes"))
          (ok (field-line-p text "call check" ":failed :postcondition"))
          (ok (search ":post form 0 :odd" text))
          (ok (field-line-p text "recipe" "4")))))))

(deftest describe-function-shows-saved-fixture-call-condition-reports
  (let ((*registry* (make-hash-table-registry)))
    (define-faulty-fixture)
    (let ((*fixture-fault* :target))
      (testing "target errors show the same condition in direct and fixture-backed results"
        (dolist (result (list (check-call 'nc-fixture-target '((13)))
                              (check-fixture 'nc-fixture-target 3)
                              (check-function 'nc-fixture-target :trials 1 :seed 11)))
          (let ((text (describe-text 'nc-fixture-target :detail :evidence
                                     :results (list result))))
            (ok (field-line-p text "condition" "fixture target failed"))
            (ok (not (search "fixture error" text)))))))
    (let ((*fixture-fault* :capture))
      (testing "a capture error retains its message without recording a target call"
        (let* ((result (check-fixture 'nc-fixture-target 3))
               (observation (getf (fixture-check-data result) :observation))
               (report (getf observation :condition-report))
               (text (describe-text 'nc-fixture-target :detail :evidence
                                    :results (list result))))
          (ok (and (search "The :capture binding" report)
                   (field-line-p text "condition" report)))
          (ok (field-line-p text "target called" "no"))
          (ok (field-line-p text "call check" ":error :contract-error phase :capture")))))))

(deftest describe-function-distinguishes-target-entry-from-call-check
  (dolist (phase '(:capture :case-selection))
    (let ((*registry* (make-hash-table-registry)))
      (defspec-function nc-fixture-target
        (:args (value (list-of integer)))
        (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
         (:setup (context) (declare (ignore context)) (list (list recipe)))
         (:cleanup (context) (declare (ignore context recipe)) nil))
        (:capture (before (if (eq phase :capture) (error "capture failed") (car value))))
        (:cases (:only (:when (if (eq phase :case-selection) (error "guard failed") t))
                       (:returns integer) (:state-post (= before (car value))))))
      (dolist (result (list (check-fixture 'nc-fixture-target 3)
                            (check-function 'nc-fixture-target :trials 1 :seed 1)))
        (let ((text (describe-text 'nc-fixture-target :detail :evidence :results (list result))))
          (ok (field-line-p text "target called" "no"))
          (ok (field-line-p text "call check"
                            (ecase phase
                              (:capture ":error :contract-error phase :capture")
                              (:case-selection ":error :contract-error phase :case-selection")))))))))

(deftest describe-function-distinguishes-an-unrecorded-recipe-from-nil
  (let ((*registry* (make-hash-table-registry)))
    (define-faulty-fixture)
    (flet ((text (recipe)
             (describe-text 'nc-fixture-target :detail :evidence
                            :results (list (check-fixture 'nc-fixture-target recipe)))))
      (testing "a recipe the fixture could not copy"
        (let ((text (text (make-hash-table))))
          (ok (field-line-p text "reason" ":fixture-recipe-invalid"))
          (ok (field-line-p text "recipe" "not recorded"))
          (ok (not (field-line-p text "recipe" "nil")))))
      (testing "a copied NIL recipe the schema refused"
        (let ((text (text nil)))
          (ok (field-line-p text "reason" ":fixture-recipe-invalid"))
          (ok (field-line-p text "recipe" "nil")))))))

(deftest describe-function-shows-the-run-error-beside-the-failure
  ;; The original recipe 10 fails the named :POST; the cleanup of the shrink
  ;; candidate 5 then fails and stops the run.  Both records are shown.
  (let ((*registry* (make-hash-table-registry)))
    (defgenerator nc-abort-recipes ()
      (:shrink (value) (declare (ignore value)) '(5 1))
      10)
    (defspec nc-abort-recipe integer (:generator nc-abort-recipes))
    (defspec-function nc-fixture-target
      (:args (cell (list-of (range integer 0 100) :min-length 1 :max-length 1)))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe nc-abort-recipe))
       (:setup (context) (declare (ignore context)) (list (list recipe)))
       (:cleanup (context)
         (declare (ignore context))
         (when (= recipe 5) (error "cleanup failed"))))
      (:returns integer)
      (:post ((:odd "The result is odd.") (oddp result))))
    (let* ((result (check-function 'nc-fixture-target :trials 1 :seed 3))
           (text (describe-text 'nc-fixture-target :detail :evidence :results (list result)))
           (run-error (search "run error (it stopped the run" text)))
      (ok (eq :error (getf (result-data result) :status)))
      (ok run-error)
      (ok (search ":post form 0 :odd" text :end2 run-error))
      (ok (search "recipe            10" text :end2 run-error))
      (ok (search ":fixture-cleanup-error" text :start2 run-error))
      (ok (search "recipe           5" text :start2 run-error)))))

(deftest describe-function-says-why-setup-arguments-are-not-shown
  (let ((*registry* (make-hash-table-registry)))
    (defspec-function nc-opaque-target
      (:args (object t))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (n (range integer 0 3)))
       (:setup (context) (declare (ignore context)) (list (make-instance '|AccountRow|)))
       (:cleanup (context) (declare (ignore context)) nil))
      (:returns integer)
      (:post ((:odd) (oddp result))))
    (let ((text (describe-text 'nc-opaque-target :detail :evidence
                               :results (list (check-fixture 'nc-opaque-target 1)))))
      (ok (field-line-p text "setup arguments"
                        "not shown: :unavailable :opaque-value type |AccountRow|")))))


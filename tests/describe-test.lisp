;;;; tests/describe-test.lisp
;;;;
;;;; The human-readable DESCRIBE-* views.  Most assertions derive their expected
;;;; text from the structured data the view projects (FUNCTION-SPEC-DATA,
;;;; REQUIREMENTS-DATA, EVIDENCE-SUMMARY) rather than from a stored snapshot, so a
;;;; test fails when the rendering and the data disagree.  The negative tests pin
;;;; the evidence vocabulary: an unverified, missing or stale row must never read
;;;; as satisfied.

(defpackage #:cl-spec/tests/describe-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry
                #:defspec #:defspec-function #:defproperty #:defgenerator
                #:register-law #:register-law-set #:register-requirements
                #:requirements-data #:check-requirements #:assess-requirements
                #:function-spec-data #:property-data #:spec-data
                #:check-function #:run-property
                #:invalid-argument #:unknown-spec #:unknown-property
                #:describe-spec #:describe-property #:describe-function
                #:describe-requirements)
  (:import-from #:cl-spec/src/registry #:registry-revision)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/describe-test)

;;; Fixture

(defvar *predicate-calls* 0
  "Counts calls of COUNTED-NATURAL-P, which no description may make.")

(defun counted-natural-p (value)
  "A spec predicate that records every call."
  (incf *predicate-calls*)
  (and (integerp value) (>= value 0)))

(defun debit (balance amount)
  "Return BALANCE less AMOUNT."
  (- balance amount))

(defun classify-amount (amount)
  "Return :SMALL below 100, otherwise :LARGE."
  (if (< amount 100) :small :large))

(defun undeclared-operation (value)
  "An operation with properties and requirements but no function contract."
  value)

(defun define-debit-contract (&key weaker)
  "Register DEBIT's contract; WEAKER replaces its postcondition with a weaker one,
which changes the contract's definition digest."
  (if weaker
      (defspec-function debit
        "Subtract AMOUNT from BALANCE."
        (:args (balance (and integer (range 0 1000))) (amount money))
        (:pre (<= amount balance))
        (:returns (and integer (range 0 *)))
        (:post (<= result balance)))
      (defspec-function debit
        "Subtract AMOUNT from BALANCE."
        (:args (balance (and integer (range 0 1000))) (amount money))
        (:pre (<= amount balance))
        (:returns (and integer (range 0 *)))
        (:post (= result (- balance amount))))))

(defun make-describe-registry ()
  "Return a fresh registry holding the contracts, properties and requirements
the tests describe."
  (let ((*registry* (make-hash-table-registry)))
    (defspec money (and integer (range 1 1000)))
    (defgenerator naturals () 7)
    (defspec natural (satisfies counted-natural-p) (:generator naturals))
    (define-debit-contract)
    (defspec-function classify-amount
      "Classify AMOUNT by size."
      (:args (amount money))
      (:cases
       (:small "Below one hundred." (:when (< amount 100)) (:returns (member :small)))
       (:large (:when (>= amount 100)) (:returns (member :large)))))
    (defproperty debit-stays-natural ((balance natural) (amount money))
      "A debit admitted by the precondition never goes below zero."
      (:about debit)
      (:trials (:smoke 3 :normal 5))
      (or (> amount balance) (>= (debit balance amount) 0)))
    (defproperty undeclared-identity ((value money))
      (:about undeclared-operation)
      (:trials (:normal 3))
      (eql value (undeclared-operation value)))
    (register-law 'conservation :revision 1 :description "Nothing is created or lost.")
    (register-law 'non-negative :revision 1)
    (register-law-set 'ledger-laws '((:law conservation) (:law non-negative)))
    (register-requirements 'debit '(ledger-laws)
                           :bindings '(((:law non-negative) (:property debit-stays-natural))))
    (register-requirements 'undeclared-operation '(ledger-laws)
                           :bindings '(((:law conservation) (:property undeclared-identity))
                                       ((:law non-negative) (:property absent-property))))
    *registry*))

(defun describe-text (function name &rest arguments)
  "Return what FUNCTION prints for NAME and ARGUMENTS."
  (with-output-to-string (stream)
    (apply function name :stream stream arguments)))

(defun text-lines (text)
  "Split TEXT into its lines."
  (with-input-from-string (in text)
    (loop for line = (read-line in nil) while line collect line)))

(defun contains-p (text fragment)
  "True when FRAGMENT occurs in TEXT."
  (and (search fragment text) t))

(defun line-with (text &rest fragments)
  "Return the first line of TEXT containing every FRAGMENT, or NIL."
  (find-if (lambda (line) (every (lambda (fragment) (search fragment line)) fragments))
           (text-lines text)))

(defun printed (object)
  "Print OBJECT as the description prints a form of this test package."
  (let ((*package* (find-package '#:cl-spec/tests/describe-test))
        (*print-case* :downcase) (*print-pretty* nil))
    (prin1-to-string object)))

(defun law-line (text law)
  "The line of TEXT that reports LAW's obligation."
  (find-if (lambda (line)
             (let ((start (position-if-not (lambda (char) (char= char #\Space)) line)))
               (and start (eql start (search (printed law) line :start2 start)))))
           (text-lines text)))

;;; Function contracts

(deftest describe-function-summary-projects-the-contract-data
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (data (function-spec-data 'debit))
         (text (describe-text #'describe-function 'debit)))
    (testing "the header names the function and the documentation follows"
      (ok (contains-p (first (text-lines text)) "debit"))
      (ok (contains-p text (getf data :documentation))))
    (testing "every argument appears with its spec as written"
      (dolist (argument (getf data :arguments))
        (ok (line-with text (printed (getf argument :variable))
                       (printed (getf (getf argument :spec) :source-form))))))
    (testing "each precondition and postcondition form appears as written"
      (dolist (form (append (getf data :preconditions) (getf data :postconditions)))
        (ok (line-with text (printed form)))))
    (testing "the return spec and related properties are listed"
      (ok (line-with text (printed (getf (getf data :returns) :source-form))))
      (ok (line-with text "debit-stays-natural")))
    (testing "the summary says it shows no evidence"
      (ok (contains-p text "Evidence is not shown")))))

(deftest describe-function-lists-cases-in-declaration-order
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (data (function-spec-data 'classify-amount))
         (text (describe-text #'describe-function 'classify-amount)))
    (let ((positions (loop for case in (getf data :cases)
                           collect (search (printed (getf case :name)) text))))
      (ok (every #'integerp positions))
      (ok (equal positions (sort (copy-list positions) #'<))))
    (dolist (case (getf data :cases))
      (ok (line-with text (printed (getf case :when))))
      (ok (line-with text (printed (getf (getf case :returns) :source-form)))))
    (ok (contains-p text "Below one hundred."))))

(deftest describe-function-reports-a-missing-contract-without-signalling
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (text (describe-text #'describe-function 'undeclared-operation)))
    (ok (contains-p text "No function contract is registered"))
    (ok (line-with text "undeclared-identity"))
    (testing "an obligation bound to an unregistered property reads as missing"
      (let ((line (law-line text 'non-negative)))
        (ok line)
        (ok (contains-p line ":missing"))
        (ok (contains-p line "MISSING"))
        (ok (not (contains-p line ":satisfied")))))))

(deftest describe-function-on-an-unknown-symbol-says-nothing-is-registered
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (text (describe-text #'describe-function 'no-such-operation)))
    (ok (contains-p text "No function contract is registered"))
    (ok (contains-p text "No property is registered about"))
    (ok (contains-p text "No requirement is declared"))))

(deftest describe-function-requirement-rows-match-requirements-data
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (report (requirements-data 'debit))
         (text (describe-text #'describe-function 'debit)))
    (dolist (row (getf report :obligations))
      (let ((line (law-line text (getf (getf row :key) :law))))
        (ok line)
        (ok (contains-p line (printed (getf row :binding-status))))))
    (testing "an unbound obligation is visibly missing, never satisfied"
      (let ((line (law-line text 'conservation)))
        (ok (contains-p line ":unmapped"))
        (ok (contains-p line "MISSING"))
        (ok (not (contains-p line ":satisfied")))))
    (testing "a bound obligation is not presented as evidence"
      (ok (contains-p (law-line text 'non-negative) "not evidence")))))

(deftest describe-function-verification-shows-where-settings-live
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (text (describe-text #'describe-function 'debit :detail :verification)))
    (ok (contains-p text "supplied at run time"))
    (ok (line-with text "debit-stays-natural"))
    (ok (line-with text ":smoke" "3"))
    (ok (contains-p text ":policy-version"))))

(deftest describe-function-full-shows-identity-and-dependencies
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (data (function-spec-data 'debit))
         (text (describe-text #'describe-function 'debit :detail :full)))
    (ok (contains-p text (getf data :definition-digest)))
    (ok (line-with text "money"))
    (ok (contains-p text ":target-implementation"))))

;;; Evidence

(deftest evidence-view-without-evidence-is-unverified
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (text (describe-text #'describe-function 'debit :detail :evidence)))
    (ok (contains-p text "nothing was run"))
    (ok (line-with text "debit-stays-natural" "no result supplied"))
    (let ((line (law-line text 'non-negative)))
      (ok (contains-p line ":unverified"))
      (ok (not (contains-p line ":satisfied"))))
    (ok (contains-p (law-line text 'conservation) ":missing-specification"))
    (ok (line-with text ":unsatisfied"))))

(deftest evidence-view-shows-a-supplied-result-and-its-limits
  (let* ((*registry* (make-describe-registry))
         (result (check-function 'debit :trials 5 :seed 1))
         (text (describe-text #'describe-function 'debit :detail :evidence
                              :results (list result))))
    (ok (line-with text ":passed"))
    (ok (line-with text ":declaration-matches"))
    (ok (line-with text ":not-assessed"))
    (ok (contains-p text ":no-correctness-proof"))
    (testing "an explicit policy is applied and reported"
      (let ((assessed (describe-text #'describe-function 'debit :detail :evidence
                                     :results (list result)
                                     :policy '(:policy-version 1 :requirements
                                               ((:kind :min-checked-trials :count 1000))))))
        (ok (line-with assessed ":insufficient"))
        (ok (not (line-with assessed "assessment" ":satisfied")))))))

(deftest evidence-view-marks-a-result-for-a-changed-definition
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (result (check-function 'debit :trials 3 :seed 1)))
    (define-debit-contract :weaker t)
    (let ((text (describe-text #'describe-function 'debit :detail :evidence
                               :results (list result))))
      (ok (line-with text ":declaration-changed"))
      (ok (not (line-with text ":declaration-matches"))))))

(deftest evidence-view-shows-requirement-evidence-and-staleness
  (let* ((*registry* (make-describe-registry))
         (check (check-requirements 'debit :seeds '(7)))
         (evidence (getf check :evidence))
         (assessed (assess-requirements 'debit :evidence evidence))
         (text (describe-text #'describe-function 'debit :detail :evidence
                              :evidence evidence)))
    (testing "each row shows the status ASSESS-REQUIREMENTS gives it"
      (dolist (row (getf assessed :obligations))
        (ok (contains-p (law-line text (getf (getf row :key) :law))
                        (printed (getf row :status))))))
    (testing "a missing obligation stays missing next to a satisfied one"
      (ok (contains-p (law-line text 'non-negative) ":satisfied"))
      (ok (contains-p (law-line text 'conservation) ":missing-specification"))
      (ok (line-with text ":unsatisfied")))
    (testing "evidence for a redefined property is stale, not satisfied"
      (defproperty debit-stays-natural ((balance natural) (amount money))
        (:about debit)
        (:trials (:smoke 3 :normal 6))
        (or (> amount balance) (>= (debit balance amount) 0)))
      (let* ((stale (describe-text #'describe-function 'debit :detail :evidence
                                   :evidence evidence))
             (line (law-line stale 'non-negative)))
        (ok (contains-p line ":stale-evidence"))
        (ok (not (contains-p line ":satisfied")))))))

(deftest evidence-arguments-require-the-evidence-detail
  (let ((*registry* (make-describe-registry)))
    (ok (handler-case (progn (describe-text #'describe-function 'debit :results nil
                                            :evidence nil :policy nil)
                             t)
          (invalid-argument () nil)))
    (ok (handler-case (progn (describe-text #'describe-function 'debit
                                            :policy '(:policy-version 1 :requirements ()))
                             nil)
          (invalid-argument () t)))
    (ok (handler-case (progn (describe-text #'describe-function 'debit :detail :evidence
                                            :results '(not-a-result))
                             nil)
          (invalid-argument () t)))))

;;; Specs, properties and requirements

(deftest describe-spec-summary-and-full
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (data (spec-data 'money))
         (text (describe-text #'describe-spec 'money)))
    (ok (contains-p (first (text-lines text)) "money"))
    (ok (line-with text (printed (getf data :source-form))))
    (ok (line-with text (printed (getf data :kind))))
    (let ((full (describe-text #'describe-spec 'money :detail :full)))
      (ok (contains-p full (getf data :definition-digest)))
      (ok (line-with full ":range")))))

(deftest describe-spec-refusals
  (let ((*registry* (make-describe-registry)))
    (ok (handler-case (progn (describe-text #'describe-spec 'no-such-spec) nil)
          (unknown-spec () t)))
    (ok (handler-case (progn (describe-text #'describe-spec 'money :detail :evidence) nil)
          (invalid-argument () t)))
    (ok (handler-case (progn (describe-text #'describe-spec 'money :detail :bogus) nil)
          (invalid-argument () t)))))

(deftest describe-property-shows-targets-body-and-bound-obligations
  ;; mallet:suppress needless-let* -- later bindings read the *REGISTRY* bound first
  (let* ((*registry* (make-describe-registry))
         (data (property-data 'debit-stays-natural))
         (text (describe-text #'describe-property 'debit-stays-natural)))
    (ok (contains-p text (getf data :documentation)))
    (ok (line-with text "debit"))
    (dolist (form (getf data :body))
      (ok (line-with text (printed form))))
    (testing "the obligation it is bound to is listed by law and target"
      (ok (line-with text "non-negative" "debit")))
    (ok (handler-case (progn (describe-text #'describe-property 'no-such-property) nil)
          (unknown-property () t)))))

(deftest describe-property-evidence-from-run-property
  (let* ((*registry* (make-describe-registry))
         (result (run-property 'debit-stays-natural :seed 3))
         (text (describe-text #'describe-property 'debit-stays-natural :detail :evidence
                              :results (list result))))
    (ok (line-with text ":passed"))
    (ok (line-with text ":declaration-matches"))
    (ok (line-with text "checked"))))

(deftest describe-requirements-shows-the-declaration-and-diagnostics
  (let ((*registry* (make-describe-registry)))
    (register-requirements 'broken '(ledger-laws absent-laws))
    (let ((text (describe-text #'describe-requirements 'broken)))
      (ok (line-with text ":unknown-law-set"))
      (ok (contains-p (law-line text 'conservation) ":unmapped")))
    (let ((text (describe-text #'describe-requirements 'never-declared)))
      (ok (line-with text ":not-required")))))

;;; Safety and determinism

(deftest descriptions-run-no-user-code-and-write-nothing
  (let* ((*registry* (make-describe-registry))
         (result (run-property 'debit-stays-natural :seed 3))
         (revision (registry-revision *registry*))
         (*predicate-calls* 0))
    (describe-text #'describe-spec 'natural :detail :full)
    (describe-text #'describe-property 'debit-stays-natural :detail :full)
    (describe-text #'describe-property 'debit-stays-natural :detail :evidence
                   :results (list result))
    (dolist (detail '(:summary :full :verification :evidence))
      (describe-text #'describe-function 'debit :detail detail))
    (describe-text #'describe-requirements 'debit)
    (ok (zerop *predicate-calls*))
    (ok (eql revision (registry-revision *registry*)))))

(deftest descriptions-are-deterministic
  (let ((*registry* (make-describe-registry)))
    (dolist (detail '(:summary :full :verification :evidence))
      (ok (string= (describe-text #'describe-function 'debit :detail detail)
                   (describe-text #'describe-function 'debit :detail detail))))
    (testing "the caller's printer settings do not change the text"
      (ok (string= (describe-text #'describe-function 'debit)
                   (let ((*print-case* :upcase) (*print-length* 2) (*print-pretty* nil))
                     (describe-text #'describe-function 'debit)))))))

(deftest descriptions-write-to-the-given-stream-and-return-nil
  (let ((*registry* (make-describe-registry)))
    (ok (null (describe-function 'debit :stream (make-broadcast-stream))))
    (ok (null (describe-spec 'money :stream (make-broadcast-stream))))
    (ok (string= (with-output-to-string (*standard-output*) (describe-spec 'money :stream t))
                 (describe-text #'describe-spec 'money)))))

;;;; tests/law-requirements-test.lisp

(defpackage #:cl-spec/tests/law-requirements-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok #:signals)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry #:clear-registry
                #:defproperty #:defspec #:defgenerator #:defspec-function
                #:invalid-argument #:register-property #:schema-info
                #:register-law #:register-law-set #:register-requirements
                #:deflaw #:deflaw-set #:defrequirements #:describe-requirements
                #:requirements-data #:list-requirement-targets
                #:check-requirements #:assess-requirements)
  (:import-from #:cl-spec/src/property #:property)
  (:import-from #:cl-spec/src/registry #:registry-revision)
  (:import-from #:cl-spec/examples/payment-requirements)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/law-requirements-test)

(defun row (data) (first (getf data :obligations)))

(defun row-status (data) (getf (row data) :status))

(defun report-with (evidence)
  (assess-requirements 'operation :evidence evidence))

(defun declared-obligation ()
  '(:law effect :parameters (:amount 2) :condition :success :domain :funded
    :observation :balances :execution-model :sequential))

(defun declare-operation (&key (obligation (declared-obligation))
                            (binding '(:property verifies-effect)) policy)
  (register-law 'effect :revision 1 :helpers '(effect-holds-p))
  (register-law-set 'payment (list obligation))
  (register-requirements 'operation '(payment)
                         :bindings (when binding (list (list obligation binding)))
                         :policy policy))

(defun operation (value) value)

(defun register-passing-property ()
  (defproperty verifies-effect ((value input))
    (:about operation)
    (:trials (:normal 2))
    (eql value (operation value))))

(defun register-failing-property ()
  (defproperty verifies-effect ((value input))
    (:about operation)
    (:trials (:normal 2))
    (not (eql value (operation value)))))

(defun register-input ()
  (defgenerator inputs () 42)
  (defspec input integer (:generator inputs)))

(deftest law-declaration-macroexpansion-leaves-the-registry-untouched
  (let ((*registry* (make-hash-table-registry)))
    (let ((revision (registry-revision *registry*)))
      (dolist (declaration '(("DEFLAW" register-law effect (:revision 1))
                             ("DEFLAW-SET" register-law-set payment (:laws effect))
                             ("DEFREQUIREMENTS" register-requirements operation
                              (:include payment))))
        (multiple-value-bind (name visibility) (find-symbol (first declaration) '#:cl-spec)
          (ok (and (eq visibility :external)
                   (eq (second declaration)
                       (first (macroexpand-1 (cons name (cddr declaration)))))))))
      (ok (eql revision (registry-revision *registry*))))))

(deftest declarative-law-requirements-preserve-the-report-and-saved-evidence
  (let ((*registry* (make-hash-table-registry)))
    (register-input)
    (register-passing-property)
    (register-law 'effect :revision 1 :description "The effect holds."
                  :helpers '(effect-holds-p))
    (register-law-set 'request-laws '((:law effect)))
    (register-law-set 'payment '((:law-set request-laws)
                                 (:law effect :observation :balances
                                  :execution-model :sequential)))
    (register-requirements 'operation '(payment)
                           :bindings '(((:law effect) (:property verifies-effect))
                                       ((:law effect :execution-model :sequential
                                         :observation :balances)
                                        (:property verifies-effect)))
                           :policy '(:policy-version 1 :requirements
                                     ((:kind :min-checked-trials :count 2))))
    (let* ((before (requirements-data 'operation))
           (checked (check-requirements 'operation :seeds '(42)))
           (evidence (getf checked :evidence))
           (assessed (assess-requirements 'operation :evidence evidence)))
      (ok (eq :satisfied (getf assessed :verdict)))
      (ok (= 2 (length evidence)))
      (deflaw effect "The effect holds." (:revision 1) (:helpers effect-holds-p))
      (deflaw-set request-laws (:laws effect))
      (deflaw-set payment
        (:law-set request-laws)
        (:law effect :execution-model :sequential :observation :balances))
      (defrequirements operation
        (:include payment)
        (:bind effect (:property verifies-effect))
        (:bind (:law effect :observation :balances :execution-model :sequential)
               (:property verifies-effect))
        (:policy (:policy-version 1 :requirements ((:kind :min-checked-trials :count 2)))))
      (ok (equal before (requirements-data 'operation)))
      (ok (equal assessed (assess-requirements 'operation :evidence evidence))))))

(deftest declarative-law-requirements-preserve-forward-references-and-replacement
  (let ((*registry* (make-hash-table-registry)))
    (defrequirements operation (:include payment) (:bind effect (:property verifies-effect)))
    (ok (eq :unknown-law-set
            (getf (first (getf (requirements-data 'operation) :diagnostics)) :kind)))
    (deflaw-set payment (:laws effect))
    (ok (eq :unknown-law (row-status (assess-requirements 'operation))))
    (deflaw effect (:revision 1))
    (let ((before (requirements-data 'operation))
          (description (with-output-to-string (stream)
                         (describe-requirements 'operation :stream stream))))
      (ok (eq :missing-specification (row-status (assess-requirements 'operation))))
      (ok (search "MISSING: the bound definition is not registered" description))
      (ok (signals (defrequirements operation
                     (:include payment)
                     (:bind effect (:property verifies-effect))
                     (:bind (:law effect) (:property unrelated)))
                   'invalid-argument))
      (ok (equal before (requirements-data 'operation))))
    (defrequirements operation (:include payment))
    (ok (eq :unmapped (getf (row (requirements-data 'operation)) :binding-status)))
    (deflaw-set payment)
    (ok (eq :empty (getf (assess-requirements 'operation) :verdict)))))

(deftest malformed-law-declaration-clauses-are-refused
  (dolist (form '((deflaw effect)
                  (deflaw effect (:revision 1) (:revision 2))
                  (deflaw effect (:revision 1) (:revision . 2))
                  (deflaw-set payment (:laws))
                  (deflaw-set payment (:include request-laws))
                  (defrequirements operation (:include))
                  (defrequirements operation (:bind effect))
                  (defrequirements operation (:policy nil) (:policy nil))
                  (defrequirements operation (:requires effect))))
    (ok (signals (macroexpand-1 form) 'invalid-argument))))

(deftest malformed-law-declarations-report-the-syntax-error
  (let ((report (handler-case (progn (macroexpand-1 '(deflaw effect)) nil)
                  (invalid-argument (condition) (princ-to-string condition)))))
    (ok (search "expected a :REVISION clause" report))
    (ok (not (search "not of type" report)))))

(deftest invalid-law-values-report-the-registration-error
  (let ((*registry* (make-hash-table-registry)))
    (let ((report (handler-case (progn (deflaw effect (:revision 0)) nil)
                    (invalid-argument (condition) (princ-to-string condition)))))
      (ok (search "expected a positive integer" report))
      (ok (not (search "not of type" report))))))

(deftest resolves-namespaces-diamonds-and-scopes
  (flet ((build (reverse-p)
           (let ((*registry* (make-hash-table-registry)))
             (register-law 'effect :revision 1)
             (register-law 'cl-user::effect :revision 1)
             (when reverse-p (register-law-set 'top '((:law-set right) (:law-set left))))
             (register-law-set 'left '((:law-set bottom) (:law effect :parameters 1)))
             (register-law-set 'right '((:law-set bottom) (:law effect :parameters 1)))
             (register-law-set 'bottom
                               (if reverse-p
                                   '((:law cl-user::effect) (:law effect :parameters 2))
                                   '((:law effect :parameters 2) (:law cl-user::effect))))
             (unless reverse-p (register-law-set 'top '((:law-set left) (:law-set right))))
             (register-requirements 'operation '(top))
             (ok (equal '(operation) (list-requirement-targets :law-set 'bottom)))
             (ok (equal '(operation) (list-requirement-targets :law 'cl-user::effect)))
             (requirements-data 'operation))))
    (let* ((report (build nil)) (obligations (getf report :obligations)))
      (ok (equal report (build t)))
      (ok (= 3 (length obligations)))
      (ok (null (getf report :diagnostics)))
      (ok (find '(left right) obligations :key (lambda (item) (getf item :from-sets))
                :test #'equal))
      (ok (equal report (with-standard-io-syntax (read-from-string (prin1-to-string report))))))))

(deftest diagnoses-reference-errors-and-an-empty-set
  (let ((*registry* (make-hash-table-registry)))
    (register-law-set 'one '((:law-set two) (:law-set absent) (:law absent)))
    (register-law-set 'two '((:law-set one)))
    (register-law-set 'empty nil)
    (register-requirements 'operation '(one))
    (register-requirements 'empty-operation '(empty))
    (let ((diagnostics (getf (requirements-data 'operation) :diagnostics)))
      (dolist (kind '(:cycle :unknown-law-set :unknown-law))
        (ok (find kind diagnostics :key (lambda (item) (getf item :kind)))))
      (ok (eq :unsatisfied (getf (assess-requirements 'operation) :verdict))))
    (ok (eq :empty (getf (check-requirements 'empty-operation) :verdict)))
    (ok (eq :not-required (getf (assess-requirements 'unregistered) :verdict)))
    (clear-registry)
    (ok (null (list-requirement-targets)))))

(deftest declaration-snapshots-and-collision-rollback
  (let ((*registry* (make-hash-table-registry)))
    (declare-operation)
    (let ((before (requirements-data 'operation))
          (key (declared-obligation)))
      (ok (signals (register-requirements 'operation '(payment)
                                          :bindings (list (list key '(:property verifies-effect))
                                                          (list key '(:property unrelated))))
                   'invalid-argument))
      (ok (equal before (requirements-data 'operation)))
      (let* ((params (list (copy-seq "balance")))
             (member (list :law 'effect :parameters params))
             (saved (register-law-set 'payment (list member))))
        (setf (char (first params) 0) #\X
              (char (first (getf (cddr (first (getf saved :members))) :parameters)) 0) #\Y)
        (ok (equal '("balance") (getf (cddr (getf (row (requirements-data 'operation)) :key))
                                     :parameters)))))))

(deftest requires-an-explicit-exact-binding
  (let ((*registry* (make-hash-table-registry)))
    (register-input)
    (register-passing-property)
    (declare-operation :binding nil)
    (ok (eq :unmapped (getf (row (requirements-data 'operation)) :binding-status)))
    (ok (eq :missing-specification (row-status (assess-requirements 'operation))))
    (declare-operation :binding '(:property absent))
    (ok (eq :missing (getf (row (requirements-data 'operation)) :binding-status)))
    (defproperty unrelated ((value input))
      (:about different-operation)
      (integerp value))
    (declare-operation :binding '(:property unrelated))
    (ok (eq :target-mismatch (row-status (assess-requirements 'operation))))
    (dolist (attribute '(:parameters :condition :domain :observation :execution-model))
      (let ((wrong (copy-list (declared-obligation))))
        (setf (getf (cddr wrong) attribute)
              (if (eq attribute :execution-model) :concurrent :other))
        (register-requirements 'operation '(payment)
                               :bindings (list (list wrong '(:property verifies-effect))))
        (let ((report (requirements-data 'operation)))
          (ok (eq :unmapped (getf (row report) :binding-status)))
          (ok (find :unmatched-binding (getf report :diagnostics)
                    :key (lambda (item) (getf item :kind)))))))
    (declare-operation :binding '(:not-applicable "No side effect on this endpoint."))
    (ok (eq :not-applicable (row-status (assess-requirements 'operation))))))

(deftest checks-policy-and-keeps-current-counterexamples
  (let ((*registry* (make-hash-table-registry)))
    (register-input)
    (register-passing-property)
    (declare-operation)
    (ok (eq :unverified (row-status (assess-requirements 'operation))))
    (let* ((run (check-requirements 'operation :seeds '(42)))
           (evidence (getf run :evidence))
           (assessment (report-with evidence))
           (judgement (first (getf (row assessment) :evidence))))
      (ok (eq :passed (getf (getf run :suite) :status)))
      (ok (eq :satisfied (getf assessment :verdict)))
      (ok (eq :declarations-match (getf judgement :freshness)))
      (ok (member :helper-implementations (getf judgement :untracked)))
      (ok (eq :unknown (getf judgement :runtime-freshness)))
      (declare-operation :policy '(:policy-version 1 :requirements
                                   ((:kind :min-checked-trials :count 3))))
      (ok (eq :insufficient-evidence (row-status (report-with evidence))))
      (register-failing-property)
      (ok (eq :stale-evidence (row-status (report-with evidence))))
      (let* ((failed (check-requirements 'operation :seeds '(42 43)))
             (all (append evidence (getf failed :evidence))))
        (ok (eq :violation (row-status (report-with all))))))))

(deftest stale-law-set-parameter-and-generator-evidence
  (let ((*registry* (make-hash-table-registry)))
    (register-input)
    (register-passing-property)
    (declare-operation)
    (let ((saved (getf (check-requirements 'operation :seeds '(42)) :evidence)))
      (register-law 'effect :revision 2)
      (ok (eq :stale-evidence (row-status (report-with saved))))
      (declare-operation)
      (register-law-set 'more nil)
      (register-law-set 'payment (list (declared-obligation) '(:law-set more)))
      (ok (eq :stale-evidence (row-status (report-with saved))))
      (declare-operation :obligation '(:law effect :parameters :new))
      (let ((report (report-with saved)))
        (ok (eq :unverified (row-status report)))
        (ok (eq :stale (getf (first (getf report :unused-evidence)) :freshness))))
      (declare-operation)
      (defgenerator inputs () 43)
      (ok (eq :stale-evidence (row-status (report-with saved)))))))

(deftest opaque-definition-and-typed-function-spec
  (let ((*registry* (make-hash-table-registry)))
    (register-property (make-instance 'property :name 'verifies-effect
                                     :targets '(operation) :trials '(:normal 2)
                                     :function (lambda () t)))
    (declare-operation)
    (let ((checked (check-requirements 'operation :seeds '(42))))
      (ok (eq :evidence-unknown (row-status checked))))
    (defspec-function operation
      (:args (value (member 42)))
      (:returns integer))
    (declare-operation :binding '(:function-spec operation))
    (ok (eq :satisfied (row-status (check-requirements 'operation :seeds '(42) :trials 2))))
    (ok (getf (schema-info) :requirement-protocol))))

(defun resolution-for-order (order)
  (let ((*registry* (make-hash-table-registry)))
    (register-law 'effect :revision 1)
    (register-law-set 'left '((:law effect :parameters :shared) (:law effect :parameters :left)))
    (register-law-set 'right '((:law effect :parameters :shared) (:law effect :parameters :right)))
    (register-law-set 'top (mapcar (lambda (name) (list :law-set name)) order))
    (register-requirements 'operation '(top))
    (requirements-data 'operation)))

(deftest resolution-self-property
  (let ((*registry* (make-hash-table-registry)))
    (defproperty set-resolution-keeps-distinct-obligations
        ((order (list-of (member left right) :min-length 2 :max-length 6)))
      (:trials (:normal 40))
      (let ((forward (resolution-for-order order))
             (backward (resolution-for-order (reverse order)))
             (distinct (length (remove-duplicates order))))
        (and (equal forward backward)
             (equal forward (resolution-for-order order))
             (= (1+ distinct) (length (getf forward :obligations))))))
    (ok (eq :passed
            (cl-spec:property-result-status
             (cl-spec:run-property 'set-resolution-keeps-distinct-obligations :seed 314))))))

(deftest payment-obligations-check-through-existing-properties
  (let ((*registry* (make-hash-table-registry)))
    (cl-spec/examples/payment-requirements:register-payment-requirements! *registry*)
    (let ((target 'cl-spec/examples/payment-laws:execute-payment))
      (ok (every (lambda (row) (eq :missing-specification (getf row :status)))
                 (getf (assess-requirements target) :obligations)))
      (cl-spec/examples/payment-laws:register-example! *registry*)
      (ok (= 4 (length (list-requirement-targets))))
      (dolist (operation (list-requirement-targets))
        (let ((report (check-requirements operation :seeds '(42))))
          (ok (eq :satisfied (getf report :verdict)))
          (ok (= 6 (length (getf report :evidence)))))))))

(deftest requirement-callbacks-see-the-same-registry-as-direct-suite-callbacks
  (let ((*registry* (make-hash-table-registry))
        (owner (make-hash-table-registry)))
    (defspec allowed (member 2))
    (let ((*registry* owner))
      (defspec allowed (member 1))
      (defproperty verifies-effect ((value input))
        (:about operation)
        (:trials (:normal 1))
        (:shrink nil)
        (cl-spec:validp 'allowed value))
      (declare-operation))
    (dolist (accept-p '(nil t))
      ;; INPUT exists only in OWNER. ALLOWED in the callback belongs to the caller.
      (let ((*registry* owner))
        (if accept-p (defspec input (member 2)) (defspec input (member 1))))
      (let ((suite (cl-spec:check-contracts :names '(verifies-effect)
                                             :registry owner :seeds '(7)))
            (report (check-requirements 'operation :registry owner :seeds '(7))))
        (ok (eq (if accept-p :passed :failed) (getf suite :status)))
        (ok (eq (getf suite :status) (getf (getf report :suite) :status)))
        (ok (eq (if accept-p :satisfied :violation) (row-status report)))
        (ok (eq (if accept-p :satisfied :unsatisfied) (getf report :verdict)))))))

(defun bouncing-operation ()
  (defspec bounce-output integer)
  42)

(defun restore-bounce-output ()
  (defspec bounce-output (member 1))
  t)

(deftest transient-registry-replacement-cannot-confirm-freshness
  (let ((registry (make-hash-table-registry)))
    (let ((*registry* registry))
      (defspec bounce-output (member 1))
      (defspec-function bouncing-operation
        (:args)
        (:returns bounce-output)
        (:post (restore-bounce-output)))
      (register-law 'output-law :revision 1)
      (register-law-set 'output-laws '((:law output-law)))
      (register-requirements 'bouncing-operation '(output-laws)
                             :bindings '(((:law output-law)
                                          (:function-spec bouncing-operation)))))
    ;; Both mutation callbacks intentionally write to the registry under observation.
    (let* ((*registry* registry)
           (report (check-requirements 'bouncing-operation :seeds '(42) :trials 1
                                       :registry registry))
           (judgement (first (getf (row report) :evidence))))
      (ok (eq :passed (getf judgement :execution-status)))
      (ok (eq :unknown (getf judgement :freshness)))
      (ok (eq :changed (getf (getf judgement :saved) :registry-observation)))
      (ok (eq :evidence-unknown (row-status report))))))

(deftest a-suite-result-for-another-name-cannot-supply-a-violation
  (let ((*registry* (make-hash-table-registry)))
    (register-input)
    (register-failing-property)
    (cl-spec:registry-register-property *registry* 'alias
                                        (cl-spec:find-property 'verifies-effect)
                                        :targets '(operation))
    (declare-operation :binding '(:property alias))
    (let* ((report (check-requirements 'operation :seeds '(42)))
           (judgement (first (getf (row report) :evidence))))
      (ok (eq :unsupported-result (getf judgement :execution-status)))
      (ok (eq :execution-error (row-status report)))
      (ok (null (getf judgement :assessment)))
      (ok (null (getf (getf judgement :saved) :violation-p))))))

(defvar *policy-draws* nil)

(deftest a-sufficient-run-and-an-insufficient-run-have-separate-verdicts
  (let ((*registry* (make-hash-table-registry))
        (*policy-draws* (list 42 42 42 43)))
    (defgenerator policy-draw () (pop *policy-draws*))
    (defspec policy-input (member 42 43) (:generator policy-draw))
    (defspec-function operation
      (:args (value policy-input))
      (:pre (= value 42))
      (:returns integer))
    (declare-operation :binding '(:function-spec operation)
                       :policy '(:policy-version 1 :requirements
                                 ((:kind :min-checked-trials :count 2))))
    (let* ((report (check-requirements 'operation :seeds '(7 0) :trials 2))
           (judgements (getf (row report) :evidence)))
      (ok (eq :satisfied (getf report :verdict)))
      (ok (eq :failed (getf (getf report :suite) :status)))
      (ok (equal '(:satisfied :insufficient-evidence)
                 (mapcar (lambda (entry) (getf entry :verdict)) judgements))))))

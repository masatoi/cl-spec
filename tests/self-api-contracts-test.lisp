;;;; tests/self-api-contracts-test.lisp
;;;;
;;;; Direct checks around the self-specification bundle: that registration,
;;;; discovery and execution agree, that the named cases really run the inputs
;;;; they claim, and that the projection specs refuse a record with a required
;;;; field removed or changed.  These are concrete expectations and boundary
;;;; inputs; specs.lisp holds the general laws.

(defpackage #:cl-spec/tests/self-api-contracts-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok #:testing)
  (:import-from #:cl-spec/specs
                #:contract-names
                #:evidence-policy
                #:property-names
                #:register-specifications)
  (:import-from #:cl-spec/main
                #:*registry*
                #:assess-evidence
                #:check-fixture
                #:check-function
                #:deserialize-counterexample-artifact
                #:fixture-check-data
                #:hash-table-registry
                #:make-counterexample-artifact
                #:recheck-counterexample
                #:serialize-counterexample-artifact
                #:defproperty
                #:find-function-spec
                #:find-property
                #:find-spec
                #:function-check-result-case-report
                #:function-spec-argument-schema
                #:function-spec-data
                #:function-spec-return-spec
                #:list-function-specs
                #:list-properties
                #:make-hash-table-registry
                #:normalize-spec-form
                #:properties-for
                #:properties-with-tag
                #:property-result-rejected
                #:property-result-status
                #:property-result-trials
                #:property-targets
                #:registry-register-property
                #:result-data
                #:run-property
                #:spec-violation
                #:validate
                #:validp)
  (:import-from #:cl-spec/self-generation-fixtures
                #:structured-generation-forms #:structured-counterexample-contracts
                #:retained-counterexample-valid-p #:generation-exhaustion-observations)
  (:import-from #:cl-spec/self-spec-fixtures
                #:*registry-constructor*
                #:*scripted-registration-scenarios*
                #:*scripted-state-inputs*
                #:*scripted-validate-inputs*
                #:*self-state-balance*
                #:*self-state-calls*
                #:*self-state-scenario*
                #:function-projection-fixtures
                #:registration-scenario
                #:registration-scenario-state-p
                #:self-registration-name
                #:state-projection-fixtures)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/self-api-contracts-test)

(deftest registry-self-contracts-accept-the-public-default
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (flet ((verdict (name arguments)
             (handler-case (cl-spec:call-check-result-status (cl-spec:check-call name arguments))
               (cl-spec:invalid-call-arguments () :invalid-arguments))))
      (let* ((name 'cl-spec/specs::registry-object)
             (spec (find-spec name))
             (other (make-hash-table-registry)))
        (ok (eq spec (find-spec name nil)))
        (dolist (arguments (list (list name) (list name nil) (list name other)))
          (ok (eq :passed (verdict 'cl-spec:find-spec arguments))))
        (dolist (arguments (list (list spec) (list spec :registry nil) (list spec :registry other)))
          (ok (eq :passed (verdict 'cl-spec:definition-digest arguments))))))))

(deftest generated-self-checks-preserve-the-callers-registry
  (let* ((*registry* (make-hash-table-registry))
         (name 'cl-spec/specs::self-failing-target)
         (sentinel (make-instance 'cl-spec:property :name name :arguments nil
                                  :function (constantly t) :targets '(caller-target)
                                  :tags '(:caller))))
    (register-specifications)
    (cl-spec:register-property sentinel)
    (let ((contracts (list-function-specs))
          (properties (list-properties)))
      (dolist (api '(cl-spec:function-spec-data cl-spec:property-data
                     cl-spec:make-counterexample-artifact cl-spec:recheck-counterexample))
        (testing (symbol-name api)
          (let ((result (check-function api :trials 5 :seed 42)))
            (ok (eq :passed (property-result-status result))))
          (ok (equal contracts (list-function-specs)))
          (ok (equal properties (list-properties)))
          (ok (eq sentinel (find-property name)))
          (ok (equal (list name) (properties-for 'caller-target)))
          (ok (equal (list name) (properties-with-tag :caller))))))))

(deftest stateless-rechecks-use-the-selected-registry
  (let* ((*registry* (make-hash-table-registry))
         (owner (make-hash-table-registry))
         (artifact (let ((*registry* owner))
                     (defproperty failing-in-owner ((x integer)) (not (integerp x)))
                     (make-counterexample-artifact (run-property 'failing-in-owner :seed 42)))))
    (register-specifications)
    (dolist (entry (list (list (list :registry owner) :same-failure)
                         (list (list :registry *registry*) :definition-missing)
                         (list '(:registry nil) :definition-missing)
                         (list nil :definition-missing)))
      (destructuring-bind (options expected) entry
        (let* ((arguments (list* artifact :state-policy :stateless options))
               (check (cl-spec:check-call 'cl-spec:recheck-counterexample arguments))
               (observation (cl-spec:call-check-result-observation check)))
          (ok (eq :passed (cl-spec:call-check-result-status check)))
          (ok (eq expected (getf (cl-spec:trial-observation-value observation) :status))))))))

(defun map-form-kind (form)
  "Return :ALIST or :HASH-TABLE for a map specification FORM, otherwise NIL.
The head symbols are compared by name: the corpus lives in another package."
  (and (consp form)
       (symbolp (first form))
       (cdr (assoc (symbol-name (first form))
                   '(("ALIST-OF" . :alist) ("HASH-TABLE-OF" . :hash-table))
                   :test #'string=))))

(defun map-form-p (form)
  "True when FORM is an ALIST-OF or HASH-TABLE-OF map specification form."
  (and (map-form-kind form) t))

(defun map-form-test (form)
  "Return the :TEST option of the map FORM, EQL when it is absent."
  (getf (cdddr form) :test 'eql))

(defun saturated-map-form-p (form)
  "True for a map FORM that fixes a count of two over a MEMBER key domain."
  (and (map-form-p form)
       (eql 2 (getf (cdddr form) :min-count))
       (eql 2 (getf (cdddr form) :max-count))
       (consp (second form))
       (eq 'member (first (second form)))))

(defun empty-map-form-p (form)
  "True for a map FORM that can only be empty: :MAX-COUNT 0 or no possible key."
  (and (map-form-p form)
       (or (eql 0 (getf (cdddr form) :max-count))
           (equal '(member) (second form)))))

(deftest structured-generation-has-independent-map-oracles
  ;; The saturated fixtures deliberately saturate a two-key domain under
  ;; each comparison. Check with CL operations, independently of VALIDP.
  (let ((forms (remove-if-not #'saturated-map-form-p (structured-generation-forms))))
    (ok (= 8 (length forms)))
    (ok (equal (sort (mapcar (lambda (form) (list (map-form-kind form) (map-form-test form)))
                             forms)
                     #'string< :key #'prin1-to-string)
               (sort (loop for kind in '(:alist :hash-table)
                           append (loop for test in '(eq eql equal equalp)
                                        collect (list kind test)))
                     #'string< :key #'prin1-to-string)))
    (loop for form in forms
          for test = (map-form-test form)
          for samples = (cl-spec:sample (normalize-spec-form form) :count 10 :seed 42)
          do (ok (= 10 (length samples)))
             (dolist (value samples)
               (let ((keys (if (hash-table-p value)
                               (loop for key being the hash-keys of value collect key)
                               (mapcar #'car value)))
                     (values (if (hash-table-p value)
                                 (loop for item being the hash-values of value collect item)
                                 (mapcar #'cdr value))))
                 (ok (= 2 (length keys)))
                 (ok (= 2 (length (remove-duplicates keys :test test))))
                 (when (eq test 'eql)
                   (ok (= 1 (length (remove-duplicates keys :test #'equalp)))))
                 (ok (every (lambda (item) (and (integerp item) (<= 10 item 30))) values)))
               (when (hash-table-p value)
                 (ok (eq test (hash-table-test value))))))))

(deftest structured-retention-exercises-real-shrinks-and-empty-domains
  (let ((empty-seen 0)
        (nonempty-seen 0))
    (loop for contract in (structured-counterexample-contracts)
          for form in (structured-generation-forms :recheck-p t)
          for emptyp = (empty-map-form-p form)
          for result = (check-function contract :trials 1 :seed 1)
          do (testing (format nil "~S" form)
               (ok (retained-counterexample-valid-p
                    contract result :require-reduction (not emptyp)))
               (if emptyp
                   (progn
                     (incf empty-seen)
                     (ok (eq :none (cl-spec:property-result-shrunk-outcome result)))
                     (ok (null (cl-spec:property-result-shrunk-evidence result))))
                   (progn
                     (incf nonempty-seen)
                     ;; Merely falling back to the original must not make this
                     ;; acceptance check pass: these seed-1 fixtures do shrink.
                     (ok (eq :used (cl-spec:property-result-shrunk-outcome result)))
                     (ok (cl-spec:property-result-shrunk-evidence result))))))
    (ok (plusp empty-seen))
    (ok (plusp nonempty-seen))))

(deftest retained-evidence-law-refuses-invalid-or-different-failures
  (let* ((contract (first (structured-counterexample-contracts)))
         (result (check-function contract :trials 1 :seed 42))
         (original (cl-spec:property-result-failure-evidence result))
         (signature (cl-spec:trial-observation-signature original)))
    (flet ((saved (shrunk &key (failure original) (outcome :used))
             (make-instance 'cl-spec:property-result :status :failed :trials 1
                            :failure-evidence failure :shrunk-evidence shrunk
                            :shrunk-outcome outcome))
           (observation (arguments identity &optional (status :failed))
             (cl-spec:make-trial-observation :arguments arguments :signature identity
                                             :status status :reason :return-spec)))
      (ok (not (retained-counterexample-valid-p contract (saved nil))))
      (ok (not (retained-counterexample-valid-p
                contract (saved original) :require-reduction t)))
      (ok (not (retained-counterexample-valid-p
                contract
                (saved (observation
                        (copy-tree (cl-spec:trial-observation-arguments original)) signature))
                :require-reduction t)))
      (ok (not (retained-counterexample-valid-p
                contract (saved nil :failure nil :outcome :none))))
      (dolist (arguments '((nil) (((:a . 10))) (((:a . 10) (:a . 11)))
                           (((:a . 9) (:b . 10)))))
        (ok (not (retained-counterexample-valid-p
                  contract (saved (observation arguments signature))))))
      (ok (not (retained-counterexample-valid-p
                contract (saved (observation '(((:a . 10) (:b . 11))) '(:property-false))))))
      (ok (not (retained-counterexample-valid-p
                contract (saved (observation '(((:a . 10) (:b . 11))) signature :passed))))))
      ;; Even matching saved signatures are insufficient if CHECK-CALL now
      ;; passes: recheck the target, not just the evidence record.
      (let ((passing (make-instance 'cl-spec:function-spec
                                    :name (cl-spec:function-spec-name contract)
                                    :argument-specs (cl-spec:function-spec-argument-specs contract)
                                    :return-spec t)))
        (ok (not (retained-counterexample-valid-p passing result))))))

(deftest a-copied-table-is-not-evidence-of-reduction
  (let* ((contract
           (loop for contract in (structured-counterexample-contracts)
                 for form in (structured-generation-forms :recheck-p t)
                 when (and (saturated-map-form-p form)
                           (eq :hash-table (map-form-kind form))
                           (eq 'eq (map-form-test form)))
                   return contract))
         (result (progn (ok contract)
                        (check-function contract :trials 1 :seed 1)))
         (original (cl-spec:property-result-failure-evidence result))
         (table (first (cl-spec:trial-observation-arguments original)))
         (copy (make-hash-table :test (hash-table-test table))))
    (maphash (lambda (key value) (setf (gethash key copy) value)) table)
    (let* ((candidate
             (cl-spec:make-trial-observation
              :arguments (list copy) :status :failed :reason :return-spec
              :signature (cl-spec:trial-observation-signature original)))
           (saved (make-instance 'cl-spec:property-result
                                 :status :failed :trials 1 :failure-evidence original
                                 :shrunk-evidence candidate :shrunk-outcome :used)))
      (ok (not (eq table copy)))
      (ok (retained-counterexample-valid-p contract saved))
      (ok (not (retained-counterexample-valid-p contract saved :require-reduction t))))))

(deftest identity-sensitive-string-members-are-not-recheck-domains
  (let* ((form (find-if (lambda (form)
                          (and (eq :alist (map-form-kind form))
                               (eq 'equal (map-form-test form))
                               (consp (second form))
                               (eq 'member (first (second form)))
                               (every #'stringp (rest (second form)))))
                        (structured-generation-forms)))
         (contract (make-instance 'cl-spec:function-spec
                                 :name 'identity :argument-specs (list (list 'value form))
                                 :return-spec '(member :impossible-return)))
         (result (progn (ok form)
                        (check-function contract :trials 1 :seed 42))))
    ;; MEMBER uses EQL even when the map uses EQUAL. Copying a string while
    ;; saving cons/array evidence loses membership identity. Do not call this
    ;; a successful recheck or change MEMBER semantics to make it pass.
    (ok (not (retained-counterexample-valid-p contract result)))
    (ok (not (validp (function-spec-argument-schema contract)
                     (cl-spec:trial-observation-arguments
                      (cl-spec:property-result-failure-evidence result)))))))

(deftest generation-budget-boundaries-keep-paths-and-registry-isolation
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let ((before (list-properties))
          (generators (cl-spec:list-generators)))
      (dolist (budget '(0 1 5))
        (let ((reports (generation-exhaustion-observations budget))
              (paths '((:value :and 0) (:value :and 0) (:value :map-key) (:value :map-key))))
          (ok (= (length paths) (length reports)))
          (loop for report in reports
                for path in paths
                do (ok (eq :budget-exhausted (getf report :termination)))
                   (ok (eq :generation (getf report :exhaustion-phase)))
                   (ok (equal path (getf report :exhausted-at)))
                   (ok (= budget (getf report :attempts)))
                   (ok (= budget (getf report :rejections)))
                   (ok (zerop (getf report :generated-values))))))
      (ok (equal before (list-properties)))
      (ok (equal generators (cl-spec:list-generators))))))

(deftest self-specification-lists-are-internally-consistent
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let ((contracts (contract-names))
          (properties (property-names)))
      (testing "the declared lists are non-empty and carry no duplicate name"
        (ok (plusp (length contracts)))
        (ok (plusp (length properties)))
        (ok (= (length contracts) (length (remove-duplicates contracts))))
        (ok (= (length properties) (length (remove-duplicates properties)))))
      (testing "every declared contract is registered and projects its own name"
        (dolist (name contracts)
          (ok (find-function-spec name))
          (ok (eq name (getf (function-spec-data name) :name)))))
      (testing "every declared property is registered and reachable from each :about"
        (dolist (name properties)
          (let ((property (find-property name)))
            (ok property)
            (dolist (target (property-targets property))
              (ok (member name (properties-for target)))))))
      (testing "the execution set is exactly the declared set"
        (ok (null (set-exclusive-or contracts (list-function-specs))))
        (ok (null (set-exclusive-or properties (list-properties)))))
      (testing "a target nothing is registered about is not reported as covered"
        (ok (null (properties-for 'self-target-nothing-registers-about))))
      (testing "re-running the bundle adds no name and duplicates no index entry"
        (register-specifications)
        (ok (null (set-exclusive-or (contract-names) (list-function-specs))))
        (ok (null (set-exclusive-or (property-names) (list-properties))))
        (dolist (name (property-names))
          (dolist (target (property-targets (find-property name)))
            (let ((found (properties-for target)))
              (ok (= (length found) (length (remove-duplicates found)))))))))))

(deftest introspection-runs-no-guard-capture-or-target
  (let* ((fixtures (state-projection-fixtures))
         (registry (getf fixtures :registry))
         (*self-state-balance* 10)
         (*self-state-calls* 0)
         (*self-state-scenario* :correct)
         (*scripted-state-inputs* nil))
    (function-spec-data (getf fixtures :observed) :registry registry)
    (function-spec-data (getf fixtures :capture) :registry registry)
    (function-spec-data (getf fixtures :uncalled) :registry registry)
    (ok (zerop *self-state-calls*))
    (ok (= 10 *self-state-balance*))))

(deftest small-domain-oracle-is-independent-of-the-checker
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    ;; The expected verdicts are hand-written from INTEGERP, STRINGP, EQL and
    ;; MEMBER, so the check does not assume VALIDP is the authority.
    (dolist (entry (list (list 'integer 0 t)
                         (list 'integer "x" nil)
                         (list 'string "ok" t)
                         (list 'string 3 nil)
                         (list 'null nil t)
                         (list 'null t nil)
                         (list '(member 1 2 3) 2 t)
                         (list '(member 1 2 3) 4 nil)
                         (list '(or integer string) "text" t)
                         (list '(or integer string) :keyword nil)))
      (destructuring-bind (form value admittedp) entry
        (let ((spec (normalize-spec-form form)))
          (testing (format nil "~S admits ~S is ~S" form value admittedp)
            (ok (eq admittedp (and (validp spec value) t)))
            (if admittedp
                (ok (eq value (validate spec value)))
                (ok (handler-case (progn (validate spec value) nil)
                      (spec-violation () t))))))))))

(deftest validation-contracts-recognize-the-reference-depth-limit
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (cl-spec:register-spec 'chain (normalize-spec-form '(or null (tuple integer chain))))
    (dolist (cl-spec:*reference-depth-limit* '(0 8))
      (let ((at-limit nil))
        (dotimes (i cl-spec:*reference-depth-limit*)
          (setf at-limit (list i at-limit)))
        (dolist (designator (list 'chain (find-spec 'chain)))
          (dolist (name '(validate validp cl-spec:explain-data))
            (flet ((observe (value)
                     (let ((call (cl-spec:check-call name (list designator value))))
                       (ok (eq :passed (cl-spec:call-check-result-status call)))
                       (cl-spec:call-check-result-observation call))))
              (testing (format nil "~S with ~D references" name cl-spec:*reference-depth-limit*)
                (let ((outcome (cl-spec:trial-observation-outcome (observe at-limit))))
                  (ok (eq :returned (getf outcome :kind))))
                (let* ((observation (observe (list 0 at-limit)))
                       (outcome (cl-spec:trial-observation-outcome observation)))
                  (ok (eq :depth-exceeded (cl-spec:trial-observation-case observation)))
                  (ok (and (consp outcome) (eq :signaled (getf outcome :kind))
                           (eq 'cl-spec:validation-depth-exceeded
                               (getf outcome :condition-type)))))))))))))

(deftest validation-contracts-report-conditions-from-transitive-references
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (cl-spec:defspec loop-ref (and integer loop-ref))
    (cl-spec:defspec forward-ref (and integer missing-ref))
    (dolist (row '((loop-ref :invalid-spec-form cl-spec:invalid-spec-form)
                   (forward-ref :unknown-spec cl-spec:unknown-spec)))
      (destructuring-bind (spec-name expected-case expected-type) row
        (dolist (designator (list spec-name (find-spec spec-name)))
          (dolist (name '(validate validp cl-spec:explain-data))
            (let* ((call (cl-spec:check-call name (list designator 1)))
                   (observation (cl-spec:call-check-result-observation call))
                   (outcome (cl-spec:trial-observation-outcome observation)))
              (ok (eq :passed (cl-spec:call-check-result-status call)))
              (ok (eq expected-case (cl-spec:trial-observation-case observation)))
              (ok (and (consp outcome) (eq :signaled (getf outcome :kind))
                       (eq expected-type (getf outcome :condition-type)))))
            (let* ((call (cl-spec:check-call name (list designator "not an integer")))
                   (observation (cl-spec:call-check-result-observation call)))
              (ok (eq :passed (cl-spec:call-check-result-status call)))
              (ok (eq (if (eq name 'validate) :refused :checked)
                      (cl-spec:trial-observation-case observation))))))))))

(deftest validation-contracts-cover-their-declared-cases
  (let ((*registry* (make-hash-table-registry))
        (cl-spec:*reference-depth-limit* 4))
    (register-specifications)
    (cl-spec:register-spec 'chain (normalize-spec-form '(nullable (tuple integer chain))))
    (cl-spec:defspec loop-ref (and integer loop-ref))
    (cl-spec:defspec forward-ref missing-ref)
    (ok (member 'cl-spec/specs::validate-cases-classify-admitted-and-refused
                (properties-for 'cl-spec:check-function-with-examples)))
    (dolist (name '(validate validp cl-spec:explain-data))
      (let* ((*scripted-validate-inputs*
               '((integer 0) (integer "refused") (chain (1 (2 (3 (4 (5 nil))))))
                 (loop-ref 1) (forward-ref 1)))
             (result (check-function name :trials 5 :seed 1))
             (report (function-check-result-case-report result)))
        (testing (symbol-name name)
          (ok (eq :passed (property-result-status result)))
          (ok (eq :satisfied (getf (assess-evidence result (evidence-policy 5)) :assessment)))
          (ok (equal (if (eq name 'validate)
                         '((:conforming 1) (:refused 1) (:depth-exceeded 1)
                           (:invalid-spec-form 1) (:unknown-spec 1))
                         '((:checked 2) (:depth-exceeded 1) (:invalid-spec-form 1)
                           (:unknown-spec 1)))
                     (loop for row in (getf report :cases)
                           collect (list (getf row :name) (getf row :passed)))))
          (ok (zerop (getf report :case-selection-errors))))))))

(deftest evidence-policy-flags-an-unreached-case
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (testing "the policy names every requirement the bundle's runs are held to"
      (ok (equal '(:policy-version 1
                   :requirements ((:kind :requested-trials-completed)
                                  (:kind :min-checked-trials :count 4)
                                  (:kind :all-declared-cases :min-checked 1)))
                 (evidence-policy 4))))
    ;; Only admitted pairs reach the target, so the policy reports every other case.
    (let ((*scripted-validate-inputs*
            '((integer 0) (string "ok") (integer 1) (null nil)
              (integer 2) (string "yes") (integer 3) (boolean t))))
      (let* ((result (check-function 'cl-spec:validate :trials 4 :seed 1))
             (assessment (assess-evidence result (evidence-policy 4))))
        (testing "a passing run that misses a declared case is insufficient evidence"
          (ok (eq :passed (property-result-status result)))
          (ok (eq :insufficient (getf assessment :assessment)))
          (ok (equal '(:refused :depth-exceeded :invalid-spec-form :unknown-spec)
                     (mapcar (lambda (gap) (getf gap :case)) (getf assessment :gaps)))))))))

(deftest summary-contract-accepts-each-fixture-verdict
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (cl-spec:defspec-function identity
      (:args (x integer))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) (declare (ignore context)) (list recipe))
                (:cleanup (context)
                  (declare (ignore context))
                  (when (= recipe -2) (error "cleanup failed"))))
      (:pre (/= x -1))
      (:returns (range integer 1 *)))
    (loop for recipe in '(1 0 -1 -2)
          for expected in '(:passed :failed :rejected :error)
          for result = (cl-spec:check-fixture 'identity recipe)
          do (ok (eq expected (getf (cl-spec:evidence-summary result) :execution-status)))
             (ok (eq :passed
                     (cl-spec:call-check-result-status
                      (cl-spec:check-call 'cl-spec:format-check-summary (list result))))))))

(defun bundle-call-status (name &rest arguments)
  "Check one concrete invocation against the optional self-specification bundle."
  (cl-spec:call-check-result-status (cl-spec:check-call name arguments)))

(deftest fixture-contracts-follow-the-saved-execution
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (cl-spec:defspec-function identity
      (:args (x integer))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe (member 0 1 2 3 8)))
                (:setup (context)
                  (declare (ignore context))
                  (when (= recipe 3) (error "setup failed"))
                  (list recipe))
                (:cleanup (context)
                  (declare (ignore context))
                  (when (= recipe 2) (error "cleanup failed"))))
      (:pre (/= x 1))
      (:returns (range integer 1 *)))
    (loop with contract = (find-function-spec 'identity)
          for (recipe status cleanup) in '((8 :passed :completed) (0 :failed :completed)
                                           (1 :rejected :completed) (2 :error :error)
                                           (3 :error :completed) (4 :error :not-started))
          for observation = (check-fixture contract recipe :coverage '(:mode :observe))
          for data = (fixture-check-data observation)
          do (ok (eql recipe (getf data :recipe)))
             (ok (eq status (getf data :status)))
             (ok (eq cleanup (getf (getf data :lifecycle) :cleanup)))
             (ok (eq :passed (bundle-call-status 'check-fixture contract recipe)))
             (let* ((policy '(:policy-version 1 :requirements
                              ((:kind :min-checked-trials :count 1))))
                    (assessment (assess-evidence observation policy)))
               (ok (eq (if (member status '(:passed :failed)) :satisfied :insufficient)
                       (getf assessment :assessment)))
               (ok (eq :passed (bundle-call-status 'assess-evidence observation policy))))
             (dolist (name '(fixture-check-data cl-spec:evidence-summary
                             cl-spec:coverage-data cl-spec:format-check-summary))
               (ok (eq :passed (bundle-call-status name observation)) (symbol-name name))))))

(deftest fixture-and-coverage-contracts-accept-programmatic-declarations
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let ((contract (make-instance 'cl-spec:function-spec :name 'identity
                                   :argument-specs '((value integer))
                                   :return-spec 'unresolved-return)))
      (ok (null (cl-spec:definition-digest contract)))
      (ok (eq :fixture-required
              (handler-case (check-fixture contract 8)
                (cl-spec/src/fixture:fixture-error (condition)
                  (cl-spec/src/fixture:fixture-error-reason condition)))))
      (ok (eq :passed (bundle-call-status 'check-fixture contract 8)))
      (ok (eq :passed (bundle-call-status 'cl-spec:coverage-schema contract))))
    (let ((contract (make-instance 'cl-spec:function-spec :name 'identity
                                   :argument-specs '((value unresolved-input))
                                   :return-spec 'integer)))
      (ok (eq :rejected (bundle-call-status 'cl-spec:coverage-schema contract))))))

(deftest fixture-contract-checks-binding-before-running-hooks
  (let ((*registry* (make-hash-table-registry))
        (name (gensym "PENDING-FIXTURE-TARGET-"))
        (setups 0)
        (cleanups 0))
    (register-specifications)
    (cl-spec:defspec-function identity
      (:args (value integer))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) (declare (ignore context)) (incf setups) (list recipe))
                (:cleanup (context) (declare (ignore context recipe)) (incf cleanups)))
      (:returns integer))
    (let* ((bound (find-function-spec 'identity))
           (unbound (make-instance 'cl-spec:function-spec :name name
                                   :argument-specs '((value integer)) :return-spec 'integer
                                   :fixture (cl-spec:function-spec-fixture bound)))
           (without-fixture (make-instance 'cl-spec:function-spec :name name
                                            :argument-specs '((value integer))
                                            :return-spec 'integer)))
      (ok (eq name (handler-case (check-fixture unbound 8)
                     (cl-spec:unbound-target (condition) (cell-error-name condition)))))
      (ok (eq :rejected (bundle-call-status 'check-fixture unbound 8)))
      (ok (eq :fixture-required
              (handler-case (check-fixture without-fixture 8)
                (cl-spec/src/fixture:fixture-error (condition)
                  (cl-spec/src/fixture:fixture-error-reason condition)))))
      (ok (eq :passed (bundle-call-status 'check-fixture without-fixture 8)))
      (ok (zerop setups))
      (ok (zerop cleanups))
      (ok (eq :passed (bundle-call-status 'check-fixture bound 8)))
      (ok (= 1 setups cleanups)))
    (let* ((run (check-function 'check-fixture :trials 50 :seed 42))
           (report (function-check-result-case-report run)))
      (ok (equal '(:with-fixture :without-fixture) (getf report :declared-cases)))
      (ok (eq :satisfied (getf (assess-evidence run (evidence-policy 50)) :assessment))))))

(deftest evidence-contract-assesses-positive-thresholds-and-refuses-malformed-policies
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let ((observation (check-fixture (cl-spec/self-spec-fixtures:fresh-fixture-contract) 8)))
      (dolist (threshold (list 1 2 3 (1+ most-positive-fixnum)))
        ;; Property lists can present either the policy or the requirement keys in any order.
        (let* ((policy (list :requirements (list (list :count threshold :kind :min-checked-trials))
                             :policy-version 1))
               (assessment (assess-evidence observation policy)))
          (ok (eq (if (= threshold 1) :satisfied :insufficient)
                  (getf assessment :assessment)))
          (ok (equal (unless (= threshold 1)
                       (list (list :kind :checked-trials-below-minimum :required threshold
                                   :observed 1 :source '(:trial-report :checked))))
                     (getf assessment :gaps)))
          (ok (eq :passed (bundle-call-status 'assess-evidence observation policy)))))
      (dolist (policy '(nil (:policy-version 1 :requirements nil)
                        (:policy-version 2 :requirements ((:kind :min-checked-trials :count 1)))
                        (:policy-version 1 :requirements ((:kind :min-checked-trials :count 0)))
                        (:policy-version 1 :requirements ((:kind :min-checked-trials :count -2)))
                        (:policy-version 1 :requirements ((:kind :min-checked-trials :count t)))))
        (ok (eq :invalid-policy
                (handler-case (assess-evidence observation policy)
                  (cl-spec:invalid-evidence-policy (condition)
                    (cl-spec:invalid-evidence-policy-reason condition)))))
        (ok (eq :passed (bundle-call-status 'assess-evidence observation policy)))))))

(deftest threshold-policy-domain-classifies-malformed-containers
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let* ((observation (check-fixture (cl-spec/self-spec-fixtures:fresh-fixture-contract) 8))
           (requirement '(:kind :min-checked-trials :count 3))
           (cycle (list requirement)))
      (setf (cdr cycle) cycle)
      (flet ((policy (requirements) (list :policy-version 1 :requirements requirements)))
        ;; TUPLE admits a one-element vector. COUNT also admits arbitrary data as
        ;; an invalid threshold, even when following that data would never terminate.
        (dolist (input (list (policy (vector requirement))
                             (policy (list (list :kind :min-checked-trials :count cycle)))))
          (ok (validp 'cl-spec/specs::evidence-policy-input input))
          (ok (eq :invalid-policy
                  (handler-case (assess-evidence observation input)
                    (cl-spec:invalid-evidence-policy (condition)
                      (cl-spec:invalid-evidence-policy-reason condition)))))
          (let ((check (cl-spec:check-call 'assess-evidence (list observation input))))
            (ok (eq :passed (cl-spec:call-check-result-status check)))
            (ok (eq :invalid (cl-spec:trial-observation-case
                              (cl-spec:call-check-result-observation check))))))
        ;; These containers fail the declared argument shape before case selection.
        (dolist (input (list (policy (cons requirement :dotted))
                             (policy cycle)
                             (policy (list '(:kind :min-checked-trials :count 1 :count 2)))
                             '(:policy-version 1 :policy-version 1 :requirements nil)))
          (ok (not (validp 'cl-spec/specs::evidence-policy-input input))))))))

(deftest artifact-contract-distinguishes-absent-and-saved-failure-evidence
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (defproperty integer-passes ((n (range integer 1 9))) (plusp n))
    (defproperty integer-fails ((n (range integer 1 9))) (minusp n))
    (let ((passed (run-property 'integer-passes :seed 41))
          (failed (run-property 'integer-fails :seed 41)))
      (ok (eq :passed (property-result-status passed)))
      (ok (eq :not-failure-evidence
              (handler-case (make-counterexample-artifact passed)
                (cl-spec:invalid-counterexample-artifact (condition)
                  (cl-spec:invalid-counterexample-artifact-reason condition)))))
      (ok (eq :passed (bundle-call-status 'make-counterexample-artifact passed)))
      (ok (eq :failed (property-result-status failed)))
      (let ((data (cl-spec:counterexample-artifact-data (make-counterexample-artifact failed))))
        (ok (equal '(:property-false) (getf (getf data :original) :signature)))
        (ok (equal (cl-spec:trial-observation-arguments
                    (cl-spec:property-result-failure-evidence failed))
                   (getf (getf data :original) :arguments))))
      (ok (eq :passed (bundle-call-status 'make-counterexample-artifact failed))))))

(defun status-against (stand-in name)
  "Return the status and failure reason of NAME's contract run while NAME is STAND-IN.

STAND-IN is a function of the original definition and the call's arguments."
  (let ((original (fdefinition name)))
    (unwind-protect
         (progn
           (setf (fdefinition name)
                 (lambda (&rest arguments) (apply stand-in original arguments)))
           (let ((result (check-function name :trials 50 :seed 20261108)))
             (values (property-result-status result)
                     (cl-spec:property-result-failure-reason result))))
      (setf (fdefinition name) original))))

(deftest validation-contracts-require-the-documented-depth-condition
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (dolist (name '(validate validp cl-spec:explain-data))
      (testing (symbol-name name)
        (ok (eq :failed
                (status-against (lambda (original &rest arguments)
                                  (handler-case (apply original arguments)
                                    (cl-spec:validation-depth-exceeded () nil)))
                                name)))
        (ok (eq :error
                (status-against (lambda (original &rest arguments)
                                  (handler-case (apply original arguments)
                                    (cl-spec:validation-depth-exceeded ()
                                      (error "Different condition"))))
                                name)))))))

(deftest validation-contracts-refuse-swapped-reference-conditions
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (flet ((swap-conditions (original &rest arguments)
             (handler-case (apply original arguments)
               (cl-spec:invalid-spec-form () (error 'cl-spec:unknown-spec :name 'missing))
               (cl-spec:unknown-spec ()
                 (error 'cl-spec:invalid-spec-form :form 'missing :reason "Swapped condition")))))
      (dolist (name '(validate validp cl-spec:explain-data))
        (dolist (kind '(:invalid-spec-form :unknown-spec))
          (let* ((example (cl-spec/self-spec-fixtures:validation-reference-example kind))
                 (*scripted-validate-inputs* (make-list 50 :initial-element example)))
            (testing (format nil "~S requires ~S" name kind)
              (ok (eq :error (status-against #'swap-conditions name))))))))))

(deftest the-evidence-contract-refuses-an-assessment-that-ignores-a-shortfall
  ;; The contract saw only policies the observed run satisfies, so an
  ;; implementation answering :SATISFIED for everything passed it.
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (ok (eq :passed (status-against (lambda (original result policy)
                                      (funcall original result policy))
                                    'assess-evidence)))
    (testing "an assessment that is always satisfied fails the contract"
      (ok (eq :failed (status-against (lambda (original result policy)
                                        (let ((assessment (funcall original result policy)))
                                          (setf (getf assessment :assessment) :satisfied
                                                (getf assessment :gaps) '())
                                          assessment))
                                      'assess-evidence))))))

(deftest fixture-projection-and-artifact-contracts-refuse-invented-evidence
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (ok (eq :failed
            (status-against
             (lambda (original observation)
               (let ((data (funcall original observation)))
                 (setf (getf data :recipe) 7)
                 data))
             'fixture-check-data)))
    (ok (equal '(:error :condition-spec)
               (multiple-value-list
                (status-against
                 (lambda (original run)
                   (if (eq :passed (property-result-status run))
                       (error 'cl-spec:invalid-counterexample-artifact :reason :invalid-record)
                       (funcall original run)))
                 'make-counterexample-artifact))))))

(defun law-status-while (name replacement law)
  "Return the status of LAW run while the function NAME is REPLACEMENT.

REPLACEMENT is a function of the original definition and the call's arguments."
  (let ((original (fdefinition name)))
    (unwind-protect
         (progn
           (setf (fdefinition name)
                 (lambda (&rest arguments) (apply replacement original arguments)))
           (property-result-status (cl-spec:run-property law :seed 20261108)))
      (setf (fdefinition name) original))))

(defun unsigned-ratios (value)
  "Return VALUE with every ratio in it replaced by its absolute value."
  (typecase value
    (ratio (abs value))
    (cons (cons (unsigned-ratios (car value)) (unsigned-ratios (cdr value))))
    (simple-vector (map 'simple-vector #'unsigned-ratios value))
    (t value)))

(deftest the-codec-law-compares-against-the-saved-value
  ;; The round-trip law compared two decodes of the same wire, so a decoder
  ;; that lost a ratio's sign agreed with itself while a saved failure on -1/2
  ;; rechecked as passed.
  (let ((*registry* (make-hash-table-registry))
        (law 'cl-spec/specs::artifact-values-restore-exactly))
    (register-specifications)
    (ok (eq :passed (law-status-while
                     'cl-spec/src/utils/artifact-values:deserialize-artifact-value
                     (lambda (original &rest arguments) (apply original arguments))
                     law)))
    (testing "a decoder that drops the sign of a ratio fails the law"
      (ok (eq :failed (law-status-while
                       'cl-spec/src/utils/artifact-values:deserialize-artifact-value
                       (lambda (original &rest arguments)
                         (unsigned-ratios (apply original arguments)))
                       law))))
    (unless (typep (make-string 0 :element-type 'character) 'simple-base-string)
      (testing "a decoder that widens simple base strings fails the law"
        (ok (eq :failed (law-status-while
                         'cl-spec/src/utils/artifact-values:deserialize-artifact-value
                         (lambda (original &rest arguments)
                           (let ((value (apply original arguments)))
                             (if (typep value 'simple-base-string)
                                 (make-array (length value) :element-type 'character
                                                            :initial-contents value)
                                 value)))
                         law)))))))

(deftest the-reproducibility-law-observes-the-recorded-profile
  ;; The law ran an always-passing property under the default profile, so a
  ;; replay that ignored the recorded profile ran the same budget and agreed.
  (let ((*registry* (make-hash-table-registry))
        (law 'cl-spec/specs::run-property-is-reproducible-from-its-seed))
    (register-specifications)
    (ok (eq :passed (law-status-while
                     'cl-spec:replay-property
                     (lambda (original &rest arguments) (apply original arguments))
                     law)))
    (testing "a replay under the default profile fails the law"
      (ok (eq :failed (law-status-while
                       'cl-spec:replay-property
                       (lambda (original property result &rest options)
                         (declare (ignore original options))
                         (cl-spec:run-property property
                                               :seed (cl-spec:property-result-seed result)))
                       law))))))

(deftest registry-registration-cases-cover-each-write
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let ((*scripted-registration-scenarios*
            '(:new :replace :refused-targets :refused-tags)))
      (let* ((result (check-function 'cl-spec:registry-register-property
                                     :trials 4 :seed 1))
             (report (function-check-result-case-report result)))
        (ok (eq :passed (property-result-status result)))
        (ok (= 4 (property-result-trials result)))
        (ok (equal '(:refused :new-registration :re-registration)
                   (getf report :declared-cases)))
        ;; Two refusals, one new registration, one replacement, and every case ran.
        (ok (equal '(2 1 1)
                   (mapcar (lambda (case) (getf case :passed)) (getf report :cases))))
        (ok (null (getf report :never-called)))
        (ok (zerop (getf report :capture-errors)))))))

(deftest registry-registration-keeps-unrelated-indexes
  (let* ((registry (make-hash-table-registry))
         (subject 'self-contract-subject)
         (sentinel 'self-contract-sentinel)
         (shared-target 'self-contract-shared-target)
         (old-target 'self-contract-old-target)
         (new-target 'self-contract-new-target)
         (shared-tag 'self-contract-shared-tag)
         (old-tag 'self-contract-old-tag)
         (new-tag 'self-contract-new-tag)
         (first (make-instance 'cl-spec:property :name subject
                               :arguments '((x integer))
                               :function (lambda (x) (declare (ignore x)) t)))
         (second (make-instance 'cl-spec:property :name subject
                                :arguments '((x integer))
                                :function (lambda (x) (declare (ignore x)) t))))
    (registry-register-property registry sentinel
      (make-instance 'cl-spec:property :name sentinel :arguments '((x integer))
                     :function (lambda (x) (declare (ignore x)) t))
      :targets (list shared-target) :tags (list shared-tag))
    (registry-register-property registry subject first
      :targets (list shared-target old-target) :tags (list shared-tag old-tag))
    (let ((names-before (cl-spec:list-properties registry)))
      (registry-register-property registry subject second
        :targets (list new-target shared-target) :tags (list new-tag shared-tag))
      (testing "the same name is replaced, not duplicated"
        (ok (eq second (nth-value 0 (cl-spec:registry-find-property registry subject))))
        (ok (= (length names-before) (length (cl-spec:list-properties registry))))
        (ok (null (set-exclusive-or names-before
                                    (cl-spec:list-properties registry)))))
      (testing "the subject's stale keys are retracted"
        (ok (null (properties-for old-target registry)))
        (ok (null (properties-with-tag old-tag registry))))
      (testing "new keys and keys shared with the sentinel are kept"
        (ok (member subject (properties-for new-target registry)))
        (ok (member subject (properties-for shared-target registry)))
        (ok (member sentinel (properties-for shared-target registry)))
        (ok (member subject (properties-with-tag new-tag registry)))
        (ok (member subject (properties-with-tag shared-tag registry)))
        (ok (member sentinel (properties-with-tag shared-tag registry)))))))

(deftest case-selection-error-calls-no-target
  (let* ((fixtures (state-projection-fixtures))
         (registry (getf fixtures :registry))
         (*self-state-balance* 10)
         (*self-state-calls* 0)
         (*self-state-scenario* :correct)
         (*scripted-state-inputs* '(3)))
    (let ((result (check-function (getf fixtures :uncalled)
                                  :trials 1 :seed 1 :registry registry)))
      (ok (eq :error (property-result-status result)))
      (ok (eq :case-selection (cl-spec:property-result-failure-phase result)))
      (ok (zerop *self-state-calls*)))))

(deftest projection-specs-refuse-inconsistent-records
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (testing "function-spec-data refuses a changed kind, a missing name and a broken case"
      (let* ((fixtures (function-projection-fixtures))
             (registry (getf fixtures :registry))
             (contract (find-function-spec 'cl-spec:function-spec-data))
             (spec (function-spec-return-spec contract))
             (good (function-spec-data (getf fixtures :state) :registry registry)))
        (ok (validp spec good))
        (let ((bad (copy-list good)))
          (setf (getf bad :kind) :property)
          (ok (not (validp spec bad))))
        (let ((bad (copy-list good)))
          (remf bad :name)
          (ok (not (validp spec bad))))
        (let ((bad (copy-list good)))
          (setf (getf bad :cases) (list (list :name :admitted)))
          (ok (not (validp spec bad))))))
    (testing "result-data refuses a state record whose required evidence was removed"
      (let* ((fixtures (state-projection-fixtures))
             (registry (getf fixtures :registry))
             (*self-state-balance* 10)
             (*self-state-calls* 0)
             (*self-state-scenario* :forget)
             (*scripted-state-inputs* '(3))
             (result (check-function (getf fixtures :observed)
                                     :trials 1 :seed 1 :registry registry))
             (contract (find-function-spec 'cl-spec:result-data))
             (spec (function-spec-return-spec contract))
             (good (result-data result)))
        (ok (validp spec good))
        (let ((failure (copy-list (getf good :failure)))
              (bad (copy-list good)))
          (remf failure :status)
          (setf (getf bad :failure) failure)
          (ok (not (validp spec bad))))
        (let* ((failure (copy-list (getf good :failure)))
               (state (copy-list (getf failure :state)))
               (capture (copy-list (getf state :capture)))
               (bad (copy-list good)))
          (setf (getf capture :status) :bogus
                (getf state :capture) capture
                (getf failure :state) state
                (getf bad :failure) failure)
          (ok (not (validp spec bad))))))))

(deftest result-description-requires-consistent-timeout-evidence
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (defproperty self-timeout-schema-base () (:trials (:normal 1)) t)
    (let* ((contract (find-function-spec 'cl-spec:result-data))
           (spec (function-spec-return-spec contract))
           (passed (result-data (run-property 'self-timeout-schema-base :seed 1)))
           (timed (copy-list passed)))
      (setf (getf timed :status) :timeout
            (getf timed :timeout) '(:limit :trial :trial 1 :phase :property))
      (ok (validp spec passed))
      (ok (validp spec timed))
      (let ((broken (copy-list timed)))
        (remf broken :timeout)
        (ok (not (validp spec broken))))
      (let ((broken (copy-list timed)))
        (setf (getf broken :status) :passed)
        (ok (not (validp spec broken))))
      (dolist (record '(nil (:trial 1 :phase :property)
                        (:limit :trial :phase :property)
                        (:limit :trial :trial 1)
                        (:limit :day :trial 1 :phase :property)
                        (:limit :trial :trial 0 :phase :property)
                        (:limit :trial :trial 1 :phase "property")
                        (:limit :trial :trial 1 :phase :property :cleanup (:status :timeout))
                        (:limit :trial :trial 1 :phase :property :cleanup (:status :bogus))))
        (let ((broken (copy-list timed)))
          (setf (getf broken :timeout) record)
          (ok (not (validp spec broken)))))
      (dolist (cleanup '((:status :completed) (:status :error) (:status :timeout :limit :cleanup)))
        (let ((with-cleanup (copy-list timed)))
          (setf (getf with-cleanup :timeout)
                (list* :cleanup cleanup (getf timed :timeout)))
          (ok (validp spec with-cleanup)))))))

#+(and sbcl sb-thread)
(deftest result-data-contract-exercises-real-timeouts
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (defproperty self-timeout-schema-stalls () (:trials (:normal 1))
      (sleep 1/4)
      t)
    (cl-spec:defspec-function list
      (:args) (:returns (member nil))
      (:fixture
        (:isolation :fresh) (:version 1) (:recipe (recipe (member nil)))
        (:setup (context) (declare (ignore context recipe)) nil)
        (:cleanup (context) (declare (ignore context recipe)) (sleep 1/4))))
    (let* ((property (run-property 'self-timeout-schema-stalls :seed 1
                       :options '(:trial-timeout 1/20)))
           (fixture (check-function 'list :seed 2 :trials 1
                      :options '(:cleanup-timeout 1/20)))
           (property-data (result-data property))
           (fixture-data (result-data fixture)))
      (ok (eq :timeout (getf property-data :status)))
      (ok (equal '(:limit :trial :trial 1 :phase :property)
                 (getf property-data :timeout)))
      (ok (eq :timeout (getf fixture-data :status)))
      (ok (eql 2 (getf fixture-data :schema-version)))
      (ok (equal '(:status :timeout :limit :cleanup)
                 (getf (getf fixture-data :timeout) :cleanup)))
      (ok (eq :passed (bundle-call-status 'cl-spec:result-data property)))
      (ok (eq :passed (bundle-call-status 'cl-spec:result-data fixture))))))

(deftest a-deliberately-false-property-is-reported-as-failed
  (let ((*registry* (make-hash-table-registry)))
    (defproperty self-deliberately-false-law ((x (range integer 0 10)))
      "Always false, so the runner cannot report it as passed."
      (:trials (:smoke 3 :normal 5))
      (and (integerp x) (not (integerp x))))
    (let ((result (run-property 'self-deliberately-false-law :seed 1)))
      (ok (eq :failed (property-result-status result)))
      (ok (plusp (property-result-trials result))))))

(deftest projection-comparison-keeps-symbol-identity
  ;; The projection keeps the fixture's own symbols while the property lives in
  ;; CL-SPEC/SPECS.  Comparing whole forms with EQUAL is symbol-sensitive: a
  ;; same-named symbol from another package must not compare equal.
  (let* ((fixtures (function-projection-fixtures))
         (registry (getf fixtures :registry))
         (data (function-spec-data (getf fixtures :cases) :registry registry))
         (declared (getf data :cases))
         (expected cl-spec/self-spec-fixtures:*function-projection-expectations*)
         (actual (getf (first declared) :when))
         (fixture-n (intern "N" '#:cl-spec/self-spec-fixtures))
         (foreign (make-symbol "N"))
         (mutated (subst foreign fixture-n actual)))
    (testing "the declared form matches with EQUAL and its own symbols"
      (ok (equal (getf expected :admitted-when) actual)))
    (testing "a same-named symbol from another package is rejected, not ignored"
      (ok (not (eq fixture-n foreign)))
      (ok (string= (symbol-name fixture-n) (symbol-name foreign)))
      (ok (not (equal (getf expected :admitted-when) mutated))))))

(deftest registry-contract-declares-its-whole-scenario
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let* ((contract (find-function-spec 'cl-spec:registry-register-property))
           (schema (function-spec-argument-schema contract))
           (subject (self-registration-name :subject))
           (property (make-instance 'cl-spec:property :name subject
                                    :arguments '((x integer))
                                    :function (lambda (x) (declare (ignore x)) t)))
           (scenario-values (list (make-hash-table-registry) subject property
                                  :targets (list (self-registration-name :new-target)
                                                 (self-registration-name :shared-target))
                                  :tags (list (self-registration-name :new-tag)
                                              (self-registration-name :shared-tag))))
           (refused-values (list (make-hash-table-registry) subject property
                                 :targets 42
                                 :tags (list (self-registration-name :new-tag)
                                             (self-registration-name :shared-tag))))
           (outside-values (list (make-hash-table-registry) subject property
                                 :targets (list 'some-other-target)
                                 :tags (list (self-registration-name :new-tag)
                                             (self-registration-name :shared-tag)))))
      (testing "the argument schema admits the scenario values, including the refused one"
        (ok (validp schema scenario-values))
        (ok (validp schema refused-values)))
      (testing "an out-of-scenario target value is rejected by the argument schema"
        (ok (not (validp schema outside-values)))))
    (testing "the precondition admits the fixture's registry and rejects an unprepared one"
      (let ((*scripted-registration-scenarios* '(:replace)))
        (destructuring-bind (registry name property &key targets tags)
            (registration-scenario)
          (declare (ignore property))
          (ok (registration-scenario-state-p registry name targets tags))
          (ok (not (registration-scenario-state-p (make-hash-table-registry)
                                                  name targets tags))))))
    (testing "every scenario runs through the contract to a pass with no rejected trial"
      (let ((*scripted-registration-scenarios* '(:new :replace :refused-targets :refused-tags)))
        (let ((result (check-function 'cl-spec:registry-register-property :trials 4 :seed 1)))
          (ok (eq :passed (property-result-status result)))
          (ok (zerop (property-result-rejected result))))))))

(defclass tag-dropping-registry (hash-table-registry) ()
  (:documentation "A deliberately faulty registry that stores the registration subject without its tags."))

(defmethod registry-register-property ((registry tag-dropping-registry) name property
                                       &key targets tags)
  ;; Only the subject's writes lose their tags: the scenario's sentinel keeps its
  ;; entries, so the fixture still builds the initial state the :PRE admits.
  (call-next-method registry name property
                    :targets targets
                    :tags (unless (eq name (self-registration-name :subject)) tags)))

(defun make-tag-dropping-registry ()
  "Return a fresh registry whose writes lose their tag index entries."
  (make-instance 'tag-dropping-registry))

(deftest registry-contract-reconstructs-scenarios-from-recipes
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (testing "the contract declares a fresh fixture instead of an argument generator"
      (let ((data (function-spec-data 'cl-spec:registry-register-property)))
        (ok (getf data :fixture))
        (ok (null (getf data :argument-generator)))))
    (testing "each scenario keyword is a recipe one fixture check runs to a pass"
      (dolist (scenario '(:new :replace :refused-targets :refused-tags))
        (ok (eq :passed
                (getf (fixture-check-data
                       (check-fixture 'cl-spec:registry-register-property scenario))
                      :status))
            (prin1-to-string scenario))))
    (testing "a past result replays onto the fixture instead of being refused"
      (let ((first (check-function 'cl-spec:registry-register-property :trials 8 :seed 42)))
        (ok (eq :passed (property-result-status first)))
        (ok (eq :passed (property-result-status
                         (check-function 'cl-spec:registry-register-property
                                         :seed first))))))))

(deftest registry-contract-failure-is-saved-and-rechecked
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let* ((result (let ((*registry-constructor* #'make-tag-dropping-registry)
                         (*scripted-registration-scenarios* '(:new)))
                     (check-function 'cl-spec:registry-register-property
                                     :trials 1 :seed 1)))
           (artifact (deserialize-counterexample-artifact
                      (serialize-counterexample-artifact
                       (make-counterexample-artifact result)))))
      (testing "the faulty registry fails the new-registration state-post"
        (ok (eq :failed (property-result-status result)))
        (ok (eq :state-post (cl-spec:property-result-failure-phase result))))
      (testing "the saved recipe reproduces the failure against the same fault"
        (let ((*registry-constructor* #'make-tag-dropping-registry))
          (ok (eq :same-failure
                  (getf (recheck-counterexample artifact :state-policy :fixture) :status)))))
      (testing "the saved recipe passes once the fault is gone"
        (ok (eq :passed
                (getf (recheck-counterexample artifact :state-policy :fixture) :status)))))))

(defclass registration-side-effect-registry (hash-table-registry) ()
  (:documentation "An implementation that writes outside the registration frame."))

(defmethod registry-register-property :around ((registry registration-side-effect-registry)
                                                 name property &key targets tags)
  (when (eq name (self-registration-name :subject))
    (cond
      ((or (eql targets 42) (equal tags "not-a-symbol"))
       ;; Replace the subject without changing its memberships, then signal the
       ;; expected error through the normal validation method.
       (registry-register-property registry name property
                                   :targets (list (self-registration-name :old-target)
                                                  (self-registration-name :shared-target))
                                   :tags (list (self-registration-name :old-tag)
                                               (self-registration-name :shared-tag))))
      ((member (self-registration-name :new-target) targets)
       (let ((sentinel (self-registration-name :sentinel))
             (shared-tag (self-registration-name :shared-tag)))
         (registry-register-property registry sentinel
                                     (cl-spec:registry-find-property registry sentinel)
                                     :targets (list (self-registration-name :shared-target)
                                                    shared-tag)
                                     :tags (list shared-tag))))))
  (call-next-method))

(deftest registry-registration-detects-a-cross-index-write
  (let ((*registry* (make-hash-table-registry))
        (*registry-constructor* (lambda () (make-instance 'registration-side-effect-registry))))
    (register-specifications)
    (dolist (scenario '(:new :replace))
      (testing (prin1-to-string scenario)
        (let* ((data (fixture-check-data
                      (check-fixture 'cl-spec:registry-register-property scenario)))
               (observation (getf data :observation))
               (frame (getf (getf observation :state) :frame)))
          (ok (eq :failed (getf data :status)))
          (ok (eq :state-post (getf data :failure-phase)))
          (ok (eq :violation (getf frame :status)))
          (ok (equal (list :target (self-registration-name :shared-tag)
                           (self-registration-name :sentinel))
                     (getf frame :key)))
          (ok (equal '(:present nil) (getf frame :before)))
          (ok (equal '(:present t :value 1) (getf frame :after))))))))

(deftest a-refused-registration-may-not-replace-its-subject
  (let ((*registry* (make-hash-table-registry))
        (*registry-constructor* (lambda () (make-instance 'registration-side-effect-registry))))
    (register-specifications)
    (dolist (scenario '(:refused-targets :refused-tags))
      (testing (prin1-to-string scenario)
        (let* ((data (fixture-check-data
                      (check-fixture 'cl-spec:registry-register-property scenario)))
               (observation (getf data :observation))
               (frame (getf (getf observation :state) :frame))
               (before (getf frame :before))
               (after (getf frame :after)))
          (ok (eq :failed (getf data :status)))
          (ok (eq :refused (getf observation :case)))
          (ok (eq :violation (getf frame :status)))
          (ok (equal (list :property (self-registration-name :subject)) (getf frame :key)))
          (ok (getf before :present))
          (ok (getf after :present))
          (ok (not (eql (getf before :value) (getf after :value)))))))))

(deftest registry-registration-requirements-are-checked
  (let ((*registry* (make-hash-table-registry))
        (target 'cl-spec:registry-register-property)
        (*scripted-registration-scenarios* '(:new :replace :refused-targets :refused-tags)))
    (register-specifications)
    (let* ((report (cl-spec:check-requirements target :seeds '(42) :trials 4))
           (rows (getf report :obligations)))
      (ok (eq :satisfied (getf report :verdict)))
      (ok (eq :passed (getf (getf report :suite) :status)))
      (ok (equal '((:function-spec cl-spec:registry-register-property)
                   (:property cl-spec/specs::registration-replacement-preserves-unrelated-indexes))
                 (mapcar (lambda (row) (getf row :specification)) rows)))
      (ok (equal '(:satisfied :satisfied) (mapcar (lambda (row) (getf row :status)) rows)))
      (ok (eq :satisfied
              (getf (cl-spec:assess-requirements target :evidence (getf report :evidence))
                    :verdict))))))

(deftest every-contract-is-named-in-the-coverage-section
  (let* ((path (asdf:system-relative-pathname
                "cl-spec" "docs/cl-spec-specification-v0.2-draft.md"))
         (text (with-open-file (in path :external-format :utf-8)
                 (let* ((buffer (make-string (file-length in)))
                        (end (read-sequence buffer in)))
                   (subseq buffer 0 end))))
         (start (search "## 68.1 " text))
         (section (string-downcase
                   (subseq text start (search (format nil "~%# 69.") text :start2 start)))))
    ;; The section states no count to drift; instead each contract the bundle
    ;; registers must have its own row, named in backquotes.
    (let ((missing (remove-if (lambda (name)
                                (search (format nil "`~(~A~)`" (symbol-name name)) section))
                              (contract-names))))
      (ok (null missing)
          (format nil "specification §68.1 names no row for ~S" missing)))))

(deftest diagnostic-evidence-specs-refuse-malformed-records
  (let ((*registry* (make-hash-table-registry)))
    (register-specifications)
    (let ((capture-spec (find-spec 'cl-spec/specs::capture-evidence-data))
          (state-spec (find-spec 'cl-spec/specs::state-post-evidence-data)))
      (testing "capture values are explicit availability records"
        (ok (validp capture-spec
                    '(:status :completed :declared (x)
                      :values ((:name x :availability :collected :value 1))
                      :error nil)))
        (ok (not (validp capture-spec '(:status :completed :declared (x)
                                        :values (123) :error nil))))
        ;; The pre-release ((NAME . VALUE) ...) alist is not the v1 shape and
        ;; is not accepted as a compatibility form.
        (ok (not (validp capture-spec '(:status :completed :declared (x)
                                        :values ((x . 1)) :error nil))))
        (ok (not (validp capture-spec '(:status :completed :declared (x)
                                        :values nil :error nil)))))
      (testing "availability separates metadata from an application value"
        ;; A collected application value may equal the old marker plist; it is
        ;; still a value because :AVAILABILITY says so, never because of shape.
        (ok (validp capture-spec
                    '(:status :completed :declared (x)
                      :values ((:name x :availability :collected
                                :value (:unavailable :reason :opaque-value
                                        :type :hash-table)))
                      :error nil))))
      (testing "the union is enforced by plist key presence, not by searching values"
        ;; A present :VALUE whose value is NIL is a collected value.
        (ok (validp capture-spec
                    '(:status :completed :declared (x)
                      :values ((:name x :availability :collected :value nil))
                      :error nil)))
        ;; No :VALUE indicator at all.
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :collected))
                           :error nil))))
        ;; :VALUE appears only as the value of :NAME, never as an indicator.
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name :value :availability :collected))
                           :error nil))))
        ;; A symbol in a value position does not stand in for a missing :NAME.
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:availability :collected :value 1))
                           :error nil))))
        ;; An unavailable record claims no value.
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :unavailable
                                     :reason :opaque-value :type hash-table
                                     :value 1))
                           :error nil))))
        ;; An unavailable record requires both :REASON and :TYPE.
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :unavailable
                                     :type hash-table))
                           :error nil))))
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :unavailable
                                     :reason :opaque-value))
                           :error nil))))
        ;; A collected record carries no unavailable-only metadata, NIL or not.
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :collected :value 1
                                     :reason :opaque-value))
                           :error nil))))
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :collected :value 1
                                     :type hash-table))
                           :error nil))))
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :collected :value 1
                                     :reason nil))
                           :error nil)))))
      (testing "the diagnostic :TYPE is ordinary data, never a live class object"
        (ok (validp capture-spec
                    '(:status :completed :declared (x)
                      :values ((:name x :availability :unavailable
                                :reason :opaque-value :type hash-table))
                      :error nil)))
        (ok (validp capture-spec
                    '(:status :completed :declared (x)
                      :values ((:name x :availability :unavailable
                                :reason :opaque-value
                                :type (:kind :anonymous-class
                                       :metaclass standard-class)))
                      :error nil)))
        ;; The :UNKNOWN fallback is a symbol and part of the documented domain.
        (ok (validp capture-spec
                    '(:status :completed :declared (x)
                      :values ((:name x :availability :unavailable
                                :reason :opaque-value :type :unknown))
                      :error nil)))
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :unavailable
                                     :reason :opaque-value
                                     :type (:kind :named :name hash-table)))
                           :error nil))))
        (ok (not (validp capture-spec
                         '(:status :completed :declared (x)
                           :values ((:name x :availability :unavailable
                                     :reason :opaque-value :type 42))
                           :error nil))))
        (let ((class (make-instance 'standard-class)))
          (ok (not (validp capture-spec
                           (list :status :completed :declared '(x)
                                 :values (list (list :name 'x
                                                     :availability :unavailable
                                                     :reason :opaque-value
                                                     :type class))
                                 :error nil))))))
      (testing "a failed capture names the binding at the failure position"
        (ok (validp capture-spec '(:status :error :declared (x) :values nil
                                   :error (:binding x :index 0
                                           :condition-type simple-error))))
        (ok (validp capture-spec
                    '(:status :error :declared (a b)
                      :values ((:name a :availability :collected :value 10))
                      :error (:binding b :index 1 :condition-type simple-error))))
        (ok (not (validp capture-spec
                         '(:status :error :declared (a b)
                           :values ((:name a :availability :collected :value 10))
                           :error (:binding unrelated :index 1
                                   :condition-type simple-error)))))
        (ok (not (validp capture-spec '(:status :error :declared (x)
                                        :values nil :error nil))))
        (ok (not (validp capture-spec
                         '(:status :error :declared (a)
                           :values ((:name a :availability :collected :value 1))
                           :error (:binding a :index 1
                                   :condition-type simple-error)))))
        (ok (not (validp capture-spec
                         '(:status :completed :declared (a)
                           :values ((:name a :availability :collected :value 1))
                           :error (:binding a :index 1
                                   :condition-type simple-error))))))
      (testing "an uncollected capture obtained nothing"
        (ok (validp capture-spec '(:status :not-evaluated :declared (x)
                                   :values nil :error nil))))
      (testing "state-post evidence requires the keys its status implies"
        (ok (not (validp state-spec '(:status :not-evaluated :reason nil :case nil
                                      :index nil :form nil :condition-type nil))))
        (ok (validp state-spec '(:status :not-evaluated :reason :not-declared :case nil
                                 :index nil :form nil :condition-type nil)))
        ;; A missing clause key is refused, but a NIL form is a form and an
        ;; unknown position is NIL rather than a guessed integer.
        (ok (not (validp state-spec '(:status :violation :reason nil :case nil
                                      :index 0 :condition-type nil))))
        (ok (validp state-spec '(:status :violation :reason nil :case nil
                                 :index 0 :form nil :condition-type nil)))
        (ok (validp state-spec '(:status :violation :reason nil :case nil
                                 :index nil :form nil :condition-type nil)))
        (ok (validp state-spec '(:status :error :reason nil :case nil
                                 :index nil :form nil :condition-type simple-error)))
        (ok (not (validp state-spec '(:status :error :reason nil :case nil :index 0
                                      :form (= x 1) :condition-type nil))))
        (ok (not (validp state-spec '(:status :passed :reason :why :case nil
                                      :index nil :form nil :condition-type nil)))))
      (testing "a status that never reached the state-post carries no failure data"
        (ok (not (validp state-spec '(:status :passed :reason nil :case nil
                                      :index 0 :form (= x 1) :condition-type nil))))
        (ok (not (validp state-spec '(:status :passed :reason nil :case nil
                                      :index nil :form nil :condition-type simple-error))))
        (ok (not (validp state-spec '(:status :not-evaluated :reason :outcome-failed
                                      :case nil :index 0 :form (= x 1)
                                      :condition-type simple-error))))
        (ok (not (validp state-spec '(:status :violation :reason :outcome-failed
                                      :case nil :index 0 :form (= x 1)
                                      :condition-type nil))))
        (ok (not (validp state-spec '(:status :error :reason :outcome-failed
                                      :case nil :index 0 :form (= x 1)
                                      :condition-type simple-error)))))
      (testing "unknown keys stay allowed, as the open schema requires"
        (ok (validp state-spec '(:status :passed :reason nil :case nil :index nil
                                 :form nil :condition-type nil :future t)))))))

(deftest real-state-evidence-satisfies-its-schema
  ;; Evidence the core actually builds, not a hand-written lookalike: a state-post
  ;; whose form is NIL, and a programmatic predicate that reports no position.
  (let* ((fixtures (state-projection-fixtures))
         (registry (getf fixtures :registry)))
    (flet ((state-evidence (name)
             (let ((cl-spec/self-spec-fixtures:*self-state-balance* 10)
                   (cl-spec/self-spec-fixtures:*self-state-scenario* :correct)
                   (cl-spec/self-spec-fixtures:*scripted-state-inputs* '(3)))
               (let ((result (check-function name :trials 1 :seed 1 :registry registry)))
                 (getf (getf (result-data result) :failure) :state)))))
      (let ((state-spec (find-spec 'cl-spec/specs::state-post-evidence-data))
            (nil-form (state-evidence (getf fixtures :nil-post)))
            (programmatic (state-evidence (getf fixtures :programmatic))))
        (testing "a state-post whose only form is NIL is accepted"
          (let ((evidence (getf nil-form :state-post)))
            (ok (eq :violation (getf evidence :status)))
            (ok (eql 0 (getf evidence :index)))
            (ok (null (getf evidence :form)))
            (ok (validp state-spec evidence))))
        (testing "a programmatic predicate without a position is accepted"
          (let ((evidence (getf programmatic :state-post)))
            (ok (eq :violation (getf evidence :status)))
            (ok (null (getf evidence :index)))
            (ok (null (getf evidence :form)))
            (ok (validp state-spec evidence))))))))

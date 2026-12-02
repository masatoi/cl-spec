;;;; tests/counterexample-function-test.lisp
(defpackage #:cl-spec/tests/counterexample-function-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok)
  (:import-from #:cl-spec/src/counterexample
                #:make-counterexample-artifact
                #:serialize-counterexample-artifact #:deserialize-counterexample-artifact
                #:recheck-counterexample #:invalid-counterexample-artifact
                #:invalid-counterexample-artifact-reason)
  (:import-from #:cl-spec/src/function-spec
                #:function-spec #:register-function-spec #:check-function
                #:check-call #:call-check-result-status)
  (:import-from #:cl-spec/src/property-runner
                #:property-result-status #:property-result-shrunk-evidence
                #:property-result-failure-evidence)
  (:import-from #:cl-spec/src/execution #:trial-observation-arguments)
  (:import-from #:cl-spec/src/registry #:*registry* #:make-hash-table-registry)
  (:import-from #:cl-spec/src/dsl)
  (:import-from #:cl-spec/src/validator #:validp)
  (:import-from #:cl-spec/src/generator #:*generator-backend*)
  (:import-from #:cl-spec/src/generator-definition #:custom-generator #:register-generator)
  (:import-from #:cl-spec/src/backends/check-it))
(in-package #:cl-spec/tests/counterexample-function-test)

(defvar *behavior* :bad)
(defvar *calls* 0)
(defvar *inputs* nil)
(defvar *admit* t)

(defun artifact-target (&optional value)
  (incf *calls*)
  (push value *inputs*)
  (ecase *behavior*
    (:bad :wrong-return)
    (:fixed (or value 1))
    (:simple-error (error "expected diagnostic"))
    (:type-error (error 'type-error :datum :bad :expected-type 'integer))))

(defun contract (registry &rest options)
  (register-function-spec
    (apply #'make-instance 'function-spec :name 'artifact-target
           :source-form '(defspec-function artifact-target) options)
    registry))

(defun recheck-status (artifact registry)
  (getf (recheck-counterexample artifact :registry registry :state-policy :stateless) :status))

(defvar *post-checks* 0)

(defun clause-target (&optional n)
  (incf *calls*)
  (if (eq *behavior* :by-input)
      (if (zerop n) -1 :bad)
      (values-list *behavior*)))

(defun check-saved-clauses (artifact)
  (let ((record (recheck-counterexample artifact :state-policy :stateless)))
    (list (getf record :status) (getf record :clause-match))))

(defun recheck-original-return-shape (artifact shape)
  (let* ((data (cl-spec:counterexample-artifact-data artifact))
         (signature (getf (getf data :original) :signature)))
    (setf (third signature) (list (copy-tree shape)))
    (let ((wire (cl-spec/src/utils/artifact-values:serialize-artifact-value data)))
      (second (check-saved-clauses (deserialize-counterexample-artifact wire))))))

(deftest recheck-compares-the-selected-observation-without-extra-calls
  (let ((*registry* (make-hash-table-registry))
        (*behavior* :by-input) (*calls* 0) (*post-checks* 0))
    (cl-spec:defgenerator clause-inputs ()
      (:shrink (arguments) (when (plusp (first arguments)) '((0))))
      '(2))
    (cl-spec:defspec-function clause-target
      (:args (n integer)) (:args-generator clause-inputs) (:returns integer)
      (:post (progn (incf *post-checks*) (plusp result))))
    ;; The legacy shrink accepts a primary :RETURNS failure crossing into :POST.
    (let* ((run (check-function 'clause-target :trials 1 :seed 17))
           (original (make-counterexample-artifact run :selection :original))
           (shrunk (make-counterexample-artifact run :selection :shrunk)))
      (setf *behavior* '(-2) *calls* 0 *post-checks* 0)
      (ok (equal '(:same-failure :different) (check-saved-clauses original)))
      (ok (equal '(:same-failure :same) (check-saved-clauses shrunk)))
      (ok (= 2 *calls* *post-checks*)))))

(deftest recheck-locates-predicate-errors-in-a-return-spec
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(0)) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args) (:returns (satisfies plusp)) (:post (error "Postcondition signalled.")))
    (let* ((run (check-function 'clause-target :trials 1 :seed 7))
           (artifact (make-counterexample-artifact run)))
      (setf *behavior* '(:bad))
      (ok (equal '(:different-failure :same) (check-saved-clauses artifact)))
      (setf *behavior* '(1))
      (ok (equal '(:contract-error :unknown) (check-saved-clauses artifact))))))

(deftest fixture-recheck-distinguishes-a-return-to-post-crossing
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(nil)) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args) (:returns integer) (:post (plusp result))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) nil) (:cleanup (context) nil)))
    (let* ((run (cl-spec:check-fixture 'clause-target 1))
           (wire (serialize-counterexample-artifact (make-counterexample-artifact run)))
           (artifact (deserialize-counterexample-artifact wire)))
      (setf *behavior* '(-1))
      (let ((record (recheck-counterexample artifact :state-policy :fixture)))
        (ok (eq :same-failure (getf record :status)))
        (ok (eq :different (getf record :clause-match)))
        (ok (= 2 *calls*))))))

(deftest fixture-recheck-retains-contract-and-cleanup-errors
  (let ((*registry* (make-hash-table-registry))
        (*behavior* '(:bad)) (*admit* t) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args) (:returns integer) (:post (error "Postcondition signalled."))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) nil)
                (:cleanup (context) (unless *admit* (error "Cleanup signalled.")))))
    (let ((artifact (make-counterexample-artifact (cl-spec:check-fixture 'clause-target 1))))
      (setf *behavior* '(1))
      (let* ((record (recheck-counterexample artifact :state-policy :fixture))
             (observation (getf record :observation)))
        (ok (eq :contract-error (getf record :status)))
        (ok (null (getf record :detail)))
        (ok (eq :unknown (getf record :clause-match)))
        (ok (eq :contract-error (getf observation :reason)))
        (ok (eq :completed (getf (getf observation :lifecycle) :cleanup))))
      (setf *admit* nil)
      (let* ((record (recheck-counterexample artifact :state-policy :fixture))
             (observation (getf record :observation)))
        (ok (eq :fixture-error (getf record :status)))
        (ok (eq :fixture-cleanup-error (getf record :detail)))
        (ok (eq :unknown (getf record :clause-match)))
        (ok (eq :contract-error (getf (getf observation :observation) :reason)))
        (ok (eq :error (getf (getf observation :lifecycle) :cleanup))))
      (ok (= 3 *calls*)))))

(deftest fixture-recheck-distinguishes-the-number-of-return-errors
  (let ((*registry* (make-hash-table-registry)) (*behavior* '((:a :b))) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args) (:returns (values (list-of (range integer 0 10))))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) nil) (:cleanup (context) nil)))
    (let* ((run (cl-spec:check-fixture 'clause-target 7))
           (saved (handler-case (make-counterexample-artifact run)
                    (invalid-counterexample-artifact (c)
                      (invalid-counterexample-artifact-reason c)))))
      (ok (typep saved 'cl-spec:counterexample-artifact))
      (when (typep saved 'cl-spec:counterexample-artifact)
        (let* ((wire (serialize-counterexample-artifact saved))
               (restored (deserialize-counterexample-artifact wire)))
          (flet ((verdict ()
                   (let ((r (recheck-counterexample restored :state-policy :fixture)))
                     (list (getf r :status) (getf r :clause-match)))))
            (ok (equal '(:same-failure :same) (verdict)))
            (setf *behavior* '((:a)))
            (ok (equal '(:different-failure :same) (verdict)))
            (ok (= 3 *calls*))))))))

(deftest recheck-compares-post-form-indices-and-named-cases
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(-1)) (*admit* t) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args)
      (:cases
       (:one (:when *admit*) (:returns integer) (:post (plusp result) (evenp result)))
       (:two (:when (not *admit*)) (:returns integer) (:post (plusp result) (evenp result)))))
    (let ((artifact (make-counterexample-artifact (check-function 'clause-target :trials 1))))
      (ok (equal '(:same-failure :same) (check-saved-clauses artifact)))
      (setf *behavior* '(1))
      (ok (equal '(:different-failure :different) (check-saved-clauses artifact)))
      (setf *admit* nil *behavior* '(-1))
      (ok (equal '(:different-failure :different) (check-saved-clauses artifact)))
      ;; If a saved signature omits the selected case, its form index is ambiguous.
      (let* ((data (cl-spec:counterexample-artifact-data artifact))
             (saved (getf data :original)))
        (setf (getf saved :signature) (cddr (getf saved :signature)))
        (let* ((wire (cl-spec/src/utils/artifact-values:serialize-artifact-value data))
               (partial (deserialize-counterexample-artifact wire)))
          (ok (equal '(:different-failure :unknown) (check-saved-clauses partial)))))
      (setf *behavior* '(2))
      (ok (equal '(:passed :unknown) (check-saved-clauses artifact))))))

(deftest recheck-uses-declared-return-positions
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(-1 1)) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args) (:returns (values (range integer 0 10) (range integer 0 10))))
    (let* ((artifact (make-counterexample-artifact (check-function 'clause-target :trials 1)))
           (data (cl-spec:counterexample-artifact-data artifact)))
      ;; Opposite bounds of the same position have different legacy shapes.
      (setf *behavior* '(11 1))
      (ok (equal '(:different-failure :same) (check-saved-clauses artifact)))
      (setf *behavior* '(1 -1))
      (ok (equal '(:different-failure :different) (check-saved-clauses artifact)))
      (setf *behavior* '(-1 -1))
      (ok (equal '(:different-failure :different) (check-saved-clauses artifact)))
      ;; An older or incomplete signature can identify a return failure without a position.
      (setf (third (getf (getf data :original) :signature)) '((:kind :range)))
      (let* ((wire (cl-spec/src/utils/artifact-values:serialize-artifact-value data))
             (saved (deserialize-counterexample-artifact wire)))
        (ok (equal '(:different-failure :unknown) (check-saved-clauses saved)))))))

(deftest recheck-recognizes-an-arity-error-inside-a-return-position
  (let ((*registry* (make-hash-table-registry)) (*behavior* '((nil))) (*calls* 0))
    (cl-spec:register-spec 'nested-values
                           (cl-spec/src/call-schema:normalize-return-declaration '(values integer)))
    (cl-spec:defspec-function clause-target (:args) (:returns (values (list-of nested-values))))
    (let* ((run (check-function 'clause-target :trials 1 :seed 7))
           (artifact (make-counterexample-artifact run)))
      (ok (equal '(:same-failure :same) (check-saved-clauses artifact)))
      (setf *behavior* nil)
      (ok (equal '(:different-failure :different) (check-saved-clauses artifact))))))

(deftest recheck-recognizes-a-call-argument-position-inside-a-return
  (let ((*registry* (make-hash-table-registry)) (*behavior* '((:wrong))) (*calls* 0))
    (cl-spec:defspec-function artifact-target (:args &optional (x integer)) (:returns integer))
    (cl-spec:register-spec 'call-arguments
                           (cl-spec:function-spec-argument-schema
                            (cl-spec:find-function-spec 'artifact-target)))
    (cl-spec:defspec-function clause-target (:args) (:returns (values call-arguments)))
    (let* ((run (check-function 'clause-target :trials 1 :seed 7))
           (artifact (make-counterexample-artifact run)))
      (ok (equal '(:same-failure :same) (check-saved-clauses artifact))))))

(deftest recheck-follows-recorded-field-entry-and-branch-paths
  (let ((*registry* (make-hash-table-registry)) (*calls* 0)
        (*behavior* '((:scalar :bad :pair (1 2) :table ((3 4 5))
                       :variant (:kind :short :item 7)))))
    (cl-spec:defspec-function clause-target
      (:args)
      (:returns
       (values (plist (:required
                       (:scalar integer)
                       (:pair (tuple integer integer))
                       (:table (alist-of integer (tuple integer integer)))
                       (:variant (tagged-by :kind
                                   (:short (plist (:required (:item integer))))
                                   (:long (plist (:required
                                                 (:item (tuple integer integer))))))))))))
    (let ((artifact (make-counterexample-artifact
                     (check-function 'clause-target :trials 1 :seed 222) :selection :original)))
      (ok (equal '(:same-failure :same) (check-saved-clauses artifact)))
      (dolist (selectors '((:field-path (:pair))
                           (:field-path (:table) :entry-path (:value))
                           (:field-path (:variant :item) :branch-path (:long) :branch :long)))
        (ok (eq :same (recheck-original-return-shape
                       artifact (list* :tuple-path '(0 1) selectors))) (princ-to-string selectors)))
      (dolist (selectors '((:field-path (:scalar))
                           (:field-path (:absent))
                           (:field-path (:pair) :field-path (:scalar))
                           (:field-path (:table) :entry-path (:key))
                           (:field-path (:table) :entry-path (:other))
                           (:field-path (:variant :item) :branch-path (:short))
                           (:field-path (:variant :item) :branch-path (:long) :branch :short)))
        (ok (eq :unknown (recheck-original-return-shape
                          artifact (list* :tuple-path '(0 1) selectors)))
            (princ-to-string selectors)))
      ;; This time all three nested positions are witnessed by a live failure.
      (setf *behavior* '((:scalar 1 :pair (1 :bad) :table ((3 4 :bad))
                          :variant (:kind :long :item (7 :bad)))))
      (let ((nested (make-counterexample-artifact
                     (check-function 'clause-target :trials 1 :seed 222) :selection :original)))
        (ok (equal '(:same-failure :same) (check-saved-clauses nested)))))))

(deftest recheck-resolves-persisted-compound-field-keys
  (dolist (test '(equal eq))
    (let* ((*registry* (make-hash-table-registry)) (*calls* 0)
           (segment (list :segment))
           (declared-key (list segment segment))
           (other-key (list (list :segment) (list :segment)))
           (ambiguous (eq test 'eq))
           (*behavior* (list (list (cons (if ambiguous declared-key other-key) '(1 :bad))))))
      ;; EQ admits two distinct declared keys that AV1 represents as the same tree.
      (cl-spec:register-spec
       'compound-record
       (cl-spec:normalize-spec-form
        `(alist (:test ,test) (:required (,declared-key (tuple integer integer)))
                ,@(when ambiguous `((:optional (,other-key integer)))))))
      (cl-spec:defspec-function clause-target (:args) (:returns (values compound-record)))
      (let* ((run (check-function 'clause-target :trials 1 :seed 222))
             (artifact (make-counterexample-artifact run :selection :original))
             (wire (serialize-counterexample-artifact artifact))
             (saved (deserialize-counterexample-artifact wire)))
        (ok (equal (list :same-failure (if ambiguous :unknown :same)) (check-saved-clauses saved)))
        (ok (= *calls* 2))))))

(deftest recheck-requires-unambiguous-fixed-return-evidence
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(:bad 1)) (*calls* 0))
    (cl-spec:defspec-function clause-target (:args) (:returns (values integer integer)))
    (let* ((artifact (make-counterexample-artifact (check-function 'clause-target :trials 1)))
           (data (cl-spec:counterexample-artifact-data artifact)))
      (flet ((check-shapes (shapes expected)
               (setf (third (getf (getf data :original) :signature)) (copy-tree shapes))
               (let* ((wire (cl-spec/src/utils/artifact-values:serialize-artifact-value data))
                      (saved (deserialize-counterexample-artifact wire))
                      (verdict (check-saved-clauses saved)))
                 (ok (equal (list :different-failure expected) verdict)))))
        (check-shapes '((:kind :type-mismatch :tuple-path (0) :tuple-path (1))) :unknown)
        (check-shapes '((:kind :type-mismatch :tuple-path (1) :tuple-path (0))) :unknown)
        (check-shapes '((:tuple-path (0 . 1))) :unknown)
        (check-shapes '((:tuple-path (0 :bad))) :unknown)
        (check-shapes '((:tuple-path (2))) :unknown)
        (check-shapes '((:tuple-path (0 1))) :unknown)
        (check-shapes '((:tuple-path (0)) (:tuple-path (9))) :unknown)
        (check-shapes '((:kind :missing-values :tuple-path (0))) :unknown)
        ;; An extension's unrelated diagnostic fields do not locate the failure.
        (check-shapes '((:kind :ambiguous :tuple-path (0))) :same)
        (check-shapes '((:tuple-path (0) :expected :a :expected :b)) :same)
        (setf *behavior* nil)
        (check-shapes '((:kind :missing-values :kind :type-mismatch)) :unknown)
        (check-shapes '((:kind :type-mismatch :kind :missing-values)) :unknown)
        (setf *behavior* '(:bad :bad))
        ;; Positions form a set even when stored diagnostics list them in a different order.
        (check-shapes '((:tuple-path (1)) (:tuple-path (0)) (:tuple-path (1))) :same)))))

(deftest recheck-identifies-the-fixed-arity-clause
  (let ((*registry* (make-hash-table-registry)) (*behavior* nil) (*calls* 0))
    (cl-spec:defspec-function clause-target (:args) (:returns (values integer)))
    (let ((artifact (make-counterexample-artifact (check-function 'clause-target :trials 1))))
      (setf *behavior* '(1 2))
      (ok (equal '(:different-failure :same) (check-saved-clauses artifact)))
      (setf *behavior* '(:bad))
      (ok (equal '(:different-failure :different) (check-saved-clauses artifact))))))

(deftest recheck-verifies-saved-arity-against-the-declaration
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(1)) (*calls* 0))
    (cl-spec:defspec-function clause-target (:args) (:returns (values)))
    (let ((artifact (make-counterexample-artifact
                     (check-function 'clause-target :trials 1 :seed 222) :selection :original)))
      (ok (equal '(:same-failure :same) (check-saved-clauses artifact)))
      (dolist (shape '((:kind :missing-values)
                       (:kind :missing-values :expected-length 0)
                       (:kind :extra-values :expected-length 2)
                       (:kind :extra-values :expected-length nil)
                       (:kind :extra-values :expected-length 0 :expected-length 1)
                       (:kind :extra-values :expected (:values (:type integer)))))
        (ok (eq :unknown (recheck-original-return-shape artifact shape)) (princ-to-string shape)))
      (ok (eq :same (recheck-original-return-shape artifact '(:kind :extra-values))))))
  (let ((*registry* (make-hash-table-registry)) (*behavior* '((nil))) (*calls* 0))
    (cl-spec:register-spec 'nested-values
                           (cl-spec/src/call-schema:normalize-return-declaration '(values integer)))
    (cl-spec:defspec-function clause-target (:args) (:returns (values (list-of nested-values))))
    (let ((artifact (make-counterexample-artifact
                     (check-function 'clause-target :trials 1 :seed 222) :selection :original)))
      (ok (eq :same (recheck-original-return-shape
                     artifact '(:tuple-path (0) :kind :missing-values :expected-length 1))))
      (ok (eq :unknown (recheck-original-return-shape
                        artifact '(:tuple-path (0) :kind :extra-values :expected-length 2)))))))

(deftest recheck-needs-a-recorded-post-index
  (let* ((*registry* (make-hash-table-registry)) (*behavior* :fixed) (*calls* 0) (*inputs* nil)
         (definition (contract *registry* :return-spec 'integer :postconditions '(nil)
                               :postcondition-function (lambda (value) (declare (ignore value))
                                                         nil)))
         (artifact (make-counterexample-artifact (check-function definition :trials 1))))
    (ok (equal '(:different-failure :unknown) (check-saved-clauses artifact)))))

(deftest recheck-resolves-the-saved-post-in-its-own-case
  (let ((*registry* (make-hash-table-registry)) (*behavior* '(1)) (*admit* t) (*calls* 0))
    (cl-spec:defspec-function clause-target
      (:args)
      (:cases
       (:short (:when *admit*) (:returns integer) (:post (evenp result)))
       (:long (:when (not *admit*)) (:returns integer) (:post t (evenp result))))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) nil) (:cleanup (context) nil)))
    (let* ((artifact (make-counterexample-artifact (cl-spec:check-fixture 'clause-target 0)))
           (data (cl-spec:counterexample-artifact-data artifact))
           (saved (getf data :original)))
      (setf *admit* nil)
      (flet ((check-location (signature expected)
               (setf (getf saved :signature) signature)
               (let* ((wire (cl-spec/src/utils/artifact-values:serialize-artifact-value data))
                      (recheck (recheck-counterexample (deserialize-counterexample-artifact wire)
                                                       :state-policy :fixture)))
                 (ok (eq :different-failure (getf recheck :status)))
                 (ok (eq expected (getf recheck :clause-match))))))
        (check-location '(:case :short :return-value :postcondition (:post-form 0)) :different)
        (check-location '(:case :short :return-value :postcondition (:post-form 1)) :unknown)
        (check-location '(:case :absent :return-value :postcondition (:post-form 0)) :unknown))
      (ok (= 4 *calls*)))))

(deftest recheck-selects-original-and-accepted-shrunk-inputs
  (let* ((registry (make-hash-table-registry)) (*behavior* :bad) (*calls* 0) (*inputs* nil)
         (definition (contract registry :argument-specs '((x (range integer 10 10000)))
                                        :return-spec 'integer))
         (result (check-function definition :trials 1 :seed 42 :registry registry))
         (original (trial-observation-arguments (property-result-failure-evidence result)))
         (shrunk (property-result-shrunk-evidence result)))
    (ok shrunk)
    (when shrunk
      (let ((reduced (trial-observation-arguments shrunk)))
        (ok (< (first reduced) (first original)))
        (setf *inputs* nil)
        (ok (eq :same-failure
                (recheck-status (make-counterexample-artifact result :selection :original) registry)))
        (ok (equal (list (first original)) *inputs*))
        (setf *inputs* nil)
        (ok (eq :same-failure
                (recheck-status (make-counterexample-artifact result :selection :shrunk) registry)))
        (ok (equal (list (first reduced)) *inputs*))))))

(deftest direct-recheck-never-invokes-replaced-generator
  (let* ((registry (make-hash-table-registry)) (*behavior* :bad) (*calls* 0) (*inputs* nil)
         (draws 0)
         (generator (make-instance 'custom-generator :name 'saved-arguments
                                  :source-form '(defgenerator saved-arguments () (list 25))
                                  :function (lambda () (incf draws) (list 25)))))
    (register-generator generator registry)
    (let* ((definition (contract registry :argument-specs '((x integer))
                                          :argument-generator 'saved-arguments
                                          :return-spec 'integer))
           (artifact (make-counterexample-artifact
                       (check-function definition :trials 1 :seed 42 :registry registry)))
           (draw-count draws)
           (calls *calls*))
      (reinitialize-instance generator
                              :source-form '(defgenerator saved-arguments () (list 25))
                              :function (lambda () (incf draws) (error "generator invoked")))
      (let ((*generator-backend* nil))
        (ok (eq :same-failure (recheck-status artifact registry))))
      (ok (= draw-count draws))
      (ok (= (1+ calls) *calls*)))))

(deftest recheck-distinguishes-new-error-type
  (let* ((registry (make-hash-table-registry)) (*behavior* :simple-error)
         (*calls* 0) (*inputs* nil)
         (definition (contract registry :argument-specs nil :return-spec 'integer))
         (artifact (make-counterexample-artifact
                     (check-function definition :trials 1 :seed 42 :registry registry))))
    (ok (eq :same-failure (recheck-status artifact registry)))
    (setf *behavior* :type-error)
    (ok (eq :different-failure (recheck-status artifact registry)))))

(deftest rechecks-a-historical-range-type-failure
  ;; The artifact was written by 358141c with the return type failure for 1/2.
  (let ((*registry* (make-hash-table-registry))
        (*generator-backend* nil))
    (cl-spec/src/dsl:defspec-function identity
      (:args (x (member 1/2)))
      (:returns (range integer 0 10)))
    (let* ((path (asdf:system-relative-pathname "cl-spec"
                                                "tests/fixtures/range-type-failure-v1.av1"))
           (artifact (deserialize-counterexample-artifact (uiop:read-file-string path)))
           (report (recheck-counterexample artifact :state-policy :stateless)))
      (ok (eq :same-failure (getf report :status)))
      (ok (equal '(:return-value :return-spec
                   ((:kind :type-failed :expected (:range :min 0 :max 10))))
                 (getf (getf report :failure) :signature))))))

(deftest recheck-precondition-refuses-without-target-call
  (let* ((registry (make-hash-table-registry)) (*behavior* :bad) (*calls* 0) (*inputs* nil)
         (*admit* t)
         (definition (contract registry :argument-specs '((x integer)) :return-spec 'integer
                                        :preconditions '(*admit*)
                                        :precondition-function
                                        (lambda (x) (declare (ignore x)) *admit*)))
         (artifact (make-counterexample-artifact
                     (check-function definition :trials 1 :seed 42 :registry registry)))
         (calls *calls*))
    (setf *admit* nil)
    (ok (eq :precondition-rejected (recheck-status artifact registry)))
    (ok (= calls *calls*))))

(deftest signals-recheck-observes-required-error
  (let* ((registry (make-hash-table-registry)) (*behavior* :fixed) (*calls* 0) (*inputs* nil)
         (definition (contract registry :argument-specs nil :signal-spec 'simple-error))
         (result (check-function definition :trials 1 :seed 42 :registry registry))
         (artifact (make-counterexample-artifact result)))
    (ok (eq :failed (property-result-status result)))
    (ok (eq :same-failure (recheck-status artifact registry)))
    (setf *behavior* :simple-error)
    (ok (eq :passed (recheck-status artifact registry)))
    (setf *behavior* :type-error)
    (let ((record (recheck-counterexample artifact :registry registry :state-policy :stateless)))
      (ok (eq :different-failure (getf record :status)))
      (ok (eq :same (getf record :clause-match))))))

(deftest returns-recheck-observes-target-repair
  (let* ((registry (make-hash-table-registry)) (*behavior* :bad) (*calls* 0) (*inputs* nil)
         (definition (contract registry :argument-specs '((x (range integer 10 100)))
                                        :return-spec 'integer))
         (result (check-function definition :trials 1 :seed 42 :registry registry))
         (artifact (deserialize-counterexample-artifact
                     (serialize-counterexample-artifact (make-counterexample-artifact result))))
         (calls *calls*))
    (ok (eq :failed (property-result-status result)))
    (ok (eq :same-failure (recheck-status artifact registry)))
    (ok (= *calls* (1+ calls)))
    (setf *behavior* :fixed)
    (ok (eq :passed (recheck-status artifact registry)))
    (ok (= *calls* (+ calls 2)))))

(deftest recheck-preserves-the-callers-registry
  (let ((registry (make-hash-table-registry))
        (*registry* (make-hash-table-registry)))
    (cl-spec/src/dsl:defspec domain string)
    (let ((*registry* registry))
      (cl-spec/src/dsl:defspec domain (range integer 7 7))
      (cl-spec/src/dsl:defspec-function identity
        (:args (x domain)) (:returns domain) (:post (validp 'domain result))))
    (let ((run (check-function 'identity :trials 1 :seed 25 :registry registry))
          (direct (check-call 'identity '(7) :registry registry)))
      (ok (eq :failed (property-result-status run)))
      (ok (eq :failed (call-check-result-status direct)))
      (ok (eq :same-failure (recheck-status (make-counterexample-artifact run) registry))))))

(deftest an-errored-run-without-a-trial-failure-is-refused-as-a-run-error
  ;; Generation exhausts its budget before any trial: the run ends in :ERROR
  ;; with nothing to save, which is not the same as a run in which nothing failed.
  (let* ((registry (make-hash-table-registry)) (*behavior* :fixed) (*calls* 0) (*inputs* nil)
         (definition (contract registry
                               :argument-specs '((x (and (range integer 0 10)
                                                         (satisfies minusp))))
                               :return-spec 'integer))
         (result (check-function definition :trials 3 :seed 42 :registry registry)))
    (ok (eq :error (property-result-status result)))
    (ok (null (property-result-failure-evidence result)))
    (ok (eq :run-error
            (handler-case (progn (make-counterexample-artifact result) nil)
              (invalid-counterexample-artifact (condition)
                (invalid-counterexample-artifact-reason condition)))))))

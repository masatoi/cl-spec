;;;; tests/self-specs/registry-test.lisp

(defpackage #:cl-spec/tests/self-specs/registry-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok #:testing)
  (:import-from #:cl-spec/specs #:register-specifications)
  (:import-from #:cl-spec/main
                #:*registry*
                #:check-fixture
                #:check-function
                #:deserialize-counterexample-artifact
                #:find-function-spec
                #:find-spec
                #:fixture-check-data
                #:function-check-result-case-report
                #:function-spec-argument-schema
                #:function-spec-data
                #:hash-table-registry
                #:make-counterexample-artifact
                #:make-hash-table-registry
                #:properties-for
                #:properties-with-tag
                #:property-result-rejected
                #:property-result-status
                #:property-result-trials
                #:recheck-counterexample
                #:registry-register-property
                #:serialize-counterexample-artifact
                #:validp)
  (:import-from #:cl-spec/self-spec-fixtures
                #:*registry-constructor*
                #:*scripted-registration-scenarios*
                #:registration-scenario
                #:registration-scenario-state-p
                #:self-registration-name)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/self-specs/registry-test)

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

(deftest keyword-registry-is-covered-by-self-specification
  (let ((*registry* (make-hash-table-registry)))
    (cl-spec/specs:register-specifications)
    (ok (find-function-spec 'cl-spec:definition-digest))
    (ok (eq :passed
            (property-result-status
             (check-function 'cl-spec:definition-digest :trials 50 :seed 42))))))

(deftest optional-registry-is-covered-by-self-specification
  (let ((*registry* (make-hash-table-registry)))
    (cl-spec/specs:register-specifications)
    (ok (find-function-spec 'cl-spec:find-spec))
    (ok (eq :passed
            (property-result-status
             (check-function 'cl-spec:find-spec :trials 50 :seed 42))))))

(deftest multiple-values-are-covered-by-self-specifications
  (let ((*registry* (make-hash-table-registry)))
    (cl-spec/specs:register-specifications)
    (dolist (entry '((cl-spec:find-spec 2) (cl-spec:definition-digest 3)))
      (let* ((contract (find-function-spec (first entry)))
             (schema (cl-spec:function-spec-return-spec contract)))
        (ok (eq :values (cl-spec:spec-kind schema)))
        (ok (= (second entry) (length (cl-spec:spec-children schema))))
        (ok (= (second entry) (length (cl-spec:function-spec-post-value-variables contract))))
        (ok (eq :passed (property-result-status
                         (check-function contract :trials 50 :seed 42))))))))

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

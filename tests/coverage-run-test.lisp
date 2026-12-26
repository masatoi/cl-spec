;;;; tests/coverage-run-test.lisp
(defpackage #:cl-spec/tests/coverage-run-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok)
  (:import-from #:cl-spec/main)
  (:import-from #:cl-spec/src/coverage #:coverage-data)
  (:import-from #:cl-spec/src/backends/check-it)
  (:import-from #:cl-spec/tests/coverage-direct-test #:count-bucket))
(in-package #:cl-spec/tests/coverage-run-test)

(defclass inherited-coverage-backend (cl-spec/src/backends/check-it::check-it-backend) ())

(defclass legacy-coverage-backend () ())

(defmethod cl-spec/src/generator:run-generated-test
    ((backend legacy-coverage-backend) property &key options)
  (declare (ignore backend))
  (cl-spec/src/execution:begin-trial-report property)
  (dotimes (i (getf options :trials))
    (cl-spec/src/execution:note-trial-outcome
     property (cl-spec:observe-trial property (list (list :memo i)))))
  ;; A shrink-like observation is deliberately not an ordinary trial report.
  (cl-spec:observe-trial property (list (list :memo 99)))
  (list :status :passed :trials (getf options :trials) :rejected 0))

(defclass incomplete-backend () ())

(defclass silent-coverage-backend (incomplete-backend) ())

(defmethod cl-spec/src/coverage:backend-coverage-protocol ((backend silent-coverage-backend))
  nil)

(defmethod cl-spec/src/generator:run-generated-test
    ((backend incomplete-backend) property &key options)
  (declare (ignore backend property))
  (list :status :passed :trials (getf options :trials) :rejected 0))

(defmethod cl-spec/src/coverage:backend-coverage-protocol ((backend incomplete-backend))
  :coverage-v1)

(deftest legacy-inherited-backend-keeps-core-coverage
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (cl-spec:*generator-backend* (make-instance 'inherited-coverage-backend)))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer))))) (:returns t))
    (let* ((result (cl-spec:check-function 'identity :trials 2 :seed 1
                     :options '(:coverage (:mode :observe))))
           (report (coverage-data result)))
      (ok (= 2 (getf report :trials)))
      (ok (eq :complete (getf report :collection))))))

(deftest legacy-inherited-backend-does-not-claim-domain-zero
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (cl-spec:*generator-backend* (make-instance 'inherited-coverage-backend)))
    (cl-spec:defspec-function list
      (:args &optional (payload (plist (:optional (:memo integer))))) (:returns t))
    (let* ((result (cl-spec:check-function 'list :trials 2 :seed 1
                     :options '(:coverage (:mode :observe))))
           (report (coverage-data result))
           (stage (find :domain-valid (getf (first (getf report :dimensions)) :stages)
                        :key (lambda (row) (getf row :stage)))))
      (ok (eq :not-collected (getf stage :availability)))
      (ok (not (getf stage :buckets))))))

(deftest legacy-backend-preserves-core-observations
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (cl-spec:*generator-backend* (make-instance 'legacy-coverage-backend)))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer))))) (:returns t))
    (let* ((result (cl-spec:check-function 'identity :trials 2 :seed 1
                     :options '(:coverage (:mode :observe))))
           (report (coverage-data result))
           (generated (find :generated (getf (first (getf report :dimensions)) :stages)
                            :key (lambda (row) (getf row :stage)))))
      (ok (= 2 (getf report :trials 0)))
      (ok (= 2 (or (count-bucket report :field-presence :checked :present) 0)))
      (ok (eq :not-collected (getf generated :availability)))
      (ok (not (getf generated :buckets))))))

(deftest legacy-unreported-trials-remain-partial-and-unknown
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (cl-spec:*generator-backend* (make-instance 'silent-coverage-backend)))
    (cl-spec:defproperty silent ((payload (plist (:optional (:memo (range integer 0 2))))))
      (:trials (:normal 2)) (listp payload))
    (let* ((result (cl-spec:run-property 'silent :seed 1
                     :options '(:coverage (:mode :observe))))
           (report (coverage-data result)))
      (ok (eq :partial (getf report :collection)))
      (ok (= 0 (getf report :trials)))
      (let ((limitations (getf (cl-spec:evidence-summary result) :limitations)))
        (ok (member :no-optional-field-coverage limitations))
        (ok (member :no-boundary-coverage limitations))
        (ok (not (member :partial-optional-field-coverage limitations)))
        (ok (not (member :partial-boundary-coverage limitations))))
      (dolist (dimension (getf report :dimensions))
        (dolist (stage (getf dimension :stages))
          (ok (eq :not-collected (getf stage :availability)))
          (ok (not (getf stage :buckets))))))))

(defclass partial-integer-backend () ())

(defmethod cl-spec/src/generator:run-generated-test
    ((backend partial-integer-backend) property &key options)
  (declare (ignore backend options))
  (cl-spec/src/execution:begin-trial-report property)
  (cl-spec/src/execution:note-trial-outcome property (cl-spec:observe-trial property '(1)))
  ;; This legacy backend ran two trials and reported only the first observation.
  (cl-spec:observe-trial property '(-1))
  (list :status :passed :trials 2 :rejected 0))

(deftest sign-limitations-and-summary-distinguish-absent-partial-and-unmeasured
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function identity (:args (x integer)) (:returns integer))
    (dolist (options '(nil (:mode :observe)))
      (let* ((call (cl-spec:check-call 'identity '(1) :coverage options))
             (limitations (getf (cl-spec:evidence-summary call) :limitations)))
        (ok (not (member :no-sign-coverage limitations)))
        (ok (not (member :partial-sign-coverage limitations)))))
    (cl-spec:defspec-function identity (:args (x (range integer -1 1))) (:returns integer))
    (flet ((run (name)
             (let ((cl-spec:*generator-backend* (make-instance name)))
               (cl-spec:check-function 'identity :trials 2 :seed 1
                 :options '(:coverage (:mode :observe))))))
      (let* ((result (run 'partial-integer-backend))
             (report (coverage-data result))
             (line (cl-spec:format-check-summary result)))
        (ok (eq :partial (getf report :collection)))
        (ok (= 1 (getf report :trials)))
        (ok (member :partial-sign-coverage (getf (cl-spec:evidence-summary result) :limitations)))
        (ok (search "X checked (partial) lower 0 upper 1 interior 0" line))
        (ok (search "X checked (partial) negative 0 zero 0 positive 1" line)))
      (let ((result (run 'silent-coverage-backend)))
        (ok (member :no-sign-coverage (getf (cl-spec:evidence-summary result) :limitations)))
        (ok (search "X checked numeric-sign unknown" (cl-spec:format-check-summary result)))))))

(deftest participating-backend-must-complete-coverage
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (cl-spec:*generator-backend* (make-instance 'incomplete-backend)))
    (cl-spec:defproperty incomplete ((payload (plist (:optional (:memo integer)))))
      (:trials (:normal 1)) t)
    (ok (handler-case
            (progn (cl-spec:run-property 'incomplete :seed 1
                     :options '(:coverage (:mode :observe))) nil)
          (cl-spec:invalid-backend-result () t)))))

(deftest collector-rejects-duplicate-buckets-before-counting
  (let* ((row (list :id :test :stages
                   (list (list :stage :checked :availability :collected
                               :observed-trials 0 :unknown-trials 0
                               :not-applicable-trials 0 :buckets (list (list :present 0))))))
         (context (cl-spec/src/coverage-report::make-coverage-context
                   :schema '(:dimensions ((:buckets (:present)))) :rows (list row)))
         (trial (cl-spec/src/coverage-report::make-coverage-trial
                 :owner context :captured-p t :hits '((:present :present)) :stages '(:checked))))
    (ok (handler-case
            (progn (cl-spec/src/coverage-report::collect-coverage-trial context trial) nil)
          (cl-spec:invalid-backend-result () t)))
    (ok (= 0 (cl-spec/src/coverage-report::coverage-context-trials context)))
    (ok (= 0 (getf (first (getf row :stages)) :observed-trials)))))

(deftest observe-does-not-change-seeded-inputs
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (seen nil))
    (cl-spec:defproperty probe ((payload (plist (:optional (:memo integer)))))
      (:trials (:normal 10)) (push (copy-list payload) seen) t)
    (cl-spec:run-property 'probe :seed 42)
    (let ((baseline seen))
      (setf seen nil)
      (let* ((result (cl-spec:run-property 'probe :seed 42
                        :options '(:coverage (:mode :observe))))
             (report (coverage-data result)))
        (ok (equal baseline seen))
        (ok (= 10 (getf report :trials)))
        (ok (= 10 (+ (count-bucket report :field-presence :checked :present)
                     (count-bucket report :field-presence :checked :absent))))))))

#+sbcl
(deftest infinite-field-boundaries-preserve-seeded-observation
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (seen nil))
    (cl-spec:defproperty infinite-fields
        ((payload (plist
                   (:required (:negative (range integer #.sb-ext:double-float-negative-infinity 4))
                              (:positive (range integer -4 #.sb-ext:double-float-positive-infinity))
                              (:finite (range integer 1/2 5/2)))
                   (:closed t))))
      (:trials (:normal 4)) (push payload seen))
    (let ((baseline (cl-spec:run-property 'infinite-fields :seed 1))
          (inputs seen))
      (setf seen nil)
      (let* ((schema (cl-spec:coverage-schema (cl-spec:find-property 'infinite-fields)))
             (result (cl-spec:run-property 'infinite-fields :seed 1
                      :options '(:coverage (:mode :observe))))
             (report (coverage-data result)))
        (ok (eq :passed (cl-spec:property-result-status baseline)))
        (ok (eq :passed (cl-spec:property-result-status result)))
        (ok (equal inputs seen))
        (ok (eq :partial (getf schema :discovery)))
        (ok (equal '((:path (payload :negative) :reason :unsupported-boundary)
                     (:path (payload :positive) :reason :unsupported-boundary))
                   (getf schema :unexpanded)))
        (ok (= 4 (+ (count-bucket report :numeric-boundary :checked :lower)
                    (count-bucket report :numeric-boundary :checked :upper))))))))

(deftest nested-rechecks-leave-the-enclosing-coverage-trial-intact
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defproperty false-property () (:trials (:normal 1)) nil)
    (cl-spec:defspec-function identity
      (:args (x integer)) (:returns string)
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe integer))
                (:setup (context) (declare (ignore context)) (list recipe))
                (:cleanup (context) (declare (ignore context recipe)))))
    (let ((stateless (cl-spec:make-counterexample-artifact
                      (cl-spec:run-property 'false-property :seed 1)))
          (fixture (cl-spec:make-counterexample-artifact (cl-spec:check-fixture 'identity 1))))
      (cl-spec:defproperty check-saved-inputs ((payload (plist (:optional (:memo integer)))))
        (:trials (:normal 1))
        (declare (ignore payload))
        (and (eq :same-failure (getf (cl-spec:recheck-counterexample stateless
                                      :state-policy :stateless) :status))
             (eq :same-failure (getf (cl-spec:recheck-counterexample fixture
                                      :state-policy :fixture) :status))))
      (let* ((baseline (cl-spec:run-property 'check-saved-inputs :seed 1))
             (observed (cl-spec:run-property 'check-saved-inputs :seed 1
                        :options '(:coverage (:mode :observe))))
             (report (coverage-data observed)))
        (ok (eq :passed (cl-spec:property-result-status baseline)))
        (ok (eq :passed (cl-spec:property-result-status observed)))
        (ok (= 1 (getf report :trials)))
        (ok (= 1 (+ (count-bucket report :field-presence :checked :present)
                    (count-bucket report :field-presence :checked :absent))))))))

(defvar *coverage-predicate-calls* 0)

(defun counted-integer-p (value)
  (incf *coverage-predicate-calls*)
  (integerp value))

(deftest coverage-does-not-repeat-domain-predicates
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (*coverage-predicate-calls* 0))
    (cl-spec:defspec checked-integer (and integer (satisfies counted-integer-p)))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:required (:n checked-integer))))) (:returns t))
    (cl-spec:check-function 'identity :trials 5 :seed 42)
    (let ((baseline *coverage-predicate-calls*))
      (setf *coverage-predicate-calls* 0)
      (cl-spec:check-function 'identity :trials 5 :seed 42
        :options '(:coverage (:mode :observe)))
      (ok (plusp baseline))
      (ok (= baseline *coverage-predicate-calls*)))))

(deftest rest-generation-reports-existing-domain-validation
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (*coverage-predicate-calls* 0))
    (cl-spec:defspec-function list
      (:args &rest (tail (plist (:required (:n (and integer (satisfies counted-integer-p))))
                               (:optional (:memo integer)))))
      (:returns t))
    (cl-spec:check-function 'list :trials 3 :seed 1)
    (let ((baseline *coverage-predicate-calls*))
      (setf *coverage-predicate-calls* 0)
      (let* ((result (cl-spec:check-function 'list :trials 3 :seed 1
                       :options '(:coverage (:mode :observe))))
             (report (coverage-data result)))
        (ok (= baseline *coverage-predicate-calls*))
        (ok (= 3 (+ (or (count-bucket report :field-presence :domain-valid :present) 0)
                    (or (count-bucket report :field-presence :domain-valid :absent) 0))))))))

(deftest generated-coverage-excludes-pre-rejections-and-shrinking
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer))))) (:pre nil) (:returns t))
    (let ((report (coverage-data (cl-spec:check-function 'identity :trials 5 :seed 2
                                  :options '(:coverage (:mode :observe))))))
      (ok (= 5 (getf report :trials)))
      (ok (= 0 (count-bucket report :field-presence :checked :present))))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer))))) (:returns integer))
    (let ((report (coverage-data (cl-spec:check-function 'identity :trials 5 :seed 2
                                  :options '(:coverage (:mode :observe))))))
      (ok (= 1 (getf report :trials)))
      (ok (= 1 (+ (count-bucket report :field-presence :checked :present)
                  (count-bucket report :field-presence :checked :absent)))))))

(deftest exercise-plans-basic-plist-buckets
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (seen nil))
    (cl-spec:defproperty planned
      ((payload (plist (:required (:n (range integer 1 3))) (:optional (:memo integer)))))
      (:trials (:normal 7)) (push (copy-list payload) seen) t)
    (let* ((result (cl-spec:run-property 'planned :seed 7
                     :options '(:coverage (:mode :exercise))))
           (report (coverage-data result)))
      (ok (some (lambda (p) (member :coverage-extra p)) seen))
      (ok (plusp (count-bucket report :field-presence :checked :absent)))
      (ok (plusp (count-bucket report :field-presence :checked :present)))
      (ok (plusp (count-bucket report :numeric-boundary :checked :lower)))
      (ok (plusp (count-bucket report :numeric-boundary :checked :upper)))
      (ok (getf report :plan))
      (ok (equal report (coverage-data (cl-spec:run-property 'planned :seed result)))))))

(deftest exercise-adds-an-extra-key-only-to-the-planned-argument
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (seen nil))
    (cl-spec:defspec open-record (plist))
    (cl-spec:defspec record-alias open-record)
    (cl-spec:defproperty two-records ((left record-alias) (right open-record))
      (:trials (:normal 4))
      (push (list left right) seen)
      t)
    (let* ((options '(:coverage (:mode :exercise)))
           (result (cl-spec:run-property 'two-records :seed 1 :options options))
           (draws (reverse seen)))
      (ok (equal '(((:coverage-extra nil) nil) (nil nil)
                   (nil (:coverage-extra nil)) (nil nil))
                 draws))
      (setf seen nil)
      (ok (equal (coverage-data result)
                 (coverage-data (cl-spec:run-property 'two-records :seed result))))
      (ok (equal draws (reverse seen))))))

(deftest nested-fixture-recipes-have-their-own-generation-environment
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (recipes nil) (statuses nil) (draws nil))
    (cl-spec:defspec-function identity
      (:args (x t)) (:returns t)
      (:fixture (:isolation :fresh) (:version 1) (:recipe (payload (plist (:closed t))))
                (:setup (ctx) (declare (ignore ctx)) (push payload recipes) (list payload))
                (:cleanup (ctx) (declare (ignore ctx)) nil)))
    (cl-spec:defgenerator run-inner-fixture ()
      (let ((result (cl-spec:check-function 'identity :seed 7 :trials 1)))
        (push (cl-spec:property-result-status result) statuses))
      1)
    (cl-spec:defspec trigger integer (:generator run-inner-fixture))
    (cl-spec:defproperty outer-records ((payload (plist)) (x trigger))
      (:trials (:normal 2)) (push payload draws) (integerp x))
    (let ((result (cl-spec:run-property 'outer-records :seed 1
                                       :options '(:coverage (:mode :exercise)))))
      (ok (eq :passed (cl-spec:property-result-status result)))
      (ok (equal '((:coverage-extra nil) nil) (reverse draws)))
      (ok (equal '(:passed :passed) statuses))
      (ok (equal '(nil nil) recipes)))))

(deftest exercise-reaches-nested-optional-field
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defproperty nested
      ((payload (plist (:optional (:child (plist (:optional (:n (range integer 1 3)))
                                                 (:closed t))))
                       (:closed t))))
      (:trials (:normal 7)) (listp payload))
    (let* ((result (cl-spec:run-property 'nested :seed 5
                     :options '(:coverage (:mode :exercise))))
           (report (coverage-data result)))
      (ok (eq :passed (cl-spec:property-result-status result)))
      (dolist (bucket '(:lower :upper :interior))
        (ok (plusp (count-bucket report :numeric-boundary :checked bucket)))))))

(deftest shared-and-inline-sibling-fields-exercise-the-same-inputs
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (seen nil))
    (cl-spec:defspec leaf (plist (:optional (:n (range integer 1 5))) (:closed t)))
    (cl-spec:defproperty named-siblings
        ((p (plist (:required (:left leaf) (:right leaf)) (:closed t))))
      (:trials (:normal 10)) (push p seen) t)
    (cl-spec:defproperty inline-siblings
        ((p (plist (:required (:left (plist (:optional (:n (range integer 1 5))) (:closed t)))
                              (:right (plist (:optional (:n (range integer 1 5))) (:closed t))))
                   (:closed t))))
      (:trials (:normal 10)) (push p seen) t)
    (flet ((draws (name mode seed)
             (setf seen nil)
             (cl-spec:run-property name :seed seed :options (list :coverage (list :mode mode)))
             (reverse seen)))
      (dolist (mode '(:observe :exercise))
        (dolist (seed '(1 7))
          (let ((inline (draws 'inline-siblings mode seed)))
            (ok (= 10 (length inline)))
            (ok (equal inline (draws 'named-siblings mode seed)))))))))

(deftest exercise-resolves-named-field-boundaries
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec small-integer (range integer 1 3))
    (cl-spec:defspec aliased-integer small-integer)
    (cl-spec:defproperty named-boundary
      ((payload (plist (:required (:n aliased-integer)) (:closed t))))
      (:trials (:normal 3)) (listp payload))
    (let* ((result (cl-spec:run-property 'named-boundary :seed 1
                     :options '(:coverage (:mode :exercise))))
           (report (coverage-data result)))
      (dolist (bucket '(:lower :upper :interior))
        (ok (= 1 (or (count-bucket report :numeric-boundary :checked bucket) 0)))))
    (cl-spec:defgenerator fixed-middle () 2)
    (cl-spec:defspec small-integer (range integer 1 3) (:generator fixed-middle))
    (let* ((result (cl-spec:run-property 'named-boundary :seed 1
                     :options '(:coverage (:mode :exercise))))
           (report (coverage-data result)))
      (ok (= 3 (or (count-bucket report :numeric-boundary :checked :interior) 0)))
      (ok (every (lambda (entry) (eq :unsupported (getf entry :status)))
                 (getf (getf report :plan) :entries))))))

(deftest exercise-does-not-promise-optional-argument-targeting
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (flet ((check ()
             (let* ((result (cl-spec:check-function 'list :trials 3 :seed 1
                              :options '(:coverage (:mode :exercise))))
                    (report (coverage-data result)))
               (ok (getf (getf report :plan) :entries))
               (ok (every (lambda (entry) (eq :unsupported (getf entry :status)))
                          (getf (getf report :plan) :entries))))))
      (cl-spec:defspec-function list
        (:args &optional (payload (plist (:optional (:n (range integer 1 3))))))
        (:returns t))
      (check)
      (cl-spec:defspec-function list
        (:args &key ((:payload payload) (plist (:optional (:n (range integer 1 3))))))
        (:returns t))
      (check))))

(deftest exercise-boundary-failure-shrinks-from-forced-value
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defproperty boundary-failure
      ((payload (plist (:required (:n (range integer -4 4))) (:closed t))))
      (:trials (:normal 3)) (declare (ignore payload)) nil)
    (let ((result (cl-spec:run-property 'boundary-failure :seed 1
                    :options '(:coverage (:mode :exercise)))))
      (ok (eq :failed (cl-spec:property-result-status result)))
      (ok (equal '(payload (:n -4)) (cl-spec:property-result-counterexample result)))
      (ok (equal '(payload (:n 0)) (cl-spec:property-result-shrunk-counterexample result)))
      (ok (= 1 (getf (coverage-data result) :trials))))))

(deftest extra-key-pool-collisions-never-produce-duplicate-keys
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)) (seen nil))
    (cl-spec:defproperty collisions
      ((payload (plist (:required (:coverage-extra integer)) (:optional (:memo integer)))))
      (:trials (:normal 5)) (push payload seen) t)
    (let ((data (coverage-data (cl-spec:run-property 'collisions :seed 4
                                :options '(:coverage (:mode :exercise
                                                      :extra-keys (:coverage-extra)))))))
      (ok (every (lambda (p) (= 1 (count :coverage-extra p))) seen))
      (ok (= 0 (count-bucket data :extra-key-presence :generated :present)))
      (ok (eq :unsupported
              (getf (first (getf (getf data :plan) :entries)) :status))))))

(deftest zero-budget-and-short-plan-report-unattempted-work
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer))))) (:returns t))
    (dolist (budget '(0 1))
      (let* ((result (cl-spec:check-function
                      'identity :trials budget :seed 5
                      :options '(:coverage (:mode :exercise))))
             (data (coverage-data result))
             (entries (getf (getf data :plan) :entries)))
        (ok (= budget (getf data :trials)))
        (ok (some (lambda (e) (eq :pending (getf e :status))) entries))
        (ok (= budget (+ (count-bucket data :field-presence :generated :present)
                         (count-bucket data :field-presence :generated :absent))))))))

(deftest custom-whole-generators-are-observed-but-never-targeted
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator whole () (list (list :memo 7)))
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer)))))
      (:args-generator whole) (:returns t))
    (let* ((data (coverage-data (cl-spec:check-function 'identity :trials 2 :seed 1
                                 :options '(:coverage (:mode :exercise)))))
           (capabilities (getf data :capabilities)))
      (ok (= 2 (count-bucket data :field-presence :checked :present)))
      (ok (every (lambda (d)
                   (every (lambda (b) (not (eq :supported (getf b :targeting))))
                          (getf d :buckets))) capabilities)))))

(deftest malformed-whole-arguments-retain-validation-error
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator malformed-whole () nil)
    (cl-spec:defspec-function identity
      (:args (payload (plist (:optional (:memo integer)))))
      (:args-generator malformed-whole) (:returns t))
    (dolist (options '(nil (:coverage (:mode :observe)) (:coverage (:mode :exercise))))
      (ok (handler-case
              (progn (cl-spec:check-function 'identity :trials 1 :seed 1 :options options) nil)
            (cl-spec:invalid-generated-arguments () t)
            (error () nil))))))

(deftest independent-property-bindings-report-domain-admission
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defproperty plain ((payload (plist (:optional (:memo integer)))))
      (:trials (:normal 1)) t)
    (let* ((data (coverage-data (cl-spec:run-property 'plain :seed 1
                                :options '(:coverage (:mode :observe)))))
           (row (find :domain-valid (getf (first (getf data :dimensions)) :stages)
                      :key (lambda (s) (getf s :stage)))))
      (ok (eq :collected (getf row :availability)))
      (ok (eql 1 (getf row :observed-trials)))
      (ok (= 1 (+ (count-bucket data :field-presence :domain-valid :present)
                  (count-bucket data :field-presence :domain-valid :absent)))))))

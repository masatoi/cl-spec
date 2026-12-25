;;;; tests/generator-test.lisp

(defpackage #:cl-spec/tests/generator-test
  (:use #:cl)
  (:import-from #:rove
                #:deftest #:testing #:ok #:signals)
  (:import-from #:cl-spec/src/conditions
                #:no-generator-backend
                #:generator-unavailable)
  (:import-from #:cl-spec/src/generator
                #:*generator-backend*
                #:current-generator-backend
                #:compile-generator
                #:generate-value
                #:run-generated-test
                #:generator-for
                #:sample
                #:backend-default-trials)
  (:import-from #:cl-spec/src/backends/check-it)
  (:import-from #:cl-spec/src/registry
                #:*registry*
                #:make-hash-table-registry
                #:registry-register-spec
                #:registry-register-generator)
  (:import-from #:cl-spec/src/generator-definition
                #:custom-generator)
  (:import-from #:cl-spec/src/normalize
                #:normalize-spec-form)
  (:import-from #:cl-spec/src/validator
                #:validp))

(in-package #:cl-spec/tests/generator-test)

(deftest backend-protocol-is-generic
  (testing "the three backend operations are generic functions"
    (ok (typep #'compile-generator 'generic-function))
    (ok (typep #'generate-value 'generic-function))
    (ok (typep #'run-generated-test 'generic-function))))

(deftest missing-backend-is-reported
  (testing "CURRENT-GENERATOR-BACKEND signals when no backend is installed"
    (let ((*generator-backend* nil))
      (ok (signals (current-generator-backend) 'no-generator-backend)))))

(deftest installed-backend-is-returned
  (testing "CURRENT-GENERATOR-BACKEND returns whatever is bound"
    (let ((*generator-backend* :fake-backend))
      (ok (eq :fake-backend (current-generator-backend))))))

(deftest sample-produces-values-the-spec-admits
  (let ((registry (make-hash-table-registry)))
    (registry-register-spec registry 'positive-integer
                            (normalize-spec-form '(and integer (range 1 *))
                                                 :name 'positive-integer))
    (testing "SAMPLE returns COUNT values"
      (ok (= 10 (length (sample 'positive-integer :registry registry))))
      (ok (= 3 (length (sample 'positive-integer :count 3 :registry registry)))))
    (testing "every sampled value satisfies the spec"
      (ok (every (lambda (value) (validp 'positive-integer value :registry registry))
                 (sample 'positive-integer :count 50 :registry registry))))
    (testing "the same seed reproduces the same sample"
      (ok (equal (sample 'positive-integer :count 20 :seed 4242 :registry registry)
                 (sample 'positive-integer :count 20 :seed 4242 :registry registry))))
    (testing "GENERATOR-FOR returns something GENERATE-VALUE accepts"
      (let ((generator (generator-for 'positive-integer :registry registry)))
        (ok (validp 'positive-integer
                    (generate-value (current-generator-backend) generator)
                    :registry registry)))))
  (let ((registry (make-hash-table-registry)))
    (registry-register-spec registry 'wide
                            (normalize-spec-form '(range integer 20 100) :name 'wide))
    (testing "a range wider than check-it's default size is still respected"
      (ok (every (lambda (value) (<= 20 value 100))
                 (sample 'wide :count 50 :registry registry))))))

(deftest integer-ranges-with-fractional-bounds-draw-the-integers-between-them
  (flet ((draws (form)
           (let ((spec (normalize-spec-form form)))
             (values (sample spec :count 100 :seed 44) spec))))
    (testing "rational and float endpoints admit only the integers between them"
      (dolist (case '(((range integer 1/2 7/2) 1 3)
                      ((range integer 0.5 2.5) 1 2)
                      ((range integer -7/2 -1/2) -3 -1)))
        (destructuring-bind (form low high) case
          (multiple-value-bind (values spec) (draws form)
            (ok (every #'integerp values))
            (ok (every (lambda (value) (<= low value high)) values))
            (ok (every (lambda (value) (validp spec value)) values))
            (ok (and (member low values) (member high values)))))))
    (testing "one fractional endpoint is rounded the same way"
      (ok (every (lambda (value) (and (integerp value) (>= value 1)))
                 (draws '(range integer 1/2 *))))
      (ok (every (lambda (value) (and (integerp value) (<= value 3)))
                 (draws '(range integer * 7/2)))))
    (testing "an AND that folds to a fractional integer range is rounded too"
      (multiple-value-bind (values spec) (draws '(and integer (range 1/2 7/2)))
        (ok (every #'integerp values))
        (ok (every (lambda (value) (validp spec value)) values))))
    (testing "an interval with no integer in it cannot be generated"
      (ok (signals (sample (normalize-spec-form '(range integer 1/2 2/3)) :count 1)
                   'generator-unavailable)))
    (testing "an inverted real interval is refused the same way"
      (ok (signals (sample (normalize-spec-form '(range real 5 1)) :count 1)
                   'generator-unavailable)))))

(deftest the-backend-supplies-a-default-trial-count
  (testing "BACKEND-DEFAULT-TRIALS is a positive integer read from check-it"
    (let ((trials (backend-default-trials (current-generator-backend))))
      (ok (integerp trials))
      (ok (plusp trials))))
  (testing "it is read live rather than snapshotted at load time"
    (ok (= 7 (let ((check-it:*num-trials* 7))
               (backend-default-trials (current-generator-backend)))))))

(deftest a-custom-generator-is-what-the-backend-draws-from
  (let ((registry (make-hash-table-registry)))
    (registry-register-generator
     registry 'even-only
     (make-instance 'custom-generator
                    :name 'even-only
                    :function (lambda () (* 2 (random 5)))))
    (registry-register-spec registry 'even-number
                            (normalize-spec-form '(and integer (range 0 8))
                                                 :name 'even-number
                                                 :generator 'even-only))
    (testing "the values come from the generator rather than from the DSL"
      ;; The spec admits odd numbers too, so twenty even values in a row is the
      ;; generator's doing: at 1/2 each, the DSL would need about a million runs
      ;; to produce that by chance.
      (let ((values (sample 'even-number :count 20 :seed 11 :registry registry)))
        (ok (every #'evenp values))))
    (testing "a spec naming a generator that is not registered says so"
      (registry-register-spec registry 'orphan
                              (normalize-spec-form 'integer :name 'orphan
                                                   :generator 'not-registered))
      (ok (signals (sample 'orphan :count 1 :registry registry)
                   'generator-unavailable)))))

(deftest generator-for-resolves-the-whole-spec-in-the-selected-registry
  (let* ((caller (make-hash-table-registry))
         (*registry* caller)
         (owner (make-hash-table-registry))
         (other (make-hash-table-registry))
         (seen nil))
    (flet ((install (registry value)
             (registry-register-spec registry 'inner
                                     (normalize-spec-form `(member ,value) :name 'inner))
             (registry-register-generator
              registry 'draw
              (make-instance 'custom-generator :name 'draw
                             :function (lambda () (push *registry* seen) value)))))
      (install caller :caller)
      (install owner :owner)
      (install other :other))
    (registry-register-spec owner 'row (normalize-spec-form '(tuple inner) :name 'row))
    (registry-register-spec owner 'alias (normalize-spec-form 'inner :name 'alias))
    (registry-register-spec owner 'custom
                            (normalize-spec-form '(member :owner) :name 'custom :generator 'draw))
    (dolist (context (list nil '(:size 10) '(:registry nil) (list :registry owner)
                           (list :size 10 :registry other)))
      (let ((original (copy-list context)))
        (dolist (name '(row alias custom))
          (let* ((generator (generator-for name :registry owner :context context))
                 (value (generate-value (current-generator-backend) generator :seed 1)))
            (ok (validp name value :registry owner))))
        (ok (equal (list caller) seen))
        (setf seen nil)
        (ok (equal original context))))))

(defmethod compile-generator ((backend (eql :inspect-context)) spec &key context options)
  (declare (ignore spec))
  (list context options))

(deftest generator-for-forwards-a-private-context-and-the-original-options
  (let* ((*generator-backend* :inspect-context)
         (*registry* (make-hash-table-registry))
         (spec (normalize-spec-form 'integer))
         (context (list :extra 7 :registry (make-hash-table-registry)))
         (options '(:size 10))
         (compiled (generator-for spec :context context :options options)))
    (ok (not (eq context (first compiled))))
    (ok (eq *registry* (getf (first compiled) :registry)))
    (ok (eql 7 (getf (first compiled) :extra)))
    (ok (eq options (second compiled)))
    (ok (signals (generator-for spec :context '(:extra)) 'cl-spec:invalid-argument))
    (let ((cycle (list :extra 7)))
      (ok (signals (generator-for spec :context (nconc cycle cycle)) 'cl-spec:invalid-argument)))))

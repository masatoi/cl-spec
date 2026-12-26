;;;; tests/mutation-test.lisp

(defpackage #:cl-spec/tests/mutation-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok)
  (:import-from #:cl-spec/main)
  (:import-from #:cl-spec/mutation #:check-mutations #:target)
  (:import-from #:cl-spec/specs/mutation #:register-mutation-specifications)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/mutation-test)

(defun candidate-row (report id)
  (find id (getf report :rows) :key (lambda (row) (getf row :id))))

(defun column (report id mode)
  (getf (candidate-row report id) mode))

(defun verdict (report id mode)
  (getf (column report id mode) :verdict))

(defun reference (function)
  (list :id :baseline :role :reference :function function))

(defun mutant (id function witness signature)
  (list :id id :role :mutant :function function :witness witness :expected signature))

(defun post (position)
  (list :return-value :postcondition (list :post-form position)))

(defun absolute-implementations ()
  (list (reference #'abs)
        (list :id :max :role :alternative :function (lambda (x) (max x (- x))))
        (mutant :zero (constantly 0) '(-3) (post 0))
        (mutant :signed #'identity '(-3) (post 1))
        (list :id :same :role :equivalent :reason "Identical definition of ABS")))

(defun check-absolute (&rest options)
  (apply #'check-mutations :absolute (absolute-implementations)
         :revision "example-1" :examples '((-3) (0) (4)) options))

(deftest direct-comparison-records-which-clause-distinguishes-each-implementation
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (original (symbol-function 'target)))
    (cl-spec:defspec-function target
      (:args (x (range integer -20 20))) (:returns integer)
      (:post ((:square) (= (* result result) (* x x)))
             ((:nonnegative) (>= result 0))))
    (let* ((report (check-absolute))
           (signed (column report :signed :fixed))
           (recheck (getf signed :recheck))
           (counts (getf (getf report :counts) :fixed)))
      (ok (eq original (symbol-function 'target)))
      (ok (eq :absolute (getf report :contract)))
      (ok (equal "example-1" (getf report :revision)))
      (ok (getf report :definition-digest))
      (ok (getf report :definition-digest-complete))
      (ok (equal :nonnegative
                 (getf (second (getf (getf report :conditions) :post)) :name)))
      (ok (null (column report :signed :generated)))
      (ok (eq :accepted (verdict report :baseline :fixed)))
      (ok (eq :accepted (verdict report :max :fixed)))
      (ok (eq :detected (verdict report :zero :fixed)))
      (ok (= 2 (getf (column report :zero :fixed) :violations)))
      (ok (eq :detected (getf signed :verdict)))
      (ok (equal '(-3) (getf (getf signed :first) :arguments)))
      (ok (equal (post 1) (getf (getf signed :first) :signature)))
      (ok (eq :passed (getf (getf recheck :reference) :status)))
      (ok (equal (post 1) (getf (getf recheck :candidate) :signature)))
      (ok (eq :excluded (verdict report :same :fixed)))
      (ok (equal "Identical definition of ABS" (getf (candidate-row report :same) :reason)))
      (ok (= 2 (getf counts :detected)))
      (ok (= 1 (getf counts :excluded)))
      (ok (zerop (getf counts :inconclusive)))
      (ok (zerop (getf counts :investigate)))
      (ok (not (getf (candidate-row report :signed) :function))))))

(deftest generated-checks-recheck-the-original-with-the-candidates-own-signature
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer -20 20))) (:returns integer)
      (:post (= (* result result) (* x x)) (>= result 0)))
    (let ((report (check-absolute :trials 64 :seed 0)))
      (ok (eql 0 (getf report :seed)))
      (ok (eql 64 (getf report :trials)))
      (ok (= 64 (length (getf report :inputs))))
      (ok (equal (getf report :inputs) (getf (check-absolute :trials 64 :seed 0) :inputs)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :accepted (verdict report :max mode)))
        (ok (eq :excluded (verdict report :same mode)))
        (ok (eq :detected (verdict report :signed mode)))
        (ok (eq :detected (verdict report :zero mode))))
      (loop for id in '(:zero :signed) for index from 0
            for run = (column report id :generated)
            for common = (column report id :common)
            do (ok (= 64 (getf common :checked)))
               (ok (< (getf run :checked) (getf common :checked)))
               (ok (equal (getf common :first) (getf run :original)))
               (ok (equal (post index) (getf (getf run :original) :signature)))
               (ok (eq :passed (getf (getf (getf run :recheck) :reference) :status)))))))

(deftest setting-errors-never-call-the-implementation
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (calls 0))
    (cl-spec:defspec-function target (:args (x (range integer 0 10))) (:returns integer))
    (flet ((refused (candidates &rest settings)
             (handler-case
                 (progn
                   (apply #'check-mutations :f candidates
                          :examples '((2)) :revision "tests" settings)
                   nil)
               (cl-spec:invalid-argument (e)
                 (eq (cl-spec:invalid-argument-operator e) 'check-mutations)))))
      (let* ((base (reference (lambda (x) (incf calls) x)))
             (other (mutant :add #'1+ '(2) (post 0)))
             (valid (list base other)))
        (ok (refused nil))
        (ok (refused (list other base)))
        (ok (refused (list base base)))
        (ok (refused (list base (mutant :baseline #'1+ '(2) (post 0)))))
        (ok (refused (list base (mutant :none #'1+ '(2) nil))))
        (ok (refused (list base (mutant :invalid #'1+ '(3) (post 0)))))
        (ok (refused (list base (append other '(:id :duplicate)))))
        (ok (refused (list base (append other '(:unsupported t)))))
        (ok (refused (list base '(:id :excluded :role :equivalent))))
        (ok (refused (list base (mutant :invalid #'1+ '(2) '(:garbage)))))
        (ok (refused valid :sead 0))
        (ok (refused valid :seed 0 :seed 1 :trials 1))
        (ok (refused valid :trials 10))
        (ok (refused valid :trials 10 :seed nil))
        (ok (refused valid :seed 3))
        (ok (refused valid :minimum-checked 0))
        (ok (refused valid :trials -1 :seed 0))
        (ok (refused valid :trials 10 :seed -1))
        (cl-spec:defspec-function target
          (:args (x (range integer 0 10))) (:capture (before x)) (:returns integer)
          (:state-post (= before x)))
        (ok (refused valid))
        (ok (zerop calls))))))

(deftest known-differences-and-callback-errors-are-required-evidence
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1))) (:returns (satisfies plusp)))
    (let ((report
            (check-mutations
             :positive
             (list (reference #'identity)
                   (mutant :same #'identity '(1) (post 0))
                   (mutant :missed #'1+ '(1) (post 0))
                   (mutant :error (constantly :bad) '(1) (post 0))
                   (list :id :alternative :role :alternative :function (constantly :bad)))
             :examples '((1)) :revision "predicates" :trials 3 :seed 42)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :inconclusive (verdict report :same mode)))
        (ok (eq :missed (verdict report :missed mode)))
        (ok (eq :inconclusive (verdict report :error mode)))
        (ok (eq :inconclusive (verdict report :alternative mode)))
        (ok (eq :checker-error (getf (column report :error mode) :problem))))
      (ok (equal '(:kind :returned :values (1))
                 (getf (getf (candidate-row report :missed) :witness) :reference)))
      (ok (equal '(:kind :returned :values (2))
                 (getf (getf (candidate-row report :missed) :witness) :candidate))))))

(deftest an-unusable-column-does-not-erase-an-independent-check
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 0))) (:returns integer) (:post (= x result)))
    (flet ((run (ref examples &rest options)
             (apply #'check-mutations :identity
                    (list (reference ref) (mutant :extra #'1+ (car examples) (post 0)))
                    :revision "failure" :examples examples options)))
      (dolist (report (list (run #'identity '((0)) :trials 0 :seed 0)
                            (run #'identity '((0)) :trials 2 :seed 0 :minimum-checked 3)
                            (run #'identity '((0)) :trials 2 :seed 0
                                 :expected-inputs '((0) (1)))))
        (ok (eq :detected (verdict report :extra :fixed)))
        (ok (eq :inconclusive (verdict report :extra :common)))
        (ok (eq :inconclusive (verdict report :extra :generated)))
        (ok (null (getf report :inputs))))
      (let ((failed (run #'1+ '((0)) :seed 0 :trials 3))
            (invalid (run #'identity '((9)) :seed 0 :trials 3)))
        (dolist (mode '(:fixed :common :generated))
          (ok (eq :inconclusive (verdict failed :extra mode))))
        (ok (eq :inconclusive (verdict invalid :extra :fixed)))
        (ok (eq :detected (verdict invalid :extra :generated)))))))

(deftest one-observation-cannot-confirm-its-own-recheck
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (calls 0))
    (cl-spec:defspec-function target (:args (x integer)) (:returns integer) (:post (= x result)))
    (let* ((unstable (lambda (x) (if (= 1 (incf calls)) (1+ x) x)))
           (report (check-mutations :once
                                    (list (reference #'identity)
                                          (mutant :unstable unstable '(1) (post 0)))
                                    :examples '((1)) :revision "unstable"))
           (fixed (column report :unstable :fixed)))
      (ok (eq :investigate (getf fixed :verdict)))
      (ok (eq :not-reproduced (getf fixed :problem)))
      (ok (eq :passed (getf (getf (getf fixed :recheck) :candidate) :status)))
      (ok (= 2 calls)))))

(deftest a-different-failure-does-not-erase-the-first-detection
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target (:args (x integer)) (:returns integer) (:post (= x result)))
    (let* ((fn (lambda (x) (if (= 1 x) 2 :bad)))
           (report (check-mutations :mixed
                                    (list (reference #'identity)
                                          (mutant :mixed fn '(1) (post 0)))
                                    :examples '((1) (2)) :revision "changed"))
           (fixed (column report :mixed :fixed))
           (prior (getf fixed :prior-detection)))
      (ok (eq :investigate (getf fixed :verdict)))
      (ok (eql 1 (getf fixed :violations)))
      (ok (eq :return-spec (getf (getf fixed :first) :reason)))
      (ok (eq :postcondition (getf (getf prior :first) :reason)))
      (ok (eq :passed (getf (getf (getf prior :recheck) :reference) :status))))))

(deftest registry-selection-and-input-rejection
  (let ((registry (cl-spec:make-hash-table-registry))
        (cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (let ((cl-spec:*registry* registry))
      (cl-spec:defspec-function target
        (:args (x (range integer 0 1))) (:returns integer)
        (:post (= (abs x) result) (>= result 0))))
    (ok (not (cl-spec:find-function-spec 'target)))
    (ok (eq :inconclusive (verdict (check-absolute :registry registry) :max :fixed)))
    (ok (not (cl-spec:find-function-spec 'target)))
    (ok (handler-case (progn (target 0) nil) (error () t)))))

(deftest measurement-retains-backend-provenance-and-rejected-counts
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer -1 1))) (:pre (plusp x)) (:returns integer))
    (let* ((report (check-mutations :positive
                                    (list (reference #'identity)
                                          (mutant :increment #'1+ '(1) (post 0)))
                                    :examples '((1)) :revision "measure"
                                    :seed 0 :trials 60))
           (run (getf report :baseline))
           (provenance (getf run :provenance)))
      (ok (getf provenance :backend))
      (ok (getf provenance :cl-spec-version))
      (ok (member :options run))
      (ok (plusp (getf run :rejected)))
      (ok (= 60 (+ (getf run :rejected) (getf run :checked))))
      (ok (= (length (getf report :inputs)) (getf run :checked)))
      (ok (eq :missed (verdict report :increment :generated))))))

(deftest generated-mutable-values-cannot-earn-a-miss
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1))) (:returns t))
    (let* ((candidate (lambda (x) (if (zerop x) '(0) (1+ x))))
           (report (check-mutations :scalar
                                    (list (reference #'identity)
                                          (mutant :mutable candidate '(1) (post 0)))
                                    :examples '((1)) :revision "unsupported"
                                    :seed 0 :trials 60)))
      (ok (eq :missed (verdict report :mutable :fixed)))
      (ok (eq :inconclusive (verdict report :mutable :common)))
      (ok (eq :inconclusive (verdict report :mutable :generated))))))

(deftest executable-mutation-specifications
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (let ((property (register-mutation-specifications)))
      (ok (cl-spec:find-function-spec 'check-mutations))
      (ok (not (cl-spec:find-function-spec 'target)))
      (ok (eq :passed (cl-spec:property-result-status
                       (cl-spec:check-function 'check-mutations :seed 42 :trials 10))))
      (ok (eq :passed (cl-spec:property-result-status
                       (cl-spec:run-property property :seed 42 :profile :normal))))
      (ok (not (cl-spec:find-function-spec 'target))))))

(deftest report-does-not-borrow-the-input-table-or-revision
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target (:args (x integer)) (:returns integer) (:post (= x result)))
    (let* ((revision (copy-seq "sample"))
           (example (list 5))
           (signature (post 0))
           (entries (list (reference #'identity) (mutant :plus #'1+ example signature)))
           (report (check-mutations :identity entries :examples (list example) :revision revision))
           (row (candidate-row report :plus)))
      (setf (first example) 9 (char revision 0) #\X (second (third signature)) 8)
      (ok (equal "sample" (getf report :revision)))
      (ok (equal '((5)) (getf report :examples)))
      (ok (equal '(5) (getf (getf row :witness) :arguments)))
      (ok (equal (post 0) (getf row :expected))))))

(deftest nested-predicate-errors-and-mismatched-cases-never-earn-credit
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1)))
      (:cases (:ok (:when (plusp x)) (:returns (or (member 1) (satisfies plusp))))))
    (let* ((entries (list (reference #'identity) (mutant :invalid (constantly :bad) '(1)
                                                         (post 0))))
           (report (check-mutations :wrapped entries :revision "nested" :examples '((1))
                                    :seed 1 :trials 3)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :inconclusive (verdict report :invalid mode)))
        (ok (eq :checker-error (getf (column report :invalid mode) :problem)))))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1)))
      (:cases (:actual (:when (plusp x)) (:returns integer) (:post (= result x)))))
    (let* ((entries (list (reference #'identity)
                          (mutant :other #'1+ '(1) (list* :case :other (post 0)))
                          (mutant :right #'1+ '(1) (list* :case :actual (post 0)))))
           (report (check-mutations :cases entries :revision "case" :examples '((1))
                                    :seed 1 :trials 3)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :investigate (verdict report :other mode)))
        (ok (eq :detected (verdict report :right mode)))))))

(deftest copied-vector-constants-preserve-their-clause-identity
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1))) (:returns (member 1 #(99))))
    (flet ((signature (value)
             (list :return-value :return-spec
                   (list (list :kind :not-member :expected (list :member 1 (vector value)))))))
      (let* ((entries (list (reference #'identity)
                            (mutant :same #'1+ '(1) (signature 99))
                            (mutant :other #'1+ '(1) (signature 98))))
             (report (check-mutations :vector entries :revision "copied"
                                      :examples '((1) (1)) :seed 42 :trials 10)))
        (dolist (mode '(:fixed :common :generated))
          (ok (eq :detected (verdict report :same mode)))
          (ok (eq :investigate (verdict report :other mode))))
        (ok (eql 10 (getf (column report :same :common) :violations)))))))

(deftest missing-a-required-condition-can-be-a-reproducible-failure
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 3))) (:signals (type simple-error)))
    (let* ((base (lambda (n) (error "Invalid ~A" n)))
           (entries (list (reference base)
                          (mutant :none #'identity '(1) '(:missing-condition))))
           (report (check-mutations :need-error entries :revision "missing"
                                    :examples '((1)) :seed 42 :trials 5)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :detected (verdict report :none mode)))))))

(deftest fixed-value-count-errors-are-ordinary-violations
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1))) (:returns (values integer integer)))
    (flet ((signature (kind)
             ;; COMPILE-FILE can also share identical constant list structure.
             (let ((cell (list :type 'integer)))
               (list :return-values :return-spec
                     (list (list :kind kind :expected (list :values cell cell)
                                 :expected-length 2))))))
      (let* ((entries (list (reference (lambda (x) (values x x)))
                            (mutant :short #'identity '(1) (signature :missing-values))
                            (mutant :long (lambda (x) (values x x x)) '(1)
                                    (signature :extra-values))))
             (report (check-mutations :arity entries :revision "values"
                                      :examples '((1)) :seed 42 :trials 10)))
        (dolist (mode '(:fixed :common :generated))
          (ok (eq :detected (verdict report :short mode)))
          (ok (eq :detected (verdict report :long mode))))))))

(deftest unclassified-diagnostics-do-not-imply-a-checker-error
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1))) (:returns (or (member 1) (member 2))))
    (let* ((entries (list (reference #'identity) (mutant :three (constantly 3) '(1) (post 0))))
           (report (check-mutations :or entries :revision "plain-or"
                                    :examples '((1)) :seed 42 :trials 10)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :inconclusive (verdict report :three mode)))
        (ok (eq :unsupported-diagnostic (getf (column report :three mode) :problem)))))))

(deftest simple-negation-and-condition-type-mismatches-are-classified
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1))) (:returns (not (member 2))))
    (let* ((expected '(:return-value :return-spec
                       ((:kind :negation-failed :expected (:not (:member 2))))))
           (entries (list (reference #'identity) (mutant :two #'1+ '(1) expected)))
           (report (check-mutations :not entries :revision "not"
                                    :examples '((1)) :seed 42 :trials 10)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :detected (verdict report :two mode)))))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 1))) (:signals (instance-of simple-error)))
    (let* ((base (lambda (x) (error "Invalid number ~A" x)))
           (bad (lambda (x) (error 'type-error :datum x :expected-type 'keyword)))
           (entries (list (reference base) (mutant :other bad '(1) '(:missing-condition))))
           (report (check-mutations :wrong-error entries :revision "signal"
                                    :examples '((1)) :seed 42 :trials 10)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :investigate (verdict report :other mode)))))))

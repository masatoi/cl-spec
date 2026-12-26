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

(defun allowed-p (value)
  "Consult the dynamic registry, as an application predicate may do."
  (cl-spec:validp 'allowed value))

(defun shifted (x) (+ x 50))

(deftest callbacks-see-the-callers-registry
  ;; The selected registry supplies the contract. A predicate that omits
  ;; :REGISTRY keeps reading the caller's, as it does under CHECK-FUNCTION.
  (loop for (caller-limit contract-limit status expected valid)
          in '((5 100 :failed :detected :false-rejection)
               (100 5 :passed :missed :accepted))
        do (let ((selected (cl-spec:make-hash-table-registry))
                 (cl-spec:*registry* (cl-spec:make-hash-table-registry)))
             (flet ((allow (limit)
                      (cl-spec:register-spec
                       'allowed (cl-spec:normalize-spec-form `(range integer 0 ,limit)
                                                             :name 'allowed))))
               (allow caller-limit)
               (let ((cl-spec:*registry* selected))
                 (allow contract-limit)
                 (cl-spec:defspec-function target
                   (:args (x (range integer 0 5))) (:returns integer)
                   (:post (allowed-p result)))
                 (cl-spec:defspec-function shifted
                   (:args (x (range integer 0 5))) (:returns integer)
                   (:post (allowed-p result)))))
             (ok (eq status (cl-spec:property-result-status
                             (cl-spec:check-function 'shifted :registry selected
                                                              :seed 1 :trials 5))))
             (let ((report (check-mutations
                            :shifted
                            (list (reference #'identity)
                                  (mutant :mutant #'shifted '(1) (post 0))
                                  (list :id :same :role :alternative :function #'shifted))
                            :revision "registry-1" :examples '((1)) :registry selected
                            :seed 1 :trials 5)))
               (dolist (mode '(:fixed :common :generated))
                 (ok (eq :accepted (verdict report :baseline mode)))
                 (ok (eq expected (verdict report :mutant mode)))
                 (ok (eq valid (verdict report :same mode))))))))

(declaim (notinline exhaust-stack))

(defun exhaust-stack (x)
  "Recurse without a base case. NOTINLINE keeps the pending addition on the stack."
  (1+ (exhaust-stack x)))

(defun exhausting-predicate-p (x)
  (plusp (exhaust-stack x)))

(deftest stack-exhaustion-is-confined-to-the-implementation-that-caused-it
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 10))) (:returns integer) (:post (= result x)))
    (let* ((report (check-mutations
                    :endless
                    (list (reference #'identity)
                          (mutant :endless #'exhaust-stack '(3) (post 0))
                          (list :id :claimed-valid :role :alternative :function #'exhaust-stack)
                          (mutant :zero (constantly 0) '(3) (post 0)))
                    :revision "stack-1" :examples '((3)) :seed 1 :trials 5))
           (witness (getf (candidate-row report :endless) :witness)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :accepted (verdict report :baseline mode)))
        (ok (eq :investigate (verdict report :endless mode)))
        (ok (eq :unexpected-condition (getf (column report :endless mode) :problem)))
        (ok (eq :false-rejection (verdict report :claimed-valid mode)))
        (ok (eq :detected (verdict report :zero mode))))
      (ok (getf witness :different))
      (ok (subtypep (getf (getf witness :candidate) :condition-type) 'storage-condition))
      (ok (equal '(3) (getf (getf (column report :endless :fixed) :first) :arguments))))))

(deftest stack-exhaustion-while-shrinking-keeps-the-original-failure
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator shrink-twice ()
      (:shrink (args) (case (first args) (37 '((1))) (1 '((0)))))
      '(37))
    (flet ((run (function)
             (check-mutations :shrinking
                              (list (reference #'identity)
                                    (mutant :wrong function '(37) (post 0))
                                    (list :id :valid :role :alternative :function function))
                              :revision "stack-4" :examples '((37)) :seed 1 :trials 5))
           (check-interruption (run origin)
             (let ((interruption (getf run :interruption)))
               (ok (equal '(37) (getf (getf run :original) :arguments)))
               (ok (eq :shrinking (getf interruption :phase)))
               (ok (eq origin (getf interruption :origin)))
               (ok (equal '(0) (getf interruption :arguments)))
               (ok (subtypep (getf interruption :condition-type) 'storage-condition)))))
      (cl-spec:defspec-function target
        (:args (x (range integer 0 1000))) (:args-generator shrink-twice)
        (:returns integer) (:post (= result x)))
      (let* ((report (run (lambda (x) (if (zerop x) (exhaust-stack x) (1+ x)))))
             (generated (column report :wrong :generated)))
        (dolist (mode '(:fixed :common :generated))
          (ok (eq :detected (verdict report :wrong mode)))
          (ok (eq :false-rejection (verdict report :valid mode))))
        (ok (eq :failed (getf generated :status)))
        (ok (eql 1 (getf generated :checked)))
        (ok (eql 0 (getf generated :rejected)))
        (ok (eql 3 (getf generated :calls)))
        (ok (equal (post 0) (getf (getf generated :original) :signature)))
        (check-interruption generated :implementation))
      ;; A predicate that exhausts the stack on a candidate cannot erase it either.
      (cl-spec:defspec-function target
        (:args (x (range integer 0 1000))) (:args-generator shrink-twice)
        (:returns integer)
        (:post (if (eql result -1) (exhausting-predicate-p result) (= result x))))
      (let ((report (run (lambda (x) (if (zerop x) -1 (1+ x))))))
        (ok (eq :detected (verdict report :wrong :generated)))
        (check-interruption (column report :wrong :generated) :contract)))))

(deftest stack-exhaustion-while-shrinking-keeps-a-checker-error-inconclusive
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator shrink-to-one ()
      (:shrink (args) (when (= 37 (first args)) '((1))))
      '(37))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000))) (:args-generator shrink-to-one)
      (:returns (satisfies plusp)))
    (let ((report (check-mutations
                   :checker-error
                   (list (reference #'identity)
                         (list :id :other :role :alternative
                               :function (lambda (x) (if (= x 1) (exhaust-stack x) :bad))))
                   :revision "stack-5" :examples '((37)) :seed 1 :trials 5)))
      (dolist (mode '(:fixed :common :generated))
        (ok (eq :inconclusive (verdict report :other mode)))
        (ok (eq :checker-error (getf (column report :other mode) :problem)))))))

(defun exhausting-at-zero-p (x)
  (if (eql x 0) (exhausting-predicate-p x) (integerp x)))

(defun increment-interruption ()
  "Return the interruption of a run whose original failure, at 37, stays detected."
  (let* ((report (check-mutations :increment
                                  (list (reference #'identity)
                                        (mutant :plus #'1+ '(37) (post 0)))
                                  :revision "stack-7" :examples '((37)) :seed 1 :trials 5))
         (run (column report :plus :generated)))
    (ok (eq :detected (getf run :verdict)))
    (ok (equal '(37) (getf (getf run :original) :arguments)))
    (ok (eq :contract (getf (getf run :interruption) :origin)))
    (getf run :interruption)))

(deftest interrupted-shrinking-reports-the-candidate-that-was-being-evaluated
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator shrink-twice ()
      (:shrink (args) (case (first args) (37 '((1))) (1 '((0)))))
      '(37))
    (cl-spec:defgenerator shrink-directly ()
      (:shrink (args) (when (= 37 (first args)) '((0))))
      '(37))
    (cl-spec:defgenerator shrinker-exhausts ()
      (:shrink (args) (if (= 37 (first args)) '((1)) (exhaust-stack 0)))
      '(37))
    ;; The candidate never reaches the target when :PRE stops it.
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000))) (:args-generator shrink-twice)
      (:pre (exhausting-at-zero-p x)) (:returns integer) (:post (= result x)))
    (ok (equal '(0) (getf (increment-interruption) :arguments)))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000))) (:args-generator shrink-directly)
      (:pre (exhausting-at-zero-p x)) (:returns integer) (:post (= result x)))
    (ok (equal '(0) (getf (increment-interruption) :arguments)))
    ;; Validation of the candidate comes before :PRE.
    (cl-spec:defspec-function target
      (:args (x (satisfies exhausting-at-zero-p))) (:args-generator shrink-twice)
      (:returns integer) (:post (= result x)))
    (ok (equal '(0) (getf (increment-interruption) :arguments)))
    ;; A shrinker that stops before proposing a candidate has no input to report.
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000))) (:args-generator shrinker-exhausts)
      (:returns integer) (:post (= result x)))
    (ok (eq :not-collected (getf (increment-interruption) :arguments)))))

(deftest interrupted-native-shrinking-reports-the-candidate-that-was-being-evaluated
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (seen nil))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000)))
      (:pre (progn (push x seen) (if (< x 20) (exhausting-predicate-p x) t)))
      (:returns integer) (:post (= result x)))
    (let* ((report (check-mutations :native
                                    (list (reference #'identity)
                                          (mutant :plus #'1+ '(500) (post 0)))
                                    :revision "stack-8" :examples '((500)) :seed 1 :trials 3))
           ;; Only the interrupted candidate is this small.
           (small (remove-if-not (lambda (x) (< x 20)) seen))
           (run (column report :plus :generated))
           (interruption (getf run :interruption)))
      (ok (eq :accepted (verdict report :baseline :generated)))
      (ok (eq :detected (getf run :verdict)))
      (ok (eql 1 (length small)))
      (ok (equal small (getf interruption :arguments))))))

(deftest interrupted-shrinking-keeps-the-case-of-the-candidate
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator shrink-twice ()
      (:shrink (args) (case (first args) (37 '((1))) (1 '((0)))))
      '(37))
    (flet ((interruption ()
             (let* ((report (check-mutations
                             :cases
                             (list (reference #'identity)
                                   (mutant :plus #'1+ '(37) (list* :case :positive (post 0))))
                             :revision "stack-9" :examples '((37)) :seed 1 :trials 5))
                    (run (column report :plus :generated)))
               (ok (eq :detected (getf run :verdict)))
               (ok (eq :positive (getf (getf run :original) :case)))
               (ok (equal '(0) (getf (getf run :interruption) :arguments)))
               (getf run :interruption))))
      (cl-spec:defspec-function target
        (:args (x (range integer 0 1000))) (:args-generator shrink-twice)
        (:cases
         (:positive (:when (plusp x)) (:returns integer) (:post (= result x)))
         (:zero (:when (zerop x)) (:returns integer) (:post (exhausting-predicate-p x)))))
      (ok (eq :zero (getf (interruption) :case)))
      ;; A guard that exhausts the stack selects no case, and none is carried over.
      (cl-spec:defspec-function target
        (:args (x (range integer 0 1000))) (:args-generator shrink-twice)
        (:cases
         (:positive (:when (and (exhausting-at-zero-p x) (plusp x)))
                    (:returns integer) (:post (= result x)))
         (:zero (:when (zerop x)) (:returns integer))))
      (ok (null (getf (interruption) :case))))))

(deftest stack-exhaustion-retains-the-selected-case
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (guard-calls 0))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 10)))
      (:cases (:positive (:when (progn (incf guard-calls) (plusp x))) (:returns integer))
              (:other (:when (not (plusp x))) (:returns integer))))
    (let ((report (check-mutations
                   :cases
                   (list (reference #'identity)
                         (list :id :other :role :alternative :function #'exhaust-stack))
                   :revision "stack-6" :examples '((3)) :seed 1 :trials 5)))
      (ok (eq :positive (getf (getf (column report :other :fixed) :first) :case)))
      (ok (eq :positive (getf (getf (column report :other :common) :first) :case)))
      (ok (eq :positive (getf (getf (column report :other :generated) :original) :case)))
      ;; Two fixed calls, five reference trials, one common call and one trial.
      (ok (eql 9 guard-calls)))))

(deftest stack-exhaustion-does-not-satisfy-a-required-error
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 10))) (:signals error))
    (let ((report (check-mutations
                   :required-error
                   (list (reference (lambda (x) (error "Refused ~D." x)))
                         (mutant :endless #'exhaust-stack '(3) '(:missing-condition)))
                   :revision "stack-2" :examples '((3)))))
      (ok (eq :accepted (verdict report :baseline :fixed)))
      (ok (eq :investigate (verdict report :endless :fixed))))))

(deftest stack-exhaustion-in-the-contract-is-a-checker-problem
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target
      (:args (x (range integer 1 10))) (:returns integer)
      (:post (exhausting-predicate-p result)))
    (let ((report (check-mutations
                   :broken-contract
                   (list (reference #'identity)
                         (list :id :same :role :alternative :function #'identity))
                   :revision "stack-3" :examples '((3)) :seed 1 :trials 5)))
      (ok (eq :inconclusive (verdict report :baseline :fixed)))
      (ok (eq :check-error (getf (column report :baseline :fixed) :problem)))
      (ok (eq :inconclusive (verdict report :same :fixed)))
      (ok (eq :inconclusive (verdict report :baseline :generated))))))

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

(deftest earlier-fixed-failures-do-not-hide-an-independent-witness
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator witness-inputs () '(5))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000))) (:args-generator witness-inputs)
      (:returns integer) (:post (>= result 0)))
    (flet ((increment (x) (if (zerop x) (error "zero") (1+ x)))
           (bad-zero (x) (if (zerop x) -1 x)))
      (dolist (broken '(nil t))
        (dolist (examples '(((0) (3)) ((3) (0))))
          (let* ((entries (list (reference (if broken #'bad-zero #'identity))
                                (mutant :plus #'increment '(3) (post 0))))
                 (report (check-mutations :order entries :examples examples
                                          :revision "order" :seed 3 :trials 5))
                 (witness (getf (candidate-row report :plus) :witness)))
            (ok (eq (if broken :inconclusive :investigate)
                    (verdict report :plus :fixed)))
            (ok (getf witness :different))
            (ok (equal '(3) (getf witness :arguments)))
            (ok (eq :missed (verdict report :plus :common)))
            (ok (eq :missed (verdict report :plus :generated)))))))))

(deftest a-nonscalar-shrink-cannot-overrule-the-original-failure
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defgenerator shrink-to-zero ()
      (:shrink (args) (when (plusp (first args)) '((0))))
      '(37))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 1000))) (:args-generator shrink-to-zero)
      (:returns t) (:post (eql result x)))
    (let* ((bad (lambda (x) (if (zerop x) (list x) (1+ x))))
           (entries (list (reference #'identity)
                          (mutant :shrink bad '(37) (post 0))
                          (mutant :ordinary #'list '(37) (post 0))
                           (mutant :signal (lambda (x) (if (zerop x) (list x) (error "boom")))
                                   '(37) (post 0))))
           (report (check-mutations :smaller entries :revision "shrink"
                                    :examples '((37)) :seed 1 :trials 20))
           (run (column report :shrink :generated))
           (signal-run (column report :signal :generated)))
      (ok (eq :detected (verdict report :shrink :common)))
      (ok (eq :detected (getf run :verdict)))
      (ok (equal '(37) (getf (getf run :original) :arguments)))
      (ok (equal '(0) (getf (getf run :shrunk) :arguments)))
      (ok (eql 1 (getf run :checked)))
      (ok (> (getf run :calls) (getf run :checked)))
      (ok (eq :error (getf signal-run :status)))
      (ok (zerop (getf signal-run :checked)))
      (ok (> (getf signal-run :calls) 1))
      (ok (eq :investigate (getf signal-run :verdict)))
      (ok (eq :unexpected-condition (getf signal-run :problem)))
      (ok (eq :inconclusive (verdict report :ordinary :generated)))
      (ok (eq :unsupported-value (getf (column report :ordinary :generated) :problem))))))

(deftest reference-recheck-and-candidate-clause-must-both-agree
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (base-calls 0) (candidate-calls 0))
    (cl-spec:defspec-function target
      (:args (x integer)) (:returns integer) (:post (evenp result) (< result 100)))
    (flet ((run (base candidate)
             (let* ((entries (list (reference base) (mutant :changed candidate '(2) (post 0))))
                    (report (check-mutations :guard entries :examples '((2)) :revision "retry")))
               (column report :changed :fixed))))
      (let* ((unstable (lambda (x) (if (= 1 (incf base-calls)) x (1+ x))))
             (fixed (run unstable #'1+)))
        (ok (eq :inconclusive (getf fixed :verdict)))
        (ok (eq :reference (getf fixed :problem)))
        (ok (= 2 base-calls)))
      (let* ((unstable (lambda (x) (if (= 1 (incf candidate-calls)) (1+ x) (+ 100 x))))
             (fixed (run #'identity unstable))
             (retry (getf (getf fixed :recheck) :candidate)))
        (ok (eq :investigate (getf fixed :verdict)))
        (ok (eq :not-reproduced (getf fixed :problem)))
        (ok (equal (post 0) (getf (getf fixed :first) :signature)))
        (ok (equal (post 1) (getf retry :signature)))))))

(deftest passing-and-signalling-candidates-must-see-the-reference-prefix
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (script nil))
    (cl-spec:defgenerator different-draws () (pop script))
    (cl-spec:defspec-function target
      (:args (x (range integer 0 10))) (:args-generator different-draws)
      (:returns integer) (:post (>= result 0)))
    (flet ((run (entry inputs)
             (setf script inputs)
             (let* ((entries (list (reference #'identity) entry))
                    (report (check-mutations :draws entries :examples '((1)) :revision "prefix"
                                             :trials 3 :seed 42)))
               (ok (equal '((1) (2) (3)) (getf report :inputs)))
               (column report :other :generated))))
      (let ((changed (run (mutant :other #'1+ '(1) (post 0)) '((1) (2) (3) (4) (5) (6)))))
        (ok (eq :passed (getf changed :status)))
        (ok (eq :investigate (getf changed :verdict)))
        (ok (eq :input-mismatch (getf changed :problem))))
      (let* ((fn (lambda (x) (if (= x 2) (error "two") x)))
             (entry (list :id :other :role :alternative :function fn))
             (changed (run entry '((1) (2) (3) (9) (2) (3)))))
        (ok (eq :error (getf changed :status)))
        (ok (eql 1 (getf changed :checked)))
        (ok (equal '(2) (getf (getf changed :original) :arguments)))
        (ok (eq :investigate (getf changed :verdict)))
        (ok (eq :input-mismatch (getf changed :problem))))
      ;; Exhausting the stack does not excuse a different input sequence.
      (flet ((exhausted-at (n inputs)
               (run (list :id :other :role :alternative
                          :function (lambda (x) (if (= x n) (exhaust-stack x) x)))
                    inputs)))
        (let ((changed (exhausted-at 9 '((1) (2) (3) (9) (2) (3)))))
          (ok (eq :error (getf changed :status)))
          (ok (eql 0 (getf changed :checked)))
          (ok (equal '(9) (getf (getf changed :original) :arguments)))
          (ok (eq :investigate (getf changed :verdict)))
          (ok (eq :input-mismatch (getf changed :problem))))
        (let ((same (exhausted-at 2 '((1) (2) (3) (1) (2) (3)))))
          (ok (eql 1 (getf same :checked)))
          (ok (eq :false-rejection (getf same :verdict))))))))

(deftest failed-fixed-reference-withholds-alternative-verdict
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (cl-spec:defspec-function target (:args (x integer)) (:returns integer) (:post (= x result)))
    (let* ((entries (list (reference #'1+)
                          (list :id :correct :role :alternative :function #'identity)))
           (report (check-mutations :guard entries :examples '((1)) :revision "base")))
      (ok (eq :inconclusive (verdict report :correct :fixed)))
      (ok (eq :reference (getf (column report :correct :fixed) :problem))))))

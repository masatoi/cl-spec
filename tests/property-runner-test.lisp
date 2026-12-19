;;;; tests/property-runner-test.lisp

(defpackage #:cl-spec/tests/property-runner-test
  (:use #:cl)
  (:import-from #:rove
                #:deftest #:testing #:ok #:signals)
  (:import-from #:cl-spec/src/dsl)
  (:import-from #:cl-spec/src/registry)
  (:import-from #:cl-spec/src/property-runner
                #:property-result
                #:property-result-status
                #:property-result-property
                #:property-result-trials
                #:property-result-seed
                #:property-result-profile
                #:property-result-counterexample
                #:property-result-shrunk-counterexample
                #:property-result-condition
                #:property-result-failure-signature
                #:property-result-elapsed
                #:run-property
                #:run-properties
                #:replay-property)
  (:import-from #:cl-spec/src/conditions
                #:invalid-argument
                #:invalid-argument-argument
                #:invalid-argument-reason
                #:invalid-property-form)
  (:import-from #:cl-spec/src/property #:property)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/property-runner-test)

(defmacro with-fresh-registry (&body body)
  "Run BODY against a registry no other test can see."
  `(let ((cl-spec/src/registry:*registry* (cl-spec/src/registry:make-hash-table-registry)))
     ,@body))

(deftest a-passing-property-reports-passed
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty always-holds ((x small))
             (:trials (:normal 25))
             (integerp x)))
    (let ((result (run-property 'always-holds)))
      (testing "the status and trial count are reported"
        (ok (eq :passed (property-result-status result)))
        (ok (= 25 (property-result-trials result))))
      (testing "the seed is recorded even on success"
        (ok (integerp (property-result-seed result))))
      (testing "no counterexample is reported"
        (ok (null (property-result-counterexample result))))
      (testing "the elapsed time is recorded"
        (ok (realp (property-result-elapsed result)))))))

(deftest a-failing-property-reports-a-named-counterexample
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty never-holds ((x small) (y small))
             (:trials (:normal 25))
             (and x y nil)))
    (let ((result (run-property 'never-holds)))
      (testing "the status is :FAILED"
        (ok (eq :failed (property-result-status result))))
      (testing "it stopped at the first failing trial"
        (ok (= 1 (property-result-trials result))))
      (testing "the counterexample is keyed by the argument names"
        (let ((counterexample (property-result-counterexample result)))
          (ok (integerp (getf counterexample 'x)))
          (ok (integerp (getf counterexample 'y))))))))

(deftest a-signalling-property-reports-error-and-keeps-the-condition
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty always-signals ((x small))
             (:trials (:normal 5))
             (error "boom ~S" x)))
    (let ((result (run-property 'always-signals)))
      (testing "the status distinguishes a signalled condition from a NIL result"
        (ok (eq :error (property-result-status result))))
      (testing "the condition itself is kept"
        (ok (typep (property-result-condition result) 'error))
        (ok (search "boom" (princ-to-string (property-result-condition result))))))))

(deftest failures-are-shrunk
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty stays-under-ten ((x small))
             (:trials (:normal 200))
             (< x 10)))
    (let* ((result (run-property 'stays-under-ten :seed 1))
           (original (getf (property-result-counterexample result) 'x))
           (shrunk (getf (property-result-shrunk-counterexample result) 'x)))
      (testing "the property does fail"
        (ok (eq :failed (property-result-status result))))
      (testing "the shrunk value is no larger than the original"
        (ok (<= shrunk original)))
      (testing "the shrunk value still fails the property"
        (ok (>= shrunk 10)))
      (testing "the original counterexample survives shrinking"
        (ok (>= original 10)))
      (testing "shrinking actually ran: it converges on the exact minimal failing value"
        ;; CHECK-IT:SHRINK-INT is a bisection search; for (RANGE INTEGER 1 100)
        ;; against (< X 10) it always lands on exactly 10, the smallest integer
        ;; that still fails.  Pinning this catches a regression that turns
        ;; shrinking into a no-op -- the three assertions above would all still
        ;; pass even if SHRUNK-COUNTEREXAMPLE were just a copy of the original.
        (ok (eql 10 shrunk))))))

(deftest shrinking-can-be-turned-off
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty unshrunk ((x small))
             (:trials (:normal 25))
             (:shrink nil)
             (and x nil)))
    (testing "no shrunk counterexample is produced"
      (ok (null (property-result-shrunk-counterexample (run-property 'unshrunk)))))))

(deftest an-unregistered-property-signals
  (with-fresh-registry
    (testing "RUN-PROPERTY signals UNKNOWN-PROPERTY"
      (ok (signals (run-property 'absent) 'cl-spec/src/conditions:unknown-property)))))

(deftest a-compound-counterexample-survives-shrinking
  ;; The property body claims every list has an even number of elements --
  ;; deliberately false, but chosen for its LENGTH's parity rather than its
  ;; elements' values.  That shape is what makes the failure (and the
  ;; corruption CHECK-IT:SHRINK's in-place mutation can cause without a deep
  ;; copy) reliable rather than a matter of luck: removing any one element
  ;; from an odd-length list always makes it even, i.e. always makes the
  ;; property pass, so CHECK-IT's remove-an-element shrink step is rejected
  ;; for every candidate at every length, and it falls straight to shrinking
  ;; XS's elements in place on the very list this test captured -- on every
  ;; failing trial, not just some of them.
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty list-argument-has-even-length ((xs (list-of small)))
             (:trials (:normal 25))
             (evenp (length xs))))
    (let* ((result (run-property 'list-argument-has-even-length))
           (original (getf (property-result-counterexample result) 'xs))
           (shrunk (getf (property-result-shrunk-counterexample result) 'xs)))
      (testing "the property does fail"
        (ok (eq :failed (property-result-status result))))
      (testing "the shrunk counterexample is a distinct object from the original"
        (ok (not (eq shrunk original))))
      (testing "the original counterexample is still a well-formed list of in-range integers"
        (ok (and (listp original)
                 (every (lambda (value) (and (integerp value) (<= 1 value 100))) original))))
      (testing "the shrunk counterexample is still a well-formed list of in-range integers"
        (ok (and (listp shrunk)
                 (every (lambda (value) (and (integerp value) (<= 1 value 100))) shrunk)))))))

(deftest replay-reproduces-a-run
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 1000)))
    ;; The range is wider than check-it's default size on purpose: the run only
    ;; reaches a counterexample if the required-size accounting works.
    (eval '(cl-spec/src/dsl:defproperty replayable ((x small))
             (:trials (:normal 200))
             (< x 500)))
    (let ((first-run (run-property 'replayable)))
      (testing "the property does fail, so there is something to reproduce"
        (ok (eq :failed (property-result-status first-run))))
      (testing "an integer seed reproduces the counterexample"
        (let ((again (replay-property 'replayable (property-result-seed first-run))))
          (ok (equal (property-result-counterexample first-run)
                     (property-result-counterexample again)))
          (ok (= (property-result-trials first-run) (property-result-trials again)))))
      (testing "a result object may be passed in place of its seed"
        (let ((again (replay-property 'replayable first-run)))
          (ok (eql (property-result-seed first-run) (property-result-seed again)))
          (ok (equal (property-result-counterexample first-run)
                     (property-result-counterexample again))))))))

(deftest replay-requires-matching-profile
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 1000)))
    ;; Define a property where :smoke runs only 5 trials but :normal runs 200.
    ;; This ensures a failure at the higher trial count.
    (eval '(cl-spec/src/dsl:defproperty profile-sensitive ((x small))
             (:trials (:smoke 5 :normal 200))
             (< x 500)))
    (testing "both profiles survive DEFPROPERTY, not just the first sub-clause"
      (ok (equal '(:smoke 5 :normal 200)
                 (cl-spec/src/property:property-trials
                  (cl-spec/src/registry:find-property 'profile-sensitive)))))
    ;; Run under :normal profile to guarantee finding a failure.
    (let ((normal-run (run-property 'profile-sensitive :profile :normal)))
      (testing "the property fails under :normal profile"
        (ok (eq :failed (property-result-status normal-run))))
      ;; Replay under the same :normal profile reproduces the exact failure.
      (let ((replayed (replay-property 'profile-sensitive
                                       (property-result-seed normal-run)
                                       :profile :normal)))
        (testing "replay under matching :normal profile reproduces the failure"
          (ok (eq :failed (property-result-status replayed)))
          (ok (equal (property-result-counterexample normal-run)
                     (property-result-counterexample replayed)))
          (ok (= (property-result-trials normal-run)
                 (property-result-trials replayed))))))))

(deftest result-replay-distinguishes-omitted-and-empty-settings
  (with-fresh-registry
    (cl-spec/src/dsl:defproperty replay-settings ((x (and integer (satisfies integerp))))
      (:trials (:normal 3 :smoke 1)) (integerp x))
    (let* ((name 'replay-settings)
           (old (run-property name :profile :smoke :seed 13 :options '(:generation-budget 0))))
      (dolist (run (list (lambda (&rest keys) (apply #'run-property name :seed old keys))
                         (lambda (&rest keys) (apply #'replay-property name old keys))))
        (let ((inherited (funcall run))
              (empty-options (funcall run :options nil))
              (default-profile (funcall run :profile nil))
              (overridden (funcall run :profile :normal :options '(:generation-budget 3))))
          (ok (eq :error (property-result-status inherited)))
          (ok (eq :smoke (property-result-profile inherited)))
          (ok (eq :passed (property-result-status empty-options)))
          (ok (eq :smoke (property-result-profile empty-options)))
          (ok (null (cl-spec:property-result-options empty-options)))
          (ok (eq :normal (property-result-profile default-profile)))
          (ok (eq :error (property-result-status default-profile)))
          (ok (= 3 (property-result-trials overridden)))
          (ok (eq :passed (property-result-status overridden))))))))

(deftest inherited-replay-settings-are-validated-before-running
  (with-fresh-registry
    (let ((calls 0))
      (cl-spec/src/dsl:defproperty counted-replay () (:trials (:normal 1)) (incf calls))
      (dolist (setting '((:profile :bogus :profile)
                         (:options (:trials 999) :options)
                         (:options (:generation-budget -1) :generation-budget)))
        (destructuring-bind (key value expected) setting
          (let ((saved (make-instance 'property-result :property 'counted-replay
                                      :trials 1 :seed 41 key value)))
            (dolist (run (list (lambda () (run-property 'counted-replay :seed saved))
                               (lambda () (replay-property 'counted-replay saved))))
              (ok (eq expected (handler-case (progn (funcall run) nil)
                                 (invalid-argument (c) (invalid-argument-argument c)))))))))
      (ok (zerop calls)))))

(deftest replay-from-a-result-uses-its-recorded-profile
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec d5-thousand (range integer 1 1000)))
    ;; The predicate fails for one value in a thousand. The larger profile's
    ;; budget makes a replay under the wrong profile observable.
    (eval '(cl-spec/src/dsl:defproperty d5-inner ((x d5-thousand))
             (:trials (:normal 5 :stress 20000))
             (/= x 500)))
    (let ((first-run (run-property 'd5-inner :profile :stress)))
      (testing "the large profile finds the rare failure"
        (ok (eq :failed (property-result-status first-run))))
      (testing "replaying with the result object and no :profile argument reproduces
the failure"
        (let ((replayed (replay-property 'd5-inner first-run)))
          (ok (eq :failed (property-result-status replayed)))
          (ok (equal (property-result-counterexample first-run)
                     (property-result-counterexample replayed))))))))

(deftest replay-profile-argument-overrides-the-results-profile
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec d5-thousand (range integer 1 1000)))
    (eval '(cl-spec/src/dsl:defproperty d5-inner ((x d5-thousand))
             (:trials (:normal 5 :stress 20000))
             (/= x 500)))
    (let* ((first-run (run-property 'd5-inner :profile :stress))
           (direct-normal (run-property 'd5-inner
                                        :profile :normal
                                        :seed (property-result-seed first-run)))
           (overridden (replay-property 'd5-inner first-run :profile :normal)))
      (testing "an explicit :profile wins over the profile recorded on the result"
        (ok (eq (property-result-status direct-normal) (property-result-status overridden)))
        (ok (= (property-result-trials direct-normal) (property-result-trials overridden)))
        (ok (eq :normal (property-result-profile overridden)))))))

(deftest replay-with-an-integer-seed-still-requires-an-explicit-profile
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty always-holds ((x small))
             (:trials (:normal 5))
             (integerp x)))
    (let* ((first-run (run-property 'always-holds))
           (replayed (replay-property 'always-holds (property-result-seed first-run))))
      (testing "an integer seed carries no profile, so the default :normal still applies,
exactly as before this fix"
        (ok (eq :normal (property-result-profile replayed)))
        (ok (eq (property-result-status first-run) (property-result-status replayed)))
        (ok (= (property-result-trials first-run) (property-result-trials replayed)))))))

(deftest property-result-profile-is-populated-on-pass-and-fail
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty holds ((x small)) (:trials (:normal 5)) (integerp x)))
    (eval '(cl-spec/src/dsl:defproperty fails ((x small)) (:trials (:normal 5)) (and x nil)))
    (testing "a passing run records its effective profile"
      (ok (eq :normal (property-result-profile (run-property 'holds)))))
    (testing "a failing run records its effective profile"
      (ok (eq :normal (property-result-profile (run-property 'fails)))))
    (testing "an explicitly chosen profile is recorded verbatim, even one the property's
:trials table has no entry for"
      (ok (eq :smoke (property-result-profile (run-property 'holds :profile :smoke)))))))

(deftest replay-rejects-invalid-seeds
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty always-holds ((x small))
             (:trials (:normal 5))
             (integerp x)))
    (testing "nil is rejected as a seed"
      (ok (signals (replay-property 'always-holds nil) 'type-error)))
    (testing "negative integers are rejected as seeds"
      (ok (signals (replay-property 'always-holds -1) 'type-error)))
    (testing "arbitrary objects are rejected as seeds"
      (ok (signals (replay-property 'always-holds "not a seed") 'type-error)))))

(deftest run-properties-runs-each-one
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty holds ((x small)) (:trials (:normal 5)) (integerp x)))
    (eval '(cl-spec/src/dsl:defproperty fails ((x small)) (:trials (:normal 5)) (and x nil)))
    (let ((results (run-properties '(holds fails))))
      (testing "one result per designator, in order"
        (ok (= 2 (length results)))
        (ok (equal '(holds fails) (mapcar #'property-result-property results)))
        (ok (equal '(:passed :failed) (mapcar #'property-result-status results)))))))

(defun refused-profile-argument (thunk)
  "Return the parameter name THUNK's INVALID-ARGUMENT refusal names, or NIL."
  (handler-case (progn (funcall thunk) nil)
    (invalid-argument (condition)
      (invalid-argument-argument condition))))

(deftest an-unknown-profile-is-refused-rather-than-defaulted
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defproperty profile-check ((value (range integer 0 10)))
             (:trials (:smoke 3 :normal 20))
             (<= value 10)))
    (testing "a standard profile still selects its count"
      (ok (= 3 (property-result-trials (run-property 'profile-check :profile :smoke :seed 1)))))
    (testing "a misspelled profile is refused by every runner instead of running 100 trials"
      (ok (eq :profile (refused-profile-argument
                        (lambda () (run-property 'profile-check :profile :smok :seed 1)))))
      (ok (eq :profile (refused-profile-argument
                        (lambda () (run-properties '(profile-check) :profile :smok)))))
      (ok (eq :profile (refused-profile-argument
                        (lambda () (replay-property 'profile-check 1 :profile :smok))))))))

(deftest a-trials-argument-is-refused-with-where-the-count-comes-from
  ;; CHECK-FUNCTION takes :TRIALS, so a caller tries it on a property runner too.
  (with-fresh-registry
    (let ((calls 0))
      (cl-spec/src/dsl:defproperty counted-trials () (:trials (:normal 3)) (incf calls))
      (loop for (operator run) in (list (list 'run-property
                                              (lambda ()
                                                (run-property 'counted-trials :trials 50)))
                                        (list 'run-properties
                                              (lambda ()
                                                (run-properties '(counted-trials) :trials 50)))
                                        (list 'replay-property
                                              (lambda ()
                                                (replay-property 'counted-trials 1 :trials 50))))
            for condition = (handler-case (progn (funcall run) nil)
                              (invalid-argument (condition) condition))
            for reason = (and condition (invalid-argument-reason condition))
            do (testing (format nil "~S refuses :TRIALS and points at the declaration" operator)
                 (ok (and condition (eq :trials (invalid-argument-argument condition))))
                 (ok (and (stringp reason)
                          (search "DEFPROPERTY" reason)
                          (search "(:TRIALS (" reason)
                          (search ":PROFILE" reason)))
                 (ok (and (stringp reason) (search reason (princ-to-string condition))))))
      (testing "a refused keyword before or after an accepted one is refused the same way"
        (ok (eq :trials (refused-profile-argument
                         (lambda () (run-property 'counted-trials :seed 1 :trials 50)))))
        (ok (eq :trials (refused-profile-argument
                         (lambda () (run-property 'counted-trials :trials 50 :seed 1))))))
      (testing "no property ran"
        (ok (zerop calls)))
      (testing "the count the declaration names is the one that runs"
        (ok (= 3 (property-result-trials (run-property 'counted-trials :seed 1))))))))

(deftest an-unknown-keyword-refusal-keeps-the-failure-identity-of-an-invalid-argument
  ;; A failure identity records the class of the condition, and a saved
  ;; counterexample is rechecked against it, so the refusal keeps that class.
  (with-fresh-registry
    (cl-spec/src/dsl:defproperty calls-a-runner ((n (range integer 1 3)))
      (:trials (:normal 2))
      (run-property 'no-such-property :trials n))
    (let ((result (run-property 'calls-a-runner :seed 1)))
      (ok (eq :error (property-result-status result)))
      (ok (equal '(:property-condition invalid-argument)
                 (property-result-failure-signature result))))))

(deftest an-unknown-profile-in-a-trials-table-is-refused-at-definition
  (with-fresh-registry
    (testing "DEFPROPERTY refuses a table key that is not a §33 profile"
      (ok (signals (macroexpand-1 '(cl-spec/src/dsl:defproperty typo ((value integer))
                                    (:trials (:nromal 7))
                                    (integerp value)))
                   'invalid-property-form)))
    (testing "every §33 profile is accepted"
      (ok (macroexpand-1 '(cl-spec/src/dsl:defproperty all-profiles ((value integer))
                           (:trials (:smoke 1 :normal 2 :extended 3 :stress 4))
                           (integerp value)))))
    (testing "a property built directly through the CLOS API is refused too"
      (ok (handler-case
              (progn (make-instance 'property
                                    :name 'direct-typo
                                    :arguments nil
                                    :trials '(:nromal 7)
                                    :function (lambda () t))
                     nil)
            (error () t))))))

(deftest run-property-does-not-call-an-empty-run-a-pass
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty budgeted-to-nothing ((x small))
             (:trials (:normal 0))
             (integerp x)))
    (testing "a budget of zero executes nothing, so there is nothing to have passed"
      (let ((result (run-property 'budgeted-to-nothing)))
        (ok (eq :skipped (property-result-status result)))
        (ok (not (eq :passed (property-result-status result))))
        (ok (eql 0 (property-result-trials result)))))))

(deftest run-property-refuses-a-seed-it-cannot-honour
  (with-fresh-registry
    (eval '(cl-spec/src/dsl:defspec small (range integer 1 100)))
    (eval '(cl-spec/src/dsl:defproperty always-holds-here ((x small))
             (:trials (:normal 5))
             (integerp x)))
    (testing "a bad seed is a TYPE-ERROR here as it is everywhere else"
      (ok (handler-case (progn (run-property 'always-holds-here :seed -1) nil)
            (type-error () t)))
      (ok (handler-case (progn (run-property 'always-holds-here :seed "1") nil)
            (type-error () t))))
    (testing "and a result stands in for its own seed"
      (let* ((first-run (run-property 'always-holds-here))
             (replay (run-property 'always-holds-here :seed first-run)))
        (ok (eql (property-result-seed first-run)
                 (property-result-seed replay)))))))

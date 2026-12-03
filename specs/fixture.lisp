;;;; specs/fixture.lisp

(defpackage #:cl-spec/specs/fixture
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:import-from #:cl-spec/specs/registry)
  (:export #:register-fixture-specifications
           #:register-fixture-properties))

(in-package #:cl-spec/specs)

(defun fixture-status (result)
  "Return the verdict recorded by a direct fixture observation."
  (cl-spec:trial-observation-status (fixture-check-result-observation result)))

(defun fixture-checked-count (result)
  "Return how many checked trials the single fixture invocation contributes."
  (if (member (fixture-status result) '(:passed :failed)) 1 0))

(defun fixture-required-error-p (condition)
  "Recognize a declaration lacking the fixture CHECK-FIXTURE requires."
  (eq :fixture-required (cl-spec/src/fixture:fixture-error-reason condition)))

(defun cl-spec/specs/fixture:register-fixture-specifications ()
  "Register direct fixture checks and their observation contracts."
  (defgenerator fresh-fixture-contract-generator ()
    (if (zerop (random 2))
        (cl-spec/self-spec-fixtures:fresh-fixture-contract)
        (self-sort-contract (if (zerop (random 2)) 'identity (make-symbol "PENDING-TARGET")))))
  (defspec fresh-fixture-contract-input (instance-of cl-spec:function-spec)
    (:generator fresh-fixture-contract-generator))
  (defspec-function cl-spec:check-fixture
    "A fixture-less declaration is refused. A fixture with a bound target records its lifecycle."
    (:args (contract fresh-fixture-contract-input) (recipe (range integer 0 30)))
    ;; UNBOUND-TARGET is an UNDEFINED-FUNCTION, reserved even for :SIGNALS contracts.
    (:pre (or (null (cl-spec:function-spec-fixture contract))
              (fboundp (cl-spec:function-spec-name contract))))
    (:cases
     (:with-fixture
      (:when (cl-spec:function-spec-fixture contract))
      (:returns (instance-of cl-spec:fixture-check-result))
      (:post (let* ((saved (fixture-check-result-observation result))
                    (lifecycle (trial-observation-lifecycle saved))
                    (cleanup (getf lifecycle :cleanup)))
               (and (eq (cl-spec:function-spec-name contract) (fixture-check-result-name result))
                    (eql recipe (first (cl-spec:trial-observation-arguments saved)))
                    (case cleanup
                      (:completed (eq :released (getf lifecycle :state)))
                      (:error (and (eq :error (fixture-status result))
                                   (eq :unknown (getf lifecycle :state))))
                      (:not-started (and (eq :error (fixture-status result))
                                         (eq :not-acquired (getf lifecycle :state)))))))))
     (:without-fixture
      (:when (null (cl-spec:function-spec-fixture contract)))
      (:signals (and (type cl-spec/src/fixture:fixture-error)
                     (satisfies fixture-required-error-p))))))
  (defgenerator fresh-fixture-result-generator ()
    (cl-spec/self-spec-fixtures:draw-fixture-check))
  (defspec fresh-fixture-result (instance-of cl-spec:fixture-check-result)
    (:generator fresh-fixture-result-generator))
  (defspec fixture-verdict (member :passed :failed :rejected :error))
  (defspec-function cl-spec:fixture-check-data
    "Fixture projection preserves the saved recipe, verdict, lifecycle and call evidence."
    (:args (observation fresh-fixture-result))
    (:returns (plist (:required (:schema-version (member 2))
                                (:input-kind (member :fixture-recipe))
                                (:record-kind (member :fixture-check))
                                (:execution-mode (member :fixture))
                                (:status fixture-verdict) (:recipe t)
                                (:name symbol) (:reason t) (:failure-phase t)
                                (:lifecycle list) (:observation list))))
    (:post (let ((saved (fixture-check-result-observation observation)))
             (and (eq (fixture-check-result-name observation) (getf result :name))
                  (same-value-p (first (cl-spec:trial-observation-arguments saved))
                                (getf result :recipe))
                  (eq (fixture-status observation) (getf result :status))
                  (eq (cl-spec:trial-observation-reason saved) (getf result :reason))
                  (eq (observation-failure-phase saved) (getf result :failure-phase))
                  (same-value-p (trial-observation-lifecycle saved) (getf result :lifecycle))
                  (same-value-p (trial-observation-call-evidence saved)
                                (getf result :observation)))))))

(defun cl-spec/specs/fixture:register-fixture-properties ()
  "Register the independent reconstruction law."
  (defproperty fixture-reconstruction-is-independent ((recipe (range integer 0 30)))
    "Repeating one recipe starts from the same value and does not overwrite past evidence."
    (:about cl-spec:check-fixture cl-spec:fixture-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (let* ((contract (cl-spec/self-spec-fixtures:fresh-fixture-contract))
           (first (cl-spec:fixture-check-data (cl-spec:check-fixture contract recipe)))
           (second (cl-spec:fixture-check-data (cl-spec:check-fixture contract recipe))))
      (and (eq :passed (getf first :status)) (eq :passed (getf second :status))
           (= (1+ recipe) (getf (getf (getf first :observation) :value) :value))
           (= (1+ recipe) (getf (getf (getf second :observation) :value) :value))
           (eq :released (getf (getf first :lifecycle) :state))
           (eq :released (getf (getf second :lifecycle) :state))))))

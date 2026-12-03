;;;; specs/function-spec.lisp

(defpackage #:cl-spec/specs/function-spec
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:import-from #:cl-spec/specs/validator)
  (:export #:register-trial-outcome-specifications
           #:register-call-schema-specifications
           #:register-rest-argument-property
           #:register-call-check-properties))

(in-package #:cl-spec/specs)

(defun cl-spec/specs/function-spec:register-trial-outcome-specifications ()
  "Register the outcome projection contract and its input domain."
  (defspec target-outcome-data
    (or (member :not-collected)
        (plist (:required (:kind (member :returned)) (:values (list-of t))))
        (plist (:required (:kind (member :signaled))
                          (:condition-type t) (:condition-report (nullable string))))))
  (defgenerator observation-generator ()
    (let ((status (case (random 4) (0 :passed) (1 :rejected) (2 :failed) (t :error))))
      (cl-spec:make-trial-observation
       :status status
       :reason (case status (:failed :predicate-false) (:error :condition) (t nil))
       :signature (case status
                    (:failed '(:property-false))
                    (:error '(:property-condition simple-error))
                    (t nil))
       :outcome (case (random 3)
                  (0 :not-collected)
                  (1 (list :kind :returned :values (list (draw-value))))
                  (t (list :kind :signaled :condition-type 'simple-error
                           :condition-report "sample"))))))
  (defspec observed-trial (instance-of cl-spec:trial-observation)
    (:generator observation-generator))
  (defspec-function cl-spec:trial-observation-outcome
    "Observed target data is distinct from the contract classification."
    (:args (observation observed-trial))
    (:returns target-outcome-data)))

(defun cl-spec/specs/function-spec:register-call-schema-specifications ()
  "Register contracts for binding arguments and projecting their schemas."
  (defspec-function cl-spec:property-call-arguments-p
    "The raw call-shape predicate matches the binding count without running the property."
    (:args (property generated-definition) (arguments (list-of arbitrary-value)))
    (:returns boolean)
    (:post (eq result (= (length arguments)
                         (length (cl-spec:property-arguments property))))))

  (defspec-function cl-spec:property-named-arguments
    "Raw call arguments project onto the property's variable bindings in order."
    (:args (property generated-definition) (arguments (list-of arbitrary-value)))
    (:returns (list-of t))
    (:post (equal result
                  (loop for (name nil) in (cl-spec:property-arguments property)
                        for value in arguments append (list name value)))))

  (defspec-function cl-spec:property-argument-schema
    "A property's argument schema is a Semantic IR spec object."
    (:args (property generated-definition))
    (:returns (instance-of cl-spec:spec)))

  (defspec-function cl-spec:function-spec-argument-schema
    "A contract's argument schema is a Semantic IR spec object."
    (:args (contract function-spec-definition))
    (:returns (instance-of cl-spec:spec))))

(defun cl-spec/specs/function-spec:register-rest-argument-property ()
  "Register the law for checking a call with a rest argument."
  (defproperty rest-projection-agrees-with-target ((seed (range integer 0 1000)))
    "CHECK-FUNCTION binds the whole remaining list exactly as an APPLY target receives it."
    (:about cl-spec:check-function)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((contract
            (make-instance 'cl-spec:function-spec :name 'list
                           :argument-specs '(&rest (tail (list-of integer)))
                           :return-spec 'list
                           :postconditions '((equal result tail))
                           :postcondition-function (lambda (result tail) (equal result tail)))))
      (eq :passed
          (cl-spec:property-result-status
           (cl-spec:check-function contract :trials 5 :seed seed))))))

(defun cl-spec/specs/function-spec:register-call-check-properties ()
  "Register the one-shot call and state observation laws."
  (defproperty one-shot-check-reuses-the-single-trial-classifier ()
    "CHECK-CALL classifies one concrete invocation with the shared trial path."
    (:about cl-spec:check-call cl-spec:call-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    ;; Anonymous contracts are accepted directly as designators, so the law
    ;; needs no registration and cannot collide with another definition.
    (let* ((passing-contract
             (make-instance 'cl-spec:function-spec :name 'list
                            :argument-specs '((x integer))
                            :return-spec 'list
                            :postconditions '((equal result (list x)))
                            :postcondition-function (lambda (result x)
                                                      (equal result (list x)))))
           (failing-contract
             (make-instance 'cl-spec:function-spec :name 'list
                            :argument-specs '((x integer))
                            :return-spec 'string))
           (refusing-contract
             (make-instance 'cl-spec:function-spec :name 'list
                            :argument-specs '((x integer))
                            :return-spec 'list
                            :preconditions '((> x 100))
                            :precondition-function (lambda (x) (> x 100))))
           (passing (cl-spec:check-call passing-contract (list 5)))
           (failing (cl-spec:check-call failing-contract (list 5)))
           (rejected (cl-spec:check-call refusing-contract (list 5)))
           (data (cl-spec:call-check-data passing)))
      (and (eq :passed (cl-spec:call-check-result-status passing))
           (equal '(5) (cl-spec:trial-observation-value
                        (cl-spec:call-check-result-observation passing)))
           (equal '(5) (cl-spec:call-check-result-arguments passing))
           (eq :result (getf data :record-kind))
           (eq :function-spec (getf data :entity-kind))
           (eq :passed (getf data :status))
           (equal '(5) (getf data :arguments))
           (eq :passed (getf (getf data :observation) :status))
           (member (getf data :definition-digest-complete) '(t nil))
           (eq :failed (cl-spec:call-check-result-status failing))
           (eq :return-spec (cl-spec:trial-observation-reason
                             (cl-spec:call-check-result-observation failing)))
           (eq :rejected (cl-spec:call-check-result-status rejected))
           (null (cl-spec:trial-observation-reason
                  (cl-spec:call-check-result-observation rejected))))))
  (defproperty one-shot-check-observes-a-named-case-and-state-once
      ((amount (range integer 1 10)))
    "CHECK-CALL selects one case and checks captured state after one call."
    (:about cl-spec:check-call cl-spec:call-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      ;; The target is the counting fixture; the contract is declared here so
      ;; the law reads a named case and a state-post it wrote itself.
      (cl-spec:defspec-function self-state-observed-target
        (:args (amount (range integer 1 10)))
        (:capture (before *self-state-balance*))
        (:cases
         (:observed
          (:when (>= amount 1))
          (:returns integer)
          (:post (= result amount))
          (:state-post (= *self-state-balance* (- before amount))))))
      (let ((*self-state-balance* 30)
            (*self-state-calls* 0)
            (*self-state-scenario* :correct))
        (let* ((passing (cl-spec:check-call 'self-state-observed-target (list amount)))
               (observation (cl-spec:call-check-result-observation passing))
               (state (cl-spec:trial-observation-state observation)))
          (and (eq :passed (cl-spec:call-check-result-status passing))
               (eq :observed (cl-spec:trial-observation-case observation))
               (= 1 *self-state-calls*)
               (eq :completed (getf (getf state :capture) :status))
               (eq :passed (getf (getf state :state-post) :status))
               (let ((*self-state-balance* 30)
                     (*self-state-calls* 0)
                     (*self-state-scenario* :forget))
                 (let* ((failing (cl-spec:check-call 'self-state-observed-target
                                                     (list amount)))
                        (failing-observation (cl-spec:call-check-result-observation failing))
                        (failing-state (cl-spec:trial-observation-state failing-observation))
                        (data (cl-spec:call-check-data failing)))
                   (and (eq :failed (cl-spec:call-check-result-status failing))
                        (eq :state-post (cl-spec:call-check-result-failure-phase failing))
                        (eq :state-postcondition (cl-spec:trial-observation-reason
                                                  failing-observation))
                        (eq :violation (getf (getf failing-state :state-post) :status))
                        (= 1 *self-state-calls*)
                        (eq :failed (getf data :status))
                        (eq :state-post (getf data :failure-phase))
                        (eq :failed (getf (getf data :observation) :status)))))))))))

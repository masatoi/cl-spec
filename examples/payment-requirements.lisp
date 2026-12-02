;;;; examples/payment-requirements.lisp

(defpackage #:cl-spec/examples/payment-requirements
  (:use #:cl)
  (:import-from #:cl-spec/main #:register-law #:register-law-set #:register-requirements)
  (:import-from #:cl-spec/examples/payment-laws
                #:operation-properties #:execute-payment #:execute-refund
                #:execute-transfer #:process-webhook)
  (:import-from #:cl-spec/laws
                #:effect-idempotent-p #:preserves-observation-p
                #:preserves-invariant-p #:allowed-transition-p)
  (:export #:register-payment-requirements! #:payment-laws))

(in-package #:cl-spec/examples/payment-requirements)

(defparameter *obligation-bindings*
  '((:law effect-idempotency :parameters (:key :same-request)
     :condition :first-effect-applied :domain :small-admitted-requests
     :observation :balances-status-and-keys :execution-model :sequential)
    (:law conservation :condition :admitted :domain :small-admitted-requests
     :observation :sum-of-balances :execution-model :one-call)
    (:law invariant :condition :admitted :domain :small-admitted-requests
     :observation :nonnegative-balances :execution-model :one-call)
    (:law failure-neutrality :condition :rejected :domain :zero-or-unrecognized
     :observation :balances-status-and-keys :execution-model :one-call)
    (:law noninterference :condition :admitted :domain :small-admitted-requests
     :observation :unrelated-account :execution-model :one-call)
    (:law transition :domain :reject-apply-repeat
     :observation :operation-status :execution-model :sequential)))

(defun register-payment-requirements! (registry)
  "Declare the example's ledger and request laws for payment, refund, transfer and webhook.
Call PAYMENT-LAWS:REGISTER-EXAMPLE! separately to register the executable properties."
  (loop for key in *obligation-bindings*
        for helper in '(effect-idempotent-p preserves-observation-p preserves-invariant-p
                        preserves-observation-p preserves-observation-p allowed-transition-p)
        do (register-law (second key) :revision 1 :helpers (list helper) :registry registry))
  (destructuring-bind (idempotency conservation invariant failure noninterference transition)
      *obligation-bindings*
    (register-law-set 'ledger-laws (list conservation invariant noninterference)
                      :registry registry)
    (register-law-set 'request-laws (list idempotency failure transition) :registry registry))
  (register-law-set 'payment-laws '((:law-set ledger-laws) (:law-set request-laws))
                    :registry registry)
  (dolist (target '(execute-payment execute-refund execute-transfer process-webhook))
    (register-requirements target '(payment-laws) :registry registry
                           :bindings (mapcar (lambda (key name)
                                               (list key (list :property name)))
                                             *obligation-bindings*
                                             (operation-properties target))))
  registry)

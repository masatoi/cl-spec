;;;; examples/payment-laws.lisp

(defpackage #:cl-spec/examples/payment-laws
  (:use #:cl)
  (:import-from #:cl-spec/main #:*registry* #:defspec #:defproperty)
  (:import-from #:cl-spec/laws
                #:idempotent-p #:associative-p #:commutative-p #:left-identity-p
                #:right-identity-p #:monotonic-p #:round-trip-p #:equivalence-p
                #:deterministic-p #:effect-idempotent-p #:preserves-observation-p
                #:preserves-invariant-p #:allowed-transition-p)
  (:import-from #:cl-spec/src/backends/check-it)
  (:export #:register-example! #:pure-law-properties #:operation-properties
           #:execute-payment #:execute-refund #:execute-transfer #:process-webhook
           #:payment-effect-idempotency #:payment-conservation #:payment-invariant
           #:payment-failure-neutrality #:payment-noninterference #:payment-transition
           #:refund-effect-idempotency #:refund-conservation #:refund-invariant
           #:refund-failure-neutrality #:refund-noninterference #:refund-transition
           #:transfer-effect-idempotency #:transfer-conservation #:transfer-invariant
           #:transfer-failure-neutrality #:transfer-noninterference #:transfer-transition
           #:webhook-effect-idempotency #:webhook-conservation #:webhook-invariant
           #:webhook-failure-neutrality #:webhook-noninterference #:webhook-transition))

(in-package #:cl-spec/examples/payment-laws)

(defstruct ledger
  "In-memory balances, operation status and applied request keys for one isolated trial."
  (balances (list (cons :customer 100) (cons :merchant 80)
                  (cons :recipient 40) (cons :unrelated 17)))
  (status :pending)
  applied mutation)

(defun balance (ledger account)
  (cdr (assoc account (ledger-balances ledger))))

(defun (setf balance) (amount ledger account)
  (setf (cdr (assoc account (ledger-balances ledger))) amount))

(defun apply-once (ledger status key valid-p effect)
  (let ((request (list status key))
        (mutation (ledger-mutation ledger)))
    (cond
      ((eq mutation :always-reject) :rejected)
      ((and (not (eq mutation :double-effect))
            (member request (ledger-applied ledger) :test #'equal))
       :duplicate)
      ((not valid-p)
       (when (eq mutation :mutate-on-rejection)
         (decf (balance ledger :customer)))
       :rejected)
      (t
       (unless (eq mutation :no-op)
         (funcall effect)
         (when (eq mutation :lose-funds)
           (decf (balance ledger :customer)))
         (push request (ledger-applied ledger))
         (setf (ledger-status ledger) status))
       :applied))))

(defun move-funds (ledger key amount source destination status)
  (apply-once ledger status key (<= 1 amount (balance ledger source))
              (lambda ()
                (decf (balance ledger source) amount)
                (incf (balance ledger destination) amount))))

(defun execute-payment (ledger key amount)
  "Move positive AMOUNT from the customer to the merchant once for KEY."
  (move-funds ledger key amount :customer :merchant :paid))

(defun execute-refund (ledger key amount)
  "Move positive AMOUNT from the merchant to the customer once for KEY."
  (move-funds ledger key amount :merchant :customer :refunded))

(defun execute-transfer (ledger key amount)
  "Move positive AMOUNT from the customer to the recipient once for KEY."
  (move-funds ledger key amount :customer :recipient :transferred))

(defun process-webhook (ledger event-id recognized-p)
  "Record one notification for a recognized EVENT-ID and preserve balances."
  (apply-once ledger :notified event-id recognized-p (lambda () nil)))

(defun snapshot (ledger)
  (list :balances (copy-tree (ledger-balances ledger))
        :applied (copy-tree (ledger-applied ledger))
        :status (ledger-status ledger)))

(defun expected-effect (operation)
  ;; This table states the destination and status expected by the properties.
  (ecase operation
    (execute-payment (values :paid :merchant))
    (execute-refund (values :refunded :customer))
    (execute-transfer (values :transferred :recipient))
    (process-webhook (values :notified nil))))

(defun attempt (operation ledger key amount)
  (funcall operation ledger key (if (eq operation 'process-webhook) (plusp amount) amount)))

(defun applied-p (result)
  (eq result :applied))

(defun check-effect-idempotency (operation amount mutation)
  (let ((ledger (make-ledger :mutation mutation))
        (key amount))
    (multiple-value-bind (status destination) (expected-effect operation)
      (effect-idempotent-p
       (lambda () (attempt operation ledger key amount))
       (lambda () (snapshot ledger))
       (lambda (before after outcome)
         ;; A success-shaped return or unchanged first state cannot satisfy the law.
         (and (applied-p outcome)
              (eq status (getf after :status))
              (equal (getf after :applied) (list (list status key)))
              (or (null destination)
                  (= (cdr (assoc destination (getf after :balances)))
                     (+ (cdr (assoc destination (getf before :balances))) amount)))))
       (lambda (outcome) (eq outcome :duplicate))))))

(defun total-funds (ledger)
  (reduce #'+ (ledger-balances ledger) :key #'cdr))

(defun check-conservation (operation amount mutation)
  (let ((ledger (make-ledger :mutation mutation)))
    (preserves-observation-p
     (lambda () (attempt operation ledger amount amount))
     (lambda () (total-funds ledger))
     #'applied-p :test #'=)))

(defun check-invariant (operation amount mutation)
  (let ((ledger (make-ledger :mutation mutation)))
    (preserves-invariant-p
     (lambda () (attempt operation ledger amount amount))
     (lambda () (every (lambda (entry) (<= 0 (cdr entry))) (ledger-balances ledger)))
     #'applied-p)))

(defun check-failure-neutrality (operation amount mutation)
  (let ((ledger (make-ledger :mutation mutation)))
    (preserves-observation-p
     (lambda () (attempt operation ledger amount 0))
     (lambda () (snapshot ledger))
     (lambda (outcome) (eq outcome :rejected)))))

(defun check-noninterference (operation amount mutation)
  (let ((ledger (make-ledger :mutation mutation)))
    (preserves-observation-p
     (lambda () (attempt operation ledger amount amount))
     (lambda () (balance ledger :unrelated))
     #'applied-p :test #'=)))

(defun check-transition (operation amount mutation)
  (let ((ledger (make-ledger :mutation mutation))
        (status (expected-effect operation)))
    (flet ((observe () (ledger-status ledger))
           (allowed-p (before after outcome)
             (case outcome
               (:applied (and (eq before :pending) (eq after status)))
               (:duplicate (and (eq before status) (eq after status)))
               (:rejected (eq before after)))))
      (and (allowed-transition-p (lambda () (attempt operation ledger amount 0))
                                 #'observe #'allowed-p)
           (allowed-transition-p (lambda () (attempt operation ledger amount amount))
                                 #'observe #'allowed-p)
           (allowed-transition-p (lambda () (attempt operation ledger amount amount))
                                 #'observe #'allowed-p)
           (eq (ledger-status ledger) status)))))

(defun pure-law-properties ()
  "Return a fresh list of the example's eight pure property names."
  (list 'pure-idempotency 'pure-associativity 'pure-commutativity 'pure-identity
        'pure-monotonicity 'pure-round-trip 'pure-equivalence 'pure-determinism))

(defun operation-properties (operation)
  "Return names of the six properties about one of the four example operations."
  (ecase operation
    (execute-payment
     (list 'payment-effect-idempotency 'payment-conservation 'payment-invariant
           'payment-failure-neutrality 'payment-noninterference 'payment-transition))
    (execute-refund
     (list 'refund-effect-idempotency 'refund-conservation 'refund-invariant
           'refund-failure-neutrality 'refund-noninterference 'refund-transition))
    (execute-transfer
     (list 'transfer-effect-idempotency 'transfer-conservation 'transfer-invariant
           'transfer-failure-neutrality 'transfer-noninterference 'transfer-transition))
    (process-webhook
     (list 'webhook-effect-idempotency 'webhook-conservation 'webhook-invariant
           'webhook-failure-neutrality 'webhook-noninterference 'webhook-transition))))

(defmacro define-operation-laws (operation mutation &rest names)
  (cons 'progn
        (mapcar (lambda (name checker text)
                  `(defproperty ,name ((amount cents))
                     ,text
                     (:about ,operation)
                     (:trials (:normal 20))
                     (,checker ',operation amount ,mutation)))
                names
                '(check-effect-idempotency check-conservation check-invariant
                  check-failure-neutrality check-noninterference check-transition)
                '("The first effect occurs and the same request has no further effect."
                  "A successful request preserves the sum of balances."
                  "A successful request preserves nonnegative balances."
                  "A rejected request preserves balances, status and applied keys."
                  "A successful request preserves the balance of the unrelated account."
                  "The request follows the allowed lifecycle for its outcomes."))))

(defun register-pure-properties ()
  (defproperty pure-idempotency ((x small-integer))
    (:trials (:normal 20))
    (and (idempotent-p #'abs x) (idempotent-p (lambda (n) (max n 0)) x)))
  (defproperty pure-associativity ((x small-integer) (y small-integer) (z small-integer))
    (:trials (:normal 20))
    (associative-p #'+ x y z))
  (defproperty pure-commutativity ((x small-integer) (y small-integer))
    (:trials (:normal 20))
    (commutative-p #'max x y))
  (defproperty pure-identity ((x small-integer))
    (:trials (:normal 20))
    (and (left-identity-p #'+ 0 x) (right-identity-p #'+ 0 x)))
  (defproperty pure-monotonicity ((x small-integer) (delta cents))
    (:trials (:normal 20))
    (monotonic-p (lambda (n) (* 2 n)) x (+ x delta) #'<= #'<=))
  (defproperty pure-round-trip ((x small-integer))
    (:trials (:normal 20))
    (flet ((decimal (n) (format nil "~D" n)))
      (and (round-trip-p #'decimal #'parse-integer x)
           (round-trip-p #'parse-integer #'decimal (decimal x)))))
  (defproperty pure-equivalence ((x small-integer) (y small-integer) (z small-integer))
    (:trials (:normal 20))
    (flet ((same-residue-p (a b) (= (mod a 10) (mod b 10))))
      (and (equivalence-p #'same-residue-p x y z)
           (equivalence-p #'same-residue-p x (+ x (* 10 y)) (+ x (* 10 z))))))
  (defproperty pure-determinism ((x small-integer) (y small-integer))
    (:trials (:normal 20))
    (deterministic-p #'+ (list x y))))

(defun register-example! (registry &key mutation)
  "Register the example properties into REGISTRY, optionally introducing a named fault.
MUTATION is NIL or one of :DOUBLE-EFFECT, :LOSE-FUNDS, :MUTATE-ON-REJECTION, :NO-OP
and :ALWAYS-REJECT. Every property evaluation owns its entire in-memory ledger."
  (check-type mutation
              (member nil :double-effect :lose-funds :mutate-on-rejection :no-op :always-reject))
  (let ((*registry* registry))
    (defspec cents (range integer 1 10))
    (defspec small-integer (range integer -20 20))
    (register-pure-properties)
    (define-operation-laws execute-payment mutation
      payment-effect-idempotency payment-conservation payment-invariant
      payment-failure-neutrality payment-noninterference payment-transition)
    (define-operation-laws execute-refund mutation
      refund-effect-idempotency refund-conservation refund-invariant
      refund-failure-neutrality refund-noninterference refund-transition)
    (define-operation-laws execute-transfer mutation
      transfer-effect-idempotency transfer-conservation transfer-invariant
      transfer-failure-neutrality transfer-noninterference transfer-transition)
    (define-operation-laws process-webhook mutation
      webhook-effect-idempotency webhook-conservation webhook-invariant
      webhook-failure-neutrality webhook-noninterference webhook-transition))
  registry)

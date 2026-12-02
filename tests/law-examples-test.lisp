;;;; tests/law-examples-test.lisp

(defpackage #:cl-spec/tests/law-examples-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry #:list-properties #:run-property
                #:property-result-status #:property-result-shrunk-counterexample
                #:property-data #:*generator-backend* #:make-counterexample-artifact
                #:serialize-counterexample-artifact #:deserialize-counterexample-artifact
                #:recheck-counterexample)
  (:import-from #:cl-spec/laws
                #:idempotent-p #:associative-p #:commutative-p #:left-identity-p
                #:right-identity-p #:monotonic-p #:round-trip-p #:equivalence-p
                #:deterministic-p #:effect-idempotent-p)
  (:import-from #:cl-spec/examples/payment-laws
                #:register-example! #:operation-properties #:pure-law-properties
                #:execute-payment #:execute-refund #:execute-transfer #:process-webhook
                #:make-ledger #:payment-effect-idempotency))

(in-package #:cl-spec/tests/law-examples-test)

(defun result-status (name registry)
  (property-result-status (run-property name :registry registry :seed 42)))

(deftest pure-checkers-use-ordinary-lisp-arguments
  (testing "operation and comparison can vary independently"
    (ok (idempotent-p #'abs -10 :test #'=))
    (ok (idempotent-p #'string-upcase "aBb" :test #'string=))
    (ok (not (idempotent-p #'1+ 10)))
    (ok (associative-p #'append '(1) '(2) '(3)))
    (ok (not (commutative-p #'append '(1) '(2))))
    (ok (left-identity-p #'append nil '(1 2)))
    (ok (right-identity-p #'append nil '(1 2)))
    (ok (monotonic-p #'abs 0 2 #'<= #'<=))
    (ok (not (monotonic-p #'abs -4 -2 #'<= #'<=)))
    (ok (round-trip-p #'1+ #'1- 11))
    (ok (not (equivalence-p #'< 1 2 3)))
    (ok (let ((counter 0))
          (not (deterministic-p (lambda () (incf counter)) nil))))))

(deftest determinism-observes-each-result-before-the-next-call
  (testing "default EQUAL comparisons capture the contents of reused lists"
    (let ((cell (list 0)))
      (ok (not (deterministic-p (lambda () (incf (car cell)) cell) nil)))
      (ok (= 2 (car cell)))))
  (testing "explicit EQUAL also captures mutable strings"
    (let ((buffer (copy-seq "a")))
      (ok (not (deterministic-p
                (lambda ()
                  (setf (char buffer 0) (if (char= (char buffer 0) #\a) #\b #\a))
                  buffer)
                nil :test 'equal)))))
  (testing "EQUAL still compares ordinary vectors by identity, even within a list"
    (let ((vector (vector 0)))
      (ok (deterministic-p (lambda () (list vector)) nil))))
  (testing "a custom comparator and observer can check reused vector contents"
    (let ((buffer (vector 0)))
      (ok (not (deterministic-p (lambda () (incf (aref buffer 0)) buffer)
                               nil :test #'equalp :observe #'copy-seq)))))
  (testing "an identity comparison still sees the original values"
    (let ((cell (list 0)))
      (ok (deterministic-p (lambda () (incf (car cell)) cell) nil :test #'eq)))))

(deftest payment-laws-run-as-standard-properties
  (let* ((*registry* (make-hash-table-registry))
         (registry (register-example! (make-hash-table-registry)))
         (operations '(execute-payment execute-refund execute-transfer process-webhook))
         (names (append (pure-law-properties) (mapcan #'operation-properties operations))))
    (testing "the example owns its definitions"
      (ok (null (list-properties)))
      (ok (= 32 (length names)))
      (ok (= 32 (length (remove-duplicates names))))
      (ok (= 32 (length (list-properties registry)))))
    (dolist (name names)
      (testing (format nil "~S passes through the existing runner" name)
        (ok (eq :passed (result-status name registry)))))))

(deftest payment-mutants-name-the-violated-property
  (dolist (entry '((:double-effect 0)
                   (:lose-funds 1)
                   (:mutate-on-rejection 3)
                   (:no-op 0)
                   (:always-reject 0)))
    (destructuring-bind (mutation property-index) entry
      (let ((registry (register-example! (make-hash-table-registry) :mutation mutation))
            (name (nth property-index (operation-properties 'execute-payment))))
        (testing (format nil "~S is detected by ~S" mutation name)
          (ok (eq :failed (result-status name registry)))))))
  (let ((registry (register-example! (make-hash-table-registry) :mutation :double-effect)))
    (testing "deduplication matters for webhooks even with no funds moving"
      (ok (eq :failed (result-status (first (operation-properties 'process-webhook))
                                     registry))))))

(deftest effect-idempotency-observes-independent-snapshots
  (let ((live (list 0))
        (calls 0))
    (testing "both invocations run, and destructive updates cannot rewrite an observation"
      (ok (not (effect-idempotent-p
                (lambda () (incf calls) (incf (car live)) :applied)
                (lambda () (copy-list live))
                (lambda (before after result)
                  (and (eq result :applied) (= (car after) (1+ (car before)))))
                (lambda (result) (member result '(:applied :duplicate))))))
      (ok (= 2 calls)))))

(deftest payment-retry-can-consume-the-entire-initial-balance
  (let ((ledger (make-ledger)))
    (ok (eq :applied (execute-payment ledger 42 100)))
    (ok (eq :duplicate (execute-payment ledger 42 100)))))

(deftest payment-counterexample-is-rechecked-with-fresh-state
  (let* ((broken (register-example! (make-hash-table-registry) :mutation :double-effect))
         (repaired (register-example! (make-hash-table-registry)))
         (name 'payment-effect-idempotency)
         (result (run-property name :registry broken :seed 42))
         (broken-definition (property-data name :registry broken))
         (repaired-definition (property-data name :registry repaired))
         (artifact (deserialize-counterexample-artifact
                    (serialize-counterexample-artifact (make-counterexample-artifact result))))
         (*generator-backend* nil))
    (testing "the existing shrinker and wire format use only the amount"
      (ok (equal '(1) (cdr (property-result-shrunk-counterexample result)))))
    (testing "declaration digests exclude the captured mutation switch"
      (ok (getf broken-definition :definition-digest-complete))
      (ok (equal (getf broken-definition :definition-digest)
                 (getf repaired-definition :definition-digest)))
      (ok (member :captured-state (getf broken-definition :digest-exclusions))))
    (testing "direct recheck reruns the saved example independently of the generator"
      (ok (eq :same-failure
              (getf (recheck-counterexample artifact :registry broken :state-policy :stateless)
                    :status)))
      (ok (eq :passed
              (getf (recheck-counterexample artifact :registry repaired :state-policy :stateless)
                    :status))))))

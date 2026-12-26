;;;; specs/mutation.lisp

(defpackage #:cl-spec/specs/mutation
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:import-from #:cl-spec/mutation)
  (:export #:register-mutation-specifications))

(in-package #:cl-spec/specs)

(defun mutation-check-arguments (x)
  "Create one isolated comparison with matching and mismatched postcondition positions."
  (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
    (defspec-function cl-spec/mutation:target
      (:args (n integer)) (:returns integer) (:post (integerp result) (= result n)))
    (flet ((candidate (id index)
             (list :id id :role :mutant :function #'1+ :witness (list x)
                   :expected (list :return-value :postcondition (list :post-form index)))))
      (list :identity (list (list :id :original :role :reference :function #'identity)
                            (candidate :matched 1) (candidate :other 0))
            :examples (list (list x)) :revision "self-1" :registry cl-spec:*registry*))))

(defun cl-spec/specs/mutation:register-mutation-specifications ()
  "Register the optional comparison contract and its clause identity law. Return the law's name."
  (defgenerator self-mutation-arguments () (mutation-check-arguments 0))
  (defspec-function cl-spec/mutation:check-mutations
    "A direct report records the supplied settings and preserves candidate order."
    (:args (name keyword) (entries list)
           &key ((:revision revision) string) ((:examples examples) list) ((:registry reg) t))
    (:args-generator self-mutation-arguments)
    (:returns (plist (:required (:record-kind (member :mutation-report))
                                (:schema-version (member 1)) (:rows list) (:counts list))))
    (:post (eq name (getf result :contract))
           (equal revision (getf result :revision))
           (equal examples (getf result :examples))
           (equal (mapcar (lambda (e) (getf e :id)) entries)
                  (mapcar (lambda (r) (getf r :id)) (getf result :rows)))))
  (defproperty mutation-detections-require-an-exact-clause ((x (range integer -500 500)))
    "Changing only the expected clause turns a detection into an investigation."
    (:about cl-spec/mutation:check-mutations)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (let* ((report (apply #'cl-spec/mutation:check-mutations (mutation-check-arguments x)))
           (rows (getf report :rows))
           (match (getf (second rows) :fixed))
           (recheck (getf match :recheck)))
      (and (eq :accepted (getf (getf (first rows) :fixed) :verdict))
           (eq :detected (getf match :verdict))
           (eq :investigate (getf (getf (third rows) :fixed) :verdict))
           (eq :passed (getf (getf recheck :reference) :status))
           (equal (list x) (getf (getf recheck :candidate) :arguments)))))
  'mutation-detections-require-an-exact-clause)

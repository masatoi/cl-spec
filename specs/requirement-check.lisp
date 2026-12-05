;;;; specs/requirement-check.lisp

(defpackage #:cl-spec/specs/requirement-check
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-requirement-properties))

(in-package #:cl-spec/specs)

(defvar *self-requirement-calls* 0
  "Target calls made in the current requirement self-check.")

(defun self-requirement-value (value)
  "Count this invocation and return VALUE."
  (incf *self-requirement-calls*)
  value)

(defun set-self-requirement-policy (minimum)
  "Set the checked trial minimum while preserving the obligation and binding."
  (cl-spec:register-requirements
   'self-requirement-value '(self-suite-requirements)
   :bindings '(((:law self-value-law :domain :one)
                (:property self-required-value)))
   :policy (list :policy-version 1
                 :requirements (list (list :kind :min-checked-trials :count minimum)))))

(defun declare-self-requirement ()
  "Register the law and its scoped obligation in the current registry."
  (cl-spec:register-law 'self-value-law :revision 1)
  (cl-spec:register-law-set 'self-suite-requirements '((:law self-value-law :domain :one)))
  (set-self-requirement-policy 1))

(defun cl-spec/specs/requirement-check:register-requirement-properties ()
  "Register laws for missing bindings, violations, policy and declaration freshness."
  (defproperty requirement-check-distinguishes-missing-specification-and-violation
      ((seed (range integer 0 100000)))
    "An unresolved binding yields no execution evidence and a failed property yields a violation."
    (:about cl-spec:register-law-set cl-spec:requirements-data
            cl-spec:list-requirement-targets cl-spec:check-requirements)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
          (*self-requirement-calls* 0))
      (declare-self-requirement)
      (let* ((plan (cl-spec:requirements-data 'self-requirement-value))
             (planned (first (getf plan :obligations)))
             (missing (cl-spec:check-requirements 'self-requirement-value :seeds (list seed))))
        (defproperty self-required-value ((value (member 1)))
          (:about self-requirement-value)
          (:trials (:normal 1))
          (zerop (self-requirement-value value)))
        (let* ((failed (cl-spec:check-requirements 'self-requirement-value :seeds (list seed)))
               (obligations (getf failed :obligations))
               (row (first obligations))
               (evidence (getf failed :evidence))
               (saved (first evidence)))
          (and (equal '(self-requirement-value)
                      (cl-spec:list-requirement-targets :law 'self-value-law
                                                       :law-set 'self-suite-requirements))
               (= 1 (length (getf plan :obligations)) (length obligations) (length evidence)
                  *self-requirement-calls*)
               (equal '(self-suite-requirements) (getf planned :from-sets))
               (equal '(:property self-required-value) (getf planned :specification))
               (eq :missing (getf planned :binding-status))
               (eq :unsatisfied (getf missing :verdict))
               (eq :unsatisfied (getf failed :verdict))
               (eq :missing-specification (getf (first (getf missing :obligations)) :status))
               (null (getf missing :evidence))
               (null (getf missing :suite))
               (eq :bound (getf row :binding-status))
               (eq :violation (getf row :status))
               (eq :failed (getf saved :execution-status))
               (getf saved :violation-p))))))
  (defproperty requirement-evidence-follows-policy-and-law-revision
      ((seed (range integer 0 100000)))
    "Reassessment applies current policy to saved trials and expires evidence on a law revision."
    (:about cl-spec:register-law cl-spec:register-requirements
            cl-spec:check-requirements cl-spec:assess-requirements)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
          (*self-requirement-calls* 0))
      (declare-self-requirement)
      (defproperty self-required-value ((value (member 1)))
        (:about self-requirement-value)
        (:trials (:normal 2))
        (= value (self-requirement-value value)))
      (let* ((checked (cl-spec:check-requirements 'self-requirement-value :seeds (list seed)))
             (saved (getf checked :evidence))
             (unchanged (cl-spec:assess-requirements 'self-requirement-value :evidence saved)))
        (set-self-requirement-policy 3)
        (let ((short (cl-spec:assess-requirements 'self-requirement-value :evidence saved)))
          (cl-spec:register-law 'self-value-law :revision 2)
          (let* ((revised (cl-spec:assess-requirements 'self-requirement-value :evidence saved))
                 (short-row (first (getf short :obligations)))
                 (revised-row (first (getf revised :obligations))))
            (and (= 2 *self-requirement-calls*)
                 (= 1 (length saved))
                 (eq :passed (getf (first saved) :execution-status))
                 (eq :satisfied (getf checked :verdict))
                 (eq :satisfied (getf unchanged :verdict))
                 (eq :unsatisfied (getf short :verdict))
                 (eq :unsatisfied (getf revised :verdict))
                 (eq :insufficient-evidence (getf short-row :status))
                 (eq :declarations-match (getf (first (getf short-row :evidence)) :freshness))
                 (eq :stale-evidence (getf revised-row :status))
                 (eq :stale (getf (first (getf revised-row :evidence)) :freshness)))))))))

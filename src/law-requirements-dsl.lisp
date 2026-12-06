;;;; src/law-requirements-dsl.lisp

(defpackage #:cl-spec/src/law-requirements-dsl
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:import-from #:cl-spec/src/law-requirements
                #:register-law #:register-law-set #:register-requirements)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:export #:deflaw #:deflaw-set #:defrequirements))

(in-package #:cl-spec/src/law-requirements-dsl)

(defun law-clause-error (operator clause reason)
  (error 'invalid-argument :operator operator :argument :clause
                           :datum clause :reason reason))

(defun law-clause-arguments (operator clause)
  (unless (and (consp clause) (finite-list-p clause))
    (law-clause-error operator clause "expected a nonempty proper clause"))
  (rest clause))

(defun check-law-clause-arity (operator clause arity)
  (unless (= (length (rest clause)) arity)
    (law-clause-error operator clause (format nil "expected ~D clause argument~:P" arity))))

(defmacro deflaw (name &body clauses)
  "Register NAME as a law in the current registry.
An optional documentation string precedes a required (:REVISION N) and an
optional (:HELPERS NAME ...). Revision and helper names are literal data."
  (let ((description (when (stringp (first clauses)) (pop clauses)))
        (revision nil)
        (helpers nil)
        (seen nil))
    (dolist (clause clauses)
      (let ((arguments (law-clause-arguments 'deflaw clause))
            (kind (first clause)))
        (when (member kind seen)
          (law-clause-error 'deflaw clause "repeated law clause"))
        (push kind seen)
        (case kind
          (:revision
           (check-law-clause-arity 'deflaw clause 1)
           (setf revision (first arguments)))
          (:helpers (setf helpers arguments))
          (otherwise (law-clause-error 'deflaw clause "unknown law clause")))))
    (unless (member :revision seen)
      (law-clause-error 'deflaw clauses "expected a :REVISION clause"))
    `(register-law ',name :revision ',revision :description ,description :helpers ',helpers)))

(defmacro deflaw-set (name &body clauses)
  "Register NAME as a law set in the current registry.
Use (:LAW NAME &REST SCOPE) for a scoped obligation, (:LAWS NAME ...) for one
or more unscoped obligations, and (:LAW-SET NAME) for a nested set."
  (let ((members nil))
    (dolist (clause clauses)
      (let ((arguments (law-clause-arguments 'deflaw-set clause)))
        (case (first clause)
          ((:law :law-set) (push clause members))
          (:laws
           (unless arguments
             (law-clause-error 'deflaw-set clause "expected at least one law name"))
           (dolist (law arguments)
             (push (list :law law) members)))
          (otherwise (law-clause-error 'deflaw-set clause "unknown law set clause")))))
    `(register-law-set ',name ',(nreverse members))))

(defmacro defrequirements (target &body clauses)
  "Register TARGET's law requirements in the current registry.
Use (:INCLUDE SET ...) for one or more sets, (:BIND OBLIGATION SPECIFICATION)
for each typed binding, and optionally (:POLICY PLIST). An OBLIGATION is
(:LAW NAME &REST SCOPE) or a bare NAME for the exact unscoped obligation."
  (let ((sets nil)
        (bindings nil)
        (policy nil)
        (policy-seen-p nil))
    (dolist (clause clauses)
      (let ((arguments (law-clause-arguments 'defrequirements clause)))
        (case (first clause)
          (:include
           (unless arguments
             (law-clause-error 'defrequirements clause "expected at least one law set name"))
           (dolist (set arguments)
             (push set sets)))
          (:bind
           (check-law-clause-arity 'defrequirements clause 2)
           (destructuring-bind (obligation specification) arguments
             (push (list (if (symbolp obligation) (list :law obligation) obligation)
                         specification)
                   bindings)))
          (:policy
           (when policy-seen-p
             (law-clause-error 'defrequirements clause "repeated :POLICY clause"))
           (check-law-clause-arity 'defrequirements clause 1)
           (setf policy (first arguments)
                 policy-seen-p t))
          (otherwise
           (law-clause-error 'defrequirements clause "unknown requirements clause")))))
    `(register-requirements ',target ',(nreverse sets)
                            :bindings ',(nreverse bindings) :policy ',policy)))

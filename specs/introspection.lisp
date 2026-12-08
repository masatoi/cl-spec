;;;; specs/introspection.lisp

(defpackage #:cl-spec/specs/introspection
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:import-from #:cl-spec/specs/schema)
  (:export #:register-spec-projections
           #:register-definition-projections
           #:register-introspection-properties
           #:register-function-projection-property))

(in-package #:cl-spec/specs)

(defun cl-spec/specs/introspection:register-spec-projections ()
  "Register the SPEC-DATA and SEMANTIC-DATA projection contracts."
  (defspec-function spec-data
    (:args (contract-spec resolved-designator))
    (:returns spec-description-data))
  (defspec-function semantic-data
    (:args (name arbitrary-symbol))
    (:returns list)
    (:post (eq name (getf result :symbol))
           (equal (getf result :properties-about) (properties-for name)))))

(defun cl-spec/specs/introspection:register-definition-projections ()
  "Register the function and property definition projection contracts."
  (defspec-function cl-spec:function-spec-data
    "The function-spec projection carries the v1 envelope and the contract's clauses."
    (:args (designator registered-function-spec))
    (:returns function-spec-description-data))

  (defspec-function cl-spec:property-data
    "The property projection carries the v1 envelope and the property's declaration."
    (:args (designator registered-property))
    (:returns property-description-data))

  (defspec-function cl-spec:definition-description
    "A definition describes its declaration, children, registry links and completeness."
    (:args (definition generated-definition))
    (:returns (values
               (plist (:required (:entity-kind (member :property)) (:name symbol)))
               (list-of t) (list-of t) boolean))))

(defun cl-spec/specs/introspection:register-introspection-properties ()
  "Register laws for semantic and digest metadata projections."
  (defproperty introspection-preserves-spec-semantics ((spec spec-object))
    "SPEC-DATA retains source and kind in its v1 definition envelope (§38.1)."
    (:about spec-data spec-kind spec-source-form)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((data (spec-data spec)))
      (and (validp 'spec-description-data data)
           (eq (spec-kind spec) (getf data :kind))
           (equal (spec-source-form spec) (getf data :source-form)))))
  (defproperty digest-details-agree-with-metadata ((definition digest-definition))
    "Digest omissions agree with captured metadata; exclusions do not erase completeness (§38.1)."
    (:about cl-spec:definition-digest cl-spec:definition-metadata)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (multiple-value-bind (digest complete omissions) (cl-spec:definition-digest definition)
      (let ((metadata (cl-spec:definition-metadata definition :capabilities nil)))
        (and (equal digest (getf metadata :definition-digest))
             (eq complete (getf metadata :definition-digest-complete))
             (equal omissions (getf metadata :digest-omissions))
             (digest-details-consistent-p metadata)
             (validp (normalize-spec-form '(list-of digest-omission-data)) omissions)
             (not (null (member :captured-state (getf metadata :digest-exclusions)))))))))

(defun cl-spec/specs/introspection:register-function-projection-property ()
  "Register the law for projecting function cases, state and condition names."
  (defproperty function-spec-projection-retains-declared-state ()
    "FUNCTION-SPEC-DATA keeps cases, state clauses and aligned condition names."
    (:about cl-spec:function-spec-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((fixtures (function-projection-fixtures))
           (registry (getf fixtures :registry))
           (expected *function-projection-expectations*)
           (plain (cl-spec:function-spec-data (getf fixtures :plain) :registry registry))
           (cases (cl-spec:function-spec-data (getf fixtures :cases) :registry registry))
           (state (cl-spec:function-spec-data (getf fixtures :state) :registry registry))
           (declared (getf cases :cases))
           (declared-state (getf state :cases)))
      (and
       ;; A contract that declares none of the clauses invents none of the keys.
       (null (getf plain :capture))
       (null (getf plain :state-post))
       (null (getf plain :cases))
       (null (getf plain :case-selection))
       (eq :absent (getf plain :condition-names :absent))
       ;; Case names, order, guards and outcomes survive the projection.  The
       ;; expectations carry the fixture's own symbols, so EQUAL checks symbol
       ;; identity; a same-named symbol from another package is rejected.
       (eq (getf expected :case-selection) (getf cases :case-selection))
       (equal (getf expected :case-names)
              (mapcar (lambda (case) (getf case :name)) declared))
       (equal (getf expected :case-outcomes)
              (mapcar (lambda (case) (getf case :outcome)) declared))
       (equal (getf expected :admitted-when) (getf (first declared) :when))
       (equal (getf expected :refused-when) (getf (second declared) :when))
       (equal (getf expected :admitted-postconditions)
              (getf (first declared) :postconditions))
       (null (getf (first declared) :state-post))
       (equal (getf expected :admitted-condition-names)
              (getf (first declared) :condition-names))
       (eq :absent (getf (second declared) :condition-names :absent))
       ;; Capture names, order and source form survive, on the contract not the case.
       (equal (getf expected :state-capture) (getf state :capture))
       (null (getf state :state-post))
       (equal (getf expected :state-preconditions) (getf state :preconditions))
       (equal (getf expected :state-condition-names) (getf state :condition-names))
       ;; The case state-post stays attached to the case that declared it.
       (equal (getf expected :state-case-state-post)
              (getf (first declared-state) :state-post))
       (null (getf (second declared-state) :state-post))
       (equal (getf expected :state-case-condition-names)
              (getf (first declared-state) :condition-names))))))

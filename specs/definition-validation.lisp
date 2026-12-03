;;;; specs/definition-validation.lisp

(defpackage #:cl-spec/specs/definition-validation
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-definition-validation-specifications))

(in-package #:cl-spec/specs)

(defun cl-spec/specs/definition-validation:register-definition-validation-specifications ()
  "Register contracts for validated definitions and custom shrinkers."
  (defgenerator custom-generator-definition-generator ()
    (make-instance 'cl-spec:custom-generator :name 'generated-custom-generator
                   :function (lambda () 4)
                   :shrinker (when (zerop (random 2))
                               (lambda (value) (if (zerop value) nil (list 0))))))
  (defspec custom-generator-definition
    (instance-of cl-spec:custom-generator)
    (:generator custom-generator-definition-generator))
  (defspec-function cl-spec:custom-generator-shrinker
    "A custom generator exposes an optional callable shrink strategy."
    (:args (generator custom-generator-definition))
    (:returns (nullable function)))
  (defgenerator definition-generator ()
    (make-instance 'cl-spec:property :name 'generated-definition
                                    :arguments '((x integer)) :function #'identity))
  (defspec generated-definition (instance-of cl-spec:property)
    (:generator definition-generator))
  (defspec-function cl-spec:validate-definition
    "A valid programmatic definition preserves its object identity."
    (:args (definition generated-definition))
    (:returns (instance-of cl-spec:property))
    (:post (eq result definition))))

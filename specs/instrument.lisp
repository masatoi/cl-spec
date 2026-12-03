;;;; specs/instrument.lisp

(defpackage #:cl-spec/specs/instrument
  (:use #:cl)
  (:import-from #:cl-spec/specs/package #:register-instrumentation-specifications)
  (:export #:register-instrumentation-specifications))

(in-package #:cl-spec/specs)

(defun self-instrumentation-target (value)
  "Identity function the instrumentation self-laws wrap and call."
  value)

(defun register-instrumentation-specifications ()
  "Register the optional instrumentation API contracts after CL-SPEC/INSTRUMENT is loaded.
Return the INSTRUMENTATION-STATUS name. This bundle never loads the instrumentation
system itself, so every instrumentation symbol is resolved here by name."
  (let* ((package (find-package "CL-SPEC/INSTRUMENT"))
         (name (and package (find-symbol "INSTRUMENTATION-STATUS" package))))
    (unless (and name (fboundp name))
      (error "Load CL-SPEC/INSTRUMENT before registering its specifications."))
    (flet ((instrumentation-symbol (string)
             (multiple-value-bind (symbol status) (find-symbol string package)
               (unless (and symbol (eq status :external))
                 (error "CL-SPEC/INSTRUMENT does not export ~A." string))
               symbol)))
      (let ((instrument (instrumentation-symbol "INSTRUMENT-FUNCTION"))
            (uninstrument (instrumentation-symbol "UNINSTRUMENT-FUNCTION"))
            (instrumented-p (instrumentation-symbol "INSTRUMENTED-FUNCTION-P"))
            (refresh (instrumentation-symbol "REFRESH-INSTRUMENTATION"))
            (unsupported (instrumentation-symbol "UNSUPPORTED-INSTRUMENTATION-TARGET"))
            (violation (instrumentation-symbol "INSTRUMENTATION-VIOLATION")))
        (cl-spec:register-function-spec
         (make-instance
          'cl-spec:function-spec :name name
          :argument-specs '((name (member uninstalled-self-target)))
          :return-spec
          '(plist (:required
                    (:status (member :not-installed :current :stale :indeterminate))
                    (:reasons (list-of keyword))
                    (:installed-digest-omissions (or (member :not-collected) (list-of t)))
                    (:current-digest-omissions (or (member :not-collected) (list-of t)))
                    (:digest-exclusions (or (member :not-collected) (list-of keyword)))
                    (:dependency-status (member :unchanged :changed :indeterminate))))
          :source-form '(instrumentation-status-shape)
          :documentation
          "Instrumentation status always identifies freshness and comparison limits."))
        (cl-spec:register-function-spec
         (make-instance 'cl-spec:function-spec
                        :name 'self-instrumentation-target
                        :argument-specs '((value integer))
                        :return-spec 'integer
                        :source-form '(self-instrumentation-target)
                        :documentation "Identity contract the instrumentation self-laws wrap."))
        (cl-spec:register-generator
         (make-instance 'cl-spec:custom-generator
                        :name 'instrumentation-target-arguments
                        :function (lambda () (list 'self-instrumentation-target))))
        (cl-spec:register-function-spec
         (make-instance
          'cl-spec:function-spec :name instrumented-p
          :argument-specs '((name symbol))
          :argument-generator 'instrumentation-target-arguments
          :return-spec 'boolean
          :documentation
          "Instrumented-function-p answers a boolean about the wrapped self-target."))
        (cl-spec:register-function-spec
         (make-instance
          'cl-spec:function-spec :name uninstrument
          :argument-specs '((name symbol))
          :argument-generator 'instrumentation-target-arguments
          :return-spec 'boolean
          :documentation
          "Uninstrument-function answers a boolean about the wrapped self-target."))
        (cl-spec:register-property
         (make-instance
          'cl-spec:property
          :name 'instrumentation-round-trips
          :arguments '((value integer))
          :targets (list instrument uninstrument instrumented-p violation)
          :tags '(:cl-spec-self)
          :trials '(:smoke 3 :normal 10)
          :source-form '(instrumentation-round-trips)
          :documentation "Installed checks accept contracted calls and refuse others."
          :function
          (lambda (value)
            (unwind-protect
                 (progn
                   (funcall instrument 'self-instrumentation-target
                            :scopes '(:input :output))
                   (and (funcall instrumented-p 'self-instrumentation-target)
                        (= value (funcall 'self-instrumentation-target value))
                        (handler-case
                            (progn
                              (funcall 'self-instrumentation-target "wrong")
                              nil)
                          (error (condition) (typep condition violation)))
                        (eq t (funcall uninstrument 'self-instrumentation-target))
                        (not (funcall instrumented-p 'self-instrumentation-target))))
              (when (funcall instrumented-p 'self-instrumentation-target)
                (funcall uninstrument 'self-instrumentation-target))))))
        (cl-spec:register-property
         (make-instance
          'cl-spec:property
          :name 'instrumentation-refuses-uncontracted-targets
          :arguments '((value integer))
          :targets (list instrument refresh)
          :tags '(:cl-spec-self)
          :trials '(:smoke 3 :normal 10)
          :source-form '(instrumentation-refuses-uncontracted-targets)
          :documentation "Instrumenting and refreshing uncontracted targets are refused."
          :function
          (lambda (value)
            (declare (ignore value))
            (and (handler-case
                     (progn (funcall instrument 'self-uncontracted-target) nil)
                   (cl-spec:unknown-function-spec () t))
                 (handler-case
                     (progn (funcall refresh 'self-uncontracted-target) nil)
                   (error (condition) (typep condition unsupported)))))))
        name))))

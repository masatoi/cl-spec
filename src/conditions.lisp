;;;; src/conditions.lisp
;;;;
;;;; Condition hierarchy for cl-spec (specification §21, §47).  Every condition
;;;; the framework signals inherits from CL-SPEC-ERROR so that callers can trap
;;;; the framework as a whole.

(defpackage #:cl-spec/src/conditions
  (:use #:cl)
  (:import-from #:cl-spec/src/utils/printing
                #:with-bounded-printing #:abbreviate-for-print #:one-line-text
                #:condition-report-text)
  (:export #:invalid-backend-result
           #:invalid-backend-result-reason
           #:cl-spec-error
           #:not-implemented
           #:not-implemented-operator
           #:spec-violation
           #:spec-violation-spec
           #:spec-violation-value
           #:spec-violation-path
           #:spec-violation-errors
           #:validation-depth-exceeded
           #:validation-depth-exceeded-spec
           #:validation-depth-exceeded-limit
           #:unknown-spec
           #:unknown-spec-name
           #:unknown-property
           #:unknown-property-name
           #:unknown-function-spec
           #:unknown-function-spec-name
           #:unbound-target
           #:invalid-argument
           #:invalid-argument-operator
           #:invalid-argument-argument
           #:invalid-argument-reason
           #:no-generator-backend
           #:invalid-spec-form
           #:invalid-spec-form-form
           #:invalid-spec-form-reason
           #:invalid-property-form
           #:invalid-property-form-form
           #:invalid-property-form-reason
           #:invalid-function-spec-form
           #:invalid-function-spec-form-form
           #:invalid-function-spec-form-reason
           #:invalid-generator-form
           #:invalid-generator-form-form
           #:invalid-generator-form-reason
           #:invalid-generated-arguments #:invalid-generated-arguments-generator
           #:invalid-generated-arguments-value #:invalid-generated-arguments-reason
           #:invalid-generated-arguments-errors
           #:invalid-call-arguments
           #:invalid-call-arguments-function
           #:invalid-call-arguments-arguments
           #:invalid-call-arguments-reason
           #:invalid-call-arguments-errors
           #:generator-unavailable
           #:generator-unavailable-spec
           #:generator-unavailable-reason
           #:generator-unavailable-kind
           #:generator-unavailable-argument
           #:generation-budget-exhausted
           #:generation-budget-exhausted-report
           #:generation-budget-exhausted-request
           #:generation-budget-exhausted-attempts
           #:generation-budget-exhausted-rejections
           #:generation-budget-exhausted-budget
           #:generation-budget-exhausted-phase
           #:generation-budget-exhausted-path
           #:case-selection-error
           #:case-selection-error-function
           #:case-selection-error-kind
           #:case-selection-error-cases
           #:case-selection-error-case
           #:case-selection-error-original-condition
           #:case-selection-error-data
           #:capture-error
           #:capture-error-function
           #:capture-error-binding
           #:capture-error-index
           #:capture-error-captured
           #:capture-error-original-condition
           #:capture-error-data
           #:state-post-error
           #:state-post-error-function
           #:state-post-error-case
           #:state-post-error-index
           #:state-post-error-form
           #:state-post-error-original-condition
           #:state-post-error-data
           #:unsupported-stateful-operation
           #:unsupported-stateful-operation-operation
           #:unsupported-stateful-operation-function
           #:unsupported-stateful-operation-reason
           #:unsupported-seed))

(in-package #:cl-spec/src/conditions)

(define-condition cl-spec-error (error)
  ()
  (:documentation "Root of every condition signalled by cl-spec."))

(define-condition invalid-backend-result (cl-spec-error)
  ((reason :initarg :reason
           :reader invalid-backend-result-reason
           :documentation "Why the backend's returned value is invalid."))
  (:report (lambda (condition stream)
             (format stream "Invalid backend result: ~A"
                     (invalid-backend-result-reason condition))))
  (:documentation "A backend violated the required trial count or evidence protocol."))

(define-condition not-implemented (cl-spec-error)
  ((operator :initarg :operator
             :reader not-implemented-operator
             :documentation "Symbol naming the operator that is still a stub."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "~S is not implemented yet."
                       (not-implemented-operator condition)))))
  (:documentation
   "Signalled by skeleton stubs that carry a settled signature but no body."))

(define-condition spec-violation (cl-spec-error)
  ((spec :initarg :spec
         :reader spec-violation-spec
         :documentation "Spec designator the value was checked against.")
   (value :initarg :value
          :reader spec-violation-value
          :documentation "Value that failed the check.")
   (path :initarg :path
         :initform nil
         :reader spec-violation-path
         :documentation "Path from the root value down to the failing part.")
   (errors :initarg :errors
           :initform nil
           :reader spec-violation-errors
           :documentation "Structured error list as produced by EXPLAIN-DATA."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "~S does not satisfy ~S~@[ at path ~S~]."
                       (abbreviate-for-print (spec-violation-value condition))
                       (spec-violation-spec condition)
                       (abbreviate-for-print (spec-violation-path condition))))))
  (:documentation "Signalled when a value fails to satisfy a spec."))

(define-condition validation-depth-exceeded (cl-spec-error)
  ((spec :initarg :spec
         :initform nil
         :reader validation-depth-exceeded-spec
         :documentation "Name of the spec whose reference reached the limit.")
   (limit :initarg :limit
          :initform nil
          :reader validation-depth-exceeded-limit
          :documentation "How many nested reference checks one check allows."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "The value is nested more than ~D references deep under ~S; ~
                               it was neither admitted nor refused."
                       (validation-depth-exceeded-limit condition)
                       (validation-depth-exceeded-spec condition)))))
  (:documentation "Signalled when a check descends through more nested references than it allows.

Validating a recursive spec descends the control stack once per level of the
value, so a value nested deep enough would exhaust it.  The check stops at the
limit instead and makes no claim about the value: VALIDP, VALIDATE and
EXPLAIN-DATA signal this rather than answer, because answering NIL would call a
value invalid that nobody checked."))

(define-condition unknown-spec (cl-spec-error)
  ((name :initarg :name
         :reader unknown-spec-name
         :documentation "Symbol that is not registered as a spec."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (let ((name (unknown-spec-name condition)))
                 (format stream "No spec named ~S is registered." name)
                 ;; Only COMMON-LISP type names are types when written bare, so a
                 ;; user's condition, structure or class name lands here.
                 (when (and (symbolp name)
                            (not (eq (symbol-package name) (find-package '#:common-lisp)))
                            (find-class name nil))
                   (format stream "  ~S names a class; to use it as a type in a spec form, ~
                                   write (~S ~S)."
                           name 'type name))))))
  (:documentation "Signalled when a spec designator resolves to nothing.
When the name is a class outside COMMON-LISP, the report suggests the (TYPE NAME)
form.  A DEFTYPE name that is not a class gets no suggestion."))

(define-condition unknown-property (cl-spec-error)
  ((name :initarg :name
         :reader unknown-property-name
         :documentation "Symbol that is not registered as a property."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "No property named ~S is registered."
                       (unknown-property-name condition)))))
  (:documentation "Signalled when a property designator resolves to nothing."))

(define-condition unknown-function-spec (cl-spec-error)
  ((name :initarg :name
         :reader unknown-function-spec-name
         :documentation "Symbol that has no registered function spec."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "No function spec is registered for ~S."
                       (unknown-function-spec-name condition)))))
  (:documentation "Signalled when CHECK-FUNCTION is given a name with no contract.

Distinct from a contract that holds: an agent that reads \"nothing is
registered\" as \"nothing is wrong\" would treat an unspecified function as a
verified one."))

(define-condition unbound-target (cl-spec-error undefined-function)
  ()
  (:documentation "Signalled when a contract's function is not defined.

Inherits from both roots on purpose.  §21 promises a caller can trap the
framework as a whole, and CL-SPEC-ERROR calls itself the root of every
condition cl-spec signals -- a plain UNDEFINED-FUNCTION escaped that handler,
so one unadopted function lost a whole batch of checks.  It is still an
UNDEFINED-FUNCTION, because that is what it is, and a caller who wrote the
standard handler keeps it."))

(define-condition invalid-argument (cl-spec-error type-error)
  ((operator :initarg :operator
             :initform nil
             :reader invalid-argument-operator
             :documentation "Name of the public operator that refused the argument.")
   (argument :initarg :argument
             :initform nil
             :reader invalid-argument-argument
             :documentation "Keyword or symbol naming the refused parameter.")
   (reason :initarg :reason
           :initform nil
           :reader invalid-argument-reason
           :documentation "Why the value was refused when its type alone does not say,
or NIL.")
   (unknown-keyword-p :initarg :unknown-keyword-p
                      :initform nil
                      :reader invalid-argument-unknown-keyword-p
                      :documentation "True when the operator takes no keyword argument named
ARGUMENT, rather than a parameter of that name given a bad value."))
  (:default-initargs :expected-type t)
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               ;; Even without pretty printing, data can contain literal line breaks.
               (write-string (one-line-text (if (invalid-argument-unknown-keyword-p condition)
                                                (unknown-keyword-report condition)
                                                (refused-value-report condition)))
                             stream))))
  (:documentation "Signalled when a public operator refuses an argument.

Inherits from both roots, as UNBOUND-TARGET does: a caller trapping the framework
through CL-SPEC-ERROR (§21) catches it, and a caller who wrote the standard
TYPE-ERROR handler still reads TYPE-ERROR-DATUM and TYPE-ERROR-EXPECTED-TYPE.
The expected type defaults to T for refusals described by REASON alone.
OPERATOR and ARGUMENT say which call and which parameter were refused.

A keyword argument the operator does not take is refused as this same class, so
that a failure identity, which records the class, does not depend on whether a
value or a keyword was refused.  ARGUMENT and the datum are then both that
keyword, the expected type is (MEMBER ...) over the keywords the operator takes,
and the report has its own wording."))

(defun refused-value-report (condition)
  "Return the report text of CONDITION, an INVALID-ARGUMENT for a parameter given a bad value.

Call it within WITH-BOUNDED-PRINTING."
  (let ((expected-type (type-error-expected-type condition)))
    (format nil "~S was given ~S as ~S~@[~A~]~@[: ~A~]."
            (abbreviate-for-print (invalid-argument-operator condition))
            (abbreviate-for-print (type-error-datum condition))
            (abbreviate-for-print (invalid-argument-argument condition))
            (unless (eq expected-type t)
              (format nil ", which is not of type ~S" (abbreviate-for-print expected-type)))
            (abbreviate-for-print (invalid-argument-reason condition)))))

(defun unknown-keyword-report (condition)
  "Return the report text of CONDITION, an INVALID-ARGUMENT for a keyword its operator refuses.

The refused keyword is both the datum and the parameter name, so the general
wording would name it twice.  The keywords the operator takes are read from the
(MEMBER ...) expected type.  Call it within WITH-BOUNDED-PRINTING."
  (let ((expected-type (type-error-expected-type condition)))
    (format nil "~S does not accept the keyword argument ~S~@[, only ~S~]~@[: ~A~]."
            (abbreviate-for-print (invalid-argument-operator condition))
            (abbreviate-for-print (invalid-argument-argument condition))
            (and (typep expected-type '(cons (eql member) cons))
                 (abbreviate-for-print (rest expected-type)))
            (abbreviate-for-print (invalid-argument-reason condition)))))

(define-condition no-generator-backend (cl-spec-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "No generator backend is installed. ~
                             Load the CL-SPEC/CHECK-IT system to install one.")))
  (:documentation
   "Signalled when generation is requested while *GENERATOR-BACKEND* is NIL."))

(defun report-invalid-form (stream form description reason)
  "Print a malformed declaration without recursively expanding circular list structure."
  (with-bounded-printing (:one-line t)
    (format stream "~S is not a valid ~A~@[: ~A~]." (abbreviate-for-print form) description reason)))

(define-condition invalid-spec-form (cl-spec-error)
  ((form :initarg :form
         :initform nil
         :reader invalid-spec-form-form
         :documentation "The spec DSL form that could not be normalized.")
   (reason :initarg :reason
           :initform nil
           :reader invalid-spec-form-reason
           :documentation "Human readable explanation, or NIL."))
  (:report (lambda (condition stream)
             (report-invalid-form stream (invalid-spec-form-form condition)
                                  "spec form"
                                  (invalid-spec-form-reason condition))))
  (:documentation
   "Signalled when NORMALIZE-SPEC-FORM cannot make sense of a form."))

(define-condition invalid-property-form (cl-spec-error)
  ((form :initarg :form
         :initform nil
         :reader invalid-property-form-form
         :documentation "The rejected DEFPROPERTY name, bindings, body, or option clause.")
   (reason :initarg :reason
           :initform nil
           :reader invalid-property-form-reason
           :documentation "Human readable explanation, or NIL."))
  (:report (lambda (condition stream)
             (report-invalid-form stream (invalid-property-form-form condition)
                                  "DEFPROPERTY declaration fragment"
                                  (invalid-property-form-reason condition))))
  (:documentation
   "Signalled when DEFPROPERTY cannot parse a declaration fragment."))

(define-condition invalid-function-spec-form (cl-spec-error)
  ((form :initarg :form
         :initform nil
         :reader invalid-function-spec-form-form
         :documentation "The clause, or the slot value, that could not be accepted.")
   (reason :initarg :reason
           :initform nil
           :reader invalid-function-spec-form-reason
           :documentation "Human readable explanation, or NIL."))
  (:report (lambda (condition stream)
             (report-invalid-form stream (invalid-function-spec-form-form condition)
                                  "function spec clause"
                                  (invalid-function-spec-form-reason condition))))
  (:documentation
   "Signalled when a function spec claims something the checker cannot honour.

Specification §17 requires that a contract the checker cannot honour is refused
rather than partially accepted: one whose unsupported half is silently dropped
would report a verified result for a claim nothing checked.

Raised from two places, which is why the report does not name a macro: from
DEFSPEC-FUNCTION at macroexpansion time for syntax the MVP does not support,
and from the FUNCTION-SPEC class for a contract built directly through the
public CLOS API in a state its own consumers could not read."))

(define-condition invalid-generator-form (cl-spec-error)
  ((form :initarg :form
         :initform nil
         :reader invalid-generator-form-form
         :documentation "The DEFGENERATOR form that could not be accepted.")
   (reason :initarg :reason
           :initform nil
           :reader invalid-generator-form-reason
           :documentation "Human readable explanation, or NIL."))
  (:report (lambda (condition stream)
             (report-invalid-form stream (invalid-generator-form-form condition)
                                  "custom generator"
                                  (invalid-generator-form-reason condition))))
  (:documentation
   "Signalled when DEFGENERATOR cannot honour the definition it was given.

The rule §17 follows for contracts: a definition this version cannot use is
refused rather than registered with part of its meaning dropped.  A generator
whose parameters were silently ignored would look like a working generator and
produce values from a body called without the bindings its author wrote."))

(define-condition invalid-generated-arguments (cl-spec-error)
  ((generator :initarg :generator :reader invalid-generated-arguments-generator
              :documentation "Name of the whole-argument generator, or NIL for independent draws.")
   (value :initarg :value :reader invalid-generated-arguments-value
          :documentation "Snapshot of the generated argument list before validation.")
   (reason :initarg :reason :reader invalid-generated-arguments-reason
           :documentation "Why the generated value cannot be used as arguments.")
   (errors :initarg :errors :initform nil :reader invalid-generated-arguments-errors
           :documentation "Local argument-schema errors from the admission check."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "Argument generator ~S produced invalid arguments: ~A."
                       (invalid-generated-arguments-generator condition)
                       (invalid-generated-arguments-reason condition)))))
  (:documentation "A generated argument set failed validation before the trial."))

(define-condition invalid-call-arguments (cl-spec-error)
  ((function :initarg :function
             :reader invalid-call-arguments-function
             :documentation "Name of the function spec the raw call was checked against.")
   (arguments :initarg :arguments
              :reader invalid-call-arguments-arguments
              :documentation "Raw argument list the caller supplied.")
   (reason :initarg :reason
           :initform :shape
           :reader invalid-call-arguments-reason
           :documentation "Which admission rule the list broke: :SHAPE or :ARGUMENT-SPEC.")
   (errors :initarg :errors
           :initform nil
           :reader invalid-call-arguments-errors
           :documentation "Structured EXPLAIN-DATA errors for the refused argument list."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "~S is not a valid call of ~S~@[: ~S~]."
                       (abbreviate-for-print (invalid-call-arguments-arguments condition))
                       (invalid-call-arguments-function condition)
                       (invalid-call-arguments-reason condition)))))
  (:documentation "Signalled by CHECK-CALL when caller-supplied arguments are inadmissible.

Distinct from a precondition refusal and from a target contract violation: the
list is not an admitted invocation of the contract at all, so no target is
called.  :REASON is :SHAPE when the call layout refuses the list (arity,
malformed keyword tail, unknown key), and :ARGUMENT-SPEC when a present
argument fails the spec the contract declares for it.  :ERRORS carries the
structured EXPLAIN-DATA errors, so a caller does not have to re-run validation."))

(define-condition generator-unavailable (cl-spec-error)
  ((spec :initarg :spec
         :initform nil
         :reader generator-unavailable-spec
         :documentation "Spec no generator could be derived from: the innermost node
that refused, which is not necessarily the spec the caller asked for.")
   (reason :initarg :reason
           :initform nil
           :reader generator-unavailable-reason
           :documentation "Human readable explanation, or NIL.")
   (kind :initarg :kind
         :initform :no-strategy
         :reader generator-unavailable-kind
         :documentation "Keyword classifying the refusal, for a caller that dispatches on it:
:NO-STRATEGY (the node type has no generation strategy), :UNSUPPORTED-TYPE (no
generator for this Common Lisp type), :EMPTY-DOMAIN (the spec admits too few
values to draw what is asked), :UNREGISTERED-GENERATOR (a named custom generator
is not registered), :RECURSIVE-SPEC, :RANGE-TOO-WIDE, :UNIQUE-DOMAIN (UNIQUE
cannot enumerate the element domain), :AMBIGUOUS-GENERATOR (several AND
conjuncts name a custom generator), :REJECTED-DRAWS (generated values kept
failing the declared constraints) or :BUDGET-EXHAUSTED (a request-owned candidate
budget ran out; always the kind of GENERATION-BUDGET-EXHAUSTED).")
   (argument :initarg :argument
             :initform nil
             :reader generator-unavailable-argument
             :documentation "Name of the property or function argument whose spec could
not be generated, or NIL when the request was not for an argument (SAMPLE)."))
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "No generator can be derived from ~S~
                               ~@[ for the argument ~S~]~@[: ~A~] (~S).  ~
                               Define one with DEFGENERATOR and name it with ~
                               (:GENERATOR NAME) on the DEFSPEC, or give the ~
                               function spec an :ARGS-GENERATOR."
                       (generator-unavailable-spec condition)
                       (generator-unavailable-argument condition)
                       (generator-unavailable-reason condition)
                       (generator-unavailable-kind condition)))))
  (:documentation
   "Signalled when an IR node has no generation strategy on this backend."))

(define-condition generation-budget-exhausted (generator-unavailable)
  ((report :initarg :report
           :initform nil
           :reader generation-budget-exhausted-report
           :documentation "Immutable snapshot of the request's generation report
at the moment the budget was exhausted.")
   (request :initarg :request
            :initform nil
            :reader generation-budget-exhausted-request
            :documentation "Identity of the generation request whose budget ran out.

Compared by the runner against the request it owns, so an inner public request's
or a target's condition of the same class is not misread as this request's own
depletion.  The live object is internal state, never wire metadata."))
  (:default-initargs :kind :budget-exhausted)
  (:report (lambda (condition stream)
             (with-bounded-printing (:one-line t)
               (format stream "The selected generation strategy exhausted its ~
                               candidate budget (~D of ~D attempts, ~D rejected)~
                               ~@[ at ~S~].  No claim is made that the ~
                               specification is unsatisfiable."
                       (generation-budget-exhausted-attempts condition)
                       (generation-budget-exhausted-budget condition)
                       (generation-budget-exhausted-rejections condition)
                       (generation-budget-exhausted-path condition)))))
  (:documentation "Signalled when a request-owned candidate budget is exhausted.

A subclass of GENERATOR-UNAVAILABLE, so a caller that already treats \"this
generation could not complete\" as one family keeps working, while a caller that
must tell a static no-strategy refusal from dynamic budget depletion handles this
type first.  The report and the message state explicitly that exhausting a
finite budget is not a proof that the spec admits no values."))

(defun generation-budget-exhausted-attempts (condition)
  "Return the candidate reservations the request made before exhaustion."
  (getf (generation-budget-exhausted-report condition) :attempts))

(defun generation-budget-exhausted-rejections (condition)
  "Return the filter rejections the request recorded before exhaustion."
  (getf (generation-budget-exhausted-report condition) :rejections))

(defun generation-budget-exhausted-budget (condition)
  "Return the effective candidate budget of the exhausted request."
  (getf (generation-budget-exhausted-report condition) :budget))

(defun generation-budget-exhausted-phase (condition)
  "Return :GENERATION or :SHRINKING, the phase that owned the exhausted budget."
  (getf (generation-budget-exhausted-report condition) :exhaustion-phase))

(defun generation-budget-exhausted-path (condition)
  "Return the declaration path of the filter whose reservation was denied, or NIL."
  (getf (generation-budget-exhausted-report condition) :exhausted-at))

(define-condition case-selection-error (cl-spec-error)
  ((function :initarg :function
             :initform nil
             :reader case-selection-error-function
             :documentation "Name of the function whose contract was being checked.")
   (kind :initarg :kind
         :initform nil
         :reader case-selection-error-kind
         :documentation ":NO-MATCHING-CASE, :AMBIGUOUS-CASE or :CASE-GUARD-ERROR.")
   (cases :initarg :cases
          :initform nil
          :reader case-selection-error-cases
          :documentation "Case names that matched more than once, for :AMBIGUOUS-CASE.
NIL for the other kinds.")
   (case :initarg :case
         :initform nil
         :reader case-selection-error-case
         :documentation "Case whose :WHEN signalled, for :CASE-GUARD-ERROR.  NIL otherwise.")
   (original-condition :initarg :original-condition
                       :initform nil
                       :reader case-selection-error-original-condition
                       :documentation "Condition the case guard signalled, or NIL.
Kept as a condition object for inspection; the explanation carries its type and
report text so evidence survives a condition that cannot be printed again."))
  (:report (lambda (condition stream)
             (ecase (case-selection-error-kind condition)
               (:no-matching-case
                (format stream "No case of ~S matches the argument bindings."
                        (case-selection-error-function condition)))
               (:ambiguous-case
                (format stream "More than one case of ~S matches the argument ~
                                bindings: ~{~S~^, ~}."
                        (case-selection-error-function condition)
                        (case-selection-error-cases condition)))
               (:case-guard-error
                (format stream "The :WHEN of case ~S of ~S signalled ~A."
                        (case-selection-error-case condition)
                        (case-selection-error-function condition)
                        (type-of (case-selection-error-original-condition condition)))))))
  (:documentation "Signalled (as captured evidence) when case selection is not unique.

Selection is exclusive: exactly one case must match the admitted input.  Zero
matches, several matches and a guard that signalled are contract-side errors,
not target failures.  The target is not invoked for any of them, so none of them
is a target counterexample or a precondition rejection.

This is the condition carried by the trial observation of such a trial; it is
not raised out of CHECK-FUNCTION."))

(defun case-selection-error-data (condition)
  "Project CONDITION as the explanation plist a function-check result carries.

The shape is fixed: :KIND is always :CASE-SELECTION-ERROR, :CASE-ERROR is the
selection error kind, :FUNCTION names the contract, :CASES lists the ambiguous
matches, and :CASE, :CONDITION-TYPE and :CONDITION-REPORT describe the guard that
signalled.  Unused keys are NIL rather than absent, so a consumer reads one
shape for every kind."
  (let ((original (case-selection-error-original-condition condition)))
    (list :kind :case-selection-error
          :case-error (case-selection-error-kind condition)
          :function (case-selection-error-function condition)
          :cases (case-selection-error-cases condition)
          :case (case-selection-error-case condition)
          :condition-type (and original (type-of original))
          :condition-report (and original (condition-report-text original)))))

(define-condition unsupported-seed (cl-spec-error)
  ()
  (:report (lambda (condition stream)
             (declare (ignore condition))
             (format stream "Deriving a random state from an integer seed is ~
                             not supported on ~A; reproducible property runs ~
                             currently require SBCL."
                     (lisp-implementation-type))))
  (:documentation
   "Signalled when an integer seed cannot be honoured on this implementation."))

(define-condition capture-error (cl-spec-error)
  ((function :initarg :function
             :initform nil
             :reader capture-error-function
             :documentation "Name of the function whose contract was being checked.")
   (binding :initarg :binding
            :initform nil
            :reader capture-error-binding
            :documentation "Name of the :capture binding whose form signalled.")
   (index :initarg :index
          :initform nil
          :reader capture-error-index
          :documentation "Zero-based declaration position of the failing binding.")
   (captured :initarg :captured
             :initform nil
             :reader capture-error-captured
             :documentation "Ordered per-binding records completed before the failure.
Each record is (:name NAME :availability :collected :value VALUE) or
(:name NAME :availability :unavailable :reason :opaque-value :type TYPE).
TYPE is ordinary data -- a named type symbol, or
(:kind :anonymous-class :metaclass NAME) for a class with no name -- never a
live class object.
Only the bindings that finished are present; a later binding is never shown as
obtained, and a captured NIL is a :collected record with a NIL value rather
than an absence.  A value the diagnostic projection cannot preserve, or that
contains one at any depth, is reported unavailable whole and claims no :value
rather than exposing a live reference.")
   (original-condition :initarg :original-condition
                       :initform nil
                       :reader capture-error-original-condition
                       :documentation "Condition the capture form signalled, or NIL.
Kept as a condition object for inspection; the explanation carries its type and
report text so evidence survives a condition that cannot be printed again."))
  (:report (lambda (condition stream)
             (format stream "The :capture binding ~S at position ~D of ~S signalled ~A."
                     (capture-error-binding condition)
                     (capture-error-index condition)
                     (capture-error-function condition)
                     (type-of (capture-error-original-condition condition)))))
  (:documentation "Signalled (as captured evidence) when a :capture form signals.

Capture runs before the target, so the target was not called for such a trial:
this is a contract-side error, not a target failure, and it is neither a
counterexample nor a precondition rejection.

This is the condition carried by the trial observation of such a trial; it is
not raised out of CHECK-FUNCTION."))

(defun capture-error-data (condition)
  "Project CONDITION as the explanation plist a function-check result carries.

The shape is fixed: :KIND is always :CAPTURE-ERROR, :BINDING and :INDEX name the
form that signalled, and :CONDITION-TYPE and :CONDITION-REPORT describe the
original condition.  The values completed before the failure are the
observation's state evidence, not part of this explanation."
  (let ((original (capture-error-original-condition condition)))
    (list :kind :capture-error
          :function (capture-error-function condition)
          :binding (capture-error-binding condition)
          :index (capture-error-index condition)
          :condition-type (and original (type-of original))
          :condition-report (and original (condition-report-text original)))))

(define-condition state-post-error (cl-spec-error)
  ((function :initarg :function
             :initform nil
             :reader state-post-error-function
             :documentation "Name of the function whose contract was being checked.")
   (case :initarg :case
         :initform nil
         :reader state-post-error-case
         :documentation "Selected case name, or NIL for a case-less contract.")
   (index :initarg :index
          :initform nil
          :reader state-post-error-index
          :documentation "Zero-based position of the :state-post form that signalled.")
   (form :initarg :form
         :initform nil
         :reader state-post-error-form
         :documentation "The :state-post form that signalled.")
   (original-condition :initarg :original-condition
                       :initform nil
                       :reader state-post-error-original-condition
                       :documentation "Condition the state-post form signalled, or NIL.
Kept as a condition object for inspection; the explanation carries its type and
report text so evidence survives a condition that cannot be printed again."))
  (:report (lambda (condition stream)
             (format stream "The :state-post form at position ~D~@[ of case ~S~] ~
                             of ~S signalled ~A."
                     (state-post-error-index condition)
                     (state-post-error-case condition)
                     (state-post-error-function condition)
                     (type-of (state-post-error-original-condition condition)))))
  (:documentation "Signalled (as captured evidence) when a :state-post form signals.

The target was called for this trial, so this is a contract-side evaluation
error that still owns the selected case and retains the captured target
outcome.

This is the condition carried by the trial observation of such a trial; it is
not raised out of CHECK-FUNCTION."))

(defun state-post-error-data (condition)
  "Project CONDITION as the explanation plist a function-check result carries.

The shape is fixed: :KIND is always :STATE-POST-ERROR, :CASE, :INDEX and :FORM
name the offending clause position, and :CONDITION-TYPE and :CONDITION-REPORT
describe the original condition.  Expected values are not extracted."
  (let ((original (state-post-error-original-condition condition)))
    (list :kind :state-post-error
          :function (state-post-error-function condition)
          :case (state-post-error-case condition)
          :index (state-post-error-index condition)
          :form (state-post-error-form condition)
          :condition-type (and original (type-of original))
          :condition-report (and original (condition-report-text original)))))

(define-condition unsupported-stateful-operation (cl-spec-error)
  ((operation :initarg :operation
              :reader unsupported-stateful-operation-operation
              :documentation "The refused operation, such as :REPLAY.")
   (function :initarg :function
             :initform nil
             :reader unsupported-stateful-operation-function
             :documentation "Name of the state-observing function spec.")
   (reason :initarg :reason
           :initform :state-restoration-unavailable
           :reader unsupported-stateful-operation-reason
           :documentation "Machine-readable reason the operation is unsupported."))
  (:report (lambda (condition stream)
             (format stream "Cannot ~S ~S: ~A.  ~A"
                     (unsupported-stateful-operation-operation condition)
                     (unsupported-stateful-operation-function condition)
                     (unsupported-stateful-operation-reason condition)
                     (case (unsupported-stateful-operation-reason condition)
                       (:definition-mismatch
                        (format nil "The contract's declaration or fixture differs from ~
                                     the one that produced the saved run, so replaying ~
                                     it would not repeat the same experiment."))
                       (:incomparable-definition
                        (format nil "The saved run's or the current contract's ~
                                     declaration digest is incomplete, so the two cannot ~
                                     be compared."))
                       (:run-options-mismatch
                        (format nil "The requested options, profile or trial budget ~
                                     differ from the saved run's, so replaying it would ~
                                     not repeat the same experiment."))
                       (t
                        (format nil "The contract observes state but no contract for ~
                                     rebuilding the same initial state exists, so a past ~
                                     run cannot be replayed."))))))
  (:documentation "Signalled when a state-observing contract is asked to replay a past run.

A :capture / :state-post contract observes state and never restores it, so
reapplying a saved run against an unrestored state is refused explicitly rather
than performed silently; the reason is :STATE-RESTORATION-UNAVAILABLE.  A
contract with a :FIXTURE rebuilds its initial state, so its past run replays
unless the run cannot be the same experiment: :DEFINITION-MISMATCH when the
declaration or fixture changed or the saved run is not a fixture run,
:INCOMPARABLE-DEFINITION when either declaration digest is incomplete, and
:RUN-OPTIONS-MISMATCH when the options, profile or trial budget differ.  A new
run with an integer seed is not this operation and is allowed."))

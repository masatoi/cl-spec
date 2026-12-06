;;;; src/describe.lisp
;;;;
;;;; Human-readable views of registered specifications (specification §25).
;;;; Each DESCRIBE-* function is a projection of structured data that the
;;;; introspection, requirement and evidence APIs already return: it adds no
;;;; verification logic, runs no check, calls no user predicate, observer or
;;;; target, and writes nothing to the registry.  Evidence is shown only when
;;;; the caller supplies saved results or evidence records, and every status is
;;;; printed as the keyword the data carries, with a fixed gloss that never
;;;; upgrades it.

(defpackage #:cl-spec/src/describe
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:import-from #:cl-spec/src/registry #:*registry* #:check-registry)
  (:import-from #:cl-spec/src/evidence #:evidence-facts #:validate-evidence-policy)
  (:import-from #:cl-spec/src/utils/arguments #:check-argument)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/description/outline
                #:render-outline-text #:call-with-description-printing
                #:outline-section #:as-name)
  (:import-from #:cl-spec/src/description/requirements #:requirements-section)
  (:import-from #:cl-spec/src/description/definitions
                #:spec-outline #:property-outline #:function-outline)
  (:export #:describe-spec #:describe-property #:describe-function #:describe-requirements))

(in-package #:cl-spec/src/describe)

(defun output-stream (stream operator)
  "Return the stream STREAM designates: a stream, or T for *STANDARD-OUTPUT*."
  (check-argument stream '(or stream (eql t)) operator :stream)
  (if (eq stream t) *standard-output* stream))

(defun check-detail (detail allowed operator)
  "Return DETAIL when it is one of ALLOWED, otherwise signal INVALID-ARGUMENT."
  (check-argument detail `(member ,@allowed) operator :detail))

(defun check-results (results operator)
  "Return RESULTS when it is a list of saved results EVIDENCE-SUMMARY accepts."
  (unless (and (finite-list-p results)
               (every (lambda (result)
                        (compute-applicable-methods #'evidence-facts (list result)))
                      results))
    (error 'invalid-argument :operator operator :argument :results :datum results
                             :expected-type 'list
                             :reason "expected a list of saved check or property results"))
  results)

(defun check-evidence-arguments (detail results policy evidence operator)
  "Refuse evidence arguments outside :DETAIL :EVIDENCE, and validate them inside it."
  (cond
    ((not (eq detail :evidence))
     (loop for (argument value) in (list (list :results results) (list :policy policy)
                                         (list :evidence evidence))
           when value
             do (error 'invalid-argument :operator operator :argument argument :datum value
                                         :expected-type 'null
                                         :reason "evidence is shown only with :DETAIL :EVIDENCE")))
    (t
     (check-results results operator)
     (when policy (validate-evidence-policy policy))
     (unless (finite-list-p evidence)
       (error 'invalid-argument :operator operator :argument :evidence :datum evidence
                                :expected-type 'list
                                :reason "expected a list of CHECK-REQUIREMENTS evidence records")))))

(defun render (outline name stream)
  "Write OUTLINE to STREAM with forms printed relative to NAME's home package."
  (call-with-description-printing (and (symbolp name) (symbol-package name))
                                  (lambda () (render-outline-text outline stream)))
  nil)

(defun describe-spec (name &key (stream *standard-output*) (registry *registry*)
                                (detail :summary))
  "Print a human-readable view of the spec registered under NAME to STREAM.

DETAIL :SUMMARY (the default) shows the spec's kind, source form and generator;
:FULL adds the normalized IR tree, the definitions it names and its declaration
identity.  A spec has no execution evidence of its own, so no other detail is
accepted.  STREAM may be T for *STANDARD-OUTPUT*.  Returns NIL.

This is a projection of SPEC-DATA: it signals UNKNOWN-SPEC for an unregistered
NAME, as SPEC-DATA does, and runs no predicate.  Forms print relative to NAME's
home package with fixed printer settings, so the text is deterministic."
  (let ((stream (output-stream stream 'describe-spec))
        (registry (check-registry registry 'describe-spec)))
    (check-detail detail '(:summary :full) 'describe-spec)
    (render (spec-outline name registry detail) name stream)))

(defun describe-property (name &key (stream *standard-output*) (registry *registry*)
                                    (detail :summary) results policy)
  "Print a human-readable view of the property registered under NAME to STREAM.

DETAIL is :SUMMARY (documentation, targets, arguments, body and the requirement
obligations bound to the property), :FULL (adding normalized IR, dependencies and
declaration identity), :VERIFICATION (trial table, generators and capabilities)
or :EVIDENCE.  :EVIDENCE shows RESULTS, a list of saved RUN-PROPERTY results,
and applies POLICY, a version-one evidence policy, when one is given; a property
without a supplied result is reported as unverified.  RESULTS and POLICY are
refused with any other DETAIL.  STREAM may be T.  Returns NIL.

This is a projection of PROPERTY-DATA and EVIDENCE-SUMMARY: it signals
UNKNOWN-PROPERTY for an unregistered NAME and never runs the property."
  (let ((stream (output-stream stream 'describe-property))
        (registry (check-registry registry 'describe-property)))
    (check-detail detail '(:summary :full :verification :evidence) 'describe-property)
    (check-evidence-arguments detail results policy nil 'describe-property)
    (render (property-outline name registry detail :results results :policy policy)
            name stream)))

(defun describe-function (name &key (stream *standard-output*) (registry *registry*)
                                    (detail :summary) results policy evidence)
  "Print what REGISTRY declares about the function NAME to STREAM.

NAME is the function, not a contract designator: the view gathers its function
contract, the properties registered :ABOUT it and its law requirements.  When no
contract is registered the view says so and still shows the rest, so a missing
contract is visible rather than an error.

DETAIL selects one layer:
  :SUMMARY       arguments, preconditions, captures, cases, returns,
                 postconditions, state constraints, related properties and the
                 binding status of each required law (the default)
  :FULL          the summary plus normalized IR, dependencies and identity
  :VERIFICATION  argument generators, fixture, trial source, capabilities,
                 property trial tables and the evidence policy
  :EVIDENCE      the supplied RESULTS (saved CHECK-FUNCTION, CHECK-CALL,
                 CHECK-FIXTURE or RUN-PROPERTY results), assessed against
                 POLICY when given, and the requirement obligations assessed
                 against EVIDENCE, the :EVIDENCE list of CHECK-REQUIREMENTS
A definition without a supplied result, and an obligation without supplied
evidence, are reported as unverified.  RESULTS, POLICY and EVIDENCE are refused
with any other DETAIL.  STREAM may be T.  Returns NIL.

Nothing is run: the view projects FUNCTION-SPEC-DATA, PROPERTY-DATA,
REQUIREMENTS-DATA, ASSESS-REQUIREMENTS and EVIDENCE-SUMMARY, and compares each
result's saved definition digest with the current one."
  (check-argument name '(and symbol (not null)) 'describe-function :name)
  (let ((stream (output-stream stream 'describe-function))
        (registry (check-registry registry 'describe-function)))
    (check-detail detail '(:summary :full :verification :evidence) 'describe-function)
    (check-evidence-arguments detail results policy evidence 'describe-function)
    (render (function-outline name registry detail
                              :results results :policy policy :evidence evidence)
            name stream)))

(defun describe-requirements (target &key (stream *standard-output*) (registry *registry*)
                                          (evidence nil evidence-p))
  "Print TARGET's law requirements to STREAM.

Without EVIDENCE the view projects REQUIREMENTS-DATA: the law sets, the evidence
policy, each obligation with its binding status, and any diagnostics.  A binding
status says whether an executable definition is bound, never whether it was
checked.  With EVIDENCE, a list of CHECK-REQUIREMENTS evidence records (possibly
empty), it projects ASSESS-REQUIREMENTS instead: each obligation shows its
assessed status and the report its verdict.  STREAM may be T.  Returns NIL."
  (check-argument target '(and symbol (not null)) 'describe-requirements :target)
  (let ((stream (output-stream stream 'describe-requirements))
        (registry (check-registry registry 'describe-requirements)))
    (when evidence-p
      (check-evidence-arguments :evidence nil nil evidence 'describe-requirements))
    (render (outline-section (list "Requirements for" (as-name target t))
                             (requirements-section target registry :full
                                                   :assessed evidence-p :evidence evidence))
            target stream)))

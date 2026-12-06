;;;; src/description/evidence.lisp
;;;;
;;;; Outline sections for saved results.  A section projects EVIDENCE-SUMMARY,
;;;; or ASSESS-EVIDENCE when the caller supplies a policy, and adds one fact the
;;;; summary does not carry: whether the result's recorded definition digest
;;;; still equals the current definition's.  That comparison is the one
;;;; counterexample recheck and fixture replay already make; it establishes
;;;; declaration identity only, since implementation bodies are outside every
;;;; digest.  Nothing here runs a check.

(defpackage #:cl-spec/src/description/evidence
  (:use #:cl)
  (:import-from #:cl-spec/src/description/outline
                #:outline-section #:outline-field #:outline-line
                #:as-form #:as-name #:as-status #:as-absent)
  (:import-from #:cl-spec/src/evidence #:evidence-summary #:assess-evidence)
  (:import-from #:cl-spec/src/property-runner
                #:property-result #:property-result-entity-kind)
  (:import-from #:cl-spec/src/function-spec #:call-check-result #:fixture-check-result)
  (:import-from #:cl-spec/src/schema
                #:resolve-definition #:definition-digest-for-comparison #:digest-exclusions)
  (:export #:result-subject #:declaration-match #:results-section))

(in-package #:cl-spec/src/description/evidence)

(defun result-entity-kind (result)
  "Return the entity kind of the definition RESULT was produced for, or :UNKNOWN."
  (typecase result
    (property-result (property-result-entity-kind result))
    ((or call-check-result fixture-check-result) :function-spec)
    (t :unknown)))

(defun result-subject (result)
  "Return RESULT's subject as (ENTITY-KIND NAME), read from its saved evidence."
  (list (result-entity-kind result) (getf (getf (evidence-summary result) :subject) :name)))

(defun declaration-match (entity-kind subject registry)
  "Compare a result SUBJECT's saved definition digest with the current definition.

Returns :DECLARATION-MATCHES, :DECLARATION-CHANGED, :NOT-COMPARABLE when either
digest is incomplete, or :DEFINITION-MISSING when nothing is registered under the
name now."
  (let ((saved (getf subject :definition-digest))
        (definition (when (member entity-kind '(:spec :property :function-spec))
                      (resolve-definition (getf subject :name) entity-kind registry))))
    (if (null definition)
        :definition-missing
        (multiple-value-bind (digest complete)
            (definition-digest-for-comparison definition saved registry)
          (cond ((not (and complete saved (getf subject :definition-digest-complete)))
                 :not-comparable)
                ((equal digest saved) :declaration-matches)
                (t :declaration-changed))))))

(defun dimension-field (dimension)
  "Return the line for one measured evidence DIMENSION."
  (let ((kind (getf dimension :kind))
        (availability (getf dimension :availability)))
    (if (not (eq :collected availability))
        (outline-field (string-downcase kind) (as-status :availability availability))
        (ecase kind
          (:checked-trials
           (outline-field "checked trials" (format nil "~D" (getf dimension :value))
                          (as-form (getf dimension :counts))))
          (:requested-trials
           (outline-field "requested trials"
                          (format nil "~D completed of ~D requested"
                                  (getf dimension :value) (getf dimension :required))))
          (:declared-cases
           (outline-section "declared cases"
                            (loop for case in (getf dimension :cases)
                                  collect (if (getf case :availability)
                                              (outline-field (as-form (getf case :name))
                                                             (as-status :availability
                                                                        (getf case :availability)))
                                              (outline-field (as-form (getf case :name))
                                                             (format nil "called ~D, checked ~D"
                                                                     (getf case :called)
                                                                     (getf case :checked)))))))))))

(defun findings-field (label findings)
  "Return a line listing FINDINGS, or stating that there are none."
  (if findings
      (outline-section label (loop for finding in findings
                                   collect (outline-line (as-form finding))))
      (outline-field label (as-absent "none"))))

(defun assessment-reason (assessment policy)
  "Return an inline saying why ASSESSMENT is :NOT-ASSESSED, or NIL otherwise.
POLICY is the policy the caller supplied, or NIL."
  (when (eq :not-assessed (getf assessment :assessment :not-assessed))
    (cond ((null policy) (as-absent "no :policy was supplied"))
          ((eq :no-applicable-requirements (getf assessment :reason))
           (as-absent "no requirement of the supplied policy applies to this result")))))

(defun result-section (result index policy registry)
  "Return the section describing RESULT, the INDEXth supplied for its subject.

The gaps and unknowns observed in the run come from EVIDENCE-SUMMARY and are
always shown.  With POLICY, the shortfalls against that policy come from
ASSESS-EVIDENCE and are shown as separate fields, so a run can be seen to meet a
policy while a gap the policy does not ask about remains."
  (let* ((summary (evidence-summary result))
         (assessment (when policy (assess-evidence result policy)))
         (subject (getf summary :subject)))
    (outline-section
     (format nil "result ~D" index)
     (outline-field "execution status" (as-status :execution (getf summary :execution-status)))
     (outline-field "declaration"
                    (as-status :declaration
                               (declaration-match (result-entity-kind result) subject registry)))
     (outline-field "scope" (as-form (getf summary :scope)))
     (mapcar #'dimension-field (getf summary :dimensions))
     (findings-field "observed gaps" (getf summary :gaps))
     (findings-field "observed unknowns" (getf summary :unknowns))
     (if policy
         (list (outline-field "policy" (as-form policy))
               (outline-field "policy assessment"
                              (as-status :assessment (getf assessment :assessment))
                              (assessment-reason assessment policy))
               (findings-field "policy gaps" (getf assessment :gaps))
               (findings-field "policy unknowns" (getf assessment :unknowns)))
         (outline-field "policy assessment" (as-status :assessment :not-assessed)
                        (assessment-reason summary nil)))
     (outline-field "limitations" (as-form (getf summary :limitations)))
     (outline-field "not in the digest" (as-form (digest-exclusions))))))

(defun results-section (subjects results policy registry)
  "Return the Results section for SUBJECTS, a list of (ENTITY-KIND NAME).

Each subject lists the RESULTS saved for it in the order supplied, or states that
no result was supplied, which this view reports as unverified.  POLICY, when
given, is applied to every result with ASSESS-EVIDENCE."
  (let ((by-subject (mapcar (lambda (result) (cons (result-subject result) result)) results)))
    (outline-section
     (format nil "Results (~D supplied with :results; nothing was run by this view)"
             (length results))
     (loop for subject in subjects
           for own = (loop for (key . result) in by-subject
                           when (equal key subject) collect result)
           collect (if own
                       (apply #'outline-section
                              (list (as-form (first subject)) (as-name (second subject)))
                              (loop for result in own
                                    for index from 1
                                    collect (result-section result index policy registry)))
                       (outline-line (as-form (first subject)) (as-name (second subject))
                                     (as-absent (concatenate 'string
                                                             "no result supplied with :results"
                                                             " (unverified in this view)")))))
     (let ((others (count-if-not (lambda (entry) (member (car entry) subjects :test #'equal))
                                 by-subject)))
       (when (plusp others)
         (outline-field "other subjects"
                        (format nil "~D result~:P for definitions not described here (ignored)"
                                others)))))))

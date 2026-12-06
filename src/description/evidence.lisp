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
                #:property-result #:property-result-entity-kind #:result-data)
  (:import-from #:cl-spec/src/function-spec
                #:call-check-result #:fixture-check-result #:call-check-data #:fixture-check-data)
  (:import-from #:cl-spec/src/function-spec-definition
                #:function-spec #:function-spec-condition-names #:function-spec-cases
                #:function-case-name #:function-case-condition-names)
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
name now.  The second value is the definition object that was compared, or NIL;
a caller that reads more of the declaration reads it from that object, since the
registry may hold another definition under the name by then."
  (let ((saved (getf subject :definition-digest))
        (definition (when (member entity-kind '(:spec :property :function-spec))
                      (resolve-definition (getf subject :name) entity-kind registry))))
    (if (null definition)
        (values :definition-missing nil)
        (multiple-value-bind (digest complete)
            (definition-digest-for-comparison definition saved registry)
          (values (cond ((not (and complete saved (getf subject :definition-digest-complete)))
                         :not-comparable)
                        ((equal digest saved) :declaration-matches)
                        (t :declaration-changed))
                  definition)))))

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

(defun collected (record)
  "Return the value an availability RECORD holds and whether it was collected.

Fixture runs save each call fact as (:AVAILABILITY :COLLECTED :VALUE VALUE), or
with another availability when the fact could not be kept."
  (if (eq :collected (getf record :availability))
      (values (getf record :value) t)
      (values nil nil)))

(defun observation-entry (title observation)
  "Return the failure entry of a direct OBSERVATION, the call record itself."
  (list :title title :reason (getf observation :reason) :case (getf observation :case)
        :condition-report (getf observation :condition-report)
        :arguments (getf observation :arguments)
        :call observation))

(defun fixture-entry (title reason recipe lifecycle call-evidence case condition-report)
  "Return the failure entry of one fixture recipe.

REASON is the recipe's own reason, which a failing setup or cleanup sets.
CALL-EVIDENCE is the contract evaluation record, which can precede target entry.
Its facts are kept with their availability. It is NIL when no evaluation was recorded."
  (list :title title :reason reason :case case :condition-report condition-report
        :fixture-p t :recipe recipe
        :recipe-availability (getf lifecycle :recipe-availability)
        :target-called (getf lifecycle :target-called :not-recorded)
        :lifecycle-errors (getf lifecycle :errors)
        :arguments-record (getf call-evidence :arguments)
        :call (when call-evidence
                (list :status (getf call-evidence :status)
                      :reason (getf call-evidence :reason)
                      :failure-phase (getf call-evidence :failure-phase)
                      :case (getf call-evidence :case)
                      :explanation (collected (getf call-evidence :explanation))
                      :state (getf call-evidence :state)))))

(defun trial-entry (title trial)
  "Return the failure entry of a generated TRIAL record."
  (if (eq :fixture-recipe (getf trial :input-kind))
      ;; A fixture trial's arguments are the one-element list of its recipe.
      (fixture-entry title (getf trial :reason) (first (getf trial :arguments))
                     (getf trial :lifecycle) (getf trial :call-evidence)
                     (getf trial :case) (getf trial :condition-report))
      (observation-entry title trial)))

(defun recorded-failures (result)
  "Return the failure entries RESULT records, in the order to show them.

A generated run contributes its shrunk failure when there is one, else its
first, and also the run error that stopped it when that is a different record:
a cleanup that failed while a shrink candidate ran ends the run after the
original failure was found, and both are kept.  A direct CHECK-CALL contributes
its one observation when that did not pass.  A CHECK-FIXTURE contributes its
recipe when the recipe did not pass, whether the target call failed or the
fixture's setup or cleanup did.  Nothing here runs anything."
  (typecase result
    (property-result
     (let* ((data (result-data result))
            (shrunk (getf data :shrunk-failure))
            (failure (or shrunk (getf data :failure)))
            (run-error (getf data :run-error)))
       (remove nil
               (list (when failure
                       (trial-entry (if shrunk
                                        "failure (the shrunk failing observation)"
                                        (format nil "failure (the first failing ~
                                                     observation; no shrunk one is recorded)"))
                                    failure))
                     (when (and run-error (not (equal run-error failure)))
                       (trial-entry (if failure
                                        (format nil "run error (it stopped the run; ~
                                                     recorded apart from the failure above)")
                                        "run error (it stopped the run)")
                                    run-error))))))
    (call-check-result
     (let ((observation (getf (call-check-data result) :observation)))
       (when (member (getf observation :status) '(:failed :error))
         (list (observation-entry "failure (the one checked call)" observation)))))
    (fixture-check-result
     (let ((data (fixture-check-data result)))
       (when (member (getf data :status) '(:failed :error))
         (list (fixture-entry "failure (the one checked recipe)"
                              (getf data :reason) (getf data :recipe) (getf data :lifecycle)
                              (getf data :observation)
                              (getf (getf data :observation) :case) nil)))))))

(defun failed-condition (failure)
  "Return (CLAUSE INDEX CASE) for the condition FAILURE records as not holding, or NIL.

A failed :POST form is recorded by its index in the explanation (:POST-FORM
INDEX); a :STATE-POST form that did not hold or that signalled, by the index in
the state evidence.  Nothing else names a single condition."
  (let ((explanation (getf failure :explanation))
        (state (getf (getf failure :state) :state-post)))
    (cond ((and (eq :postcondition (getf failure :reason))
                (typep explanation '(cons (eql :post-form) (cons integer null))))
           (list :post (second explanation) (getf failure :case)))
          ((and state (member (getf state :status) '(:violation :error))
                (integerp (getf state :index)))
           (list :state-post (getf state :index) (getf state :case))))))

(defun condition-entry (contract clause index case)
  "Return the name entry CONTRACT gives the INDEXth CLAUSE form, or NIL.
With CASE, the form is that case's.  CONTRACT is the definition object whose
digest was compared, never one looked up again by name."
  (when (typep contract 'function-spec)
    (let ((names (if case
                     (let ((owner (find case (function-spec-cases contract)
                                        :key #'function-case-name)))
                       (and owner (function-case-condition-names owner)))
                     (function-spec-condition-names contract))))
      (nth index (getf names clause)))))

(defun unnamed-reason (match)
  "Return why a failed condition's name is not shown under declaration MATCH."
  (ecase match
    (:declaration-matches "(unnamed)")
    (:declaration-changed "(name not shown: the declaration changed after this result)")
    (:not-comparable "(name not shown: the declaration match could not be confirmed)")
    (:definition-missing "(name not shown: no definition is registered under this name)")))

(defun arguments-field (entry)
  "Return the line showing the arguments ENTRY records, or why they are not shown."
  (if (getf entry :fixture-p)
      (let ((record (getf entry :arguments-record)))
        (case (getf record :availability)
          (:collected (outline-field "setup arguments" (as-form (getf record :value))))
          ((nil) (outline-field "setup arguments" (as-absent "not recorded")))
          (t (outline-field "setup arguments" (as-absent "not shown:")
                            (as-form (getf record :availability))
                            (as-form (getf record :reason))
                            "type" (as-form (getf record :type))))))
      (outline-field "arguments" (as-form (getf entry :arguments)))))

(defun target-called-field (entry)
  "Report whether the fixture ENTRY records entry into the target function."
  (outline-field "target called"
                 (ecase (getf entry :target-called)
                   ((t) "yes")
                   ((nil) "no")
                   (:not-recorded (as-absent "not recorded")))))

(defun entry-section (entry match definition)
  "Return the section for one failure ENTRY.

The failed condition is shown by clause and index, as the target call records
it.  Its name and documentation are read from DEFINITION, the object whose
digest was compared, and only when MATCH is :DECLARATION-MATCHES: under another
declaration the same index may name a different form, so the name is not
guessed."
  (let* ((call (getf entry :call))
         (condition (when (member (getf call :status) '(:failed :error))
                      (failed-condition call))))
    (outline-section
     (getf entry :title)
     (outline-field "reason" (as-form (getf entry :reason)))
     (when (getf entry :fixture-p)
       (list
        (mapcar (lambda (error)
                  (outline-field "fixture error" (as-form (getf error :phase))
                                 (as-form (getf error :condition-type))
                                 (or (getf error :condition-report) "")))
                (getf entry :lifecycle-errors))
        (target-called-field entry)
        (when call
          (let ((reason (getf call :reason))
                (phase (getf call :failure-phase)))
            (outline-field "call check" (as-form (getf call :status))
                           (and reason (as-form reason))
                           (and phase "phase") (and phase (as-form phase)))))))
     (when (and (not (getf entry :fixture-p)) (getf entry :condition-report))
       (outline-field "condition" (getf entry :condition-report)))
     (let ((case (or (getf entry :case) (getf call :case))))
       (when case (outline-field "case" (as-form case))))
     (when condition
       (destructuring-bind (clause index case) condition
         (let ((name (when (eq match :declaration-matches)
                       (condition-entry definition clause index case))))
           (list
            (outline-field "failed condition"
                           (as-form clause) (format nil "form ~D" index)
                           (if name
                               (as-form (getf name :name))
                               (as-absent (unnamed-reason match))))
            (when (getf name :documentation)
              (outline-field "condition doc" (getf name :documentation)))))))
     (when (getf entry :fixture-p)
       (outline-field "recipe"
                      (if (eq :unavailable (getf entry :recipe-availability))
                          (as-absent "not recorded")
                          (as-form (getf entry :recipe)))))
     (arguments-field entry))))

(defun failure-section (result match definition)
  "Return the sections for the failures RESULT records, or NIL when it records none."
  (mapcar (lambda (entry) (entry-section entry match definition))
          (recorded-failures result)))

(defun result-section (result index policy registry)
  "Return the section describing RESULT, the INDEXth supplied for its subject.

The gaps and unknowns observed in the run come from EVIDENCE-SUMMARY and are
always shown.  With POLICY, the shortfalls against that policy come from
ASSESS-EVIDENCE and are shown as separate fields, so a run can be seen to meet a
policy while a gap the policy does not ask about remains."
  (let* ((summary (evidence-summary result))
         (assessment (when policy (assess-evidence result policy)))
         (subject (getf summary :subject)))
    (multiple-value-bind (match definition)
        (declaration-match (result-entity-kind result) subject registry)
      (outline-section
       (format nil "result ~D" index)
       (outline-field "execution status" (as-status :execution (getf summary :execution-status)))
       (outline-field "declaration" (as-status :declaration match))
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
       (outline-field "not in the digest" (as-form (digest-exclusions)))
       (when (eq :function-spec (result-entity-kind result))
         (failure-section result match definition))))))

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

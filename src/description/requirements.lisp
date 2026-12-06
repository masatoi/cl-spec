;;;; src/description/requirements.lisp
;;;;
;;;; Outline sections for law requirements.  The declaration view projects
;;;; REQUIREMENTS-DATA and so shows each obligation's binding status, which
;;;; records whether an executable definition is bound, never whether it was
;;;; checked.  The assessed view projects ASSESS-REQUIREMENTS over saved
;;;; evidence and shows each obligation's assessed status.  Neither view
;;;; resolves, judges or runs anything itself.

(defpackage #:cl-spec/src/description/requirements
  (:use #:cl)
  (:import-from #:cl-spec/src/description/outline
                #:outline-section #:outline-field #:outline-line
                #:as-form #:as-name #:as-status #:as-absent)
  (:import-from #:cl-spec/src/law-requirements
                #:requirements-data #:list-requirement-targets)
  (:import-from #:cl-spec/src/requirement-check #:assess-requirements)
  (:export #:requirements-section #:bound-obligations-section))

(in-package #:cl-spec/src/description/requirements)

(defun obligation-scope (key)
  "Return the scope fields of an obligation KEY that are not NIL, as a plist.
The scope is part of the obligation's identity, so two obligations of one law
are told apart by it."
  (loop for (field value) on (cddr key) by #'cddr
        when value append (list field value)))

(defun obligation-section (row domain status &key target detail)
  "Return the block for one obligation ROW, headed by its law and STATUS in DOMAIN.

TARGET, when given, is named in the heading.  The block holds the scope that
identifies the obligation, the bound specification, the saved evidence records
judged against it and, with DETAIL :FULL, its provenance and identity."
  (let ((key (getf row :key))
        (specification (getf row :specification)))
    (outline-section
     (append (list (as-name (getf key :law)))
             (when target (list "for" (as-name target)))
             (list (as-status domain status)))
     (let ((scope (obligation-scope key)))
       (when scope (outline-field "scope" (as-form scope))))
     (outline-field "specification"
                    (if specification (as-form specification) (as-absent "no binding")))
     (when (eq detail :full)
       (list (outline-field "from sets" (as-form (getf row :from-sets)))
             (outline-field "definition digest"
                            (cond ((getf row :definition-digest))
                                  ((eq :bound (getf row :binding-status))
                                   (as-absent (concatenate 'string
                                                           "unavailable for the bound definition"
                                                           " (see digest omissions)")))
                                  (t (as-absent "none (no bound definition)"))))
             (when (getf row :digest-omissions)
               (outline-field "digest omissions" (as-form (getf row :digest-omissions))))))
     (judgement-sections row))))

(defun judgement-sections (row)
  "Return one section per saved evidence record judged against ROW."
  (loop for judgement in (getf row :evidence)
        for saved = (getf judgement :saved)
        collect (outline-section
                 ;; CHECK-REQUIREMENTS saves the seed as decimal text; ~D also
                 ;; keeps an integer seed decimal whatever the caller's base.
                 (format nil "evidence record, seed ~D" (getf saved :seed))
                 (outline-field "judgement" (as-status :obligation (getf judgement :verdict)))
                 (outline-field "freshness" (as-status :freshness (getf judgement :freshness)))
                 (outline-field "execution" (as-status :execution
                                                       (getf judgement :execution-status)))
                 (let ((assessment (getf judgement :assessment)))
                   (outline-field "assessment"
                                  (as-status :assessment
                                             (getf assessment :assessment :not-assessed))
                                  (cond ((null assessment)
                                         (as-absent "the record carries no evidence summary"))
                                        ((eq :no-applicable-requirements
                                             (getf assessment :reason))
                                         (as-absent
                                          "no requirement of the declared policy applies"))))))))

(defun unused-evidence-field (report)
  "Return the field counting REPORT's saved records that match no current obligation.

A record outlives its obligation when the law, its scope or the whole
declaration was removed, so the field is shown whether or not the target still
declares requirements; without it, removing a declaration would read the same
as never having checked it."
  (let ((unused (getf report :unused-evidence)))
    (when unused
      (outline-field "unused evidence"
                     (format nil "~D record~:P for obligations that no longer exist"
                             (length unused))))))

(defun requirements-section (target registry detail &key assessed evidence)
  "Return the Required laws section for TARGET.

With ASSESSED, the obligations show the status ASSESS-REQUIREMENTS gives them
against EVIDENCE, a list of saved CHECK-REQUIREMENTS records (possibly empty, in
which case every bound obligation is :UNVERIFIED), together with the records
judged against each.  Otherwise they show the binding status REQUIREMENTS-DATA
records.  DETAIL :VERIFICATION or :FULL adds the evidence policy; :FULL adds
each obligation's provenance and identity."
  (let* ((report (if assessed
                     (assess-requirements target :evidence evidence :registry registry)
                     (requirements-data target :registry registry)))
         (declaration (getf report :declaration))
         (rows (getf report :obligations))
         (title (if assessed
                    "Required laws (assessed against the supplied evidence; nothing was run)"
                    "Required laws")))
    (if (eq :not-required (getf report :status))
        (outline-section title
                         (outline-field "status" (as-status :requirement :not-required))
                         (unused-evidence-field report))
        (outline-section
         title
         (outline-field "status" (as-status :requirement :required))
         (when assessed
           (outline-field "verdict" (as-status :verdict (getf report :verdict))))
         (outline-field "law sets" (as-form (getf declaration :law-sets)))
         (when (or assessed (member detail '(:verification :full)))
           (outline-field "policy" (as-form (getf declaration :policy))))
         (when assessed
           (outline-field "runtime freshness" (as-form :unknown)
                          (as-absent "implementation bodies and external state are not tracked")))
         (unused-evidence-field report)
         (outline-section "Obligations"
                          (if rows
                              (loop for row in rows
                                    collect (if assessed
                                                (obligation-section row :obligation
                                                                    (getf row :status)
                                                                    :detail detail)
                                                (obligation-section row :binding
                                                                    (getf row :binding-status)
                                                                    :detail detail)))
                              (outline-line
                               (as-absent
                                (if (find :unknown-law-set (getf report :diagnostics)
                                          :key (lambda (diagnostic) (getf diagnostic :kind)))
                                    (concatenate 'string "no obligation was resolved; a declared"
                                                 " law set is unknown (see Diagnostics)")
                                    "the declared law sets impose no obligation")))))
         (when (getf report :diagnostics)
           (outline-section "Diagnostics"
                            (loop for diagnostic in (getf report :diagnostics)
                                  collect (outline-line (as-form diagnostic)))))))))

(defun bound-obligations-section (property registry)
  "Return the section listing the declared obligations bound to PROPERTY."
  (let ((rows
          (loop for target in (list-requirement-targets :registry registry)
                append (loop for row in (getf (requirements-data target :registry registry)
                                              :obligations)
                             when (equal (list :property property) (getf row :specification))
                               collect (obligation-section row :binding
                                                           (getf row :binding-status)
                                                           :target target)))))
    (outline-section "Bound obligations (requirements that name this property)"
                     (or rows
                         (outline-line (as-absent "No requirement names this property"))))))

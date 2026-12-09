;;;; src/description/catalog.lisp

(defpackage #:cl-spec/src/description/catalog
  (:use #:cl)
  (:import-from #:cl-spec/src/description/catalog-definitions
                #:catalog-spec-outline #:catalog-property-outline #:catalog-function-outline)
  (:import-from #:cl-spec/src/description/outline
                #:outline-section #:outline-field #:outline-line #:as-name #:as-status
                #:as-absent)
  (:import-from #:cl-spec/src/description/markdown
                #:as-anchor #:as-reference #:catalog-anchor #:catalog-form
                #:render-outline-markdown)
  (:import-from #:cl-spec/src/description/evidence #:result-subject #:declaration-match)
  (:import-from #:cl-spec/src/evidence #:evidence-summary)
  (:import-from #:cl-spec/src/execution
                #:trial-observation-status #:trial-observation-reason #:observation-failure-phase
                #:trial-observation-lifecycle)
  (:import-from #:cl-spec/src/function-spec
                #:call-check-result #:call-check-result-observation
                #:fixture-check-result #:fixture-check-result-observation)
  (:import-from #:cl-spec/src/property #:property-targets)
  (:import-from #:cl-spec/src/property-runner
                #:property-result #:property-result-failure-evidence
                #:property-result-shrunk-evidence #:property-result-run-error
                #:property-result-failure-phase
                #:property-result-failure-reason)
  (:import-from #:cl-spec/src/registry
                #:find-spec #:find-property #:find-function-spec #:properties-for
                #:list-specs #:list-properties #:list-function-specs
                #:registry-law-records-supported-p)
  (:import-from #:cl-spec/src/law-requirements #:law-index #:catalog-requirement-report)
  (:import-from #:cl-spec/src/requirement-check #:assess-requirement-report)
  (:export #:write-catalog))

(in-package #:cl-spec/src/description/catalog)

(defparameter *catalog-sections*
  '((:spec . "Specs") (:function-spec . "Functions") (:property . "Properties")
    (:law . "Laws") (:law-set . "Law sets")))

(defun selected-name-p (name package)
  (and (symbolp name) (symbol-package name)
       (or (null package) (eq package (symbol-package name)))))

(defun law-record-names (index kind)
  (when index
    (loop for (record-kind . name) being the hash-keys of index
          when (eq record-kind kind) collect name)))

(defun registry-groups (registry index)
  (let ((properties (list-properties registry)))
    (list
     (cons :spec (list-specs registry))
     (cons :function-spec
           (remove-duplicates
            (append (list-function-specs registry)
                    (loop for name in properties
                          append (copy-list (property-targets (find-property name registry))))
                    (law-record-names index :requirement-declaration))
            :test #'eq))
     (cons :property properties)
     (cons :law (law-record-names index :law))
     (cons :law-set (law-record-names index :law-set)))))

(defun catalog-name-order (names)
  "Return interned NAMES ordered by home package and exact symbol name."
  (sort (copy-list names)
        (lambda (left right)
          (let ((left-package (package-name (symbol-package left)))
                (right-package (package-name (symbol-package right))))
            (if (string= left-package right-package)
                (string< (symbol-name left) (symbol-name right))
                (string< left-package right-package))))))

(defun selected-groups (groups package)
  (loop for (kind . names) in groups
        collect (cons kind
                      (catalog-name-order
                       (remove-if-not (lambda (name) (selected-name-p name package)) names)))))

(defun catalog-links (groups)
  "Index unique anchors in the canonical order of the selected GROUPS."
  (let ((links (make-hash-table :test #'equal))
        (occurrences (make-hash-table :test #'equal)))
    (loop for (kind . names) in groups
          do (dolist (name names)
               (let ((base (catalog-anchor kind name)))
                 (when base
                   (let ((count (incf (gethash base occurrences 0))))
                     (setf (gethash (cons kind name) links)
                           (if (= count 1) base (format nil "~A-~D" base count))))))))
    links))

(defun scope-fields (key)
  (loop for (field value) on (cddr key) by #'cddr
        when value collect (outline-field (catalog-form field) (catalog-form value))))

(defun binding-inline (specification)
  (destructuring-bind (&optional kind name) specification
    (case kind
      ((:property :function-spec) (as-reference kind name))
      (:not-applicable (catalog-form specification))
      (otherwise (as-absent "No specification bound")))))

(defun diagnostic-section (diagnostics)
  (when diagnostics
    (outline-section "Diagnostics"
                     (loop for item in diagnostics
                           collect (outline-field (catalog-form (getf item :kind))
                                                  (catalog-form item))))))

(defun saved-obligation (record disposition)
  (outline-section
   (list "Saved obligation" (as-reference :law (second (getf record :key))))
   (outline-field "Target" (as-reference :function-spec (getf record :target)))
   (scope-fields (getf record :key))
   (outline-field "Execution" (as-status :execution (getf record :execution-status)))
   (outline-field "Current match" disposition)
   (when (getf record :seed) (outline-field "Seed" (catalog-form (getf record :seed))))))

(defun obligation-section (row assessed-p)
  (let ((key (getf row :key)))
    (outline-section
     (list "Obligation" (as-reference :law (second key)))
     (scope-fields key)
     (when (null (getf row :law))
       (outline-field "Law" (as-status :obligation :unknown-law)))
     (outline-field "Binding" (as-status :binding (getf row :binding-status)))
     (outline-field "Specification" (binding-inline (getf row :specification)))
     (when (getf row :from-sets)
       (apply #'outline-field "From sets"
              (mapcar (lambda (name) (as-reference :law-set name)) (getf row :from-sets))))
     (when assessed-p
       (list (outline-field "Assessment" (as-status :obligation (getf row :status)))
             (loop for judgement in (getf row :evidence)
                   for saved = (getf judgement :saved)
                   collect (outline-field
                            "Saved judgement"
                            (as-status :obligation (getf judgement :verdict))
                            (as-status :freshness (getf judgement :freshness))
                            (as-status :execution (getf judgement :execution-status))
                            (when (getf saved :seed) (catalog-form (getf saved :seed))))))))))

(defun requirements-outline (report)
  (outline-section
   "Required laws"
   (outline-field "Status" (as-status :requirement (getf report :status)))
   (when (getf report :declaration)
     (list
      (apply #'outline-field "Law sets"
             (mapcar (lambda (name) (as-reference :law-set name))
                     (getf (getf report :declaration) :law-sets)))
      (outline-field "Policy" (catalog-form (getf (getf report :declaration) :policy)))
      (mapcar (lambda (row) (obligation-section row nil)) (getf report :obligations))))
   (diagnostic-section (getf report :diagnostics))))

(defun target-assessment (name report)
  (outline-section
   (list "Requirements for" (as-reference :function-spec name))
   (outline-field "Verdict" (as-status :verdict (getf report :verdict)))
   (mapcar (lambda (row) (obligation-section row t)) (getf report :obligations))
   (diagnostic-section (getf report :diagnostics))
   (when (getf report :unused-evidence)
     (outline-section "Historical obligations"
                      (loop for item in (getf report :unused-evidence)
                            collect (saved-obligation (getf item :saved)
                                                      (catalog-form (getf item :reason))))))))

(defun law-outline (name record)
  (outline-section
   (list "Law" (as-name name t))
   (outline-field "Revision" (catalog-form (getf record :revision)))
   (when (getf record :description)
     (outline-field "Description" (catalog-form (getf record :description))))
   (when (getf record :helpers)
     (outline-field "Helpers" (catalog-form (getf record :helpers))))))

(defun law-set-outline (name record index)
  (outline-section
   (list "Law set" (as-name name t))
   (loop for member in (getf record :members)
         for kind = (first member)
         for member-name = (second member)
         collect (outline-section
                  (list (as-reference kind member-name))
                  (unless (gethash (cons kind member-name) index)
                    (outline-field "Status" (catalog-form
                                             (if (eq kind :law)
                                                 :unknown-law :unknown-law-set))))
                  (when (eq kind :law) (scope-fields member))))))

(defun anchored-entry (kind name outline &rest sections)
  (list* :section (cons (as-anchor kind name) (second outline))
         (append (cddr outline) (remove nil sections))))

(defun entry-outline (kind name registry index report)
  (ecase kind
    (:spec (anchored-entry kind name (catalog-spec-outline name (find-spec name registry))))
    (:property
     (anchored-entry kind name (catalog-property-outline name (find-property name registry))))
    (:function-spec
     (anchored-entry
      kind name (catalog-function-outline name (find-function-spec name registry))
      (let ((properties (properties-for name registry)))
        (when properties
          (outline-section "Related properties"
                           (loop for property in properties
                                 collect (outline-line (as-reference :property property))))))
      (if index
          (requirements-outline report)
          (outline-field "Required laws" (as-absent "Law enumeration unavailable")))))
    (:law (anchored-entry kind name (law-outline name (gethash (cons kind name) index))))
    (:law-set
     (anchored-entry kind name
                     (law-set-outline name (gethash (cons kind name) index) index)))))

(defun index-requirement-evidence (records package)
  (let ((targets (make-hash-table :test #'eq)))
    (dolist (record records targets)
      (let ((target (getf record :target)))
        (when (selected-name-p target package)
          (push record (gethash target targets)))))))

(defun index-saved-results (results package)
  (let ((subjects (make-hash-table :test #'equal)))
    (dolist (result results subjects)
      (let* ((summary (evidence-summary result))
             (key (result-subject result summary)))
        (when (selected-name-p (second key) package)
          (push (list result (getf summary :subject) (getf summary :execution-status))
                (gethash key subjects)))))))

(defun requirement-reports (targets registry index evidence include-evidence)
  (let ((reports (make-hash-table :test #'eq)))
    (when index
      (dolist (target targets)
        (let* ((saved (reverse (gethash target evidence)))
               (report (catalog-requirement-report target registry index :identity-p
                                                   (and include-evidence saved))))
          (setf (gethash target reports)
                (if include-evidence (assess-requirement-report report saved) report)))))
    reports))

(defun applicable-obligations (targets reports)
  (loop for target in targets
        append (loop for row in (getf (gethash target reports) :obligations)
                     unless (and (getf row :law) (eq :not-applicable (getf row :binding-status)))
                       collect row)))

(defun count-text (numerator denominator &optional note)
  (format nil "~D / ~D~@[ (~A)~]" numerator denominator (or note (when (zerop denominator)
                                                                 "no applicable entries"))))

(defun partial-obligations-p (targets reports)
  (some (lambda (target)
          (some (lambda (diagnostic) (member (getf diagnostic :kind) '(:unknown-law-set :cycle)))
                (getf (gethash target reports) :diagnostics)))
        targets))

(defun catalog-summary (targets registry index obligations partial-p omitted)
  (outline-section
   "Specification catalog"
   (outline-field "Known targets with a contract"
                  (count-text (count-if (lambda (name) (find-function-spec name registry))
                                        targets)
                              (length targets)
                              (unless index "partial: Law enumeration unavailable")))
   (outline-field "Bound obligations"
                  (if index
                      (count-text (count-if (lambda (row)
                                             (and (getf row :law)
                                                  (eq :bound (getf row :binding-status))))
                                           obligations)
                                  (length obligations) (when partial-p "partially resolved"))
                      (as-absent "Law enumeration unavailable")))
   (loop for (kind . names) in omitted
         for count = (count-if-not #'symbol-package names)
         when (plusp count)
           collect (outline-field "Uninterned entries omitted" (catalog-form kind)
                                  (catalog-form count)))))

(defun result-observations (result)
  (typecase result
    (property-result
     (remove nil (list (property-result-shrunk-evidence result)
                       (property-result-failure-evidence result))))
    (call-check-result (list (call-check-result-observation result)))
    (fixture-check-result (list (fixture-check-result-observation result)))))

(defun trial-summary (title observation)
  (let ((reason (trial-observation-reason observation))
        (phase (observation-failure-phase observation)))
    (outline-section
     title
     (outline-field "Execution" (as-status :execution (trial-observation-status observation)))
     (when reason (outline-field "Reason" (catalog-form reason)))
     (when phase (outline-field "Phase" (catalog-form phase)))
     (loop for error in (getf (trial-observation-lifecycle observation) :errors)
           collect (outline-field "Fixture error" (catalog-form (getf error :phase))
                                  (catalog-form (getf error :reason)))))))

(defun result-outline (key entry registry historical-p)
  (destructuring-bind (kind name) key
    (let* ((result (first entry))
           (subject (second entry))
           (status (third entry))
           (generated-p (typep result 'property-result))
           (observations (result-observations result))
           (failed (find :failed observations :key #'trial-observation-status))
           (run-error (when generated-p (property-result-run-error result)))
           (observation (or failed (find :error observations :key #'trial-observation-status))))
      (outline-section
       (list (if historical-p "Historical result for" "Result for") (as-reference kind name))
       (outline-field "Execution" (as-status :execution status))
       (outline-field "Declaration"
                      (as-status :declaration
                                 (declaration-match kind subject registry)))
       (when generated-p
         (outline-field "Counterexample" (if failed "Recorded" "None recorded in this result")))
       (when (and observation (not (eq observation run-error)))
         (trial-summary (cond ((not generated-p) "Direct check")
                              (failed "Retained counterexample")
                              (t "Trial error"))
                        observation))
       (cond (run-error (trial-summary "Run error" run-error))
             ((and generated-p (or (eq status :timeout)
                                   (and (eq status :error) (null observation))))
              (let ((reason (property-result-failure-reason result))
                    (phase (property-result-failure-phase result)))
                (outline-section
                 "Run error"
                 (when reason (outline-field "Reason" (catalog-form reason)))
                 (when phase (outline-field "Phase" (catalog-form phase)))))))))))

(defun saved-result-sections (groups results registry)
  (loop for kind in '(:function-spec :property)
        for current = (cdr (assoc kind groups))
        append
        (append (loop for name in current
                      for key = (list kind name)
                      for own = (gethash key results)
                      append (if own
                                 (loop for entry in (reverse own)
                                       collect (result-outline key entry registry nil))
                                 (list (outline-field (as-reference kind name)
                                                      (as-absent "Unverified: no saved result")))))
                (loop for name in (catalog-name-order
                                   (loop for (type name) being the hash-keys of results
                                         when (and (eq type kind) (not (member name current)))
                                           collect name))
                      for key = (list kind name)
                      append (loop for entry in (reverse (gethash key results))
                                   collect (result-outline key entry registry t))))))

(defun catalog-evidence (groups targets index reports obligations partial-p results evidence registry)
  (outline-section
   "Evidence"
   (when (and (zerop (hash-table-count results)) (zerop (hash-table-count evidence)))
     (outline-line (as-absent "Unverified: no saved evidence in scope")))
   (outline-field "Satisfied obligations"
                  (if index
                      (count-text (count :satisfied obligations
                                         :key (lambda (row) (getf row :status)))
                                  (length obligations) (when partial-p "partially resolved"))
                      (as-absent "Law enumeration unavailable")))
   (saved-result-sections groups results registry)
   (if index
       (loop for target in targets
             collect (target-assessment target (gethash target reports)))
       (loop for target in (catalog-name-order (loop for name being the hash-keys of evidence
                                                collect name))
             append (loop for record in (reverse (gethash target evidence))
                          collect (saved-obligation
                                   record (as-absent "Law enumeration unavailable")))))))

(defun write-catalog (registry package stream include-evidence results evidence)
  "Render the selected catalog and any supplied evidence to STREAM."
  (let* ((index (when (registry-law-records-supported-p registry) (law-index registry)))
         (all-groups (registry-groups registry index))
         (groups (selected-groups all-groups package))
         (links (catalog-links groups))
         (targets (cdr (assoc :function-spec groups)))
         (saved-evidence (index-requirement-evidence evidence package))
         (evidence-targets (catalog-name-order
                            (union targets (loop for name being the hash-keys of saved-evidence
                                                collect name)
                                   :test #'eq)))
         (reports (requirement-reports evidence-targets registry index saved-evidence
                                       include-evidence))
         (obligations (applicable-obligations targets reports))
         (partial-p (partial-obligations-p targets reports)))
    (flet ((link-for (kind name) (gethash (cons kind name) links)))
      (render-outline-markdown
       (catalog-summary targets registry index obligations partial-p
                        (when (null package) all-groups))
       stream :package package)
      (dolist (group groups)
        (let ((kind (car group)) (names (cdr group)))
          (render-outline-markdown
           (outline-section (cdr (assoc kind *catalog-sections*))
                            (unless names
                              (outline-line
                               (as-absent (cond ((and (null index) (member kind '(:law :law-set)))
                                                 "Law enumeration unavailable")
                                                ((member kind '(:law :law-set)) "0 registered")
                                                (t "No entries"))))))
           stream :depth 2 :package package)
          (dolist (name names)
            (render-outline-markdown
             (entry-outline kind name registry index (gethash name reports))
             stream :depth 3 :link-for #'link-for :package (symbol-package name)))))
      (when include-evidence
        (render-outline-markdown
         (catalog-evidence groups evidence-targets index reports obligations partial-p
                           (index-saved-results results package)
                           saved-evidence registry)
         stream :depth 2 :link-for #'link-for :package package)))))

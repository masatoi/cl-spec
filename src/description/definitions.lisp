;;;; src/description/definitions.lisp
;;;;
;;;; Outlines of specs, properties and functions.  Every builder reads the
;;;; detached plists SPEC-DATA, PROPERTY-DATA and FUNCTION-SPEC-DATA return, and
;;;; the registry's name listings; none reaches a compiled predicate, observer,
;;;; generator or target.  Each DETAIL selects one layer of a specification:
;;;;
;;;;   :SUMMARY       the contract at a glance and its declared obligations
;;;;   :FULL          the summary, normalized IR, identity and dependencies
;;;;   :VERIFICATION  how it is checked: generators, fixtures, trials, policy
;;;;   :EVIDENCE      what supplied results and evidence records show

(defpackage #:cl-spec/src/description/definitions
  (:use #:cl)
  (:import-from #:cl-spec/src/description/outline
                #:outline-section #:outline-field #:outline-line
                #:as-form #:as-name #:as-status #:as-absent)
  (:import-from #:cl-spec/src/description/requirements
                #:requirements-section #:bound-obligations-section)
  (:import-from #:cl-spec/src/description/evidence #:results-section #:result-subject)
  (:import-from #:cl-spec/src/introspection
                #:spec-data #:property-data #:function-spec-data)
  (:import-from #:cl-spec/src/registry #:find-function-spec #:properties-for)
  (:export #:spec-outline #:property-outline #:function-outline))

(in-package #:cl-spec/src/description/definitions)

;;; Shared pieces

(defparameter *envelope-keys*
  '(:schema-version :record-kind :entity-kind :definition-digest
    :definition-digest-complete :definition-digest-covers :digest-omissions
    :digest-exclusions :capabilities :state-constraints :input-kind)
  "Schema envelope keys, shown in the identity section rather than as attributes.")

(defparameter *node-display-exclusions*
  (append '(:name :kind :generator :source-form :source-location :children)
          *envelope-keys*)
  "SPEC-DATA keys a normalized-IR line does not repeat as attributes.")

(defun documentation-line (documentation)
  "Return a line holding DOCUMENTATION, or NIL when there is none."
  (when documentation
    (outline-line documentation)))

(defun spec-inline (node)
  "Return the inline for a spec data NODE: the form its author wrote."
  (cond ((null node) (as-absent "not declared"))
        ((getf node :source-form) (as-form (getf node :source-form)))
        (t (as-absent (format nil "~(~S~) spec, no source form recorded" (getf node :kind))))))

(defun forms-section (title forms &optional (absent "none declared"))
  "Return a section listing FORMS, or stating ABSENT when there are none."
  (outline-section title
                   (if forms
                       (mapcar (lambda (form) (outline-line (as-form form))) forms)
                       (outline-line (as-absent absent)))))

(defun conditions-section (title forms names &optional (absent "none declared"))
  "Return a section listing a clause's FORMS, labelled by NAMES where named.

NAMES is the clause's table from :CONDITION-NAMES, aligned with FORMS, or NIL.
A named form is shown under its name and documentation; an unnamed one as a
bare line, exactly as a clause without names is shown.  The forms are the ones
that run, in the order they run."
  (if (null names)
      (forms-section title forms absent)
      (outline-section
       title
       (loop for form in forms
             for entry in names
             collect (if entry
                         (outline-section (as-form (getf entry :name))
                                          (documentation-line (getf entry :documentation))
                                          (outline-line (as-form form)))
                         (outline-line (as-form form)))))))

(defun evidence-footer ()
  "Return the line a non-evidence view ends with."
  (outline-line
   (as-absent (concatenate 'string "Evidence is not shown in this view; use :detail :evidence"
                           " with :results or :evidence."))))

(defun node-attributes (node)
  "Return NODE's type-specific attributes as a plist."
  (loop for (key value) on node by #'cddr
        unless (member key *node-display-exclusions*)
          append (list key value)))

(defun ir-section (title node)
  "Return a section rendering the normalized spec data NODE as a tree."
  (labels ((walk (node)
             (let ((attributes (node-attributes node)))
               (apply #'outline-section
                      (list* (as-form (getf node :kind))
                             (append (when (getf node :name) (list (as-name (getf node :name))))
                                     (when attributes (list (as-form attributes)))
                                     (when (getf node :generator)
                                       (list "generator" (as-name (getf node :generator))))))
                      (mapcar #'walk (getf node :children))))))
    (outline-section title (walk node))))

(defun collect-dependencies (nodes)
  "Return the (KIND NAME) definitions the spec data NODES name, in first-seen order."
  (let ((found nil))
    (labels ((note (kind name)
               (let ((entry (list kind name)))
                 (unless (member entry found :test #'equal)
                   (push entry found))))
             (walk (node)
               (when (consp node)
                 (when (eq :reference (getf node :kind))
                   (note :spec (getf node :target)))
                 (when (getf node :generator)
                   (note :generator (getf node :generator)))
                 (mapc #'walk (getf node :children)))))
      (mapc #'walk nodes))
    (nreverse found)))

(defun dependencies-section (dependencies)
  "Return the section listing DEPENDENCIES, (KIND NAME) pairs."
  (outline-section "Dependencies (definitions this one names)"
                   (if dependencies
                       (loop for (kind name) in dependencies
                             collect (outline-line (as-form kind) (as-name name t)))
                       (outline-line (as-absent "none")))))

(defun identity-section (data)
  "Return the declaration identity section of a data record."
  (outline-section
   "Declaration identity"
   (outline-field "definition digest"
                  (or (getf data :definition-digest) (as-absent "none (identity incomplete)")))
   (outline-field "digest complete" (as-form (getf data :definition-digest-complete)))
   (outline-field "digest covers" (as-form (getf data :definition-digest-covers)))
   (when (getf data :digest-omissions)
     (outline-field "digest omissions" (as-form (getf data :digest-omissions))))
   (outline-field "not tracked" (as-form (getf data :digest-exclusions)))
   (outline-field "source location"
                  (if (getf data :source-location)
                      (as-form (getf data :source-location))
                      (as-absent "not recorded")))))

(defun capabilities-field (data)
  "Return the capability line of a data record."
  (outline-field "capabilities" (as-form (getf data :capabilities))))

;;; Specs

(defun spec-outline (name registry detail)
  "Return the outline of the spec registered under NAME."
  (let ((data (spec-data name :registry registry)))
    (outline-section
     (list "Spec" (as-name name t))
     (outline-field "kind" (as-form (getf data :kind)))
     (outline-field "source form" (spec-inline data))
     (outline-field "generator" (if (getf data :generator)
                                    (as-name (getf data :generator))
                                    (as-absent "none declared")))
     (when (eq detail :full)
       (list (ir-section "Normalized IR" data)
             (dependencies-section (collect-dependencies (list data)))
             (identity-section data)
             (outline-section "Capabilities" (capabilities-field data))))
     (outline-line (as-absent "A spec carries no execution evidence of its own.")))))

;;; Properties

(defun arguments-section (title data &key generators)
  "Return the section listing the arguments of a function contract's DATA.

Each argument shows its kind, keyword, spec and the supplied-p variable the
contract binds for it.  The call's keyword acceptance, read from the argument
schema, is shown as its own line, so a call taking no argument is told apart
from one accepting any keyword.  With GENERATORS, each line also names the
generator its spec declares."
  (let ((arguments (getf data :arguments))
        (schema (getf data :argument-schema)))
    (outline-section
     title
     (loop for argument in arguments
           for spec = (getf argument :spec)
           collect (apply #'outline-field
                          (as-name (getf argument :variable))
                          (append
                           (when (getf argument :kind)
                             (list (as-form (getf argument :kind))))
                           (when (getf argument :keyword)
                             (list (as-form (getf argument :keyword))))
                           (list (spec-inline spec))
                           (when (getf argument :supplied-p)
                             (list "supplied-p" (as-name (getf argument :supplied-p))))
                           (when generators
                             (list "generator"
                                   (if (getf spec :generator)
                                       (as-name (getf spec :generator))
                                       (as-absent "from the spec")))))))
     (when (getf schema :key-arguments)
       (outline-field "keywords"
                      (if (getf schema :allow-other-keys)
                          "&key &allow-other-keys: any other keyword is accepted"
                          (concatenate 'string
                                       "&key: only the keywords listed are accepted, unless the"
                                       " call's first :allow-other-keys argument is true"))))
     (unless (or arguments (getf schema :key-arguments))
       (outline-line (as-absent "none: the call takes no argument"))))))

(defun property-outline (name registry detail &key results policy)
  "Return the outline of the property registered under NAME."
  (let ((data (property-data name :registry registry)))
    (outline-section
     (list "Property" (as-name name t))
     (documentation-line (getf data :documentation))
     (outline-field "kind" (if (getf data :kind)
                                (as-form (getf data :kind))
                                (as-absent "not declared")))
     (outline-field "about (:about)" (if (getf data :targets)
                                         (as-form (getf data :targets))
                                         (as-absent "no target declared")))
     (when (getf data :tags)
       (outline-field "tags" (as-form (getf data :tags))))
     (ecase detail
       ((:summary :full)
        (list (arguments-section "Arguments" (list :arguments (getf data :arguments)))
              (forms-section "Body (the last form's value is the verdict)" (getf data :body))
              (bound-obligations-section name registry)
              (when (eq detail :full)
                (list (outline-section "Normalized argument specs"
                                       (loop for argument in (getf data :arguments)
                                             collect (ir-section
                                                      (list (as-name (getf argument :variable)))
                                                      (getf argument :spec))))
                      (dependencies-section
                       (collect-dependencies
                        (mapcar (lambda (argument) (getf argument :spec))
                                (getf data :arguments))))
                      (identity-section data)))
              (evidence-footer)))
       (:verification
        (list (arguments-section "Arguments" (list :arguments (getf data :arguments))
                                 :generators t)
              (outline-section "Trials (:trials, by profile)"
                               (outline-field "table" (as-form (getf data :trials))))
              (outline-section "Capabilities" (capabilities-field data))
              (bound-obligations-section name registry)
              (evidence-footer)))
       (:evidence
        (results-section (list (list :property name)) results policy registry))))))

;;; Functions

(defun case-section (case)
  "Return the section describing one contract CASE."
  (outline-section
   (as-form (getf case :name))
   (documentation-line (getf case :documentation))
   (outline-field "when" (as-form (getf case :when)))
   (when (eq :either (getf case :outcome))
     (outline-field "either" "a return or an error; each must satisfy its own line"))
   (unless (eq :signals (getf case :outcome))
     (outline-field "returns" (spec-inline (getf case :returns))))
   (unless (eq :returns (getf case :outcome))
     (outline-field "signals" (spec-inline (getf case :signals))))
   (when (getf case :post-value-variables)
     (outline-field "post values" (as-form (getf case :post-value-variables))))
   (when (getf case :postconditions)
     (conditions-section "post" (getf case :postconditions)
                         (getf (getf case :condition-names) :post)))
   (when (getf case :state-post)
     (conditions-section "state-post" (getf case :state-post)
                         (getf (getf case :condition-names) :state-post)))))

(defun contract-sections (data)
  "Return the summary sections of a function contract's DATA."
  (list
   (arguments-section "Arguments (:args)" data)
   (conditions-section "Preconditions (:pre)" (getf data :preconditions)
                       (getf (getf data :condition-names) :pre))
   (when (getf data :capture)
     (outline-section "Observed before the call (:capture)"
                      (loop for binding in (getf data :capture)
                            collect (outline-field (as-name (getf binding :name))
                                                   (as-form (getf binding :form))))))
   (if (getf data :cases)
       (outline-section "Cases (:cases; exactly one is selected for each call)"
                        (mapcar #'case-section (getf data :cases)))
       (list
        (if (getf data :signals)
            (outline-section "Signals (:signals)"
                             (outline-line (spec-inline (getf data :signals))))
            (outline-section "Returns (:returns)"
                             (outline-line (spec-inline (getf data :returns)))))
        (when (getf data :post-value-variables)
          (outline-section "Return value names (:post-values)"
                           (outline-line (as-form (getf data :post-value-variables)))))
        (unless (getf data :signals)
          (conditions-section "Postconditions (:post)" (getf data :postconditions)
                              (getf (getf data :condition-names) :post)))
        (when (getf data :state-post)
          (conditions-section "State after the call (:state-post)" (getf data :state-post)
                              (getf (getf data :condition-names) :state-post)))))
   (when (getf data :modifies)
     (forms-section "Modified state (:modifies)" (getf data :modifies)))))

(defun function-dependencies (data)
  "Return the definitions a function contract's DATA names."
  (let ((nodes (append (mapcar (lambda (argument) (getf argument :spec)) (getf data :arguments))
                       (list (getf data :returns) (getf data :signals))
                       (loop for case in (getf data :cases)
                             collect (getf case :returns)
                             collect (getf case :signals))
                       (list (getf (getf data :fixture) :recipe-spec)))))
    (append (when (getf data :argument-generator)
              (list (list :generator (getf data :argument-generator))))
            (collect-dependencies (remove nil nodes))
            (loop for clause in (getf data :modifies)
                  collect (list :state-observer (first clause))))))

(defun fixture-section (fixture)
  "Return the section describing a contract's FIXTURE data.

The runner generates the recipe from its spec, and :SETUP turns that recipe
into the argument list, so the recipe spec is the input distribution."
  (let ((recipe (getf fixture :recipe-spec)))
    (outline-section
     "Fixture (:fixture; the runner generates the recipe and :setup builds the arguments)"
     (outline-field "recipe" (as-name (getf fixture :recipe-name)) (spec-inline recipe)
                    "generator" (if (getf recipe :generator)
                                    (as-name (getf recipe :generator))
                                    (as-absent "from the spec")))
     (outline-field "isolation" (as-form (getf fixture :isolation)))
     (outline-field "version" (as-form (getf fixture :version)))
     (forms-section "setup (returns the argument list)" (getf fixture :setup))
     (forms-section "cleanup" (getf fixture :cleanup))
     (when (getf fixture :around)
       (forms-section "around" (getf fixture :around))))))

(defun verification-sections (data)
  "Return the sections saying how a function contract's DATA is checked.

Inputs reach the target by one of three routes, and the sections name the one
the runner takes: generation from the argument specs, a declared :ARGS-GENERATOR
drawing whole argument lists, or a :FIXTURE whose recipe is generated and whose
:SETUP builds the argument list, which is then checked against the argument
specs rather than drawn from them.  Generation from the argument specs draws
each argument from its own spec's generator, except that &REST and &KEY share
one tail: that tail is drawn once for the call and the whole call is checked,
so no per-argument generator is named for such a contract."
  (let ((fixture (getf data :fixture))
        (generator (getf data :argument-generator)))
    (list
     (cond (fixture
            (list (fixture-section fixture)
                  (arguments-section
                   "Arguments (:args; built by :setup, then checked against these specs)"
                   data)
                  (outline-line
                   (as-absent (concatenate 'string
                                           "Arguments are not generated from these specs; a"
                                           " setup result that violates them is a"
                                           " :fixture-arguments-error.")))))
           (generator
            (list (outline-section "Argument generator (:args-generator)"
                                   (outline-line (as-name generator)))
                  (arguments-section
                   "Arguments (:args; drawn whole by the argument generator, then checked)"
                   data)))
           ((and (find :rest (getf data :arguments) :key (lambda (argument)
                                                            (getf argument :kind)))
                 (getf (getf data :argument-schema) :key-arguments))
            ;; &rest and &key read one tail, so the tail is drawn once for the
            ;; whole call; which specs fill it is the backend's choice.
            (list (arguments-section
                   "Arguments (:args; the call is drawn from the whole argument schema)" data)
                  (outline-line
                   (as-absent (concatenate 'string
                                           "&rest and &key share one tail, drawn once for the"
                                           " call; the whole call is checked against these"
                                           " specs.")))))
           (t
            (arguments-section "Arguments (:args; each drawn from its spec's generator)" data
                               :generators t)))
     (outline-section "Trials"
                      (outline-line
                       (as-absent (concatenate 'string
                                               "not part of the contract; supplied at run time"
                                               " (check-function :trials,"
                                               " check-contracts :trials)"))))
     (outline-section "Capabilities" (capabilities-field data)))))

(defun related-properties-section (name registry detail)
  "Return the section listing the properties registered about NAME."
  (let ((names (properties-for name registry)))
    (outline-section
     "Related properties (:about)"
     (if names
         (loop for property in names
               collect (if (eq detail :verification)
                           (outline-field (as-name property) "trials"
                                          (as-form (getf (property-data property :registry registry)
                                                         :trials)))
                           (outline-line (as-name property))))
         (outline-line (as-absent "No property is registered about this function"))))))

(defun function-outline (name registry detail &key results policy evidence)
  "Return the outline of everything REGISTRY declares about the function NAME.

NAME need not have a contract: the outline then says so and still lists the
properties and requirements registered about it."
  (let* ((registered (nth-value 1 (find-function-spec name registry)))
         (data (when registered (function-spec-data name :registry registry)))
         (interned (and name (symbol-package name))))
    (outline-section
     (list "Function" (as-name name t))
     (when data (documentation-line (getf data :documentation)))
     (outline-field "contract" (as-status :contract (if data :registered :not-registered)))
     (ecase detail
       ((:summary :full)
        (list (when data (contract-sections data))
              (related-properties-section name registry detail)
              (requirements-section-for name registry detail interned)
              (when (and data (eq detail :full))
                (list (when (getf data :fixture)
                        (fixture-section (getf data :fixture)))
                      (when (getf data :argument-generator)
                        (outline-section "Argument generator (:args-generator)"
                                         (outline-line (as-name (getf data :argument-generator)))))
                      (outline-section "Normalized argument specs"
                                       (loop for argument in (getf data :arguments)
                                             collect (ir-section
                                                      (list (as-name (getf argument :variable)))
                                                      (getf argument :spec))))
                      (dependencies-section (function-dependencies data))
                      (identity-section data)))
              (evidence-footer)))
       (:verification
        (list (when data (verification-sections data))
              (related-properties-section name registry detail)
              (requirements-section-for name registry detail interned)
              (evidence-footer)))
       (:evidence
        ;; A result saved for this function's contract is shown even when the
        ;; contract has since been removed; its declaration then reads
        ;; :DEFINITION-MISSING rather than the result being set aside.
        (list (results-section (append (when (or data
                                                 (member (list :function-spec name) results
                                                         :key #'result-subject :test #'equal))
                                         (list (list :function-spec name)))
                                       (loop for property in (properties-for name registry)
                                             collect (list :property property)))
                               results policy registry)
              (requirements-section-for name registry detail interned
                                        :assessed t :evidence evidence)))))))

(defun requirements-section-for (name registry detail interned &rest keys)
  "Return the Required laws section for NAME, or state that an uninterned NAME
cannot carry a requirement declaration."
  (if interned
      (apply #'requirements-section name registry detail keys)
      (outline-section "Required laws"
                       (outline-field "status" (as-status :requirement :not-required)))))

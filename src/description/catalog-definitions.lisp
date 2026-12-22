;;;; src/description/catalog-definitions.lisp
;;;;
;;;; Declaration outlines read from registered objects. Forms are bounded at
;;;; acquisition, before they become outline inlines.

(defpackage #:cl-spec/src/description/catalog-definitions
  (:use #:cl)
  (:import-from #:cl-spec/src/description/outline
                #:outline-section #:outline-field #:outline-line
                #:as-absent #:as-form #:as-name #:as-status)
  (:import-from #:cl-spec/src/description/markdown #:as-reference #:catalog-form)
  (:import-from #:cl-spec/src/ir
                #:spec #:spec-kind #:spec-source-form #:spec-generator-name
                #:spec-children #:reference-spec #:reference-spec-target)
  (:import-from #:cl-spec/src/property
                #:property-kind #:property-documentation #:property-targets #:property-tags
                #:property-arguments #:property-body #:property-trials #:property-source-form)
  (:import-from #:cl-spec/src/function-spec-definition
                #:function-spec-documentation #:function-spec-argument-specs
                #:function-spec-argument-generator #:function-spec-preconditions
                #:function-spec-capture-bindings #:function-spec-cases
                #:function-spec-return-spec #:function-spec-signal-spec
                #:function-spec-post-value-variables #:function-spec-postconditions
                #:function-spec-state-postconditions #:function-spec-condition-names
                #:function-spec-state-frame #:function-spec-fixture
                #:function-case-name #:function-case-documentation #:function-case-when-forms
                #:function-case-outcome-kind #:function-case-outcome-spec
                #:function-case-signal-spec
                #:function-case-post-value-variables #:function-case-postconditions
                #:function-case-state-postconditions #:function-case-condition-names)
  (:import-from #:cl-spec/src/fixture
                #:fixture-recipe-name #:fixture-recipe-spec #:fixture-isolation #:fixture-version
                #:fixture-setup-forms #:fixture-cleanup-forms #:fixture-around-forms)
  (:import-from #:cl-spec/src/state-frame-definition #:state-frame-clauses)
  (:export #:catalog-spec-outline #:catalog-property-outline #:catalog-function-outline))

(in-package #:cl-spec/src/description/catalog-definitions)

(defun documentation-line (documentation)
  "Bound and detach DOCUMENTATION before adding it to an outline."
  (when documentation
    (let ((inline (catalog-form documentation)))
      (outline-line (if (eq :form (first inline)) (second inline) inline)))))

(defun spec-inline (spec)
  "Describe the source of SPEC without asking for its structured projection."
  (if spec
      (let ((form (spec-source-form spec)))
        (if form (catalog-form form) (as-absent "no source form recorded")))
      (as-absent "not declared")))

(defun forms-section (title forms &optional names)
  "List source FORMS, with the aligned condition NAMES when present."
  (outline-section
   title
   (if forms
       (loop for form in forms
             for entry = (pop names)
             for line = (outline-line (catalog-form form))
             collect (if entry
                         (outline-section (as-form (getf entry :name))
                                          (documentation-line (getf entry :documentation))
                                          line)
                         line))
       (outline-line (as-absent "none declared")))))

(defun dependencies-section (roots &key generator modifies)
  "List direct dependencies named by the IR ROOTS and the other declarations."
  (let ((visited (make-hash-table :test #'eq))
        (names (make-hash-table :test #'equal))
        (lines nil))
    (labels ((note (kind name)
               (when (and name (symbolp name))
                 (let ((key (list kind name)))
                   (unless (gethash key names)
                     (setf (gethash key names) t)
                     (push (outline-line (as-form kind)
                                         (if (eq :spec kind)
                                             (as-reference kind name)
                                             (as-name name t)))
                           lines))))))
      (note :generator generator)
      ;; The stack borrows lists of siblings. Track their tails as well as
      ;; nodes so shared or cyclic IR cannot cause repeated traversal.
      (loop with pending = (list roots)
            while pending
            for siblings = (first pending)
            do (cond ((or (not (consp siblings)) (gethash siblings visited))
                      (pop pending))
                     (t
                      (setf (gethash siblings visited) t)
                      (let ((node (pop (first pending))))
                        (when (and (typep node 'spec) (not (gethash node visited)))
                          (setf (gethash node visited) t)
                          (if (typep node 'reference-spec)
                              (note :spec (reference-spec-target node))
                              (let ((children (spec-children node)))
                                (when children (push children pending))))
                          (note :generator (spec-generator-name node)))))))
      (dolist (clause modifies)
        (note :state-observer (first clause))))
    (outline-section "Dependencies (definitions this one names)"
                     (if lines (nreverse lines) (outline-line (as-absent "none"))))))

(defun catalog-spec-outline (name definition)
  "Return the Markdown catalog outline for the spec registered under NAME."
  (let ((generator (spec-generator-name definition)))
    (outline-section
     (list "Spec" (as-name name t))
     (outline-field "kind" (catalog-form (spec-kind definition)))
     (outline-field "source form" (spec-inline definition))
     (outline-field "generator" (if generator
                                    (as-name generator t)
                                    (as-absent "none declared")))
     (dependencies-section (list definition)))))

(defun argument-field (variable spec &key kind keyword supplied-p)
  "Describe an argument and any explicitly named generator on its spec."
  (let ((generator (spec-generator-name spec)))
    (outline-field (as-name variable)
                   (when kind (as-form kind))
                   (when keyword (as-form keyword))
                   (spec-inline spec)
                   (when supplied-p "supplied-p")
                   (when supplied-p (as-name supplied-p))
                   (when generator "generator")
                   (when generator (as-name generator t)))))

(defun catalog-property-outline (name definition)
  "Return the Markdown catalog outline for the property registered under NAME."
  (let ((arguments (property-arguments definition))
        (kind (property-kind definition))
        (targets (property-targets definition))
        (tags (property-tags definition))
        (body (property-body definition)))
    (outline-section
     (list "Property" (as-name name t))
     (documentation-line (property-documentation definition))
     (outline-field "kind" (if kind (as-form kind) (as-absent "not declared")))
     (outline-section "About (:about)"
                      (if targets
                          (loop for target in targets
                                collect (outline-line (as-reference :function-spec target)))
                          (outline-line (as-absent "no target declared"))))
     (when tags (outline-field "tags" (catalog-form tags)))
     (outline-section
      "Arguments"
      (if arguments
          (loop for (variable spec) in arguments collect (argument-field variable spec))
          (outline-line (as-absent "none: the call takes no argument"))))
     (if body
         (forms-section "Body (the last form's value is the verdict)" body)
         (let ((declaration (property-source-form definition)))
           (outline-section "Declaration"
                            (outline-line (if declaration
                                              (catalog-form declaration)
                                              (as-absent "no source declaration recorded"))))))
     (outline-section "Trials (:trials, by profile)"
                      (outline-field "table" (catalog-form (property-trials definition))))
     (dependencies-section (mapcar #'second arguments)))))

(defun function-arguments-section (declarations)
  "Describe normalized function DECLARATIONS and return their IR roots as a second value."
  ;; The stored argument declarations are normalized. Reading them directly
  ;; avoids deriving an argument schema or refreshing the call-layout cache.
  (let ((kind nil) (keys-p nil) (allow-other-keys-p nil) (fields nil) (roots nil))
    (dolist (declaration declarations)
      (case declaration
        (&optional (setf kind :optional))
        (&rest (setf kind :rest))
        (&key (setf kind :key keys-p t))
        (&allow-other-keys (setf allow-other-keys-p t))
        (otherwise
         (destructuring-bind (binder spec &optional supplied-p) declaration
           (let* ((key-p (eq :key kind))
                  (name (if key-p (second binder) binder)))
             (push spec roots)
             (push (argument-field name spec :kind kind :supplied-p supplied-p
                                   :keyword (when key-p (first binder)))
                   fields))))))
    (values
     (outline-section
      "Arguments (:args)"
      (nreverse fields)
      (when keys-p
        (outline-field "keywords"
                       (if allow-other-keys-p
                           "&key with &allow-other-keys accepts any keyword"
                           (concatenate 'string
                                        "&key accepts the listed keywords. The call can accept more"
                                        " if its first :allow-other-keys argument is true"))))
      (unless declarations
        (outline-line (as-absent "none: the call takes no argument"))))
     (nreverse roots))))

(defun case-section (case)
  "Describe the guard and required outcome of a declared CASE."
  (let ((names (function-case-condition-names case))
        (signals (function-case-signal-spec case))
        (post (function-case-postconditions case))
        (post-variables (function-case-post-value-variables case))
        (state-post (function-case-state-postconditions case)))
    (outline-section
     (as-form (function-case-name case))
     (documentation-line (function-case-documentation case))
     (outline-field "when" (catalog-form (first (function-case-when-forms case))))
     (when signals
       (outline-field "either" "a return or an error; each must satisfy its own line"))
     (outline-field (if (eq :signals (function-case-outcome-kind case)) "signals" "returns")
                    (spec-inline (function-case-outcome-spec case)))
     (when signals (outline-field "signals" (spec-inline signals)))
     (unless (eq :primary post-variables)
       (outline-field "post values" (catalog-form post-variables)))
     (when post (forms-section "post" post (getf names :post)))
     (when state-post (forms-section "state-post" state-post (getf names :state-post))))))

(defun outcome-sections (contract returns signals names)
  "Describe the outcome and following conditions of a case-less CONTRACT."
  (let ((post-variables (function-spec-post-value-variables contract))
        (state-post (function-spec-state-postconditions contract)))
    (list
     (if signals
         (outline-section "Signals (:signals)" (outline-line (spec-inline signals)))
         (outline-section "Returns (:returns)" (outline-line (spec-inline returns))))
     (unless (eq :primary post-variables)
       (outline-section "Return value names (:post-values)"
                        (outline-line (catalog-form post-variables))))
     (unless signals
       (forms-section "Postconditions (:post)" (function-spec-postconditions contract)
                      (getf names :post)))
     (when state-post
       (forms-section "State after the call (:state-post)" state-post (getf names :state-post))))))

(defun fixture-section (fixture)
  "Describe the recipe spec and hook forms, without retrieving executable hooks."
  (let* ((recipe (fixture-recipe-spec fixture))
         (generator (spec-generator-name recipe))
         (around (fixture-around-forms fixture)))
    (outline-section
     "Fixture (:fixture, with generated recipes and arguments built by :setup)"
     (outline-field "recipe" (as-name (fixture-recipe-name fixture)) (spec-inline recipe)
                    "generator" (if generator (as-name generator t) (as-absent "from the spec")))
     (outline-field "isolation" (as-form (fixture-isolation fixture)))
     (outline-field "version" (catalog-form (fixture-version fixture)))
     (forms-section "setup (returns the argument list)" (fixture-setup-forms fixture))
     (forms-section "cleanup" (fixture-cleanup-forms fixture))
     (when around (forms-section "around" around)))))

(defun contract-sections (contract)
  "Describe CONTRACT's declarations and dependencies in declaration order."
  (multiple-value-bind (arguments argument-roots)
      (function-arguments-section (function-spec-argument-specs contract))
    (let* ((names (function-spec-condition-names contract))
           (captures (function-spec-capture-bindings contract))
           (cases (function-spec-cases contract))
           (returns (function-spec-return-spec contract))
           (signals (function-spec-signal-spec contract))
           (fixture (function-spec-fixture contract))
           (frame (function-spec-state-frame contract))
           (modifies (when frame (state-frame-clauses frame)))
           (generator (function-spec-argument-generator contract)))
      (list
       arguments
       (forms-section "Preconditions (:pre)" (function-spec-preconditions contract)
                      (getf names :pre))
       (when captures
         (outline-section "Observed before the call (:capture)"
                          (loop for (name form) in captures
                                collect (outline-field (as-name name) (catalog-form form)))))
       (if cases
           (outline-section "Cases (:cases, with exactly one selected per call)"
                            (mapcar #'case-section cases))
           (outcome-sections contract returns signals names))
       (when modifies (forms-section "Modified state (:modifies)" modifies))
       (when fixture (fixture-section fixture))
       (when generator
         (outline-section "Argument generator (:args-generator)"
                          (outline-line (as-name generator t))))
       (dependencies-section
        (nconc argument-roots (list returns signals)
               (mapcar #'function-case-outcome-spec cases)
              (remove nil (mapcar #'function-case-signal-spec cases))
               (when fixture (list (fixture-recipe-spec fixture))))
        :generator generator :modifies modifies)))))

(defun catalog-function-outline (name definition)
  "Return the Markdown catalog outline for NAME, even if its contract is absent."
  (outline-section
   (list "Function" (as-name name t))
   (when definition (documentation-line (function-spec-documentation definition)))
   (outline-field "contract" (as-status :contract (if definition :registered :not-registered)))
   (when definition (contract-sections definition))))

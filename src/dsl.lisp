;;;; src/dsl.lisp
;;;;
;;;; Surface macros (specification §37).  The macros are syntax sugar only:
;;;; they capture the source form and location and hand everything else to the
;;;; normalizer and the registry.  Keeping them thin is what lets the DSL
;;;; change without disturbing the Semantic IR or the introspection API.
;;;;
;;;; Malformed declarations are refused during macroexpansion. Spec normalization
;;;; runs when the expansion is evaluated, before the definition is registered.

(defpackage #:cl-spec/src/dsl
  (:use #:cl)
  (:import-from #:cl-spec/src/state-frame-definition #:make-state-frame #:valid-frame-clauses-p
                #:frame-key-set-form-p #:check-frame-key-set)
  (:import-from #:cl-spec/src/fixture #:trial-fixture)
  (:import-from #:cl-spec/src/guard-references
                #:guard-return-reference #:guard-free-variables #:return-value-symbol)
  (:import-from #:cl-spec/src/definition-validation #:finite-definition-form-p)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/conditions
                #:invalid-spec-form
                #:invalid-property-form
                #:invalid-function-spec-form
                #:invalid-function-spec-form-form
                #:invalid-function-spec-form-reason
                #:invalid-generator-form)
  (:import-from #:cl-spec/src/call-schema
                #:validate-call-declarations #:call-declaration-variables
                #:normalize-return-declaration)
  (:import-from #:cl-spec/src/normalize
                #:normalize-spec-form)
  (:import-from #:cl-spec/src/registry
                #:register-spec #:check-spec-name)
  (:import-from #:cl-spec/src/property
                #:property #:*property-checkpoint*
                #:register-property
                #:+trial-profiles+
                #:trial-profile-p)
  (:import-from #:cl-spec/src/function-spec-definition
                #:function-spec
                #:make-function-case-with-guard
                #:register-function-spec #:validate-post-value-variables)
  (:import-from #:cl-spec/src/generator-definition
                #:custom-generator
                #:register-generator)
  (:import-from #:cl-spec/src/utils/source-location
                #:current-source-location)
  (:export #:defspec
           #:defspec-function
           #:defproperty
           #:defgenerator))

(in-package #:cl-spec/src/dsl)

(defun proper-list-p (value)
  "Use the shared cycle-safe proper-list check."
  (finite-list-p value))

(defparameter *spec-option-keywords* '(:generator)
  "Keywords that may head an option clause in a DEFSPEC form.

Deliberately short: §52 keeps the MVP spec syntax to a form and this one clause,
and a clause DEFSPEC does not know is refused rather than ignored -- a definition
that named a generator and lost the clause would look like a spec drawing from
that generator while the backend went on deriving values from the DSL.")

(defun spec-generator-option (options)
  "Return the custom generator named by the DEFSPEC OPTIONS, or NIL.

Only (:GENERATOR NAME) is accepted, and anything else is refused for the reason
§17 refuses an unknown contract clause: a definition that named a generator and
had the clause silently dropped would look like a spec drawing from it while the
backend derived values from the DSL instead."
  (unless (proper-list-p options)
    (error 'invalid-spec-form :form options
                              :reason "options must be a finite proper list"))
  (let ((generator nil))
    (dolist (option options)
      (unless (and (consp option)
                   (proper-list-p option)
                   (keywordp (first option)))
        (error 'invalid-spec-form :form option
                                  :reason "expected a clause headed by a keyword"))
      (let ((head (first option)))
        (unless (member head *spec-option-keywords*)
          (error 'invalid-spec-form
                 :form option
                 :reason (format nil "~S is not a DEFSPEC option; the only one is ~
                                      (:generator NAME)"
                                 head)))
        (unless (= 2 (length option))
          (error 'invalid-spec-form :form option
                                    :reason ":generator takes exactly one name"))
        (when generator
          (error 'invalid-spec-form :form option
                                    :reason ":generator appears more than once"))
        (let ((name (second option)))
          (unless (and name (symbolp name) (not (keywordp name)))
            (error 'invalid-spec-form
                   :form option
                   :reason ":generator takes a symbol naming a generator"))
          (setf generator name))))
    generator))

(defmacro defspec (name form &body options)
  "Define a spec named NAME from spec DSL FORM.

FORM is normalized into a Semantic IR object and registered in *REGISTRY*.
The original form and the definition site are kept on the resulting spec.

  (defspec positive-integer
    (and integer (range 1 *)))

OPTIONS is a list of clauses.  The only one this version accepts is
(:GENERATOR NAME), naming a DEFGENERATOR generator whose values the backend draws
instead of deriving them from FORM (specification §11).  For an AND, a generator
on the whole AND wins.  Otherwise a unique conjunct that carries a custom
generator is used as the generation source and the whole AND filters its draws;
two or more such conjuncts signal GENERATOR-UNAVAILABLE, because the backend never
silently picks one or ignores one.  See the bounded-AND addendum in §73.5.

NAME must be a symbol other than NIL, a keyword or a Common Lisp type name;
anything else signals INVALID-SPEC-FORM when the macro expands."
  (check-spec-name name)
  (let ((location (current-source-location))
        (generator (spec-generator-option options)))
    `(register-spec ',name
                    (normalize-spec-form ',form
                                         :name ',name
                                         :generator ',generator
                                         :source-location ',location))))

(defparameter *function-spec-clause-keywords*
  '(:args :args-generator :fixture :pre :capture :modifies :returns :post :post-values :signals
    :state-post :cases)
  "Clause heads DEFSPEC-FUNCTION accepts (specification §17, §73.1 D1).")

(defparameter *function-case-clause-keywords*
  '(:when :returns :signals :either :post :post-values :state-post)
  "Clause heads a case inside a DEFSPEC-FUNCTION :CASES clause accepts.

Deliberately short.  A case rules one outcome, or one :EITHER; per-case :args,
:args-generator, :pre, nested :cases, :else and priority are not part of this
version, and a clause that is not listed is refused rather than ignored.")

(defun function-spec-error (form reason)
  "Signal INVALID-FUNCTION-SPEC-FORM for FORM with REASON."
  (error 'invalid-function-spec-form :form form :reason reason))

(defun lambda-list-keyword-name-p (object)
  "Return true when OBJECT is a symbol whose name begins with an ampersand."
  (let ((name (and object (symbolp object) (symbol-name object))))
    (and name (plusp (length name)) (char= #\& (char name 0)))))

(defun symbol-occurs-p (symbol tree)
  "Return true when SYMBOL appears in TREE somewhere it could be a variable.

Quoted subforms are skipped.  A symbol under QUOTE is data -- a type name, a
member of a list, a mode keyword -- and can never be a variable reference, so
counting it refused (:pre (not (eq mode 'result))) as a contract that touches
the return value."
  (cond ((eq symbol tree) t)
        ((and (consp tree) (eq 'quote (car tree))) nil)
        ((consp tree)
         (or (symbol-occurs-p symbol (car tree))
             (symbol-occurs-p symbol (cdr tree))))
        (t nil)))

(defun result-named-symbols (tree)
  "Return the distinct symbols named \"RESULT\" occurring in TREE as variables."
  (let ((found '()))
    (labels ((walk (node)
               (cond ((and (consp node) (eq 'quote (car node))))
                     ((consp node) (walk (car node)) (walk (cdr node)))
                     ((and node (symbolp node) (not (constantp node))
                           (string= (symbol-name node) "RESULT"))
                      (pushnew node found)))))
      (walk tree))
    found))

(defun named-condition-p (element)
  "True when ELEMENT of a condition clause is written as a named condition.

A named condition is ((NAME [DOCUMENTATION]) FORM): a list whose first element is
itself a list headed by a keyword.  No Common Lisp form has that shape -- the car
of a compound form is a symbol or a lambda expression (CLHS 3.1.2.1.2) -- so no
form that was valid before named conditions existed is reread as one, whatever
functions, local or global, are defined on keywords."
  (and (consp element) (consp (first element)) (keywordp (first (first element)))))

(defun parse-condition-forms (clause elements)
  "Split the ELEMENTS of a :PRE, :POST, :POST-VALUES or :STATE-POST CLAUSE.

An element is either an ordinary form or a named condition, ((NAME) FORM) or
((NAME DOCUMENTATION) FORM), where NAME is a keyword unique within the clause and
DOCUMENTATION a string.  Return two values: the forms in order with the names
taken off, so they compile and run exactly as if written bare, and a list
aligned with them holding (:NAME NAME [:DOCUMENTATION STRING]) for each named
form and NIL for each other one, or NIL when no form is named."
  (let ((forms '()) (table '()) (seen '()))
    (dolist (element elements)
      (if (named-condition-p element)
          (let* ((head (first element))
                 (name (first head)))
            (unless (and (proper-list-p element) (= 2 (length element))
                         (proper-list-p head)
                         (or (= 1 (length head))
                             (and (= 2 (length head)) (stringp (second head)))))
              (function-spec-error
               clause
               (format nil "the named condition ~S must be ((~S) FORM) or ~
                            ((~S \"documentation\") FORM)"
                       name name name)))
            (when (stringp (second element))
              (function-spec-error
               clause
               (format nil "the named condition ~S has a string where its condition form ~
                            belongs; put documentation inside the name list"
                       name)))
            (when (member name seen)
              (function-spec-error
               clause (format nil "the condition name ~S appears twice in one clause" name)))
            (push name seen)
            (push (second element) forms)
            (push (if (second head)
                      (list :name name :documentation (second head))
                      (list :name name))
                  table))
          (progn
            (when (and (consp element) (consp (first element))
                       (not (eq 'lambda (caar element))))
              (function-spec-error clause "the condition name must be a keyword"))
            (push element forms)
            (push nil table))))
    (values (nreverse forms) (when seen (nreverse table)))))

(defmacro named-clause-forms (clause elements key names)
  "Return the bare forms of ELEMENTS, recording their name table under KEY in NAMES.

NAMES is a place holding a plist; nothing is recorded when no form is named."
  (let ((forms (gensym "FORMS")) (table (gensym "TABLE")))
    `(multiple-value-bind (,forms ,table) (parse-condition-forms ,clause ,elements)
       (when ,table
         (setf ,names (append ,names (list ,key ,table))))
       ,forms)))

(defun parse-function-case (case-form args)
  "Parse one case: a keyword name, one optional docstring, one :WHEN and one outcome.

Returns a plist of :NAME :DOCUMENTATION :WHEN :OUTCOME-KIND :RETURNS :SIGNALS
:POST :POST-VALUES :STATE-POST and :SOURCE-FORM.  An :EITHER outcome fills both
:RETURNS and :SIGNALS, and its inner clauses obey the rules they have directly
in a case.  The contract's ARGS are needed here because explicit :POST-VALUES
names are checked against its argument bindings, exactly as the contract-level
clause does."
  (unless (and (consp case-form) (proper-list-p case-form) (keywordp (first case-form)))
    (function-spec-error case-form "expected a case headed by a keyword name"))
  (let ((name (first case-form))
        (body (rest case-form))
        (documentation nil)
        (when-clause nil)
        (returns nil)
        (signals nil)
        (post nil)
        (post-values :primary)
        (state-post nil)
        (condition-names '())
        ;; Heads written directly in the case, and heads written inside :EITHER.
        (seen '())
        (either-seen '()))
    (when (stringp (first body))
      (setf documentation (pop body)))
    (labels ((clause-head (clause accepted previous place)
               ;; Return the head of CLAUSE, or refuse it in PLACE.
               (unless (and (consp clause) (proper-list-p clause) (keywordp (first clause)))
                 (function-spec-error
                  clause (format nil "expected ~A clause headed by a keyword" place)))
               (let ((head (first clause)))
                 (unless (member head accepted)
                   (function-spec-error
                    clause
                    (format nil "~S is not supported in ~A; ~A accepts ~{~S~^, ~}"
                            head place place accepted)))
                 (when (member head previous)
                   (function-spec-error
                    clause (format nil "~S appears more than once in ~A" head place)))
                 head))
             (read-clause (head clause)
               (ecase head
                 (:when
                  (unless (= 2 (length clause))
                    (function-spec-error clause ":when takes exactly one form"))
                  (setf when-clause clause))
                 (:returns
                  (unless (= 2 (length clause))
                    (function-spec-error clause ":returns takes exactly one spec form"))
                  (let ((form (second clause)))
                    (when (and (consp form) (symbolp (first form))
                               (string= "VALUES" (symbol-name (first form))))
                      (normalize-return-declaration form))
                    (when (null form)
                      ;; The same rule the contract-level :RETURNS has: NIL is the type
                      ;; with no members, so this case would report every value as a
                      ;; violation, including the NIL its author meant.
                      (function-spec-error
                       clause "nothing satisfies the empty type NIL; write NULL instead"))
                    (setf returns form)))
                 (:signals
                  (unless (and (= 2 (length clause)) (second clause))
                    (function-spec-error clause ":signals takes exactly one non-NIL spec form"))
                  (setf signals (second clause)))
                 (:either
                  (dolist (inner (rest clause))
                    (let ((inner-head (clause-head inner
                                                   '(:returns :signals :post :post-values)
                                                   either-seen "an :either")))
                      (push inner-head either-seen)
                      (read-clause inner-head inner)))
                  (unless (and returns signals
                               (member :returns either-seen) (member :signals either-seen))
                    (function-spec-error
                     clause ":either requires exactly one :returns and one :signals")))
                 (:state-post
                  (unless (rest clause)
                    (function-spec-error clause ":state-post requires at least one form"))
                  (setf state-post (named-clause-forms clause (rest clause) :state-post
                                                       condition-names)))
                 (:post (setf post (named-clause-forms clause (rest clause) :post
                                                       condition-names)))
                 (:post-values
                  (unless (and (>= (length clause) 3) (proper-list-p (second clause)))
                    (function-spec-error
                     clause ":post-values requires a names list and predicate forms"))
                  (setf post-values (second clause)
                        post (named-clause-forms clause (cddr clause) :post
                                                 condition-names))))))
      (dolist (clause body)
        (let ((head (clause-head clause *function-case-clause-keywords* seen "a case")))
          (push head seen)
          (read-clause head clause))))
    (unless when-clause
      (function-spec-error case-form "every case requires exactly one (:when FORM) condition"))
    (if (member :either seen)
        (when (intersection '(:returns :signals :post :post-values) seen)
          (function-spec-error
           case-form
           ":returns, :signals, :post and :post-values belong inside :either, not beside it"))
        (unless (eq (null returns) (not (null signals)))
          (function-spec-error
           case-form
           "a case requires exactly one of :returns, :signals and :either")))
    (when (or (subsetp '(:post :post-values) seen)
              (subsetp '(:post :post-values) either-seen))
      ;; The same rule the contract-level clauses have: letting :post-values win
      ;; because it was written last would silently drop the other predicate.
      (function-spec-error case-form ":post and :post-values are exclusive"))
    (when (and (member :signals seen)
               (or (member :post seen) (member :post-values seen)))
      ;; Judged by clause occurrence, not by the body: an empty (:post) is still
      ;; a written :post clause, and a :signals case may not carry one.  A
      ;; :state-post is a separate clause and is allowed here.
      (function-spec-error case-form "a :signals case cannot carry :post or :post-values"))
    (unless (eq post-values :primary)
      (unless (and (proper-list-p returns) (symbolp (first returns))
                   (string= "VALUES" (symbol-name (first returns))))
        (function-spec-error
         case-form ":post-values requires a fixed (values ...) return declaration"))
      (validate-post-value-variables post-values (length (rest returns))
                                     (call-declaration-variables args)))
    (list :name name :documentation documentation
          :when (second when-clause)
          :outcome-kind (cond ((member :either seen) :either) (returns :returns) (t :signals))
          :returns returns :signals signals :post post :post-values post-values
          :state-post state-post
          :condition-names condition-names
          :source-form case-form)))

(defun parse-function-cases (case-clauses args)
  "Parse every case of a :CASES clause, refusing a name used twice."
  (let ((cases '())
        (names '()))
    (dolist (case-form case-clauses)
      (let* ((case (parse-function-case case-form args))
             (name (getf case :name)))
        (when (member name names)
          (function-spec-error case-form (format nil "case ~S appears more than once" name)))
        (push name names)
        (push case cases)))
    (nreverse cases)))

(defun parse-capture-bindings (clause)
  "Parse a :CAPTURE CLAUSE into ordered (NAME FORM) pairs, or refuse it.

Each binding is exactly two elements and NAME is a bindable symbol: a
non-constant, non-keyword symbol whose name does not begin with an ampersand,
and unique among the bindings."
  (unless (rest clause)
    (function-spec-error clause ":capture requires at least one (NAME FORM) binding"))
  (let ((bindings '())
        (names '()))
    (dolist (binding (rest clause))
      (unless (and (consp binding) (proper-list-p binding) (= 2 (length binding)))
        (function-spec-error binding "expected a (NAME FORM) capture binding"))
      (let ((name (first binding)))
        (unless (and name (symbolp name) (not (keywordp name)) (not (constantp name))
                     (not (lambda-list-keyword-name-p name)))
          (function-spec-error
           binding "a capture name must be a bindable non-constant, non-keyword variable"))
        (when (member name names)
          (function-spec-error binding (format nil "capture ~S appears more than once" name)))
        (push name names)
        (push binding bindings)))
    (nreverse bindings)))

(defun check-capture-collisions (capture args post-values cases)
  "Refuse a capture name that collides with an existing binding.

Checked after every clause is read, because :CAPTURE may be written before the
:ARGS and :POST-VALUES clauses it has to be compared against.  Covers argument
and supplied-p variables, the return-value binding RESULT, and the explicit
return names of a contract-level or case-level :POST-VALUES."
  (let* ((variables (call-declaration-variables args))
         (result (return-value-symbol variables)))
    (labels ((refuse (name reason)
               (function-spec-error
                (assoc name capture)
                (format nil "capture ~S ~A" name reason)))
             (explicit (plist)
               (unless (eq :primary plist) plist)))
      (dolist (binding capture)
        (let ((name (first binding)))
          (cond
            ((member name variables)
             (refuse name "collides with an argument or supplied-p variable"))
            ((and result (eq name result))
             (refuse name "collides with the return-value binding RESULT"))
            ((member name (explicit post-values))
             (refuse name "collides with a contract-level :post-values name"))
            ((loop for case in cases
                   thereis (member name (explicit (getf case :post-values))))
             (refuse name "collides with a case :post-values name"))))))
    capture))

(defun expand-fixture-clause (clause)
  "Validate an inline fixture and expand its compiled recipe hooks."
  (let ((entries (rest clause))
        (required '(:isolation :version :recipe :setup :cleanup))
        (seen nil))
    (unless (and (proper-list-p entries) (finite-definition-form-p entries))
      (function-spec-error clause "fixture clauses must be finite"))
    (dolist (entry entries)
      (unless (and (proper-list-p entry) (consp entry)
                   (or (member (first entry) required) (eq :around (first entry)))
                   (not (member (first entry) seen)))
        (function-spec-error entry "invalid or duplicate fixture clause"))
      (push (first entry) seen))
    (unless (subsetp required seen)
      (function-spec-error clause "fixture requires isolation, version, recipe, setup and cleanup"))
    (let* ((isolation (assoc :isolation entries))
           (mode (second isolation))
           (version (assoc :version entries))
           (recipe (assoc :recipe entries))
           (setup (assoc :setup entries))
           (cleanup (assoc :cleanup entries))
           (around (assoc :around entries)))
      (unless (and (= 2 (length isolation))
                   (if around (eq :around mode) (eq :fresh mode))
                   (= 2 (length version)) (typep (second version) '(integer 1 *))
                   (= 2 (length recipe)) (proper-list-p (second recipe))
                   (= 2 (length (second recipe))))
        (function-spec-error clause "invalid fixture isolation, version or recipe"))
      (let ((name (first (second recipe))))
        (flet ((binding-p (symbol)
                 (and symbol (symbolp symbol) (not (keywordp symbol))
                      (not (constantp symbol))
                      (not (lambda-list-keyword-name-p symbol)))))
          (unless (binding-p name)
            (function-spec-error recipe "invalid recipe binding"))
          (dolist (hook (if around (list setup cleanup around) (list setup cleanup)))
            (unless (and (>= (length hook) 3) (proper-list-p (second hook))
                         (= 1 (length (second hook)))
                         (binding-p (first (second hook)))
                         (or (eq hook around) (not (eq name (first (second hook))))))
              (function-spec-error
               hook
               (if (eq hook around)
                   "around requires one trial binding and a body"
                   (format nil "setup and cleanup require a body and a context binding ~
                                distinct from the recipe"))))))
        `(make-instance 'trial-fixture
                        :isolation ,mode :version ,(second version)
                        :recipe-name ',name :recipe-spec ',(second (second recipe))
                        :setup-forms ',(cddr setup) :cleanup-forms ',(cddr cleanup)
                        :setup-function
                        (lambda (,name ,@(second setup))
                          (declare (ignorable ,name ,@(second setup)))
                          ,@(cddr setup))
                        :cleanup-function
                        (lambda (,name ,@(second cleanup))
                          (declare (ignorable ,name ,@(second cleanup)))
                          ,@(cddr cleanup))
                        ,@(when around
                            `(:around-forms ',(rest around)
                              :around-function
                              (lambda ,(second around)
                                (declare (ignorable ,@(second around)))
                                ,@(cddr around)))))))))

(defun parse-function-spec-clauses (name clauses)
  "Split clauses into documentation, arguments, pre/returns/post, generator, signals and post names.

Every clause is checked here rather than at check time, so a contract the
checker could not honour never reaches the registry.  A NIL RETURNS therefore
means the contract named no return spec: (:returns nil) is refused, so the two
cannot be confused."
  (unless (and name (symbolp name) (not (keywordp name)))
    (function-spec-error name "the specified function must be named by a symbol"))
  (unless (proper-list-p clauses)
    (function-spec-error clauses "clauses must be a finite proper list"))
  (let ((documentation nil)
        (seen '())
        (args nil)
        (pre nil)
        (returns nil)
        (post nil)
        (post-values :primary)
        (signals nil)
        (capture nil)
        (state-post nil)
        (case-clauses nil)
        (argument-generator nil)
        (fixture nil)
        (modifies nil)
        (condition-names '()))
    ;; A leading string is documentation, even when no clauses follow.
    (when (stringp (first clauses))
      (setf documentation (pop clauses)))
    (dolist (clause clauses)
      (unless (and (consp clause) (keywordp (first clause)))
        (function-spec-error clause "expected a clause headed by a keyword"))
      (unless (proper-list-p clause)
        (function-spec-error clause "a clause must be a proper list"))
      (let ((head (first clause)))
        (unless (member head *function-spec-clause-keywords*)
          (function-spec-error
           clause
           (format nil "~S is not supported; DEFSPEC-FUNCTION accepts ~{~S~^, ~}"
                   head *function-spec-clause-keywords*)))
        (when (member head seen)
          (function-spec-error clause (format nil "~S appears more than once" head)))
        (push head seen)
        (ecase head
          (:args (setf args (rest clause)))
          (:fixture (setf fixture (expand-fixture-clause clause)))
          (:args-generator
           (unless (and (= 2 (length clause))
                        (second clause) (symbolp (second clause))
                        (not (keywordp (second clause))))
             (function-spec-error clause ":args-generator takes one generator name"))
           (setf argument-generator (second clause)))
          (:pre (setf pre (named-clause-forms clause (rest clause) :pre condition-names)))
          (:capture (setf capture (parse-capture-bindings clause)))
          (:modifies
           (unless (valid-frame-clauses-p (rest clause))
             (function-spec-error clause ":modifies needs (observer key-form ...) groups"))
           (setf modifies (rest clause)))
          (:state-post
           (unless (rest clause)
             (function-spec-error clause ":state-post requires at least one form"))
           (setf state-post (named-clause-forms clause (rest clause) :state-post
                                                condition-names)))
          (:cases
           (unless (rest clause)
             (function-spec-error clause ":cases requires at least one case"))
           (setf case-clauses (rest clause)))
          (:post (setf post (named-clause-forms clause (rest clause) :post condition-names)))
          (:post-values
           (unless (and (>= (length clause) 3) (proper-list-p (second clause)))
             (function-spec-error clause ":post-values requires a names list and predicate forms"))
           (setf post-values (second clause)
                 post (named-clause-forms clause (cddr clause) :post condition-names)))
          (:signals
           (unless (and (= 2 (length clause)) (second clause))
             (function-spec-error clause ":signals takes exactly one non-NIL spec form"))
           (setf signals (second clause)))
          (:returns
           (unless (= 2 (length clause))
             (function-spec-error clause ":returns takes exactly one spec form"))
           (let ((form (second clause)))
              (when (and (consp form) (symbolp (first form))
                         (string= "VALUES" (symbol-name (first form))))
                (normalize-return-declaration form))
             (when (null form)
               ;; NIL as a type specifier is the type with no members, so this
               ;; contract reports every return value as a violation --
               ;; including the NIL its author meant.
               ;; A plain string, not a format control: FUNCTION-SPEC-ERROR
               ;; stores it and the report prints it with ~A, so a ~ here
               ;; would reach the reader literally.
               (function-spec-error
                clause
                "nothing satisfies the empty type NIL; write NULL instead"))
             (setf returns form))))))
    (when (and (member :post seen) (member :post-values seen))
      (function-spec-error clauses ":post and :post-values are exclusive"))
    (when (and signals (or (member :returns seen) (member :post seen) (member :post-values seen)))
      (function-spec-error clauses ":signals cannot coexist with returns or postconditions"))
    (when (and case-clauses
               (or (member :returns seen) (member :post seen)
                   (member :post-values seen) (member :signals seen)
                   (member :state-post seen)))
      (function-spec-error
       clauses
       (format nil ":cases cannot be combined with a top-level :returns, :signals, :post, ~
                    :post-values or :state-post; each case rules its own outcome and ~
                    there is no shared one")))
    (unless (eq post-values :primary)
      (unless (and (proper-list-p returns) (symbolp (first returns))
                    (string= "VALUES" (symbol-name (first returns))))
        (function-spec-error
         clauses ":post-values requires a fixed (values ...) return declaration"))
      (validate-post-value-variables post-values (length (rest returns))
                                     (call-declaration-variables args)))
    (when (and fixture argument-generator)
      (function-spec-error clauses ":fixture and :args-generator are exclusive"))
    (let ((cases (parse-function-cases case-clauses args)))
      (check-capture-collisions capture args post-values cases)
      (values documentation args pre returns post argument-generator signals post-values
              capture state-post cases fixture modifies condition-names))))

(defun parse-required-spec-arguments (args)
  "Return ARGS unchanged after refusing the :ARGS syntax §17 defers.

The MVP checks required positional parameters only.  A lambda list keyword is
named in the refusal rather than dropped, because a contract that quietly
ignored &KEY would report a verified result for arguments nothing generated --
and it is checked in the parameter position as well as on its own, because
(&optional integer) reads as a well formed pair whose parameter is named
&OPTIONAL.  That registered, and reported :PASSED over 25 trials, for a
signature nothing had checked.

A parameter name also has to be bindable: the :PRE and :POST predicates are
compiled into lambdas over these names, and a constant such as T emitted into a
lambda list is a compiler error about a form the author never wrote."
  (unless (proper-list-p args)
    (function-spec-error args "arguments must be a finite proper list"))
  (let ((variables '()))
    (dolist (entry args)
      (when (lambda-list-keyword-name-p entry)
        (function-spec-error
         entry
         (format nil "~S is not supported; :args takes required parameters only"
                 entry)))
      (unless (and (consp entry) (proper-list-p entry) (= 2 (length entry)))
        (function-spec-error entry "expected (parameter spec-form)"))
      (let ((name (first entry)))
        (when (lambda-list-keyword-name-p name)
          (function-spec-error
           entry
           (format nil "~S is not supported; :args takes required parameters only"
                   name)))
        (unless (and name (symbolp name) (not (keywordp name)))
          (function-spec-error entry "expected (parameter spec-form)"))
        (when (constantp name)
          (function-spec-error
           entry
           (format nil "~S names a constant and cannot be bound as a parameter"
                   name)))
        (when (member name variables)
          (function-spec-error entry (format nil "~S is specified twice as a parameter" name)))
        (push name variables)))
    args))

(defun parse-function-spec-arguments (args)
  "Validate positional, rest and explicit keyword declarations before macro expansion."
  (validate-call-declarations args))

(defun expand-postcondition-forms (forms &optional (index 0) (tag :cl-spec-post-form-failure))
  "Compile short-circuiting FORMS with an internal failure index.
The primary value remains the predicate result. Only a false result carries the
tagged secondary values consumed by the checker; no form runs twice.  TAG names
the clause family so a failure cannot be mistaken for one of another family."
  (let ((value (gensym "POST-VALUE")))
    `(let ((,value ,(first forms)))
       (if ,value
           ,(if (rest forms)
                (expand-postcondition-forms (rest forms) (1+ index) tag)
                value)
           (values nil ,index ,tag)))))

(defun check-post-result-references (post variables candidate names)
  "Refuse ambiguous RESULT references in a contract or case postcondition.
The first parameter's package is only a proxy for the package in which POST
was read. For example, CL:COUNT has no RESULT in its home package. Leaving
another package's RESULT free could silently capture an unrelated value."
  (when (and names (not (equal names (list candidate))))
    (function-spec-error
     (cons :post post)
     (format nil "cannot tell which symbol names the return value: ~
:post uses ~{~S~^ and ~}, and the contract's own package resolves RESULT to ~
~:[nothing~;~:*~S~].  Rename the parameter, or write the postcondition in the ~
package the return value's name belongs to"
             names candidate)))
  (when (and names (member candidate variables))
    (function-spec-error
     (cons :post post)
     (format nil "~S is both a parameter and the name :post uses for the ~
return value"
             candidate))))

(defun expand-postcondition-body (post variables captures post-values environment)
  "Return the expanded predicate body and the symbol to bind to the primary value.
Expand once with the postcondition's lexical bindings in scope, including a
tentative RESULT to shadow an enclosing symbol macro. Inspect the body without
its lambda list so that a reference to an argument named RESULT is visible."
  (let* ((candidate (return-value-symbol variables))
         (bindable (and candidate (not (constantp candidate)) (not (member candidate variables))))
         (parameters (append (when bindable (list candidate)) variables captures
                             (unless (eq post-values :primary) post-values)))
         (form `(lambda ,parameters
                  (declare (ignorable ,@parameters))
                  ,(expand-postcondition-forms post))))
    (multiple-value-bind (expanded expanded-p) (expand-guard-lambda form environment)
      (let* ((body (car (last expanded)))
             (names (if expanded-p
                        (remove-if-not (lambda (name) (string= "RESULT" (symbol-name name)))
                                       (guard-free-variables body environment parameters
                                                             :expanded-p t))
                        (result-named-symbols post))))
        (check-post-result-references post variables candidate names)
        ;; Without a native walker the compiler may still introduce RESULT.
        (values body (if (and bindable (or names (not expanded-p)))
                         candidate
                         (gensym "RESULT")))))))

(defun expand-postcondition-function (post post-values variables captures environment)
  "Compile a contract or case postcondition, retaining the written forms as source data."
  (when post
    (multiple-value-bind (body result)
        (expand-postcondition-body post variables captures post-values environment)
      (if (eq post-values :primary)
          `(lambda (,result ,@variables ,@captures)
             (declare (ignorable ,result ,@variables ,@captures))
             ,body)
          (let ((returned (gensym "RETURNED")))
            `(lambda (,returned ,@variables ,@captures)
               (declare (ignorable ,@variables ,@captures))
               (let ((,result (first ,returned))
                     ,@(loop for name in post-values for index from 0
                             collect `(,name (nth ,index ,returned))))
                 (declare (ignorable ,result ,@post-values))
                 ,body)))))))

(defun expand-state-post-function (forms variables captures)
  "Return the compiled :STATE-POST predicate form, or NIL when FORMS is empty.

The predicate sees the arguments and the capture values.  It binds no implicit
RESULT, condition or raw outcome: a relation to the return value belongs in the
existing :POST.  Forms are compiled flat and evaluated in order; the first that
does not hold or that signals returns (values NIL INDEX TAG CONDITION) from the
block, so a signalling form's position survives without an extra condition type,
and no later form runs."
  (when forms
    (let ((block (gensym "STATE-POST"))
          (tag :cl-spec-state-post-form-failure))
      `(lambda (,@variables ,@captures)
         (declare (ignorable ,@variables ,@captures))
         (block ,block
           ,@(loop for form in forms
                   for index from 0
                   for value = (gensym "STATE-POST-VALUE")
                   collect
                   `(let ((,value (handler-case ,form
                                    (error (condition)
                                      (return-from ,block
                                        (values nil ,index ,tag condition))))))
                      (unless ,value
                        (return-from ,block (values nil ,index ,tag nil)))))
           (values t nil nil nil))))))

(defun capture-bindings-check (capture variables)
  "Refuse a capture form that reads the return value or a later capture binding.

Capture runs before the call, so RESULT does not exist yet.  A later capture
name is not bound yet either: each compiled binding is a lambda over the
arguments and the earlier capture values, so reading a later one would compile
into a free variable and register a claim the checker could not run.  This is a
targeted refusal, not a free-variable analysis: a symbol shadowed lexically
inside the form is still counted, exactly as the existing RESULT checks are."
  (let* ((candidate (return-value-symbol variables))
         (parameterp (and candidate (member candidate variables) t)))
    (loop for remaining on capture
          for binding = (first remaining)
          for form = (second binding)
          do (when (and candidate (symbol-occurs-p candidate form) (not parameterp))
               (function-spec-error
                (cons :capture binding)
                (format nil ":capture runs before the call, so it cannot refer to ~S"
                        candidate)))
             (dolist (later (rest remaining))
               (when (symbol-occurs-p (first later) form)
                 (function-spec-error
                  (cons :capture binding)
                  (format nil ":capture binding ~S reads ~S, which is declared later; ~
a capture form may use only earlier capture values"
                          (first binding) (first later)))))))
  capture)

(defun expand-capture-functions (capture variables)
  "Return one compiled lambda per capture binding, in declaration order.

Binding i is a lambda over the arguments plus capture names 0..i-1, so the forms
have LET* visibility without any runtime evaluation or free-variable analysis.
Each is called once per trial and its primary value is the capture."
  (loop for binding in capture
        for index from 0
        for previous = (mapcar #'first (subseq capture 0 index))
        collect `(lambda (,@variables ,@previous)
                   (declare (ignorable ,@variables ,@previous))
                   ,(second binding))))

(eval-when (:compile-toplevel :load-toplevel :execute)
  #+ecl
  (unless (and (find-package "WALKER")
               (fboundp (find-symbol "MACROEXPAND-ALL" "WALKER")))
    (require :cmp))
  #+sbcl
  (unless (eq :external (nth-value 1 (find-symbol "MACROEXPAND-ALL" "SB-WALKER")))
    (require :sb-cltl2)))

#+sbcl
(defun sbcl-macroexpand-all (form environment)
  "Expand FORM with SB-WALKER:MACROEXPAND-ALL, or SB-CLTL2's where SBCL does not export it.
Resolved by name, not read as SB-WALKER:MACROEXPAND-ALL, because older SBCL (2.1.10)
exports it only from the SB-CLTL2 contrib and the file would not even read there."
  (multiple-value-bind (walker status) (find-symbol "MACROEXPAND-ALL" "SB-WALKER")
    (funcall (if (eq status :external) walker (find-symbol "MACROEXPAND-ALL" "SB-CLTL2"))
             form environment)))

(defun expand-guard-lambda (form environment)
  "Return the predicate to compile and whether its lexical macros have been expanded."
  #-(or sbcl ccl ecl abcl clisp) (declare (ignore environment))
  #+(or sbcl ccl abcl)
  (values (#+sbcl sbcl-macroexpand-all
           #+ccl ccl:macroexpand-all
           #+abcl ext:macroexpand-all
           form environment) t)
  #+ecl
  ;; ECL's walker recognizes symbol macros introduced in the walked form.
  ;; Its ASSOC lookup for functions requires removing compiler boundary markers.
  (let* ((env (cons (car environment) (remove-if-not #'consp (cdr environment))))
         (predicate (walker:macroexpand-all form env)))
    (loop
      for bindings = (loop for name in (guard-free-variables predicate nil nil :expanded-p t)
                           append (multiple-value-bind (value expanded-p)
                                      (macroexpand-1 name environment)
                                    (when expanded-p (list (list name value)))))
      unless bindings return (values predicate t)
      do (setf predicate
               (third (walker:macroexpand-all `(symbol-macrolet ,bindings ,predicate) env)))))
  #+clisp
  ;; EXT:EXPAND-FORM sets both compiler environments to NIL. Use its underlying
  ;; walker with the variable/function environments supplied to DEFSPEC-FUNCTION.
  (let ((sys::*venv* (and environment (svref environment 0)))
        (sys::*fenv* (and environment (svref environment 1))))
    (values (second (sys::%expand-form form)) t))
  #-(or sbcl ccl ecl abcl clisp)
  (values form nil))

(defun expand-guard-check (when-form variables captures post-values environment)
  "Expand a guard in its defining environment, then check the code its predicate will use."
  (let* ((parameters (append variables captures))
         (lambda-form `(lambda ,parameters (declare (ignorable ,@parameters)) ,when-form)))
    (multiple-value-bind (predicate expanded-p) (expand-guard-lambda lambda-form environment)
      ;; Inspect the body itself: an input name might be reserved in a later owner.
      (let* ((references (guard-free-variables (car (last predicate)) environment parameters
                                               :expanded-p expanded-p))
             (name (guard-return-reference references parameters
                                           (unless (eq post-values :primary) post-values)
                                           :primary (return-value-symbol variables *package*))))
        (when name
          (function-spec-error
           (list :when when-form)
           (format nil ":when runs before the call, so it cannot refer to ~S" name)))
        (values predicate references)))))

(defun expand-function-case (case variables captures environment)
  "Return the MAKE-INSTANCE form that builds one FUNCTION-CASE.

CASE is the plist PARSE-FUNCTION-CASE returned.  The guard, the case
postcondition and the case state-post are compiled here, at macroexpansion
time, because §60 forbids runtime EVAL and a stored form cannot be run later.
CAPTURES are the contract's capture names, which the guard, the postcondition
and the state-post may all read."
  (let ((post (getf case :post))
        (post-values (getf case :post-values))
        (kind (getf case :outcome-kind))
        (returns (getf case :returns))
        (signals (getf case :signals))
        (state-post (getf case :state-post))
        (when-form (getf case :when)))
    (multiple-value-bind (predicate references)
        (expand-guard-check when-form variables captures post-values environment)
      `(make-function-case-with-guard
        ',when-form ,predicate ',references
        :name ,(getf case :name)
        :documentation ,(getf case :documentation)
        :outcome-kind ,kind
        :outcome-spec ',(or returns signals)
        :signal-spec ',(when (eq :either kind) signals)
        :postconditions ',post
        :postcondition-function ,(expand-postcondition-function
                                  post post-values variables captures environment)
        :post-value-variables ',post-values
        :state-postconditions ',state-post
        :state-postcondition-function ,(expand-state-post-function
                                        state-post variables captures)
        :condition-names ',(getf case :condition-names)
        :source-form ',(getf case :source-form)))))

(defun expand-frame-key-group (group)
  "Compile the scalar keys and explicit key lists for one observer group."
  (let ((keys (rest group)))
    (if (some #'frame-key-set-form-p keys)
        `(append ,@(mapcar (lambda (form)
                            (if (frame-key-set-form-p form)
                                `(check-frame-key-set ,(second form))
                                `(list ,form)))
                          keys))
        `(list ,@keys))))

(defun expand-function-spec-definition (whole name clauses source-location environment)
  "Return the form DEFSPEC-FUNCTION expands into.

Like DEFPROPERTY's expander this runs at macroexpansion time, because the :PRE,
:POST, case :WHEN, :CAPTURE and :STATE-POST forms have to be compiled into real
functions: §60 forbids runtime EVAL, so a contract kept only as a list could be
read but never checked."
  (multiple-value-bind (documentation args pre returns post argument-generator signals
                        post-values capture state-post cases fixture modifies condition-names)
      (parse-function-spec-clauses name clauses)
    (parse-function-spec-arguments args)
    (let* ((variables (call-declaration-variables args))
           (candidate (return-value-symbol variables))
           (parameterp (and candidate (member candidate variables) t))
           (in-pre (and candidate (symbol-occurs-p candidate pre)))
           (capture-names (mapcar #'first capture)))
      (when (and in-pre (not parameterp))
        (function-spec-error
         (cons :pre pre)
         (format nil ":pre runs before the call, so it cannot refer to ~S"
                 candidate)))
      (capture-bindings-check capture variables)
      `(register-function-spec
        (make-instance 'function-spec
                       :name ',name
                       :fixture ,fixture
                       :state-frame
                       ,(when modifies
                          `(make-state-frame
                            ',modifies ',(append variables capture-names)
                            (lambda (,@variables ,@capture-names)
                              (declare (ignorable ,@variables ,@capture-names))
                              (list ,@(mapcar #'expand-frame-key-group modifies)))))
                       :argument-specs
                       ',args
                       :argument-generator ',argument-generator
                       :signal-spec ,(when signals `(normalize-spec-form ',signals))
                       :return-spec ',returns
                       :post-value-variables ',post-values
                       :preconditions ',pre
                       :postconditions ',post
                       :capture-bindings ',capture
                       :precondition-function
                       ,(when pre
                          ;; Compiled like :POST, so the primary value is the
                          ;; conjunction and a refusal also says which form
                          ;; refused: (values NIL INDEX :CL-SPEC-PRE-FORM-FAILURE).
                          `(lambda ,variables
                             (declare (ignorable ,@variables))
                             ,(expand-postcondition-forms
                               pre 0 :cl-spec-pre-form-failure)))
                       :postcondition-function
                       ,(expand-postcondition-function post post-values variables
                                                       capture-names environment)
                       :capture-functions
                       (list ,@(expand-capture-functions capture variables))
                       :state-postconditions ',state-post
                       :state-postcondition-function
                       ,(expand-state-post-function state-post variables capture-names)
                       :condition-names ',condition-names
                       :cases (list
                               ,@(mapcar (lambda (case)
                                           (expand-function-case case variables capture-names
                                                                 environment))
                                         cases))
                       :documentation ,documentation
                       :source-form ',whole
                       :source-location ',source-location)))))

(defmacro defspec-function (&whole whole name &body clauses &environment environment)
  "Attach a contract to the existing function NAME without redefining it.

CLAUSES may start with a docstring, then any of (:ARGS (PARAMETER SPEC) ...),
(:ARGS-GENERATOR NAME), (:FIXTURE SUBCLAUSE ...), (:PRE FORM ...),
(:CAPTURE (NAME FORM) ...), (:MODIFIES (OBSERVER KEY-FORM ...) ...),
(:RETURNS SPEC), (:POST FORM ...),
(:POST-VALUES (NAME ...) FORM ...), (:SIGNALS SPEC), or (:STATE-POST FORM ...),
each at most once. :ARGS-GENERATOR names a DEFGENERATOR returning the whole proper
argument list. Its output is validated before :PRE and the target; it has no
automatic shrink strategy.  :PRE
sees the parameters. :POST sees them and RESULT, the primary returned value.
(:RETURNS (VALUES SPEC ...)) checks an exact return count, including zero.
:POST-VALUES is exclusive with :POST and requires one unique name per fixed return.
It binds the returned values and keeps RESULT as the primary value. Missing values
bind to NIL if a consumer runs the post predicate without return validation.
A FORM in :PRE, :POST, :POST-VALUES or :STATE-POST may be written as a named
condition, ((NAME) FORM) or ((NAME DOCUMENTATION) FORM), NAME a keyword unique in
its clause; the name labels the form and changes neither its evaluation nor the
failure identity.

:SIGNALS requires an error escaping the target to satisfy SPEC. Normal return
fails; :SIGNALS cannot coexist with :RETURNS or :POST. Warnings and non-error
signals keep their ordinary behavior and do not satisfy this clause.
PROGRAM-ERROR and UNDEFINED-FUNCTION (including subclasses) always remain
:CONDITION failures, even if SPEC would accept them.

Required, optional, rest and explicit keyword parameters are supported.
&OPTIONAL permits (PARAMETER SPEC [SUPPLIED-P]);
&REST takes one (PARAMETER WHOLE-LIST-SPEC) before any &KEY declarations.
Its predicate variable holds the raw remaining tail, including keyword pairs.
&KEY permits ((:KEY PARAMETER) SPEC [SUPPLIED-P]). A terminal &ALLOW-OTHER-KEYS
permits undeclared keywords. Predicates see NIL for omitted values and a boolean
supplied flag when declared. The first duplicate keyword value wins. Target
defaults are evaluated only by the target. Other lambda list keywords
and unknown clauses signal
INVALID-FUNCTION-SPEC-FORM rather than registering an unchecked claim
(specification §17, §73.1 D1).

:CAPTURE observes values before the call.  It appears at most once, at the top
level, and takes one or more exact (NAME FORM) bindings: NAME is a unique
bindable variable that collides with no argument, supplied-p variable,
:POST-VALUES name or RESULT, and each FORM runs once in declaration order and
sees the arguments and the capture values declared before it.  Only the primary
value is bound, and a captured NIL is a value rather than an absence.  A capture
variable is not a target argument: the argument schema, generator and actual
call are unchanged.  Capture observes a value, it does not copy the object, so
(:CAPTURE (BEFORE ACCOUNT)) does not preserve ACCOUNT's earlier contents; an
author who needs a pre-call representation reads a value out or copies the part
that matters.  Capture forms are contract-side code and must not modify the
inputs or anything reachable from them; cl-spec neither detects nor restores a
violation.

:STATE-POST checks state after the call.  A case-less contract may put one
top-level :STATE-POST; a case-carrying contract puts one inside each case, and
the two positions cannot be combined.  It takes one or more ordinary forms, runs
them in declaration order only after the outcome contract passed, and treats NIL
as a violation and a signalled error as a contract error.  It sees the arguments
and the capture values and binds no implicit RESULT, condition or raw outcome.
Its failure identity is (:STATE-POSTCONDITION INDEX), or
(:CASE NAME :STATE-POSTCONDITION INDEX) inside a case; a signalling form adds
its position too.  The target was called for such a failure, so it keeps the raw
outcome and counts as that case's call.

:FIXTURE declares recipe-backed state reconstruction, including setup and
cleanup. :ISOLATION :AROUND requires (:AROUND (TRIAL) FORM ...), which calls
TRIAL once with no arguments within the wrapper's dynamic extent. TRIAL runs
setup, call checks and cleanup. A state-observing contract without a fixture
cannot be shrunk, replayed from a past result or persisted as an artifact.

:CASES names the behaviour required of each admitted input, instead of one
outcome for all of them.  :CASES appears at most once and holds one or more
(:NAME [DOCSTRING] (:WHEN FORM) OUTCOME) cases; NAME is a unique keyword,
:WHEN takes exactly one form, and OUTCOME is exactly one of (:RETURNS SPEC),
(:SIGNALS SPEC) or (:EITHER (:RETURNS SPEC) (:SIGNALS SPEC)).  A :RETURNS case
may add :POST or :POST-VALUES with the rules above; a :SIGNALS case may not, in
this version.  An :EITHER admits a return and an error: a returned value must
satisfy its :RETURNS and the :POST or :POST-VALUES written inside it, and an error
its :SIGNALS.  It is for an outcome the documentation leaves open, never a way to
accept an error a check reported.  :ARGS, :ARGS-GENERATOR and the
common :PRE stay on the contract; a case cannot declare its own, nest :CASES,
or use :ELSE or a priority.

Selection is exclusive: after the common :PRE admits an input, every case's
:WHEN runs in declaration order and exactly one must be true.  :WHEN T is an
ordinary always-true form, not an implicit :ELSE, and :WHEN NIL is an ordinary
never-true one.  Zero matches, several matches, and a guard that signals are
contract-side selection errors: the target is not called, and the result is
:ERROR / :CONTRACT-ERROR with :FAILURE-PHASE :CASE-SELECTION and a structured
explanation naming the error and the cases.  A signal from a guard is such an
error even when it is a SPEC-VIOLATION; only the common :PRE treats that as a
refusal.  A selected case's own outcome judges the invocation by the established
rules, and its name joins the failure identity, so shrinking and rechecking stay
inside that case.

:CASES cannot be combined with a top-level :RETURNS, :SIGNALS, :POST,
:POST-VALUES or :STATE-POST.  CHECK-FUNCTION reports the cases that ran, and the ones no trial
reached, in FUNCTION-CHECK-RESULT-CASE-REPORT; :PASSED means no violation was
observed in the trials that ran, not that every case ran
(specification §17.2).

  (defspec-function remaining-balance
    (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
    (:cases
      (:sufficient-funds
        (:when (<= amount balance))
        (:returns (range integer 0 *))
        (:post (= result (- balance amount))))
      (:insufficient-funds
        (:when (> amount balance))
        (:signals (type insufficient-funds)))))"
  (expand-function-spec-definition whole name clauses (current-source-location) environment))

(defparameter *property-option-keywords* '(:about :kind :tags :trials :shrink)
  "Keywords that may head an option clause in a DEFPROPERTY body.")

(defun property-form-error (form reason)
  "Refuse a malformed property declaration before it can reach the registry."
  (error 'invalid-property-form :form form :reason reason))

(defun parse-property-arguments (arguments)
  "Validate the same required bindings accepted by function contracts.
Translate only declaration refusals, preserving the offending fragment and the
specific explanation for constants, lambda-list keywords, and malformed pairs."
  (handler-case (parse-required-spec-arguments arguments)
    (invalid-function-spec-form (condition)
      (property-form-error (invalid-function-spec-form-form condition)
                           (invalid-function-spec-form-reason condition)))))

(defun parse-property-body (body)
  "Split BODY into documentation, validated unique options, and predicate forms.
A lone string remains a predicate. Unknown leading keyword clauses are refused,
since silently treating a misspelled option as code loses its intended meaning.
After the first non-option form, all remaining forms are ordinary Lisp code."
  (unless (proper-list-p body)
    (property-form-error body "body must be a finite proper list"))
  (let ((documentation nil)
        (options nil)
        (forms body))
    (when (and (stringp (first forms)) (rest forms))
      (setf documentation (pop forms)))
    (loop while (and (consp (first forms)) (keywordp (first (first forms))))
          do (let* ((clause (pop forms))
                    (keyword (first clause)))
               (unless (proper-list-p clause)
                 (property-form-error clause
                                      (format nil "~S clause must be a finite proper list"
                                              keyword)))
               (unless (member keyword *property-option-keywords*)
                 (property-form-error
                  clause (format nil "~S is unknown; expected one of ~{~S~^, ~}"
                                 keyword *property-option-keywords*)))
               (when (find keyword options :key #'first)
                 (property-form-error clause (format nil "~S appears more than once" keyword)))
               (push clause options)))
    (unless forms
      (property-form-error body "at least one predicate form is required"))
    (values documentation (nreverse options) forms)))

(defun option-clause (options keyword)
  "Return the clause in OPTIONS headed by KEYWORD, or NIL."
  (find keyword options :key #'first))

(defun check-single-value-clause (clause)
  "Require one explicit value for :KIND, :TRIALS and :SHRINK clauses.
A missing value must not look like an explicit NIL, and extra values must not
be silently discarded by SECOND when constructing the registered property."
  (when (and clause (/= 2 (length clause)))
    (property-form-error clause (format nil "~S takes exactly one value" (first clause)))))

(defun trials-plist-p (value)
  "Recognize a finite plist of unique §33 profiles and nonnegative budgets.
Duplicate profiles make GETF silently ignore a budget; a negative or fractional
count cannot describe executed trials; and a profile outside +TRIAL-PROFILES+ is
a misspelling no runner would ever select, so its budget would be ignored and the
backend default run in its place. NIL remains a valid empty table."
  (and (proper-list-p value)
       (evenp (length value))
       (let ((seen nil))
         (loop for (profile count) on value by #'cddr
               always (and (trial-profile-p profile) (not (member profile seen))
                           (integerp count) (>= count 0)
                           (progn (push profile seen) t))))))

(defun property-predicate-forms (forms)
  "Keep declarations in lambda scope and check resumed work between body forms."
  (let ((checkpoint (gensym "CHECKPOINT"))
        (prefix nil)
        (documented-p nil))
    ;; Lambda documentation can occur between declarations. A final string
    ;; is the predicate's return value and must stay in the executable body.
    (loop for form = (first forms)
          while (cond ((and (consp form) (eq 'declare (car form))) t)
                      ((and (stringp form) (rest forms) (not documented-p))
                       (setf documented-p t)))
          do (push (pop forms) prefix))
    `(,@(nreverse prefix)
      (let ((,checkpoint *property-checkpoint*)
            (*property-checkpoint* nil))
        (declare (ignorable ,checkpoint))
        ,@(loop for (form . more) on forms
                collect form
                when more collect `(when ,checkpoint (funcall ,checkpoint)))))))

(defun expand-property-definition (whole name arguments body source-location)
  "Return the form DEFPROPERTY expands into.

Unlike the other expanders this runs at macroexpansion time, because the
predicate has to be compiled into a real function rather than kept as a list."
  (unless (and name (symbolp name) (not (keywordp name)))
    (property-form-error name "property must be named by a non-keyword symbol"))
  (parse-property-arguments arguments)
  (multiple-value-bind (documentation options forms) (parse-property-body body)
    (let ((shrink-clause (option-clause options :shrink))
          (kind-clause (option-clause options :kind))
          (trials-clause (option-clause options :trials)))
      (let ((about-clause (option-clause options :about)))
        (unless (every #'symbolp (rest about-clause))
          (property-form-error about-clause ":ABOUT takes symbols naming its targets")))
      (check-single-value-clause shrink-clause)
      (check-single-value-clause kind-clause)
      (check-single-value-clause trials-clause)
      (when (and trials-clause (not (trials-plist-p (second trials-clause))))
        (error 'invalid-property-form
               :form trials-clause
               :reason (format nil ":TRIALS requires unique keyword profiles among ~S and ~
                                    nonnegative integer budgets"
                               +trial-profiles+)))
      `(register-property
        (make-instance 'property
                       :name ',name
                       :arguments (list ,@(loop for (variable form) in arguments
                                                collect `(list ',variable
                                                               (normalize-spec-form ',form))))
                       :targets ',(rest (option-clause options :about))
                       :kind ',(second kind-clause)
                       :tags ',(rest (option-clause options :tags))
                       :trials ',(second trials-clause)
                       :documentation ,documentation
                       :body ',forms
                       :source-form ',whole
                       :source-location ',source-location
                       :metadata (list :shrink ,(if shrink-clause (second shrink-clause) t))
                       :function (lambda ,(mapcar #'first arguments)
                                   ;; Not every argument is necessarily read by
                                   ;; the predicate body (e.g. a property about
                                   ;; a function's return value alone), and the
                                   ;; project's CI gate is a zero warning
                                   ;; compile.
                                   (declare (ignorable ,@(mapcar #'first arguments)))
                                   ,@(property-predicate-forms forms)))))))

(defmacro defproperty (&whole whole name arguments &body body)
  "Define a property named NAME over generated ARGUMENTS.

ARGUMENTS is a list of (VARIABLE SPEC-FORM) bindings.  BODY may start with a
docstring, then option clauses (:ABOUT ...), (:KIND ...), (:TAGS ...),
(:TRIALS ...) and (:SHRINK ...), followed by the forms of the predicate.  A NIL
result or a signalled condition counts as a failure.

Bindings must be exact pairs with distinct, bindable required variables.
Each leading option appears at most once; unknown leading keyword options,
missing/extra single-option values and malformed trial tables are refused with
INVALID-PROPERTY-FORM at macroexpansion. Trial budgets are nonnegative integers
with unique keyword profiles. At least one predicate form is required.
After the first non-option form, remaining forms are ordinary Lisp code.

  (defproperty addition-preserves-order
      ((x positive-integer) (y positive-integer))
    (:about +)
    (:kind :monotonicity)
    (> (+ x y) x))"
  (expand-property-definition whole name arguments body (current-source-location)))

(defun parse-generator-body (body)
  "Split optional documentation and a leading shrink clause from generator draw forms."
  (unless (and (finite-list-p body) (finite-definition-form-p body))
    (error 'invalid-generator-form :form nil :reason :invalid-body))
  (let ((documentation (when (and (stringp (first body)) (rest body)) (pop body)))
        (shrinker nil))
    (when (and (consp (first body)) (eq (caar body) :shrink))
      (let ((clause (pop body)))
        (unless (and (finite-list-p clause) (>= (length clause) 3))
          (error 'invalid-generator-form :form clause :reason :invalid-shrink-clause))
        (let ((binding (second clause)))
          (unless (and (finite-list-p binding) (= (length binding) 1)
                       (first binding) (symbolp (first binding)) (not (constantp (first binding)))
                       (not (lambda-list-keyword-name-p (first binding))))
            (error 'invalid-generator-form :form clause :reason :invalid-shrink-clause))
          (setf shrinker `(lambda ,binding ,@(cddr clause))))))
    (dolist (form body)
      (when (and (consp form) (eq (car form) :shrink))
        (error 'invalid-generator-form :form form
               :reason (if shrinker :duplicate-shrink-clause :misplaced-shrink-clause))))
    (values documentation shrinker body)))

(defmacro defgenerator (&whole whole name lambda-list &body body)
  "Define a custom generator named NAME (specification §11).

Use this when a spec cannot express how values should be produced, for example
when generation must satisfy a global invariant:

  (defgenerator small-integer ()
    (random 100))

  (defspec small (and integer (range 0 100)) (:generator small-integer))

BODY produces one value per draw and is compiled into a function of no
arguments, so LAMBDA-LIST must be empty.  A generator that took parameters would
need a syntax for a spec to pass them and §11 defines none, and accepting one
would call the body without the bindings its author wrote.

For DEFSPEC uses, the value is not re-validated against the spec that names it.
For DEFSPEC-FUNCTION's :ARGS-GENERATOR, the whole argument list is validated
before the precondition or target runs.  A generator that
draws outside its spec makes a property report a counterexample the contract
refuses, which is a true statement about the generator rather than a silent pass;
the AND generator's residual filter is bounded by a shared candidate budget and
signals GENERATION-BUDGET-EXHAUSTED instead of retrying without limit.

An optional leading (:SHRINK (VALUE) BODY...) clause after documentation supplies
an ordered finite list of candidate values. Its one binding must be a valid variable.
A leading string in BODY is documentation when anything follows it, and the
generated value when the string is the whole body -- the rule DEFPROPERTY uses.
BODY is called for a value, so a body that returns a check-it generator produces
that object as the value rather than drawing from it."
  (unless (and name (symbolp name) (not (keywordp name)))
    (error 'invalid-generator-form
           :form whole
           :reason (format nil "the generator must be named by a symbol, but ~S was given"
                           name)))
  (unless (null lambda-list)
    (error 'invalid-generator-form
           :form whole
           :reason (format nil "LAMBDA-LIST must be empty, but ~S was given"
                           lambda-list)))
  (multiple-value-bind (documentation shrinker draw-forms) (parse-generator-body body)
    (let ((location (current-source-location)))
      `(register-generator
        (make-instance 'custom-generator
                       :name ',name
                       :function (lambda ,lambda-list ,@draw-forms)
                       :shrinker ,shrinker
                       :documentation ,documentation
                       :source-form ',whole
                       :source-location ',location)))))

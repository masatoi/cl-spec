;;;; src/registry.lisp
;;;;
;;;; Registry protocol and the default hash-table backend (specification §8).
;;;; The registry is deliberately a protocol rather than a single global table
;;;; so that tests, ASDF reloads and LLM-generated candidate definitions can
;;;; each work against an isolated registry.
;;;;
;;;; Package-qualified symbols are the canonical identifiers, so every index is
;;;; keyed with EQ.
;;;;
;;;; This file knows nothing about property or function-spec objects: callers
;;;; pass targets and tags explicitly, which keeps the dependency edge pointing
;;;; from those modules to this one and not back.

(defpackage #:cl-spec/src/registry
  (:use #:cl)
  (:import-from #:cl-spec/src/definition-validation
                #:validate-definition #:call-with-definition-rollback)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/conditions #:invalid-spec-form #:invalid-argument)
  (:import-from #:cl-spec/src/ir #:spec)
  (:import-from #:cl-spec/src/normalize #:cl-type-name-p)
  (:export #:check-spec-name
           #:registry-object-p
           #:registry-refusal-method-p
           #:check-registry
           #:registry-find-spec
           #:registry-register-spec
           #:registry-list-specs
           #:registry-find-function-spec
           #:registry-register-function-spec
           #:registry-list-function-specs
           #:registry-find-state-observer
           #:registry-register-state-observer
           #:registry-find-generator
           #:registry-register-generator
           #:registry-list-generators
           #:registry-find-property
           #:registry-register-property
           #:registry-list-properties
           #:registry-properties-for
           #:registry-properties-with-tag
           #:registry-clear
           #:registry-law-records
           #:registry-law-records-supported-p
           #:registry-revision
           #:registry-observation
           #:registry-store-law-record
           #:sorted-symbols
           #:hash-table-registry
           #:make-hash-table-registry
           #:*registry*
           #:find-spec
           #:list-specs
           #:register-spec
           #:find-function-spec
           #:list-function-specs
           #:find-generator
           #:list-generators
           #:find-property
           #:list-properties
           #:properties-for
           #:properties-with-tag
           #:clear-registry))

(in-package #:cl-spec/src/registry)

(defgeneric registry-find-spec (registry name)
  (:documentation "Return the spec registered in REGISTRY under NAME.
Returns two values: the spec (NIL when absent) and a found-p boolean."))

(defgeneric registry-register-spec (registry name spec)
  (:documentation "Register SPEC in REGISTRY under NAME, replacing any previous
definition.  Returns SPEC."))

(defun check-spec-name (name)
  "Refuse NAME unless a spec registered under it can be referred to by name.

The rule DEFPROPERTY, DEFSPEC-FUNCTION and DEFGENERATOR apply -- a symbol other
than NIL or a keyword (specification §4.1) -- plus one more: a Common Lisp type
name such as T or STRING is refused, because the DSL always reads that symbol as
the type and never as a reference, so the registered spec could be reached only
through a call that passes its name, and would then shadow the type there.  The
registry protocol applies it to every write, so DEFSPEC, REGISTER-SPEC and any
other registry implementation agree (issue #78)."
  (unless (and name (symbolp name) (not (keywordp name)))
    (error 'invalid-spec-form
           :form name
           :reason "a spec must be named by a symbol other than NIL or a keyword"))
  (when (cl-type-name-p name)
    (error 'invalid-spec-form
           :form name
           :reason (format nil "~S names a Common Lisp type, which the spec DSL always ~
                                reads as that type rather than as a reference to a ~
                                registered spec"
                           name))))

(defmethod registry-register-spec :around (registry name spec)
  "Refuse a name the spec DSL cannot refer to, then validate before storing."
  (check-spec-name name)
  (call-with-definition-rollback
   spec (lambda () (validate-definition spec) (call-next-method))))

(defun check-definition-name (name operator)
  "Refuse NAME for OPERATOR unless it is a symbol other than NIL or a keyword.

This is the rule DEFSPEC-FUNCTION, DEFPROPERTY and DEFGENERATOR apply to the name
they register (specification §4.1); the registry protocol applies it to every
write, so a programmatic write cannot store what the DSL would refuse.  The
protocol otherwise stores whatever value it is given, and a reader refuses a
stored value of the wrong kind."
  (unless (and name (symbolp name) (not (keywordp name)))
    (error 'invalid-argument
           :operator operator :argument :name :datum name
           :expected-type '(and symbol (not null) (not keyword))
           :reason "a definition is named by a symbol other than NIL or a keyword")))

(defgeneric registry-list-specs (registry)
  (:documentation "Return the names of every spec in REGISTRY, sorted."))

(defgeneric registry-find-function-spec (registry name)
  (:documentation "Return the function spec registered in REGISTRY under NAME.
Returns two values: the function spec (NIL when absent) and a found-p boolean."))

(defgeneric registry-register-function-spec (registry name function-spec)
  (:documentation "Register FUNCTION-SPEC in REGISTRY under NAME, replacing any
previous definition.  Returns FUNCTION-SPEC."))

(defmethod registry-register-function-spec :around (registry name function-spec)
  "Validate before changing registry storage or reverse indexes."
  (check-definition-name name 'registry-register-function-spec)
  (call-with-definition-rollback
   function-spec (lambda () (validate-definition function-spec) (call-next-method))))

(defgeneric registry-list-function-specs (registry)
  (:documentation "Return the names of every function spec in REGISTRY, sorted."))

(defgeneric registry-find-generator (registry name)
  (:documentation "Return the custom generator registered in REGISTRY under NAME.
Returns two values: the generator (NIL when absent) and a found-p boolean."))

(defgeneric registry-register-generator (registry name generator)
  (:documentation "Register GENERATOR in REGISTRY under NAME, replacing any
previous definition.  Returns GENERATOR."))

(defmethod registry-register-generator :around (registry name generator)
  "Validate before changing registry storage or reverse indexes."
  (check-definition-name name 'registry-register-generator)
  (call-with-definition-rollback
   generator (lambda () (validate-definition generator) (call-next-method))))

(defgeneric registry-list-generators (registry)
  (:documentation "Return the names of every custom generator in REGISTRY, sorted."))

(defgeneric registry-find-state-observer (registry name)
  (:documentation "Return the state observer registered under NAME, or NIL when absent.")
  (:method (registry name) (declare (ignore registry name)) nil))

(defgeneric registry-register-state-observer (registry name observer)
  (:documentation "Register OBSERVER under NAME in REGISTRY and return OBSERVER."))

(defgeneric registry-find-property (registry name)
  (:documentation "Return the property registered in REGISTRY under NAME.
Returns two values: the property (NIL when absent) and a found-p boolean."))

(defgeneric registry-register-property (registry name property &key targets tags)
  (:documentation "Register PROPERTY in REGISTRY under NAME.

TARGETS is a list of symbols the property is about; TAGS is a list of tag
designators.  Reverse lookup uses their keys at the time of registration,
including when the caller later reuses either list.  Re-registering a name
replaces the previous definition and drops its stale index entries.
Returns PROPERTY."))

(defun registry-index-keys-p (keys)
  "Recognize a finite list of symbol keys for explicit registry indexes."
  (and (finite-list-p keys) (every #'symbolp keys)))

(defmethod registry-register-property :around (registry name property &key targets tags)
  "Validate before changing registry storage or reverse indexes."
  (check-definition-name name 'registry-register-property)
  (loop for keys in (list targets tags)
        for argument in '(:targets :tags)
        ;; Low-level callers supply these independently of the object's own slots.
        unless (registry-index-keys-p keys)
          do (error 'invalid-argument
                    :operator 'registry-register-property :argument argument
                    :datum keys :expected-type '(satisfies registry-index-keys-p)))
  (call-with-definition-rollback
   property (lambda () (validate-definition property) (call-next-method))))

(defgeneric registry-list-properties (registry)
  (:documentation "Return the names of every property in REGISTRY, sorted."))

(defgeneric registry-properties-for (registry target)
  (:documentation "Return the names of properties registered against TARGET,
sorted."))

(defgeneric registry-properties-with-tag (registry tag)
  (:documentation "Return the names of properties carrying TAG, sorted."))

(defgeneric registry-law-records (registry)
  (:documentation "Return a snapshot list of the registry's read-only law records."))

(defgeneric registry-store-law-record (registry kind name record)
  (:documentation "Store a validated law record under KIND and NAME."))

(defmethod registry-store-law-record ((registry t) kind name record)
  (declare (ignore kind name record))
  (refuse-registry registry 'registry-store-law-record))

(defgeneric registry-clear (registry)
  (:documentation "Remove every entry from REGISTRY and return REGISTRY."))

(defun refuse-registry (registry operator)
  "Signal INVALID-ARGUMENT: REGISTRY, passed to OPERATOR, implements no registry protocol."
  (error 'invalid-argument
         :datum registry :expected-type '(satisfies registry-object-p)
         :operator operator :argument :registry
         :reason "no registry protocol method applies to it"))

(defvar *registry-refusal-methods* (make-hash-table :test #'eq)
  "The REGISTRY-* methods on T, which refuse a non-registry rather than implement.")

(defun registry-refusal-method-p (method)
  "Return true when METHOD is one of the REGISTRY-* methods on T that only refuse.

A check of which protocol functions an object implements, such as the self-spec
bundle's REGISTRY-IMPLEMENTATION-P, must not count these: they apply to every
object."
  (values (gethash method *registry-refusal-methods*)))

(macrolet ((refuse-otherwise (operator &rest parameters)
             "Define OPERATOR's method on T, reached only by a non-registry."
             `(setf (gethash (defmethod ,operator ((registry t) ,@parameters)
                               (declare (ignore ,@(remove-if
                                                   (lambda (parameter)
                                                     (member parameter lambda-list-keywords))
                                                   parameters)))
                               (refuse-registry registry ',operator))
                             *registry-refusal-methods*)
                    t)))
  ;; Every public entry point that takes :REGISTRY reaches one of these, so a value
  ;; that is not a registry is refused as an INVALID-ARGUMENT naming :REGISTRY
  ;; rather than failing with NO-APPLICABLE-METHOD (issue #79).
  (refuse-otherwise registry-find-spec name)
  (refuse-otherwise registry-register-spec name spec)
  (refuse-otherwise registry-list-specs)
  (refuse-otherwise registry-find-function-spec name)
  (refuse-otherwise registry-register-function-spec name function-spec)
  (refuse-otherwise registry-list-function-specs)
  (refuse-otherwise registry-find-generator name)
  (refuse-otherwise registry-register-generator name generator)
  (refuse-otherwise registry-list-generators)
  (refuse-otherwise registry-find-property name)
  (refuse-otherwise registry-register-property name property &key targets tags)
  (refuse-otherwise registry-list-properties)
  (refuse-otherwise registry-properties-for target)
  (refuse-otherwise registry-properties-with-tag tag)
  (refuse-otherwise registry-clear))

(setf (gethash (defmethod registry-law-records ((registry t))
                 (refuse-registry registry 'registry-law-records))
               *registry-refusal-methods*)
      t)

(defun registry-operation-supported-p (operation &rest arguments)
  (some (lambda (method)
          (and (null (method-qualifiers method))
               (not (registry-refusal-method-p method))))
        (compute-applicable-methods operation arguments)))

(defun registry-object-p (object)
  "Return true when OBJECT has a primary REGISTRY-FIND-SPEC method of its own.

A registry is any object the REGISTRY-* generic functions have methods for; the
methods on T only refuse.  Lookup is the one operation every registry needs, so
it decides.  The self-spec bundle's REGISTRY-IMPLEMENTATION-P is the full check
of every protocol function."
  (registry-operation-supported-p #'registry-find-spec object nil))

(defun registry-law-records-supported-p (registry)
  "Return whether REGISTRY implements law-record enumeration, without calling it."
  (registry-operation-supported-p #'registry-law-records registry))

(defstruct (property-entry (:constructor make-property-entry (property targets tags)))
  "A property together with the index keys it was registered under, so that
re-registration can retract the previous keys."
  (property nil)
  (targets nil :type list)
  (tags nil :type list))

(defun make-registry-table ()
  "Return a hash table for one registry index, keyed with EQ.

:SYNCHRONIZED is an implementation extension.  Asking for it unconditionally meant
a class :INITFORM could not be built where it is refused, so CL-SPEC would not load
at all -- measured on CLISP, which signals SIMPLE-KEYWORD-ERROR.  The guard is a
reader conditional rather than a run-time fallback because the extension is visible
to a compiler that rejects it: CCL warns about the literal keyword even though
HANDLER-CASE would catch the run-time error, and that warning fails a build with
warnings-as-errors.  Only SBCL asks for the guarantee, which is the same boundary
WITH-REGISTRY-LOCK draws -- the lock is what makes it useful for a compound update,
and a synchronized table without it only covers single operations."
  #+sbcl (make-hash-table :test #'eq :synchronized t)
  #-sbcl (make-hash-table :test #'eq))

(defclass hash-table-registry ()
  ((revision :initform 0 :accessor hash-table-registry-revision
              :documentation "Successful writes to this registry, including clears.")
   (law-records :initform (make-hash-table :test #'equal)
                :reader law-record-table
                :documentation "(KIND . NAME) -> law, law set or requirement record.")
   (specs :initform (make-registry-table)
          :reader registry-specs
          :documentation "Symbol -> spec.")
   (function-specs :initform (make-registry-table)
                   :reader registry-function-specs
                   :documentation "Symbol -> function spec.")
   (state-observers :initform (make-registry-table)
                    :reader registry-state-observers
                    :documentation "Symbol -> state observer.")
   (generators :initform (make-registry-table)
               :reader registry-generators
               :documentation "Symbol -> CUSTOM-GENERATOR (specification §11).")
   (properties :initform (make-registry-table)
               :reader registry-properties
               :documentation "Symbol -> PROPERTY-ENTRY.")
   (properties-by-target :initform (make-registry-table)
                         :reader registry-properties-by-target
                         :documentation "Target symbol -> list of property names.")
   (properties-by-tag :initform (make-registry-table)
                      :reader registry-properties-by-tag
                      :documentation "Tag -> list of property names."))
  (:documentation "In-image registry backed by hash tables.  The default backend."))

(defmacro with-registry-lock ((registry) &body body)
  "Run BODY with REGISTRY's property table locked, so that a compound update
lands as one and no reader can see it half applied.

Each table is :SYNCHRONIZED where the implementation provides it (see
MAKE-REGISTRY-TABLE), which makes a single GETHASH, SETF GETHASH or
REMHASH atomic -- and nothing more.  The reverse indexes are maintained with
read-modify-write: INDEX-PROPERTY pushes onto a list it has just read, and
REGISTRY-REGISTER-PROPERTY's find, unindex, set, index sequence straddles four
tables.  Under contention a push is simply lost, and the loss is invisible in the
names table: §73.4 #8 measured 8 threads registering 3000 properties leaving
PROPERTIES-FOR answering with 1146 of them, with nothing on any listing to say the
index had holes.  The regression test registers 4000 and lost 2789 of them before
this lock existed.

Every writer and every reader of the reverse indexes takes this same lock -- the
one belonging to the table that holds the definitions -- so the acquisition
order is the same on both sides and it cannot deadlock.  BODY may use the hash
tables normally; the lock is recursive.

On an implementation without SB-EXT:WITH-LOCKED-HASH-TABLE the body runs
unlocked, which is the behaviour this registry has always had there: correct
when a registry is written from one thread, which is the host model §40
describes."
  #+sbcl `(sb-ext:with-locked-hash-table ((registry-properties ,registry))
            ,@body)
  #-sbcl `(locally (declare (ignore ,registry)) ,@body))

(defun make-hash-table-registry ()
  "Return a fresh empty HASH-TABLE-REGISTRY."
  (make-instance 'hash-table-registry))

(defvar *registry* (make-hash-table-registry)
  "Registry the front-end functions in this package operate on by default.
Rebind it to isolate specs and properties, for example in tests.

Dynamic bindings are thread-local. A host that runs checks off the calling
thread (§48) can bind *REGISTRY* there with PROGV. To pass a registry explicitly,
follow the entry point's signature. FIND-SPEC and LIST-SPECS take an optional
positional registry. VALIDP and CHECK-FUNCTION take :REGISTRY. User callbacks
that use the dynamic default need the binding on the executing thread.")

(defun check-registry (registry operator)
  "Return the effective public registry, or signal INVALID-ARGUMENT for OPERATOR.
A NIL designator selects the current dynamic value of *REGISTRY* (§21)."
  (let ((effective (or registry *registry*)))
    (if (or (typep effective 'hash-table-registry) (registry-object-p effective))
        effective
        (refuse-registry effective operator))))

(defun sorted-symbols (symbols)
  "Return a fresh list sorted by symbol name, then by home package name."
  (flet ((package-key (symbol)
           (let ((package (symbol-package symbol)))
             (if package (package-name package) ""))))
    (stable-sort (copy-list symbols)
                 (lambda (left right)
                   (let ((left-name (symbol-name left)) (right-name (symbol-name right)))
                     (if (string= left-name right-name)
                         (string< (package-key left) (package-key right))
                         (string< left-name right-name)))))))

(defun hash-table-keys-sorted (table)
  "Return the keys of TABLE as a sorted list of symbols."
  (let ((keys '()))
    (maphash (lambda (key value)
               (declare (ignore value))
               (push key keys))
             table)
    (sorted-symbols keys)))

(defmethod registry-find-spec ((registry hash-table-registry) name)
  (gethash name (registry-specs registry)))

(defmethod registry-register-spec ((registry hash-table-registry) name spec)
  (with-registry-lock (registry)
    (setf (gethash name (registry-specs registry)) spec)
    (incf (hash-table-registry-revision registry))
    spec))

(defmethod registry-list-specs ((registry hash-table-registry))
  (hash-table-keys-sorted (registry-specs registry)))

(defmethod registry-find-function-spec ((registry hash-table-registry) name)
  (gethash name (registry-function-specs registry)))

(defmethod registry-register-function-spec ((registry hash-table-registry)
                                            name function-spec)
  (with-registry-lock (registry)
    (setf (gethash name (registry-function-specs registry)) function-spec)
    (incf (hash-table-registry-revision registry))
    function-spec))

(defmethod registry-list-function-specs ((registry hash-table-registry))
  (hash-table-keys-sorted (registry-function-specs registry)))

(defmethod registry-find-state-observer ((registry hash-table-registry) name)
  (gethash name (registry-state-observers registry)))

(defmethod registry-register-state-observer ((registry hash-table-registry) name observer)
  (validate-definition observer)
  (with-registry-lock (registry)
    (setf (gethash name (registry-state-observers registry)) observer)
    (incf (hash-table-registry-revision registry))
    observer))

(defmethod registry-find-generator ((registry hash-table-registry) name)
  (gethash name (registry-generators registry)))

(defmethod registry-register-generator ((registry hash-table-registry)
                                        name generator)
  (with-registry-lock (registry)
    (setf (gethash name (registry-generators registry)) generator)
    (incf (hash-table-registry-revision registry))
    generator))

(defmethod registry-list-generators ((registry hash-table-registry))
  (hash-table-keys-sorted (registry-generators registry)))

(defmethod registry-find-property ((registry hash-table-registry) name)
  (let ((entry (gethash name (registry-properties registry))))
    (if entry
        (values (property-entry-property entry) t)
        (values nil nil))))

(defun index-property (registry name targets tags)
  "Add NAME to REGISTRY's reverse indexes for TARGETS and TAGS."
  (dolist (target targets)
    (pushnew name (gethash target (registry-properties-by-target registry))))
  (dolist (tag tags)
    (pushnew name (gethash tag (registry-properties-by-tag registry)))))

(defun unindex-property (registry name targets tags)
  "Remove NAME from REGISTRY's reverse indexes for TARGETS and TAGS.
Index keys that end up empty are dropped so that lookups return NIL."
  (dolist (target targets)
    (let ((remaining (remove name (gethash target
                                           (registry-properties-by-target registry)))))
      (if remaining
          (setf (gethash target (registry-properties-by-target registry)) remaining)
          (remhash target (registry-properties-by-target registry)))))
  (dolist (tag tags)
    (let ((remaining (remove name (gethash tag
                                           (registry-properties-by-tag registry)))))
      (if remaining
          (setf (gethash tag (registry-properties-by-tag registry)) remaining)
          (remhash tag (registry-properties-by-tag registry))))))

(defmethod registry-register-property ((registry hash-table-registry) name property
                                       &key targets tags)
  (let ((targets (copy-list targets)) (tags (copy-list tags)))
    (with-registry-lock (registry)
      (let ((previous (gethash name (registry-properties registry))))
        (when previous
          (unindex-property registry name
                            (property-entry-targets previous)
                            (property-entry-tags previous))))
      (setf (gethash name (registry-properties registry))
            (make-property-entry property targets tags))
      (index-property registry name targets tags)
      (incf (hash-table-registry-revision registry))
      property)))

(defmethod registry-list-properties ((registry hash-table-registry))
  (with-registry-lock (registry)
    (hash-table-keys-sorted (registry-properties registry))))

(defmethod registry-properties-for ((registry hash-table-registry) target)
  (with-registry-lock (registry)
    (sorted-symbols (gethash target (registry-properties-by-target registry)))))

(defmethod registry-properties-with-tag ((registry hash-table-registry) tag)
  (with-registry-lock (registry)
    (sorted-symbols (gethash tag (registry-properties-by-tag registry)))))

(defgeneric registry-revision (registry)
  (:documentation "Return a monotone write counter for REGISTRY, or NIL if unavailable."))

(defmethod registry-revision ((registry t))
  (declare (ignore registry))
  nil)

(defmethod registry-revision ((registry hash-table-registry))
  (with-registry-lock (registry)
    (hash-table-registry-revision registry)))

(defun registry-observation (registry previous)
  "Classify observed registry writes since the PREVIOUS revision snapshot."
  (let ((current (registry-revision registry)))
    (cond ((or (null previous) (null current)) :unavailable)
          ((= previous current) :stable)
          (t :changed))))

(defmethod registry-law-records ((registry hash-table-registry))
  (with-registry-lock (registry)
    (loop for record being the hash-values of (law-record-table registry) collect record)))

(defmethod registry-store-law-record ((registry hash-table-registry) kind name record)
  (with-registry-lock (registry)
    (setf (gethash (cons kind name) (law-record-table registry)) record)
    (incf (hash-table-registry-revision registry))
    record))

(defmethod registry-clear ((registry hash-table-registry))
  (with-registry-lock (registry)
    (clrhash (law-record-table registry))
    (clrhash (registry-specs registry))
    (clrhash (registry-function-specs registry))
    (clrhash (registry-generators registry))
    (clrhash (registry-state-observers registry))
    (clrhash (registry-properties registry))
    (clrhash (registry-properties-by-target registry))
    (clrhash (registry-properties-by-tag registry))
    (incf (hash-table-registry-revision registry))
    registry))

(defun find-spec (name &optional (registry *registry*))
  "Return the spec registered under NAME in REGISTRY, and a found-p second value."
  (registry-find-spec (or registry *registry*) name))

(defun list-specs (&optional (registry *registry*))
  "Return the names of every spec in REGISTRY, sorted."
  (registry-list-specs (or registry *registry*)))

(defun register-spec (name spec &optional (registry *registry*))
  "Register SPEC under NAME in REGISTRY and return SPEC.

SPEC must be a spec object, such as NORMALIZE-SPEC-FORM returns; a DSL form or
any other value is refused with INVALID-SPEC-FORM before the registry changes.
The registry protocol underneath stores whatever it is handed, so this is the
public entry point that keeps a non-spec out of the registry."
  (unless (typep spec 'spec)
    (error 'invalid-spec-form
           :form spec
           :reason (format nil "only a spec object can be registered as ~S; ~
                                normalize a DSL form with NORMALIZE-SPEC-FORM first"
                           name)))
  (registry-register-spec (or registry *registry*) name spec))

(defun find-function-spec (name &optional (registry *registry*))
  "Return the function spec registered under NAME in REGISTRY, and found-p."
  (registry-find-function-spec (or registry *registry*) name))

(defun list-function-specs (&optional (registry *registry*))
  "Return the names of every function spec in REGISTRY, sorted."
  (registry-list-function-specs (or registry *registry*)))

(defun find-generator (name &optional (registry *registry*))
  "Return the custom generator registered under NAME, and a found-p second value."
  (registry-find-generator (or registry *registry*) name))

(defun list-generators (&optional (registry *registry*))
  "Return the names of every custom generator in REGISTRY, sorted."
  (registry-list-generators (or registry *registry*)))

(defun find-property (name &optional (registry *registry*))
  "Return the property registered under NAME in REGISTRY, and found-p."
  (registry-find-property (or registry *registry*) name))

(defun list-properties (&optional (registry *registry*))
  "Return the names of every property in REGISTRY, sorted."
  (registry-list-properties (or registry *registry*)))

(defun properties-for (target &optional (registry *registry*))
  "Return the names of properties registered against TARGET in REGISTRY, sorted."
  (registry-properties-for (or registry *registry*) target))

(defun properties-with-tag (tag &optional (registry *registry*))
  "Return the names of properties carrying TAG in REGISTRY, sorted."
  (registry-properties-with-tag (or registry *registry*) tag))

(defun clear-registry (&optional (registry *registry*))
  "Remove every entry from REGISTRY and return REGISTRY."
  (registry-clear (or registry *registry*)))

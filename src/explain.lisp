;;;; src/explain.lisp
;;;;
;;;; Structured explanation (specification §22).  The structured plist is the
;;;; primary representation; the human readable rendering, the condition report
;;;; and any JSON/MCP projection are all derived from it.

(defpackage #:cl-spec/src/explain
  (:use #:cl)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/utils/numbers #:not-a-number-p)
  (:import-from #:cl-spec/src/utils/printing
                #:with-bounded-printing #:abbreviate-for-print #:condition-report-text)
  (:import-from #:cl-spec/src/conditions
                #:invalid-spec-form #:validation-depth-exceeded)
  (:import-from #:cl-spec/src/ir
                #:spec
                #:spec-kind
                #:spec-source-form
                #:type-spec
                #:type-spec-type-specifier
                #:predicate-spec
                #:predicate-spec-predicate
                #:member-spec
                #:member-spec-values
                #:range-spec
                #:range-constraints
                #:instance-of-spec
                #:instance-of-spec-class-name
                #:collection-spec-min-length
                #:collection-spec-max-length
                #:collection-spec-unique-p
                #:collection-constraint-plist
                #:reference-spec
                #:reference-spec-target
                #:and-spec
                #:and-spec-children
                #:or-spec
                #:or-spec-children
                #:not-spec
                #:not-spec-inner-spec
                #:nullable-spec
                #:nullable-spec-inner-spec
                #:collection-spec-element-spec
                #:list-of-spec
                #:vector-of-spec
                #:tuple-spec
                #:tuple-spec-element-specs)
  (:import-from #:cl-spec/src/field-spec
                #:plist-spec #:keyed-field-spec #:alist-spec #:hash-table-spec
                #:object-spec #:object-spec-class-name #:reader-function
                #:field-spec-fields #:field-spec-closed-p
                #:field-key #:field-value-spec #:field-required-p #:field-key-test
                #:key-test-name
                #:plist-structure-error
                #:alist-structure-error #:hash-table-structure-error)
  (:import-from #:cl-spec/src/map-spec
                #:map-of-spec #:hash-table-of-spec #:alist-of-spec
                #:map-spec-key-spec #:map-spec-value-spec #:map-spec-key-test
                #:map-spec-min-count #:map-spec-max-count #:map-count-constraint-plist)
  (:import-from #:cl-spec/src/tagged-union
                #:tagged-union-spec #:tagged-union-tag-reader #:tagged-union-branches
                #:branch-name #:branch-spec #:read-tag-value)
  (:import-from #:cl-spec/src/registry
                #:*registry* #:check-registry)
  (:import-from #:cl-spec/src/resolve
                #:resolve-spec
                #:context-registry
                #:spec-display-name)
  (:export #:compile-explainer
           #:*reference-depth-limit*
           #:explain-data
           #:explain
           #:compile-node
           #:expected-descriptor
           #:error-datum
           #:proper-list-p))

(in-package #:cl-spec/src/explain)

(declaim (ftype (function (spec &key (:context t) (:validity-only t)) function) compile-explainer))

(defvar *validity-only* nil
  "True while the check in progress needs only whether the value is admitted.

Such a check still returns error datums, so every node behaves the same way,
but their :PATH is left innermost first and is not meant to be read.  VALIDP,
COMPILE-VALIDATOR and the first pass of a disjunction run this way.")

(defun error-datum (kind path value &rest extra)
  "Build one structured error plist.

PATH is accumulated innermost first and reversed here, so callers always see it
running from the root value down to the failing part.  Within a check that only
asks whether the value is admitted (*VALIDITY-ONLY*), nobody reads the path, and
reversing it would cost its whole length for every refusal an admitted value
meets on the way -- quadratic in the depth of a recursive value -- so it is kept
as it was built."
  (list* :kind kind :path (if *validity-only* path (reverse path)) :actual value extra))

(defparameter +field-structure-error-kinds+
  '(:not-a-plist :not-an-alist :not-a-hash-table :bad-association
    :duplicate-key :missing-key :unknown-key :wrong-key-test :unbound-slot
    :no-branch)
  "EXPLAIN-DATA kinds a composite node's own structure check produces.

These stay visible inside a conjunction instead of collapsing into one
checklist line, because each names a different malformed position.")

(defgeneric expected-descriptor (spec)
  (:documentation "Return a small plist saying what SPEC admits.

This is the shape EXPLAIN renders as a checklist line and the shape an agent
reads to learn what a value should have been. Composite built-in nodes include
their child descriptors. Extensions with additional constraints should specialize
this generic; the default only identifies the node kind."))

(defmethod expected-descriptor ((spec spec))
  (list :kind (spec-kind spec)))

(defmethod expected-descriptor ((spec type-spec))
  (list :type (type-spec-type-specifier spec)))

(defmethod expected-descriptor ((spec predicate-spec))
  (list :satisfies (predicate-spec-predicate spec)))

(defmethod expected-descriptor ((spec member-spec))
  (list* :member (member-spec-values spec)))

(defmethod expected-descriptor ((spec range-spec))
  (multiple-value-bind (minimum maximum) (range-constraints spec)
    (list :range :min minimum :max maximum)))

(defmethod expected-descriptor ((spec instance-of-spec))
  (list :instance-of (instance-of-spec-class-name spec)))

(defmethod expected-descriptor ((spec reference-spec))
  (list :spec (reference-spec-target spec)))

(defmethod expected-descriptor ((spec list-of-spec))
  (list* :list-of (expected-descriptor (collection-spec-element-spec spec))
         (collection-constraint-plist spec)))

(defmethod expected-descriptor ((spec vector-of-spec))
  (list* :vector-of (expected-descriptor (collection-spec-element-spec spec))
         (collection-constraint-plist spec)))

(defmethod expected-descriptor ((spec tuple-spec))
  (list* :tuple (mapcar #'expected-descriptor (tuple-spec-element-specs spec))))

(defmethod expected-descriptor ((spec and-spec))
  (list* :and (mapcar #'expected-descriptor (and-spec-children spec))))

(defmethod expected-descriptor ((spec or-spec))
  (list* :or (mapcar #'expected-descriptor (or-spec-children spec))))

(defmethod expected-descriptor ((spec nullable-spec))
  (list :nullable (expected-descriptor (nullable-spec-inner-spec spec))))

(defmethod expected-descriptor ((spec not-spec))
  (list :not (expected-descriptor (not-spec-inner-spec spec))))

(defun field-expectation-descriptors (spec)
  "Return the expected descriptor of each declared field of SPEC, in declaration order."
  (loop for field in (field-spec-fields spec)
        collect (list :key (field-key field)
                      :required (field-required-p field)
                      :expected (expected-descriptor (field-value-spec field)))))

(defmethod expected-descriptor ((spec plist-spec))
  (list :kind :plist :closed (field-spec-closed-p spec)
        :fields (field-expectation-descriptors spec)))

(defmethod expected-descriptor ((spec keyed-field-spec))
  (list :kind (spec-kind spec) :test (field-key-test spec)
        :closed (field-spec-closed-p spec)
        :fields (field-expectation-descriptors spec)))

(defmethod expected-descriptor ((spec object-spec))
  (list :kind :object :class (object-spec-class-name spec)
        :fields (field-expectation-descriptors spec)))

(defmethod expected-descriptor ((spec tagged-union-spec))
  (list :kind :tagged-union
        :tag-reader (tagged-union-tag-reader spec)
        :branches (loop for branch in (tagged-union-branches spec)
                        collect (list :name (branch-name branch)
                                      :expected (expected-descriptor (branch-spec branch))))))

(defmethod expected-descriptor ((spec map-of-spec))
  (list* :kind (spec-kind spec) :test (map-spec-key-test spec)
         :key (expected-descriptor (map-spec-key-spec spec))
         :value (expected-descriptor (map-spec-value-spec spec))
         (map-count-constraint-plist spec)))

(defgeneric compile-node (spec context)
  (:documentation "Compile SPEC into a function of (VALUE PATH).

The compiled function returns a list of structured error plists, empty when
VALUE satisfies SPEC.  PATH is the accumulated position, innermost first."))

(defmethod compile-node ((spec spec) context)
  (declare (ignore context))
  (error 'invalid-spec-form
         :form (spec-source-form spec)
         :reason (format nil "~S has no explainer in this version" (spec-kind spec))))

(defmethod compile-node ((spec type-spec) context)
  (declare (ignore context))
  (let ((type-specifier (type-spec-type-specifier spec))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (unless (typep value type-specifier)
        (list (error-datum :type-failed path value :expected expected))))))

(defmethod compile-node ((spec predicate-spec) context)
  (declare (ignore context))
  (let ((predicate (predicate-spec-predicate spec))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (handler-case
          (unless (funcall predicate value)
            (list (error-datum :predicate-failed path value
                               :predicate predicate :expected expected)))
        ((and error
              (not (or undefined-function program-error validation-depth-exceeded)))
         (condition)
          ;; A predicate applied to the wrong kind of value is a fact about the
          ;; value, not a bug in the caller: VALIDP must answer NIL rather than
          ;; unwind. UNDEFINED-FUNCTION (a typo'd predicate name) and
          ;; PROGRAM-ERROR (a predicate called with the wrong number of
          ;; arguments) are authoring bugs instead, and are left to propagate
          ;; so the reader is pointed at the broken spec rather than told the
          ;; value is bad.  VALIDATION-DEPTH-EXCEEDED from a check the predicate
          ;; started made no claim about anything, so it is not a refusal either.
          (list (error-datum :predicate-errored path value
                             :predicate predicate :expected expected
                             :condition-type (type-of condition)
                             :condition-report (condition-report-text condition))))))))

(defmethod compile-node ((spec member-spec) context)
  (declare (ignore context))
  (let ((values (member-spec-values spec))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (unless (member value values :test #'eql)
        (list (error-datum :not-member path value :expected expected))))))

(defmethod compile-node ((spec range-spec) context)
  (declare (ignore context))
  (multiple-value-bind (minimum maximum declared-type base-type) (range-constraints spec)
    (declare (ignore declared-type))
    (let ((expected (expected-descriptor spec)))
      (lambda (value path)
        (cond
          ((not (typep value base-type))
           (list (error-datum :type-failed path value
                              :expected expected :expected-base-type base-type)))
          ;; Testing (< VALUE MINIMUM) alone admits NaN, because the comparison
          ;; is false, or signals under the default traps; NaN lies inside no
          ;; interval, so it is refused before either bound is compared.
          ((not-a-number-p value)
           (list (error-datum :out-of-range path value
                              :expected expected :violated-bound :not-a-number)))
          ((and (not (eq minimum :unbounded)) (< value minimum))
           (list (error-datum :out-of-range path value
                              :expected expected :violated-bound :minimum)))
          ((and (not (eq maximum :unbounded)) (> value maximum))
           (list (error-datum :out-of-range path value
                              :expected expected :violated-bound :maximum))))))))

(defmethod compile-node ((spec instance-of-spec) context)
  (declare (ignore context))
  (let ((class-name (instance-of-spec-class-name spec))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (let ((class (find-class class-name nil)))
        (unless (and class (typep value class))
          (list (error-datum :not-an-instance path value :expected expected)))))))

(defun proper-list-p (value)
  "Use the shared cycle-safe proper-list check."
  (finite-list-p value))

(defmethod compile-node ((spec and-spec) context)
  (let* ((children (and-spec-children spec))
         (compiled (mapcar (lambda (child) (compile-node child context)) children))
         (descriptors (mapcar #'expected-descriptor children)))
    (lambda (value path)
      ;; Short-circuiting is both the safe reading and the one section 22's
      ;; example shows: a later conjunct may only be meaningful once the
      ;; earlier ones hold, as (satisfies plusp) is only meaningful for a number.
      (loop for child-function in compiled
            for index from 0
            for child-errors = (funcall child-function value path)
            when child-errors
              return (list (error-datum
                            :conjunct-failed path value
                            :conjuncts (loop for descriptor in descriptors
                                             for position from 0
                                             collect (list :expected descriptor
                                                           :status (cond ((< position index)
                                                                          :satisfied)
                                                                         ((= position index)
                                                                          :failed)
                                                                         (t :unchecked))))
                            :errors child-errors))))))

(defun reverse-datum-paths (errors)
  "Return a copy of ERRORS with every :PATH reversed, nested :ERRORS and :BRANCHES included.

Turns errors collected for admission alone (innermost-first paths) into rendered
ones (root-first), and back: reversing is its own inverse.  Memoized results make
the datum tree a graph whose subtrees are shared, so each list is copied once and
shared again in the copy, and ERRORS itself is never changed."
  (let ((copied (make-hash-table :test #'eq)))
    (labels ((copy-errors (list)
               (or (gethash list copied)
                   (setf (gethash list copied)
                         (mapcar #'copy-datum list))))
             (copy-datum (datum)
               (or (gethash datum copied)
                   (setf (gethash datum copied)
                         (loop for (key item) on datum by #'cddr
                               append (list key
                                            (case key
                                              (:path (reverse item))
                                              (:errors (copy-errors item))
                                              (:branches
                                               (loop for branch in item
                                                     collect (loop for (bkey bitem) on branch
                                                                     by #'cddr
                                                                   append
                                                                   (list bkey
                                                                         (if (eq bkey :errors)
                                                                             (copy-errors bitem)
                                                                             bitem)))))
                                              (otherwise item))))))))
      (copy-errors errors))))

(defun render-unread-paths (errors)
  "Return ERRORS, collected for admission alone, with every :PATH rendered root first.

Outside a check that needs only admission this is REVERSE-DATUM-PATHS; within
one, ERRORS are returned as they are."
  (if *validity-only*
      errors
      (reverse-datum-paths errors)))

(defmethod compile-node ((spec or-spec) context)
  (let* ((children (or-spec-children spec))
         (compiled (mapcar (lambda (child) (compile-node child context)) children))
         (descriptors (mapcar #'expected-descriptor children)))
    (lambda (value path)
      ;; The first branch that admits VALUE decides the answer. Deferring path
      ;; rendering avoids quadratic work on deeply recursive admitted values.
      ;; If every branch refuses, render the collected errors without rerunning checks.
      (let ((branch-errors '()))
        (dolist (function compiled)
          (let ((errors (let ((*validity-only* t))
                          (funcall function value path))))
            (when (null errors)
              (return-from nil))
            (push errors branch-errors)))
        (when (= (length branch-errors) (length compiled))
          (list (error-datum :no-branch-matched path value
                             :branches (mapcar (lambda (descriptor errors)
                                                 (list :expected descriptor
                                                       :errors (render-unread-paths errors)))
                                               descriptors (nreverse branch-errors)))))))))

(defun errors-mention-cycle-p (errors)
  "Return true when a :CYCLIC-VALUE datum occurs anywhere in ERRORS.

Nested datums sit under :ERRORS (a conjunction, a reference, a field) or under the
:ERRORS of each of a disjunction's :BRANCHES."
  (some (lambda (datum)
          (or (eq :cyclic-value (getf datum :kind))
              (errors-mention-cycle-p (getf datum :errors))
              (some (lambda (branch) (errors-mention-cycle-p (getf branch :errors)))
                    (getf datum :branches))))
        errors))

(defun errors-establish-mismatch-p (errors)
  "Does the refusal have a reason independent of a failed callback?
One failed requirement suffices for a conjunction, collection or record. Refusing
a disjunction requires such a reason in every branch. Only inspect diagnostics
already produced by the check, preserving short-circuiting and callback counts."
  (some (lambda (datum)
          (case (getf datum :kind)
            (:predicate-errored nil)
            ;; Keyword lookup checks plist structure. Use the failing tag reader
            ;; itself, since a failed object field can expect a tagged union.
            (:reader-errored (keywordp (getf datum :tag-reader)))
            (:no-branch-matched
             (every (lambda (branch) (errors-establish-mismatch-p (getf branch :errors)))
                    (getf datum :branches)))
            (otherwise
             (let ((nested (getf datum :errors)))
               (or (null nested) (errors-establish-mismatch-p nested))))))
        errors))

(defmethod compile-node ((spec not-spec) context)
  (let ((inner (compile-node (not-spec-inner-spec spec) context))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (let ((errors (funcall inner value path)))
        (cond
          ((null errors)
           (list (error-datum :negation-failed path value :expected expected)))
          ;; A cycle remains a refusal even alongside a decisive mismatch.
          ((errors-mention-cycle-p errors) errors)
          ((errors-establish-mismatch-p errors) nil)
          (t errors))))))

(defmethod compile-node ((spec nullable-spec) context)
  (let ((inner (compile-node (nullable-spec-inner-spec spec) context)))
    (lambda (value path)
      (unless (null value)
        (funcall inner value path)))))

(defun collection-length-errors (spec value path expected)
  "Return a :too-short or :too-long error datum for VALUE, or NIL."
  (let ((minimum (collection-spec-min-length spec))
        (maximum (collection-spec-max-length spec))
        (length (length value)))
    (cond ((< length minimum)
           (list (error-datum :too-short path value :expected expected
                              :minimum-length minimum :actual-length length)))
          ((and (integerp maximum) (> length maximum))
           (list (error-datum :too-long path value :expected expected
                              :maximum-length maximum :actual-length length))))))

(defun collection-uniqueness-errors (spec value path expected)
  "Return a :duplicate-element datum for every repeated element of VALUE, or NIL.

Elements are compared with EQL, which is what the declaration promises; a keyed
identity is future work, not a hidden reinterpretation of EQL.  A list is walked
with DOLIST rather than indexed access, so a long unique list stays linear."
  (when (collection-spec-unique-p spec)
    (let ((seen (make-hash-table :test #'eql))
          (errors nil)
          (index 0))
      (flet ((examine (item)
               (multiple-value-bind (first-index present-p) (gethash item seen)
                 (if present-p
                     (push (error-datum :duplicate-element (cons index path) item
                                        :expected expected :first-index first-index)
                           errors)
                     (setf (gethash item seen) index)))
               (incf index)))
        (if (listp value)
            (dolist (item value) (examine item))
            (loop for position from 0 below (length value)
                  do (examine (aref value position)))))
      (nreverse errors))))

(defmethod compile-node ((spec list-of-spec) context)
  (let ((element (compile-node (collection-spec-element-spec spec) context))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (if (not (proper-list-p value))
          (list (error-datum :not-a-list path value :expected expected))
          (append (collection-length-errors spec value path expected)
                  (loop for item in value
                        for index from 0
                        append (funcall element item (cons index path)))
                  (collection-uniqueness-errors spec value path expected))))))

(defmethod compile-node ((spec vector-of-spec) context)
  (let ((element (compile-node (collection-spec-element-spec spec) context))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (if (not (vectorp value))
          (list (error-datum :not-a-vector path value :expected expected))
          (append (collection-length-errors spec value path expected)
                  (loop for index from 0 below (length value)
                        append (funcall element (aref value index) (cons index path)))
                  (collection-uniqueness-errors spec value path expected))))))

(defmethod compile-node ((spec tuple-spec) context)
  (let* ((element-specs (tuple-spec-element-specs spec))
         (compiled (mapcar (lambda (child) (compile-node child context)) element-specs))
         (arity (length element-specs))
         (expected (expected-descriptor spec)))
    (lambda (value path)
      (cond
        ((not (or (proper-list-p value) (vectorp value)))
         (list (error-datum :not-a-sequence path value :expected expected)))
        ((/= (length value) arity)
         (list (error-datum :wrong-length path value :expected expected
                            :expected-length arity :actual-length (length value))))
        (t
         (loop for function in compiled
               for index from 0
               append (loop for datum in
                             (funcall function (elt value index) (cons index path))
                             collect
                             (let ((copy (copy-list datum)))
                               ;; Tuple positions select distinct specs. Collection
                               ;; indices in :PATH only locate values.
                               (setf (getf copy :tuple-path)
                                     (cons index (getf datum :tuple-path)))
                               copy))))))))

(defvar *reference-visits* nil
  "Bookkeeping of the reference nodes reached by the check in progress.

NIL outside a check, :PENDING once COMPILE-EXPLAINER has started one, and a
REFERENCE-VISITS object as soon as that check reaches its first reference.")

(defstruct (path-node (:constructor make-path-node ()))
  "One position of a check, interned so that equal paths share one node.

Two paths naming the same position -- the same steps, EQL one by one -- map to
the same node, so a memoized result is found without walking the path however
deep it is.  The path trie of issue #85 walked it, which made a value N deep cost
N^2.  CHILDREN maps a step to the node one level further in: an alist while it is
short, as almost every position has one or two, and an EQL table once it grows.
RESULTS and ADMISSIONS hold (VALUE TARGET . ERRORS) entries computed at this
position, for a check that renders errors and one that only asks for admission."
  (children nil)
  (results nil)
  (admissions nil))

(defconstant +path-node-alist-limit+ 8
  "How many children a PATH-NODE keeps in an alist before using a hash table.")

(defun path-node-child (node step)
  "Return the node reached from NODE by STEP, creating it the first time."
  (let ((children (path-node-children node)))
    (if (hash-table-p children)
        (or (gethash step children)
            (setf (gethash step children) (make-path-node)))
        (let ((entry (assoc step children :test #'eql)))
          (if entry
              (cdr entry)
              (let ((child (make-path-node)))
                (if (< (length children) +path-node-alist-limit+)
                    (push (cons step child) (path-node-children node))
                    (let ((table (make-hash-table :test #'eql)))
                      (loop for (key . value) in children
                            do (setf (gethash key table) value))
                      (setf (gethash step table) child
                            (path-node-children node) table)))
                child))))))

(defvar *reference-depth-limit* 1000
  "How many reference checks may be nested in one check before it is refused.

Each reference reached inside another descends the control stack -- about half a
kilobyte per level for a plain recursive tuple, more when collections sit between
the references -- so a linked structure tens of thousands deep exhausted the
stack and, once the guard page had been spent, ended the process.  Past this many
nested references a check signals VALIDATION-DEPTH-EXCEEDED instead.  The spec
form itself is limited to +SPEC-FORM-DEPTH-LIMIT+ levels, so the value's depth
through references is the only unbounded recursion left.  Bind it higher for a
larger control stack, or lower for a smaller one.")

(defstruct (reference-visits (:constructor make-reference-visits ()))
  "What one check knows about the references it has reached.

ACTIVE maps a value to the (TARGET . PATH) frames currently being checked against
it, innermost first; NODES maps a target name to (REGISTRY . NODE), the target
compiled once for this check.  PATH-NODES maps each path cons interned so far to
its PATH-NODE, which also holds the results memoized there, and ROOT is the node
of the empty path.  DEPTH counts the reference checks currently in progress."
  (active (make-hash-table :test #'eql) :type hash-table)
  (nodes (make-hash-table :test #'eq) :type hash-table)
  (path-nodes (make-hash-table :test #'eq) :type hash-table)
  (root (make-path-node) :type path-node)
  (depth 0 :type fixnum))

(defun path-node-of (visits path)
  "Return the PATH-NODE interned for PATH within the check VISITS records.

Paths are built innermost-first by consing a step onto the enclosing path, so the
tail of a new path is almost always a path already interned and this costs one
EQ lookup and one step.  A tail never seen is interned on the way, each cons at
most once per check, so interning stays linear in the paths a check builds
however deep they are."
  (let ((cache (reference-visits-path-nodes visits))
        (pending '())
        (node nil))
    (loop
      (cond ((null path) (setf node (reference-visits-root visits)) (return))
            ((setf node (gethash path cache)) (return))
            (t (push path pending)
               (setf path (cdr path)))))
    (dolist (cell pending node)
      (setf node (path-node-child node (car cell))
            (gethash cell cache) node))))

(defun known-result (value target node)
  "Return the errors memoized for VALUE against TARGET at NODE, and whether known.

Both modes read both memos.  A result the other mode stored is converted with
REVERSE-DATUM-PATHS -- the two differ only in the direction of their paths -- and
stored again in this mode, so it is converted once.  Sharing the memo is what
keeps VALIDP and EXPLAIN-DATA on one traversal: a check that could not reuse a
result the other mode found would check that value again, possibly deeper than
*REFERENCE-DEPTH-LIMIT*, and the two would disagree."
  (flet ((lookup (entries)
           (loop for entry in entries
                 when (and (eq (first entry) value) (eq (second entry) target))
                   return (values (cddr entry) t)
                 finally (return (values nil nil)))))
    (multiple-value-bind (own other)
        (if *validity-only*
            (values (path-node-admissions node) (path-node-results node))
            (values (path-node-results node) (path-node-admissions node)))
      (multiple-value-bind (errors known-p) (lookup own)
        (if known-p
            (values errors t)
            (multiple-value-bind (foreign foreign-known-p) (lookup other)
              (cond ((not foreign-known-p) (values nil nil))
                    ((null foreign) (values nil t))
                    (t (let ((converted (reverse-datum-paths foreign)))
                         (remember-result value target node converted)
                         (values converted t))))))))))

(defun remember-result (value target node errors)
  "Memoize ERRORS as the result of VALUE against TARGET at NODE, in this mode."
  (let ((entry (list* value target errors)))
    (if *validity-only*
        (push entry (path-node-admissions node))
        (push entry (path-node-results node)))))

(defun memoizable-value-p (value)
  "Return true when VALUE has structure a spec can descend into.

Only such a value can be reached again at the same position through another
branch at a cost that grows with its size; a number, character or symbol is
checked in time bounded by the spec alone, so its results are not kept."
  (not (typep value '(or number character symbol))))

(defun reference-node (visits target registry)
  "Return TARGET resolved in REGISTRY and compiled, once per check."
  (let ((entry (gethash target (reference-visits-nodes visits))))
    (if (and entry (eq (car entry) registry))
        (cdr entry)
        (let ((node (compile-node (resolve-spec target registry) (list :registry registry))))
          (setf (gethash target (reference-visits-nodes visits)) (cons registry node))
          node))))

(defun check-reference (visits target registry expected value path)
  "Check VALUE at PATH against the spec TARGET names, within the check VISITS records.

A reference is the only way back into a spec, so it is where both kinds of
unbounded recursion are cut (issue #58):
  - reaching TARGET again for the same value at the same PATH means the spec
    returned to itself without consuming any structure, as two aliases naming
    each other or (and integer self) do.  That would recurse for ever on every
    value, so it is refused as a malformed spec with INVALID-SPEC-FORM;
  - reaching it again for the same value at a longer PATH means the value
    contains itself.  No finite derivation can admit a value that is its own
    descendant, so it is reported as a :CYCLIC-VALUE datum and not followed.
A result is a function of TARGET, VALUE and PATH alone, so a structured value
reached again at the same position through another branch -- an OR whose
branches share a recursive child -- reuses it instead of checking that child once
per branch, which made recursive disjunctions exponential (issue #59).

A position is interned as a PATH-NODE only when it is needed: to memoize a
structured value's result, or to compare against an enclosing check of the same
target on the same value.  An atom reached through a name costs nothing more.
A value nested more than *REFERENCE-DEPTH-LIMIT* references deep signals
VALIDATION-DEPTH-EXCEEDED rather than exhausting the control stack."
  (let ((active (reference-visits-active visits))
        (memoize-p (memoizable-value-p value))
        (node nil))
    (flet ((node ()
             (or node (setf node (path-node-of visits path)))))
      (loop for (frame-target . frame-path) in (gethash value active)
            when (eq frame-target target)
              do (if (eq (path-node-of visits frame-path) (node))
                     (error 'invalid-spec-form
                            :form target
                            :reason (format nil "~S reaches itself again on the same value ~
                                                 without consuming any structure (a ~
                                                 non-productive reference cycle)"
                                            target))
                     (return-from check-reference
                       (list (error-datum :cyclic-value path value :expected expected)))))
      (when memoize-p
        (multiple-value-bind (errors known-p) (known-result value target (node))
          (when known-p
            (return-from check-reference errors))))
      (when (>= (reference-visits-depth visits) *reference-depth-limit*)
        (error 'validation-depth-exceeded :spec target :limit *reference-depth-limit*))
      (push (cons target path) (gethash value active))
      (incf (reference-visits-depth visits))
      (let ((errors (unwind-protect
                         (funcall (reference-node visits target registry) value path)
                      (decf (reference-visits-depth visits))
                      (let ((remaining (rest (gethash value active))))
                        (if remaining
                            (setf (gethash value active) remaining)
                            (remhash value active))))))
        (when memoize-p
          (remember-result value target (node) errors))
        errors))))

(defmethod compile-node ((spec reference-spec) context)
  (let ((target (reference-spec-target spec))
        (registry (context-registry context))
        (expected (expected-descriptor spec)))
    ;; Resolving on every check rather than at compile time is what makes forward
    ;; references, redefinition and recursive specs all work: compiling the
    ;; target eagerly would either capture a stale definition or never terminate.
    ;; Within one check the target is compiled once and its results reused; see
    ;; CHECK-REFERENCE.
    (lambda (value path)
      (let ((visits *reference-visits*))
        (cond
          ((reference-visits-p visits)
           (check-reference visits target registry expected value path))
          ((eq visits :pending)
           ;; COMPILE-EXPLAINER marks a check as started without allocating,
           ;; so a spec with no references pays nothing; the first reference
           ;; reached allocates for every reference of the same check.
           (setf *reference-visits* (make-reference-visits))
           (check-reference *reference-visits* target registry expected value path))
          (t
           ;; Reached through COMPILE-NODE directly, outside any check.
           (let ((*reference-visits* (make-reference-visits)))
             (check-reference *reference-visits* target registry expected value path))))))))

(defmethod compile-node ((spec plist-spec) context)
  (let* ((fields (field-spec-fields spec))
         (compiled (mapcar (lambda (field) (compile-node (field-value-spec field) context))
                           fields))
         (declared-keys (make-hash-table :test #'eq))
         (closed-p (field-spec-closed-p spec))
         (expected (expected-descriptor spec)))
    (dolist (field fields)
      (setf (gethash (field-key field) declared-keys) t))
    (lambda (value path)
      (multiple-value-bind (kind key index keys) (plist-structure-error value)
        (if kind
            (list (error-datum kind (if (eq kind :duplicate-key) (cons key path) path)
                               value :expected expected))
            (append
             (loop for field in fields
                   for function in compiled
                   for key = (field-key field)
                   append
                   (multiple-value-bind (item present-p) (gethash key index)
                     (let ((errors
                             (cond
                               (present-p (funcall function item (cons key path)))
                               ((field-required-p field)
                                (list (error-datum :missing-key (cons key path) nil
                                                   :expected
                                                   (expected-descriptor
                                                    (field-value-spec field))))))))
                       (loop for datum in errors
                             collect (let ((copy (copy-list datum)))
                                       (setf (getf copy :field-path)
                                             (cons key (getf datum :field-path)))
                                       copy)))))
             (when closed-p
               (loop for key in keys
                     unless (gethash key declared-keys)
                       collect (error-datum :unknown-key (cons key path) (gethash key index)
                                            :expected expected)))))))))

(defun field-path-errors (errors key)
  "Return ERRORS with KEY prepended to each datum's declared :FIELD-PATH.

:FIELD-PATH carries only declared field keys, which is what lets failure identity
separate a violation in one field from the same violation in another."
  (loop for datum in errors
        collect (let ((copy (copy-list datum)))
                  (setf (getf copy :field-path)
                        (cons key (getf datum :field-path)))
                  copy)))

(defmethod compile-node ((spec alist-spec) context)
  (let* ((fields (field-spec-fields spec))
         (compiled (mapcar (lambda (field) (compile-node (field-value-spec field) context))
                           fields))
         (test-name (key-test-name (field-key-test spec)))
         (declared (mapcar #'field-key fields))
         (closed-p (field-spec-closed-p spec))
         (expected (expected-descriptor spec)))
    (lambda (value path)
      (multiple-value-bind (kind key) (alist-structure-error value (field-key-test spec))
        (if kind
            (list (error-datum kind (if (eq kind :duplicate-key) (cons key path) path)
                               value :expected expected))
            (append
             (loop for field in fields
                   for function in compiled
                   for field-key = (field-key field)
                   append
                   (let ((entry (assoc field-key value :test test-name)))
                     (field-path-errors
                      (cond
                        (entry (funcall function (cdr entry) (cons field-key path)))
                        ((field-required-p field)
                         (list (error-datum :missing-key (cons field-key path) nil
                                            :expected
                                            (expected-descriptor
                                             (field-value-spec field))))))
                      field-key)))
             (when closed-p
               (loop for entry in value
                     for key = (car entry)
                     unless (member key declared :test test-name)
                       collect (error-datum :unknown-key (cons key path) (cdr entry)
                                            :expected expected)))))))))

(defmethod compile-node ((spec hash-table-spec) context)
  (let* ((fields (field-spec-fields spec))
         (compiled (mapcar (lambda (field) (compile-node (field-value-spec field) context))
                           fields))
         (test-name (key-test-name (field-key-test spec)))
         (declared (make-hash-table :test test-name))
         (closed-p (field-spec-closed-p spec))
         (expected (expected-descriptor spec)))
    (dolist (field fields)
      (setf (gethash (field-key field) declared) t))
    (lambda (value path)
      (multiple-value-bind (kind actual) (hash-table-structure-error value (field-key-test spec))
        (if kind
            (if (eq kind :wrong-key-test)
                (list (error-datum kind path value :expected expected :actual-test actual))
                (list (error-datum kind path value :expected expected)))
            (append
             (loop for field in fields
                   for function in compiled
                   for field-key = (field-key field)
                   append
                   (multiple-value-bind (item present-p) (gethash field-key value)
                     (field-path-errors
                      (cond
                        (present-p (funcall function item (cons field-key path)))
                        ((field-required-p field)
                         (list (error-datum :missing-key (cons field-key path) nil
                                            :expected
                                            (expected-descriptor
                                             (field-value-spec field))))))
                      field-key)))
             (when closed-p
               ;; MAPHASH order is unspecified and arbitrary keys may have a
               ;; signalling or nonterminating printer, so the errors are
               ;; reported in that order rather than sorted by a printed key.
               ;; Every :unknown-key datum has the same failure shape, so the
               ;; order does not affect failure identity.
               (let ((unknown nil))
                 (maphash (lambda (key item)
                            (unless (gethash key declared)
                              (push (error-datum :unknown-key (cons key path) item
                                                 :expected expected)
                                    unknown)))
                          value)
                 (nreverse unknown)))))))))

(defun entry-path-errors (errors part)
  "Return ERRORS with PART (:KEY or :VALUE) prepended to each datum's :ENTRY-PATH.

:ENTRY-PATH says which side of an entry failed at each map level.  It comes from
the spec, so failure identity keeps it even when the key and value specs are the
same; the map key itself is data and stays in :PATH only."
  (loop for datum in errors
        collect (let ((copy (copy-list datum)))
                  (setf (getf copy :entry-path) (cons part (getf datum :entry-path)))
                  copy)))

(defun map-count-errors (spec count path value expected)
  "Return a :too-few-entries or :too-many-entries datum for a map of COUNT entries, or NIL."
  (let ((minimum (map-spec-min-count spec))
        (maximum (map-spec-max-count spec)))
    (cond ((< count minimum)
           (list (error-datum :too-few-entries path value :expected expected
                              :minimum-count minimum :actual-count count)))
          ((and (integerp maximum) (> count maximum))
           (list (error-datum :too-many-entries path value :expected expected
                              :maximum-count maximum :actual-count count))))))

(defun map-entry-errors (key-check value-check key item path)
  "Return (values KEY-ERRORS VALUE-ERRORS) for one entry located at (KEY . PATH)."
  (values (entry-path-errors (funcall key-check key (cons key path)) :key)
          (entry-path-errors (funcall value-check item (cons key path)) :value)))

(defmethod compile-node ((spec alist-of-spec) context)
  (let ((key-check (compile-node (map-spec-key-spec spec) context))
        (value-check (compile-node (map-spec-value-spec spec) context))
        (key-test (map-spec-key-test spec))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (multiple-value-bind (kind key) (alist-structure-error value key-test)
        (if kind
            (list (error-datum kind (if (eq kind :duplicate-key) (cons key path) path)
                               value :expected expected))
            (append (map-count-errors spec (length value) path value expected)
                    (loop for (key . item) in value
                          append (multiple-value-bind (key-errors value-errors)
                                     (map-entry-errors key-check value-check key item path)
                                   (append key-errors value-errors)))))))))

(defmethod compile-node ((spec hash-table-of-spec) context)
  (let ((key-check (compile-node (map-spec-key-spec spec) context))
        (value-check (compile-node (map-spec-value-spec spec) context))
        (key-test (map-spec-key-test spec))
        (expected (expected-descriptor spec)))
    (lambda (value path)
      (multiple-value-bind (kind actual) (hash-table-structure-error value key-test)
        (cond
          ((eq kind :wrong-key-test)
           (list (error-datum kind path value :expected expected :actual-test actual)))
          (kind (list (error-datum kind path value :expected expected)))
          (t
           ;; MAPHASH order is unspecified and arbitrary keys may have a
           ;; signalling or nonterminating printer, so entries are reported in
           ;; that order rather than sorted by a printed key: every key error
           ;; first, then every value error.
           (let ((key-errors nil)
                 (value-errors nil))
             (maphash (lambda (key item)
                        (multiple-value-bind (key-part value-part)
                            (map-entry-errors key-check value-check key item path)
                          (push key-part key-errors)
                          (push value-part value-errors)))
                      value)
             (append (map-count-errors spec (hash-table-count value) path value expected)
                     (loop for errors in (nreverse key-errors) append errors)
                     (loop for errors in (nreverse value-errors) append errors)))))))))

(defun read-object-field (object reader)
  "Return (values PRESENT-P VALUE CONDITION) reading OBJECT through READER.

PRESENT-P is NIL and CONDITION is NIL when READER signals UNBOUND-SLOT, which is
how an unbound CLOS slot announces itself; a bound slot holding NIL stays a
present field.  Any other condition is returned as CONDITION for the caller to
report, except UNDEFINED-FUNCTION and PROGRAM-ERROR, which describe a broken
reader rather than a bad value and propagate to the author, and
VALIDATION-DEPTH-EXCEEDED from a check the reader itself started, which judges
nothing about OBJECT."
  (handler-case
      (values t (funcall (reader-function reader) object) nil)
    (unbound-slot () (values nil nil nil))
    ((and error (not (or undefined-function program-error validation-depth-exceeded)))
      (condition)
      (values nil nil condition))))

(defmethod compile-node ((spec object-spec) context)
  (let* ((class-name (object-spec-class-name spec))
         (fields (field-spec-fields spec))
         (compiled (mapcar (lambda (field) (compile-node (field-value-spec field) context))
                           fields))
         (expected (expected-descriptor spec)))
    (lambda (value path)
      (let ((class (find-class class-name nil)))
        (if (not (and class (typep value class)))
            (list (error-datum :not-an-instance path value :expected expected))
            (loop for field in fields
                  for function in compiled
                  for key = (field-key field)
                  append
                  (multiple-value-bind (present-p item condition) (read-object-field value key)
                    (cond
                      (present-p
                       (field-path-errors (funcall function item (cons key path)) key))
                      (condition
                       (field-path-errors
                        (list (error-datum :reader-errored (cons key path) value
                                           :expected
                                           (expected-descriptor (field-value-spec field))
                                           :condition-type (type-of condition)
                                           :condition-report (condition-report-text condition)))
                        key))
                      ((field-required-p field)
                       (field-path-errors
                        (list (error-datum :unbound-slot (cons key path) nil
                                           :expected
                                           (expected-descriptor (field-value-spec field))))
                        key))
                      (t nil)))))))))

(defun read-union-tag (value designator)
  "Return (values OK TAG CONDITION) reading VALUE's tag through DESIGNATOR.

OK is NIL when the reader signals an error. CONDITION then describes the failure
reported as :READER-ERRORED. Only a successful read can establish that no branch
matches. VALIDATION-DEPTH-EXCEEDED from a check the reader itself started
propagates, as it does from a predicate."
  (handler-case
      (values t (read-tag-value value designator) nil)
    ((and error (not (or undefined-function program-error validation-depth-exceeded)))
      (condition)
      (values nil nil condition))))

(defun branch-errors (errors name)
  "Return ERRORS tagged with the matched branch NAME.

:BRANCH names the innermost union that produced the datum, so a nested union's
selection survives an outer union's tagging; :BRANCH-PATH accumulates every
enclosing branch name outermost first, the way :FIELD-PATH accumulates fields.
Only top-level datums are tagged: a nested :ERRORS list belongs to the same
branch."
  (loop for datum in errors
        collect (let ((copy (copy-list datum)))
                  (unless (getf copy :branch)
                    (setf (getf copy :branch) name))
                  (setf (getf copy :branch-path)
                        (cons name (getf copy :branch-path)))
                  copy)))

(defmethod compile-node ((spec tagged-union-spec) context)
  (let* ((designator (tagged-union-tag-reader spec))
         (branches (tagged-union-branches spec))
         (compiled (mapcar (lambda (branch) (compile-node (branch-spec branch) context))
                           branches))
         (tags (mapcar #'branch-name branches))
         (expected (expected-descriptor spec)))
    (lambda (value path)
      (multiple-value-bind (ok tag condition) (read-union-tag value designator)
        (if (not ok)
            (list (error-datum :reader-errored path value :expected expected
                               :tag-reader designator
                               :condition-type (type-of condition)
                               :condition-report (condition-report-text condition)))
            (let ((index (position tag tags :test #'eql)))
              (if index
                  (branch-errors (funcall (nth index compiled) value path) (nth index tags))
                  (list (error-datum :no-branch path value :expected expected
                                     :observed-tag tag :known-tags tags)))))))))

(defun compile-explainer (spec &key context validity-only)
  "Compile SPEC into a function of (VALUE PATH) returning structured errors.

CONTEXT is a plist; :REGISTRY names the registry references resolve against.
The returned function returns an empty list exactly when VALUE satisfies SPEC,
which is what makes VALIDP and EXPLAIN-DATA incapable of disagreeing.  Each call
is one check: the reference bookkeeping of a check never leaks into another, not
even into a nested check a predicate starts.

With VALIDITY-ONLY the caller needs only whether the list is empty: the errors
are still returned, but their :PATH is not rendered and must not be read."
  (let ((node (compile-node spec context)))
    (lambda (value path)
      (let ((*reference-visits* :pending)
            (*validity-only* validity-only))
        (funcall node value path)))))

(defun explain-data (spec-designator value &key (registry *registry*))
  "Return a plist describing whether VALUE satisfies SPEC-DESIGNATOR and why not.

  (:valid <boolean> :spec <symbol> :value <value> :path () :errors (<plist> ...))

This is the primary representation; EXPLAIN, condition reports and any JSON or
MCP projection are derived from it. A range type failure includes :EXPECTED-BASE-TYPE
(the declared type, or REAL by default) alongside the bounds in :EXPECTED.

A value nested more than *REFERENCE-DEPTH-LIMIT* references deep signals
VALIDATION-DEPTH-EXCEEDED instead of an answer, as VALIDP and VALIDATE do."
  (setf registry (check-registry registry 'explain-data))
  (let* ((spec (resolve-spec spec-designator registry))
         (errors (funcall (compile-explainer spec :context (list :registry registry))
                          value nil)))
    (list :valid (null errors)
          :spec (spec-display-name spec-designator spec)
          :value value
          :path nil
          :errors errors)))

(defun format-expected (descriptor)
  "Return the compact rendering of DESCRIPTOR that EXPLAIN prints.

A type, a predicate or a spec name reads better bare than wrapped in its
descriptor, which is why the common cases are unwrapped here."
  (case (first descriptor)
    ((:type :satisfies :spec :instance-of) (format nil "~S" (second descriptor)))
    (t (format nil "~S" descriptor))))

(defun conjunct-mark (status)
  "Return the character EXPLAIN prints for a conjunct STATUS."
  (ecase status
    (:satisfied "✓")
    (:failed "✗")
    (:unchecked "·")))

(defun collection-error-detail (datum)
  "Return the collection violation described by DATUM, or NIL for other errors."
  (case (getf datum :kind)
    (:not-a-list "not a proper list")
    (:too-short
     (format nil "too few elements (got ~D, minimum ~D)"
             (getf datum :actual-length)
             (abbreviate-for-print (getf datum :minimum-length))))
    (:too-long
     (format nil "too many elements (got ~D, maximum ~D)"
             (getf datum :actual-length) (getf datum :maximum-length)))
    (:duplicate-element
     (format nil "duplicate element (first seen at index ~D)" (getf datum :first-index)))
    (:wrong-length
     (format nil "wrong tuple length (got ~D, expected ~D)"
             (getf datum :actual-length) (getf datum :expected-length)))
    (:too-few-entries
     (format nil "too few entries (got ~D, minimum ~D)"
             (getf datum :actual-count)
             (abbreviate-for-print (getf datum :minimum-count))))
    (:too-many-entries
     (format nil "too many entries (got ~D, maximum ~D)"
             (getf datum :actual-count) (getf datum :maximum-count)))))

(defun print-collection-error (datum stream indent &optional expected-already-printed-p)
  "Print a recorded collection violation and return true if DATUM describes one."
  (let ((detail (collection-error-detail datum)))
    (when detail
      (format stream "~vT✗ ~A~@[ at ~S~]~@[ for ~A~]~%"
              indent detail
              (abbreviate-for-print (getf datum :path))
              (unless expected-already-printed-p
                (format-expected (abbreviate-for-print (getf datum :expected)))))
      t)))

(defun print-branch-collection-errors (branch stream indent)
  "Print the collection violations recorded under BRANCH at column INDENT."
  (let ((expected (getf branch :expected))
        ;; Memoized reference checks can share a datum among nested alternatives.
        (seen (make-hash-table :test #'eq)))
    (labels ((visit (datum)
               (unless (gethash datum seen)
                 (setf (gethash datum seen) t)
                 (print-collection-error datum stream indent
                                         (equal (getf datum :expected) expected))
                 (mapc #'visit (getf datum :errors))
                 (dolist (nested (getf datum :branches))
                   (mapc #'visit (getf nested :errors))))))
      (mapc #'visit (getf branch :errors)))))

(defun print-explain-error (datum stream indent &optional expected-already-printed-p)
  "Print one structured error DATUM to STREAM, indented to column INDENT."
  (when (print-collection-error datum stream indent expected-already-printed-p)
    (return-from print-explain-error))
  (when (and expected-already-printed-p
             (not (member (getf datum :kind) +field-structure-error-kinds+)))
    (return-from print-explain-error))
  (case (getf datum :kind)
    ((:not-a-plist :not-an-alist :not-a-hash-table :bad-association
      :duplicate-key :missing-key :unknown-key :wrong-key-test :unbound-slot)
     (format stream "~vT✗ ~A~@[ at ~S~]; expected ~A~%"
             indent
             (case (getf datum :kind)
               (:not-a-plist "not a plist")
               (:not-an-alist "not an alist")
               (:not-a-hash-table "not a hash table")
               (:bad-association "malformed association")
               (:duplicate-key "duplicate key")
               (:missing-key "missing key")
               (:unknown-key "unknown key")
               (:wrong-key-test "wrong key test")
               (:unbound-slot "unbound field"))
             (abbreviate-for-print (getf datum :path))
             (format-expected (getf datum :expected))))
    (:no-branch
     (format stream "~vT✗ no branch for tag ~S; known tags ~S~%"
             indent (abbreviate-for-print (getf datum :observed-tag))
             (getf datum :known-tags)))
    (:cyclic-value
     (format stream "~vT✗ value contains itself~@[ at ~S~]; expected ~A~%"
             indent (abbreviate-for-print (getf datum :path))
             (format-expected (getf datum :expected))))
    (:conjunct-failed
     (dolist (conjunct (getf datum :conjuncts))
       (format stream "~vT~A ~A~%"
               indent
               (conjunct-mark (getf conjunct :status))
               (format-expected (getf conjunct :expected))))
     ;; The checklist already displays the failing conjunct's descriptor.
     (let* ((failed-conjunct (find :failed (getf datum :conjuncts)
                                   :key (lambda (c) (getf c :status))))
            (failed-expected (getf failed-conjunct :expected)))
       (dolist (child (getf datum :errors))
         (print-explain-error child stream (+ indent 2)
                              (equal (getf child :expected) failed-expected)))))
    (:no-branch-matched
     (format stream "~vTno branch matched~%" indent)
     (dolist (branch (getf datum :branches))
       (format stream "~vT✗ ~A~%" (+ indent 2)
               (format-expected (abbreviate-for-print (getf branch :expected))))
       (print-branch-collection-errors branch stream (+ indent 4))))
    (t
     (format stream "~vT✗ ~A~@[ at ~S~]~%"
             indent
             (format-expected (getf datum :expected))
             (abbreviate-for-print (getf datum :path))))))

(defun explain (spec-designator value &key (stream *standard-output*) (registry *registry*))
  "Print a human readable rendering of (EXPLAIN-DATA SPEC-DESIGNATOR VALUE).

Writes to STREAM and returns NIL.  This is a projection of EXPLAIN-DATA and
must not compute anything EXPLAIN-DATA does not already report.

The value is printed with *PRINT-CIRCLE* true and, unless the caller set
tighter limits, *PRINT-LENGTH* 20 and *PRINT-LEVEL* 8, so a circular or very
deep value is abbreviated rather than printed without end.  EXPLAIN-DATA keeps
the complete value."
  (let ((data (explain-data spec-designator value :registry registry)))
    (with-bounded-printing ()
      (if (getf data :valid)
          (format stream "~&~S satisfies ~S~%" (abbreviate-for-print value) (getf data :spec))
          (progn
            (format stream "~&~S does not satisfy ~S~%"
                    (abbreviate-for-print value) (getf data :spec))
            (dolist (datum (getf data :errors))
              (print-explain-error datum stream 2))))))
  nil)

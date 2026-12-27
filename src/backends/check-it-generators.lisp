;;;; src/backends/check-it-generators.lisp
;;;;
;;;; Semantic IR -> check-it generator (specification §10, §12).  check-it's
;;;; GENERATOR macro expands into MAKE-INSTANCE forms over exported classes, so
;;;; the mapping is built by calling MAKE-INSTANCE directly: no runtime EVAL is
;;;; needed, and the DSL stays out of the compilation path.

(defpackage #:cl-spec/src/backends/check-it-generators
  (:use #:cl)
  (:import-from #:cl-spec/src/backends/generated-symbols #:*generated-ordinary-symbols*)
  (:import-from #:cl-spec/src/time-limits #:with-native-candidate #:with-native-shrink-draw)
  (:import-from #:cl-spec/src/backends/check-it-coverage #:planned-field #:planned-extra-key)
  (:import-from #:cl-spec/src/backends/check-it-numbers
                #:float-type-p #:compound-numeric-interval #:interval-endpoint
                #:+default-type-size+ #:relative-numeric-bounds #:float-range-generator
                #:rational-range-generator #:make-shrinking-number-generator
                #:one-sided-reach #:unbounded-reach)
  (:import-from #:check-it
                #:generator
                #:generate
                #:shrink
                #:regenerate
                #:*size*
                #:*list-size*
                #:*list-size-decay*
                #:cached-value
                #:int-generator
                #:real-generator
                #:char-generator
                #:string-generator
                #:list-generator
                #:tuple-generator
                #:or-generator
                #:mapped-generator)
  (:import-from #:cl-spec/src/field-spec
                #:plist-spec #:alist-spec #:hash-table-spec #:object-spec
                #:field-spec-fields #:field-key-test #:key-test-name #:key-test-function
                #:key-contains-cycle-p
                #:field-key #:field-value-spec #:field-required-p)
  (:import-from #:cl-spec/src/tagged-union
                #:tagged-union-spec #:tagged-union-branches #:branch-spec #:branch-name)
  (:import-from #:cl-spec/src/map-spec
                #:hash-table-of-spec #:alist-of-spec
                #:map-spec-key-spec #:map-spec-value-spec #:map-spec-key-test
                #:map-spec-min-count #:map-spec-max-count)
  (:import-from #:cl-spec/src/conditions
                #:generator-unavailable #:generator-unavailable-reason
                #:generator-unavailable-kind
                #:generation-budget-exhausted)
  (:import-from #:cl-spec/src/ir
                #:spec
                #:spec-kind
                #:type-spec
                #:type-spec-type-specifier
                #:range-spec
                #:range-spec-base-type
                #:range-spec-minimum
                #:range-spec-maximum
                #:member-spec
                #:member-spec-values
                #:or-spec
                #:or-spec-children
                #:and-spec
                #:and-spec-children
                #:nullable-spec
                #:nullable-spec-inner-spec
                #:tuple-spec
                #:tuple-spec-element-specs
                #:collection-spec-element-spec
                #:collection-spec-min-length
                #:collection-spec-max-length
                #:collection-spec-unique-p
                #:list-of-spec
                #:vector-of-spec
                #:reference-spec
                #:reference-spec-target
                #:spec-generator-name)
  (:import-from #:cl-spec/src/registry
                #:registry-find-generator)
  (:import-from #:cl-spec/src/generator-definition
                #:custom-generator #:custom-generator-function #:custom-generator-shrinker)
  (:import-from #:cl-spec/src/resolve
                #:resolve-spec
                #:context-registry)
  (:import-from #:cl-spec/src/validator
                #:compile-validator)
  (:import-from #:cl-spec/src/generation-request
                #:*generation-request*
                #:make-generation-request
                #:reserve-generation-candidate
                #:record-generation-rejection
                #:generation-candidate-available-p
                #:call-declining-on-exhaustion
                #:with-generation-phase)
  (:export #:custom-value-generator #:custom-value-generator-shrinker #:spec-generator
           #:bounded-filter-generator #:bounded-filter-sub-generator
           #:bounded-filter-validator #:bounded-filter-path
           #:plist-value-generator #:plist-generator-fields #:plist-generator-children
           #:keyed-value-generator #:keyed-generator-fields #:keyed-generator-children
           #:bounded-collection-generator #:bounded-generator-min-length
           #:bounded-generator-max-length #:bounded-generator-enumerated
           #:bounded-generator-distinct-range #:bounded-generator-domain-size
           #:bounded-generator-element-probe
           #:map-value-generator #:map-generator-min-count #:map-generator-max-count
           #:map-generator-domain-size #:map-generator-key-probe #:map-generator-value-probe
           #:compile-spec-generator #:effective-generator-name
           #:*declaration-path* #:*argument-names* #:with-declaration-steps))

(in-package #:cl-spec/src/backends/check-it-generators)

(defvar *required-size* 0
  "Largest magnitude CHECK-IT:*SIZE* has to reach for the generator being compiled.

check-it clamps every numeric limit to CHECK-IT:*SIZE*, so a bounded integer range
that does not overlap [-*size*, *size*] silently generates values outside itself:
(range integer 20 100) draws 10.  Compilation records how far *SIZE* has to be
raised, and the caller binds it around GENERATE.  Only a range check-it is handed
with both limits, and a map's minimum count, raise it: one-sided integer ranges
and every real range are drawn relative to their own bounds instead.")

(defvar *reference-trail* nil
  "Spec names currently being compiled, innermost first.

Compiling a generator walks references eagerly, so a self referential spec
would recurse forever.  The trail turns that into a clear condition.")

(defvar *declaration-path* '(:value)
  "Declaration steps from the generated root down to the node being compiled, innermost first.

A bounded filter records this path when it is built, and reports it as the
generation report's :EXHAUSTED-AT when its reservation is denied, so the report
says where in the declaration the budget ran out (Bounded AND addendum).  The
root is :VALUE for SAMPLE and GENERATOR-FOR; a property or function run starts
from (:ARGS NAME) instead.  The steps are a tuple position, :ELEMENT for a
collection element, a field key, :MAP-KEY or :MAP-VALUE, a tagged-union branch
name, (:OR INDEX), and (:AND . CONJUNCT-PATH) inside an AND.  It is consulted
only while generators are built; a child compiled later, at draw time, is given
the path captured when its parent was built.")

(defvar *argument-names* nil
  "Names of the arguments a property's root tuple binds, or NIL.

Bound only while a run compiles its argument schema, so the root tuple reports
(:ARGS NAME) rather than a bare position.")

(defmacro with-declaration-steps ((&rest steps) &body body)
  "Run BODY with STEPS appended, in order, to the declaration path being compiled."
  `(let ((*declaration-path* (append (reverse (list ,@steps)) *declaration-path*)))
     ,@body))

(defun declaration-path (&rest steps)
  "Return the root-first declaration path of the node being compiled, followed by STEPS."
  (append (reverse *declaration-path*) steps))

(defun deferred-generator (spec context &rest steps)
  "Return a function that compiles SPEC afresh, under the current path plus STEPS.

Collections and maps compile a fresh child generator per drawn element, at draw
time, when the path bound around their own compilation is gone.  The closure
captures that path, so a filter built at draw time still reports where it sits."
  (let ((path (append (reverse steps) *declaration-path*)))
    (lambda ()
      (let ((*declaration-path* path))
        (spec-generator spec context)))))

(defgeneric spec-generator (spec context)
  (:documentation "Return a check-it generator producing values that satisfy SPEC.

CONTEXT is the compilation plist; :REGISTRY names the registry references
resolve against.  Signals GENERATOR-UNAVAILABLE when SPEC has no generation
strategy.  The result may be an ordinary value rather than a generator object:
check-it's GENERATE treats a non-generator as a constant."))

(defmethod spec-generator ((spec spec) context)
  (declare (ignore context))
  (error 'generator-unavailable
         :spec spec :kind :no-strategy
         :reason (format nil "~S has no generation strategy" (spec-kind spec))))

(defclass custom-value-generator (generator)
  ((function :initarg :function
             :reader custom-value-generator-function
             :documentation "Function of no arguments returning one value.")
   (shrinker :initarg :shrinker :initform nil :reader custom-value-generator-shrinker
             :documentation "Optional copied-value to finite candidate-list function."))
  (:documentation "A generator that calls a user function once per draw.

Its own class rather than the MAPPED-GENERATOR over a constant this first was.
check-it's MAPPED-GENERATOR shrink method reads its sub-generators' cached values,
and a constant is not a generator, so every FAILING run with a custom generator
signalled NO-APPLICABLE-METHOD-ERROR instead of returning a result.  It was on the
shrink path only, which is why a sample and a passing run hid it (PR review)."))

(defmethod generate ((generator custom-value-generator))
  "Draw one value from GENERATOR and cache it, as check-it's generators do."
  (let ((value (with-native-shrink-draw (funcall (custom-value-generator-function generator)))))
    (setf (cached-value generator) value)
    value))

(defmethod shrink ((generator custom-value-generator) test)
  "Keep nested custom values unchanged.
The runner applies an explicit shrinker at a supported input position, where
it can validate and observe the complete candidate."
  (declare (ignore test))
  (cached-value generator))

(defun shrink-declared-fields (generator fields children validators test
                               &key field-present-p remove-field replace-field)
  "Shrink declared fields using the representation's candidate builders.
REMOVE-FIELD returns a candidate and whether it removed a field, since NIL
can be a valid candidate. Keep a candidate only when TEST returns NIL,
meaning the property still fails."
  (flet ((reject-candidate-p (candidate)
           (if (funcall test candidate)
               t
               (progn
                 (setf (cached-value generator) candidate)
                 nil))))
    (loop for field in fields
          for child in children
          for validator in validators
          for key = (field-key field)
          do (unless (field-required-p field)
               (multiple-value-bind (candidate removed-p) (funcall remove-field key)
                 (when removed-p (reject-candidate-p candidate))))
             (when (and (typep child 'generator) (funcall field-present-p key))
               ;; Some check-it shrinkers return an untested transformed value.
               (shrink child
                       (lambda (value)
                         (with-native-candidate
                           (or (not (funcall validator value))
                               (reject-candidate-p (funcall replace-field key value)))))))))
  (cached-value generator))

(defclass plist-value-generator (generator)
  ((path :initarg :path :reader plist-generator-path)
   (fields :initarg :fields :reader plist-generator-fields)
   (children :initarg :children :reader plist-generator-children)
   (validators :initarg :validators :reader plist-generator-validators))
  (:documentation "Generate declared plist fields and shrink their values without losing keys."))

(defmethod generate ((generator plist-value-generator))
  "Generate declared fields, applying only an explicitly planned built-in field choice."
  (let ((path (plist-generator-path generator)) (value nil))
    (loop for field in (plist-generator-fields generator)
          for child in (plist-generator-children generator)
          do (multiple-value-bind (directive forced) (planned-field path (field-key field))
               (when (or (field-required-p field)
                         (eq directive :present) (eq directive :value)
                         (and (not (eq directive :absent)) (zerop (random 2))))
                 (setf value (append value
                                     (list (field-key field)
                                           (if (eq directive :value)
                                               (setf (cached-value child) forced)
                                               (generate child))))))))
    (let ((key (planned-extra-key path)))
      (when key (setf value (append value (list key nil)))))
    (setf (cached-value generator) value)))

(defmethod shrink ((generator plist-value-generator) test)
  (shrink-declared-fields
   generator (plist-generator-fields generator) (plist-generator-children generator)
   (plist-generator-validators generator) test
   :field-present-p (lambda (key)
                      (loop for tail on (cached-value generator) by #'cddr
                            thereis (eq key (car tail))))
   :remove-field (lambda (key)
                   (let* ((candidate (copy-list (cached-value generator)))
                          (removed-p (remf candidate key)))
                     (values candidate removed-p)))
   :replace-field (lambda (key value)
                    (let ((candidate (copy-list (cached-value generator))))
                      (setf (getf candidate key) value)
                      candidate))))

(defmethod spec-generator ((spec plist-spec) context)
  (let ((fields (field-spec-fields spec)))
    (make-instance 'plist-value-generator
                   :path *declaration-path* :fields fields
                   :children (mapcar (lambda (field)
                                       (with-declaration-steps ((field-key field))
                                         (spec-generator (field-value-spec field) context)))
                                     fields)
                   :validators (mapcar (lambda (field)
                                         (compile-validator (field-value-spec field)
                                                            :context context))
                                       fields))))

(defclass keyed-value-generator (generator)
  ((fields :initarg :fields :reader keyed-generator-fields)
   (children :initarg :children :reader keyed-generator-children)
   (validators :initarg :validators :reader keyed-generator-validators)
   (key-test :initarg :key-test :reader keyed-generator-key-test))
  (:documentation "Generate an alist or hash table from declared fields and shrink it.

Subclasses only encode and decode the association list; presence, optional
removal and value shrinking are shared, so both representations keep required
keys and compare keys with the test the spec declares."))

(defgeneric encode-associations (generator associations)
  (:documentation "Return ASSOCIATIONS, a list of (KEY . VALUE), as GENERATOR's representation."))

(defgeneric decode-associations (generator value)
  (:documentation "Return VALUE as a list of (KEY . VALUE) associations."))

(defclass alist-value-generator (keyed-value-generator)
  ()
  (:documentation "Generate alists whose keys are unique under the declared test."))

(defmethod encode-associations ((generator alist-value-generator) associations)
  (loop for (key . value) in associations collect (cons key value)))

(defmethod decode-associations ((generator alist-value-generator) value)
  "Reconstruct associations from a generated alist.

Every CDR is the value, matching the validator's ASSOC reading, so a dotted pair
and a two-element list are read the same way here as they are checked."
  (declare (ignore generator))
  (loop for entry in value collect (cons (car entry) (cdr entry))))

(defclass hash-table-value-generator (keyed-value-generator)
  ()
  (:documentation "Generate hash tables using the key test the spec declares."))

(defmethod encode-associations ((generator hash-table-value-generator) associations)
  (let ((table (make-hash-table :test (key-test-name (keyed-generator-key-test generator)))))
    (loop for (key . value) in associations
          do (setf (gethash key table) value))
    table))

(defmethod decode-associations ((generator hash-table-value-generator) value)
  "Return VALUE's entries as associations.

The order is unspecified but immaterial: generation encodes in field order, and
shrinking looks each declared key up rather than walking the decoded list."
  (declare (ignore generator))
  (let ((associations nil))
    (maphash (lambda (key item) (push (cons key item) associations)) value)
    associations))

(defmethod generate ((generator keyed-value-generator))
  "Draw required fields and independently choose whether each optional field is present."
  (setf (cached-value generator)
        (encode-associations
         generator
         (loop for field in (keyed-generator-fields generator)
               for child in (keyed-generator-children generator)
               when (or (field-required-p field) (zerop (random 2)))
                 collect (cons (field-key field) (generate child))))))

(defmethod shrink ((generator keyed-value-generator) test)
  (let ((test-name (key-test-name (keyed-generator-key-test generator))))
    (flet ((associations () (decode-associations generator (cached-value generator))))
      (shrink-declared-fields
       generator (keyed-generator-fields generator) (keyed-generator-children generator)
       (keyed-generator-validators generator) test
       :field-present-p (lambda (key) (assoc key (associations) :test test-name))
       :remove-field (lambda (key)
                       (let ((entries (associations)))
                         (when (assoc key entries :test test-name)
                           (values (encode-associations
                                    generator (remove key entries :key #'car :test test-name))
                                   t))))
       :replace-field (lambda (key value)
                        (encode-associations
                         generator
                         (acons key value (remove key (associations)
                                                  :key #'car :test test-name))))))))

(defun make-keyed-value-generator (class spec context)
  "Build an instance of CLASS for the keyed field SPEC."
  (let ((fields (field-spec-fields spec)))
    (make-instance class
                   :fields fields
                   :key-test (field-key-test spec)
                   :children (mapcar (lambda (field)
                                       (with-declaration-steps ((field-key field))
                                         (spec-generator (field-value-spec field) context)))
                                     fields)
                   :validators (mapcar (lambda (field)
                                         (compile-validator (field-value-spec field)
                                                            :context context))
                                       fields))))

(defmethod spec-generator ((spec alist-spec) context)
  (make-keyed-value-generator 'alist-value-generator spec context))

(defmethod spec-generator ((spec hash-table-spec) context)
  (make-keyed-value-generator 'hash-table-value-generator spec context))

(defmethod spec-generator ((spec object-spec) context)
  "Refuse to invent an object: readers observe but do not construct.
A (:GENERATOR NAME) on the definition is the supported way to draw instances,
because only its author knows the constructor and its initargs."
  (declare (ignore context))
  (error 'generator-unavailable
         :spec spec :kind :no-strategy
         :reason (format nil "an OBJECT-OF spec is observed through readers and cannot be ~
                              constructed; declare a (:GENERATOR NAME) to draw instances")))

(defmethod spec-generator ((spec tagged-union-spec) context)
  "Draw from every branch through an OR, so each branch a tag selects is reachable.
A branch spec must produce a value whose tag reads as the branch name; the union
does not inject the tag, because it does not know the branch representation."
  (let ((branches (tagged-union-branches spec)))
    (when (null branches)
      (error 'generator-unavailable :spec spec :kind :empty-domain
                                    :reason "an empty tagged union admits nothing"))
    (let ((generators (mapcar (lambda (branch)
                                (with-declaration-steps ((branch-name branch))
                                  (spec-generator (branch-spec branch) context)))
                              branches)))
      ;; A single branch needs no weighted choice, matching OR's handling.
      (if (null (rest generators))
          (first generators)
          (make-instance 'or-generator :sub-generators generators)))))

(defun custom-spec-generator (name spec context)
  "Return a generator drawing from the custom generator NAME names.

The value is not checked against SPEC.  A custom generator that draws outside its
spec should be seen for what it is -- a property reporting a counterexample the
contract refuses -- rather than hidden behind a bounded filter that redraws until
its budget runs out.

An AND uses a unique custom-generator conjunct as its source and filters its
draws with the whole-AND validator; two or more such conjuncts are refused.  A
generator on the whole AND overrides all of that explicitly."
  (let ((entry (registry-find-generator (context-registry context) name)))
    (unless (typep entry 'custom-generator)
      (error 'generator-unavailable
             :spec spec :kind :unregistered-generator
             :reason (if entry
                         (format nil "the value registered as the custom generator ~S is ~
                                      not a custom generator"
                                 name)
                         (format nil "the custom generator ~S is not registered" name))))
    (make-instance 'custom-value-generator
                   :function (custom-generator-function entry)
                   :shrinker (custom-generator-shrinker entry))))

(defmethod spec-generator :around ((spec spec) context)
  "Prefer the custom generator SPEC names over the one its node type would build.

An :AROUND method on the base class rather than a check inside each method: a
(:GENERATOR NAME) clause on an AND, a MEMBER or a REFERENCE has to win over the
strategy that node type would otherwise get, and this is the only place that runs
before the type's own method does."
  (let ((name (spec-generator-name spec)))
    (if name
        (custom-spec-generator name spec context)
        (call-next-method))))

(defparameter *generated-keywords*
  '(:a :b :c :d :e :f :g :h :i :j :k :l :m :n :o :p :q :r :s :t :u :v :w :x :y :z)
  "Fixed set of already interned keywords used by the default symbol generators.")

(defun default-symbol-values (type)
  "Return the configured vocabulary in shrink order for KEYWORD or SYMBOL."
  (ecase type
    (keyword *generated-keywords*)
    (symbol (append *generated-ordinary-symbols* *generated-keywords*))))

(defclass symbol-generator (generator)
  ((values :initarg :values :reader symbol-generator-values))
  (:documentation "Draw from a fixed symbol set in order of increasing shrink preference."))

(defmethod generate ((generator symbol-generator))
  (let ((values (symbol-generator-values generator)))
    (nth (random (length values)) values)))

(defmethod regenerate ((generator symbol-generator))
  (cached-value generator))

(defmethod shrink ((generator symbol-generator) test)
  "Try preceding symbols in the fixed preference order."
  (loop for value in (symbol-generator-values generator)
        until (eq value (cached-value generator))
        unless (funcall test value)
          do (return-from shrink (setf (cached-value generator) value)))
  (cached-value generator))

(defclass zero-centred-integer-generator (generator)
  ((span :initarg :span :initform nil :reader zero-centred-span))
  (:documentation "Draw integers of either sign within UNBOUNDED-REACH of zero.
The ordinary reach is SPAN, or CHECK-IT:*SIZE* without one."))

(defmethod generate ((generator zero-centred-integer-generator))
  "Draw a reach for this value, then an integer no farther than that from zero."
  (let ((reach (unbounded-reach (or (zero-centred-span generator) *size*))))
    (- (random (1+ (* 2 reach))) reach)))

(defmethod regenerate ((generator zero-centred-integer-generator))
  (cached-value generator))

(defmethod shrink ((generator zero-centred-integer-generator) test)
  "Search towards zero, by bisection, for a smaller integer that still fails TEST.
The result is the least one when every integer beyond a threshold fails.  With
separate failing regions, a smaller failure can be missed."
  (setf (cached-value generator) (shrink (cached-value generator) test)))

(defun default-fixnum-generator ()
  "Draw the fixnums within 10 that fill a collection whose elements are not declared."
  (make-instance 'int-generator :lower-limit (- +default-type-size+)
                                :upper-limit +default-type-size+))

(defun type-specifier-generator (type spec)
  "Return a generator for the Common Lisp TYPE without evaluating user code."
  (multiple-value-bind (base lower upper) (compound-numeric-interval type)
    (cond
      (base (bounded-generator base lower upper spec))
      ((float-type-p type) (float-range-generator type :unbounded :unbounded spec))
      (t
       (case type
         (integer (make-instance 'zero-centred-integer-generator))
         (real (real-range-generator '* '* spec))
         (rational (rational-range-generator nil nil spec))
         (fixnum (make-instance 'zero-centred-integer-generator :span +default-type-size+))
         (character (make-instance 'char-generator))
         (string (make-instance 'string-generator))
         (null nil)
         (boolean (make-instance 'or-generator :sub-generators (list t nil)))
         ((keyword symbol) (make-instance 'symbol-generator :values (default-symbol-values type)))
         (list (default-collection-generator nil))
         (vector (default-collection-generator t))
         (t (error 'generator-unavailable :spec spec :kind :unsupported-type
                   :reason (format nil "no generator is registered for the type ~S" type))))))))

(defun float-operand (number)
  "Prepare NUMBER for addition or subtraction with another single-float operand.

Two finite single-floats can have a sum outside single-float range. Widen an
operand above half that range before adding a scaled unit draw to the origin."
  (if (and (typep number '(or rational short-float single-float))
           (> (abs number) (/ most-positive-single-float 2)))
      (float number 1d0)
      number))

(defun range-float-operation (operation left right)
  "Apply OPERATION in the wider precision when LEFT and RIGHT are mixed floats.

CLISP's default arithmetic rounds mixed floats to the narrower format. Promote
the narrower operand before computing a range bound or a scaled draw."
  (when (and (floatp left) (floatp right))
    (let ((left-digits (float-digits left))
          (right-digits (float-digits right)))
      (cond ((< left-digits right-digits) (setf left (float left right)))
            ((> left-digits right-digits) (setf right (float right left))))))
  (handler-case (funcall operation left right)
    ;; With no subnormals, even a unit draw times the smallest normal can
    ;; signal. A REAL range also admits the exact intermediate result.
    (floating-point-underflow () (funcall operation (rational left) (rational right)))))

(defun scaled-real-generator (origin scale &key (direction 1) symmetric-p minimum maximum)
  "Return a generator for ORIGIN + DIRECTION * U * SCALE.

U is drawn by check-it's REAL-GENERATOR from [0, 1), or from [-1, 1) when
SYMMETRIC-P.  Neither limit exceeds 1 in magnitude, so CHECK-IT:*SIZE* neither
clamps nor collapses the interval, and the draw never converts *SIZE* to a
single-float -- which overflowed once *SIZE* passed about 3.4e38 (issue #76).

SCALE is a non-negative real, or a function of no arguments called at each draw
so that it can follow CHECK-IT:*SIZE*.  When the step moves away from zero it is
limited so that |ORIGIN| + SCALE stays within double-float range; a step towards
zero cannot overflow, since a caller never asks for one wider than
MOST-POSITIVE-DOUBLE-FLOAT, and is not limited -- limiting it too kept a range
starting near -1.8e308 from ever reaching zero.  Converting ORIGIN or the product to a float
rounds, so the result is clamped into [MINIMUM, MAXIMUM] where those are given: a
draw never leaves its declared range."
  (let* ((origin (float-operand origin))
         (headroom (if (or symmetric-p (>= (* direction (signum origin)) 0))
                       (range-float-operation #'- most-positive-double-float (abs origin))
                       most-positive-double-float)))
    (make-instance 'mapped-generator
                   :mapping
                   (lambda (unit)
                     (let* ((wanted (if (functionp scale) (funcall scale) scale))
                            (factor (float-operand (min wanted headroom)))
                            (step (range-float-operation #'* (* direction unit) factor))
                            (value (range-float-operation #'+ origin step)))
                       (cond ((and minimum (< value minimum)) minimum)
                             ((and maximum (> value maximum)) maximum)
                             (t value))))
                   :sub-generators
                   (list (make-instance 'real-generator
                                        :lower-limit (if symmetric-p -1 0)
                                        :upper-limit 1)))))

(defclass widened-generator (mapped-generator)
  ((minimum-size :initarg :minimum-size :reader widened-generator-minimum-size))
  (:documentation "A mapped generator whose draws see CHECK-IT:*SIZE* at least MINIMUM-SIZE.

The widening is bound around each draw only, so it reaches the sub-generators of
this one value and no other generator of the run."))

(defmethod generate ((generator widened-generator))
  "Draw with CHECK-IT:*SIZE* raised to GENERATOR's minimum size for this draw only."
  (let ((*size* (max *size* (widened-generator-minimum-size generator))))
    (call-next-method)))

(defclass one-sided-integer-generator (generator)
  ((bound :initarg :bound :reader one-sided-bound)
   (direction :initarg :direction :reader one-sided-direction)
   (span :initarg :span :initform nil :reader one-sided-span)
   (limit :initarg :limit :initform nil :reader one-sided-limit))
  (:documentation "Draw integers on one side of BOUND: above it when DIRECTION is 1, below when -1.

A draw lies within a reach of BOUND.  ONE-SIDED-REACH draws the reach afresh for
each value from S, which is SPAN, or max(|BOUND|, CHECK-IT:*SIZE*) without one: a
bound far from zero still yields values that differ in proportion to it, and a
range that contains zero crosses it.  LIMIT, when given, is the largest reach
allowed.  The draw does not go through check-it's INT-GENERATOR,
which clamps a bound to *SIZE* and so drew a single value once *SIZE* had been
raised to |BOUND| (issue #77), and it leaves *SIZE* as other generators see it."))

(defmethod generate ((generator one-sided-integer-generator))
  "Draw GENERATOR's bound plus a step away from it, within the reach of this draw."
  (let* ((bound (one-sided-bound generator))
         (limit (one-sided-limit generator))
         (reach (one-sided-reach (or (one-sided-span generator) (max *size* (abs bound))))))
    (+ bound (* (one-sided-direction generator)
                (random (1+ (if limit (min limit reach) reach)))))))

(defmethod regenerate ((generator one-sided-integer-generator))
  (cached-value generator))

(defmethod shrink ((generator one-sided-integer-generator) test)
  "Search towards zero, by bisection, for a smaller integer that still fails TEST.
The result is the least one when every integer beyond a threshold fails.  With
separate failing regions, a smaller failure can be missed.

A candidate beyond the bound counts as passing, so the search turns back before
it, as check-it's own bounded integers do."
  (let ((bound (one-sided-bound generator))
        (direction (one-sided-direction generator)))
    (setf (cached-value generator)
          (shrink (cached-value generator)
                  (lambda (candidate)
                    (or (minusp (* direction (- candidate bound)))
                        (funcall test candidate)))))))

(defun range-width (minimum maximum spec)
  "Return the finite width of the interval in a format that can represent it."
  (let ((width (- (rational maximum) (rational minimum))))
    (when (> width most-positive-double-float)
      (error 'generator-unavailable
             :spec spec :kind :range-too-wide
             :reason "the range is too wide to sample: its width exceeds double-float range"))
    ;; Distinct SHORT-FLOAT formats can have less range than SINGLE-FLOAT.
    ;; Match the wider floating endpoint, with SINGLE as the minimum format.
    (handler-case
        (cond ((or (typep minimum 'long-float) (typep maximum 'long-float))
               (float width 1l0))
              ((or (> width most-positive-single-float)
                   (typep minimum 'double-float) (typep maximum 'double-float))
               (float width 1d0))
              ((or (floatp minimum) (floatp maximum)) (float width 1f0))
              (t width))
      ;; Adjacent floating endpoints can differ by less than the smallest
      ;; positive float. Keep their exact width for scaling in that case.
      (floating-point-underflow () width))))

(defun real-range-generator (lower upper spec)
  "Return a generator producing reals in [LOWER, UPPER], where either bound may
be check-it's open-bound marker, *.  A degenerate range (LOWER and UPPER equal
and finite) returns LOWER itself: check-it's GENERATE treats a non-generator as
a constant, and an interval of width zero admits exactly LOWER anyway.

check-it's REAL-GENERATOR-FUNCTION clamps a bound to *SIZE* and converts *SIZE*
to a single-float, so handing it the bounds collapsed a range far from zero to
zero width and overflowed beyond single-float range (issues #60 and #76).  Every
shape is therefore drawn as a unit draw scaled by SCALED-REAL-GENERATOR, which
depends on neither:
  - finite/finite: LOWER plus [0, 1) of the width;
  - LOWER/*: LOWER plus [0, 1) of the ONE-SIDED-REACH of max(|LOWER|, *SIZE*),
    and * /UPPER its mirror image, so a bound far from zero still yields values
    that differ and a range that contains zero yields both signs;
  - * / *: [-1, 1) of the UNBOUNDED-REACH of *SIZE*.
A real range draws without raising *SIZE*, so it neither needs nor inflates the
size other generators see.  A bound or width beyond double-float range cannot be
drawn near and is refused as :RANGE-TOO-WIDE."
  (flet ((one-sided-reach (bound)
           ;; Exact, since doubling a float bound near its format's limit overflows.
           ;; SCALED-REAL-GENERATOR then limits the reach to the headroom left.
           (lambda () (one-sided-reach (rational (max (abs bound) *size*)))))
         (too-wide (reason)
           (error 'generator-unavailable :spec spec :kind :range-too-wide :reason reason))
         (shrinkable (source)
           (make-shrinking-number-generator (lambda () (generate source))
                                            (unless (eq lower '*) lower)
                                            (unless (eq upper '*) upper))))
    (dolist (bound (list lower upper))
      (when (and (realp bound) (> (abs bound) most-positive-double-float))
        (too-wide "a bound of the range is beyond double-float range, so no float lies near it")))
    (cond
      ((and (eq lower '*) (eq upper '*))
       (shrinkable (scaled-real-generator 0 (lambda () (unbounded-reach *size*)) :symmetric-p t)))
      ((eq upper '*)
       (shrinkable (scaled-real-generator lower (one-sided-reach lower) :minimum lower)))
      ((eq lower '*)
       (shrinkable (scaled-real-generator upper (one-sided-reach upper)
                                          :direction -1 :maximum upper)))
      ((= lower upper)
       lower)
      (t
       (shrinkable (scaled-real-generator lower (range-width lower upper spec)
                                          :minimum lower :maximum upper))))))

(defmethod spec-generator ((spec type-spec) context)
  (declare (ignore context))
  (type-specifier-generator (type-spec-type-specifier spec) spec))

(defun infinite-bound-p (bound)
  "Return true when BOUND is an infinite float."
  (and (floatp bound) (> (abs bound) most-positive-long-float)))

(defun inward-infinite-bound (minimum maximum)
  "Return a positive infinite lower bound or a negative infinite upper bound."
  (cond ((and (infinite-bound-p minimum) (plusp minimum)) minimum)
        ((and (infinite-bound-p maximum) (minusp maximum)) maximum)))

(defun empty-type-interval-p (minimum maximum)
  "Return true if the bounds exclude every real number before type and format constraints."
  (let ((low (interval-endpoint minimum))
        (high (interval-endpoint maximum)))
    (and (realp low) (realp high)
         (or (> low high)
             (and (= low high) (or (consp minimum) (consp maximum)))))))

(defun generation-interval (base-type minimum maximum)
  "Return the inclusive generation bounds and a third value true for an empty interval."
  (let ((inward (inward-infinite-bound minimum maximum)))
    (cond
      ((and (realp minimum) (realp maximum) (> minimum maximum))
       (values nil nil t))
      (inward
       (if (eq base-type 'integer)
           (values nil nil t)
           (values inward inward)))
      (t
       (flet ((endpoint (bound round)
                (cond ((or (eq bound :unbounded) (infinite-bound-p bound)) :unbounded)
                      ((eq base-type 'integer) (funcall round bound))
                      (t bound))))
         (let ((low (endpoint minimum #'ceiling))
               (high (endpoint maximum #'floor)))
           (values low high (empty-type-interval-p low high))))))))

(defun bounded-fixnum-generator (lower upper spec)
  "Draw from the intersection with FIXNUM without widening the size of other arguments.

A range with one bound draws as a ONE-SIDED-INTEGER-GENERATOR, from a span that
does not follow CHECK-IT:*SIZE* and with a reach that stays among the fixnums."
  (multiple-value-bind (start end) (relative-numeric-bounds lower upper)
    (let ((minimum (max start most-negative-fixnum))
          (maximum (min end most-positive-fixnum)))
      (flet ((one-sided (bound direction declared)
               (make-instance 'one-sided-integer-generator
                              :bound bound :direction direction
                              :span (max (abs declared) +default-type-size+)
                              :limit (- maximum minimum))))
        (cond
          ((> minimum maximum)
           (error 'generator-unavailable :spec spec :kind :empty-domain
                  :reason "no fixnum lies between the range's endpoints"))
          ((= minimum maximum) minimum)
          ((not (or lower upper))
           (make-instance 'zero-centred-integer-generator :span +default-type-size+))
          ((and lower (null upper)) (one-sided minimum 1 lower))
          ((and upper (null lower)) (one-sided maximum -1 upper))
          (t
           (make-instance 'widened-generator
                          :minimum-size (max (abs minimum) (abs maximum))
                          :mapping #'identity
                          :sub-generators (list (make-instance 'int-generator
                                                               :lower-limit minimum
                                                               :upper-limit maximum)))))))))

(defun bounded-float-generator (base-type minimum maximum spec)
  "Resolve infinite endpoints, then draw within the finite portion of a float interval."
  (when (empty-type-interval-p minimum maximum)
    (error 'generator-unavailable :spec spec :kind :empty-domain
           :reason "the floating-point interval is empty"))
  (let ((inward (inward-infinite-bound (interval-endpoint minimum) (interval-endpoint maximum))))
    (cond
      ((and inward (typep inward base-type)) inward)
      (inward
       (error 'generator-unavailable :spec spec :kind :range-too-wide
              :reason "the interval requires a non-finite value of its float type"))
      (t
       (float-range-generator base-type
                              (if (infinite-bound-p minimum) :unbounded minimum)
                              (if (infinite-bound-p maximum) :unbounded maximum)
                              spec)))))

(defun bounded-generator (base-type minimum maximum spec)
  "Return a generator for BASE-TYPE between MINIMUM and MAXIMUM."
  (when (float-type-p base-type)
    (return-from bounded-generator (bounded-float-generator base-type minimum maximum spec)))
  (multiple-value-bind (low high empty-p)
      (generation-interval (if (eq base-type 'fixnum) 'integer base-type) minimum maximum)
    (when empty-p
      (error 'generator-unavailable :spec spec :kind :empty-domain
             :reason "no value of the base type lies between the range's endpoints"))
    (let ((lower (unless (eq low :unbounded) low))
          (upper (unless (eq high :unbounded) high)))
      (case base-type
        (integer
         (cond ((and (null lower) (null upper))
                (make-instance 'zero-centred-integer-generator))
               ((null upper)
                (make-instance 'one-sided-integer-generator :bound lower :direction 1))
               ((null lower)
                (make-instance 'one-sided-integer-generator :bound upper :direction -1))
               (t
                ;; Check-it clamps both finite bounds to *SIZE*.
                (setf *required-size* (max *required-size* (abs lower) (abs upper)))
                (make-instance 'int-generator :lower-limit lower :upper-limit upper))))
        (real
         (if (infinite-bound-p lower)
             lower
             (real-range-generator (or lower '*) (or upper '*) spec)))
        (fixnum (bounded-fixnum-generator lower upper spec))
        (rational
         (when (infinite-bound-p lower)
           (error 'generator-unavailable :spec spec :kind :empty-domain
                  :reason "no rational can reach the infinite endpoint"))
         (rational-range-generator lower upper spec))
        (t (error 'generator-unavailable :spec spec :kind :unsupported-type
                  :reason (format nil "~S cannot carry a numeric range" base-type)))))))

(defmethod spec-generator ((spec range-spec) context)
  (declare (ignore context))
  (bounded-generator (or (range-spec-base-type spec) 'real)
                     (range-spec-minimum spec)
                     (range-spec-maximum spec)
                     spec))

(defmethod spec-generator ((spec member-spec) context)
  (declare (ignore context))
  (let ((values (member-spec-values spec)))
    (cond
      ((null values)
       (error 'generator-unavailable :spec spec :kind :empty-domain
                                    :reason "an empty MEMBER admits nothing"))
      ;; CHECK-IT:COMPUTE-WEIGHTS divides by (1- LEN), so a single-valued
      ;; MEMBER would signal a floating point error inside check-it rather
      ;; than generating its one admissible value. check-it's GENERATE treats
      ;; a non-generator as a constant, so returning the value directly is
      ;; equivalent to wrapping it and skips the weighting machinery entirely.
      ((null (rest values)) (first values))
      (t (make-instance 'or-generator :sub-generators (copy-list values))))))

(defmethod spec-generator ((spec or-spec) context)
  (let ((children (or-spec-children spec)))
    (cond
      ((null children)
       (error 'generator-unavailable :spec spec :kind :empty-domain
                                    :reason "an empty OR admits nothing"))
      ;; A single child needs no weighted choice, and check-it's
      ;; COMPUTE-WEIGHTS divides by zero when asked to choose among one
      ;; generator, so return it directly rather than wrapping it.
      ((null (rest children))
       (with-declaration-steps (:or 0) (spec-generator (first children) context)))
      (t (make-instance 'or-generator
                        :sub-generators (loop for child in children
                                              for index from 0
                                              collect (with-declaration-steps (:or index)
                                                        (spec-generator child context))))))))

(defmethod spec-generator ((spec nullable-spec) context)
  (make-instance 'or-generator
                 :sub-generators
                 (list nil (spec-generator (nullable-spec-inner-spec spec) context))))

(defmethod spec-generator ((spec tuple-spec) context)
  ;; A run's argument schema is a tuple at the root; its positions are then the
  ;; property's arguments, and the path names them as (:ARGS NAME).
  (let ((names (and (null *declaration-path*) *argument-names*)))
    (make-instance 'tuple-generator
                   :sub-generators
                   (loop for child in (tuple-spec-element-specs spec)
                         for index from 0
                         collect (if names
                                     (with-declaration-steps (:args (nth index names))
                                       (spec-generator child context))
                                     (with-declaration-steps (index)
                                       (spec-generator child context)))))))

(defun collection-constrained-p (spec)
  "Return true when SPEC declares a length or uniqueness constraint."
  (or (plusp (collection-spec-min-length spec))
      (not (eq :unbounded (collection-spec-max-length spec)))
      (collection-spec-unique-p spec)))

(defparameter *enumeration-limit* 1000
  "Largest finite element domain ENUMERABLE-VALUES materializes for UNIQUE.")

(defun integer-range-bounds (spec)
  "Return LOW, HIGH and FINITE-P for an integer range. NIL bounds denote an empty domain."
  (multiple-value-bind (base minimum maximum)
      (etypecase spec
        (range-spec (values (range-spec-base-type spec)
                            (range-spec-minimum spec)
                            (range-spec-maximum spec)))
        (type-spec (compound-numeric-interval (type-spec-type-specifier spec))))
    (when (eq base 'integer)
      (multiple-value-bind (low high empty-p) (generation-interval 'integer minimum maximum)
        (cond (empty-p (values nil nil t))
              ((and (integerp low) (integerp high)) (values low high t)))))))

(defun enumerate-integer-range (spec)
  "Return the complete integer interval when it fits the enumeration limit."
  (multiple-value-bind (low high finite-p) (integer-range-bounds spec)
    (cond ((not finite-p) (values nil nil))
          ((null low) (values nil t))
          ((<= (- high low) *enumeration-limit*)
           (values (loop for value from low to high collect value) t))
          (t (values nil nil)))))

(defgeneric enumerable-values (spec context)
  (:documentation "Return (VALUES VALUES ENUMERABLE-P) for SPEC.

VALUES is a finite list of admitted values and ENUMERABLE-P says whether that
list covers the generator's domain. An empty domain is (VALUES NIL T).

UNIQUE generation draws distinct elements from this list; a spec without a finite
enumeration refuses UNIQUE rather than retrying collisions forever through
check-it's guard generator, which recurses with no depth limit.")
  (:method ((spec spec) context)
    (declare (ignore context))
    (values nil nil)))

(defmethod enumerable-values ((spec member-spec) context)
  (declare (ignore context))
  (values (remove-duplicates (copy-list (member-spec-values spec)) :test #'eql) t))

(defmethod enumerable-values ((spec type-spec) context)
  (declare (ignore context))
  (let ((type (type-spec-type-specifier spec)))
    (case type
      ((null) (values (list nil) t))
      ((boolean) (values (list t nil) t))
      ((keyword symbol) (values (copy-list (default-symbol-values type)) t))
      (t (enumerate-integer-range spec)))))

(defmethod enumerable-values ((spec nullable-spec) context)
  (multiple-value-bind (inner enumerable-p)
      (enumerable-values (nullable-spec-inner-spec spec) context)
    (if (not enumerable-p)
        (values nil nil)
        ;; ADJOIN rather than CONS: a boolean or member inner domain already holds
        ;; NIL, and an EQL-duplicated domain would overstate the finite size and let
        ;; UNIQUE draw a repeated NIL.
        (values (adjoin nil (copy-list inner) :test #'eql) t))))

(defmethod enumerable-values ((spec range-spec) context)
  (declare (ignore context))
  (enumerate-integer-range spec))

(defmethod enumerable-values ((spec or-spec) context)
  (let ((values nil))
    (dolist (child (or-spec-children spec))
      (multiple-value-bind (child-values child-p) (enumerable-values child context)
        (unless child-p (return-from enumerable-values (values nil nil)))
        (setf values (union values child-values :test #'eql))))
    (values values t)))

(defmethod enumerable-values ((spec reference-spec) context)
  "Resolve a named spec so a finite domain reached by name stays enumerable.

Without this, (list-of id :unique t) for (defspec id (member 1 2 3)) refused
generation even though the target is one of the enumerable domains."
  (let ((target (reference-spec-target spec))
        (registry (context-registry context)))
    (when (member target *reference-trail*)
      (error 'generator-unavailable
             :spec spec :kind :recursive-spec
             :reason "recursive specs have no finite element enumeration"))
    (let ((resolved (resolve-spec target registry))
          (*reference-trail* (cons target *reference-trail*)))
      ;; A custom generator owns the distribution; enumerating the target's
      ;; underlying node would silently replace it.
      (unless (spec-generator-name resolved)
        (enumerable-values resolved context)))))

(defgeneric finite-integer-range (spec context)
  (:documentation "Return (values MINIMUM MAXIMUM) when SPEC admits a finite integer interval.")
  (:method ((spec spec) context)
    (declare (ignore context))
    nil))

(defmethod finite-integer-range ((spec range-spec) context)
  (declare (ignore context))
  (multiple-value-bind (low high) (integer-range-bounds spec)
    ;; ENUMERABLE-VALUES reports empty domains explicitly.
    (when low (values low high))))

(defmethod finite-integer-range ((spec type-spec) context)
  (declare (ignore context))
  (multiple-value-bind (low high) (integer-range-bounds spec)
    (when low (values low high))))

(defmethod finite-integer-range ((spec reference-spec) context)
  (let ((target (reference-spec-target spec))
        (registry (context-registry context)))
    (when (member target *reference-trail*)
      (error 'generator-unavailable
             :spec spec :kind :recursive-spec
             :reason "recursive specs have no finite integer range"))
    (let ((resolved (resolve-spec target registry))
          (*reference-trail* (cons target *reference-trail*)))
      (unless (spec-generator-name resolved)
        (finite-integer-range resolved context)))))

(defun shuffle-list (sequence)
  "Return a fresh copy of SEQUENCE in random order (Fisher-Yates)."
  (let ((copy (copy-seq (coerce sequence 'vector))))
    (loop for index from (1- (length copy)) downto 1
          for other = (random (1+ index))
          do (rotatef (aref copy index) (aref copy other)))
    (coerce copy 'list)))

(defun sample-distinct-integers (minimum maximum count)
  "Return COUNT distinct integers from the inclusive interval [MINIMUM, MAXIMUM].

Partial Fisher-Yates over a sparse swap map: only COUNT entries are touched, so
a range wider than *ENUMERATION-LIMIT* is sampled without materializing it, and
each draw removes the chosen value from the remaining pool."
  (let* ((width (1+ (- maximum minimum)))
         (take (min count width))
         (swaps (make-hash-table :test #'eql))
         (result nil))
    (loop for index from 0 below take
          for candidate = (+ index (random (- width index)))
          for chosen = (gethash candidate swaps candidate)
          for current = (gethash index swaps index)
          do (push (+ minimum chosen) result)
             (setf (gethash index swaps) chosen
                   (gethash candidate swaps) current))
    result))

(defun eql-duplicates-p (items)
  "Return true when ITEMS contains two EQL values."
  (let ((seen (make-hash-table :test #'eql)))
    (loop for index from 0 below (length items)
          for item = (elt items index)
          when (nth-value 1 (gethash item seen)) return t
          do (setf (gethash item seen) t)
          finally (return nil))))

(defun draw-collection-count (minimum maximum &optional (size *list-size*))
  "Draw an element or entry count from [MINIMUM, MAXIMUM], at most SIZE above MINIMUM.

MAXIMUM may be :UNBOUNDED.  SIZE is the allowance an unconstrained list draws its
length from: collections and maps both pass CHECK-IT:*LIST-SIZE*, never
CHECK-IT:*SIZE*, which a run raises to its widest numeric bound.  It is counted
from MINIMUM rather than from zero, so a minimum at or above SIZE still leaves
room for longer values; using SIZE as a ceiling that the minimum overrode gave
every value exactly the minimum length (issue #82)."
  (let ((upper (if (eq maximum :unbounded)
                   (+ minimum size)
                   (min maximum (+ minimum size)))))
    (if (>= upper minimum)
        (+ minimum (random (1+ (- upper minimum))))
        minimum)))

(defclass bounded-collection-generator (generator)
  ((element-generator :initarg :element-generator
                      :reader bounded-generator-element-generator
                      :documentation "Function of no arguments returning a
fresh element generator.")
   (element-validator :initarg :element-validator
                      :reader bounded-generator-element-validator
                      :documentation "Predicate each element must satisfy.")
   (element-probe :initarg :element-probe
                  :initform nil
                  :reader bounded-generator-element-probe
                  :documentation "Eagerly compiled element generator, kept only to
report whether element-wise shrinking is possible.")
   (min-length :initarg :min-length :reader bounded-generator-min-length)
   (max-length :initarg :max-length :reader bounded-generator-max-length)
   (unique-p :initarg :unique-p :reader bounded-generator-unique-p)
   (vector-p :initarg :vector-p :reader bounded-generator-vector-p)
   (enumerated :initarg :enumerated :initform nil :reader bounded-generator-enumerated
               :documentation "Finite element domain as a vector when UNIQUE-P, else NIL.
A present but empty vector means the domain is empty, which is different from
having no finite domain at all.")
   (distinct-range :initarg :distinct-range :initform nil
                   :reader bounded-generator-distinct-range
                   :documentation "Inclusive integer bounds when UNIQUE-P samples a range
too wide to materialize, else NIL.")
   (children :initform nil :accessor bounded-generator-children
             :documentation "Element generators of the current draw, for element-wise shrinking."))
  (:documentation "Generate a bounded, optionally UNIQUE collection and shrink within the range."))

(defun bounded-candidate (generator list)
  "Build a collection of GENERATOR's representation from LIST."
  (if (bounded-generator-vector-p generator)
      (make-array (length list) :initial-contents list)
      list))

(defun bounded-generator-domain-size (generator)
  "Return the finite UNIQUE domain size of GENERATOR, or NIL when it draws elements.

Generation truncates a requested length to this size, so capability reporting and
removal shrinking both need it.  An empty enumerated domain is present, so it
reports 0 rather than falling through to the element generators."
  (let ((enumerated (bounded-generator-enumerated generator)))
    (if enumerated
        (length enumerated)
        (let ((range (bounded-generator-distinct-range generator)))
          (and range (1+ (- (cdr range) (car range))))))))

(defmethod generate ((generator bounded-collection-generator))
  "Draw a collection whose length comes from CHECK-IT:*LIST-SIZE*, as an unconstrained list's does.

The length must not come from CHECK-IT:*SIZE*: a run raises *SIZE* to the
widest numeric bound among all its arguments, so a (RANGE INTEGER 0 1000)
element -- or a neighbouring argument's range -- stretched a :MIN-LENGTH list to
hundreds of elements and spent the generation budget on them (specification §9:
a collection's length is drawn from the ordinary size, never borrowed from a
range's width).  Elements are drawn with *LIST-SIZE* decayed by
*LIST-SIZE-DECAY*, as CHECK-IT:LIST-GENERATOR does, so nested lists shrink."
  (let ((count (draw-collection-count (bounded-generator-min-length generator)
                                      (bounded-generator-max-length generator)
                                      *list-size*))
        (enumerated (bounded-generator-enumerated generator))
        (distinct-range (bounded-generator-distinct-range generator)))
    (cond
      (distinct-range
       (setf (bounded-generator-children generator) nil
             (cached-value generator)
             (bounded-candidate generator
                                (sample-distinct-integers (car distinct-range)
                                                          (cdr distinct-range)
                                                          count))))
      (enumerated
       (let* ((pool (shuffle-list enumerated))
              (items (subseq pool 0 (min count (length pool)))))
         (setf (bounded-generator-children generator) nil
               (cached-value generator) (bounded-candidate generator items))))
      (t
       (let ((children nil)
             (items nil)
             (*list-size* (floor (* *list-size* *list-size-decay*))))
         (loop repeat count
               do (let ((child (funcall (bounded-generator-element-generator generator))))
                    (push child children)
                    (push (generate child) items)))
         (setf (bounded-generator-children generator) (nreverse children)
               (cached-value generator)
               (bounded-candidate generator (nreverse items))))))))

(defmethod shrink ((generator bounded-collection-generator) test)
  "Shrink length-wise while MIN-LENGTH holds, then element-wise within the constraints."
  (let ((minimum (bounded-generator-min-length generator))
        (unique (bounded-generator-unique-p generator)))
    (labels ((items () (cached-value generator))
             (build (list) (bounded-candidate generator list))
             (element-wise ()
               (let ((validator (bounded-generator-element-validator generator)))
                 (loop for index from 0 below (length (items))
                       for child in (bounded-generator-children generator)
                       when (typep child 'generator)
                         do (shrink child
                                    (lambda (value)
                                      ;; Some check-it shrinkers return an untested
                                      ;; transformed value.  Only a value the callback
                                      ;; observed -- valid and still failing -- may
                                      ;; replace this element.
                                      (with-native-candidate
                                        (if (and validator (not (funcall validator value)))
                                            t
                                            (let ((candidate (copy-seq (items))))
                                              (setf (elt candidate index) value)
                                              (if (or (and unique (eql-duplicates-p candidate))
                                                      (funcall test (build candidate)))
                                                  t
                                                  (progn
                                                    (setf (elt (items) index) value)
                                                    nil))))))))
                 (items)))
             (remove-wise ()
               (loop for index from 0 below (length (items))
                     when (> (length (items)) minimum)
                       do (let* ((head (subseq (items) 0 index))
                                 (tail (subseq (items) (1+ index)))
                                 (shrunk (build (concatenate (if (bounded-generator-vector-p
                                                                  generator)
                                                                 'vector 'list)
                                                             head tail))))
                            (unless (funcall test shrunk)
                              (setf (cached-value generator) shrunk)
                              (let ((children (bounded-generator-children generator)))
                                (when children
                                  (setf (bounded-generator-children generator)
                                        (append (subseq children 0 index)
                                                (subseq children (1+ index))))))
                              (return-from remove-wise t))))
               nil))
      (cond ((zerop (length (items))) (items))
            ((and (> (length (items)) minimum) (remove-wise)) (shrink generator test))
            (t (element-wise))))))

(defun effective-generator-name (spec context &key (include-composites t))
  "Return the custom generator SPEC names, following references and enumerable
composites, or NIL. With INCLUDE-COMPOSITES false, follow only aliases.

A custom generator owns how its values are drawn, so UNIQUE refuses a domain
whose values it would otherwise have to enumerate instead.  The traversal mirrors
ENUMERABLE-VALUES: a custom generator nested in a NULLABLE or OR node owns that
node's distribution too, and enumerating the node's underlying member or boolean
domain would silently replace it."
  (or (spec-generator-name spec)
      (typecase spec
        (reference-spec
         (let ((target (reference-spec-target spec)))
           (unless (member target *reference-trail*)
             (let ((*reference-trail* (cons target *reference-trail*)))
               (effective-generator-name (resolve-spec target (context-registry context))
                                         context :include-composites include-composites)))))
        (nullable-spec
         (when include-composites
           (effective-generator-name (nullable-spec-inner-spec spec) context)))
        (or-spec
         (when include-composites
           (some (lambda (child) (effective-generator-name child context))
                 (or-spec-children spec)))))))

(defun default-collection-generator (vector-p)
  "Draw bounded lists or vectors of small integers with ordinary collection shrinking."
  (make-instance 'bounded-collection-generator
                 :element-generator #'default-fixnum-generator
                 :element-validator nil
                 :min-length 0
                 :max-length 8
                 :unique-p nil
                 :vector-p vector-p))

(defun compile-collection-generator (spec context vector-p)
  "Compile a generator for the bounded collection SPEC."
  (let ((element (collection-spec-element-spec spec))
        (minimum (collection-spec-min-length spec))
        (maximum (collection-spec-max-length spec))
        (unique (collection-spec-unique-p spec)))
    (when (eql maximum 0)
      ;; No element can be drawn, so the element spec need not compile or
      ;; enumerate: the empty collection is the only admissible value.
      (return-from compile-collection-generator
        (make-instance 'bounded-collection-generator
                       :element-generator (lambda () nil)
                       :element-validator nil
                       :element-probe nil
                       :min-length 0
                       :max-length 0
                       :unique-p unique
                       :vector-p vector-p
                       :enumerated nil
                       :distinct-range nil)))
    (when (and unique (effective-generator-name element context))
      (error 'generator-unavailable
             :spec spec :kind :unique-domain
             :reason "UNIQUE cannot enumerate a spec whose custom generator owns its distribution"))
    (let ((probe nil)
          (enumerated nil)
          (distinct-range nil))
      (when unique
        (multiple-value-bind (range-minimum range-maximum)
            (finite-integer-range element context)
          (if range-minimum
              ;; A finite integer range samples without materializing, so its
              ;; width is not capped by *ENUMERATION-LIMIT*.
              (let ((width (1+ (- range-maximum range-minimum))))
                (when (< width minimum)
                  (error 'generator-unavailable
                         :spec spec :kind :empty-domain
                         :reason (format nil "UNIQUE admits ~D values, fewer than MIN-LENGTH ~D"
                                         width minimum)))
                (setf distinct-range (cons range-minimum range-maximum)))
              (multiple-value-bind (values enumerable-p) (enumerable-values element context)
                (unless enumerable-p
                  (error 'generator-unavailable
                         :spec spec :kind :unique-domain
                         :reason "UNIQUE needs a finite element domain to draw distinct values"))
                (when (> (length values) *enumeration-limit*)
                  (error 'generator-unavailable
                         :spec spec :kind :unique-domain
                         :reason (format nil "UNIQUE domain has ~D values, more than the ~D ~
                                              the enumeration limit allows"
                                         (length values) *enumeration-limit*)))
                (when (< (length values) minimum)
                  (error 'generator-unavailable
                         :spec spec :kind :empty-domain
                         :reason (format nil "UNIQUE admits ~D values, fewer than MIN-LENGTH ~D"
                                         (length values) minimum)))
                ;; A vector keeps an empty domain distinct from "no domain": the
                ;; empty collection is then the one admissible value of a
                ;; MIN-LENGTH 0 collection.
                (setf enumerated (coerce values 'vector))))))
      ;; A UNIQUE collection draws from its domain, keeps no element generators
      ;; and reports shrinking from the domain size, so the eager probe would only
      ;; raise *REQUIRED-SIZE* to the element range's width and make GENERATE try
      ;; to build a collection that wide.
      (unless unique
        (setf probe (with-declaration-steps (:element) (spec-generator element context))))
      (setf *required-size* (max *required-size* minimum))
      (make-instance 'bounded-collection-generator
                     :element-generator (deferred-generator element context :element)
                     :element-probe probe
                     :element-validator (compile-validator element :context context)
                     :min-length minimum
                     :max-length maximum
                     :unique-p unique
                     :vector-p vector-p
                     :enumerated enumerated
                     :distinct-range distinct-range))))

(defmethod spec-generator ((spec list-of-spec) context)
  (if (collection-constrained-p spec)
      (compile-collection-generator spec context nil)
      (let ((element (collection-spec-element-spec spec)))
        ;; Compile the element once, eagerly, purely so its bounds reach
        ;; *REQUIRED-SIZE* while COMPILE-SPEC-GENERATOR's binding is still in
        ;; effect -- the value itself is discarded. check-it still needs a fresh
        ;; generator per element for element-wise shrinking, which the closure
        ;; below provides; it calls the generator function once per element per
        ;; draw.
        (with-declaration-steps (:element) (spec-generator element context))
        (make-instance 'list-generator
                       :generator-function (deferred-generator element context :element)))))

(defmethod spec-generator ((spec vector-of-spec) context)
  (if (collection-constrained-p spec)
      (compile-collection-generator spec context t)
      (let ((element (collection-spec-element-spec spec)))
        ;; See LIST-OF-SPEC's method: the eager call below exists only to raise
        ;; *REQUIRED-SIZE*; the closure still supplies a fresh generator per
        ;; element.
        (with-declaration-steps (:element) (spec-generator element context))
        (make-instance 'mapped-generator
                       :mapping (lambda (items) (coerce items 'vector))
                       :sub-generators
                       (list (make-instance 'list-generator
                                            :generator-function
                                            (deferred-generator element context
                                                                :element)))))))

(defparameter *map-key-rejection-limit* 8
  "Consecutive rejected key draws after which a map holding MIN-COUNT keys stops.

The first draw for a slot counts, so a slot makes at most this many draws once
MIN-COUNT is met.  Below MIN-COUNT the slot keeps redrawing until the request's
candidate budget runs out instead.")

(defstruct (map-entry
             (:constructor make-map-entry (key value key-child value-child)))
  "One generated map entry and the generators that produced it.
KEY-CHILD is NIL for a key sampled from a finite domain, which has no generator
to shrink with."
  key value key-child value-child)

(defclass map-value-generator (generator)
  ((key-spec :initarg :key-spec :reader map-generator-key-spec
             :documentation "Key spec, named when a key redraw's reservation is denied.")
   (key-path :initarg :key-path :initform '(:value :map-key)
             :reader map-generator-key-path
             :documentation "Declaration path a denied key-redraw reservation reports.")
   (key-test :initarg :key-test :reader map-generator-key-test
             :documentation "Canonical keyword naming the key comparison.")
   (key-cycle-test :initarg :key-cycle-test :initform nil :reader map-generator-key-cycle-test
                   :documentation "Structural test under which circular alist keys are refused.
NIL when the map does not restrict key cycles.")
   (min-count :initarg :min-count :reader map-generator-min-count)
   (max-count :initarg :max-count :reader map-generator-max-count)
   (key-generator :initarg :key-generator :initform nil :reader map-generator-key-generator
                  :documentation "Function of no arguments returning a fresh key generator,
or NIL when keys are sampled from ENUMERATED or DISTINCT-RANGE.")
   (value-generator :initarg :value-generator :initform nil
                    :reader map-generator-value-generator
                    :documentation "Function of no arguments returning a fresh value generator.")
   (key-validator :initarg :key-validator :initform nil :reader map-generator-key-validator)
   (value-validator :initarg :value-validator :initform nil
                    :reader map-generator-value-validator)
   (key-probe :initarg :key-probe :initform nil :reader map-generator-key-probe
              :documentation "Eagerly compiled key generator, kept only to report whether
key-wise shrinking is possible.")
   (value-probe :initarg :value-probe :initform nil :reader map-generator-value-probe
                :documentation "Eagerly compiled value generator, kept for the same report.")
   (enumerated :initarg :enumerated :initform nil :reader map-generator-enumerated
               :documentation "Finite key domain as a vector already distinct under the key
test, or NIL.  A present but empty vector is an empty domain.")
   (distinct-range :initarg :distinct-range :initform nil
                   :reader map-generator-distinct-range
                   :documentation "Inclusive integer key bounds sampled without
materializing them, or NIL.")
   (entries :initform nil :accessor map-generator-entries
            :documentation "MAP-ENTRY list of the current draw, in insertion order."))
  (:documentation "Generate a homogeneous map and shrink it within its count bounds.

Subclasses only encode entries into their representation; key selection, the
budget accounting of key redraws and shrinking are shared."))

(defclass alist-map-generator (map-value-generator)
  ()
  (:documentation "Generate fresh alists whose keys are distinct under the declared test."))

(defclass hash-table-map-generator (map-value-generator)
  ()
  (:documentation "Generate fresh hash tables that use the declared key test."))

(defgeneric encode-map-entries (generator entries)
  (:documentation "Return ENTRIES, a MAP-ENTRY list, as a fresh value of GENERATOR's
representation.  Only the container is fresh: keys and values are the objects the
child generators returned."))

(defmethod encode-map-entries ((generator alist-map-generator) entries)
  (loop for entry in entries
        collect (cons (map-entry-key entry) (map-entry-value entry))))

(defmethod encode-map-entries ((generator hash-table-map-generator) entries)
  (let ((table (make-hash-table :test (key-test-name (map-generator-key-test generator)))))
    (dolist (entry entries table)
      (setf (gethash (map-entry-key entry) table) (map-entry-value entry)))))

(defun map-generator-domain-size (generator)
  "Return the finite key domain size of GENERATOR, or NIL when it draws keys."
  (let ((enumerated (map-generator-enumerated generator)))
    (if enumerated
        (length enumerated)
        (let ((range (map-generator-distinct-range generator)))
          (and range (1+ (- (cdr range) (car range))))))))

(defun draw-distinct-keys (generator count)
  "Draw up to COUNT keys distinct under the key test, as (KEY . KEY-CHILD) pairs.

The first draw for each slot is free.  Every redraw first reserves one candidate
from the active generation request and records a rejection for a duplicate or
structurally cyclic key, so REJECTIONS never exceeds ATTEMPTS.  Below MIN-COUNT
a slot keeps redrawing until the reservation signals GENERATION-BUDGET-EXHAUSTED.

Once MIN-COUNT keys are placed every further key is optional.  A slot gives up
after *MAP-KEY-REJECTION-LIMIT* consecutive rejected draws, or when no candidate
remains -- asked without reserving -- and the whole draw of the slot, its first
draw included, runs under CALL-DECLINING-ON-EXHAUSTION, so a bounded filter
inside the key spec that finds the budget spent stops the map with the keys it
has instead of exhausting the request (issue #83).

Keys must be distinct, so the ambient size is widened by four times the number of keys
wanted, added to it, so a range whose lower bound already sits at the ambient size still
has room; values keep the ambient size."
  (let ((seen (make-hash-table :test (key-test-name (map-generator-key-test generator))))
        (minimum (map-generator-min-count generator))
        (key-cycle-test (map-generator-key-cycle-test generator))
        (placed nil)
        (placed-count 0)
        (*size* (+ *size* (* 4 count))))
    (block drawing
      (loop while (< placed-count count)
            do (let ((optional-p (>= placed-count minimum)))
                 (flet ((place-one ()
                          (let ((rejected-draws 0))
                            (loop
                              (let ((redraw-p (plusp rejected-draws)))
                                (when redraw-p
                                  (when (and optional-p
                                             (or (>= rejected-draws *map-key-rejection-limit*)
                                                 (not (generation-candidate-available-p))))
                                    (return-from drawing))
                                  (reserve-generation-candidate
                                   (map-generator-key-path generator)
                                   (map-generator-key-spec generator)))
                                (let* ((child (funcall (map-generator-key-generator generator)))
                                       (key (generate child)))
                                  (if (or (key-contains-cycle-p key key-cycle-test)
                                          (nth-value 1 (gethash key seen)))
                                      (progn (when redraw-p (record-generation-rejection))
                                             (incf rejected-draws))
                                      (progn (setf (gethash key seen) t)
                                             (push (cons key child) placed)
                                             (incf placed-count)
                                             (return)))))))))
                   (if optional-p
                       (call-declining-on-exhaustion #'place-one
                                                     (lambda () (return-from drawing)))
                       (place-one))))))
    (nreverse placed)))

(defun draw-map-keys (generator count)
  "Return up to COUNT distinct keys for GENERATOR as (KEY . KEY-CHILD) pairs.
A key sampled from a finite domain has no KEY-CHILD."
  (let ((range (map-generator-distinct-range generator))
        (enumerated (map-generator-enumerated generator)))
    (cond
      (range
       (mapcar (lambda (key) (cons key nil))
               (sample-distinct-integers (car range) (cdr range) count)))
      (enumerated
       (let ((pool (shuffle-list enumerated)))
         (mapcar (lambda (key) (cons key nil))
                 (subseq pool 0 (min count (length pool))))))
      (t (draw-distinct-keys generator count)))))

(defmethod generate ((generator map-value-generator))
  "Draw a fresh map: an entry count, distinct keys, then one fresh value generator per key.

A draw outside every public boundary gets its own finite request, as a bounded
filter's does, so a key redraw always has a budget to reserve from."
  (flet ((draw ()
           (let* ((count (draw-collection-count (map-generator-min-count generator)
                                                (map-generator-max-count generator)
                                                *list-size*))
                  (entries
                    (loop for (key . key-child) in (draw-map-keys generator count)
                          collect (let ((value-child
                                          (funcall (map-generator-value-generator generator))))
                                    (make-map-entry key (generate value-child)
                                                    key-child value-child)))))
             (setf (map-generator-entries generator) entries
                   (cached-value generator) (encode-map-entries generator entries)))))
    (if *generation-request*
        (draw)
        (let ((*generation-request* (make-generation-request :planned 1)))
          (draw)))))

(defun map-child-generator (spec child side context)
  "Compile CHILD's generator, naming SIDE (\"key\" or \"value\") of SPEC when it has none."
  (handler-case (spec-generator child context)
    (generation-budget-exhausted (condition) (error condition))
    (generator-unavailable (condition)
      (error 'generator-unavailable
             :spec spec :kind (generator-unavailable-kind condition)
             :reason (format nil "the map ~A spec cannot be generated~@[: ~A~]"
                             side (generator-unavailable-reason condition))))))

(defun finite-key-domain (spec context key-cycle-test)
  "Return (VALUES ENUMERATED DISTINCT-RANGE) for SPEC's keys, both NIL when keys are drawn.

A custom generator owns its distribution, so a key spec that names one -- even
under a reference, NULLABLE or OR -- is drawn from it rather than enumerated:
ENUMERABLE-VALUES answers for a MEMBER node that carries a generator.  An
enumerated domain first excludes keys that are cyclic under KEY-CYCLE-TEST,
then deduplicates under the map's key test. A domain smaller than MIN-COUNT
is refused here, where its size is known exactly.

Under :EQ a finite integer range, or an enumerated domain holding a number or a
character, is not the complete key set: EQ distinguishes EQL copies of those
values, so their EQL-enumerated size is no bound.  Such keys are drawn instead,
and a map needing more distinct objects than the key generator returns ends in
GENERATION-BUDGET-EXHAUSTED, never in a claim that the spec is unsatisfiable."
  (let ((key-spec (map-spec-key-spec spec))
        (minimum (map-spec-min-count spec))
        (eq-p (eq (map-spec-key-test spec) :eq)))
    (flet ((refuse (size)
             (error 'generator-unavailable
                    :spec spec :kind :empty-domain
                    :reason (format nil "the key domain admits ~D distinct key~:P, fewer ~
                                         than MIN-COUNT ~D"
                                    size minimum))))
      (if (effective-generator-name key-spec context)
          (values nil nil)
          (multiple-value-bind (low high) (if eq-p
                                              (values nil nil)
                                              (finite-integer-range key-spec context))
            (if low
                (let ((width (1+ (- high low))))
                  (when (< width minimum) (refuse width))
                  (values nil (cons low high)))
                (multiple-value-bind (keys enumerable-p) (enumerable-values key-spec context)
                  (if (or (not enumerable-p)
                          (and eq-p (some (lambda (key) (or (numberp key) (characterp key)))
                                          keys)))
                      (values nil nil)
                      (let* ((admissible (if key-cycle-test
                                             (remove-if (lambda (key)
                                                          (key-contains-cycle-p key key-cycle-test))
                                                        keys)
                                             keys))
                             (distinct (remove-duplicates
                                        admissible
                                        :test (key-test-function (map-spec-key-test spec)))))
                        (when (< (length distinct) minimum) (refuse (length distinct)))
                        (values (coerce distinct 'vector) nil))))))))))

(defun compile-map-generator (spec context class)
  "Compile a generator for the homogeneous map SPEC as an instance of CLASS."
  (let* ((key-spec (map-spec-key-spec spec))
         (value-spec (map-spec-value-spec spec))
         (key-test (map-spec-key-test spec))
         (key-cycle-test (when (and (typep spec 'alist-of-spec)
                                    (member key-test '(:equal :equalp)))
                           key-test))
         (minimum (map-spec-min-count spec))
         (maximum (map-spec-max-count spec)))
    (flet ((build (&rest initargs)
             (apply #'make-instance class
                    :key-spec key-spec :key-test key-test :key-cycle-test key-cycle-test
                    :key-path (declaration-path :map-key)
                    :min-count minimum :max-count maximum initargs)))
      (if (eql maximum 0)
          ;; No entry can be drawn, so neither child need compile: the empty map
          ;; is the only admissible value.
          (build :enumerated (vector))
          (multiple-value-bind (enumerated distinct-range)
              (finite-key-domain spec context key-cycle-test)
            (let* ((sampled-p (or enumerated distinct-range))
                   ;; Compiling each drawn child once, eagerly, raises
                   ;; *REQUIRED-SIZE* to its bounds and refuses an ungeneratable
                   ;; child now.  A sampled key domain is not compiled: its range
                   ;; width would otherwise inflate *REQUIRED-SIZE*.
                   (key-probe (unless sampled-p
                                (with-declaration-steps (:map-key)
                                  (map-child-generator spec key-spec "key" context))))
                   (value-probe (with-declaration-steps (:map-value)
                                  (map-child-generator spec value-spec "value" context))))
              (setf *required-size* (max *required-size* minimum))
              (build :key-generator (unless sampled-p
                                      (deferred-generator key-spec context :map-key))
                     :value-generator (deferred-generator value-spec context :map-value)
                     :key-validator (compile-validator key-spec :context context)
                     :value-validator (compile-validator value-spec :context context)
                     :key-probe key-probe :value-probe value-probe
                     :enumerated enumerated :distinct-range distinct-range)))))))

(defun replace-nth (list index item)
  "Return a fresh copy of LIST with the element at INDEX replaced by ITEM."
  (loop for element in list
        for position from 0
        collect (if (= position index) item element)))

(defmethod shrink ((generator map-value-generator) test)
  "Remove entries while MIN-COUNT holds, then shrink each value, then each drawn key.

TEST returns NIL while a candidate still fails the property, so a candidate
replaces the current draw exactly when it is valid and still failing.  Some
check-it shrinkers return an untested transformed value, so only a value or key
the callback observed is kept. Values the child spec rejects and keys that are
cyclic under the structural test or collide are refused before the callback runs."
  (let ((minimum (map-generator-min-count generator))
        (key-cycle-test (map-generator-key-cycle-test generator))
        (same-key-p (key-test-function (map-generator-key-test generator))))
    (labels ((entries () (map-generator-entries generator))
             (try (entries)
               ;; Offer ENTRIES and adopt them when the property still fails.
               (let ((candidate (encode-map-entries generator entries)))
                 (if (funcall test candidate)
                     t
                     (progn (setf (map-generator-entries generator) entries
                                  (cached-value generator) candidate)
                            nil))))
             (remove-one ()
               (loop for index from 0 below (length (entries))
                     thereis (not (try (append (subseq (entries) 0 index)
                                               (subseq (entries) (1+ index)))))))
             (shrink-part (index child validator rebuild)
               ;; REBUILD returns the entry list with the new part, or NIL to refuse it.
               (shrink child
                       (lambda (part)
                         (with-native-candidate
                           (if (and validator (not (funcall validator part)))
                               t
                               (let ((entries (funcall rebuild index part)))
                                 (if entries (try entries) t))))))))
      (loop while (and (> (length (entries)) minimum) (remove-one)))
      (loop for index from 0 below (length (entries))
            for child = (map-entry-value-child (nth index (entries)))
            when (typep child 'generator)
              do (shrink-part index child (map-generator-value-validator generator)
                              (lambda (index value)
                                (let ((entry (copy-map-entry (nth index (entries)))))
                                  (setf (map-entry-value entry) value)
                                  (replace-nth (entries) index entry)))))
      (loop for index from 0 below (length (entries))
            for child = (map-entry-key-child (nth index (entries)))
            when (typep child 'generator)
              do (shrink-part index child (map-generator-key-validator generator)
                              (lambda (index key)
                                (let ((current (entries)))
                                  (unless (or (key-contains-cycle-p key key-cycle-test)
                                              (loop for other in current
                                                    for position from 0
                                                    thereis (and (/= position index)
                                                                 (funcall same-key-p key
                                                                          (map-entry-key other)))))
                                    (let ((entry (copy-map-entry (nth index current))))
                                      (setf (map-entry-key entry) key)
                                      (replace-nth current index entry)))))))
      (cached-value generator))))

(defmethod spec-generator ((spec alist-of-spec) context)
  (compile-map-generator spec context 'alist-map-generator))

(defmethod spec-generator ((spec hash-table-of-spec) context)
  (compile-map-generator spec context 'hash-table-map-generator))

(defmethod spec-generator ((spec reference-spec) context)
  (let ((target (reference-spec-target spec))
        (registry (context-registry context)))
    (when (member target *reference-trail*)
      (error 'generator-unavailable
             :spec spec :kind :recursive-spec
             :reason "recursive specs have no generator in this version"))
    (let ((resolved (resolve-spec target registry))
          (*reference-trail* (cons target *reference-trail*)))
      (spec-generator resolved context))))

(defun compile-spec-generator (spec context)
  "Return (values GENERATOR REQUIRED-SIZE) for SPEC.

REQUIRED-SIZE is what CHECK-IT:*SIZE* has to reach for the generator to respect
the bounds the spec asks for.  The caller binds it around GENERATE; returning it
rather than binding it here lets one binding cover a whole trial loop."
  (let ((*required-size* 0))
    (values (spec-generator spec context) *required-size*)))

(defun merge-base-type (current new spec)
  "Return the base type implied by both CURRENT and NEW, or :NO-BASE when none does.

The numeric fold is only an optimisation.  Related types keep the narrower one;
unrelated or merely overlapping types collapse to the sticky :NO-BASE state, so a
later conjunct cannot restart a fresh fold and hide the earlier conflict.  An AND
whose fold is :NO-BASE is left to declaration-order source selection and the
whole-AND filter."
  (cond ((null new)
         (error 'generator-unavailable :spec spec :kind :empty-domain
                :reason "a conjunct requires the empty type NIL"))
        ((eq current :no-base) :no-base)
        ((null current) new)
        ((eq current new) current)
        ((and (member current '(integer real)) (member new '(integer real))) 'integer)
        ((subtypep current new) current)
        ((subtypep new current) new)
        (t :no-base)))

(defun tighter-bound (current new stricter-p)
  "Choose the stricter bound, preferring exclusion when the endpoints coincide."
  (cond
    ((eq new :unbounded) current)
    ((eq current :unbounded) new)
    (t
     (let ((left (interval-endpoint current))
           (right (interval-endpoint new)))
       (if (or (funcall stricter-p right left)
               (and (= left right) (consp new)))
           new
           current)))))

(defun tighter-minimum (current new)
  "Return the greater of two lower bounds, treating :UNBOUNDED as no bound."
  (tighter-bound current new #'>))

(defun tighter-maximum (current new)
  "Return the lesser of two upper bounds, treating :UNBOUNDED as no bound."
  (tighter-bound current new #'<))

(defclass bounded-filter-generator (generator)
  ((sub-generator :initarg :sub-generator
                  :reader bounded-filter-sub-generator
                  :documentation "Generator the filter draws candidates from.")
   (filter :initarg :filter
           :reader bounded-filter-validator
           :documentation "Whole-AND validator every returned candidate must satisfy.")
   (spec :initarg :spec
         :reader bounded-filter-spec
         :documentation "The AND spec this filter enforces.")
   (path :initarg :path
         :initform nil
         :reader bounded-filter-path
         :documentation "Stable declaration path reported when the request is spent."))
  (:documentation "Draw from a source and keep only whole-AND valid candidates.

Unlike check-it's GUARD-GENERATOR this wrapper never recurses without a bound:
each candidate reservation comes from the active generation request, and a
request that runs out signals GENERATION-BUDGET-EXHAUSTED with its report.
Request budgets and counters live in that request, never on this reusable object.

A returned candidate satisfies the whole AND only when the predicates and
readers the validator calls honor the non-destructive contract (§73.5
\"validator non-destructiveness\"); this wrapper neither detects nor repairs a
validator that mutates its input."))

(defun draw-bounded-filter-value (generator)
  "Draw bounded whole-AND candidates, timing each native redraw independently."
  (loop
    (multiple-value-bind (candidate admitted)
        (with-native-shrink-draw
          (reserve-generation-candidate (bounded-filter-path generator)
                                        (bounded-filter-spec generator))
          (let ((candidate (generate (bounded-filter-sub-generator generator))))
            (values candidate (funcall (bounded-filter-validator generator) candidate))))
      (if admitted
          (return (setf (cached-value generator) candidate))
          (record-generation-rejection)))))

(defmethod generate ((generator bounded-filter-generator))
  "Reserve a candidate, draw once, and validate against the whole AND.

Reservation precedes the source call, so a source error propagates without
becoming a rejection.  The final permitted candidate may succeed; exhaustion is
signalled only when another reservation is required, and consumes no extra draw
or random number."
  (if *generation-request*
      (draw-bounded-filter-value generator)
      ;; A bare draw outside every public boundary still has a bounded request.
      (let ((*generation-request* (make-generation-request :planned 1)))
        (draw-bounded-filter-value generator))))

(defmethod shrink ((generator bounded-filter-generator) test)
  "Shrink the source, never adopting a candidate the whole AND rejects.

The delegated shrinker's return value is not evidence: some check-it shrinkers
return a transformed value they never presented to TEST.  A candidate may replace
the cached value only from this callback, and only when it passes the whole AND
and TEST accepts it as a reduction; otherwise the previous value stands.  The
whole-AND validator runs first, so a candidate it rejects never reaches TEST and
cannot make the target observe or record a candidate outside the AND.  Any fresh
draw a nested bounded filter makes here is charged to :SHRINKING."
  (with-generation-phase (:shrinking)
    (shrink (bounded-filter-sub-generator generator)
            (lambda (candidate)
              (with-native-candidate
                (cond
                  ((not (funcall (bounded-filter-validator generator) candidate)) t)
                  ((funcall test candidate) t)
                  (t (setf (cached-value generator) candidate) nil)))))
    (cached-value generator)))

(defmethod regenerate ((generator bounded-filter-generator))
  "Draw a fresh whole-AND valid candidate, charging the shrinking phase.

Unlike check-it's GUARD-GENERATOR delegation, regeneration validates before
returning, so a regenerated shrink candidate can never violate the AND.  A draw
the filter rejects is counted as a shrinking rejection as well as an attempt, or
the report would understate the work an exhaustion consumed."
  (with-generation-phase (:shrinking)
    (draw-bounded-filter-value generator)))

(defun fold-and-children (children context spec base-type minimum maximum leftovers)
  "Return (VALUES BASE-TYPE MINIMUM MAXIMUM LEFTOVERS), folding CHILDREN into the
accumulators of the same names.

A TYPE-SPEC or RANGE-SPEC child narrows BASE-TYPE/MINIMUM/MAXIMUM directly.  A
REFERENCE-SPEC child is resolved through CONTEXT's registry and folded as if
its target had been written inline -- otherwise a named spec such as (AND
MY-RANGE (SATISFIES ODDP)) would fold nothing from MY-RANGE and either lose
its constraints or, worse, leave them to a filter that has to exhaust its
candidate budget.  The resolution is guarded by *REFERENCE-TRAIL* against
recursion, exactly as the REFERENCE-SPEC method guards its own.  A nested
AND-SPEC child is flattened the same way, so (AND A (AND B C)) folds
identically to (AND A B C). A custom generator on any folded child is refused,
including one reached through aliases: deriving values would discard its chosen
distribution. Anything else is collected into LEFTOVERS."
  (dolist (child children)
    (when (spec-generator-name child)
      (error 'generator-unavailable
             :spec spec :kind :ambiguous-generator
             :reason "a conjunct has a custom generator; name a generator on the whole AND"))
    (typecase child
      (type-spec
       (let ((type (type-spec-type-specifier child)))
         (multiple-value-bind (numeric lower upper) (compound-numeric-interval type)
           (setf base-type (merge-base-type base-type (or numeric type) spec))
           (when numeric
             (setf minimum (tighter-minimum minimum lower)
                   maximum (tighter-maximum maximum upper))))))
      (range-spec
       (setf base-type (merge-base-type base-type (or (range-spec-base-type child) 'real) spec)
             minimum (tighter-minimum minimum (range-spec-minimum child))
             maximum (tighter-maximum maximum (range-spec-maximum child))))
      (and-spec
       (multiple-value-setq (base-type minimum maximum leftovers)
         (fold-and-children (and-spec-children child) context spec
                            base-type minimum maximum leftovers)))
      (reference-spec
       (let ((target (reference-spec-target child))
             (registry (context-registry context)))
         (when (member target *reference-trail*)
           (error 'generator-unavailable
                  :spec spec :kind :recursive-spec
                  :reason "recursive specs have no generator in this version"))
         (let ((resolved (resolve-spec target registry))
               (*reference-trail* (cons target *reference-trail*)))
           (multiple-value-setq (base-type minimum maximum leftovers)
             (fold-and-children (list resolved) context spec
                                base-type minimum maximum leftovers)))))
      (t (push child leftovers))))
  (values base-type minimum maximum leftovers))

(defun default-source-priority (entry)
  "Sort generic nonnumeric defaults after sources with explicitly specified values."
  (let ((spec (getf entry :spec)))
    (if (and (typep spec 'type-spec)
             (member (type-spec-type-specifier spec) '(keyword symbol list vector)))
        1
        0)))

(defmethod spec-generator ((spec and-spec) context)
  "Build one generation source for SPEC and filter it against the whole AND.

Source selection is deterministic and construction-time only; it never draws a
value, runs a custom generator body, or evaluates the validator.  A unique custom
conjunct wins ahead of numeric folding; multiple custom conjuncts are refused
rather than silently coalesced; supported numeric folding stays a fast path;
otherwise the first ordinarily constructible conjunct is the source, with broad
nonnumeric defaults considered after explicit sources. Every fallback checks the
whole AND, so the selected source's own constraints are enforced too."
  (labels ((resolve-candidate (child trail)
             (let ((node child) (seen trail))
               (loop
                 (when (spec-generator-name node)
                   (return (values t node seen)))
                 (unless (typep node 'reference-spec)
                   (return (values nil node seen)))
                 (let ((target (reference-spec-target node)))
                   (when (member target seen)
                     (error 'generator-unavailable
                            :spec node :kind :recursive-spec
                            :reason "recursive specs have no generator in this version"))
                   (setf seen (cons target seen)
                         node (resolve-spec target (context-registry context)))))))
           (entries-for (child path trail)
             (multiple-value-bind (custom-p node extended)
                 (resolve-candidate child trail)
               (cond
                 (custom-p (list (list :spec node :path path :custom-p t)))
                 ((typep node 'and-spec)
                  (entries (and-spec-children node) path extended))
                 (t (list (list :spec node :path path :custom-p nil))))))
           (entries (children prefix trail)
             (let ((collected nil))
               (loop for child in children
                     for index from 0
                     do (setf collected
                              (append collected
                                      (entries-for child
                                                   (append prefix (list index))
                                                   trail))))
               collected))
           (source-generator (entry)
             "Compile ENTRY's conjunct under its own declaration path."
             (let ((*declaration-path* (append (reverse (cons :and (getf entry :path)))
                                               *declaration-path*)))
               (spec-generator (getf entry :spec) context)))
           (constructible (candidates)
             "Prefer explicit sources, then the defaults for broad nonnumeric types."
             ;; LIST and VECTOR supply generic elements. KEYWORD and SYMBOL
             ;; have a fixed vocabulary. Preserve more specific sources such
             ;; as LIST-OF and MEMBER when they can supply their own values.
             (dolist (entry (stable-sort (copy-list candidates) #'<
                                         :key #'default-source-priority))
               (handler-case
                   (return (values (source-generator entry) entry))
                 (generator-unavailable () nil))))
           (filtered (source conjunct-path)
             ;; The path runs from the declaration root to this AND, then to the
             ;; conjunct that is the source; a folded source has no conjunct, so
             ;; it is the AND itself.  Either way it is never NIL, which the
             ;; report reserves for "no exhaustion".
             (make-instance 'bounded-filter-generator
                            :sub-generator source
                            :filter (compile-validator spec :context context)
                            :spec spec
                            :path (apply #'declaration-path :and conjunct-path))))
    (let* ((candidates (entries (and-spec-children spec) nil *reference-trail*))
           (customs (remove-if-not (lambda (entry) (getf entry :custom-p)) candidates))
           (ordinaries (remove-if (lambda (entry) (getf entry :custom-p)) candidates)))
      (cond
        ((rest customs)
         (error 'generator-unavailable
                :spec spec :kind :ambiguous-generator
                :reason (format nil "~D conjuncts name a custom generator (~{~S~^, ~}); ~
                                     name one on the whole AND to choose explicitly"
                                (length customs)
                                (mapcar (lambda (entry) (getf entry :path)) customs))))
        (customs
         ;; P1: a unique custom source wins ahead of numeric folding.
         (let ((entry (first customs)))
           (filtered (source-generator entry) (getf entry :path))))
        (t
         (multiple-value-bind (base-type minimum maximum leftovers)
             (fold-and-children (and-spec-children spec) context spec
                                nil :unbounded :unbounded '())
           ;; An empty folded range is a construction-time fact independent of
           ;; which source the fold settles on, so it is diagnosed before P2/P3.
           (when (empty-type-interval-p minimum maximum)
             (error 'generator-unavailable
                    :spec spec :kind :empty-domain :reason "the folded range is empty"))
           (if (and base-type
                    (not (eq base-type :no-base))
                    (or (member base-type
                                '(integer fixnum rational real character string null boolean))
                        (float-type-p base-type)))
               ;; P2: supported numeric/primitive folding stays a fast path.
               (let* ((bounded-p (not (and (eq minimum :unbounded)
                                           (eq maximum :unbounded))))
                      (base (if bounded-p
                                (bounded-generator base-type minimum maximum spec)
                                (type-specifier-generator base-type spec))))
                 (if leftovers
                     (filtered base nil)
                     base))
               ;; P3: first ordinary conjunct whose construction succeeds.
               (multiple-value-bind (source entry) (constructible ordinaries)
                 (if entry
                     (filtered source (getf entry :path))
                     ;; P4: no eligible source.
                     (error 'generator-unavailable
                            :spec spec :kind :no-strategy
                            :reason "no conjunct has an ordinary generator strategy"))))))))))

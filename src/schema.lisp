;;;; src/schema.lisp

(defpackage #:cl-spec/src/schema
  (:use #:cl)
  (:import-from #:cl-spec/src/definition-description #:definition-description)
  (:export #:definition-fixture-metadata)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:import-from #:cl-spec/src/call-schema
                #:return-values-spec #:call-arguments-spec #:call-arguments-spec-layout
                #:call-layout-data
                #:call-layout-policy-data)
  (:import-from #:cl-spec/src/field-spec
                #:plist-spec #:keyed-field-spec #:alist-spec #:hash-table-spec
                #:object-spec #:object-spec-class-name
                #:field-spec #:field-spec-closed-p #:field-key-test #:field-descriptions)
  (:import-from #:cl-spec/src/tagged-union
                #:tagged-union-spec #:tagged-union-tag-reader #:tagged-union-branches
                #:branch-name)
  (:import-from #:cl-spec/src/map-spec
                #:map-of-spec #:hash-table-of-spec #:alist-of-spec
                #:map-spec-key-test #:map-count-constraint-plist)
  (:import-from #:cl-spec/src/registry
                #:*registry* #:check-registry #:find-spec #:find-property #:find-generator)
  (:import-from #:cl-spec/src/ir
                #:spec #:spec-name #:spec-description #:spec-kind #:spec-source-form #:spec-metadata
                #:spec-children #:spec-generator-name
                #:type-spec #:type-spec-type-specifier
                #:reference-spec #:reference-spec-target
                #:predicate-spec #:predicate-spec-predicate
                #:member-spec #:member-spec-values
                #:range-spec #:range-constraints
                #:instance-of-spec #:instance-of-spec-class-name
                #:and-spec #:or-spec #:not-spec #:nullable-spec
                #:bounded-collection-spec #:collection-constraint-plist
                #:list-of-spec #:vector-of-spec #:tuple-spec)
  (:import-from #:cl-spec/src/property
                #:property #:property-name #:property-arguments #:property-source-form
                #:property-body #:property-documentation #:property-tags
                #:property-kind #:property-targets #:property-trials
                #:property-metadata #:property-argument-schema #:property-arguments-spec)
  (:import-from #:cl-spec/src/generator-definition
                #:custom-generator #:custom-generator-name #:custom-generator-source-form
                #:custom-generator-documentation #:custom-generator-shrinker)
  (:import-from #:cl-spec/src/generator #:*generator-backend* #:backend-capabilities)
  (:export #:schema-info #:definition-digest #:definition-digest-for-comparison
           #:definition-metadata #:definition-graph
           #:definition-description #:definition-entity-kind #:definition-generation-schema
           #:resolve-definition #:definition-shrink-enabled-p
           #:definition-constraints #:definition-description-complete-p
           #:definition-instrumentation-capability #:definition-shrink-enabled-p
           #:definition-state-constraints #:digest-exclusions))

(in-package #:cl-spec/src/schema)

(defconstant +definition-digest-algorithm+ :fnv1a64-v2)

(defun digest-exclusions ()
  "Return a fresh list of the intentional definition digest exclusions."
  (list :target-implementation :helper-implementations :captured-state
        :external-state :source-location :backend))

(defun schema-info ()
  "Describe the Lisp record schemas, including the version-two fixture extension.

A completed capture binding is an explicit tagged record

  (:name NAME :availability :collected :value VALUE)

or

  (:name NAME :availability :unavailable :reason :opaque-value :type TYPE)

where :AVAILABILITY is framework metadata and :VALUE is application data.
:VALUE appears only when availability is :COLLECTED, so a legal application
value that happens to look like the unavailable plist is still collected.
:CAPTURE-VALUE-STATES names the :AVAILABILITY values and :CAPTURE-VALUE-KEYS
the record keys.  An :UNAVAILABLE record's :TYPE is ordinary data:
:CAPTURE-VALUE-TYPE-FORMS names its forms -- :NAMED is a named type symbol,
:ANONYMOUS-CLASS is (:kind :anonymous-class :metaclass NAME) for a class with no
name, and :UNKNOWN is the symbol fallback for a type specifier this projection
cannot name -- so a live class object never enters the record.

Every call returns a fresh copy, so a caller may change what it is given."
  (copy-tree
   (list :schema-version 1 :format :lisp-plist :unknown-keys :ignore
         :required-metadata
         '(:schema-version :record-kind :entity-kind :definition-digest
           :definition-digest-complete :definition-digest-covers :capabilities)
         :optional-metadata '(:digest-omissions :digest-exclusions)
         :digest-omission-kinds '(:unresolved-reference :opaque-definition :missing-source
                                  :opaque-value :uninterned-symbol :resource-limit)
         :entity-kinds '(:spec :property :function-spec)
         :record-kinds '(:definition :result)
         :coverage-protocol
         '(:schema-version 1 :provider-version :arguments-v2
            :provider-versions (:plist-v1 :arguments-v2)
           :record-kinds (:coverage-schema :coverage-report)
           :modes (:observe :exercise)
           :stages (:generated :domain-valid :pre-admitted :target-observed :checked)
           :availability-states (:collected :not-collected :not-applicable)
           :dimension-kinds (:field-presence :extra-key-presence :numeric-boundary :numeric-sign)
           :discovery-states (:complete :partial :unsupported))
         :evidence-protocol
         '(:schema-version 1 :policy-version 1
           :record-kinds (:evidence-summary :evidence-assessment)
           :assessments (:satisfied :insufficient :unknown :not-assessed)
           :availability-states (:collected :not-collected :not-applicable)
           :requirement-kinds (:min-checked-trials :all-declared-cases
                               :requested-trials-completed))
         :requirement-protocol
         '(:schema-version 1
           :record-kinds (:law :law-set :requirement-declaration :requirements
                          :requirement-evidence)
           :scope-keys (:parameters :condition :domain :observation :execution-model)
           :binding-states (:unmapped :missing :target-mismatch :not-applicable :bound)
           :obligation-states (:unknown-law :missing-specification :target-mismatch
                               :not-applicable :unverified :violation :execution-error
                               :insufficient-evidence :stale-evidence :evidence-unknown :satisfied)
           :freshness-states (:declarations-match :stale :unknown)
           :registry-observations (:stable :changed :unavailable)
           :verdicts (:not-required :empty :not-applicable :unsatisfied :satisfied))
         :fixture-protocol
         '(:result-schema-version 2 :artifact-version 2
           :record-kinds (:result :fixture-check) :input-kind :fixture-recipe
           :isolations (:fresh :around) :lifecycle-states (:not-acquired :released :unknown)
           :around-states (:not-started :completed :error))
         :capture-value-states '(:collected :unavailable)
         :capture-value-keys '(:name :availability :value :reason :type)
         :capture-value-type-forms '(:named :anonymous-class :unknown)
         :digest-algorithm +definition-digest-algorithm+
         :digest-covers :declaration-and-registered-dependencies
         :digest-excludes (digest-exclusions)
         :capability-states '(:available :unavailable :unknown :none))))

(defgeneric resolve-definition (designator entity-kind registry)
  (:documentation "Resolve a named definition in its explicit entity namespace."))

(defmethod resolve-definition ((designator t) entity-kind registry)
  (declare (ignore entity-kind registry))
  designator)

(defmethod resolve-definition ((designator symbol) (entity-kind (eql :spec)) registry)
  (find-spec designator registry))

(defmethod resolve-definition ((designator symbol) (entity-kind (eql :property)) registry)
  (find-property designator registry))

(defgeneric definition-entity-kind (definition)
  (:documentation "Return the entity namespace for a definition object."))

(defmethod definition-entity-kind ((definition t))
  (declare (ignore definition))
  nil)

(defmethod definition-entity-kind ((definition spec)) :spec)

(defmethod definition-entity-kind ((definition property)) :property)

(defgeneric definition-constraints (definition)
  (:documentation "Return the node-specific attribute plist that enters a declaration digest.

DEFINITION-DESCRIPTION places the result under :FIELDS.  A new SPEC subclass
extends the digest by adding a method here rather than editing
DEFINITION-DESCRIPTION; because the result is digest input, changing a method
changes every digest that covers the node.  A subclass that adds fields must
also add a DEFINITION-DESCRIPTION-COMPLETE-P method saying the description is
now complete; until it does, its digest stays incomplete rather than trusted."))

(defmethod definition-constraints ((definition t))
  (declare (ignore definition))
  nil)

(defmethod definition-constraints ((definition call-arguments-spec))
  (let* ((layout (call-arguments-spec-layout definition))
         (policy (call-layout-policy-data layout)))
    ;; V1 hashes a policy record after the bindings.  Introspection flattens
    ;; the same policy into its public display plist.
    (append (call-layout-data layout) (when policy (list policy)))))

(defmethod definition-constraints ((definition field-spec))
  (append (list :closed (field-spec-closed-p definition))
          (let ((test (field-key-test definition)))
            (when test (list :test test)))
          (list :fields (field-descriptions definition))))

(defmethod definition-constraints ((definition object-spec))
  (list* :class (object-spec-class-name definition) (call-next-method)))

(defmethod definition-constraints ((definition tagged-union-spec))
  (list :tag-reader (tagged-union-tag-reader definition)
        :branches (mapcar #'branch-name (tagged-union-branches definition))))

(defmethod definition-constraints ((definition map-of-spec))
  (append (list :test (map-spec-key-test definition))
          (map-count-constraint-plist definition)))

(defmethod definition-constraints ((definition type-spec))
  (list :type (type-spec-type-specifier definition)))

(defmethod definition-constraints ((definition reference-spec))
  (list :target (reference-spec-target definition)))

(defmethod definition-constraints ((definition predicate-spec))
  (list :predicate (predicate-spec-predicate definition)))

(defmethod definition-constraints ((definition member-spec))
  (list :values (member-spec-values definition)))

(defmethod definition-constraints ((definition range-spec))
  (multiple-value-bind (minimum maximum base-type) (range-constraints definition)
    (list :base base-type :minimum minimum :maximum maximum)))

(defmethod definition-constraints ((definition instance-of-spec))
  (list :class (instance-of-spec-class-name definition)))

(defmethod definition-constraints ((definition bounded-collection-spec))
  (collection-constraint-plist definition))

(defgeneric definition-description-complete-p (definition)
  (:documentation "Return true when DEFINITION's class is fully described by DEFINITION-DESCRIPTION.

This is the completeness half of the extension point DEFINITION-CONSTRAINTS opens:
a new SPEC subclass adds a DEFINITION-CONSTRAINTS method for its fields and a
method here saying those fields are all of them.  The default is NIL, so an
unknown subclass yields an incomplete digest rather than a trusted partial one."))

(defmethod definition-description-complete-p ((definition t))
  (declare (ignore definition))
  nil)

(defmethod definition-description-complete-p ((definition spec))
  (not (null (member (class-name (class-of definition))
                     '(type-spec reference-spec predicate-spec member-spec range-spec
                       instance-of-spec and-spec or-spec not-spec nullable-spec
                       list-of-spec vector-of-spec tuple-spec property-arguments-spec
                       field-spec plist-spec keyed-field-spec alist-spec hash-table-spec
                       object-spec tagged-union-spec
                       map-of-spec hash-table-of-spec alist-of-spec
                       call-arguments-spec return-values-spec)))))

(defmethod definition-description-complete-p ((definition property))
  (and (eq (class-name (class-of definition)) 'property)
       (not (null (property-source-form definition)))))

(defmethod definition-description-complete-p ((definition custom-generator))
  (and (eq (class-name (class-of definition)) 'custom-generator)
       (not (null (custom-generator-source-form definition)))))

(defmethod definition-description ((definition spec))
  (values
   (list :entity-kind :spec :name (spec-name definition) :kind (spec-kind definition)
         :description (spec-description definition)
         :source (spec-source-form definition) :metadata (spec-metadata definition)
         :generator (spec-generator-name definition)
         :fields (definition-constraints definition))
   (spec-children definition)
   (append (when (typep definition 'reference-spec)
             (list (cons :spec (reference-spec-target definition))))
           (when (spec-generator-name definition)
             (list (cons :generator (spec-generator-name definition)))))
   (definition-description-complete-p definition)))

(defmethod definition-description ((definition property))
  (values
   (list :entity-kind :property :name (property-name definition)
         :variables (mapcar #'first (property-arguments definition))
         :documentation (property-documentation definition) :tags (property-tags definition)
         :source (property-source-form definition) :body (property-body definition)
         :kind (property-kind definition) :targets (property-targets definition)
         :trials (property-trials definition) :metadata (property-metadata definition))
   (list (property-argument-schema definition)) nil
   (definition-description-complete-p definition)))

(defmethod definition-description ((definition custom-generator))
  (values (append (list :entity-kind :generator :name (custom-generator-name definition)
                        :documentation (custom-generator-documentation definition)
                        :source (custom-generator-source-form definition))
                  (when (custom-generator-shrinker definition) (list :shrinker t)))
          nil nil (definition-description-complete-p definition)))

(defgeneric definition-generation-schema (definition)
  (:documentation "Return the schema used to generate this definition's inputs or values."))

(defmethod definition-generation-schema ((definition spec)) definition)

(defmethod definition-generation-schema ((definition property))
  (property-argument-schema definition))

(defgeneric definition-shrink-enabled-p (definition)
  (:documentation "Return whether the declaration enables automatic shrinking."))

(defmethod definition-shrink-enabled-p ((definition t)) t)

(defmethod definition-shrink-enabled-p ((definition property))
  (getf (property-metadata definition) :shrink t))

(defgeneric definition-fixture-metadata (definition)
  (:documentation "Return explicit fixture declaration metadata, or NIL.")
  (:method ((definition t)) nil))

(defgeneric definition-state-constraints (definition)
  (:documentation "Return :PRESENT when DEFINITION declares state observation, or NIL.

A state-observing declaration uses :CAPTURE or :STATE-POST.  Automatic
shrinking, replay of a past result and counterexample artifacts are unsupported
for it, because none of them can rebuild the same initial state.  The value is
recorded in the definition metadata captured before a run, so a result says what
the definition was when the run started rather than what the current registry
holds under the same name.")
  (:method ((definition t))
    (declare (ignore definition))
    nil))

(defun canonical-digest (value &optional (algorithm +definition-digest-algorithm+))
  "Hash a tagged graph without Lisp printer settings or unreadable object addresses.
At most 100000 nodes, 1000000 characters and 128 nested CAR/array levels are walked.
Return NIL rather than a fingerprint of a truncated or opaque representation."
  (block hashing
    (let ((*print-pretty* nil)
          (hash 14695981039346656037)
          (characters 0) (nodes 0)
          (seen (make-hash-table :test #'eq))
          (next-id 0)
          (legacy-p (eq algorithm :fnv1a64-v1)))
      (labels ((emit (text)
                 (incf characters (length text))
                 (when (> characters 1000000) (return-from hashing nil))
                 ;; Four little-endian octets per character code in both versions.
                 (loop for char across text
                       for code = (char-code char)
                       do (dotimes (i 4)
                            (setf hash (ldb (byte 64 0)
                                            (* 1099511628211
                                               (logxor hash (ldb (byte 8 (* i 8)) code))))))))
               (number-text (integer)
                 (when (> (integer-length integer) 65536) (return-from hashing nil))
                 (write-to-string integer :base 10 :radix nil :pretty nil))
               (token (tag text)
                 (emit tag) (emit (number-text (length text))) (emit ":") (emit text))
               (enter (item)
                 ;; V1 retains every visit. V2 keeps only active ancestors in SEEN.
                 (let ((id (gethash item seen)))
                   (if id
                       (progn (token "@" (number-text id)) nil)
                       (progn (setf (gethash item seen) next-id) (incf next-id) t))))
               (walk-atom (item depth)
                 (cond
                   ((null item) (emit "N;"))
                   ((symbolp item)
                    (unless (symbol-package item) (return-from hashing nil))
                    (token "P" (package-name (symbol-package item)))
                    (token "S" (symbol-name item)))
                   ((integerp item) (token "I" (number-text item)))
                   ((rationalp item)
                    (token "R" (number-text (numerator item)))
                    (token "/" (number-text (denominator item))))
                   ((floatp item)
                    (destructuring-bind (significand exponent sign)
                        (handler-case (multiple-value-list (integer-decode-float item))
                          ;; Non-finite floats have no portable encoding.
                          (error () (return-from hashing nil)))
                      (emit "F")
                      (walk (list (type-of item) significand exponent sign
                                  (float-radix item) (float-digits item))
                            (1+ depth))))
                   ((characterp item) (token "C" (number-text (char-code item))))
                   ((stringp item) (token "T" item))
                   ((arrayp item)
                    (when (enter item)
                      (emit "A")
                      (let ((size (array-total-size item)))
                        (when (> size 100000) (return-from hashing nil))
                        (walk (list (array-dimensions item)
                                    (array-element-type item)
                                    (when (array-has-fill-pointer-p item)
                                      (fill-pointer item)))
                              (1+ depth))
                        (dotimes (index size)
                          (walk (row-major-aref item index) (1+ depth))))
                      (unless legacy-p (remhash item seen))))
                   (t (return-from hashing nil))))
               (walk (item depth)
                 (let ((spine nil))
                   ;; CDR chains share a stack frame, with each cons active until the tail ends.
                   (loop
                     (when (or (> (incf nodes) 100000) (> depth 128))
                       (return-from hashing nil))
                     (unless (consp item)
                       (walk-atom item depth)
                       (return))
                     (unless (enter item) (return))
                     (unless legacy-p (push item spine))
                     (emit "(")
                     (walk (car item) (1+ depth))
                     (setf item (cdr item)))
                   (dolist (cell spine)
                     (remhash cell seen)))))
        (walk value 0)
        (format nil "~(~A~):~(~16,'0X~)" (symbol-name algorithm) hash)))))

(defun digest-omission (kind path target reason)
  "Construct one stable explanation of declaration data absent from a digest."
  (list :kind kind :path path :target (when (symbolp target) target) :reason reason))

(defun canonical-value-omissions (value)
  "Locate unsupported canonical values using a bounded, cycle-safe traversal.
Paths are positional indexes below :DECLARATIONS. List spines use element indexes.
Array cursors schedule one child at a time, keeping pending work bounded by depth."
  (let ((seen (make-hash-table :test #'eq))
        (reported (make-hash-table :test #'eq))
        (pending (list (list value 0 '(:declarations) 0)))
        (nodes 0) (characters 0) (omissions nil))
    (labels ((omit (object kind path reason)
               (unless (member (list kind reason) (gethash object reported) :test #'equal)
                 (push (list kind reason) (gethash object reported))
                 (push (digest-omission kind (reverse path) nil reason) omissions)))
             (limit (object path reason)
               (omit object :resource-limit path reason)
               (setf pending nil)))
      (loop while pending
            for task = (pop pending)
            do (destructuring-bind (item depth path index &optional array-cursor-p) task
                 (if array-cursor-p
                     (progn
                       (when (< (1+ index) (array-total-size item))
                         (incf (fourth task))
                         (push task pending))
                       (push (list (row-major-aref item index) (1+ depth)
                                   (cons index path) 0)
                             pending))
                     (progn
                       (cond
                         ((> (incf nodes) 100000) (limit item path :node-limit))
                         ((> depth 128) (omit item :resource-limit path :depth-limit))
                         ((null item))
                         ((symbolp item)
                          (if (symbol-package item)
                              (incf characters
                                    (+ (length (symbol-name item))
                                       (length (package-name (symbol-package item)))))
                              (omit item :uninterned-symbol path :no-home-package)))
                         ((rationalp item)
                          (when (or (> (integer-length (numerator item)) 65536)
                                    (> (integer-length (denominator item)) 65536))
                            (omit item :resource-limit path :integer-limit)))
                         ((floatp item)
                          (handler-case (integer-decode-float item)
                            (error () (omit item :opaque-value path :nonfinite-float))))
                         ((characterp item))
                         ((stringp item) (incf characters (length item)))
                         ((or (consp item) (arrayp item))
                          (unless (gethash item seen)
                            (setf (gethash item seen) t)
                            (if (consp item)
                                (progn
                                  (push (list (cdr item) depth path (1+ index)) pending)
                                  (push (list (car item) (1+ depth) (cons index path) 0) pending))
                                (cond
                                  ((> (array-total-size item) 100000)
                                   (omit item :resource-limit path :array-limit))
                                  ((plusp (array-total-size item))
                                   (push (list item depth path 0 t) pending))))))
                         (t (omit item :opaque-value path
                                  (if (functionp item) :function-object :unsupported-object))))
                       (when (> characters 1000000) (limit item path :character-limit))))))
      (nreverse omissions))))

(defun collect-definition-graph (root registry resolve-links-p)
  "Collect ordered records and independent omission reasons without changing digest ordering."
  (let ((seen (make-hash-table :test #'eq)) (reported (make-hash-table :test #'eq))
        (paths (make-hash-table :test #'eq))
        (pending nil) (records nil) (omissions nil) (count 0) (edges 0))
    (labels ((omit (object kind path target reason)
               (unless (member (list kind reason) (gethash object reported) :test #'equal)
                 (push (list kind reason) (gethash object reported))
                 (push (digest-omission kind path target reason) omissions)))
             (reference (object path)
               (multiple-value-bind (id found) (gethash object seen)
                 (if found id
                     (if (> (incf count) 10000)
                         (progn (omit root :resource-limit path nil :definition-limit) nil)
                         (progn
                           (setf (gethash object seen) count (gethash object paths) path)
                           (push object pending)
                           count)))))
             (bounded-list (items path)
               (let ((tails (make-hash-table :test #'eq)))
                 (loop for tail = items then (cdr tail)
                       while tail
                       do (unless (and (consp tail) (not (gethash tail tails))
                                       (<= (incf edges) 100000))
                            (omit root :resource-limit path nil :description-list-limit)
                            (return-from bounded-list nil))
                          (setf (gethash tail tails) t)
                       finally (return t)))))
      (unless root
        (return-from collect-definition-graph
          (values nil nil (list (digest-omission :unresolved-reference nil nil
                                                 :definition-missing)))))
      (reference root nil)
      (loop while pending
            for object = (pop pending)
            for path = (gethash object paths)
            do (multiple-value-bind (data children links complete) (definition-description object)
                 (unless complete
                   (let ((source-missing
                           (or (and (eq (class-name (class-of object)) 'property)
                                    (null (property-source-form object)))
                               (and (eq (class-name (class-of object)) 'custom-generator)
                                    (null (custom-generator-source-form object))))))
                     (omit object (if source-missing :missing-source :opaque-definition)
                           path nil
                           (if source-missing :source-unavailable :incomplete-description))))
                 (when (and (bounded-list children path) (bounded-list links path))
                   (let ((child-ids
                           (loop for child in children for index from 0
                                 collect (reference child
                                                    (list :definitions (gethash object seen)
                                                          :children index)))))
                     (push
                      (if resolve-links-p
                          (list (gethash object seen) data child-ids
                                (loop for (kind . name) in links
                                      for target = (ecase kind
                                                     (:spec (find-spec name registry))
                                                     (:generator (find-generator name registry)))
                                      for link-path = (list :definitions (gethash object seen)
                                                            :links kind name)
                                      do (unless target
                                           (omit name :unresolved-reference link-path name
                                                 :definition-missing))
                                      collect (list kind name
                                                    (when target (reference target link-path)))))
                          (list (gethash object seen) (class-name (class-of object))
                                data child-ids links complete))
                      records)))))
      (values (nreverse records) (null omissions) (nreverse omissions)))))

(defun definition-graph (root &key (registry *registry*) (resolve-links-p t))
  "Collect complete ordered declarations, returning records, completeness and omissions.
With RESOLVE-LINKS-P false, retain link names and local classes without traversing
registry dependencies. Opaque scalar values remain available for local comparison."
  (multiple-value-bind (records complete omissions)
      (collect-definition-graph root registry resolve-links-p)
    (values (when complete records) complete omissions)))

(defun compute-definition-digest (definition registry algorithm)
  (multiple-value-bind (records complete omissions)
      (collect-definition-graph definition registry t)
    (let* ((digest (when complete (canonical-digest records algorithm)))
           (value-omissions
             (unless digest
               (or (canonical-value-omissions records)
                   (when complete
                     (list (digest-omission :resource-limit '(:declarations) nil
                                            :canonical-encoding-limit)))))))
      (values digest (not (null digest)) (append omissions value-omissions)))))

(defun definition-digest-for-comparison (definition saved-digest registry)
  "Compute a digest for comparison, using the legacy algorithm for a saved v1 digest."
  (let ((legacy-prefix "fnv1a64-v1:"))
    (compute-definition-digest
     definition registry
     (if (and (stringp saved-digest)
              (>= (length saved-digest) (length legacy-prefix))
              (string= legacy-prefix saved-digest :end2 (length legacy-prefix)))
         :fnv1a64-v1
         +definition-digest-algorithm+))))

(defun definition-digest (designator &key entity-kind (registry *registry*))
  "Return DIGEST, COMPLETE-P and a stable list of digest omission records.
The fnv1a64-v2 format hashes acyclic substructures by content.
Missing or opaque declarations return NIL/NIL with explanatory omissions.
Extension programming errors propagate rather than becoming incompleteness."
  (when (symbolp designator)
    ;; A name can denote a spec, a property and a function spec at once.
    ;; :ENTITY-KIND selects which definition to digest.
    (unless (typep entity-kind '(member :spec :property :function-spec))
      (error 'invalid-argument
             :datum entity-kind :expected-type '(member :spec :property :function-spec)
             :operator 'definition-digest :argument :entity-kind
             :reason (format nil "a symbol designator such as ~S needs :ENTITY-KIND ~
                                  to say which definition it names"
                             designator))))
  (setf registry (check-registry registry 'definition-digest))
  (let ((root (resolve-definition designator entity-kind registry)))
    (unless root
      (return-from definition-digest
        (values nil nil (list (digest-omission :unresolved-reference nil designator
                                              :definition-missing)))))
    (compute-definition-digest root registry +definition-digest-algorithm+)))

(defgeneric definition-instrumentation-capability (definition)
  (:documentation "Return :AVAILABLE or :UNAVAILABLE for runtime instrumentation support.
The core default is :UNAVAILABLE; only the optional instrumentation module enables it.
This reports support, not whether the target is currently instrumented.")
  (:method ((definition t))
    (declare (ignore definition))
    :unavailable))

(defun metadata-definition-p (definition)
  "Return true for an entity supported by the public metadata envelope."
  (not (null (member (definition-entity-kind definition) '(:spec :property :function-spec)))))

(defun definition-metadata (definition &key (registry *registry*)
                                          (capabilities nil capabilities-p))
  "Return version 1 metadata for a spec, property or function-spec definition.
Other objects, including custom-generator dependencies, signal TYPE-ERROR.
CAPABILITIES, when supplied, replaces the backend probe; execution uses this
to avoid compiling a disposable generator before constructing the actual one."
  (check-type definition (satisfies metadata-definition-p))
  (setf registry (check-registry registry 'definition-metadata))
  (multiple-value-bind (digest complete omissions) (definition-digest definition :registry registry)
    (let ((capabilities
            (copy-list (if capabilities-p capabilities
                           (backend-capabilities *generator-backend*
                                                 (definition-generation-schema definition)
                                                 :registry registry)))))
      (unless (definition-shrink-enabled-p definition)
        (setf (getf capabilities :shrinking) :none))
      ;; Instrumentation belongs to the separate core module, not the generator backend.
      (setf (getf capabilities :instrumentation)
            (definition-instrumentation-capability definition))
      (append
        (when (definition-fixture-metadata definition)
          (list :input-kind :fixture-recipe :fixture (definition-fixture-metadata definition)))
        (let ((state (definition-state-constraints definition)))
         (when state (list :state-constraints state)))
       (list :schema-version 1 :record-kind :definition
             :entity-kind (definition-entity-kind definition)
             :definition-digest digest :definition-digest-complete complete
             :definition-digest-covers :declaration-and-registered-dependencies
             :digest-omissions omissions
             :digest-exclusions (digest-exclusions)
             :capabilities capabilities)))))

;;;; specs/registry.lisp

(defpackage #:cl-spec/specs/registry
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-registry-input
           #:register-lookup-specification
           #:register-registry-specifications
           #:register-registry-properties
           #:register-registry-replacement-property
           #:register-property-registration-requirements))

(in-package #:cl-spec/specs)

(defparameter *registry-protocol*
  '((cl-spec:registry-find-spec 2) (cl-spec:registry-register-spec 3)
    (cl-spec:registry-list-specs 1)
    (cl-spec:registry-find-function-spec 2) (cl-spec:registry-register-function-spec 3)
    (cl-spec:registry-list-function-specs 1)
    (cl-spec:registry-find-generator 2) (cl-spec:registry-register-generator 3)
    (cl-spec:registry-list-generators 1)
    (cl-spec:registry-find-property 2) (cl-spec:registry-register-property 3)
    (cl-spec:registry-list-properties 1)
    (cl-spec:registry-properties-for 2) (cl-spec:registry-properties-with-tag 2)
    (cl-spec:registry-clear 1))
  "Each REGISTRY-* generic function of the §8 protocol with its required argument count.")

(defun registry-implementation-p (object)
  "True when every REGISTRY-* protocol function has a primary method for OBJECT.

The check dispatches on OBJECT as the registry argument with NIL for the others,
so it describes implementations that specialize only the registry, as the
built-in HASH-TABLE-REGISTRY does.  It inspects method applicability only and
calls none of the methods.  The core's unqualified :AROUND validation methods
apply to every object and are not counted, and neither are the core's methods
on T, which only refuse a non-registry."
  (every (lambda (entry)
           (destructuring-bind (name arity) entry
             (some (lambda (method)
                     (and (null (method-qualifiers method))
                          (not (registry-refusal-method-p method))))
                   (compute-applicable-methods
                    (fdefinition name)
                    (cons object (make-list (1- arity) :initial-element nil))))))
         *registry-protocol*))

(defun registry-conformance-names ()
  "Return the contracts and laws that describe the REGISTRY-* protocol itself.

Each builds the registry it checks with MAKE-REGISTRY-UNDER-TEST, so
CHECK-REGISTRY-IMPLEMENTATION runs exactly these against another implementation.
The value is a plist of :CONTRACTS and :PROPERTIES name lists."
  (list :contracts '(cl-spec:registry-register-property cl-spec:find-spec
                     cl-spec:definition-digest)
        :properties '(registry-round-trips-definitions
                      registry-reverse-indexes-track-redefinition
                      registry-clear-empties
                      registry-queries-return-sorted-names
                      registry-writes-replace-by-name
                      registry-keys-are-symbols-not-names
                      registration-replacement-preserves-unrelated-indexes)))

(defun found-definition-p (expected primary present)
  "True when a REGISTRY-FIND-* answer matches EXPECTED exactly.

A non-NIL EXPECTED requires that definition and a found-p of T; a NIL EXPECTED
requires NIL and NIL, the documented answer for an absent name."
  (and (eq expected primary) (eq (and expected t) present)))

(defun self-sort-contract (&optional (name 'self-contract))
  "Return a fresh, valid function spec named NAME for the registry laws."
  (make-instance 'cl-spec:function-spec :name name
                 :argument-specs '((x integer)) :return-spec 'integer))

(defun self-sort-generator (&optional (name 'self-generator))
  "Return a fresh custom generator named NAME for the registry laws."
  (make-instance 'cl-spec:custom-generator :name name :function (lambda () 1)))

(defun self-sort-property (name)
  "Return a fresh, valid property named NAME for the registry laws."
  (make-instance 'cl-spec:property :name name :arguments '((x integer))
                 :function (lambda (x) (declare (ignore x)) t)))

(defun cl-spec/specs/registry:register-property-registration-requirements ()
  "Declare the two obligations for the sequential property registration scenarios."
  (let ((outcomes '(:law registration-scenario-outcomes
                    :domain :registration-fixture
                    :observation :outcome-and-property-indexes
                    :execution-model :sequential))
        (noninterference '(:law replacement-preserves-unrelated-indexes
                           :domain :same-name-replacement
                           :observation :unrelated-property-indexes
                           :execution-model :sequential)))
    (cl-spec:register-law 'registration-scenario-outcomes :revision 1
      :description "Registration adds or replaces the subject, or refuses without changes.")
    (cl-spec:register-law 'replacement-preserves-unrelated-indexes :revision 1
      :description "A same-name write preserves unrelated property index entries.")
    (cl-spec:register-law-set 'property-registration-laws (list outcomes noninterference))
    (cl-spec:register-requirements 'cl-spec:registry-register-property
      '(property-registration-laws)
      :bindings (list (list outcomes '(:function-spec cl-spec:registry-register-property))
                      (list noninterference
                            '(:property registration-replacement-preserves-unrelated-indexes)))
      :policy '(:policy-version 1
                :requirements ((:kind :requested-trials-completed)
                               (:kind :min-checked-trials :count 2)
                               (:kind :all-declared-cases :min-checked 1))))))

(defun cl-spec/specs/registry:register-registry-input ()
  "Register the generator that supplies registries for the protocol checks."
  (defgenerator registry-generator () (make-registry-under-test))
  (defspec registry-object (satisfies registry-implementation-p)
    (:generator registry-generator)))

(defun cl-spec/specs/registry:register-lookup-specification ()
  "Register the optional registry argument contract for FIND-SPEC."
  (defspec-function cl-spec:find-spec
    "An omitted or NIL registry uses the current registry. A registry object selects that registry."
    (:args (name arbitrary-symbol) &optional (registry (nullable registry-object) supplied))
    (:returns (values (nullable (instance-of spec)) boolean))
    (:post-values (found-spec found-p)
      (multiple-value-bind (expected present)
          (registry-find-spec
           (if (and supplied registry) registry cl-spec:*registry*) name)
        (and (eq found-spec expected) (eq found-p present))))))

(defun cl-spec/specs/registry:register-registry-specifications ()
  "Register the registry constructor and fixture-backed property write contracts."
  (defspec-function cl-spec:make-hash-table-registry
    "A fresh registry starts empty."
    (:returns (instance-of cl-spec:hash-table-registry))
    (:post (null (cl-spec:list-specs result))
           (null (cl-spec:list-properties result))
           (null (cl-spec:list-function-specs result))
           (null (cl-spec:list-generators result))))

  (defgenerator registration-scenario-kinds ()
    ;; Preserve the exact scenario on failure. The two malformed arguments
    ;; share a case but have distinct recipes.
    (next-registration-scenario-kind))

  (defspec registration-scenario-kind
      (member :new :replace :refused-targets :refused-tags)
    (:generator registration-scenario-kinds))

  ;; Capture the observer in a standard registry even when the caller's
  ;; definition registry only implements the base registry protocol.
  (cl-spec:register-function-spec
   (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
     (cl-spec:register-hash-table-state-observer :property-registration
                                                'registration-frame-table :version 1)
     (defspec-function cl-spec:registry-register-property
       "A property write adds, replaces or refuses without leaking stale index entries.

The declared input domain is the whole finite scenario
REGISTRATION-SCENARIO-ARGUMENTS builds: the argument values and, through the
common :PRE, the registry's initial state.  The state-post names the scenario's
fixed index symbols, so a registry with some other history is outside the
contract rather than a counterexample.  Within that domain every expected
after-state is derived from the input and the observed before-state. The capture
uses fresh index listings and property identities from public readers.

The fixture's recipe is the scenario keyword. Each trial rebuilds its registry
and exposes it to the frame observer for the duration of that fixture. Accepted
writes may change the subject definition and its declared index memberships.
Refused writes may change no observed key. Raw CHECK-CALL checks the case and
state-post without the recipe's observer scope. A failing keyword persists as
a counterexample artifact that RECHECK-COUNTEREXAMPLE with :STATE-POLICY :FIXTURE
reconstructs once."
       (:args (registry registry-object) (name symbol)
              (property (instance-of cl-spec:property))
              &key ((:targets targets) (satisfies registration-scenario-targets-p))
                   ((:tags tags) (satisfies registration-scenario-tags-p)))
       (:fixture
         (:isolation :around)
         (:version 2)
         (:recipe (scenario registration-scenario-kind))
         (:around (trial) (call-with-registration-frame trial))
         (:setup (context)
           (declare (ignore context))
           (registration-frame-arguments scenario))
         (:cleanup (context)
           (declare (ignore scenario))
           (clrhash context)))
       (:pre (registration-scenario-state-p registry name targets tags))
       (:capture
        (names-before (cl-spec:registry-list-properties registry))
        (old-definition (nth-value 0 (cl-spec:registry-find-property registry name)))
        (shared-target-before
         (cl-spec:registry-properties-for registry (self-registration-name :shared-target)))
        (old-target-before
         (cl-spec:registry-properties-for registry (self-registration-name :old-target)))
        (new-target-before
         (cl-spec:registry-properties-for registry (self-registration-name :new-target)))
        (shared-tag-before
         (cl-spec:registry-properties-with-tag registry (self-registration-name :shared-tag)))
        (old-tag-before
         (cl-spec:registry-properties-with-tag registry (self-registration-name :old-tag)))
        (new-tag-before
         (cl-spec:registry-properties-with-tag registry (self-registration-name :new-tag)))
        (sentinel-before
         (nth-value 0 (cl-spec:registry-find-property
                       registry (self-registration-name :sentinel)))))
       (:modifies (:property-registration
                   (:each (registration-frame-allowed-keys name targets tags old-definition))))
       (:cases
        (:refused
         "A malformed index argument is refused before the registry changes."
         (:when (not (registration-index-shape-p targets tags)))
         (:signals (type type-error))
         (:state-post
          (null (set-exclusive-or (cl-spec:registry-list-properties registry) names-before))
          (eq old-definition
              (nth-value 0 (cl-spec:registry-find-property registry name)))
          (eq sentinel-before
              (nth-value 0 (cl-spec:registry-find-property
                            registry (self-registration-name :sentinel))))
          (equal shared-target-before
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :shared-target)))
          (equal old-target-before
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :old-target)))
          (equal new-target-before
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :new-target)))
          (equal shared-tag-before
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :shared-tag)))
          (equal old-tag-before
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :old-tag)))
          (equal new-tag-before
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :new-tag)))))
        (:new-registration
         "A fresh name joins the names and every declared reverse index."
         (:when (and (registration-index-shape-p targets tags) (null old-definition)))
         (:returns (instance-of cl-spec:property))
         (:post (eq result property))
         (:state-post
          (= (1+ (length names-before)) (length (cl-spec:registry-list-properties registry)))
          (member name (cl-spec:registry-list-properties registry))
          ;; The passed definition, not only the return value, is what was stored.
          (eq property (nth-value 0 (cl-spec:registry-find-property registry name)))
          ;; Each index gains exactly this name on top of the observed before-set.
          (null (set-exclusive-or
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :new-target))
                 (adjoin name new-target-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :new-tag))
                 (adjoin name new-tag-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :shared-target))
                 (adjoin name shared-target-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :shared-tag))
                 (adjoin name shared-tag-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :old-target))
                 old-target-before))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :old-tag))
                 old-tag-before))
          (eq sentinel-before
              (nth-value 0 (cl-spec:registry-find-property
                            registry (self-registration-name :sentinel))))))
        (:re-registration
         "A same-name write replaces the definition and retracts only its stale keys."
         (:when (and (registration-index-shape-p targets tags) (not (null old-definition))))
         (:returns (instance-of cl-spec:property))
         (:post (eq result property))
         (:state-post
          (= (length names-before) (length (cl-spec:registry-list-properties registry)))
          (null (set-exclusive-or (cl-spec:registry-list-properties registry) names-before))
          (eq property (nth-value 0 (cl-spec:registry-find-property registry name)))
          ;; Old indexes lose exactly this name; new and shared indexes gain it.
          (null (set-exclusive-or
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :old-target))
                 (remove name old-target-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :old-tag))
                 (remove name old-tag-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :new-target))
                 (adjoin name new-target-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :new-tag))
                 (adjoin name new-tag-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-for
                  registry (self-registration-name :shared-target))
                 (adjoin name shared-target-before)))
          (null (set-exclusive-or
                 (cl-spec:registry-properties-with-tag
                  registry (self-registration-name :shared-tag))
                 (adjoin name shared-tag-before)))
          (eq sentinel-before
              (nth-value 0 (cl-spec:registry-find-property
                            registry (self-registration-name :sentinel)))))))))))

(defun cl-spec/specs/registry:register-registry-properties ()
  "Register laws for the registry protocol and its reverse indexes."
  (defproperty registry-round-trips-definitions
      ((spec spec-object) (property generated-definition))
    "REGISTER-* then FIND-* returns the object, and LIST-* contains it (§8)."
    (:about cl-spec:register-spec cl-spec:find-spec
            cl-spec:register-property cl-spec:find-property
            cl-spec:register-function-spec cl-spec:find-function-spec
            cl-spec:register-generator cl-spec:find-generator
            cl-spec:list-specs cl-spec:list-properties
            cl-spec:list-function-specs cl-spec:list-generators)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((registry (make-registry-under-test))
          (contract (make-instance 'cl-spec:function-spec :name 'self-contract
                                   :argument-specs '((x integer)) :return-spec 'integer))
          (generator (make-instance 'cl-spec:custom-generator :name 'self-generator
                                    :function (lambda () 1))))
      ;; Each protocol function's documented return value is part of the law:
      ;; a write returns the stored definition, a lookup its definition and T,
      ;; and a lookup of an absent name NIL and NIL.
      (and (eq spec (cl-spec:registry-register-spec registry 'self-spec spec))
           (eq property (cl-spec:registry-register-property registry 'self-property property))
           (eq contract (cl-spec:registry-register-function-spec
                         registry 'self-contract contract))
           (eq generator (cl-spec:registry-register-generator
                          registry 'self-generator generator))
           (multiple-value-call #'found-definition-p
             spec (cl-spec:registry-find-spec registry 'self-spec))
           (multiple-value-call #'found-definition-p
             property (cl-spec:registry-find-property registry 'self-property))
           (multiple-value-call #'found-definition-p
             contract (cl-spec:registry-find-function-spec registry 'self-contract))
           (multiple-value-call #'found-definition-p
             generator (cl-spec:registry-find-generator registry 'self-generator))
           (multiple-value-call #'found-definition-p
             nil (cl-spec:registry-find-spec registry 'self-absent))
           (multiple-value-call #'found-definition-p
             nil (cl-spec:registry-find-property registry 'self-absent))
           (multiple-value-call #'found-definition-p
             nil (cl-spec:registry-find-function-spec registry 'self-absent))
           (multiple-value-call #'found-definition-p
             nil (cl-spec:registry-find-generator registry 'self-absent))
           (member 'self-spec (cl-spec:registry-list-specs registry))
           (member 'self-property (cl-spec:registry-list-properties registry))
           (member 'self-contract (cl-spec:registry-list-function-specs registry))
           (member 'self-generator (cl-spec:registry-list-generators registry)))))
  (defproperty registry-reverse-indexes-track-redefinition ()
    "Re-registering a property retracts its previous target and tag index entries (§8)."
    (:about cl-spec:properties-for cl-spec:properties-with-tag cl-spec:register-property)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let* ((registry (make-registry-under-test))
           (first (make-instance 'cl-spec:property
                                 :name 'self-property
                                 :arguments '((x integer))
                                 :targets (list 'self-target-a)
                                 :tags (list 'self-tag-a)
                                 :function (lambda (x) (declare (ignore x)) t)))
           (second (make-instance 'cl-spec:property
                                  :name 'self-property
                                  :arguments '((x integer))
                                  :targets '(self-target-b)
                                  :tags '(self-tag-b)
                                  :function (lambda (x) (declare (ignore x)) t))))
      (cl-spec:register-property first registry)
      ;; The two indexes are separate (§8): a target is not a tag, so each query
      ;; must miss the key the other one indexes.  A registry answering both
      ;; from one index, or from their union, fails here.
      (let ((indexed (and (member 'self-property
                                  (cl-spec:properties-for 'self-target-a registry))
                          (member 'self-property
                                  (cl-spec:properties-with-tag 'self-tag-a registry))
                          (null (cl-spec:properties-for 'self-tag-a registry))
                          (null (cl-spec:properties-with-tag 'self-target-a registry)))))
        ;; Clients can reuse the lists exposed by the registered property's readers.
        (setf (car (cl-spec:property-targets first)) 'self-target-b
              (car (cl-spec:property-tags first)) 'self-tag-b)
        (cl-spec:register-property second registry)
        (and indexed
             (null (cl-spec:properties-for 'self-target-a registry))
             (null (cl-spec:properties-with-tag 'self-tag-a registry))
             (member 'self-property (cl-spec:properties-for 'self-target-b registry))
             (member 'self-property
                     (cl-spec:properties-with-tag 'self-tag-b registry))
             (null (cl-spec:properties-for 'self-tag-b registry))
             (null (cl-spec:properties-with-tag 'self-target-b registry))))))
  (defproperty registry-clear-empties ((spec spec-object) (property generated-definition))
    "CLEAR-REGISTRY leaves every index and lookup empty (§8)."
    (:about cl-spec:clear-registry cl-spec:list-specs cl-spec:list-properties
            cl-spec:properties-for cl-spec:properties-with-tag)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((registry (make-registry-under-test)))
      ;; Every definition kind is stored before the clear, so a store the clear
      ;; forgets is observed rather than trivially empty.
      (cl-spec:registry-register-spec registry 'self-spec spec)
      (cl-spec:registry-register-property registry 'self-property property
                                          :targets '(self-target) :tags '(self-tag))
      (cl-spec:registry-register-function-spec registry 'self-contract (self-sort-contract))
      (cl-spec:registry-register-generator registry 'self-generator (self-sort-generator))
      (and (eq registry (cl-spec:registry-clear registry))
           (null (cl-spec:registry-list-specs registry))
           (null (cl-spec:registry-list-properties registry))
           (null (cl-spec:registry-list-function-specs registry))
           (null (cl-spec:registry-list-generators registry))
           (null (cl-spec:registry-properties-for registry 'self-target))
           (null (cl-spec:registry-properties-with-tag registry 'self-tag))
           (not (nth-value 1 (cl-spec:registry-find-spec registry 'self-spec)))
           (not (nth-value 1 (cl-spec:registry-find-property registry 'self-property)))
           (not (nth-value 1 (cl-spec:registry-find-function-spec registry 'self-contract)))
           (not (nth-value 1 (cl-spec:registry-find-generator registry 'self-generator))))))
  (defproperty registry-queries-return-sorted-names ()
    "Every REGISTRY-* list and reverse-index query returns names sorted (§8).

The names are registered out of order, so an implementation answering in
insertion order or its reverse is observed.  They share one home package, so the
expected order is by symbol name alone and is computed here, not by the registry."
    (:about cl-spec:list-specs cl-spec:list-properties cl-spec:list-function-specs
            cl-spec:list-generators cl-spec:properties-for cl-spec:properties-with-tag)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((registry (make-registry-under-test))
           (names '(self-sort-b self-sort self-sort-a))
           (expected (sort (copy-list names) #'string< :key #'symbol-name)))
      (dolist (name names)
        (cl-spec:registry-register-spec registry name (normalize-spec-form 'integer))
        (cl-spec:registry-register-function-spec registry name (self-sort-contract name))
        (cl-spec:registry-register-generator registry name (self-sort-generator name))
        (cl-spec:registry-register-property registry name (self-sort-property name)
                                            :targets '(self-sort-target)
                                            :tags '(self-sort-tag)))
      (every (lambda (observed) (equal expected observed))
             (list (cl-spec:registry-list-specs registry)
                   (cl-spec:registry-list-function-specs registry)
                   (cl-spec:registry-list-generators registry)
                   (cl-spec:registry-list-properties registry)
                   (cl-spec:registry-properties-for registry 'self-sort-target)
                   (cl-spec:registry-properties-with-tag registry 'self-sort-tag)))))
  (defproperty registry-writes-replace-by-name ()
    "A second write under a name replaces the first for every definition kind (§8)."
    (:about cl-spec:register-spec cl-spec:register-function-spec cl-spec:register-generator
            cl-spec:find-spec cl-spec:find-function-spec cl-spec:find-generator)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let ((registry (make-registry-under-test))
          (first-spec (normalize-spec-form 'integer))
          (second-spec (normalize-spec-form 'string))
          (first-contract (self-sort-contract))
          (second-contract (self-sort-contract))
          (first-generator (self-sort-generator))
          (second-generator (self-sort-generator)))
      (cl-spec:registry-register-spec registry 'self-spec first-spec)
      (cl-spec:registry-register-function-spec registry 'self-contract first-contract)
      (cl-spec:registry-register-generator registry 'self-generator first-generator)
      (and (eq second-spec (cl-spec:registry-register-spec registry 'self-spec second-spec))
           (eq second-contract (cl-spec:registry-register-function-spec
                                registry 'self-contract second-contract))
           (eq second-generator (cl-spec:registry-register-generator
                                 registry 'self-generator second-generator))
           (multiple-value-call #'found-definition-p
             second-spec (cl-spec:registry-find-spec registry 'self-spec))
           (multiple-value-call #'found-definition-p
             second-contract (cl-spec:registry-find-function-spec registry 'self-contract))
           (multiple-value-call #'found-definition-p
             second-generator (cl-spec:registry-find-generator registry 'self-generator))
           (equal '(self-spec) (cl-spec:registry-list-specs registry))
           (equal '(self-contract) (cl-spec:registry-list-function-specs registry))
           (equal '(self-generator) (cl-spec:registry-list-generators registry)))))
  (defproperty registry-keys-are-symbols-not-names ()
    "Same-named symbols of two packages are distinct entries, listed in package order (§8).

Both names are registered for every definition kind and indexed under one
target and tag.  Each must stay independently findable, and every list and
reverse-index query must order them by name and then by home package name."
    (:about cl-spec:find-spec cl-spec:find-property cl-spec:find-function-spec
            cl-spec:find-generator cl-spec:list-specs cl-spec:list-properties
            cl-spec:list-function-specs cl-spec:list-generators
            cl-spec:properties-for cl-spec:properties-with-tag)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((registry (make-registry-under-test))
           (local 'self-duplicate-item)
           (foreign *foreign-duplicate-name*)
           (expected (sort (list local foreign) #'string<
                           :key (lambda (name)
                                  (package-name (symbol-package name)))))
           (definitions
             (loop for name in (list local foreign)
                   collect (list name
                                 (normalize-spec-form (if (eq name local) 'integer 'string))
                                 (self-sort-contract name)
                                 (self-sort-generator name)
                                 (self-sort-property name)))))
      (dolist (entry definitions)
        (destructuring-bind (name spec contract generator property) entry
          (cl-spec:registry-register-spec registry name spec)
          (cl-spec:registry-register-function-spec registry name contract)
          (cl-spec:registry-register-generator registry name generator)
          (cl-spec:registry-register-property registry name property
                                              :targets '(self-sort-target)
                                              :tags '(self-sort-tag))))
      (and (string= (symbol-name local) (symbol-name foreign))
           (not (eq local foreign))
           (every (lambda (entry)
                    (destructuring-bind (name spec contract generator property) entry
                      (and (multiple-value-call #'found-definition-p
                             spec (cl-spec:registry-find-spec registry name))
                           (multiple-value-call #'found-definition-p
                             contract (cl-spec:registry-find-function-spec registry name))
                           (multiple-value-call #'found-definition-p
                             generator (cl-spec:registry-find-generator registry name))
                           (multiple-value-call #'found-definition-p
                             property (cl-spec:registry-find-property registry name)))))
                  definitions)
           (every (lambda (observed) (equal expected observed))
                  (list (cl-spec:registry-list-specs registry)
                        (cl-spec:registry-list-function-specs registry)
                        (cl-spec:registry-list-generators registry)
                        (cl-spec:registry-list-properties registry)
                        (cl-spec:registry-properties-for registry 'self-sort-target)
                        (cl-spec:registry-properties-with-tag registry 'self-sort-tag)))))))

(defun cl-spec/specs/registry:register-registry-replacement-property ()
  "Register the preservation law for unrelated index memberships."
  (defproperty registration-replacement-preserves-unrelated-indexes ()
    "A same-name write retracts only the subject's stale keys and keeps the sentinel's."
    (:about cl-spec:registry-register-property cl-spec:properties-for
            cl-spec:properties-with-tag)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((registry (make-registry-under-test))
           (subject (self-registration-name :subject))
           (sentinel (self-registration-name :sentinel))
           (shared-target (self-registration-name :shared-target))
           (old-target (self-registration-name :old-target))
           (new-target (self-registration-name :new-target))
           (shared-tag (self-registration-name :shared-tag))
           (old-tag (self-registration-name :old-tag))
           (new-tag (self-registration-name :new-tag))
           (first (make-instance 'cl-spec:property :name subject
                                 :arguments '((x integer))
                                 :function (lambda (x) (declare (ignore x)) t)))
           (second (make-instance 'cl-spec:property :name subject
                                  :arguments '((x integer))
                                  :function (lambda (x) (declare (ignore x)) t))))
      (cl-spec:registry-register-property registry sentinel
        (make-instance 'cl-spec:property :name sentinel :arguments '((x integer))
                       :function (lambda (x) (declare (ignore x)) t))
        :targets (list shared-target) :tags (list shared-tag))
      (cl-spec:registry-register-property registry subject first
        :targets (list shared-target old-target)
        :tags (list shared-tag old-tag))
      (let ((before (cl-spec:registry-list-properties registry)))
        (cl-spec:registry-register-property registry subject second
          :targets (list new-target shared-target)
          :tags (list new-tag shared-tag))
        (and (eq second (nth-value 0 (cl-spec:registry-find-property registry subject)))
             (= (length before) (length (cl-spec:registry-list-properties registry)))
             (null (set-exclusive-or before (cl-spec:registry-list-properties registry)))
             (null (cl-spec:properties-for old-target registry))
             (member subject (cl-spec:properties-for new-target registry))
             (member subject (cl-spec:properties-for shared-target registry))
             (member sentinel (cl-spec:properties-for shared-target registry))
             (null (cl-spec:properties-with-tag old-tag registry))
             (member subject (cl-spec:properties-with-tag new-tag registry))
             (member sentinel (cl-spec:properties-with-tag shared-tag registry)))))))

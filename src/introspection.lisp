;;;; src/introspection.lisp
;;;;
;;;; Introspection API (specification §38).  Structured data is the primary
;;;; representation, because the intended first-class consumer is a coding
;;;; agent rather than a human reading a REPL transcript.  The human-readable
;;;; DESCRIBE-* views in src/describe.lisp are projections of this data.

(defpackage #:cl-spec/src/introspection
  (:use #:cl)
  (:import-from #:cl-spec/src/state-frame #:state-frame-clauses)
  (:import-from #:cl-spec/src/function-spec #:function-spec-fixture)
  (:import-from #:cl-spec/src/fixture #:fixture-data #:fixture-recipe-spec)
  (:import-from #:cl-spec/src/call-schema
                #:call-arguments-spec #:call-arguments-spec-layout #:call-layout-data
                #:call-layout-policy-data
                #:call-layout-bindings #:argument-binding-name #:argument-binding-spec
                #:argument-binding-kind #:argument-binding-supplied-name #:argument-binding-keyword)
  (:import-from #:cl-spec/src/field-spec
                #:field-spec #:keyed-field-spec #:object-spec #:object-spec-class-name
                #:field-spec-closed-p #:field-key-test #:field-descriptions)
  (:import-from #:cl-spec/src/tagged-union
                #:tagged-union-spec #:tagged-union-tag-reader #:branch-descriptions)
  (:import-from #:cl-spec/src/map-spec
                #:map-of-spec #:map-spec-key-test #:map-count-constraint-plist)
  (:import-from #:cl-spec/src/schema #:definition-metadata)
  (:import-from #:cl-spec/src/execution #:snapshot-value)
  (:import-from #:cl-spec/src/registry
                #:*registry*
                #:check-registry
                #:find-spec
                #:find-function-spec
                #:find-property
                #:properties-for)
  (:import-from #:cl-spec/src/utils/arguments #:check-argument)
  (:import-from #:cl-spec/src/ir
                #:spec
                #:spec-name
                #:spec-kind
                #:spec-source-form
                #:spec-source-location
                #:spec-children
                #:spec-generator-name
                #:type-spec
                #:type-spec-type-specifier
                #:reference-spec
                #:reference-spec-target
                #:predicate-spec
                #:predicate-spec-predicate
                #:member-spec
                #:member-spec-values
                #:range-spec
                #:range-constraints
                #:instance-of-spec
                #:instance-of-spec-class-name
                #:bounded-collection-spec
                #:collection-constraint-plist)
  (:import-from #:cl-spec/src/resolve
                #:resolve-spec
                #:resolve-property)
  (:import-from #:cl-spec/src/function-spec
                #:resolve-function-spec
                #:function-spec-name
                #:function-spec-call-layout
                #:function-spec-argument-generator #:function-spec-argument-schema
                #:function-spec-return-spec #:function-spec-signal-spec
                #:function-spec-preconditions
                #:function-spec-postconditions #:function-spec-post-value-variables
                #:function-spec-documentation
                #:function-spec-source-form
                #:function-spec-source-location
                #:function-spec-metadata
                #:function-spec-cases
                #:function-spec-capture-bindings
                #:function-spec-state-postconditions #:function-spec-state-frame
                #:function-case-name #:function-case-documentation
                #:function-case-when-forms #:function-case-outcome-kind
                #:function-case-outcome-spec #:function-case-signal-spec
                #:function-case-postconditions
                #:function-case-post-value-variables
                #:function-case-state-postconditions
                #:function-spec-condition-names #:function-case-condition-names)
  (:import-from #:cl-spec/src/property
                #:property-name
                #:property-arguments
                #:property-targets
                #:property-kind
                #:property-tags
                #:property-documentation
                #:property-body
                #:property-source-form
                #:property-source-location
                #:property-trials
                #:property-metadata)
  (:import-from #:cl-spec/src/utils/source-location
                #:source-location-file
                #:source-location-package)
  (:export #:spec-data
           #:property-data
           #:function-spec-data
           #:semantic-data))

(in-package #:cl-spec/src/introspection)

(defun source-location->data (location)
  "Return LOCATION as a plain plist, or NIL when there is no location.

Expanding it here is what keeps the opaque location object out of the public
introspection API."
  (when location
    (list :file (source-location-file location)
          :package (source-location-package location))))

(defgeneric node-attributes (spec)
  (:documentation "Return the SPEC-DATA keys specific to SPEC's node type.

Every per-node method combines with CALL-NEXT-METHOD rather than returning a fresh
list, so a key added to the base method reaches every node type.  A method that
replaces the base one drops it silently on the kinds that have a method of their
own -- which is how :GENERATOR went missing from six node kinds before it moved to
SPEC->DATA, where the definition-level attributes live (PR review)."))

(defmethod node-attributes ((spec call-arguments-spec))
  (let ((layout (call-arguments-spec-layout spec)))
    (append (list :bindings (call-layout-data layout))
            (call-layout-policy-data layout))))

(defmethod node-attributes ((spec spec))
  nil)

(defmethod node-attributes ((spec type-spec))
  (list* :type (type-spec-type-specifier spec) (call-next-method)))

(defmethod node-attributes ((spec reference-spec))
  (list* :target (reference-spec-target spec) (call-next-method)))

(defmethod node-attributes ((spec predicate-spec))
  (list* :predicate (predicate-spec-predicate spec) (call-next-method)))

(defmethod node-attributes ((spec member-spec))
  (list* :values (member-spec-values spec) (call-next-method)))

(defmethod node-attributes ((spec range-spec))
  (multiple-value-bind (minimum maximum base-type) (range-constraints spec)
    (list* :base-type base-type :min minimum :max maximum (call-next-method))))

(defmethod node-attributes ((spec instance-of-spec))
  (list* :class-name (instance-of-spec-class-name spec) (call-next-method)))

(defmethod node-attributes ((spec bounded-collection-spec))
  (append (collection-constraint-plist spec) (call-next-method)))

(defmethod node-attributes ((spec field-spec))
  (list* :closed (field-spec-closed-p spec) :fields (field-descriptions spec)
         (call-next-method)))

(defmethod node-attributes ((spec keyed-field-spec))
  (list* :test (field-key-test spec) (call-next-method)))

(defmethod node-attributes ((spec object-spec))
  (list* :class-name (object-spec-class-name spec) (call-next-method)))

(defmethod node-attributes ((spec tagged-union-spec))
  (list* :tag-reader (tagged-union-tag-reader spec)
         :branches (branch-descriptions spec)
         (call-next-method)))

(defmethod node-attributes ((spec map-of-spec))
  (append (list :test (map-spec-key-test spec))
          (map-count-constraint-plist spec)
          (list :key-child-index 0 :value-child-index 1)
          (call-next-method)))

(defun spec->data (spec &optional (registry *registry*) envelope-p)
  "Return the SPEC-DATA plist for one IR node, recursing into its children.

ENVELOPE-P adds the seven schema metadata keys to this node only. Nested nodes
remain IR projections, so rendering them does not repeat digest or backend probes.

The generator is emitted here because it belongs to the definition rather than to
the node type, next to :NAME and :KIND.  It was in the base NODE-ATTRIBUTES method
first, where the per-node methods dropped it for every TYPE, RANGE, MEMBER,
PREDICATE, INSTANCE-OF and REFERENCE spec; those methods combine with
CALL-NEXT-METHOD now, but a definition-level key still belongs on this side."
  (append (if envelope-p (definition-metadata spec :registry registry)
              (list :entity-kind :spec))
          (list :name (spec-name spec)
                :kind (spec-kind spec)
                :generator (spec-generator-name spec))
          (node-attributes spec)
          (list :source-form (spec-source-form spec)
                :source-location (source-location->data (spec-source-location spec)))
          (let ((children (spec-children spec)))
            (when children
              (list :children (mapcar (lambda (child) (spec->data child registry)) children))))))

(defun copied-append (&rest lists)
  "Return (APPEND LISTS...) copied with SNAPSHOT-VALUE.

A projection is built from the definition's own stored forms and tables; handing
those out would let a caller who edits the data rewrite the registered
definition without its compiled functions, digest or trial budget following."
  (snapshot-value (apply #'append lists)))

(defun spec-data (spec-designator &key (registry *registry*))
  "Return a plist describing the registered spec named by SPEC-DESIGNATOR.

  (:name <symbol> :entity-kind :spec :kind <keyword> :generator <symbol or NIL>
   <node specific keys> :source-form <form>
   :source-location (:file <string> :package <string>)
   :children (<nested plist> ...))

:CHILDREN is present only on nodes that have children. A constrained LIST-OF or
VECTOR-OF adds :MIN-LENGTH, :MAX-LENGTH and :UNIQUE for the constraints it
declares; an unconstrained collection carries none of them. The root additionally
has :SCHEMA-VERSION, :RECORD-KIND, :ENTITY-KIND, :DEFINITION-DIGEST,
:DEFINITION-DIGEST-COMPLETE, :DEFINITION-DIGEST-COVERS and :CAPABILITIES (see
SCHEMA-INFO, specification §38.1). Children are plain IR projections.

The plist is a fresh copy: changing it does not change the registered spec."
  (setf registry (check-registry registry 'spec-data))
  (snapshot-value (spec->data (resolve-spec spec-designator registry) registry t)))

(defun property-data (property-designator &key (registry *registry*))
  "Return a plist describing the registered property named by PROPERTY-DESIGNATOR.

  (:name <symbol> :entity-kind :property :kind <author classification>
   :targets (<symbol> ...) :tags (<tag> ...)
   :documentation <string> :trials <plist>
   :arguments ((:variable <symbol> :spec <spec-data plist>) ...)
   :body (<form> ...) :source-form <form>
   :source-location (:file <string> :package <string>) :metadata <plist>)

The root additionally carries the seven schema envelope keys described by
SCHEMA-INFO: :SCHEMA-VERSION, :RECORD-KIND, :ENTITY-KIND, :DEFINITION-DIGEST,
:DEFINITION-DIGEST-COMPLETE, :DEFINITION-DIGEST-COVERS and :CAPABILITIES.
Nested specs are plain IR projections. :TRIALS is a profile table in this
definition record; result records carry executed counts under that key.
The body is the author's source rather than the compiled function (§39).

The plist is a fresh copy: changing it, its trial table or its forms does not
change the registered property."
  (setf registry (check-registry registry 'property-data))
  (let ((property (resolve-property property-designator registry)))
    (snapshot-value
     (append (definition-metadata property :registry registry)
             (list :name (property-name property)
                   :kind (property-kind property)
                   :targets (property-targets property)
                   :tags (property-tags property)
                   :documentation (property-documentation property)
                   :trials (property-trials property)
                   :arguments
                   (loop for (variable spec) in (property-arguments property)
                         collect (list :variable variable :spec (spec->data spec registry)))
                   :body (property-body property)
                   :source-form (property-source-form property)
                   :source-location (source-location->data (property-source-location property))
                   :metadata (property-metadata property))))))

(defun function-spec-data (function-spec-designator &key (registry *registry*))
  "Return a plist describing the contract registered for FUNCTION-SPEC-DESIGNATOR.

  (:name <symbol> :entity-kind :function-spec :kind :function-spec
   :documentation <string-or-nil>
   :arguments ((:variable <symbol> :spec <spec-data plist>) ...)
   :argument-generator <symbol-or-nil> :argument-schema <tuple spec-data>
   :preconditions (<form> ...) :returns <spec-data plist or NIL>
   :signals <spec-data plist or NIL>
   :postconditions (<form> ...) :source-form <form>
   :source-location (:file <string> :package <string>) :metadata <plist>
   [:capture ((:name <symbol> :form <form>) ...)]
   [:state-post (<form> ...)]
   [:modifies ((<observer> <key-form> ...) ...)]
   [:condition-names (<clause> (<entry-or-nil> ...) ...)]
   [:case-selection :exclusive
    :cases ((:name <keyword> :documentation <string-or-nil> :when <form>
             :outcome :returns-or-:signals-or-:either
             :returns <spec-data plist or NIL> :signals <spec-data plist or NIL>
             :postconditions (<form> ...)
             [:state-post (<form> ...)]
             [:post-value-variables (<symbol> ...)]
             [:condition-names (<clause> (<entry-or-nil> ...) ...)]) ...)])

A case-carrying contract adds :CASE-SELECTION and its ordered :CASES.  A case whose
:OUTCOME is :EITHER fills both :RETURNS and :SIGNALS; any other fills one.  A case-less
contract omits both keys, so its projection is exactly what it was.  Case guards
and case postconditions are compiled functions and are never projected; their
source forms are.

:CAPTURE lists the ordered capture bindings as declarations, not the values
observed at run time, and :STATE-POST lists the state-post forms.  A contract
that declares neither omits both keys, so its projection is unchanged.  Producing
this data runs no capture form, guard, state-post or target.

This is the projection that answers the two questions a caller asks before
editing a function: which inputs it accepts, and which output it must return
(§28).  :ARGUMENTS, :RETURNS and :SIGNALS carry normalized IR rather than the designators
as written, so a consumer reads one shape whether the contract named a spec or
inlined it.

:PRE and :POST are the forms as written.  Their compiled counterparts are not
projected: a function cannot be read, and a caller who wants to know whether
they hold runs CHECK-FUNCTION rather than inspecting them.

The root additionally carries :SCHEMA-VERSION, :RECORD-KIND, :ENTITY-KIND,
:DEFINITION-DIGEST, :DEFINITION-DIGEST-COMPLETE, :DEFINITION-DIGEST-COVERS and
:CAPABILITIES (SCHEMA-INFO, §38.1). These envelope keys are always present.
Argument, return, signals and argument-schema nodes are plain IR projections.
Fixed return declarations use :KIND :VALUES with ordered children. Explicit
:POST-VALUES adds :POST-VALUE-VARIABLES; ordinary :POST omits that key.

:CONDITION-NAMES appears only when a :PRE, :POST or :STATE-POST form was written
as a named condition.  It maps each such clause (:PRE, :POST or :STATE-POST) to
a list aligned with that clause's forms, in which an entry is NIL for an
unnamed form or (:NAME KEYWORD [:DOCUMENTATION STRING]).  The forms under
:PRECONDITIONS, :POSTCONDITIONS and :STATE-POST stay the bare forms that run,
so a contract without names projects exactly as before.

The plist is a fresh copy: changing it or its forms does not change the
registered contract, whose compiled functions could not follow the change."
  (setf registry (check-registry registry 'function-spec-data))
  (let ((contract (resolve-function-spec function-spec-designator registry)))
    (copied-append (let ((metadata (definition-metadata contract :registry registry)))
              (remf metadata :fixture)
              metadata)
            (when (function-spec-fixture contract)
              (list :fixture
                    (append (fixture-data (function-spec-fixture contract))
                            (list :recipe-spec
                                  (spec->data (fixture-recipe-spec
                                               (function-spec-fixture contract))
                                              registry)))))
            (when (function-spec-state-frame contract)
              (list :modifies (state-frame-clauses (function-spec-state-frame contract))))
            (unless (eq :primary (function-spec-post-value-variables contract))
              (list :post-value-variables (function-spec-post-value-variables contract)))
            (when (function-spec-cases contract)
              ;; Ordered and explicit, because the data is what a caller reads
              ;; before editing a contract; the executable guards and case
              ;; postconditions stay out of the projection.  Keys are added only
              ;; when cases exist, so a case-less projection is unchanged.
              (list :case-selection :exclusive
                    :cases (loop for case in (function-spec-cases contract)
                                 for kind = (function-case-outcome-kind case)
                                 collect
                                 (append
                                  (list :name (function-case-name case)
                                        :documentation (function-case-documentation case)
                                        :when (first (function-case-when-forms case))
                                        :outcome kind
                                        :returns (unless (eq :signals kind)
                                                   (spec->data (function-case-outcome-spec case)
                                                               registry))
                                        :signals (unless (eq :returns kind)
                                                   (spec->data
                                                    (or (function-case-signal-spec case)
                                                        (function-case-outcome-spec case))
                                                    registry))
                                        :postconditions (function-case-postconditions case))
                                  (unless (eq :primary
                                              (function-case-post-value-variables case))
                                    (list :post-value-variables
                                          (function-case-post-value-variables case)))
                                  (when (function-case-state-postconditions case)
                                    (list :state-post
                                          (function-case-state-postconditions case)))
                                  (when (function-case-condition-names case)
                                    (list :condition-names
                                          (function-case-condition-names case)))))))
            (when (function-spec-capture-bindings contract)
              (list :capture
                    (loop for (name form) in (function-spec-capture-bindings contract)
                          collect (list :name name :form form))))
            (when (function-spec-state-postconditions contract)
              (list :state-post (function-spec-state-postconditions contract)))
            (when (function-spec-condition-names contract)
              (list :condition-names (function-spec-condition-names contract)))
            (list :name (function-spec-name contract)
                  ;; KIND is retained for compatibility; ENTITY-KIND routes records.
                  :kind :function-spec
                  :documentation (function-spec-documentation contract)
                  :arguments
                  (loop for binding in (call-layout-bindings (function-spec-call-layout contract))
                        collect
                        (append (list :variable (argument-binding-name binding)
                                      :spec (spec->data (argument-binding-spec binding) registry))
                                (unless (eq :required (argument-binding-kind binding))
                                  (list :kind (argument-binding-kind binding)
                                        :supplied-p (argument-binding-supplied-name binding)))
                               (when (eq :key (argument-binding-kind binding))
                                 (list :keyword (argument-binding-keyword binding)))))
                  :argument-generator (function-spec-argument-generator contract)
                  :argument-schema (spec->data (function-spec-argument-schema contract) registry)
                  :preconditions (function-spec-preconditions contract)
                  :returns (let ((spec (function-spec-return-spec contract)))
                             (when spec (spec->data spec registry)))
                  :signals (let ((spec (function-spec-signal-spec contract)))
                             (when spec (spec->data spec registry)))
                  :postconditions (function-spec-postconditions contract)
                  :source-form (function-spec-source-form contract)
                  :source-location (source-location->data (function-spec-source-location contract))
                  :metadata (function-spec-metadata contract)))))

(defun semantic-data (symbol &key (registry *registry*))
  "Return a routing table of what REGISTRY knows about SYMBOL.

  (:symbol <symbol> :package <string-or-nil>
   :spec <symbol-or-nil> :function-spec <symbol-or-nil>
   :property <symbol-or-nil> :properties-about (<symbol> ...))

Every value is a name, or a list of names, never expanded content: pass
:SPEC to SPEC-DATA, and each of :PROPERTIES-ABOUT to PROPERTY-DATA, to fetch
the content itself. cl-mcp runs in the same Lisp image as cl-spec, so a
follow-up lookup is a function call rather than a round trip -- there is no
argument for inlining here that a round trip would otherwise supply. And
PROPERTY-DATA carries a property's body and source form while SPEC-DATA is
small, so inlining either here would make this response's size vary by an
order of magnitude depending on which symbol was asked about.

:SPEC and :FUNCTION-SPEC hold SYMBOL itself when something is registered under
it, NIL otherwise. This is redundant today, since lookup is by identity, but
it keeps the shape stable if lookup ever stops being identity, and lets the
caller pass the value straight into a follow-up call. :PROPERTY holds SYMBOL
when SYMBOL is itself the name of a registered property, which is a different
relationship from :PROPERTIES-ABOUT: the sorted names of properties registered
*about* SYMBOL (see PROPERTIES-FOR). A symbol can be both at once.

:PACKAGE is the name of SYMBOL's home package, or NIL when SYMBOL is
uninterned (specification §8).

SEMANTIC-DATA never signals for an unknown symbol: it returns the full shape
with every value NIL or empty. This is a deliberate asymmetry with SPEC-DATA,
which signals UNKNOWN-SPEC for an unregistered name. Callers such as cl-mcp's
describe_symbol call this on arbitrary symbols, most of which have nothing
registered, so signalling would force every caller to handle a condition for
what is the common case.

That guarantee covers an unknown symbol, not an unknown value: SYMBOL must be
a symbol, and passing anything else signals INVALID-ARGUMENT, a TYPE-ERROR,
before any lookup runs. A caller that takes a name from outside the image --
from JSON, say -- resolves it to a symbol first. Every key listed above is
always present, whatever its value: a key that appears and disappears with its
value would break JSON consumers, matching the rule SPEC-DATA already
follows."
  (check-argument symbol 'symbol 'semantic-data :symbol)
  (setf registry (check-registry registry 'semantic-data))
  (list :symbol symbol
        :package (let ((package (symbol-package symbol)))
                   (when package (package-name package)))
        :spec (when (nth-value 1 (find-spec symbol registry)) symbol)
        :function-spec (when (nth-value 1 (find-function-spec symbol registry)) symbol)
        :property (when (nth-value 1 (find-property symbol registry)) symbol)
        :properties-about (properties-for symbol registry)))

;;;; specs.lisp

(defpackage #:cl-spec/specs
  (:use #:cl)
  (:import-from #:cl-spec/src/property #:trial-profile-p)
  (:import-from #:cl-spec/src/registry #:registry-find-spec #:registry-refusal-method-p)
  (:import-from #:cl-spec/src/resolve #:resolve-spec)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/state-machine #:state-machine-property #:command-trace-p)
  (:import-from #:cl-spec/src/execution
                #:same-value-p #:trial-observation-lifecycle #:trial-observation-call-evidence
                #:observation-failure-phase)
  (:import-from #:cl-spec/src/function-spec
                #:fixture-check-result-observation #:fixture-check-result-name
                #:fixture-check-result-coverage)
  (:import-from #:cl-spec/src/utils/artifact-values
                #:serialize-artifact-value #:deserialize-artifact-value #:artifact-value-error)
  (:import-from #:cl-spec/main
                #:compile-explainer
                #:compile-validator
                #:defgenerator
                #:defproperty
                #:defspec
                #:defspec-function
                #:explain-data
                #:find-spec
                #:judge-contract-result
                #:normalize-spec-form
                #:invalid-spec-form #:invalid-spec-form-reason
                #:properties-for
                #:semantic-data
                #:spec
                #:spec-data
                #:spec-kind
                #:spec-source-form
                #:spec-violation
                #:spec-violation-errors
                #:spec-violation-value
                #:validate
                #:validp)
  (:import-from #:cl-spec/self-generation-fixtures
                #:structured-generation-forms #:tagged-generation-form
                #:structured-counterexample-contracts #:retained-counterexample-valid-p
                #:generation-exhaustion-observations)
  (:import-from #:cl-spec/self-spec-fixtures
                #:*function-projection-expectations*
                #:*registration-scenario-kinds*
                #:*scripted-registration-scenarios*
                #:*scripted-state-inputs*
                #:*scripted-validate-inputs*
                #:*state-projection-expectations*
                #:*registry-constructor*
                #:*foreign-duplicate-name*
                #:function-projection-fixtures
                #:make-registry-under-test
                #:next-registration-scenario-kind
                #:registration-index-shape-p
                #:call-with-registration-frame
                #:registration-frame-allowed-keys
                #:registration-frame-arguments
                #:registration-frame-table
                #:registration-scenario-state-p
                #:registration-scenario-tags-p
                #:registration-scenario-targets-p
                #:self-registration-name
                #:self-state-observed-target
                #:*self-state-balance*
                #:*self-state-calls*
                #:*self-state-scenario*
                #:state-projection-fixtures
                #:validate-corpus-entry #:validation-reference-example)
  (:export #:register-instrumentation-specifications #:register-specifications
           #:contract-names #:property-names #:evidence-policy
           #:*registry-constructor* #:registry-implementation-p
           #:registry-conformance-names #:check-registry-implementation))

(in-package #:cl-spec/specs)

(defclass self-object-sample ()
  ((id :initarg :id :reader self-object-sample-id))
  (:documentation "Fixture that the OBJECT-OF normalization laws observe through a reader."))

(defun draw-form ()
  "Draw a finite DSL example spanning scalar and composite specs."
  (let ((bound (1+ (random 20))))
    (case (random 18)
      (0 'integer) (1 'string) (2 `(range integer ,(- bound) ,bound))
      (3 `(and integer (range ,(- bound) ,bound)))
      (4 '(or integer string)) (5 '(not integer))
      (6 '(nullable integer)) (7 '(list-of integer))
      (8 '(tuple integer string))
      (9 '(member 1 "two" :three))
      (10 '(vector-of integer))
      (11 '(plist (:required (:id integer)) (:closed t)))
      (12 '(plist (:required (:id integer))
                  (:optional (:nickname (nullable string)))))
      (13 '(list-of integer :min-length 1 :max-length 3))
      (14 '(alist (:test equal) (:required (:id integer)) (:closed t)))
      (15 '(hash-table (:test eql) (:required (:id integer))
                       (:optional (:nickname (nullable string)))))
      (16 '(object-of self-object-sample (:required (self-object-sample-id integer))))
      (17 '(tagged-by :kind
             (:left (plist (:required (:kind (member :left)) (:value integer)) (:closed t)))
             (:right (plist (:required (:kind (member :right)) (:value string)) (:closed t))))))))

(defparameter *sampled-dsl-forms*
  (append '(integer string (or integer string) (not integer) (nullable integer)
            (list-of integer) (tuple integer string)
            (member 1 "two" :three) (vector-of integer)
            (plist (:required (:id integer)) (:closed t))
            (plist (:required (:id integer))
                   (:optional (:nickname (nullable string))))
            (list-of integer :min-length 1 :max-length 3)
            (alist (:test equal) (:required (:id integer)) (:closed t))
            (hash-table (:test eql) (:required (:id integer))
                        (:optional (:nickname (nullable string))))
            (object-of self-object-sample (:required (self-object-sample-id integer)))
            (tagged-by :kind
              (:left (plist (:required (:kind (member :left)) (:value integer)) (:closed t)))
              (:right (plist (:required (:kind (member :right)) (:value string)) (:closed t)))))
          (loop for bound from 1 to 20
                append (list `(range integer ,(- bound) ,bound)
                             `(and integer (range ,(- bound) ,bound)))))
  "The finite normalization-law corpus, constructed once when the bundle loads.")

(defun sampled-dsl-form-p (form)
  "Recognize exactly the finite DSL subset used by the normalization laws.
Malformed lists must not enter a law that promises normalization succeeds."
  (not (null (member form *sampled-dsl-forms* :test #'equal))))

(defun draw-artifact-leaf ()
  "Draw one fresh scalar of a kind the AV1 artifact codec supports, signs included."
  (let ((odd (1+ (* 2 (random 500)))))
    (case (random 15)
      (0 nil)
      (1 t)
      (2 (- (/ odd 2)))
      (3 (/ odd 1024))
      (4 (- (random (ash 1 200))))
      ;; Both ends of the 13000-bit range: -2^13000 is in it, +2^13000 is not.
      (5 (if (zerop (random 2))
             (- (ash 1 13000))
             (- (1- (ash 1 13000)) (random 1000))))
      (6 -0.0d0)
      (7 (- (random 1d6)))
      (8 (- (random 1f3)))
      (9 (code-char (random #xD800)))
      (10 (make-array 8 :element-type 'character :initial-contents "say \"hi\""))
      (11 (nth (random 3) '(car :keyword validp)))
      (12 (- (random 100000)))
      (13 (make-array 8 :element-type 'base-char :initial-contents "say \"hi\""))
      (t most-negative-double-float))))

(defun draw-artifact-value (&optional (depth 3))
  "Draw a fresh value the AV1 codec supports: scalars in lists, dotted pairs and vectors.

Every cons, vector and string is new, so the value shares no structure."
  (if (or (zerop depth) (zerop (random 3)))
      (draw-artifact-leaf)
      (case (random 3)
        (0 (loop repeat (random 4) collect (draw-artifact-value (1- depth))))
        (1 (cons (draw-artifact-value (1- depth)) (draw-artifact-value (1- depth))))
        (t (coerce (loop repeat (random 4) collect (draw-artifact-value (1- depth)))
                   'simple-vector)))))

(defun same-artifact-value-p (expected actual)
  "True when ACTUAL is EXPECTED rebuilt: same structure, and EQL scalars of the same type.

This is the oracle the codec law compares against, written without the codec:
EQL tells -0.0 from 0.0, a single from a double float, and -1/2 from 1/2."
  (typecase expected
    (cons (and (consp actual)
               (same-artifact-value-p (car expected) (car actual))
               (same-artifact-value-p (cdr expected) (cdr actual))))
    (simple-string (and (typep actual 'simple-string)
                        (equal (array-element-type expected) (array-element-type actual))
                        (string= expected actual)))
    (simple-vector (and (simple-vector-p actual)
                        (= (length expected) (length actual))
                        (every #'same-artifact-value-p expected actual)))
    (t (eql expected actual))))

(defun draw-value ()
  "Draw heterogeneous finite values, including mismatches for generated specs."
  (let ((integer (- (random 61) 30)))
    (case (random 7)
      (0 integer) (1 nil) (2 t) (3 (make-string (random 6) :initial-element #\x))
      (4 (list integer)) (5 (list integer "x")) (6 (vector integer)))))

(defun resolved-designator-p (value)
  "Recognize spec objects and names currently registered as specs."
  (or (typep value 'spec)
      (and (symbolp value) (nth-value 1 (find-spec value)))))

(defun validation-case (designator value)
  "Classify VALUE with a compiled validator independently of the public call being checked."
  (handler-case
      (let ((spec (resolve-spec designator cl-spec:*registry*)))
        (if (funcall (compile-validator spec) value) :conforming :refused))
    (cl-spec:validation-depth-exceeded () :depth-exceeded)
    (invalid-spec-form () :invalid-spec-form)
    (cl-spec:unknown-spec () :unknown-spec)))

(defun explanation-consistent-p (value)
  "Check the relation between validity and errors after field validation."
  (eq (getf value :valid) (null (getf value :errors))))

(defmacro define-validation-contract (name documentation &body ordinary-cases)
  "Register NAME's normal outcomes and the three conditions a reference check can signal."
  `(defspec-function ,name ,documentation
     (:args (contract-spec (satisfies resolved-designator-p)) (value t))
     (:args-generator validate-corpus-generator)
     (:cases
      ,@ordinary-cases
      (:depth-exceeded (:when (eq :depth-exceeded (validation-case contract-spec value)))
                       (:signals (type cl-spec:validation-depth-exceeded)))
      (:invalid-spec-form (:when (eq :invalid-spec-form (validation-case contract-spec value)))
                          (:signals (type invalid-spec-form)))
      (:unknown-spec (:when (eq :unknown-spec (validation-case contract-spec value)))
                     (:signals (type cl-spec:unknown-spec))))))

(defmacro define-explanation-contract (record-spec)
  "Register RECORD-SPEC by name and embed it in EXPLAIN-DATA's ordinary return case.

A reference in the return declaration would itself exceed a zero reference budget
even when the target could check its input without following a reference."
  `(progn
     (defspec explanation-data ,record-spec)
     (define-validation-contract explain-data
       "A completed explanation preserves the checked value and agrees with validity."
       (:checked (:when (member (validation-case contract-spec value) '(:conforming :refused)))
                 (:returns ,record-spec)
                 (:post (eq value (getf result :value))
                        (eq (validp contract-spec value) (getf result :valid)))))))

(defun invalid-form-condition-p (condition)
  "Require a nonempty diagnostic reason for a malformed DSL form."
  (let ((reason (invalid-spec-form-reason condition)))
    (and (stringp reason) (plusp (length reason)))))

(defun digest-details-consistent-p (data)
  "Check completeness against the digest and collected omission records."
  (if (getf data :definition-digest-complete)
      (and (stringp (getf data :definition-digest)) (null (getf data :digest-omissions)))
      (and (null (getf data :definition-digest)) (consp (getf data :digest-omissions)))))

(defun plist-key-present-p (plist key)
  "True when KEY is an indicator of PLIST, even when its value is NIL.

MEMBER is wrong for this question: it also matches KEY in a value position, so
a record with no :VALUE key could pass merely because some field's value is
:VALUE.  GET-PROPERTIES reports the indicator itself (its first value), which
distinguishes an absent key from one whose value is NIL."
  (multiple-value-bind (indicator value) (get-properties plist (list key))
    (declare (ignore value))
    (not (null indicator))))

(defun diagnostic-type-data-p (value)
  "True for the ordinary-data domain of a capture record's :TYPE.

A named type is a symbol.  An anonymous CLOS class is described by the plist
\(:kind :anonymous-class :metaclass SYMBOL), which never carries the live class
object TYPE-OF may return for an unnamed class."
  (or (symbolp value)
      (and (finite-list-p value)
           (evenp (length value))
           (eq :anonymous-class (getf value :kind))
           (plist-key-present-p value :metaclass)
           (symbolp (getf value :metaclass)))))

(defun capture-value-record-p (record)
  "True for one explicit capture-availability record.

The union is enforced by plist key presence, never by searching values:
:VALUE counts only when it is an indicator, so a record whose :VALUE appears
solely as another field's value is malformed.  :NAME and :AVAILABILITY are
always required.  :COLLECTED requires :VALUE (NIL is a value) and forbids
:REASON and :TYPE.  :UNAVAILABLE forbids :VALUE and requires a keyword :REASON
and a diagnostic :TYPE in DIAGNOSTIC-TYPE-DATA-P's domain."
  (and (finite-list-p record)
       (evenp (length record))
       (plist-key-present-p record :name)
       (symbolp (getf record :name))
       (plist-key-present-p record :availability)
       (case (getf record :availability)
         (:collected (and (plist-key-present-p record :value)
                          (not (plist-key-present-p record :reason))
                          (not (plist-key-present-p record :type))))
         (:unavailable (and (not (plist-key-present-p record :value))
                            (plist-key-present-p record :reason)
                            (keywordp (getf record :reason))
                            (plist-key-present-p record :type)
                            (diagnostic-type-data-p (getf record :type))))
         (t nil))))

(defun capture-values-data-p (values)
  "True when VALUES is an ordered list of explicit capture-value records."
  (and (finite-list-p values) (every #'capture-value-record-p values)))

(defun capture-evidence-consistent-p (evidence)
  "Check a capture report's names, prefix and status against each other.

A completed capture obtained every declared binding; a capture that never ran
obtained none; a failed capture obtained exactly the declared prefix before the
failing binding and names that binding, its position and its condition type."
  (let ((status (getf evidence :status))
        (declared (getf evidence :declared))
        (values (getf evidence :values))
        (error (getf evidence :error)))
    (and (finite-list-p declared)
         (every #'symbolp declared)
         (capture-values-data-p values)
         (let* ((obtained (mapcar (lambda (record) (getf record :name)) values))
                (count (length obtained))
                (prefix (subseq declared 0 (min count (length declared)))))
           (and (equal obtained prefix)
                (case status
                  (:completed (and (= count (length declared)) (null error)))
                  (:not-evaluated (and (zerop count) (null error)))
                  (:error (and (< count (length declared))
                               (consp error)
                               (eql count (getf error :index))
                               (eq (nth count declared) (getf error :binding))
                               (getf error :condition-type)
                               (symbolp (getf error :condition-type))))
                  (t nil)))))))

(defun state-post-evidence-consistent-p (evidence)
  "Check a state-post report's status against its reason and condition.

Every clause key is present, but an unknown position is NIL rather than a guessed
integer, and a form whose value is NIL is still the form that was declared.  A
run that passed carries no reason, position, form or condition type; a run that
never reached the state-post has a reason but no position, form or condition
type; a violation carries no reason or condition type; a signalling form carries
a condition type and no reason.  Only a run that reached the state-post may
report a position or a form, and an unknown position stays NIL.  Unknown keys are
allowed."
  (let ((status (getf evidence :status))
        (reason (getf evidence :reason))
        (case-name (getf evidence :case))
        (index (getf evidence :index))
        (form (getf evidence :form))
        (condition-type (getf evidence :condition-type)))
    (and (or (null case-name) (keywordp case-name))
         (or (null index) (and (integerp index) (not (minusp index))))
         (or (null condition-type) (symbolp condition-type))
         (case status
           (:passed (and (null reason) (null index) (null form) (null condition-type)))
           (:not-evaluated (and reason (keywordp reason)
                                (null index) (null form) (null condition-type)))
           (:violation (and (null reason) (null condition-type)))
           (:error (and (null reason) condition-type (symbolp condition-type)))
           (t nil)))))

(defun registered-function-spec-p (name)
  "Return true when NAME names a function spec in the current registry."
  (and (symbolp name) (nth-value 1 (cl-spec:find-function-spec name))))

(defun registered-property-p (name)
  "Return true when NAME names a property in the current registry."
  (and (symbolp name) (nth-value 1 (cl-spec:find-property name))))

(defun self-instrumentation-target (value)
  "Identity function the instrumentation self-laws wrap and call."
  value)

(defun contract-names ()
  "Return the public functions covered by this executable specification bundle."
  '(cl-spec:check-state-machine cl-spec:format-check-summary
    cl-spec:coverage-schema cl-spec:coverage-data cl-spec:evidence-summary cl-spec:assess-evidence
    cl-spec:check-fixture cl-spec:fixture-check-data validp validate explain-data compile-validator
    compile-explainer spec-data semantic-data normalize-spec-form
    cl-spec:deserialize-counterexample-artifact cl-spec:validate-definition
     cl-spec:custom-generator-shrinker cl-spec:trial-observation-outcome
     cl-spec:registry-register-property
     cl-spec:find-spec cl-spec:definition-digest
     cl-spec:schema-info cl-spec:make-hash-table-registry
     cl-spec:function-spec-data cl-spec:property-data cl-spec:definition-description
     cl-spec:property-call-arguments-p cl-spec:property-named-arguments
     cl-spec:property-argument-schema cl-spec:function-spec-argument-schema
     cl-spec:result-data cl-spec:observation-failure-p
     cl-spec:make-counterexample-artifact cl-spec:recheck-counterexample))

(defun property-names ()
  "Return the executable semantic laws in this specification bundle."
  '(normalization-is-idempotent normalization-preserves-source
    validation-and-explanation-agree compiled-validation-agrees
    validation-preserves-values-or-explains-refusal boolean-composition
    introspection-preserves-spec-semantics digest-details-agree-with-metadata
    rest-projection-agrees-with-target
    compiled-explanation-agrees explanation-rendering-projects-explain-data
    registry-round-trips-definitions registry-reverse-indexes-track-redefinition
    registry-clear-empties registry-queries-return-sorted-names
    registry-writes-replace-by-name registry-keys-are-symbols-not-names
    member-admits-exactly-its-values
    collection-validation-is-elementwise plist-error-paths-identify-the-field
    malformed-declarations-are-refused
    run-property-is-reproducible-from-its-seed
    failure-identities-match-reflexively counterexample-artifacts-round-trip
    collection-constraints-are-enforced
    generated-values-satisfy-their-specs retained-counterexamples-stay-valid
    artifact-values-restore-exactly tagged-unions-check-only-the-tagged-branch
    sample-reports-its-generation-request
    structured-retained-counterexamples-stay-valid
    tagged-generation-reaches-each-declared-branch
    generation-exhaustion-preserves-budget-evidence
    validate-cases-classify-admitted-and-refused
    registration-replacement-preserves-unrelated-indexes
    function-spec-projection-retains-declared-state
    result-projection-retains-state-evidence
    one-shot-check-reuses-the-single-trial-classifier
    one-shot-check-observes-a-named-case-and-state-once
    fixture-reconstruction-is-independent
    counter-machine-reports-first-dropped-increment))

(defun evidence-policy (trials)
  "Return the evidence policy a run of this bundle is held to for a TRIALS budget.

A :PASSED status says only that the observed trials found no violation.  This
policy is the separate claim, checked with CL-SPEC:ASSESS-EVIDENCE, that the run
completed its budget, that every one of its TRIALS reached a passed or failed
verdict, and that each declared case reached at least one verdict.  It inspects
saved facts only; it neither reruns the check nor proves the domain covered."
  (check-type trials (integer 1))
  (list :policy-version 1
        :requirements (list '(:kind :requested-trials-completed)
                            (list :kind :min-checked-trials :count trials)
                            '(:kind :all-declared-cases :min-checked 1))))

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

(defun check-registry-implementation (constructor &key (seeds '(1 42 2026)) (trials 50))
  "Run the registry-protocol contracts and laws against registries CONSTRUCTOR returns.

CONSTRUCTOR is a function of no arguments returning a fresh, empty registry.  It
is called once before any check to confirm REGISTRY-IMPLEMENTATION-P, and a
TYPE-ERROR is signalled otherwise.  SEEDS must be a nonempty list of nonnegative
integers, so a true answer always rests on executed checks.  TRIALS must be at
least the largest number of cases a conformance contract declares, since
EVIDENCE-POLICY requires a verdict in every declared case; a smaller budget is
refused with a TYPE-ERROR before CONSTRUCTOR is called.  The first trials of the
registration contract draw each scenario kind once, in the order that reaches
every case, so that minimum is enough under any seed; later trials draw at
random.  The bundle is registered
in a private registry, so CL-SPEC:*REGISTRY* is left untouched.  Every contract
runs TRIALS trials and every law its declared :NORMAL budget, once per seed in
SEEDS.

Return two values: true when every run passed with :SATISFIED evidence under
EVIDENCE-POLICY, and a list of one plist per run with :KIND, :NAME, :SEED,
:STATUS, :ASSESSMENT and :RESULT.  Executing the checks requires a generator
backend such as CL-SPEC/CHECK-IT to be loaded."
  (check-type constructor function)
  ;; An empty seed list would run nothing, and EVERY over no records is true:
  ;; conformance must always rest on at least one executed check.
  ;; Seeds are validated as the runners require (nonnegative) before any check,
  ;; so a bad later seed cannot surface only after earlier runs have executed.
  (unless (and (consp seeds) (finite-list-p seeds)
               (every (lambda (seed) (typep seed '(integer 0 *))) seeds))
    (error 'type-error :datum seeds :expected-type '(cons (integer 0 *) list)))
  (check-type trials (integer 1))
  (let ((*registry-constructor* constructor)
        (cl-spec:*registry* (cl-spec:make-hash-table-registry))
        (names (registry-conformance-names))
        (records '())
        (passed t))
    (register-specifications)
    ;; A budget below the widest case list can never satisfy EVIDENCE-POLICY, so
    ;; it would report even a correct registry as nonconforming.
    (let ((minimum (loop for name in (getf names :contracts)
                         maximize (max 1 (length (getf (cl-spec:function-spec-data name)
                                                       :cases))))))
      (unless (>= trials minimum)
        (error 'type-error :datum trials :expected-type `(integer ,minimum))))
    (let ((sample (funcall constructor)))
      (unless (registry-implementation-p sample)
        (error 'type-error :datum sample
                           :expected-type '(satisfies registry-implementation-p))))
    (flet ((record (kind name seed result budget)
             (multiple-value-bind (verdict assessment)
                 (judge-contract-result result (evidence-policy budget))
               (unless (eq verdict :passed)
                 (setf passed nil))
               (push (list :kind kind :name name :seed seed
                           :status (cl-spec:property-result-status result)
                           :assessment (getf assessment :assessment)
                           :result result)
                     records))))
      (dolist (seed seeds)
        (dolist (name (getf names :contracts))
          ;; The registration contract's cases are reached through its scenario
          ;; kinds, which are drawn at random; drawing each kind once first is
          ;; what lets the minimum TRIALS reach every case under every seed.
          (let ((*scripted-registration-scenarios* (copy-list *registration-scenario-kinds*)))
            (record :contract name seed
                    (cl-spec:check-function name :trials trials :seed seed) trials)))
        (dolist (name (getf names :properties))
          (record :property name seed (cl-spec:run-property name :seed seed)
                  (getf (cl-spec:property-trials (cl-spec:find-property name)) :normal)))))
    (values passed (nreverse records))))

(defun register-instrumentation-specifications ()
  "Register the optional instrumentation API contracts after CL-SPEC/INSTRUMENT is loaded.
Return the INSTRUMENTATION-STATUS name. This bundle never loads the instrumentation
system itself, so every instrumentation symbol is resolved here by name."
  (let* ((package (find-package "CL-SPEC/INSTRUMENT"))
         (name (and package (find-symbol "INSTRUMENTATION-STATUS" package))))
    (unless (and name (fboundp name))
      (error "Load CL-SPEC/INSTRUMENT before registering its specifications."))
    (flet ((instrumentation-symbol (string)
             (multiple-value-bind (symbol status) (find-symbol string package)
               (unless (and symbol (eq status :external))
                 (error "CL-SPEC/INSTRUMENT does not export ~A." string))
               symbol)))
      (let ((instrument (instrumentation-symbol "INSTRUMENT-FUNCTION"))
            (uninstrument (instrumentation-symbol "UNINSTRUMENT-FUNCTION"))
            (instrumented-p (instrumentation-symbol "INSTRUMENTED-FUNCTION-P"))
            (refresh (instrumentation-symbol "REFRESH-INSTRUMENTATION"))
            (unsupported (instrumentation-symbol "UNSUPPORTED-INSTRUMENTATION-TARGET"))
            (violation (instrumentation-symbol "INSTRUMENTATION-VIOLATION")))
        (cl-spec:register-function-spec
         (make-instance
          'cl-spec:function-spec :name name
          :argument-specs '((name (member uninstalled-self-target)))
          :return-spec
          '(plist (:required
                    (:status (member :not-installed :current :stale :indeterminate))
                    (:reasons (list-of keyword))
                    (:installed-digest-omissions (or (member :not-collected) (list-of t)))
                    (:current-digest-omissions (or (member :not-collected) (list-of t)))
                    (:digest-exclusions (or (member :not-collected) (list-of keyword)))
                    (:dependency-status (member :unchanged :changed :indeterminate))))
          :source-form '(instrumentation-status-shape)
          :documentation
          "Instrumentation status always identifies freshness and comparison limits."))
        (cl-spec:register-function-spec
         (make-instance 'cl-spec:function-spec
                        :name 'self-instrumentation-target
                        :argument-specs '((value integer))
                        :return-spec 'integer
                        :source-form '(self-instrumentation-target)
                        :documentation "Identity contract the instrumentation self-laws wrap."))
        (cl-spec:register-generator
         (make-instance 'cl-spec:custom-generator
                        :name 'instrumentation-target-arguments
                        :function (lambda () (list 'self-instrumentation-target))))
        (cl-spec:register-function-spec
         (make-instance
          'cl-spec:function-spec :name instrumented-p
          :argument-specs '((name symbol))
          :argument-generator 'instrumentation-target-arguments
          :return-spec 'boolean
          :documentation
          "Instrumented-function-p answers a boolean about the wrapped self-target."))
        (cl-spec:register-function-spec
         (make-instance
          'cl-spec:function-spec :name uninstrument
          :argument-specs '((name symbol))
          :argument-generator 'instrumentation-target-arguments
          :return-spec 'boolean
          :documentation
          "Uninstrument-function answers a boolean about the wrapped self-target."))
        (cl-spec:register-property
         (make-instance
          'cl-spec:property
          :name 'instrumentation-round-trips
          :arguments '((value integer))
          :targets (list instrument uninstrument instrumented-p violation)
          :tags '(:cl-spec-self)
          :trials '(:smoke 3 :normal 10)
          :source-form '(instrumentation-round-trips)
          :documentation "Installed checks accept contracted calls and refuse others."
          :function
          (lambda (value)
            (unwind-protect
                 (progn
                   (funcall instrument 'self-instrumentation-target
                            :scopes '(:input :output))
                   (and (funcall instrumented-p 'self-instrumentation-target)
                        (= value (funcall 'self-instrumentation-target value))
                        (handler-case
                            (progn
                              (funcall 'self-instrumentation-target "wrong")
                              nil)
                          (error (condition) (typep condition violation)))
                        (eq t (funcall uninstrument 'self-instrumentation-target))
                        (not (funcall instrumented-p 'self-instrumentation-target))))
              (when (funcall instrumented-p 'self-instrumentation-target)
                (funcall uninstrument 'self-instrumentation-target))))))
        (cl-spec:register-property
         (make-instance
          'cl-spec:property
          :name 'instrumentation-refuses-uncontracted-targets
          :arguments '((value integer))
          :targets (list instrument refresh)
          :tags '(:cl-spec-self)
          :trials '(:smoke 3 :normal 10)
          :source-form '(instrumentation-refuses-uncontracted-targets)
          :documentation "Instrumenting and refreshing uncontracted targets are refused."
          :function
          (lambda (value)
            (declare (ignore value))
            (and (handler-case
                     (progn (funcall instrument 'self-uncontracted-target) nil)
                   (cl-spec:unknown-function-spec () t))
                 (handler-case
                     (progn (funcall refresh 'self-uncontracted-target) nil)
                   (error (condition) (typep condition unsupported)))))))
        name))))

(defparameter *generation-corpus*
  (mapcar #'cl-spec:normalize-spec-form
          (append '(integer string (range integer -5 5) (member 1 2 3) (member nil)
                    (nullable integer) (or integer string)
                    (and integer (range * *))
                    (range real 2.0f38 *) (range real -2.0f38 2.0f38)
                    (list-of integer :min-length 1 :max-length 3)
                    (vector-of (member 1 2 3) :min-length 1 :max-length 2 :unique t)
                    (tuple integer string)
                    (plist (:required (:id integer))))
                  (structured-generation-forms)))
  "Finite scalar and structured domains for the generation-soundness law.
Every iteration samples every domain, including all four map key comparisons,
empty and nested maps, keyed fields, both tagged branches and AND composition.
Anonymous spec objects need no registration and loading draws no values.")

(defun self-collection-counterexample-target (items)
  "Identity target for the retained-counterexample law's collection contract."
  items)

(defun self-keyword-counterexample-target (&rest raw &key a)
  "Identity target for the retained-counterexample law's keyword contract."
  (declare (ignore a))
  raw)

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

(defun fixture-status (result)
  "Return the verdict recorded by a direct fixture observation."
  (cl-spec:trial-observation-status (fixture-check-result-observation result)))

(defun fixture-checked-count (result)
  "Return how many checked trials the single fixture invocation contributes."
  (if (member (fixture-status result) '(:passed :failed)) 1 0))

(defun fixture-required-error-p (condition)
  "Recognize a declaration lacking the fixture CHECK-FIXTURE requires."
  (eq :fixture-required (cl-spec/src/fixture:fixture-error-reason condition)))

(defun checked-trial-threshold (policy)
  "Return the positive count of a valid minimum-trial policy in the self-contract's domain."
  (let ((requirements (getf policy :requirements)))
    (when (and (eql 1 (getf policy :policy-version))
               (consp requirements) (null (cdr requirements)))
      (let* ((requirement (car requirements))
             (count (getf requirement :count)))
        (and (eq :min-checked-trials (getf requirement :kind))
             (typep count '(integer 1 *))
             count)))))

(defun invalid-policy-condition-p (condition)
  "Recognize the public reason for an invalid evidence policy."
  (eq :invalid-policy (cl-spec:invalid-evidence-policy-reason condition)))

(defun fixture-threshold-assessment-p (data observation policy)
  "Check a single minimum-trial assessment against the verdict saved before assessment."
  (let* ((checked (fixture-checked-count observation))
         (threshold (checked-trial-threshold policy))
         (short (< checked threshold))
         (verdict (if short :insufficient :satisfied))
         (checks (getf data :checks))
         (check (first checks))
         (gaps (getf data :gaps))
         (gap (first gaps)))
    (and (eq (fixture-status observation) (getf data :execution-status))
         (equal policy (getf data :policy))
         (eq verdict (getf data :assessment))
         (= 1 (length checks))
         (equal (first (getf policy :requirements)) (getf check :requirement))
         (eq verdict (getf check :status))
         (eql checked (getf check :observed))
         (eql threshold (getf check :required))
         (if short
             (and (= 1 (length gaps))
                  (eq :checked-trials-below-minimum (getf gap :kind))
                  (eql checked (getf gap :observed))
                  (eql threshold (getf gap :required))
                  (equal '(:trial-report :checked) (getf gap :source)))
             (null gaps)))))

(defun property-false-evidence-p (observation)
  "Recognize an ordinary predicate's saved false verdict."
  (and (eq :failed (cl-spec:trial-observation-status observation))
       (eq :predicate-false (cl-spec:trial-observation-reason observation))
       (equal '(:property-false) (cl-spec:trial-observation-signature observation))))

(defun artifact-property-result-p (run)
  "Admit stateless property runs without a failure, or with a small portable false witness."
  (and (typep run 'cl-spec:property-result)
       (eq :property (cl-spec:property-result-entity-kind run))
       (let ((metadata (cl-spec:property-result-schema-metadata run))
             (original (cl-spec:property-result-failure-evidence run))
             (shrunk (cl-spec:property-result-shrunk-evidence run)))
         (and (not (eq :present (getf metadata :state-constraints)))
              (not (eq :fixture-recipe (getf metadata :input-kind)))
              (if original
                  (and (property-false-evidence-p original)
                       (or (null shrunk) (property-false-evidence-p shrunk))
                       ;; Optional metadata may be omitted by AV1. Bound the required
                       ;; fields together, leaving room for the artifact envelope.
                       (handler-case
                           (progn
                             (serialize-artifact-value
                              (list (cl-spec:property-result-property run)
                                    (cl-spec:property-result-seed run)
                                    (cl-spec:property-result-profile run)
                                    (cl-spec:property-result-budget run)
                                    (getf metadata :definition-digest)
                                    (cl-spec:trial-observation-arguments original)
                                    (when shrunk (cl-spec:trial-observation-arguments shrunk)))
                              :max-chars 10000 :max-nodes 128 :max-depth 8)
                             t)
                         (artifact-value-error () nil)))
                  (member (cl-spec:property-result-status run) '(:passed :skipped)))))))

(defun not-failure-evidence-condition-p (condition)
  "Recognize the refusal of an artifact with no failure to persist."
  (eq :not-failure-evidence (cl-spec:invalid-counterexample-artifact-reason condition)))

(defun artifact-observation-matches-p (record observation)
  "Check the saved arguments and failure identity of one stateless artifact witness."
  (if observation
      (and (same-artifact-value-p (cl-spec:trial-observation-arguments observation)
                                  (getf record :arguments))
           (eq (cl-spec:trial-observation-status observation) (getf record :status))
           (eq (cl-spec:trial-observation-reason observation) (getf record :reason))
           (equal (cl-spec:trial-observation-signature observation) (getf record :signature))
           (eq (cl-spec:trial-observation-arguments-mutated-p observation)
               (getf record :mutated-p)))
      (null record)))

(defun register-property-registration-requirements ()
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

(defun register-specifications ()
  "Install executable contracts and laws in CL-SPEC:*REGISTRY*.
A HASH-TABLE-REGISTRY also receives the property registration law requirements.
Loading CL-SPEC/SPECS installs these once. Call this function again after
CLEAR-REGISTRY or with a freshly bound registry. It does not instrument functions.
Generators exercise finite subsets. The validation contracts accept resolved
spec designators and arbitrary values. The malformed-normalization and registry
write contracts declare their input corpora."
  (defgenerator counter-machine-generator ()
    (cl-spec/self-spec-fixtures:fresh-counter-machine))
  (defspec counter-machine-input (instance-of state-machine-property)
    (:generator counter-machine-generator))
  (defgenerator counter-command-trace-generator ()
    (loop repeat (random 7) collect (if (zerop (random 2)) :tick :drop)))
  (defspec machine-command-trace (satisfies command-trace-p)
    (:generator counter-command-trace-generator))
  (defspec-function cl-spec:check-state-machine
    "Checking a machine object on an admitted trace records its input and classified outcome."
    (:args (machine counter-machine-input) (commands machine-command-trace))
    (:pre (validp (second (first (cl-spec:property-arguments machine))) commands))
    (:returns (instance-of cl-spec:trial-observation))
    (:post (let ((reason (cl-spec:trial-observation-reason result))
                 (signature (cl-spec:trial-observation-signature result)))
             (and (eql (cl-spec:trial-observation-arguments-mutated-p result)
                       (not (same-value-p (list commands)
                                          (cl-spec:trial-observation-arguments result))))
                  (case (cl-spec:trial-observation-status result)
                    ((:passed :rejected) (not (or reason signature)))
                    (:failed (and (member reason '(:observation-mismatch :invariant-violation))
                                  (eq :state-machine (first signature))
                                  (eq reason (second signature))))
                    (:error (and (eq reason :machine-error)
                                 (eq :state-machine (first signature))
                                 (eq reason (second signature))
                                 (typep (cl-spec:trial-observation-condition result) 'error))))))))
  (defproperty counter-machine-reports-first-dropped-increment
      ((commands (list-of (member :tick :drop) :max-length 6)))
    "The counter fixture misses its first :DROP increment at that command's index."
    (:about cl-spec:check-state-machine)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (let* ((machine (cl-spec/self-spec-fixtures:fresh-counter-machine))
           (result (cl-spec:check-state-machine machine commands))
           (index (position :drop commands)))
      (if index
          (and (eq :failed (cl-spec:trial-observation-status result))
               (equal '(:state-machine :observation-mismatch :drop)
                      (cl-spec:trial-observation-signature result))
               (equal (list :index index :command :drop :expected (1+ index) :actual index)
                      (cl-spec:trial-observation-explanation result)))
          (eq :passed (cl-spec:trial-observation-status result)))))
  (defgenerator fresh-fixture-contract-generator ()
    (if (zerop (random 2))
        (cl-spec/self-spec-fixtures:fresh-fixture-contract)
        (self-sort-contract (if (zerop (random 2)) 'identity (make-symbol "PENDING-TARGET")))))
  (defspec fresh-fixture-contract-input (instance-of cl-spec:function-spec)
    (:generator fresh-fixture-contract-generator))
  (defspec-function cl-spec:check-fixture
    "A fixture-less declaration is refused. A fixture with a bound target records its lifecycle."
    (:args (contract fresh-fixture-contract-input) (recipe (range integer 0 30)))
    ;; UNBOUND-TARGET is an UNDEFINED-FUNCTION, reserved even for :SIGNALS contracts.
    (:pre (or (null (cl-spec:function-spec-fixture contract))
              (fboundp (cl-spec:function-spec-name contract))))
    (:cases
     (:with-fixture
      (:when (cl-spec:function-spec-fixture contract))
      (:returns (instance-of cl-spec:fixture-check-result))
      (:post (let* ((saved (fixture-check-result-observation result))
                    (lifecycle (trial-observation-lifecycle saved))
                    (cleanup (getf lifecycle :cleanup)))
               (and (eq (cl-spec:function-spec-name contract) (fixture-check-result-name result))
                    (eql recipe (first (cl-spec:trial-observation-arguments saved)))
                    (case cleanup
                      (:completed (eq :released (getf lifecycle :state)))
                      (:error (and (eq :error (fixture-status result))
                                   (eq :unknown (getf lifecycle :state))))
                      (:not-started (and (eq :error (fixture-status result))
                                         (eq :not-acquired (getf lifecycle :state)))))))))
     (:without-fixture
      (:when (null (cl-spec:function-spec-fixture contract)))
      (:signals (and (type cl-spec/src/fixture:fixture-error)
                     (satisfies fixture-required-error-p))))))
  (defgenerator fresh-fixture-result-generator ()
    (cl-spec/self-spec-fixtures:draw-fixture-check))
  (defspec fresh-fixture-result (instance-of cl-spec:fixture-check-result)
    (:generator fresh-fixture-result-generator))
  (defspec fixture-verdict (member :passed :failed :rejected :error))
  (defspec-function cl-spec:fixture-check-data
    "Fixture projection preserves the saved recipe, verdict, lifecycle and call evidence."
    (:args (observation fresh-fixture-result))
    (:returns (plist (:required (:schema-version (member 2))
                                (:input-kind (member :fixture-recipe))
                                (:record-kind (member :fixture-check))
                                (:execution-mode (member :fixture))
                                (:status fixture-verdict) (:recipe t)
                                (:name symbol) (:reason t) (:failure-phase t)
                                (:lifecycle list) (:observation list))))
    (:post (let ((saved (fixture-check-result-observation observation)))
             (and (eq (fixture-check-result-name observation) (getf result :name))
                  (same-value-p (first (cl-spec:trial-observation-arguments saved))
                                (getf result :recipe))
                  (eq (fixture-status observation) (getf result :status))
                  (eq (cl-spec:trial-observation-reason saved) (getf result :reason))
                  (eq (observation-failure-phase saved) (getf result :failure-phase))
                  (same-value-p (trial-observation-lifecycle saved) (getf result :lifecycle))
                  (same-value-p (trial-observation-call-evidence saved)
                                (getf result :observation))))))
  (defspec-function cl-spec:coverage-schema
    "For fully described inputs, coverage retains the declaration digest and its completeness."
    (:args (contract fresh-fixture-contract-input))
    (:pre (cl-spec:definition-digest (cl-spec:function-spec-argument-schema contract)))
    (:returns (plist (:required (:schema-version (member 1))
                                (:record-kind (member :coverage-schema))
                                (:subject (plist (:required (:definition-digest (nullable string))
                                                            (:definition-digest-complete boolean))))
                                (:dimensions list) (:unexpanded list))))
    (:post (multiple-value-bind (digest complete) (cl-spec:definition-digest contract)
             (let ((subject (getf result :subject)))
               (and (equal digest (getf subject :definition-digest))
                    (eq complete (getf subject :definition-digest-complete)))))))
  (defspec-function cl-spec:coverage-data
    "A direct fixture retains either its opted-in measurements or its missing-measurement reason."
    (:args (observation fresh-fixture-result))
    (:returns (or (plist (:required (:availability (member :not-collected)) (:reason keyword)))
                  (plist (:required (:schema-version (member 1))
                                    (:record-kind (member :coverage-report))
                                    (:scope (member :single-call))
                                    (:trials (member 1)) (:dimensions list)))))
    (:post (equal (fixture-check-result-coverage observation) result)))
  (defspec-function cl-spec:format-check-summary
    "A direct fixture check produces one line with its execution verdict and assessment."
    (:args (observation fresh-fixture-result))
    (:returns string)
    (:post (let ((status (fixture-status observation)))
             (and (search (format nil "~A | evidence not-assessed" (string-downcase status)) result)
                  (not (find #\Newline result))))))
  (defspec-function cl-spec:evidence-summary
    "A saved fixture verdict is reported separately from its single-call checked count."
    (:args (observation fresh-fixture-result))
    (:returns (plist (:required (:schema-version (member 1))
                                (:record-kind (member :evidence-summary))
                                (:assessment (member :not-assessed))
                                (:scope (member :single-call))
                                (:execution-status fixture-verdict))))
    (:post (let ((dimension (find :checked-trials (getf result :dimensions)
                                 :key (lambda (entry) (getf entry :kind)))))
             (and (eq (fixture-status observation) (getf result :execution-status))
                  (eq :collected (getf dimension :availability))
                  (eq :single-call (getf dimension :unit))
                  (eql (fixture-checked-count observation) (getf dimension :value))))))
  (defgenerator evidence-policy-generator ()
    (case (random 5)
      (0 (when (zerop (random 2))
           '(:policy-version 1 :requirements #((:kind :min-checked-trials :count 3)))))
      (1 '(:policy-version 1 :requirements ((:kind :min-checked-trials :count 0))))
      (2 '(:policy-version 1 :requirements ((:kind :min-checked-trials :count 1))))
      (otherwise (list :requirements (list (list :count (+ 2 (random 10))
                                                  :kind :min-checked-trials))
                       :policy-version 1))))
  (defspec evidence-policy-input
    (or null
        (plist (:required (:policy-version t)
                          (:requirements
                           (or null (tuple (plist (:required (:kind t) (:count t))
                                                   (:closed t))))))
               (:closed t)))
    (:generator evidence-policy-generator))
  (defspec threshold-assessment-data
    (plist (:required (:schema-version (member 1)) (:record-kind (member :evidence-assessment))
                      (:execution-status fixture-verdict) (:scope (member :single-call))
                      (:policy list) (:checks list) (:assessment (member :satisfied :insufficient))
                      (:gaps list) (:unknowns null))))
  (defspec-function cl-spec:assess-evidence
    "Check one minimum-trial threshold against a direct fixture's saved verdict.
The input also covers empty policies, empty requirements and malformed versions, kinds or counts."
    (:args (observation fresh-fixture-result) (policy evidence-policy-input))
    (:cases
     (:valid (:when (let ((count (checked-trial-threshold policy)))
                      (and count (<= count (fixture-checked-count observation)))))
             (:returns threshold-assessment-data)
             (:post (fixture-threshold-assessment-p result observation policy)))
     (:short (:when (let ((count (checked-trial-threshold policy)))
                      (and count (> count (fixture-checked-count observation)))))
             (:returns threshold-assessment-data)
             (:post (fixture-threshold-assessment-p result observation policy)))
     (:invalid (:when (null (checked-trial-threshold policy)))
               (:signals (and (type cl-spec:invalid-evidence-policy)
                              (satisfies invalid-policy-condition-p))))))
  (defproperty fixture-reconstruction-is-independent ((recipe (range integer 0 30)))
    "Repeating one recipe starts from the same value and does not overwrite past evidence."
    (:about cl-spec:check-fixture cl-spec:fixture-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (let* ((contract (cl-spec/self-spec-fixtures:fresh-fixture-contract))
           (first (cl-spec:fixture-check-data (cl-spec:check-fixture contract recipe)))
           (second (cl-spec:fixture-check-data (cl-spec:check-fixture contract recipe))))
      (and (eq :passed (getf first :status)) (eq :passed (getf second :status))
           (= (1+ recipe) (getf (getf (getf first :observation) :value) :value))
           (= (1+ recipe) (getf (getf (getf second :observation) :value) :value))
           (eq :released (getf (getf first :lifecycle) :state))
           (eq :released (getf (getf second :lifecycle) :state)))))
  (defspec-function cl-spec:deserialize-counterexample-artifact
    "Malformed saved artifacts are refused without reader evaluation."
    (:args (wire (member "" "bad" "#.(error \"must not execute\")" "AV1 (999)")))
    (:signals (type cl-spec:invalid-counterexample-artifact)))
  (defspec target-outcome-data
    (or (member :not-collected)
        (plist (:required (:kind (member :returned)) (:values (list-of t))))
        (plist (:required (:kind (member :signaled))
                          (:condition-type t) (:condition-report (nullable string))))))
  (defgenerator observation-generator ()
    (let ((status (case (random 4) (0 :passed) (1 :rejected) (2 :failed) (t :error))))
      (cl-spec:make-trial-observation
       :status status
       :reason (case status (:failed :predicate-false) (:error :condition) (t nil))
       :signature (case status
                    (:failed '(:property-false))
                    (:error '(:property-condition simple-error))
                    (t nil))
       :outcome (case (random 3)
                  (0 :not-collected)
                  (1 (list :kind :returned :values (list (draw-value))))
                  (t (list :kind :signaled :condition-type 'simple-error
                           :condition-report "sample"))))))
  (defspec observed-trial (instance-of cl-spec:trial-observation)
    (:generator observation-generator))
  (defspec-function cl-spec:trial-observation-outcome
    "Observed target data is distinct from the contract classification."
    (:args (observation observed-trial))
    (:returns target-outcome-data))
  (defgenerator custom-generator-definition-generator ()
    (make-instance 'cl-spec:custom-generator :name 'generated-custom-generator
                   :function (lambda () 4)
                   :shrinker (when (zerop (random 2))
                               (lambda (value) (if (zerop value) nil (list 0))))))
  (defspec custom-generator-definition
    (instance-of cl-spec:custom-generator)
    (:generator custom-generator-definition-generator))
  (defspec-function cl-spec:custom-generator-shrinker
    "A custom generator exposes an optional callable shrink strategy."
    (:args (generator custom-generator-definition))
    (:returns (nullable function)))
  (defgenerator definition-generator ()
    (make-instance 'cl-spec:property :name 'generated-definition
                                    :arguments '((x integer)) :function #'identity))
  (defspec generated-definition (instance-of cl-spec:property)
    (:generator definition-generator))
  (defspec-function cl-spec:validate-definition
    "A valid programmatic definition preserves its object identity."
    (:args (definition generated-definition))
    (:returns (instance-of cl-spec:property))
    (:post (eq result definition)))
  (defgenerator form-generator () (draw-form))
  (defgenerator value-generator () (draw-value))
  (defgenerator spec-generator () (normalize-spec-form (draw-form)))
  (defgenerator symbol-generator ()
    (nth (random 4) '(validp unknown-self-name nil :keyword)))
  (defspec malformed-form
    (member 42 "not-a-spec" (range) (range nil 0 1) (tuple . integer) (unknown-primitive)))
  (defspec-function normalize-spec-form
    "Malformed DSL forms are refused with an explanatory invalid-spec-form error."
    (:args (form malformed-form))
    (:signals (and (type invalid-spec-form) (satisfies invalid-form-condition-p))))
  (defspec generated-form (satisfies sampled-dsl-form-p) (:generator form-generator))
  (defspec arbitrary-value t (:generator value-generator))
  (defspec spec-object (instance-of spec) (:generator spec-generator))
  (defspec resolved-designator (satisfies resolved-designator-p)
    (:generator spec-generator))
  (defspec arbitrary-symbol symbol (:generator symbol-generator))
  (defspec digest-omission-data
    (plist (:required
             (:kind (member :unresolved-reference :opaque-definition :missing-source
                            :opaque-value :uninterned-symbol :resource-limit))
             (:path (list-of t)) (:target symbol) (:reason keyword))))
  (defgenerator digest-definition-generator ()
    (if (zerop (random 2))
        (normalize-spec-form (draw-form))
        (make-instance 'cl-spec:property :name 'source-less-definition
                                        :function (lambda () t))))
  (defspec digest-definition
    (or (instance-of spec) (instance-of cl-spec:property))
    (:generator digest-definition-generator))
  (defspec spec-description-data
    (and
      (plist
        (:required
          (:schema-version (member 1))
          (:record-kind (member :definition))
          (:entity-kind (member :spec))
          (:kind keyword)
          (:source-form t)
          (:definition-digest (nullable string))
          (:digest-omissions (list-of digest-omission-data))
          (:digest-exclusions (list-of keyword))
          (:definition-digest-complete boolean)
          (:definition-digest-covers (member :declaration-and-registered-dependencies))
          (:capabilities
            (plist (:required
                     (:generation (member :available :unavailable :unknown :none))
                     (:shrinking (member :available :unavailable :unknown :none))
                     (:instrumentation (member :available :unavailable :unknown :none)))))))
      (satisfies digest-details-consistent-p)))
  (defgenerator registry-generator () (make-registry-under-test))
  (defspec registry-object (satisfies registry-implementation-p)
    (:generator registry-generator))
  (defspec-function cl-spec:definition-digest
    "A definition digest is a string when complete, otherwise NIL, with an optional registry key."
    (:args (definition digest-definition)
           &key ((:registry registry) (nullable registry-object) supplied))
    (:returns (values (nullable string) boolean (list-of digest-omission-data)))
    (:post-values (digest complete omissions)
      (if complete
          (and (stringp digest) (null omissions))
          (and (null digest) (consp omissions)))))
  (defspec-function cl-spec:find-spec
    "An omitted or NIL registry uses the current registry. A registry object selects that registry."
    (:args (name arbitrary-symbol) &optional (registry (nullable registry-object) supplied))
    (:returns (values (nullable (instance-of spec)) boolean))
    (:post-values (found-spec found-p)
      (multiple-value-bind (expected present)
          (registry-find-spec
           (if (and supplied registry) registry cl-spec:*registry*) name)
        (and (eq found-spec expected) (eq found-p present)))))
  (defgenerator validate-corpus-generator ()
    (if (and (null *scripted-validate-inputs*) (zerop (random 3)))
        (list (normalize-spec-form (draw-form)) (draw-value))
        (destructuring-bind (form value) (validate-corpus-entry)
          (list (normalize-spec-form form) value))))
  (define-validation-contract validp
    "A completed validation returns a boolean. Reference errors signal their documented conditions."
    (:checked (:when (member (validation-case contract-spec value) '(:conforming :refused)))
              (:returns boolean)))
  (define-explanation-contract
    (and (plist (:required (:spec t) (:value t) (:valid boolean)
                           (:errors (list-of t)) (:path (list-of t))))
         (satisfies explanation-consistent-p)))
  (define-validation-contract validate
    "Validation returns an admitted value identically. A refused value signals SPEC-VIOLATION.
Reference checks can signal VALIDATION-DEPTH-EXCEEDED, INVALID-SPEC-FORM or UNKNOWN-SPEC."
    (:conforming
     "The spec admits the value, and validation returns that same object."
     (:when (eq :conforming (validation-case contract-spec value)))
     (:returns t)
     (:post (eq result value)))
    (:refused
     "The spec refuses the value, and validation reports SPEC-VIOLATION."
     (:when (eq :refused (validation-case contract-spec value)))
     (:signals (type spec-violation))))
  (defspec-function compile-validator
    (:args (contract-spec spec-object))
    (:returns function))
  (defspec-function compile-explainer
    (:args (contract-spec spec-object))
    (:returns function))
  (defspec-function spec-data
    (:args (contract-spec resolved-designator))
    (:returns spec-description-data))
  (defspec-function semantic-data
    (:args (name arbitrary-symbol))
    (:returns list)
    (:post (eq name (getf result :symbol))
           (equal (getf result :properties-about) (properties-for name))))
  ;; Kernel round-trip contracts.  These APIs take and return definition
  ;; objects, so their inputs are generated directly rather than reached
  ;; through the DSL; the object specs remain internal to this bundle.

  (defgenerator function-spec-definition-generator ()
    (make-instance 'cl-spec:function-spec :name 'generated-function-spec
                   :argument-specs '((x integer))
                   :return-spec 'integer))

  (defspec function-spec-definition (instance-of cl-spec:function-spec)
    (:generator function-spec-definition-generator))

  (defgenerator registered-function-spec-generator ()
    (let ((names (contract-names)))
      (nth (random (length names)) names)))

  (defspec registered-function-spec (satisfies registered-function-spec-p)
    (:generator registered-function-spec-generator))

  (defgenerator registered-property-generator ()
    (let ((names (property-names)))
      (nth (random (length names)) names)))

  (defspec registered-property (satisfies registered-property-p)
    (:generator registered-property-generator))

  (defspec self-member-values (member 1 "two" :three))
  (defspec self-integer-list (list-of integer))
  (defspec self-integer-vector (vector-of integer))
  (defspec self-record
    (plist (:required (:id integer))
           (:optional (:nickname (nullable string)))
           (:closed t)))

  ;; Runner evidence.  The result and artifact objects are produced by running a
  ;; throwaway property, which is the only way to obtain system-constructed
  ;; evidence; executing these specifications needs a generator backend.
  (defun self-run-result (function)
    "Run a throwaway property over one integer trial with FUNCTION as its body."
    (cl-spec:run-property
     (make-instance 'cl-spec:property :name 'self-result-target
                    :arguments '((x integer))
                    :function function
                    :trials '(:normal 5))
     :seed (random 1000000) :profile :normal))

  (defun self-failing-result (&optional (seed (random 1000000)))
    "Return a source-backed failing result and the private registry that can recheck it."
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
          (property (make-instance 'cl-spec:property
                                   :name 'self-failing-target
                                   :arguments '((x integer))
                                   :targets '(self-target)
                                   :tags '(:self)
                                   :function (lambda (x) (declare (ignore x)) nil)
                                   :body '(nil)
                                   :source-form '(defproperty self-failing-target
                                                   ((x integer)) nil)
                                   :trials '(:normal 5))))
      (cl-spec:register-property property)
      (values (cl-spec:run-property property :seed seed :profile :normal)
              cl-spec:*registry*)))

  (defun self-failing-artifact ()
    "Return a saved failure and the private registry that can recheck it."
    (multiple-value-bind (result registry) (self-failing-result)
      (values (cl-spec:make-counterexample-artifact result) registry)))

  (defgenerator passing-result-generator ()
    (self-run-result (lambda (x) (declare (ignore x)) t)))

  (defspec passing-property-result (instance-of cl-spec:property-result)
    (:generator passing-result-generator))

  (defgenerator artifact-property-result-generator ()
    (if (zerop (random 2))
        (self-failing-result)
        (self-run-result (lambda (x) (declare (ignore x)) t))))

  (defspec artifact-property-result (satisfies artifact-property-result-p)
    (:generator artifact-property-result-generator))

  (defgenerator counterexample-artifact-generator ()
    (self-failing-artifact))

  (defspec counterexample-artifact-object (instance-of cl-spec:counterexample-artifact)
    (:generator counterexample-artifact-generator))

  (defgenerator recheck-arguments-generator ()
    (multiple-value-bind (artifact registry) (self-failing-artifact)
      (list artifact :state-policy :stateless :registry registry)))

  (defspec definition-envelope
    (and
     (plist
      (:required
       (:schema-version (member 1))
       (:record-kind (member :definition))
       (:entity-kind (member :spec :property :function-spec))
       (:definition-digest (nullable string))
       (:definition-digest-complete boolean)
       (:definition-digest-covers (member :declaration-and-registered-dependencies))
       (:digest-omissions (list-of t))
       (:digest-exclusions (list-of keyword))
       (:capabilities
        (plist (:required
                (:generation (member :available :unavailable :unknown :none))
                (:shrinking (member :available :unavailable :unknown :none))
                (:instrumentation (member :available :unavailable :unknown :none)))))))
     (satisfies digest-details-consistent-p)))

  (defspec capture-declaration-data
    (plist (:required (:name symbol) (:form t))))

  (defspec function-case-description-data
    (plist
     (:required
      (:name keyword)
      (:documentation (nullable string))
      (:when t)
      (:outcome (member :returns :signals))
      (:returns t)
      (:signals t)
      (:postconditions (list-of t)))
     (:optional
      (:post-value-variables (or (member :primary) (list-of symbol)))
      (:state-post (list-of t)))))

  (defspec capture-diagnostic-type-data
    (or symbol
        (plist (:required (:kind (member :anonymous-class))
                          (:metaclass symbol)))))

  (defspec capture-value-record-data
    (and
     (plist
      (:required (:name symbol)
                 (:availability (member :collected :unavailable)))
      (:optional (:value t) (:reason keyword)
                 (:type capture-diagnostic-type-data)))
     (satisfies capture-value-record-p)))

  (defspec capture-evidence-data
    (and
     (plist
      (:required
       (:status (member :completed :error :not-evaluated))
       (:declared (list-of symbol))
       (:values (list-of capture-value-record-data)))
      (:optional
       (:error (nullable
                (plist (:required (:binding symbol) (:index (range integer 0 *))
                                  (:condition-type symbol)))))))
     (satisfies capture-evidence-consistent-p)))

  (defspec state-post-evidence-data
    (and
     (plist
      (:required (:status (member :passed :violation :error :not-evaluated))
                 (:reason (nullable keyword))
                 (:case (nullable keyword))
                 (:index (nullable (range integer 0 *)))
                 (:form t)
                 (:condition-type (nullable symbol))))
     (satisfies state-post-evidence-consistent-p)))

  (defspec trial-state-evidence-data
    (plist (:optional (:capture capture-evidence-data)
                      (:state-post state-post-evidence-data))))

  (defspec result-observation-data
    (plist
     (:required
      (:arguments (list-of t))
      (:status (member :passed :failed :error :rejected))
      (:reason t)
      (:signature t)
      (:explanation t)
      (:outcome t)
      (:value t)
      (:case t)
      (:condition-report t))
     (:optional (:state trial-state-evidence-data))))

  (defspec function-spec-description-data
    (and definition-envelope
         (plist
          (:required
           (:name symbol)
           (:kind (member :function-spec))
           (:documentation (nullable string))
           (:arguments (list-of t))
           (:argument-generator (nullable symbol))
           (:argument-schema t)
           (:preconditions (list-of t))
           (:returns (nullable t))
           (:signals (nullable t))
           (:postconditions (list-of t))
           (:source-form t)
           (:source-location t)
           (:metadata t))
          (:optional
           (:capture (list-of capture-declaration-data))
           (:state-post (list-of t))
           (:case-selection (member :exclusive))
           (:cases (list-of function-case-description-data))
           (:post-value-variables (or (member :primary) (list-of symbol)))))))

  (defspec property-description-data
    (and definition-envelope
         (plist
          (:required
           (:name symbol)
           (:kind (nullable keyword))
           (:targets (list-of symbol))
           (:tags (list-of symbol))
           (:documentation (nullable string))
           (:trials (list-of t))
           (:arguments (list-of t))
           (:body (list-of t))
           (:source-form t)
           (:source-location t)
           (:metadata t)))))

  (defspec schema-info-data
    (plist
     (:required
      (:schema-version (member 1))
      (:format (member :lisp-plist))
      (:unknown-keys (member :ignore))
      (:required-metadata (list-of keyword))
      (:optional-metadata (list-of keyword))
      (:digest-omission-kinds (list-of keyword))
      (:entity-kinds (list-of keyword))
      (:record-kinds (list-of keyword))
      (:capture-value-states (list-of keyword))
      (:capture-value-keys (list-of keyword))
      (:capture-value-type-forms (list-of keyword))
      (:digest-algorithm (member :fnv1a64-v2))
      (:digest-covers (member :declaration-and-registered-dependencies))
      (:digest-excludes (list-of keyword))
      (:capability-states (list-of keyword)))))

  (defspec-function cl-spec:schema-info
    "Version 1 schema metadata names its required keys, kinds and capability states."
    (:returns schema-info-data))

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
                            registry (self-registration-name :sentinel))))))))))

  (defspec-function cl-spec:function-spec-data
    "The function-spec projection carries the v1 envelope and the contract's clauses."
    (:args (designator registered-function-spec))
    (:returns function-spec-description-data))

  (defspec-function cl-spec:property-data
    "The property projection carries the v1 envelope and the property's declaration."
    (:args (designator registered-property))
    (:returns property-description-data))

  (defspec-function cl-spec:definition-description
    "A definition describes its declaration, children, registry links and completeness."
    (:args (definition generated-definition))
    (:returns (values
               (plist (:required (:entity-kind (member :property)) (:name symbol)))
               (list-of t) (list-of t) boolean)))

  (defspec-function cl-spec:property-call-arguments-p
    "The raw call-shape predicate matches the binding count without running the property."
    (:args (property generated-definition) (arguments (list-of arbitrary-value)))
    (:returns boolean)
    (:post (eq result (= (length arguments)
                         (length (cl-spec:property-arguments property))))))

  (defspec-function cl-spec:property-named-arguments
    "Raw call arguments project onto the property's variable bindings in order."
    (:args (property generated-definition) (arguments (list-of arbitrary-value)))
    (:returns (list-of t))
    (:post (equal result
                  (loop for (name nil) in (cl-spec:property-arguments property)
                        for value in arguments append (list name value)))))

  (defspec-function cl-spec:property-argument-schema
    "A property's argument schema is a Semantic IR spec object."
    (:args (property generated-definition))
    (:returns (instance-of cl-spec:spec)))

  (defspec-function cl-spec:function-spec-argument-schema
    "A contract's argument schema is a Semantic IR spec object."
    (:args (contract function-spec-definition))
    (:returns (instance-of cl-spec:spec)))

  (defspec result-timeout-limit (member :run :trial :cleanup))

  (defspec result-timeout-data
    (plist
     (:required
      (:limit result-timeout-limit)
      (:trial (range integer 1 *))
      (:phase keyword))
     (:optional
      (:cleanup
       (or (plist (:required (:status (member :completed :error))))
           (plist (:required
                   (:status (member :timeout))
                   (:limit result-timeout-limit))))))))

  (defspec result-description-data
    (and
     (plist
      (:required
       (:schema-version (member 1 2))
       (:record-kind (member :result))
       (:entity-kind (member :property :function-spec))
       (:definition-digest (nullable string))
       (:definition-digest-complete boolean)
       (:definition-digest-covers (member :declaration-and-registered-dependencies))
       (:digest-omissions (or (member :not-collected) (list-of t)))
       (:digest-exclusions (or (member :not-collected) (list-of keyword)))
       (:capabilities (plist (:required
                              (:generation (member :available :unavailable :unknown :none))
                              (:shrinking (member :available :unavailable :unknown :none))
                              (:instrumentation (member :available :unavailable :unknown :none)))))
       (:name symbol)
       (:trials (range integer 0 *))
       (:budget (nullable (range integer 0 *)))
       (:rejected (range integer 0 *))
       (:seed integer)
       (:profile (satisfies trial-profile-p))
       (:shrunk-outcome (nullable (member :used :none :different-failure)))
       (:elapsed (nullable number)))
      (:optional
       (:failure (nullable result-observation-data))
       (:shrunk-failure (nullable result-observation-data))
       (:failure-phase (nullable keyword))
       (:failure-reason (nullable keyword))
       (:case-report t)))
     (or (plist (:required (:status (member :timeout))
                           (:timeout result-timeout-data)))
         (plist (:required (:status (member :passed :failed :error :skipped :pending)))
                (:optional (:timeout (member nil)))))))

  (defspec recheck-record-data
    (plist
     (:required
      (:schema-version (member 1))
      (:record-kind (member :recheck))
      (:clause-match (member :same :different :unknown))
      (:status (member :same-failure :different-failure :passed :definition-missing
                       :definition-mismatch :incomparable-definition :input-invalid
                       :precondition-rejected :unsupported :contract-error))
      (:name symbol)
      (:entity-kind (member :property :function-spec))
      (:selection (member :original :shrunk))
      (:target-revision t)
      (:failure t))))

  (defspec-function cl-spec:result-data
    "A result record carries the versioned result envelope and the run's evidence."
    (:args (result passing-property-result))
    (:returns result-description-data))

  (defspec-function cl-spec:observation-failure-p
    "Only a failed or signalled observation counts as failure evidence."
    (:args (observation observed-trial))
    (:returns boolean)
    (:post (eq result
               (and (member (cl-spec:trial-observation-status observation)
                            '(:failed :error))
                    t))))

  (defspec-function cl-spec:make-counterexample-artifact
    "A stateless property freezes its small portable false witnesses or reports their absence."
    (:args (run artifact-property-result))
    (:cases
     (:failure
      (:when (cl-spec:property-result-failure-evidence run))
      (:returns (instance-of cl-spec:counterexample-artifact))
      (:post (let ((data (cl-spec:counterexample-artifact-data result))
                   (original (cl-spec:property-result-failure-evidence run))
                   (shrunk (cl-spec:property-result-shrunk-evidence run)))
               (and (eq (cl-spec:property-result-property run) (getf data :name))
                    (eq (if shrunk :shrunk :original) (getf data :selection))
                    (artifact-observation-matches-p (getf data :original) original)
                    (artifact-observation-matches-p (getf data :shrunk) shrunk)))))
     (:no-failure
      (:when (null (cl-spec:property-result-failure-evidence run)))
      (:signals (and (type cl-spec:invalid-counterexample-artifact)
                     (satisfies not-failure-evidence-condition-p))))))

  (defspec-function cl-spec:recheck-counterexample
    "A stateless recheck identifies the saved definition and selected counterexample."
    (:args (artifact counterexample-artifact-object)
           &key ((:state-policy policy) (member :stateless))
                ((:registry registry) (nullable registry-object)))
    (:args-generator recheck-arguments-generator)
    (:pre (eql 1 (getf (cl-spec:counterexample-artifact-data artifact) :artifact-version)))
    (:returns recheck-record-data)
    (:post (let ((saved (cl-spec:counterexample-artifact-data artifact)))
             (and (eq (getf result :name) (getf saved :name))
                  (eq (getf result :entity-kind) (getf saved :entity-kind))
                  (eq (getf result :selection) (getf saved :selection))))))

  (defproperty normalization-is-idempotent ((form generated-form))
    "Normalizing an existing IR object preserves its identity (§9)."
    (:about normalize-spec-form)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((spec (normalize-spec-form form)))
      (eq spec (normalize-spec-form spec))))
  (defproperty normalization-preserves-source ((form generated-form))
    "Normalization retains the original source form (§9)."
    (:about normalize-spec-form spec-source-form)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (equal form (spec-source-form (normalize-spec-form form))))
  (defproperty validation-and-explanation-agree
      ((spec spec-object) (value arbitrary-value))
    "VALIDP and structured explanation agree (§10, §21)."
    (:about validp explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((data (explain-data spec value)))
      (and (eq (validp spec value) (getf data :valid))
           (validp 'explanation-data data))))
  (defproperty compiled-validation-agrees
      ((spec spec-object) (value arbitrary-value))
    "The compiled validator and public validation API agree (§10)."
    (:about compile-validator validp)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (eq (not (null (funcall (compile-validator spec) value)))
        (validp spec value)))
  (defproperty validation-preserves-values-or-explains-refusal
      ((spec spec-object) (value arbitrary-value))
    "Validation returns its input or reports the same errors as EXPLAIN-DATA (§21)."
    (:about validate explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((data (explain-data spec value)))
      (handler-case
          (and (eq value (validate spec value)) (getf data :valid))
        (spec-violation (condition)
          (and (not (getf data :valid))
               (eq value (spec-violation-value condition))
               (equal (getf data :errors) (spec-violation-errors condition)))))))
  (defproperty boolean-composition ((value arbitrary-value))
    "AND, OR, and NOT follow boolean semantics for integer and string specs (§9, §68)."
    (:about validp)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (and (eq (validp
              (normalize-spec-form '(and integer (range -10 10))) value)
             (and (integerp value) (<= -10 value 10)))
         (eq (validp (normalize-spec-form '(or integer string)) value)
             (or (integerp value) (stringp value)))
         (eq (validp (normalize-spec-form '(not integer)) value)
             (not (integerp value)))))
  (defproperty introspection-preserves-spec-semantics ((spec spec-object))
    "SPEC-DATA retains source and kind in its v1 definition envelope (§38.1)."
    (:about spec-data spec-kind spec-source-form)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((data (spec-data spec)))
      (and (validp 'spec-description-data data)
           (eq (spec-kind spec) (getf data :kind))
           (equal (spec-source-form spec) (getf data :source-form)))))
  (defproperty digest-details-agree-with-metadata ((definition digest-definition))
    "Digest omissions agree with captured metadata; exclusions do not erase completeness (§38.1)."
    (:about cl-spec:definition-digest cl-spec:definition-metadata)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (multiple-value-bind (digest complete omissions) (cl-spec:definition-digest definition)
      (let ((metadata (cl-spec:definition-metadata definition :capabilities nil)))
        (and (equal digest (getf metadata :definition-digest))
             (eq complete (getf metadata :definition-digest-complete))
             (equal omissions (getf metadata :digest-omissions))
             (digest-details-consistent-p metadata)
             (validp (normalize-spec-form '(list-of digest-omission-data)) omissions)
             (not (null (member :captured-state (getf metadata :digest-exclusions))))))))
  (defproperty rest-projection-agrees-with-target ((seed (range integer 0 1000)))
    "CHECK-FUNCTION binds the whole remaining list exactly as an APPLY target receives it."
    (:about cl-spec:check-function)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((contract
            (make-instance 'cl-spec:function-spec :name 'list
                           :argument-specs '(&rest (tail (list-of integer)))
                           :return-spec 'list
                           :postconditions '((equal result tail))
                           :postcondition-function (lambda (result tail) (equal result tail)))))
      (eq :passed
          (cl-spec:property-result-status
           (cl-spec:check-function contract :trials 5 :seed seed)))))
  (defproperty compiled-explanation-agrees ((spec spec-object) (value arbitrary-value))
    "The compiled explainer reports exactly the errors EXPLAIN-DATA reports (§10, §22)."
    (:about cl-spec:compile-explainer explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let* ((data (explain-data spec value))
           (errors (funcall (compile-explainer spec :context (list :registry cl-spec:*registry*))
                            value nil)))
      (and (eq (getf data :valid) (null errors))
           (equal (getf data :errors) errors))))
  (defproperty explanation-rendering-projects-explain-data
      ((spec spec-object) (value arbitrary-value))
    "EXPLAIN writes the verdict EXPLAIN-DATA computed and returns NIL (§22)."
    (:about cl-spec:explain explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let* ((data (explain-data spec value))
           (returned nil)
           (text (with-output-to-string (stream)
                   (setf returned (cl-spec:explain spec value :stream stream)))))
      (and (null returned)
           (plusp (length text))
           (if (getf data :valid)
               (and (search "satisfies" text) t)
               (and (search "does not satisfy" text)
                    (search "✗" text)
                    t)))))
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
                        (cl-spec:registry-properties-with-tag registry 'self-sort-tag))))))
  (defproperty member-admits-exactly-its-values ((value arbitrary-value))
    "A MEMBER spec admits exactly the values EQL to one of its members (§9)."
    (:about validp)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (eq (validp 'self-member-values value)
        (and (member value '(1 "two" :three) :test #'eql) t)))
  (defproperty collection-validation-is-elementwise ((value arbitrary-value))
    "LIST-OF and VECTOR-OF accept exactly collections of admitted elements (§9)."
    (:about validp)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (and (eq (validp 'self-integer-list value)
             (and (listp value) (every #'integerp value)))
         (eq (validp 'self-integer-vector value)
             (and (vectorp value) (every #'integerp value)))))
  (defproperty plist-error-paths-identify-the-field ((seed (range integer 0 2)))
    "PLIST field errors name the offending key, and closed records reject unknown keys (§9.2)."
    (:about validp explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (case seed
      (0 (let ((errors (getf (explain-data 'self-record '(:nickname "x")) :errors)))
           (and (not (validp 'self-record '(:nickname "x")))
                (some (lambda (datum) (eq :missing-key (getf datum :kind))) errors)
                (some (lambda (datum) (member :id (getf datum :path))) errors))))
      (1 (let ((errors (getf (explain-data 'self-record '(:id 1 :extra 2)) :errors)))
           (and (some (lambda (datum) (eq :unknown-key (getf datum :kind))) errors)
                (some (lambda (datum) (member :extra (getf datum :path))) errors))))
      (t (and (validp 'self-record '(:id 1 :nickname nil))
              (not (validp 'self-record '(:id "bad")))
              (not (validp 'self-record '(:id 1 :id 2)))))))
  (defproperty malformed-declarations-are-refused ((index (range integer 0 3)))
    "The surface macros refuse malformed declarations at macroexpansion (§17, §37)."
    (:about cl-spec:defspec cl-spec:defspec-function cl-spec:defproperty cl-spec:defgenerator)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((form (nth index '((cl-spec:defproperty self-bad ((x integer) extra) t)
                             (cl-spec:defspec-function self-bad (:unknown-clause 1))
                             (cl-spec:defgenerator self-bad (x) 1)
                             (cl-spec:defproperty self-bad ((x integer)))))))
      (handler-case
          (progn (macroexpand-1 form) nil)
        (cl-spec:invalid-property-form () (member index '(0 3)))
        (cl-spec:invalid-function-spec-form () (= index 1))
        (cl-spec:invalid-generator-form () (= index 2))
        (error () nil))))
  (defproperty run-property-is-reproducible-from-its-seed ((seed (range integer 0 100000)))
    "A run records the seed and profile that replay it to the same verdict and counterexample (§15).

The target fails on some inputs only, so runs both pass and fail, and the run uses
a profile other than the default, so a replay that ignored the recorded profile
would run a different budget.  A failure's shrunk counterexample must still lie
in the argument domain and still fail."
    (:about cl-spec:run-property cl-spec:replay-property)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (let* ((property (make-instance 'cl-spec:property :name 'self-replay-target
                                    :arguments '((x (range integer 0 1000)))
                                    :function (lambda (x) (< x 990))
                                    :trials '(:normal 10 :extended 40)))
           (first-run (cl-spec:run-property property :seed seed :profile :extended))
           (replay (cl-spec:replay-property property first-run))
           (status (cl-spec:property-result-status first-run)))
      (and (eq status (cl-spec:property-result-status replay))
           (eq :extended (cl-spec:property-result-profile first-run))
           (eq :extended (cl-spec:property-result-profile replay))
           (= (cl-spec:property-result-trials first-run)
              (cl-spec:property-result-trials replay))
           (eql (cl-spec:property-result-seed first-run)
                (cl-spec:property-result-seed replay))
           (equal (cl-spec:property-result-counterexample first-run)
                  (cl-spec:property-result-counterexample replay))
           (equal (cl-spec:property-result-shrunk-counterexample first-run)
                  (cl-spec:property-result-shrunk-counterexample replay))
           (ecase status
             (:passed (= 40 (cl-spec:property-result-trials first-run)))
             ;; With no smaller failing input there is no shrunk counterexample.
             (:failed (let ((kept (getf (or (cl-spec:property-result-shrunk-counterexample
                                             first-run)
                                            (cl-spec:property-result-counterexample first-run))
                                        'x)))
                        (and (integerp kept) (<= 990 kept 1000))))))))
  (defproperty failure-identities-match-reflexively ((observation observed-trial))
    "An observed failure identity matches itself (§14)."
    (:about cl-spec:failure-identities-match-p)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((signature (cl-spec:trial-observation-signature observation)))
      (or (null signature)
          (cl-spec:failure-identities-match-p signature signature))))
  (defgenerator artifact-value-sampler ()
    (draw-artifact-value))
  (defspec artifact-value-sample t (:generator artifact-value-sampler))
  (defproperty artifact-values-restore-exactly ((value artifact-value-sample))
    "A value written to the artifact wire format reads back as the same value (§73.4).

Compared with the value itself, not with a second decode: a decoder fault that
both reads agree on -- dropping a ratio's sign, say -- would make a saved failure
recheck as passed."
    (:about cl-spec:serialize-counterexample-artifact cl-spec:deserialize-counterexample-artifact)
    (:tags :cl-spec-self)
    (:trials (:smoke 20 :normal 200))
    (same-artifact-value-p value (deserialize-artifact-value (serialize-artifact-value value))))
  (defproperty tagged-unions-check-only-the-tagged-branch ((n integer) (s string))
    "A tagged union judges a value by the branch its tag names, and only that one (§9.5).

The branches do not constrain the tag themselves, so a value carrying one tag and
the shape of the other branch is admitted only if dispatch is wrong."
    (:about validp explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (let ((union (normalize-spec-form '(tagged-by :kind
                                         (:a (plist (:required (:n integer))))
                                         (:b (plist (:required (:s string))))))))
      (flet ((refused-by-branch-p (value branch)
               (let ((data (explain-data union value)))
                 (and (not (validp union value))
                      (not (getf data :valid))
                      (getf data :errors)
                      (every (lambda (datum) (eq branch (getf datum :branch)))
                             (getf data :errors))))))
        (and (validp union (list :kind :a :n n))
             (validp union (list :kind :b :s s))
             (refused-by-branch-p (list :kind :a :s s) :a)
             (refused-by-branch-p (list :kind :b :n n) :b)))))
  (defproperty counterexample-artifacts-round-trip ((seed (range integer 0 1000)))
    "A restored artifact retains its evidence and reproduces the saved failure (§73.4)."
    (:about cl-spec:make-counterexample-artifact cl-spec:serialize-counterexample-artifact
            cl-spec:deserialize-counterexample-artifact cl-spec:counterexample-artifact-data
            cl-spec:recheck-counterexample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (multiple-value-bind (result registry) (self-failing-result seed)
      (let* ((artifact (cl-spec:make-counterexample-artifact result))
             (wire (cl-spec:serialize-counterexample-artifact artifact))
             (restored (cl-spec:deserialize-counterexample-artifact wire)))
        (and (equal (cl-spec:counterexample-artifact-data artifact)
                    (cl-spec:counterexample-artifact-data restored))
             (eq :same-failure
                 (getf (cl-spec:recheck-counterexample restored :registry registry
                                                       :state-policy :stateless)
                       :status))))))
  (defproperty collection-constraints-are-enforced ()
    "LIST-OF length and uniqueness constraints are enforced as declared (§9)."
    (:about validp explain-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 10 :normal 50))
    (let ((bounded (normalize-spec-form '(list-of integer :min-length 2 :max-length 3)))
          (distinct (normalize-spec-form '(list-of integer :unique t))))
      (and (not (validp bounded '(1)))
           (validp bounded '(1 2))
           (validp bounded '(1 2 3))
           (not (validp bounded '(1 2 3 4)))
           (not (validp distinct '(1 1)))
           (validp distinct '(1 2))
           (eq :too-short (getf (first (getf (explain-data bounded '(1)) :errors)) :kind))
           (eq :duplicate-element
               (getf (first (getf (explain-data distinct '(1 1)) :errors)) :kind)))))
  (defproperty generated-values-satisfy-their-specs ()
    "Every value a built-in generator draws satisfies the spec it came from (§9, §12)."
    (:about cl-spec:sample cl-spec:generator-for)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (every (lambda (spec)
             (let ((values (cl-spec:sample spec :count 10)))
               (and (= 10 (length values))
                    (every (lambda (value) (validp spec value)) values))))
           *generation-corpus*))
  (defproperty structured-retained-counterexamples-stay-valid ((seed (range integer 0 1000)))
    "Structured original and retained inputs remain valid and fail identically (§68.1)."
    (:about cl-spec:check-function cl-spec:check-call)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (every (lambda (contract)
             (retained-counterexample-valid-p
              contract (cl-spec:check-function contract :trials 1 :seed seed)))
           (structured-counterexample-contracts)))
  (defproperty tagged-generation-reaches-each-declared-branch ()
    "Explicit branch requests produce admitted values carrying that branch's tag (§9.5)."
    (:about cl-spec:sample cl-spec:tagged-union-branch)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 10))
    (let ((spec (normalize-spec-form (tagged-generation-form))))
      (every (lambda (branch)
               (let ((values (cl-spec:sample spec :count 5 :branch branch)))
                 (and (= 5 (length values))
                      (every (lambda (value)
                               (and (eq branch (getf value :kind))
                                    (validp spec value)))
                             values))))
             '(:left :right))))
  (defproperty generation-exhaustion-preserves-budget-evidence
      ((budget (range integer 0 5)))
    "Refusing filters and colliding keys report exact bounded exhaustion (§10, §12)."
    (:about cl-spec:sample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (every (lambda (report)
             (and report
                  (eq :budget-exhausted (getf report :termination))
                  (= budget (getf report :budget))
                  (= budget (getf report :attempts))
                  (= budget (getf report :rejections))
                  (= 0 (getf report :generated-values))))
           (generation-exhaustion-observations budget)))
  (defproperty sample-reports-its-generation-request ()
    "SAMPLE returns values plus one coherent report for a shared request (§12, §14)."
    (:about cl-spec:sample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (let ((spec (normalize-spec-form '(and (plist (:required (:v integer)))
                                           (satisfies identity)))))
      (multiple-value-bind (values report) (cl-spec:sample spec :count 8 :seed 11)
        (and (= 8 (length values))
             (every (lambda (value) (validp spec value)) values)
             (eq :request (getf report :scope))
             (eq :bounded-filter-source-call (getf report :unit))
             (eq :completed (getf report :termination))
             (= 8 (getf report :generated-values))
             (= 8 (getf report :requested-values))
             (<= (getf report :rejections) (getf report :attempts))
             (<= (getf report :attempts) (getf report :budget))))))
  (defproperty retained-counterexamples-stay-valid ((seed (range integer 0 1000)))
    "A retained shrunk counterexample is schema-valid and still fails identically (§14, §15)."
    (:about cl-spec:make-counterexample-artifact cl-spec:recheck-counterexample)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 50))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (cl-spec:defspec-function self-collection-counterexample-target
        (:args (items (list-of (member 1 2 3) :min-length 2 :max-length 3 :unique t)))
        (:returns list)
        (:post (and result (not result))))
      (cl-spec:defspec-function self-keyword-counterexample-target
        (:args &rest (raw (list-of t :min-length 2 :max-length 2))
               &key ((:a a) null))
        (:returns list)
        (:post (and result (not result))))
      (every (lambda (name)
               (let* ((contract (cl-spec:find-function-spec name))
                      (result (cl-spec:check-function name :trials 5 :seed seed))
                      (arguments
                        (cl-spec:trial-observation-arguments
                         (or (cl-spec:property-result-shrunk-evidence result)
                             (cl-spec:property-result-failure-evidence result)))))
                 (and (eq :failed (cl-spec:property-result-status result))
                      (cl-spec:validp (cl-spec:function-spec-argument-schema contract)
                                      arguments)
                      (eq :same-failure
                          (getf (cl-spec:recheck-counterexample
                                 (cl-spec:make-counterexample-artifact result)
                                 :registry cl-spec:*registry*
                                 :state-policy :stateless)
                                :status)))))
             '(self-collection-counterexample-target
               self-keyword-counterexample-target))))
  (defproperty validate-cases-classify-admitted-and-refused ()
    "Fixed examples and generated trials distinguish admission, refusal and each reference error."
    (:about validate cl-spec:check-function-with-examples)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((integers (normalize-spec-form 'integer))
           (examples (list (list :conforming (list integers 0))
                           (list :refused (list integers "x"))
                           (list :depth-exceeded (validation-reference-example :depth-exceeded))
                           (list :invalid-spec-form
                                 (validation-reference-example :invalid-spec-form))
                           (list :unknown-spec (validation-reference-example :unknown-spec))))
           (expected '(:conforming :refused :depth-exceeded :invalid-spec-form :unknown-spec))
           (*scripted-validate-inputs* (mapcar #'second examples))
           (combined (cl-spec:check-function-with-examples 'validate examples :trials 5 :seed 1))
           (result (getf combined :generated))
           (report (cl-spec:function-check-result-case-report result)))
      (and (eq :passed (getf combined :status))
           (= 5 (getf combined :example-count))
           (equal expected
                  (loop for row in (getf combined :examples) collect (getf row :actual-case)))
           (eq :passed (cl-spec:property-result-status result))
           (= 5 (cl-spec:property-result-trials result))
           (zerop (cl-spec:property-result-rejected result))
           (equal expected (getf report :declared-cases))
           (null (getf report :never-called))
           (zerop (getf report :case-selection-errors))
           (zerop (getf report :capture-errors))
           (every (lambda (case) (= 1 (getf case :called) (getf case :passed)))
                  (getf report :cases)))))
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
             (member sentinel (cl-spec:properties-with-tag shared-tag registry))))))
  (defproperty function-spec-projection-retains-declared-state ()
    "FUNCTION-SPEC-DATA keeps declared cases, guards, capture and per-case state-post."
    (:about cl-spec:function-spec-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((fixtures (function-projection-fixtures))
           (registry (getf fixtures :registry))
           (expected *function-projection-expectations*)
           (plain (cl-spec:function-spec-data (getf fixtures :plain) :registry registry))
           (cases (cl-spec:function-spec-data (getf fixtures :cases) :registry registry))
           (state (cl-spec:function-spec-data (getf fixtures :state) :registry registry))
           (declared (getf cases :cases))
           (declared-state (getf state :cases)))
      (and
       ;; A contract that declares none of the clauses invents none of the keys.
       (null (getf plain :capture))
       (null (getf plain :state-post))
       (null (getf plain :cases))
       (null (getf plain :case-selection))
       ;; Case names, order, guards and outcomes survive the projection.  The
       ;; expectations carry the fixture's own symbols, so EQUAL checks symbol
       ;; identity; a same-named symbol from another package is rejected.
       (eq (getf expected :case-selection) (getf cases :case-selection))
       (equal (getf expected :case-names)
              (mapcar (lambda (case) (getf case :name)) declared))
       (equal (getf expected :case-outcomes)
              (mapcar (lambda (case) (getf case :outcome)) declared))
       (equal (getf expected :admitted-when) (getf (first declared) :when))
       (equal (getf expected :refused-when) (getf (second declared) :when))
       (equal (getf expected :admitted-postconditions)
              (getf (first declared) :postconditions))
       (null (getf (first declared) :state-post))
       ;; Capture names, order and source form survive, on the contract not the case.
       (equal (getf expected :state-capture) (getf state :capture))
       (null (getf state :state-post))
       ;; The case state-post stays attached to the case that declared it.
       (equal (getf expected :state-case-state-post)
              (getf (first declared-state) :state-post))
       (null (getf (second declared-state) :state-post)))))
  (defproperty result-projection-retains-state-evidence ()
    "RESULT-DATA keeps a state-post violation, a capture error and a stopped case."
    (:about cl-spec:result-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let* ((fixtures (state-projection-fixtures))
           (registry (getf fixtures :registry))
           (expected *state-projection-expectations*)
           (*self-state-balance* 10)
           (*self-state-calls* 0)
           (*self-state-scenario* :correct)
           (*scripted-state-inputs* nil))
      (flet ((run (name scenario amount)
               (setf *self-state-balance* 10 *self-state-calls* 0
                     *self-state-scenario* scenario
                     *scripted-state-inputs* (list amount))
               (values (cl-spec:check-function name :trials 1 :seed 1 :registry registry)
                       *self-state-calls*)))
        (multiple-value-bind (violation violation-calls)
            (run (getf fixtures :observed) :forget 3)
          (multiple-value-bind (capture capture-calls)
              (run (getf fixtures :capture) :correct 3)
            (multiple-value-bind (selection selection-calls)
                (run (getf fixtures :uncalled) :correct 3)
              (let* ((violation-data (cl-spec:result-data violation))
                     (violation-state (getf (getf violation-data :failure) :state))
                     (capture-data (cl-spec:result-data capture))
                     (capture-state (getf (getf capture-data :failure) :state))
                     (selection-data (cl-spec:result-data selection))
                     (selection-state (getf (getf selection-data :failure) :state)))
                (and
                 ;; A violated state-post is retained, with its binding and form position.
                 (eq :failed (getf violation-data :status))
                 (eq :state-post (getf violation-data :failure-phase))
                 (eq :state-postcondition (getf violation-data :failure-reason))
                 (eq :violation (getf (getf violation-state :state-post) :status))
                 (eq 0 (getf (getf violation-state :state-post) :index))
                 ;; A captured NIL is present with a NIL value; a binding whose
                 ;; form never ran is declared but absent from :VALUES.  The
                 ;; expectation holds the fixture's own symbols, so EQUAL checks
                 ;; symbol identity, not just the printed name.
                 (equal (getf expected :values)
                        (getf (getf violation-state :capture) :values))
                 (equal (getf expected :declared)
                        (getf (getf violation-state :capture) :declared))
                 (= 1 violation-calls)
                 ;; A capture error keeps the failure, names the binding, calls no target.
                 (eq :error (getf capture-data :status))
                 (eq :capture (getf capture-data :failure-phase))
                 (eq :error (getf (getf capture-state :capture) :status))
                 (equal (getf expected :declared)
                        (getf (getf capture-state :capture) :declared))
                 (null (getf (getf capture-state :capture) :values))
                 (equal (getf expected :capture-error-binding)
                        (getf (getf (getf capture-state :capture) :error) :binding))
                 (null (getf capture-state :state-post))
                 (zerop capture-calls)
                 ;; A stopped case is not a pass: the declared state-post says so.
                 (eq :error (getf selection-data :status))
                 (eq :case-selection (getf selection-data :failure-phase))
                 (eq :not-evaluated (getf (getf selection-state :state-post) :status))
                 (eq :case-selection-failed (getf (getf selection-state :state-post) :reason))
                 (zerop selection-calls)
                 ;; The strengthened evidence schema accepts the real records the
                 ;; evaluator produced, not only hand-written lookalikes.
                 (let ((result-spec
                         (cl-spec:function-spec-return-spec
                          (cl-spec:find-function-spec 'cl-spec:result-data))))
                   (and (cl-spec:validp result-spec violation-data)
                        (cl-spec:validp result-spec capture-data)
                        (cl-spec:validp result-spec selection-data)))))))))))
  (defproperty one-shot-check-reuses-the-single-trial-classifier ()
    "CHECK-CALL classifies one concrete invocation with the shared trial path."
    (:about cl-spec:check-call cl-spec:call-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    ;; Anonymous contracts are accepted directly as designators, so the law
    ;; needs no registration and cannot collide with another definition.
    (let* ((passing-contract
             (make-instance 'cl-spec:function-spec :name 'list
                            :argument-specs '((x integer))
                            :return-spec 'list
                            :postconditions '((equal result (list x)))
                            :postcondition-function (lambda (result x)
                                                      (equal result (list x)))))
           (failing-contract
             (make-instance 'cl-spec:function-spec :name 'list
                            :argument-specs '((x integer))
                            :return-spec 'string))
           (refusing-contract
             (make-instance 'cl-spec:function-spec :name 'list
                            :argument-specs '((x integer))
                            :return-spec 'list
                            :preconditions '((> x 100))
                            :precondition-function (lambda (x) (> x 100))))
           (passing (cl-spec:check-call passing-contract (list 5)))
           (failing (cl-spec:check-call failing-contract (list 5)))
           (rejected (cl-spec:check-call refusing-contract (list 5)))
           (data (cl-spec:call-check-data passing)))
      (and (eq :passed (cl-spec:call-check-result-status passing))
           (equal '(5) (cl-spec:trial-observation-value
                        (cl-spec:call-check-result-observation passing)))
           (equal '(5) (cl-spec:call-check-result-arguments passing))
           (eq :result (getf data :record-kind))
           (eq :function-spec (getf data :entity-kind))
           (eq :passed (getf data :status))
           (equal '(5) (getf data :arguments))
           (eq :passed (getf (getf data :observation) :status))
           (member (getf data :definition-digest-complete) '(t nil))
           (eq :failed (cl-spec:call-check-result-status failing))
           (eq :return-spec (cl-spec:trial-observation-reason
                             (cl-spec:call-check-result-observation failing)))
           (eq :rejected (cl-spec:call-check-result-status rejected))
           (null (cl-spec:trial-observation-reason
                  (cl-spec:call-check-result-observation rejected))))))
  (defproperty one-shot-check-observes-a-named-case-and-state-once
      ((amount (range integer 1 10)))
    "CHECK-CALL selects one case and checks captured state after one call."
    (:about cl-spec:check-call cl-spec:call-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 1 :normal 2))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      ;; The target is the counting fixture; the contract is declared here so
      ;; the law reads a named case and a state-post it wrote itself.
      (cl-spec:defspec-function self-state-observed-target
        (:args (amount (range integer 1 10)))
        (:capture (before *self-state-balance*))
        (:cases
         (:observed
          (:when (>= amount 1))
          (:returns integer)
          (:post (= result amount))
          (:state-post (= *self-state-balance* (- before amount))))))
      (let ((*self-state-balance* 30)
            (*self-state-calls* 0)
            (*self-state-scenario* :correct))
        (let* ((passing (cl-spec:check-call 'self-state-observed-target (list amount)))
               (observation (cl-spec:call-check-result-observation passing))
               (state (cl-spec:trial-observation-state observation)))
          (and (eq :passed (cl-spec:call-check-result-status passing))
               (eq :observed (cl-spec:trial-observation-case observation))
               (= 1 *self-state-calls*)
               (eq :completed (getf (getf state :capture) :status))
               (eq :passed (getf (getf state :state-post) :status))
               (let ((*self-state-balance* 30)
                     (*self-state-calls* 0)
                     (*self-state-scenario* :forget))
                 (let* ((failing (cl-spec:check-call 'self-state-observed-target
                                                     (list amount)))
                        (failing-observation (cl-spec:call-check-result-observation failing))
                        (failing-state (cl-spec:trial-observation-state failing-observation))
                        (data (cl-spec:call-check-data failing)))
                   (and (eq :failed (cl-spec:call-check-result-status failing))
                        (eq :state-post (cl-spec:call-check-result-failure-phase failing))
                        (eq :state-postcondition (cl-spec:trial-observation-reason
                                                  failing-observation))
                        (eq :violation (getf (getf failing-state :state-post) :status))
                        (= 1 *self-state-calls*)
                        (eq :failed (getf data :status))
                        (eq :state-post (getf data :failure-phase))
                        (eq :failed (getf (getf data :observation) :status))))))))))
  (when (typep cl-spec:*registry* 'cl-spec:hash-table-registry)
    (register-property-registration-requirements))
  (values (contract-names) (property-names)))

(register-specifications)

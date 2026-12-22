;;;; specs/schema.lisp

(defpackage #:cl-spec/specs/schema
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:import-from #:cl-spec/specs/validator)
  (:export #:register-digest-inputs
           #:register-definition-digest-specification
           #:register-contract-inputs
           #:register-definition-and-evidence-schemas))

(in-package #:cl-spec/specs)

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

(defun condition-names-projection-consistent-p (record)
  "Check name presence, uniqueness and form alignment after the projection's shape checks."
  (let ((tables (getf record :condition-names)))
    (or (not (plist-key-present-p record :condition-names))
        (and (consp tables)
             (loop for (clause entries) on tables by #'cddr
                   for forms-key = (ecase clause
                                     (:pre :preconditions)
                                     (:post :postconditions)
                                     (:state-post :state-post))
                   for forms = (getf record forms-key)
                   for names = (loop for entry in entries
                                     when entry collect (getf entry :name))
                   always (and names
                               (= (length entries) (length forms))
                               (= (length names)
                                  (length (remove-duplicates names :test #'eq)))))))))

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

(defun cl-spec/specs/schema:register-digest-inputs ()
  "Register definition digest inputs and metadata schemas."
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
      (satisfies digest-details-consistent-p))))

(defun cl-spec/specs/schema:register-definition-digest-specification ()
  "Register the digest contract for a definition and optional registry."
  (defspec-function cl-spec:definition-digest
    "A definition digest is a string when complete, otherwise NIL, with an optional registry key."
    (:args (definition digest-definition)
           &key ((:registry registry) (nullable registry-object) supplied))
    (:returns (values (nullable string) boolean (list-of digest-omission-data)))
    (:post-values (digest complete omissions)
      (if complete
          (and (stringp digest) (null omissions))
          (and (null digest) (consp omissions))))))

(defun cl-spec/specs/schema:register-contract-inputs ()
  "Register shared inputs and the small composite specs used by the laws."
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
           (:closed t))))

(defun cl-spec/specs/schema:register-definition-and-evidence-schemas ()
  "Register definition, case, state and diagnostic record schemas."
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

  (defspec condition-name-data
    (plist (:required (:name keyword))
           (:optional (:documentation string))
           (:closed t)))

  (defspec condition-name-list-data
    (list-of (nullable condition-name-data)))

  (defspec condition-names-data
    (plist (:optional (:pre condition-name-list-data)
                      (:post condition-name-list-data)
                      (:state-post condition-name-list-data))
           (:closed t)))

  (defspec case-condition-names-data
    (plist (:optional (:post condition-name-list-data)
                      (:state-post condition-name-list-data))
           (:closed t)))

  (defspec function-case-description-data
    (and
     (plist
      (:required
       (:name keyword)
       (:documentation (nullable string))
       (:when t)
       (:outcome (member :returns :signals :either))
       (:returns t)
       (:signals t)
       (:postconditions (list-of t)))
      (:optional
       (:post-value-variables (or (member :primary) (list-of symbol)))
       (:state-post (list-of t))
       (:condition-names case-condition-names-data)))
     (satisfies condition-names-projection-consistent-p)))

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
           (:condition-names condition-names-data)
           (:case-selection (member :exclusive))
           (:cases (list-of function-case-description-data))
           (:post-value-variables (or (member :primary) (list-of symbol)))))
          (satisfies condition-names-projection-consistent-p)))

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
    (:returns schema-info-data)))

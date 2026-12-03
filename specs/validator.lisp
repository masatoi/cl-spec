;;;; specs/validator.lisp

(defpackage #:cl-spec/specs/validator
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-validation-inputs
           #:register-validation-specifications
           #:register-validation-properties
           #:register-explanation-properties
           #:register-composite-validation-properties
           #:register-tagged-validation-property
           #:register-collection-constraints-property
           #:register-validation-case-property))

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

(defun cl-spec/specs/validator:register-validation-inputs ()
  "Register finite DSL inputs and the normalization error contract."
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
  (defspec arbitrary-symbol symbol (:generator symbol-generator)))

(defun cl-spec/specs/validator:register-validation-specifications ()
  "Register validation, explanation and compiled checker contracts."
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
    (:returns function)))

(defun cl-spec/specs/validator:register-validation-properties ()
  "Register normalization and validation laws and compare validation with explanation."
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
             (not (integerp value))))))

(defun cl-spec/specs/validator:register-explanation-properties ()
  "Register laws for compiled and rendered explanations."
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
                    t))))))

(defun cl-spec/specs/validator:register-composite-validation-properties ()
  "Register laws for membership, field validation and malformed declarations."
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
        (error () nil)))))

(defun cl-spec/specs/validator:register-tagged-validation-property ()
  "Register the law for validating a tagged branch."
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
             (refused-by-branch-p (list :kind :b :n n) :b))))))

(defun cl-spec/specs/validator:register-collection-constraints-property ()
  "Register the law for collection length and uniqueness constraints."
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
               (getf (first (getf (explain-data distinct '(1 1)) :errors)) :kind))))))

(defun cl-spec/specs/validator:register-validation-case-property ()
  "Register the law for coverage of admitted and refused validation cases."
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
                  (getf report :cases))))))

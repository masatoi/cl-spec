;;;; specs/fixtures/scenarios.lisp
;;;;
;;;; Fixtures, finite corpora and test-support specials for the executable
;;;; self-specifications under SPECS/.  Loading this file defines functions,
;;;; classes and variables only: it registers no definition, draws no value and
;;;; never changes CL-SPEC:*REGISTRY*.  The bundle in SPECS.LISP owns the
;;;; registration, and the fixture builders below take a fresh registry of their
;;;; own so a trial observes state the implementation under test cannot have
;;;; touched before the trial started.

(defpackage #:cl-spec/self-spec-fixtures
  (:nicknames #:cl-spec/specs/fixtures/scenarios)
  (:use #:cl)
  (:import-from #:cl-spec/main #:defgenerator #:defspec-function #:make-hash-table-registry)
  (:export #:fresh-counter-machine #:fresh-fixture-contract #:draw-fixture-check
   #:*function-projection-expectations*
   #:next-registration-scenario-kind
   #:*registry-constructor*
   #:make-registry-under-test
   #:*foreign-duplicate-name*
   #:*registration-scenario-kinds*
   #:registration-scenario-arguments
   #:call-with-registration-frame
   #:registration-frame-arguments
   #:registration-frame-table
   #:registration-frame-allowed-keys
   #:*scripted-registration-scenarios*
   #:*scripted-state-inputs*
   #:*scripted-validate-inputs*
   #:*state-projection-expectations*
   #:*validate-corpus*
   #:function-projection-fixtures
   #:index-keys-shape-p
   #:registration-index-shape-p
   #:registration-scenario
   #:registration-scenario-state-p
   #:registration-scenario-tags-p
   #:registration-scenario-targets-p
   #:self-registration-name
   #:*self-state-balance*
   #:*self-state-calls*
   #:self-state-capture-target
   #:self-state-observed-target
   #:*self-state-scenario*
   #:self-state-uncalled-target
   #:state-projection-fixtures
   #:validate-corpus-entry
   #:validation-reference-example))

(in-package #:cl-spec/self-spec-fixtures)

(defun self-fresh-increment (cell)
  "Increment one freshly allocated cell and return its new integer."
  (incf (car cell)))

(defun fresh-fixture-contract ()
  "Build a fresh-state contract in a private registry without changing the caller's registry."
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (defspec-function self-fresh-increment
      (:args (cell (list-of integer)))
      (:fixture
        (:isolation :fresh) (:version 1)
        (:recipe (recipe integer))
        (:setup (context) (declare (ignore context)) (list (list recipe)))
        (:cleanup (context) (declare (ignore recipe)) (clrhash context)))
      (:capture (before (car cell)))
      (:returns integer)
      (:state-post (= (car cell) (1+ before))))
    (cl-spec:find-function-spec 'self-fresh-increment)))

(defun draw-fixture-check ()
  "Draw a direct check with a passed, failed, rejected or cleanup-error verdict."
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (defspec-function identity
      (:args (value integer))
      (:fixture
       (:isolation :fresh) (:version 1) (:recipe (recipe integer))
       (:setup (context) (declare (ignore context)) (list recipe))
       (:cleanup (context)
         (declare (ignore context))
         (when (= recipe -2) (error "Fixture cleanup failed."))))
      (:pre (/= value -1))
      (:returns (range integer 1 *)))
    (cl-spec:check-fixture 'identity (- (random 6) 2)
                           :coverage (when (zerop (random 2)) '(:mode :observe)))))

(defun fresh-counter-machine ()
  "Build a small independent checker fixture. The target drops every :DROP increment."
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (cl-spec:defstate-machine self-counter (commands (member :tick :drop))
      :model 0 :target 0
      :model-step (lambda (model command)
                    (declare (ignore command))
                    (values (1+ model) (1+ model)))
      :target-step (lambda (target command)
                     (let ((next (if (eq :tick command) (1+ target) target)))
                       (values next next))))))

(defparameter *function-projection-expectations*
  (list :case-selection :exclusive
        :case-names '(:admitted :refused)
        :case-outcomes '(:returns :signals)
        :admitted-when '(>= n 0)
        :refused-when '(< n 0)
        :admitted-postconditions '((eq result n))
        :admitted-condition-names '(:post ((:name :returned-input)))
        :state-preconditions '((integerp n) (>= n 0))
        :state-condition-names
        '(:pre (nil (:name :nonnegative :documentation "The input is nonnegative.")))
        :state-case-condition-names
        '(:state-post ((:name :input-unchanged :documentation "The input is unchanged.")))
        :state-capture '((:name n-before :form n))
        :state-case-state-post '((= n n-before)))
  "Explicit expected projections, built here with the fixture's own symbols.

The property in CL-SPEC/SPECS compares these with EQUAL, which compares symbols
by identity.  A projection that substituted a same-named symbol from another
package is therefore rejected; comparing only symbol names would accept it.")

(defparameter *state-projection-expectations*
  (list :declared '(balance-before marker)
        :values (list (list :name 'balance-before :availability :collected :value 10)
                      (list :name 'marker :availability :collected :value nil))
        :capture-error-binding 'balance-before)
  "Explicit expected state evidence for the scripted :FORGET run.

:VALUES keeps a captured NIL, (:NAME MARKER :AVAILABILITY :COLLECTED :VALUE
NIL), distinct from a binding that was declared but never obtained; availability
is read from :AVAILABILITY, never from the shape of the value.")

;;; Test support.  Each special, when bound, replaces a finite random draw with a
;;; caller-supplied sequence, so a boundary test can name the exact inputs it runs
;;; instead of depending on what a seed happens to reach.

(defvar *scripted-validate-inputs* nil
  "When bound to a list, the validate generator pops one (FORM VALUE) per draw.")

(defvar *scripted-state-inputs* nil
  "When bound to a list, the result-projection fixtures pop one AMOUNT per draw.")

;;; Finite validate corpus.  Each admitted form is paired with a value it refuses,
;;; so a run that reaches both pairs reaches both named outcomes.  This is a finite
;;; corpus, not the whole DSL or the whole value domain.  VALIDATE-CORPUS-ENTRY below
;;; draws from it on behalf of VALIDATE-CORPUS-GENERATOR in SPECS.LISP.  Runs that
;;; must control which cases are reached do not rely on the draw: they bind
;;; *SCRIPTED-VALIDATE-INPUTS* to an explicit sequence, as the
;;; VALIDATE-CASES-CLASSIFY-ADMITTED-AND-REFUSED property in SPECS.LISP and the
;;; VALIDATE tests in TESTS/SELF-API-CONTRACTS-TEST.LISP do (one to reach both
;;; cases, one to miss :REFUSED on purpose).

(defparameter *validate-corpus*
  '((integer 0) (integer "refused")
    (string "ok") (string 3)
    (boolean t) (boolean 42)
    ((member 1 2 3) 2) ((member 1 2 3) 4)
    ((or integer string) "text") ((or integer string) :keyword)
    (null nil) (null t))
  "Finite (FORM VALUE) pairs spanning admitted and refused values.")

(defun bounded-validation-reference-p (value)
  "Check VALUE against the private reference examples with a four-reference budget."
  (let ((cl-spec:*registry* (make-hash-table-registry))
        (cl-spec:*reference-depth-limit* 4))
    (let ((spec (cl-spec:defspec validation-reference
                  (or null (tuple integer validation-reference)
                      (and (member :nonproductive) validation-reference)
                      (and (member :unresolved) missing-validation-reference)))))
      (funcall (cl-spec:compile-validator spec) value))))

(defun validation-reference-example (kind)
  "Return a spec and input that encounter the reference error named by KIND.

The CL type predicate propagates each condition from the nested validation."
  (list (cl-spec:normalize-spec-form '(type (satisfies bounded-validation-reference-p)))
        (ecase kind
          (:depth-exceeded '(1 (2 (3 (4 (5 nil))))))
          (:invalid-spec-form :nonproductive)
          (:unknown-spec :unresolved))))

(defun validate-corpus-entry ()
  "Return a scripted (FORM VALUE) pair or draw an ordinary or reference-error example."
  (if *scripted-validate-inputs*
      (pop *scripted-validate-inputs*)
      (case (random 5)
        (0 (validation-reference-example :depth-exceeded))
        (1 (validation-reference-example :invalid-spec-form))
        (2 (validation-reference-example :unknown-spec))
        (otherwise (nth (random (length *validate-corpus*)) *validate-corpus*)))))

;;; Explicit Function Spec projection fixtures.  Each call registers the three
;;; declarations in a registry of its own, so the projection property reads only
;;; definitions it made and the caller's registry is never touched.

(defun function-projection-fixtures ()
  "Register the explicit Function Spec projection fixtures and return the registry.

The three contracts are declared here, not derived from the projection under
test: one uses none of the new clauses, one declares a returns case and a
signals case, and one declares a capture binding and a per-case state-post."
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (defspec-function self-projection-plain
      "A contract that uses none of the case, capture or state-post clauses."
      (:args (n integer))
      (:returns integer)
      (:post (eq result n)))
    (defspec-function self-projection-cases
      "A contract with one returns case and one signals case."
      (:args (n integer))
      (:cases
       (:admitted
        "The nonnegative branch."
        (:when (>= n 0))
        (:returns integer)
        (:post ((:returned-input) (eq result n))))
       (:refused
        "The negative branch."
        (:when (< n 0))
        (:signals (type simple-error)))))
    (defspec-function self-projection-state
      "A contract that captures state and checks it in the selected case."
      (:args (n integer))
      (:pre (integerp n)
            ((:nonnegative "The input is nonnegative.") (>= n 0)))
      (:capture (n-before n))
      (:cases
       (:admitted
        "The only case, with a state-post."
        (:when (>= n 0))
        (:returns integer)
        (:post (eq result n))
        (:state-post ((:input-unchanged "The input is unchanged.")
                      (= n n-before))))))
    (list :registry cl-spec:*registry*
          :plain 'self-projection-plain
          :cases 'self-projection-cases
          :state 'self-projection-state)))

;;; Small stateful targets and their contracts, for the result-projection
;;; property.  The scenario special selects the mistake a target makes; the
;;; property always binds the balance before the run, so no trial starts from the
;;; object an earlier one mutated.

(defvar *self-state-balance* 0
  "Balance the current result-projection run starts from.")

(defvar *self-state-calls* 0
  "Target invocations of the current result-projection run.")

(defvar *self-state-scenario* :correct
  "Which behaviour the stateful projection targets perform.")

(defun self-state-observed-target (amount)
  "Withdraw AMOUNT on the correct path, or answer the receipt without changing it."
  (incf *self-state-calls*)
  (case *self-state-scenario*
    (:correct (decf *self-state-balance* amount) amount)
    (:forget amount)))

(defun self-state-capture-target (amount)
  "Target whose contract's :capture form signals before it can be called."
  (declare (ignore amount))
  (incf *self-state-calls*)
  :never)

(defun self-state-uncalled-target (amount)
  "Target whose contract's only case guard matches nothing."
  (declare (ignore amount))
  (incf *self-state-calls*)
  :never)

(defun self-state-nil-post-target (amount)
  "Target whose declared state-post is the form NIL."
  (declare (ignore amount))
  3)

(defun self-state-programmatic-target (amount)
  "Target whose state-post predicate is hand-written and reports no position."
  (declare (ignore amount))
  3)

(defun state-projection-fixtures ()
  "Register the result-projection fixtures and return the registry.

The generator pops *SCRIPTED-STATE-INPUTS*, so an inner run draws exactly the
amounts the property supplies."
  (let ((cl-spec:*registry* (make-hash-table-registry)))
    (defgenerator self-projection-amounts ()
      (list (pop *scripted-state-inputs*)))
    (defspec-function self-state-observed-target
      "A capture/state-post contract over STATE-OBSERVED-TARGET."
      (:args (amount (range integer 1 10)))
      (:args-generator self-projection-amounts)
      (:capture (balance-before *self-state-balance*)
                (marker nil))
      (:returns integer)
      (:post (= result amount))
      (:state-post (= *self-state-balance* (- balance-before amount))))
    (defspec-function self-state-capture-target
      "A contract whose capture form signals before the target runs."
      (:args (amount (range integer 1 10)))
      (:args-generator self-projection-amounts)
      (:capture (balance-before (error 'simple-error :format-control "fixture capture"))
                (marker nil))
      (:returns integer))
    (defspec-function self-state-uncalled-target
      "A case-carrying contract whose only guard matches nothing."
      (:args (amount (range integer 1 10)))
      (:args-generator self-projection-amounts)
      (:capture (balance-before *self-state-balance*))
      (:cases
       (:impossible
        "Guarded so that no trial selects it."
        (:when (> amount balance-before))
        (:returns integer)
        (:state-post (= *self-state-balance* balance-before)))))
    (defspec-function self-state-nil-post-target
      "A contract whose only state-post form is NIL."
      (:args (amount (range integer 1 10)))
      (:args-generator self-projection-amounts)
      (:returns integer)
      (:state-post nil))
    (cl-spec:register-function-spec
     (make-instance 'cl-spec:function-spec
                    :name 'self-state-programmatic-target
                    :argument-specs '((amount (range integer 1 10)))
                    :argument-generator 'self-projection-amounts
                    :return-spec 'integer
                    :state-postconditions '(self-state-programmatic-target)
                    :state-postcondition-function
                    (lambda (amount) (declare (ignore amount)) nil)))
    (list :registry cl-spec:*registry*
          :observed 'self-state-observed-target
          :capture 'self-state-capture-target
          :uncalled 'self-state-uncalled-target
          :nil-post 'self-state-nil-post-target
          :programmatic 'self-state-programmatic-target)))

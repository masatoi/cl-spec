;;;; specs/fixtures/registry.lisp

(defpackage #:cl-spec/specs/fixtures/registry
  (:use #:cl)
  (:import-from #:cl-spec/specs/fixtures/scenarios))

(in-package #:cl-spec/self-spec-fixtures)

;;; Fixed declarations for the registry state contract.  They are symbols rather
;;; than values the scenario computes, so the expected after-state follows from
;;; the declared input and the observed before-state alone.

(defparameter *self-registration-names*
  '(:subject self-registration-subject
    :sentinel self-registration-sentinel
    :shared-target self-shared-target
    :old-target self-old-target
    :new-target self-new-target
    :shared-tag self-shared-tag
    :old-tag self-old-tag
    :new-tag self-new-tag)
  "Fixed symbols the registry state contract declares, indexes and then checks.")

(defun self-registration-name (key)
  "Return the fixed registration symbol named by KEY.

The contract's capture, guards and state-post read the symbol through this
function, so the expected index key is stated once and never re-derived from the
registry it is checking."
  (getf *self-registration-names* key))

(defun registration-scenario-targets-p (targets)
  "True for exactly the explicit target arguments REGISTRATION-SCENARIO returns.

The contract declares this finite domain rather than T.  Its state-post names
the scenario's fixed target symbols, so it is a statement about these inputs,
not about arbitrary index lists; a generator producing some other valid list is
outside the contract, not a counterexample to it."
  (or (eql targets 42)
      (equal targets (list (self-registration-name :new-target)
                           (self-registration-name :shared-target)))))

(defun registration-scenario-tags-p (tags)
  "True for exactly the explicit tag arguments REGISTRATION-SCENARIO returns.

See REGISTRATION-SCENARIO-TARGETS-P for why the contract declares this finite
domain instead of T."
  (or (equal tags "not-a-symbol")
      (equal tags (list (self-registration-name :new-tag)
                        (self-registration-name :shared-tag)))))

(defun registration-scenario-state-p (registry name targets tags)
  "True when REGISTRY is in exactly the initial state REGISTRATION-SCENARIO builds.

The state contract's expected index keys are the scenario's fixed symbols, so the
common :PRE has to admit the whole scenario, not only the argument values.  A
registry that carries the same argument values but some other history is outside
the contract, not a counterexample to it."
  (labels ((same-name-set-p (left right)
             (null (set-exclusive-or left right))))
    (let* ((subject (self-registration-name :subject))
           (sentinel (self-registration-name :sentinel))
           (new-target (self-registration-name :new-target))
           (old-target (self-registration-name :old-target))
           (shared-target (self-registration-name :shared-target))
           (new-tag (self-registration-name :new-tag))
           (old-tag (self-registration-name :old-tag))
           (shared-tag (self-registration-name :shared-tag))
           (subject-present (nth-value 1 (cl-spec:registry-find-property registry subject))))
      (and (eq name subject)
           (nth-value 1 (cl-spec:registry-find-property registry sentinel))
           (same-name-set-p (cl-spec:registry-properties-for registry new-target) nil)
           (same-name-set-p (cl-spec:registry-properties-for registry old-target)
                            (when subject-present (list subject)))
           (same-name-set-p (cl-spec:registry-properties-for registry shared-target)
                            (if subject-present (list subject sentinel) (list sentinel)))
           (same-name-set-p (cl-spec:registry-properties-with-tag registry new-tag) nil)
           (same-name-set-p (cl-spec:registry-properties-with-tag registry old-tag)
                            (when subject-present (list subject)))
           (same-name-set-p (cl-spec:registry-properties-with-tag registry shared-tag)
                            (if subject-present (list subject sentinel) (list sentinel)))
           ;; The argument values agree with the observed initial state.
           (if (eql targets 42)
               subject-present
               (equal targets (list new-target shared-target)))
           (if (equal tags "not-a-symbol")
               subject-present
               (equal tags (list new-tag shared-tag)))))))

(defvar *scripted-registration-scenarios* nil
  "When bound to a list, REGISTRATION-SCENARIO pops one scenario kind per draw.
Each entry is :NEW, :REPLACE, :REFUSED-TARGETS or :REFUSED-TAGS.")

(defun index-keys-shape-p (keys)
  "Independent shape check for explicit registry index keys.

Deliberately not the registry's own predicate: this is the oracle the state
contract compares the implementation's acceptance against, so it must not share
the code under test.  Total, so a malformed index argument cannot make a case
guard signal instead of selecting the refusal case."
  (handler-case (and (listp keys) (every #'symbolp keys))
    (error () nil)))

(defun registration-index-shape-p (targets tags)
  "True when both explicit index arguments have the shape the API documents."
  (and (index-keys-shape-p targets) (index-keys-shape-p tags)))

(defun make-registration-subject (name)
  "Return a fresh, valid property the registration contract can index."
  (make-instance 'cl-spec:property :name name :arguments '((x integer))
                 :function (lambda (x) (declare (ignore x)) t)))

(defvar *registry-constructor* #'make-hash-table-registry
  "Function of no arguments returning an empty registry for the registry-protocol checks.

Every registry law and registry contract in the bundle builds the registry it
checks through MAKE-REGISTRY-UNDER-TEST, so binding this special runs the same
checks against another implementation of the REGISTRY-* protocol, including a
deliberately faulty one.  The registration fixture reads it at setup, so a saved
recipe rechecked under the same binding reconstructs the same implementation.")

(defun make-registry-under-test ()
  "Return a fresh, empty registry from *REGISTRY-CONSTRUCTOR*."
  (funcall *registry-constructor*))

(defparameter *foreign-duplicate-name* 'self-duplicate-item
  "A symbol of this package whose name CL-SPEC/SPECS also interns in its own package.

The registry laws register definitions under both symbols to require that a
registry keys entries by symbol identity, not by symbol name.")

(defparameter *registration-scenario-kinds*
  '(:new :replace :refused-targets :refused-tags)
  "The finite scenario keywords the registry state contract takes as its fixture recipe.")

(defun next-registration-scenario-kind ()
  "Return one scenario keyword, scripted or drawn from the finite scenario set."
  (if *scripted-registration-scenarios*
      (pop *scripted-registration-scenarios*)
      (nth (random (length *registration-scenario-kinds*)) *registration-scenario-kinds*)))

(defun registration-scenario-arguments (kind)
  "Return an argument list for REGISTRY-REGISTER-PROPERTY for scenario KIND.

Every call builds a new target registry and a sentinel property that shares a
target and a tag with the subject, so the state contract's state-post can check
that a replacement retracts only the subject's own stale keys and leaves the
sentinel's entries alone.  The subjects are fresh instances; the names, targets
and tags are the fixed declarations above.  KIND is the registry contract's
fixture recipe, so this function is its whole state construction."
  (let ((registry (make-registry-under-test))
        (sentinel (make-registration-subject (self-registration-name :sentinel))))
    (cl-spec:registry-register-property
     registry (self-registration-name :sentinel) sentinel
     :targets (list (self-registration-name :shared-target))
     :tags (list (self-registration-name :shared-tag)))
    (when (member kind '(:replace :refused-targets :refused-tags))
      (cl-spec:registry-register-property
       registry (self-registration-name :subject)
       (make-registration-subject (self-registration-name :subject))
       :targets (list (self-registration-name :shared-target)
                      (self-registration-name :old-target))
       :tags (list (self-registration-name :shared-tag)
                   (self-registration-name :old-tag))))
    (list registry
          (self-registration-name :subject)
          (make-registration-subject (self-registration-name :subject))
          :targets (if (eq kind :refused-targets)
                       42
                       (list (self-registration-name :new-target)
                             (self-registration-name :shared-target)))
          :tags (if (eq kind :refused-tags)
                    "not-a-symbol"
                    (list (self-registration-name :new-tag)
                          (self-registration-name :shared-tag))))))

(defvar *registration-frame-registry* nil
  "Registry that the active registration fixture exposes to its frame observer.")

(defvar *registration-frame-property-ids* nil
  "Trial-local identities for property definitions in successive frame snapshots.")

(defun call-with-registration-frame (trial)
  "Scope the registration observer to one fixture trial."
  (let ((*registration-frame-registry* nil)
        (*registration-frame-property-ids* (make-hash-table :test #'eq)))
    (funcall trial)))

(defun registration-frame-arguments (scenario)
  "Build a new registration scenario and expose its registry within the fixture."
  (let ((arguments (registration-scenario-arguments scenario)))
    (setf *registration-frame-registry* (first arguments))
    arguments))

(defun registration-frame-table ()
  "Project property identities and fixture index memberships through registry readers."
  (let ((table (make-hash-table :test #'equal))
        (registry *registration-frame-registry*)
        (ids *registration-frame-property-ids*))
    (when registry
      (dolist (name (cl-spec:registry-list-properties registry))
        (multiple-value-bind (property present) (cl-spec:registry-find-property registry name)
          (setf (gethash (list :property name) table)
                (when present
                  (or (gethash property ids)
                      (setf (gethash property ids) (1+ (hash-table-count ids))))))))
      ;; Observe the fixture's key vocabulary in both indexes to catch index mixing.
      (loop for (role key) on *self-registration-names* by #'cddr
            unless (member role '(:subject :sentinel))
              do (dolist (name (cl-spec:registry-properties-for registry key))
                   (incf (gethash (list :target key name) table 0)))
                 (dolist (name (cl-spec:registry-properties-with-tag registry key))
                   (incf (gethash (list :tag key name) table 0)))))
    table))

(defun registration-frame-allowed-keys (name targets tags replacing-p)
  "Allow changes only to NAME and its submitted or replaced index memberships."
  (when (registration-index-shape-p targets tags)
    (append (list (list :property name))
            (mapcar (lambda (target) (list :target target name)) targets)
            (mapcar (lambda (tag) (list :tag tag name)) tags)
            (when replacing-p
              (list (list :target (self-registration-name :old-target) name)
                    (list :tag (self-registration-name :old-tag) name))))))

(defun registration-scenario ()
  "Return an argument list for one scripted or randomly drawn registration scenario."
  (registration-scenario-arguments (next-registration-scenario-kind)))

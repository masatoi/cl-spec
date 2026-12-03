;;;; specs/counterexample.lisp

(defpackage #:cl-spec/specs/counterexample
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-artifact-decoding-specification
           #:register-result-and-artifact-inputs
           #:register-recheck-schema
           #:register-counterexample-specifications
           #:register-artifact-value-property
           #:register-artifact-roundtrip-property))

(in-package #:cl-spec/specs)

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

(defun cl-spec/specs/counterexample:register-artifact-decoding-specification ()
  "Register the counterexample decoder contract."
  (defspec-function cl-spec:deserialize-counterexample-artifact
    "Malformed saved artifacts are refused without reader evaluation."
    (:args (wire (member "" "bad" "#.(error \"must not execute\")" "AV1 (999)")))
    (:signals (type cl-spec:invalid-counterexample-artifact))))

(defun cl-spec/specs/counterexample:register-result-and-artifact-inputs ()
  "Register generated results and counterexamples for projection and recheck."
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
      (list artifact :state-policy :stateless :registry registry))))

(defun cl-spec/specs/counterexample:register-recheck-schema ()
  "Register the counterexample recheck record schema."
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
      (:failure t)))))

(defun cl-spec/specs/counterexample:register-counterexample-specifications ()
  "Register contracts for saving and rechecking counterexamples."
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
                  (eq (getf result :selection) (getf saved :selection)))))))

(defun cl-spec/specs/counterexample:register-artifact-value-property ()
  "Register the portable value codec law."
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
    (same-artifact-value-p value (deserialize-artifact-value (serialize-artifact-value value)))))

(defun cl-spec/specs/counterexample:register-artifact-roundtrip-property ()
  "Register the counterexample serialization and recheck law."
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
                       :status)))))))

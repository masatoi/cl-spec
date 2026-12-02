;;;; src/counterexample-signature.lisp

(defpackage #:cl-spec/src/counterexample-signature
  (:use #:cl)
  (:import-from #:cl-spec/src/execution #:failure-identities-match-p #:same-value-p)
  (:import-from #:cl-spec/src/utils/artifact-values
                #:encode-artifact-value #:decode-artifact-value #:artifact-value-error)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:import-from #:cl-spec/src/function-spec
                #:function-spec-cases #:function-case-name
                #:function-case-outcome-parts #:function-spec-state-frame)
  (:import-from #:cl-spec/src/ir
                #:tuple-spec #:reference-spec #:reference-spec-target #:spec-children
                #:bounded-collection-spec #:nullable-spec #:not-spec)
  (:import-from #:cl-spec/src/field-spec #:field-spec #:field-spec-fields
                #:field-key #:field-value-spec)
  (:import-from #:cl-spec/src/map-spec #:map-of-spec #:map-spec-key-spec #:map-spec-value-spec)
  (:import-from #:cl-spec/src/tagged-union #:tagged-union-spec #:find-branch #:branch-spec)
  (:import-from #:cl-spec/src/call-schema #:return-values-spec #:call-arguments-spec)
  (:import-from #:cl-spec/src/state-frame-definition #:state-frame-clauses)
  (:import-from #:cl-spec/src/schema #:resolve-definition)
  (:export #:valid-artifact-signature-p #:valid-recipe-signature-p
           #:diagnostic-failure-reason-p #:copy-artifact-diagnostic
           #:artifact-failure-matches-p #:failure-signature-clause))

(in-package #:cl-spec/src/counterexample-signature)

(defun case-signature-parts (signature)
  "Split SIGNATURE into (values CASE-NAME INNER WRAPPED-P).

A function-spec failure of a selected case wraps the established identity as
(:CASE NAME . INNER).  Anything else is returned unchanged with WRAPPED-P NIL, so
the case-less shapes are read exactly as before."
  (if (and (consp signature) (eq :case (first signature)))
      (values (second signature) (cddr signature) t)
      (values nil signature nil)))

(defun valid-machine-signature-p (signature reason status)
  "Check a state-machine identity without resolving or executing its definition."
  (and (eq (first signature) :state-machine)
       (eq (second signature) reason)
       (case reason
         (:observation-mismatch
          (and (eq status :failed) (= (length signature) 3) (keywordp (third signature))))
         (:invariant-violation
          (and (eq status :failed) (= (length signature) 3)
               (typep (third signature) '(or null keyword))))
         (:machine-error
          (and (eq status :error) (= (length signature) 5) (symbolp (fifth signature))
               (case (third signature)
                 ((:commands :model-setup :target-setup) (null (fourth signature)))
                 (:invariant (typep (fourth signature) '(or null keyword)))
                 ((:enabled :model-step :target-step :compare) (keywordp (fourth signature)))))))))

(defun valid-signature-shape-p (signature reason status kind)
  "Recognize one unwrapped failure identity against its reason and status."
  (and (finite-list-p signature)
       (if (eq kind :property)
           (case reason
             ((:observation-mismatch :invariant-violation :machine-error)
              (valid-machine-signature-p signature reason status))
             (:predicate-false (and (eq status :failed) (equal signature '(:property-false))))
             (:condition (and (eq status :error) (= (length signature) 2)
                              (eq (first signature) :property-condition)
                              (symbolp (second signature)))))
           (case reason
             ((:return-spec :postcondition)
              (and (eq status :failed) (= (length signature) 3)
                   (member (first signature) '(:return-value :return-values))
                    (eq (second signature) reason)))
             (:missing-condition
              (and (eq status :failed) (equal signature '(:missing-condition))))
             (:condition-spec
              (and (eq status :error) (= (length signature) 3)
                   (eq (first signature) :condition-spec) (symbolp (second signature))))
             ((:condition :contract-error)
              (and (eq status :error) (= (length signature) 2)
                   (eq (first signature) (if (eq reason :condition) :target-signal :contract-error))
                   (symbolp (second signature))))))))

(defun valid-artifact-signature-p (data kind)
  "Recognize the artifact failure identity for KIND.

Function-spec artifacts can wrap an outcome failure as (:CASE NAME . INNER),
where NAME is a keyword. The inner identity must match the recorded reason
and status."
  (multiple-value-bind (case-name inner wrapped-p)
      (case-signature-parts (getf data :signature))
    (and (finite-list-p (getf data :signature))
         (or (not wrapped-p)
             (and (eq kind :function-spec) (keywordp case-name)))
         (valid-signature-shape-p inner (getf data :reason) (getf data :status) kind))))

(defun valid-recipe-signature-p (data)
  "Recognize function, state-post and frame failure identities for version two."
  (or (valid-artifact-signature-p data :function-spec)
      (multiple-value-bind (case-name signature wrapped)
          (case-signature-parts (getf data :signature))
        (and (or (not wrapped) (keywordp case-name))
             (finite-list-p signature)
             (case (getf data :reason)
               (:state-postcondition
                (and (eq :failed (getf data :status))
                     (case (first signature)
                       (:state-postcondition
                        (and (= 2 (length signature))
                             (typep (second signature) '(integer 0 *))))
                       (:state-frame
                        (and (= 3 (length signature)) (second signature)
                             (symbolp (second signature)))))))
               (:contract-error
                (and (eq :error (getf data :status))
                     (case (first signature)
                       (:state-post
                        (and (= 4 (length signature))
                             (typep (second signature) '(integer 0 *))
                             (eq :contract-error (third signature))
                             (symbolp (fourth signature))))
                       (:state-frame
                        (and (= 5 (length signature)) (eq :error (second signature))
                             (third signature) (symbolp (third signature))
                             ;; Persisted fixtures require a target call.
                             (member (fourth signature)
                                     '(:after :compare :key :project-before :project-after))
                             (symbolp (fifth signature))))))))))))

(defun diagnostic-failure-reason-p (reason)
  "Recognize a failure identity that contains schema-owned EXPLAIN descriptors."
  (member reason '(:return-spec :condition-spec)))

(defun copy-artifact-diagnostic (value)
  "Represent shared schema-owned diagnostic data as a tree within the artifact limits."
  (decode-artifact-value (encode-artifact-value value :expand-sharing t)))

(defun same-diagnostic-header-p (original current)
  "Check the case, outcome and reason or condition type before copying diagnostic shapes."
  (multiple-value-bind (original-case before) (case-signature-parts original)
    (multiple-value-bind (current-case after) (case-signature-parts current)
      (and (eq original-case current-case)
           (eq (first before) (first after))
           (eq (second before) (second after))))))

(defun artifact-failure-matches-p (original current reason)
  "Compare saved evidence with the live identity, including its persisted diagnostic form."
  (or (failure-identities-match-p original current)
      (and (diagnostic-failure-reason-p reason)
           (same-diagnostic-header-p original current)
           (handler-case
               (failure-identities-match-p original (copy-artifact-diagnostic current))
             ;; A larger or unsupported new diagnostic cannot equal the saved tree.
             (artifact-value-error () nil)))))

(defun unique-shape-fields-p (shape keys)
  "Check that each of the diagnostic fields used for this decision occurs at most once."
  (let ((seen nil))
    (loop for (key) on shape by #'cddr
          when (member key keys)
            do (when (member key seen) (return nil))
               (push key seen)
          finally (return t))))

(defun declared-arity-error-p (spec kind shape)
  "Check whether a fixed-values declaration could produce the saved arity evidence."
  (let ((arity (length (spec-children spec))))
    (multiple-value-bind (descriptor-p descriptor) (get-properties shape '(:expected))
      (and (or (eq kind :extra-values) (plusp arity))
           (unique-shape-fields-p shape '(:expected-length :expected))
           (eql arity (getf shape :expected-length arity))
           (or (not descriptor-p)
               (and (consp descriptor) (eq :values (first descriptor))
                    (finite-list-p (rest descriptor))
                    (= arity (length (rest descriptor)))))))))

(defun field-at-saved-key (spec key)
  "Return the child when one declared field matches the persisted form of KEY."
  (flet ((key-tree (value)
           (when (or (consp value) (vectorp value))
             (handler-case (copy-artifact-diagnostic value)
               (artifact-value-error () nil)))))
    (let ((tree (key-tree key)) (match nil))
      (dolist (field (field-spec-fields spec) match)
        (let ((name (field-key field)))
          ;; AV1 copies compound keys and expands sharing in diagnostic data.
          ;; Even distinct EQ keys may therefore have the same persisted tree.
          (when (or (eql key name) (and tree (same-value-p tree (key-tree name))))
            (when match (return nil))
            (setf match (field-value-spec field))))))))

(defun declared-return-path-p (node tuples shape arity-kind registry)
  "Follow the recorded selectors through the declaration without executing its readers."
  (multiple-value-bind (branch-p branch) (get-properties shape '(:branch))
    (let ((fields (getf shape :field-path))
          (entries (getf shape :entry-path))
          (branches (getf shape :branch-path (when branch-p (list branch))))
          (visited nil))
      (when (and (every #'finite-list-p (list fields entries branches))
                 (or (not branch-p) (and branch (eq branch (car (last branches))))))
        (loop while node
              do (when (and (not (or tuples fields entries branches))
                            (or (null arity-kind) (typep node 'return-values-spec)))
                   (return (or (null arity-kind) (declared-arity-error-p node arity-kind shape))))
                 (cond
                   ;; These validators forward a child's diagnostic without adding a selector.
                   ((typep node '(or reference-spec bounded-collection-spec nullable-spec not-spec))
                    (when (member node visited) (return nil))
                    (push node visited)
                    (setf node (if (typep node 'reference-spec)
                                   (resolve-definition (reference-spec-target node) :spec registry)
                                   (first (spec-children node)))))
                   (t
                    ;; Every edge below consumes a selector. A recursive type may now recur.
                    (setf visited nil
                          node
                          (typecase node
                            ((or tuple-spec call-arguments-spec)
                             (when tuples
                               (let ((index (pop tuples)) (children (spec-children node)))
                                 (when (< index (length children)) (nth index children)))))
                            (field-spec
                             (when fields (field-at-saved-key node (pop fields))))
                            (map-of-spec
                             (case (pop entries)
                               (:key (map-spec-key-spec node))
                               (:value (map-spec-value-spec node))))
                            (tagged-union-spec
                             (when branches
                               (let ((selected (find-branch node (pop branches))))
                                 (when selected (branch-spec selected))))))))))))))

(defun fixed-return-position (shape returns registry)
  "Read a declared outer position or :ARITY from one recorded diagnostic."
  (when (and (finite-list-p shape) (evenp (length shape))
             (unique-shape-fields-p shape '(:tuple-path :field-path :entry-path
                                            :branch-path :branch :kind)))
    (let* ((path (getf shape :tuple-path))
           (kind (getf shape :kind))
           (arity-kind (when (member kind '(:missing-values :extra-values)) kind)))
      (when (and (or path arity-kind)
                 (finite-list-p path) (every (lambda (step) (typep step '(integer 0 *))) path)
                 (declared-return-path-p returns path shape arity-kind registry))
        (if path (first path) :arity)))))

(defun fixed-return-clause (shapes returns registry)
  "Identify a fixed arity failure or the set of declared outer positions that failed."
  (when (finite-list-p shapes)
    (let ((positions nil))
      (dolist (shape shapes)
        (let ((position (fixed-return-position shape returns registry)))
          (case position
            ((nil) (return-from fixed-return-clause nil))
            (:arity (return-from fixed-return-clause (when (null (rest shapes)) :arity)))
            (t (push position positions)))))
      (when positions
        (cons :return-positions
              (loop for (index next) on (sort positions #'<)
                    unless (eql index next) collect index))))))

(defun indexed-clause (kind index forms)
  "Identify a zero-based form in the matched declaration."
  (when (and (typep index '(integer 0 *)) (< index (length forms)))
    (list kind index)))

(defun declared-outcome-clause (inner contract selected-case registry)
  "Locate the unwrapped failure INNER within the outcome declared for SELECTED-CASE."
  (multiple-value-bind (returns signals post post-forms values-post-p state-post state-forms)
      (function-case-outcome-parts contract selected-case)
    (declare (ignore post state-post))
    (case (first inner)
      ((:return-value :return-values)
       (case (second inner)
         (:postcondition
          (let ((detail (third inner)))
            (when (and (eq (first inner) (if values-post-p :return-values :return-value))
                       (typep detail '(cons (eql :post-form) (cons t null))))
              (indexed-clause :post (getf detail :post-form) post-forms))))
         (:return-spec
          (typecase returns
            (return-values-spec
             (when (eq (first inner) :return-values)
               (fixed-return-clause (third inner) returns registry)))
            (null nil)
            (t (when (eq (first inner) :return-value) :returns))))))
      ((:missing-condition :condition-spec) (when signals :signals))
      (:state-postcondition (indexed-clause :state-post (second inner) state-forms))
      (:state-frame
       (let ((frame (function-spec-state-frame contract)))
         (when (and frame (= 3 (length inner)) (assoc (second inner) (state-frame-clauses frame)))
           (list :modifies (second inner))))))))

(defun failure-signature-clause (signature contract registry)
  "Identify a declared location from a signature without evaluating the case guards."
  (multiple-value-bind (case-name inner) (case-signature-parts signature)
    (let* ((cases (function-spec-cases contract))
           (selected (find case-name cases :key #'function-case-name)))
      (when (if cases selected (null case-name))
        (let ((clause (declared-outcome-clause inner contract selected registry)))
          (when clause (list case-name clause)))))))

;;;; src/law-requirements.lisp

(defpackage #:cl-spec/src/law-requirements
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:import-from #:cl-spec/src/contract-runner #:suite-evidence-policy #:*default-contract-policy*)
  (:import-from #:cl-spec/src/execution #:snapshot-value)
  (:import-from #:cl-spec/src/property #:property-targets)
  (:import-from #:cl-spec/src/registry
                #:*registry* #:check-registry #:registry-store-law-record #:registry-law-records
                #:sorted-symbols #:find-property #:find-function-spec
                #:registry-revision #:registry-observation)
  (:import-from #:cl-spec/src/schema #:definition-digest #:digest-exclusions)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:export #:register-law #:register-law-set #:register-requirements
           #:requirements-data #:list-requirement-targets
           #:law-index #:catalog-requirement-report #:normalized-obligation-key-p))

(in-package #:cl-spec/src/law-requirements)

(defparameter *scope-keys* '(:parameters :condition :domain :observation :execution-model))

(defun reject-declaration (operator field value reason)
  (error 'invalid-argument :operator operator :argument field :datum value :reason reason))

(defun law-symbol-p (value)
  (and (symbolp value) value (symbol-package value)))

(defun require-law-name (name operator field)
  (unless (law-symbol-p name)
    (reject-declaration operator field name "expected an interned non-NIL symbol"))
  name)

(defun normalized-names (names operator field)
  (unless (and (finite-list-p names) (every #'law-symbol-p names))
    (reject-declaration operator field names "expected a proper list of interned symbols"))
  (sorted-symbols (remove-duplicates names :test #'eq)))

(defun scope-value-p (value)
  ;; Bound work even if the caller supplies circular or highly shared input.
  (loop with pending = (list (cons value 0))
        for nodes from 1
        while pending
        for (item . depth) = (pop pending)
        always
        (and (<= nodes 10000) (<= depth 128)
             (typecase item
               (cons (push (cons (cdr item) depth) pending)
                     (push (cons (car item) (1+ depth)) pending))
               (symbol (or (null item) (law-symbol-p item)))
               ((or rational character string) t)))))

(defun normalize-obligation (value operator)
  (unless (and (finite-list-p value) (>= (length value) 2) (eq :law (first value)))
    (reject-declaration operator :obligation value "expected (:LAW NAME &rest SCOPE)"))
  (require-law-name (second value) operator :law)
  (let ((keys nil) (scope (cddr value)))
    (loop for (key descriptor) on scope by #'cddr
          for tail on scope by #'cddr
          do (unless (and (cdr tail) (member key *scope-keys*) (not (member key keys))
                          (scope-value-p descriptor))
               (reject-declaration operator :scope scope "invalid or repeated scope field"))
             (push key keys))
    (list* :law (second value)
           (loop for key in *scope-keys* append (list key (snapshot-value (getf scope key)))))))

(defun normalized-obligation-key-p (key)
  "Check a saved obligation KEY without copying its scope values."
  (when (and (consp key) (eq :law (first key))
             (consp (rest key)) (law-symbol-p (second key)))
    (let ((tail (cddr key)))
      (and (loop for field in *scope-keys*
                 always (and (consp tail) (consp (cdr tail))
                             (eq field (first tail))
                             (prog1 (scope-value-p (second tail))
                               (setf tail (cddr tail)))))
           (null tail)))))

(defun declaration-order-key (data)
  ;; DATA contains only ordinary reader data with qualified, interned symbols.
  (with-standard-io-syntax
    (let ((*package* (find-package "KEYWORD")) (*print-circle* nil))
      (prin1-to-string data))))

(defun sorted-declarations (records &key (key #'identity))
  (mapcar #'cdr
          (sort (loop for record in records
                      collect (cons (declaration-order-key (funcall key record)) record))
                #'string< :key #'car)))

(defun store-declaration (kind name fields registry operator)
  (let ((record (list* :schema-version 1 :record-kind kind :name name fields)))
    (registry-store-law-record (check-registry registry operator) kind name record)
    (snapshot-value record)))

(defun register-law (name &key revision description helpers (registry *registry*))
  "Register the named semantic law and its explicit positive REVISION in REGISTRY.
DESCRIPTION and HELPERS document its meaning and external implementation dependencies."
  (require-law-name name 'register-law :name)
  (unless (typep revision '(integer 1 *))
    (reject-declaration 'register-law :revision revision "expected a positive integer"))
  (unless (typep description '(or null string))
    (reject-declaration 'register-law :description description "expected a string or NIL"))
  (store-declaration :law name
                     (list :revision revision :description (and description (copy-seq description))
                           :helpers (normalized-names helpers 'register-law :helpers))
                     registry 'register-law))

(defun register-law-set (name members &key (registry *registry*))
  "Register NAME as a set of (:LAW NAME &rest SCOPE) and (:LAW-SET NAME) references.
References may be forward references. REQUIREMENTS-DATA diagnoses unresolved edges."
  (require-law-name name 'register-law-set :name)
  (unless (finite-list-p members)
    (reject-declaration 'register-law-set :members members "expected a proper list"))
  (let ((normalized
          (loop for member in members
                collect (if (and (consp member) (eq :law (first member)))
                            (normalize-obligation member 'register-law-set)
                            (progn
                              (unless (and (finite-list-p member) (= 2 (length member))
                                           (eq :law-set (first member)))
                                (reject-declaration 'register-law-set :members member
                                                    "expected a law or law set reference"))
                              (list :law-set (require-law-name (second member)
                                                               'register-law-set :law-set)))))))
    (store-declaration :law-set name
                       (list :members (sorted-declarations
                                       (remove-duplicates normalized :test #'equal)))
                       registry 'register-law-set)))

(defun normalize-bindings (bindings)
  (unless (finite-list-p bindings)
    (reject-declaration 'register-requirements :bindings bindings "expected a proper list"))
  (let ((seen (make-hash-table :test #'equal)) (rows nil))
    (dolist (binding bindings)
      (unless (and (finite-list-p binding) (= 2 (length binding)))
        (reject-declaration 'register-requirements :bindings binding
                            "expected (OBLIGATION SPECIFICATION)"))
      (destructuring-bind (obligation specification) binding
        (let ((key (normalize-obligation obligation 'register-requirements)))
          (unless (and (finite-list-p specification) (= 2 (length specification))
                       (case (first specification)
                         ((:property :function-spec) (law-symbol-p (second specification)))
                         (:not-applicable (and (stringp (second specification))
                                               (plusp (length (second specification)))))))
            (reject-declaration 'register-requirements :bindings specification
                                "expected a typed specification name or an exemption with reason"))
          (let ((previous (gethash key seen)))
            (cond (previous
                   (unless (equal previous specification)
                     (reject-declaration 'register-requirements :bindings binding
                                         "conflicting bindings for one obligation")))
                  (t (setf (gethash key seen) specification)
                     (push (list key (snapshot-value specification)) rows)))))))
    (sorted-declarations rows :key #'first)))

(defun register-requirements (target law-sets &key bindings policy (registry *registry*))
  "Declare TARGET's LAW-SETS, exact obligation BINDINGS and evidence POLICY.
A binding pairs an obligation form with (:PROPERTY NAME), (:FUNCTION-SPEC NAME)
or (:NOT-APPLICABLE REASON). A NIL policy uses the CHECK-CONTRACTS baseline."
  (require-law-name target 'register-requirements :target)
  (store-declaration :requirement-declaration target
                     (list :law-sets (normalized-names law-sets 'register-requirements :law-sets)
                           :bindings (normalize-bindings bindings)
                           :policy (if policy (suite-evidence-policy policy)
                                       (copy-tree *default-contract-policy*)))
                     registry 'register-requirements))

(defun law-index (registry)
  "Index the read-only law records in one REGISTRY enumeration."
  (let ((index (make-hash-table :test #'equal)))
    (dolist (record (registry-law-records registry) index)
      (setf (gethash (cons (getf record :record-kind) (getf record :name)) index) record))))

(defun resolve-law-sets (roots index &key (legacy-order-p t))
  ;; An explicit DFS stack keeps the path of active ancestors and visits each set once.
  (let ((pending (mapcar (lambda (name) (list :enter name nil)) roots))
        (states (make-hash-table :test #'eq))
        (obligations (make-hash-table :test #'equal))
        (obligation-keys nil) (sets nil) (unknown-sets nil) (diagnostics nil))
    (loop while pending
          for (action name path) = (pop pending)
          do (cond
               ((eq action :leave) (setf (gethash name states) :done))
               ((eq :active (gethash name states))
                (push (list :kind :cycle :path (reverse (cons name path))) diagnostics))
               ((null (gethash name states))
                (let ((set (gethash (cons :law-set name) index)))
                  (cond
                    (set
                     (push set sets)
                     (setf (gethash name states) :active)
                     (push (list :leave name nil) pending)
                     (let ((next-path (cons name path)) (children nil))
                       (dolist (member (getf set :members))
                         (ecase (first member)
                           (:law-set (push (list :enter (second member) next-path) children))
                           (:law
                            (let ((origins (gethash member obligations)))
                              (unless origins (push member obligation-keys))
                              (setf (gethash member obligations) (cons name origins))))))
                       (setf pending (nreconc children pending))))
                    (t (setf (gethash name states) :done)
                       (push name unknown-sets)
                       (push (list :kind :unknown-law-set :name name) diagnostics)))))))
    (let ((rows (loop for key in (nreverse obligation-keys)
                      collect (list key (sorted-symbols (gethash key obligations))))))
      ;; Saved evidence includes the existing order of the reached set records.
      (values (sorted-declarations sets :key (lambda (set) (getf set :name)))
              (if legacy-order-p (sorted-declarations rows :key #'first) rows)
              (sorted-symbols unknown-sets)
              (nreverse diagnostics)))))

(defun specification-binding (target specification registry)
  "Return a binding diagnostic and the matching executable definition, if present."
  (destructuring-bind (&optional kind name) specification
    (case kind
      (:not-applicable (values :not-applicable nil))
      ((:property :function-spec)
       (let ((definition (if (eq kind :property) (find-property name registry)
                             (find-function-spec name registry))))
         (cond ((null definition) (values :missing nil))
               ((if (eq kind :property) (member target (property-targets definition))
                    (eq target name))
                (values :bound definition))
               (t (values :target-mismatch nil)))))
      (otherwise (values :unmapped nil)))))

(defun requirement-rows (target resolved bindings index registry identity-p)
  (let ((rows nil) (diagnostics nil) (used-bindings (make-hash-table :test #'equal))
        (digests (when identity-p (make-hash-table :test #'equal))))
    (dolist (binding bindings)
      (setf (gethash (first binding) used-bindings) (rest binding)))
    (loop for (key origins) in resolved
          for name = (second key)
          for law = (gethash (cons :law name) index)
          for specification = (first (gethash key used-bindings))
          do (remhash key used-bindings)
             (unless law (push (list :kind :unknown-law :name name :key key) diagnostics))
             (multiple-value-bind (status definition)
                 (specification-binding target specification registry)
               (let ((digest
                       (when (and definition digests)
                         (or (gethash specification digests)
                             (setf (gethash specification digests)
                                   (multiple-value-list
                                    (definition-digest definition :registry registry)))))))
                 (push (list :key key :from-sets origins :law law :specification specification
                             :binding-status status :definition-digest (first digest)
                             :digest-omissions (third digest))
                       rows))))
    (dolist (binding bindings)
      (when (gethash (first binding) used-bindings)
        (push (list :kind :unmatched-binding :binding binding) diagnostics)))
    (values (nreverse rows) (nreverse diagnostics))))

(defun requirement-report (target registry index revision &key identity-p legacy-order-p)
  (let* ((declaration (gethash (cons :requirement-declaration target) index))
         (roots (getf declaration :law-sets)))
    (multiple-value-bind (sets resolved unknown-sets graph-diagnostics)
        (resolve-law-sets roots index :legacy-order-p legacy-order-p)
      (multiple-value-bind (rows binding-diagnostics)
          (requirement-rows target resolved (getf declaration :bindings) index registry identity-p)
        (let ((observation (registry-observation registry revision)))
          (list :schema-version 1 :record-kind :requirements :target target
                :status (if declaration :required :not-required)
                :declaration declaration :law-sets sets :unknown-law-sets unknown-sets
                :registry-observation observation
                :obligations rows
                :diagnostics (append graph-diagnostics binding-diagnostics
                                     (when (eq observation :changed)
                                       (list (list :kind :registry-changed))))
                :digest-exclusions (digest-exclusions)))))))

(defun catalog-requirement-report (target registry index &key identity-p)
  "Resolve TARGET from the catalog's INDEX with no report-wide snapshot.
Treat nested declaration records as read-only. Request IDENTITY-P for evidence matching."
  (requirement-report target registry index (registry-revision registry) :identity-p identity-p))

(defun requirements-data (target &key (registry *registry*))
  "Return TARGET's version-one requirement graph, resolved obligations and binding diagnostics.
Resolve Registry declarations and definition identities without running a specification."
  (require-law-name target 'requirements-data :target)
  (setf registry (check-registry registry 'requirements-data))
  (let ((revision (registry-revision registry)))
    (snapshot-value
     (requirement-report target registry (law-index registry) revision
                         :identity-p t :legacy-order-p t))))

(defun list-requirement-targets (&key law law-set (registry *registry*))
  "List registered requirement targets, optionally filtered by a reachable LAW or LAW-SET.
Supplying both filters requires both references to be reachable."
  (when law (require-law-name law 'list-requirement-targets :law))
  (when law-set (require-law-name law-set 'list-requirement-targets :law-set))
  (let ((index (law-index (check-registry registry 'list-requirement-targets))) (targets nil))
    (maphash
     (lambda (key record)
       (when (and (eq :requirement-declaration (car key))
                  (or (not (or law law-set))
                      (multiple-value-bind (sets resolved unknown-sets)
                          (resolve-law-sets (getf record :law-sets) index)
                        (and (or (null law) (find law resolved :key (lambda (row)
                                                                     (second (first row)))))
                             (or (null law-set) (member law-set unknown-sets)
                                 (find law-set sets :key (lambda (set) (getf set :name))))))))
         (push (cdr key) targets)))
     index)
    (sorted-symbols targets)))

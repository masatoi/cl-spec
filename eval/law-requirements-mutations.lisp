;;;; eval/law-requirements-mutations.lisp

(defpackage #:cl-spec/eval/law-requirements-mutations
  (:use #:cl)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry #:register-property #:find-property
                #:register-law #:register-law-set #:register-requirements
                #:requirements-data #:assess-requirements #:check-requirements)
  (:import-from #:cl-spec/examples/payment-laws
                #:execute-payment #:operation-properties #:register-example!
                #:payment-conservation #:refund-conservation)
  (:import-from #:cl-spec/examples/payment-requirements
                #:payment-laws #:register-payment-requirements!)
  (:export #:run-law-requirement-mutations))

(in-package #:cl-spec/eval/law-requirements-mutations)

(defun payment-check ()
  (check-requirements 'execute-payment :seeds '(42)))

(defun payment-data ()
  (requirements-data 'execute-payment))

(defun obligation-status (report law-name)
  (let ((row (find law-name (getf report :obligations)
                   :key (lambda (item) (symbol-name (second (getf item :key))))
                   :test #'string=)))
    (getf row :status)))

(defun mutation-row (mutation detector expected observed)
  (list :mutation mutation :detector detector :expected expected :observed observed
        :detected (eq expected observed)))

(defun run-law-requirement-mutations ()
  "Run reproducible payment mutants with seed 42 and return labelled detections."
  (let ((checks nil))
    (flet ((record (mutation detector expected observed)
             (push (mutation-row mutation detector expected observed) checks)))
      (let ((*registry* (make-hash-table-registry))
            (source (make-hash-table-registry)))
        (register-example! source)
        (register-payment-requirements! *registry*)
        (dolist (name (remove 'payment-conservation (operation-properties 'execute-payment)))
          (register-property (find-property name source)))
        (record :missing-property :binding :missing-specification
                (obligation-status (assess-requirements 'execute-payment) "CONSERVATION")))
      (let ((*registry* (make-hash-table-registry)))
        (register-example! *registry*)
        (register-payment-requirements! *registry*)
        (let* ((declaration (getf (payment-data) :declaration))
               (bindings (getf declaration :bindings)))
          (dolist (binding bindings)
            (when (equal '(:property payment-conservation) (second binding))
              (setf (second binding) '(:property refund-conservation))))
          (register-requirements 'execute-payment '(payment-laws) :bindings bindings)
          (record :unrelated-property :binding :target-mismatch
                  (obligation-status (assess-requirements 'execute-payment) "CONSERVATION"))))
      (loop for (mutation law) in '((:double-effect "EFFECT-IDEMPOTENCY")
                                    (:lose-funds "CONSERVATION")
                                    (:mutate-on-rejection "FAILURE-NEUTRALITY"))
            do (let ((*registry* (make-hash-table-registry)))
                 (register-example! *registry* :mutation mutation)
                 (register-payment-requirements! *registry*)
                 (record mutation :property :violation (obligation-status (payment-check) law))))
      (let ((*registry* (make-hash-table-registry)))
        (register-example! *registry*)
        (register-payment-requirements! *registry*)
        (let ((saved (getf (payment-check) :evidence)))
          (register-law-set 'payment-laws '((:law-set removed-ledger-laws)))
          (record :broken-set-link :resolution :unknown-law-set
                  (getf (first (getf (payment-data) :diagnostics)) :kind))
          (register-payment-requirements! *registry*)
          (let* ((plan (payment-data))
                 (sets (getf (getf plan :declaration) :law-sets))
                 (bindings (getf (getf plan :declaration) :bindings))
                 (sequential (find :sequential bindings
                                   :key (lambda (binding)
                                          (getf (cddr (first binding)) :execution-model))))
                 (concurrent (copy-list (first sequential))))
            (setf (getf (cddr concurrent) :execution-model) :concurrent)
            (register-law-set 'additional-scope (list concurrent))
            ;; Simulate deriving bindings with a dictionary keyed only by law name.
            (register-requirements 'execute-payment (cons 'additional-scope sets)
                                   :bindings (remove-duplicates (cons (list concurrent
                                                                            (second sequential))
                                                                      bindings)
                                                                :key (lambda (binding)
                                                                       (second (first binding)))))
            (let* ((report (assess-requirements 'execute-payment :evidence saved))
                   (rows (getf report :obligations))
                   (row (find concurrent rows :key (lambda (item) (getf item :key))
                                             :test #'equal)))
              (record :deduplicate-by-law-name :scope :missing-specification (getf row :status))))
          (register-payment-requirements! *registry*)
          (let* ((row (first (getf (payment-data) :obligations)))
                 (name (getf (getf row :law) :name)))
            (register-law name :revision 2)
            (record :reuse-old-evidence :freshness :stale-evidence
                    (obligation-status (assess-requirements 'execute-payment :evidence saved)
                                       (symbol-name name)))))))
    (nreverse checks)))

;;;; tests/markdown-catalog-test.lisp

(defpackage #:cl-spec/tests/markdown-catalog-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:ok)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry
                #:defspec #:defproperty #:defspec-function #:defgenerator #:register-spec
                #:normalize-spec-form #:spec-data #:check-call #:check-function
                #:function-spec #:register-function-spec
                #:register-law #:register-law-set #:register-requirements
                #:check-requirements #:invalid-argument #:export-specification)
  (:import-from #:cl-spec/src/description/markdown #:catalog-anchor #:catalog-form)
  (:import-from #:cl-spec/src/evidence #:evidence-facts)
  (:import-from #:cl-spec/src/property-runner #:property-result)
  (:import-from #:cl-spec/src/law-requirements #:law-index #:catalog-requirement-report)
  (:import-from #:cl-spec/src/requirement-check #:assess-requirement-report)
  (:import-from #:cl-spec/src/generator
                #:*generator-backend* #:backend-capabilities #:compile-generator)
  (:import-from #:cl-spec/src/registry #:registry-revision)
  (:import-from #:cl-spec/tests/registry-conformance-test #:alist-registry)
  (:import-from #:cl-spec/examples/withdraw-cancellation)
  (:import-from #:cl-spec/src/backends/check-it))

(in-package #:cl-spec/tests/markdown-catalog-test)

(deftest markdown-catalog-is-a-public-core-api
  (multiple-value-bind (symbol visibility) (find-symbol "EXPORT-SPECIFICATION" '#:cl-spec)
    (ok (and (eq visibility :external) (fboundp symbol)))))

(defun catalog-output (&rest options)
  (apply #'export-specification options))

(defun catalog-transfer (value)
  (identity value))

(defun register-catalog-target ()
  (defspec-function catalog-transfer
    (:args (value (member 1)))
    (:returns integer)))

(defun register-catalog-spec (name form)
  (register-spec name (normalize-spec-form form :name name)))

(defclass catalog-counting-backend ()
  ((probes :initform 0 :accessor catalog-probes)
   (compilations :initform 0 :accessor catalog-compilations)))

(defmethod compile-generator ((backend catalog-counting-backend) spec &key context options)
  (declare (ignore spec context options))
  (incf (catalog-compilations backend)))

(defmethod backend-capabilities ((backend catalog-counting-backend) spec &key registry)
  (declare (ignore registry))
  (incf (catalog-probes backend))
  (compile-generator backend spec)
  (list :generation :available :shrinking :none))

(deftest export-reads-declarations-without-probing-the-backend
  (let ((*registry* (make-hash-table-registry)))
    (defspec catalog-number integer)
    (register-catalog-target)
    (defproperty catalog-identity ((value catalog-number))
      (:about catalog-transfer)
      (= (catalog-transfer value) value))
    (let ((*generator-backend* (make-instance 'catalog-counting-backend))
          (revision (registry-revision *registry*)))
      (let ((output (catalog-output)))
        (ok (search "catalog-number" output))
        (ok (search "catalog-transfer" output))
        (ok (search "catalog-identity" output)))
      (ok (= revision (registry-revision *registry*)))
      (ok (zerop (catalog-probes *generator-backend*)))
      (ok (zerop (catalog-compilations *generator-backend*)))
      (spec-data 'catalog-number)
      (ok (= 1 (catalog-probes *generator-backend*)))
      (ok (= 1 (catalog-compilations *generator-backend*))))))

(deftest export-preserves-in-bound-changes-and-explains-oversized-forms
  (let ((*registry* (make-hash-table-registry))
        (prefix (loop for value from 1 to 59 collect value)))
    (register-catalog-spec 'catalog-members (append (list 'member) prefix '(6060)))
    (let ((before (catalog-output)))
      (register-catalog-spec 'catalog-members (append (list 'member) prefix '(6061)))
      (let ((after (catalog-output)))
        (ok (search "6060" before))
        (ok (search "6061" after))
        (ok (not (equal before after)))))
    (let ((value (make-string 1100 :initial-element #\X)))
      (setf (char value 1099) #\Q)
      (register-catalog-spec 'catalog-text (list 'member value))
      (ok (search value (catalog-output))))
    (register-catalog-spec 'catalog-large
                           (list 'member (make-array 200000 :initial-element 7)))
    (let ((output (catalog-output)))
      (ok (search "Form omitted" output))
      (ok (search "array size limit" output)))))

(deftest catalog-names-and-order-are-deterministic
  (flet ((make-catalog (names)
           (let ((*registry* (make-hash-table-registry)))
             (dolist (name names) (register-catalog-spec name 'integer))
             (catalog-output))))
    (let* ((names '(catalog-collision cl-user::catalog-collision |Catalog-Collision|
                    catalog-z-order cl-user::catalog-a-order))
           (before (make-catalog names))
           (after (let ((*print-case* :upcase) (*print-level* 1) (*print-length* 1))
                    (make-catalog (reverse names)))))
      (ok (equal before after))
      (ok (search "common-lisp-user::catalog-collision" before))
      (ok (search "|Catalog-Collision|" before))
      (ok (< (search "::catalog-z-order" before)
             (search "common-lisp-user::catalog-a-order" before))))))

(defun register-test-laws (members bindings)
  (register-catalog-target)
  (register-law 'law-a :revision 1)
  (register-law 'law-b :revision 1)
  (register-law-set 'catalog-laws members)
  (register-requirements 'catalog-transfer '(catalog-laws) :bindings bindings))

(defun saved-catalog-evidence ()
  (getf (check-requirements 'catalog-transfer :seeds '(42) :trials 1) :evidence))

(deftest catalog-counts-law-names-and-preserves-the-target-verdict
  (let ((*registry* (make-hash-table-registry)))
    (register-test-laws '((:law law-a) (:law law-b))
                        '(((:law law-a) (:function-spec catalog-transfer))))
    (let ((plain (catalog-output))
          (output (catalog-output :include-evidence t :evidence (saved-catalog-evidence))))
      (ok (eql 0 (search plain output)))
      (ok (search "Bound obligations:** 1 / 2" plain))
      (ok (search "Satisfied obligations:** 1 / 2" output))
      (ok (search ":missing-specification" output)))
    (register-test-laws '((:law law-a))
                        '(((:law law-a) (:function-spec catalog-transfer))
                          ((:law law-b) (:function-spec catalog-transfer))))
    (let ((output (catalog-output :include-evidence t :evidence (saved-catalog-evidence))))
      (ok (search "Satisfied obligations:** 1 / 1" output))
      (ok (search ":unsatisfied" output))
      (ok (search ":unmatched-binding" output)))))

(deftest catalog-reveals-deleted-result-subjects
  (let ((*registry* (make-hash-table-registry)))
    (register-catalog-target)
    (let* ((result (check-call 'catalog-transfer '(1)))
           (output (catalog-output :registry (make-hash-table-registry)
                                   :package (symbol-package 'catalog-transfer)
                                   :include-evidence t :results (list result))))
      (ok (search "0 / 0" output))
      (ok (search "Historical" output))
      (ok (search "catalog-transfer" output))
      (ok (search ":definition-missing" output))
      (ok (search ":passed" output)))))

(deftest catalog-retains-deleted-obligations-and-unassessed-law-history
  (let ((*registry* (make-hash-table-registry)))
    (register-test-laws '((:law law-a))
                        '(((:law law-a) (:function-spec catalog-transfer))))
    (let* ((evidence (saved-catalog-evidence))
           (empty (make-hash-table-registry))
           (custom (make-instance 'alist-registry))
           (historical (catalog-output :registry empty :include-evidence t :evidence evidence)))
      (let ((*registry* custom))
        (defspec catalog-custom integer))
      (let ((unavailable (catalog-output :registry custom :include-evidence t
                                        :evidence evidence)))
        (ok (search "0 / 0" historical))
        (ok (search ":obligation-removed" historical))
        (ok (search "0 registered" (catalog-output :registry empty)))
        (ok (search "catalog-custom" unavailable))
        (ok (search "partial" unavailable))
        (ok (search "Law enumeration unavailable" unavailable))
        (ok (search "catalog-transfer" unavailable))
        (ok (search ":passed" unavailable))
        (ok (not (search ":obligation-removed" unavailable)))))))

(deftest catalog-matches-distinct-oversized-scopes-without-displaying-them
  (let ((*registry* (make-hash-table-registry))
        (first (make-string 200000 :initial-element #\X))
        (second (make-string 200000 :initial-element #\X)))
    (setf (char second 199999) #\Y)
    (let ((a (list :law 'law-a :domain first))
          (b (list :law 'law-a :domain second)))
      (register-test-laws (list a b) (list (list a '(:function-spec catalog-transfer)))))
    (let* ((plain (catalog-output))
           (saved (saved-catalog-evidence))
           (output (catalog-output :include-evidence t :evidence saved))
           (index (law-index *registry*))
           (stored (getf (gethash (cons :law-set 'catalog-laws) index) :members))
           (report (assess-requirement-report
                    (catalog-requirement-report 'catalog-transfer *registry* index :identity-p t)
                    saved)))
      (ok (eql 0 (search plain output)))
      (ok (search "string length limit" plain))
      (ok (search "Bound obligations:** 1 / 2" plain))
      (ok (search "Satisfied obligations:** 1 / 2" output))
      (ok (search ":satisfied" output))
      (ok (search ":missing-specification" output))
      (ok (every (lambda (row) (member (getf row :key) stored :test #'eq))
                 (getf report :obligations)))
      (ok (not (search (subseq first 0 5000) output))))))

(deftest catalog-validates-before-writing-to-the-stream
  (let ((stream (make-string-output-stream)))
    (ok (eq :refused
            (handler-case (catalog-output :format :html :stream stream)
              (invalid-argument () :refused))))
    (ok (eq :refused
            (handler-case (catalog-output :stream 42)
              (invalid-argument () :refused))))
    (ok (string= "" (get-output-stream-string stream)))
    (ok (null (catalog-output :stream stream)))
    (ok (search "Specification catalog" (get-output-stream-string stream)))))

(deftest catalog-links-recursion-and-keeps-out-of-package-requirements
  (let ((*registry* (make-hash-table-registry)))
    (defspec catalog-recursive-a (or integer (list-of catalog-recursive-b)))
    (defspec catalog-recursive-b (list-of catalog-recursive-a))
    (register-catalog-target)
    (register-law 'catalog-recursive-a :revision 1)
    (register-law-set 'cl-user::catalog-shared-laws '((:law catalog-recursive-a)))
    (register-law-set 'catalog-recursive-a
                      '((:law-set cl-user::catalog-shared-laws) (:law-set catalog-recursive-a)))
    (register-requirements 'catalog-transfer '(catalog-recursive-a))
    (let* ((output (catalog-output :package (symbol-package 'catalog-transfer)))
           (spec (catalog-anchor :spec 'catalog-recursive-a))
           (peer (catalog-anchor :spec 'catalog-recursive-b))
           (law (catalog-anchor :law 'catalog-recursive-a))
           (set (catalog-anchor :law-set 'catalog-recursive-a))
           (external (catalog-anchor :law-set 'cl-user::catalog-shared-laws)))
      (ok (not (equal spec law)))
      (ok (not (equal law set)))
      (dolist (anchor (list spec peer law set))
        (ok (search (format nil "<a name=~S>" anchor) output))
        (ok (search (format nil "(#~A)" anchor) output)))
      (ok (search "common-lisp-user::catalog-shared-laws" output))
      (ok (not (search external output)))
      (ok (search ":cycle" output))
      (ok (search "partially resolved" output)))))

(defclass catalog-opaque-value () ())

(defmethod print-object ((object catalog-opaque-value) stream)
  (declare (ignore object stream))
  (error "The catalog should never call this printer."))

(deftest catalog-escapes-prose-and-bounds-circular-and-opaque-forms
  (let ((*registry* (make-hash-table-registry))
        (cycle (list 42)))
    (setf (cdr cycle) cycle)
    (register-catalog-spec 'catalog-cycle (list 'member cycle))
    (register-catalog-spec 'catalog-opaque (list 'member (make-instance 'catalog-opaque-value)))
    (defspec-function catalog-transfer
      "Literal [label](https://example.com) <script> and `code`."
      (:args (value integer))
      (:returns integer))
    (let ((output (catalog-output)))
      (ok (search "#1=" output))
      (ok (search "unsupported value" output))
      (ok (search "label" output))
      (ok (not (search "<script>" output)))
      (ok (not (search "[label](https:" output))))))

(defun catalog-no-arguments ()
  7)

(deftest catalog-reports-an-empty-argument-counterexample-and-stale-declaration
  (let ((*registry* (make-hash-table-registry)))
    (defspec-function catalog-no-arguments (:args) (:returns (member 8)))
    (let ((result (check-function 'catalog-no-arguments :trials 1 :seed 42)))
      (defspec-function catalog-no-arguments (:args) (:returns integer))
      (let ((output (catalog-output :include-evidence t :results (list result))))
        (ok (search "Counterexample:** Recorded" output))
        (ok (search ":failed" output))
        (ok (search ":declaration-changed" output))))))

(deftest catalog-counts-known-targets-and-excludes-explicit-exemptions
  (let ((*registry* (make-hash-table-registry)))
    (defproperty catalog-related ((value integer))
      (:about catalog-undeclared-target)
      (integerp value))
    (register-law 'law-c :revision 1)
    (register-law 'law-d :revision 1)
    (register-test-laws '((:law law-a) (:law law-b) (:law law-c) (:law law-d))
                        '(((:law law-a) (:function-spec catalog-transfer))
                          ((:law law-b) (:function-spec catalog-transfer))
                          ((:law law-d) (:not-applicable "No effect in this operation."))))
    (let* ((evidence (remove 'law-b (saved-catalog-evidence)
                             :key (lambda (record) (second (getf record :key)))))
           (output (catalog-output :include-evidence t :evidence evidence)))
      (ok (search "Known targets with a contract:** 1 / 2" output))
      (ok (search "Bound obligations:** 2 / 3" output))
      (ok (search "Satisfied obligations:** 1 / 3" output))
      (ok (search ":not-applicable" output))
      (ok (search ":unverified" output))
      (ok (search ":not-registered" output)))))

(deftest catalog-keeps-retained-failure-separate-from-the-run-error
  (let ((*registry* (make-hash-table-registry)))
    (defgenerator catalog-recipes ()
      (:shrink (value) (declare (ignore value)) '(5 1))
      10)
    (defspec catalog-recipe integer (:generator catalog-recipes))
    (defspec-function catalog-transfer
      (:args (value integer))
      (:fixture (:isolation :fresh) (:version 1) (:recipe (recipe catalog-recipe))
       (:setup (context) (declare (ignore context)) (list recipe))
       (:cleanup (context) (declare (ignore context))
         (when (= recipe 5) (error "cleanup failed"))))
      (:returns integer)
      (:post (oddp result)))
    (let* ((result (check-function 'catalog-transfer :trials 1 :seed 3))
           (text (catalog-output :include-evidence t :results (list result))))
      (ok (search "Retained counterexample" text))
      (ok (search ":postcondition" text))
      (ok (search "Run error" text))
      (ok (search ":fixture-cleanup-error" text)))))

(deftest catalog-refuses-malformed-saved-obligation-keys
  (let ((*registry* (make-instance 'alist-registry))
        (stream (make-string-output-stream))
        (bad (list :schema-version 1 :record-kind :requirement-evidence
                   :target 'catalog-transfer :key (cons :law 'invalid-key)
                   :identity '(:law law-a) :execution-status :passed)))
    (ok (eq :refused
            (handler-case (catalog-output :include-evidence t :evidence (list bad) :stream stream)
              (invalid-argument () :refused))))
    (ok (string= "" (get-output-stream-string stream)))))

(deftest catalog-marks-absent-evidence-and-prints-forms-in-their-home-package
  (let ((*registry* (make-hash-table-registry)))
    (ok (search "Unverified: no saved evidence in scope"
                (catalog-output :include-evidence t)))
    (defspec catalog-package-printing (member catalog-local-symbol))
    (ok (search "(member catalog-local-symbol)" (catalog-output)))))

(deftest catalog-includes-the-declaration-of-state-machine-properties
  (let ((*registry* (make-hash-table-registry)))
    (cl-spec/examples/withdraw-cancellation:register-example! *registry*)
    (let ((output (catalog-output)))
      (ok (search "withdrawal-history" output))
      (ok (search ":model-step" output))
      (ok (search "step-model" output)))))

(deftest catalog-counts-a-diamond-once-and-applies-current-evidence-policy
  (let ((*registry* (make-hash-table-registry))
        (bindings '(((:law law-a) (:function-spec catalog-transfer)))))
    (register-test-laws '((:law-set catalog-left) (:law-set catalog-right)) bindings)
    (register-law-set 'catalog-left '((:law law-a)))
    (register-law-set 'catalog-right '((:law law-a)))
    (let* ((saved (saved-catalog-evidence))
           (passing (catalog-output :include-evidence t :evidence saved)))
      (ok (search "Bound obligations:** 1 / 1" passing))
      (ok (search "Satisfied obligations:** 1 / 1" passing))
      (register-requirements
       'catalog-transfer '(catalog-laws) :bindings bindings
       :policy '(:policy-version 1 :requirements ((:kind :min-checked-trials :count 2))))
      (let ((insufficient (catalog-output :include-evidence t :evidence saved)))
        (ok (search ":insufficient-evidence" insufficient))
        (ok (search "Satisfied obligations:** 0 / 1" insufficient)))
      (register-law 'law-a :revision 2)
      (let ((stale (catalog-output :include-evidence t :evidence saved)))
        (ok (search ":stale-evidence" stale))
        (ok (search "Satisfied obligations:** 0 / 1" stale))))))

(deftest catalog-failure-details-omit-raw-argument-values
  (let ((*registry* (make-hash-table-registry)))
    (defspec-function catalog-transfer (:args (value string)) (:returns integer))
    (let* ((result (check-call 'catalog-transfer '("private-catalog-value")))
           (output (catalog-output :include-evidence t :results (list result))))
      (ok (search "Direct check" output))
      (ok (search ":return-spec" output))
      (ok (not (search "private-catalog-value" output))))))

(deftest catalog-makes-controls-in-lisp-forms-visible
  (let ((*registry* (make-hash-table-registry)))
    (flet ((catalog-for (value)
             (register-catalog-spec 'catalog-control (list 'member value))
             (catalog-output)))
      (let ((tab (catalog-for (format nil "ABC~CXYZ" #\Tab)))
            (space (catalog-for "ABC XYZ"))
            (nul (catalog-for (format nil "ABC~CXYZ" (code-char 0))))
            (literal (catalog-for "ABC\\u{0009}XYZ")))
        (ok (search "ABC\\u{0009}XYZ" tab))
        (ok (search "control characters escaped" tab :test #'char-equal))
        (ok (search "ABC\\u{0000}XYZ" nul))
        (ok (not (find (code-char 0) nul)))
        (ok (= 4 (length (remove-duplicates (list tab space nul literal) :test #'equal))))))))

(deftest catalog-preserves-empty-array-dimensions
  (let ((*registry* (make-hash-table-registry)))
    (flet ((catalog-for (dimensions)
             (register-catalog-spec 'catalog-empty-array
                                    (list 'member (make-array dimensions)))
             (catalog-output)))
      (let ((before (catalog-for '(0 2)))
            (after (catalog-for '(0 3))))
        (ok (search ":dimensions (0 2)" before))
        (ok (search ":dimensions (0 3)" after))
        (ok (not (equal before after)))))))

(deftest catalog-preserves-typed-and-fill-pointer-arrays
  (let ((*registry* (make-hash-table-registry)))
    (flet ((catalog-for (array)
             (register-catalog-spec 'catalog-array (list 'member array))
             (catalog-output)))
      (let ((ordinary (catalog-for (vector 17 19)))
            (typed (catalog-for (make-array 2 :element-type '(unsigned-byte 8)
                                             :initial-contents '(17 19))))
            (first (catalog-for (make-array 3 :fill-pointer 1 :initial-contents '(17 0 0))))
            (second (catalog-for (make-array 3 :fill-pointer 1 :initial-contents '(17 0 1))))
            (full (catalog-for (make-array 2 :fill-pointer 2 :initial-contents '(17 19)))))
        (ok (search "#(17 19)" ordinary))
        (ok (search ":element-type (unsigned-byte 8)" typed))
        (ok (search ":fill-pointer 1" first))
        (ok (search ":elements (17 0 1)" second))
        (ok (search ":fill-pointer 2" full))
        (ok (= 5 (length (remove-duplicates (list ordinary typed first second full)
                                            :test #'equal)))))
      (let ((cycle (make-array 1 :fill-pointer 0)))
        (setf (row-major-aref cycle 0) cycle)
        (let ((output (catalog-for cycle)))
          (ok (search "#1=" output))
          (ok (search "#1#" output)))))))

(deftest catalog-preserves-string-array-metadata-and-full-storage
  (let ((*registry* (make-hash-table-registry)))
    (flet ((catalog-for (value)
             (register-catalog-spec 'catalog-string-array (list 'member value))
             (catalog-output)))
      (let ((plain (catalog-for "a"))
            (first (catalog-for (make-array 2 :element-type 'character :fill-pointer 1
                                              :initial-contents '(#\a #\x))))
            (second (catalog-for (make-array 2 :element-type 'character :fill-pointer 1
                                               :initial-contents '(#\a #\y))))
            (character-string (make-array 1 :element-type 'character :initial-contents '(#\a)))
            (base-string (make-array 1 :element-type 'base-char :initial-contents '(#\a))))
        (ok (search "(member \"a\")" plain))
        (ok (search ":fill-pointer 1" first))
        (ok (search ":elements \"ay\"" second))
        (ok (= 3 (length (remove-duplicates (list plain first second) :test #'equal))))
        (when (not (equal (array-element-type character-string)
                          (array-element-type base-string)))
          (ok (not (equal (catalog-for character-string) (catalog-for base-string)))))))))

(deftest catalog-bounds-explicit-array-metadata-before-copying
  (let* ((axes (min 39 (- array-rank-limit 2)))
         (extent (min 1000000000 (1- array-dimension-limit)))
         (shape (cons 0 (make-list axes :initial-element extent)))
         (form (cons 'member (loop repeat 700 collect (make-array shape)))))
    (ok (equal (catalog-form form) '(:absent "Form omitted due to the output size limit")))
    (let ((*registry* (make-hash-table-registry)))
      (register-catalog-spec 'catalog-array-budget form)
      (ok (search "Form omitted due to the output size limit" (catalog-output))))))

(deftest catalog-makes-controls-in-documentation-visible
  (let ((*registry* (make-hash-table-registry)))
    (flet ((catalog-for (documentation)
             (register-function-spec
              (make-instance 'function-spec :name 'catalog-transfer
                                            :documentation documentation))
             (catalog-output)))
      (let ((tab (catalog-for (format nil "ABC~CXYZ" #\Tab)))
            (space (catalog-for "ABC XYZ"))
            (leading (catalog-for " ABC XYZ"))
            (nul (catalog-for (format nil "ABC~CXYZ" (code-char 0))))
            (literal (catalog-for "ABC\\u{0009}XYZ")))
        (ok (search "ABC\\\\u\\{0009\\}XYZ" tab))
        (ok (search "ABC\\\\u\\{0000\\}XYZ" nul))
        (ok (search "control characters escaped" tab))
        (ok (search "\\\\u\\{0020\\}ABC XYZ" leading))
        (ok (not (find (code-char 0) nul)))
        (ok (= 5 (length (remove-duplicates (list tab space leading nul literal)
                                            :test #'equal))))))))

(deftest catalog-bounds-long-names-while-linking-distinct-definitions
  (let* ((*registry* (make-hash-table-registry))
         (package (symbol-package 'catalog-transfer))
         (prefix (concatenate 'string "MARKDOWN-CATALOG-"
                              (make-string 50000 :initial-element #\X)))
         (first (intern (concatenate 'string prefix "A") package))
         (second (intern (concatenate 'string prefix "B") package)))
    (unwind-protect
         (progn
           (register-catalog-spec first 'integer)
           (register-catalog-spec second 'string)
           (register-catalog-spec 'catalog-long-names (list 'or first second))
           (let ((output (catalog-output))
                 (first-anchor (catalog-anchor :spec first))
                 (second-anchor (catalog-anchor :spec second)))
             (ok (< (length output) 10000))
             (ok (search "Identifier omitted" output))
             (ok (not (equal first-anchor second-anchor)))
             (dolist (anchor (list first-anchor second-anchor))
               (ok (< (length anchor) 256))
               (when (< (length anchor) 256)
                 (ok (search (format nil "<a name=~S>" anchor) output))
                 (ok (search (format nil "(#~A)" anchor) output))))))
      (unintern first package)
      (unintern second package))))

(deftest catalog-shows-not-required-verdicts-in-the-evidence-section
  (let ((*registry* (make-hash-table-registry)))
    (register-catalog-target)
    (let* ((result (check-call 'catalog-transfer '(1)))
           (output (catalog-output :include-evidence t :results (list result)))
           (evidence-start (search "## Evidence" output)))
      (ok evidence-start)
      (ok (search "Verdict:** `:not-required`" output :start2 evidence-start)))))

(defclass catalog-counted-result (property-result)
  ((reads :initform 0 :accessor catalog-fact-reads)))

(defmethod evidence-facts :before ((result catalog-counted-result))
  (incf (catalog-fact-reads result)))

(deftest catalog-projects-each-saved-result-once
  (let ((*registry* (make-hash-table-registry))
        (result (make-instance 'catalog-counted-result
                               :property 'catalog-former-property :status :passed :trials 1)))
    (ok (search "catalog-former-property"
                (catalog-output :include-evidence t :results (list result))))
    (ok (= 1 (catalog-fact-reads result)))))

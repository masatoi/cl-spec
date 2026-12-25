;;;; tests/explain-test.lisp

(defpackage #:cl-spec/tests/explain-test
  (:use #:cl)
  (:import-from #:rove
                #:deftest #:testing #:ok #:signals)
  (:import-from #:cl-spec/src/normalize
                #:normalize-spec-form)
  (:import-from #:cl-spec/src/validator
                #:validp)
  (:import-from #:cl-spec/src/explain
                #:compile-explainer
                #:explain-data
                #:explain)
  (:import-from #:cl-spec/src/conditions
                #:unknown-spec
                #:invalid-spec-form)
  (:import-from #:cl-spec/src/registry
                #:make-hash-table-registry
                #:registry-register-spec))

(in-package #:cl-spec/tests/explain-test)

(defun errors-for (form value)
  "Compile FORM and return the structured errors it reports for VALUE."
  (funcall (compile-explainer (normalize-spec-form form)) value nil))

(deftest valid-values-produce-no-errors
  (testing "a satisfied leaf reports nothing"
    (ok (null (errors-for 'integer 10)))
    (ok (null (errors-for '(satisfies plusp) 10)))
    (ok (null (errors-for '(member :a :b) :a)))
    (ok (null (errors-for '(range 1 100) 50)))
    (ok (null (errors-for '(range 1 *) 10000)))))

(deftest type-failures
  (testing "a failed type check names the expected type"
    (let ((datum (first (errors-for 'integer "foo"))))
      (ok (eq :type-failed (getf datum :kind)))
      (ok (equal '(:type integer) (getf datum :expected)))
      (ok (equal "foo" (getf datum :actual)))
      (ok (null (getf datum :path))))))

(deftest predicate-failures
  (testing "a predicate returning NIL is reported as :PREDICATE-FAILED"
    (let ((datum (first (errors-for '(satisfies plusp) -1))))
      (ok (eq :predicate-failed (getf datum :kind)))
      (ok (eq 'plusp (getf datum :predicate)))
      (ok (equal '(:satisfies plusp) (getf datum :expected)))))
  (testing "a predicate signalling on a wrong-typed value is :PREDICATE-ERRORED, not propagated"
    (let ((datum (first (errors-for '(satisfies plusp) "foo"))))
      (ok (eq :predicate-errored (getf datum :kind)))
      (ok (getf datum :condition-type))
      (ok (stringp (getf datum :condition-report)))))
  (testing "an undefined predicate propagates instead of being reported as a bad value"
    ;; A typo'd predicate name is a bug in the spec, not a fact about the
    ;; value: rendering it as :PREDICATE-ERRORED would send the reader after
    ;; the wrong thing.
    (ok (handler-case (progn (errors-for '(satisfies plusspp) 1) nil)
          (undefined-function () t))))
  (testing "a predicate called with the wrong number of arguments also propagates"
    (ok (handler-case (progn (errors-for '(satisfies cons) 1) nil)
          (program-error () t)))))

(deftest member-and-range-failures
  (testing "MEMBER reports the admissible values"
    (let ((datum (first (errors-for '(member :a :b) :c))))
      (ok (eq :not-member (getf datum :kind)))
      (ok (equal '(:member :a :b) (getf datum :expected)))))
  (testing "RANGE says which bound was violated"
    (ok (eq :minimum (getf (first (errors-for '(range 1 100) 0)) :violated-bound)))
    (ok (eq :maximum (getf (first (errors-for '(range 1 100) 101)) :violated-bound))))
  (testing "RANGE rejects a value of the wrong type before comparing"
    (ok (eq :type-failed (getf (first (errors-for '(range 1 100) "x")) :kind)))))

(deftest range-type-errors-name-the-effective-base-type
  (loop for (form value base-type path)
          in '(((range integer 0 10) 1/2 integer nil)
               ((range real 0 10) :bad real nil)
               ((list-of (range 0 10)) (1 :bad) real (1)))
        for report = (explain-data (normalize-spec-form form) value)
        for datum = (first (getf report :errors))
        do (ok (eq :type-failed (getf datum :kind)))
           (ok (eq base-type (getf datum :expected-base-type)))
           (ok (equal '(:range :min 0 :max 10) (getf datum :expected)))
           (ok (equal path (getf datum :path))))
  (ok (null (errors-for '(range real 0 10) 1/2)))
  (let ((datum (first (errors-for '(range integer 0 10) 11))))
    (ok (eq :out-of-range (getf datum :kind)))
    (ok (eq :maximum (getf datum :violated-bound)))))

(defun quiet-nan ()
  "Return a double-float quiet NaN without letting the compiler fold it away."
  #+sbcl
  (sb-int:with-float-traps-masked (:invalid)
    (let ((infinity (symbol-value 'sb-ext:double-float-positive-infinity)))
      (- infinity infinity)))
  #-sbcl nil)

#+sbcl
(deftest range-refuses-not-a-number
  ;; With float traps masked, both range comparisons with NaN return false.
  (let ((nan (quiet-nan)))
    (testing "with the default traps NaN is refused and nothing escapes"
      (let ((datum (first (errors-for '(range real 0 10) nan))))
        (ok (eq :out-of-range (getf datum :kind)))
        (ok (eq :not-a-number (getf datum :violated-bound)))))
    (testing "with :invalid masked NaN is still refused"
      (ok (sb-int:with-float-traps-masked (:invalid)
            (errors-for '(range real 0 10) nan))))
    (testing "a one-sided range refuses NaN too"
      (ok (errors-for '(range real 0 *) nan))
      (ok (errors-for '(range real * 0) nan)))
    (testing "a NaN endpoint is refused when the range is normalized"
      (ok (signals (normalize-spec-form (list 'range 'real 0 nan)) 'invalid-spec-form)))))

(deftest instance-of-failures
  (testing "an unrelated value is not an instance"
    (let ((datum (first (errors-for '(instance-of standard-object) 10))))
      (ok (eq :not-an-instance (getf datum :kind))))))

(deftest explain-data-shape
  (let ((registry (make-hash-table-registry)))
    (registry-register-spec registry 'positive
                            (normalize-spec-form '(satisfies plusp) :name 'positive))
    (testing "a failing value produces the section 22 shape"
      (let ((data (explain-data 'positive -100 :registry registry)))
        (ok (null (getf data :valid)))
        (ok (eq 'positive (getf data :spec)))
        (ok (eql -100 (getf data :value)))
        (ok (null (getf data :path)))
        (ok (= 1 (length (getf data :errors))))))
    (testing "a passing value reports :VALID T and no errors"
      (let ((data (explain-data 'positive 1 :registry registry)))
        (ok (eq t (getf data :valid)))
        (ok (null (getf data :errors)))))
    (testing "an unregistered name signals UNKNOWN-SPEC"
      (ok (signals (explain-data 'absent 1 :registry registry) 'unknown-spec)))
    (testing "an anonymous spec object reports its source form as :SPEC, not NIL"
      (let ((data (explain-data (normalize-spec-form '(range 1 10)) 99)))
        (ok (equal '(range 1 10) (getf data :spec)))))))

(deftest and-short-circuits-and-reports-the-checklist
  (testing "a conjunction that holds reports nothing"
    (ok (null (errors-for '(and integer (satisfies plusp)) 10))))
  (testing "the first failing conjunct stops the walk"
    (let* ((datum (first (errors-for '(and integer (satisfies plusp)) "foo")))
           (conjuncts (getf datum :conjuncts)))
      (ok (eq :conjunct-failed (getf datum :kind)))
      (ok (equal '(:failed :unchecked) (mapcar (lambda (c) (getf c :status)) conjuncts)))
      (ok (equal '(:type integer) (getf (first conjuncts) :expected)))))
  (testing "conjuncts before the failure are marked satisfied"
    (let ((conjuncts (getf (first (errors-for '(and integer (satisfies plusp)) -1)) :conjuncts)))
      (ok (equal '(:satisfied :failed) (mapcar (lambda (c) (getf c :status)) conjuncts)))))
  (testing "the failing child's own errors are carried under :ERRORS"
    (let ((datum (first (errors-for '(and integer (satisfies plusp)) -1))))
      (ok (eq :predicate-failed (getf (first (getf datum :errors)) :kind)))))
  (testing "the empty conjunction admits everything"
    (ok (null (errors-for '(and) :anything)))))

(deftest or-collects-every-branch
  (testing "one matching branch is enough"
    (ok (null (errors-for '(or integer string) "x"))))
  (testing "when all branches fail their errors are kept"
    (let ((datum (first (errors-for '(or integer string) :keyword))))
      (ok (eq :no-branch-matched (getf datum :kind)))
      (ok (= 2 (length (getf datum :branches))))
      (ok (every (lambda (branch) (getf branch :errors)) (getf datum :branches)))))
  (testing "the empty disjunction admits nothing"
    (ok (errors-for '(or) :anything))))

(deftest not-and-nullable
  (testing "NOT fails exactly when its child holds"
    (ok (null (errors-for '(not integer) "x")))
    (ok (eq :negation-failed (getf (first (errors-for '(not integer) 1)) :kind))))
  (testing "NULLABLE admits NIL and delegates otherwise"
    (ok (null (errors-for '(nullable integer) nil)))
    (ok (null (errors-for '(nullable integer) 1)))
    (ok (errors-for '(nullable integer) "x"))))

(deftest negation-requires-an-ordinary-mismatch
  (let* ((form '(not (satisfies plusp)))
         (spec (normalize-spec-form form)))
    (ok (validp spec -1))
    (ok (not (validp spec 1)))
    (ok (not (validp spec "no number")))
    (dolist (nested (list form `(not ,form) `(not (not ,form))))
      (let ((datum (first (errors-for nested "no number"))))
        (ok (eq :predicate-errored (getf datum :kind)))
        (ok (eq 'plusp (getf datum :predicate))))))
  (testing "a failed disjunction keeps the predicate diagnostic under NOT"
    (let* ((form '(not (or integer (and string (satisfies plusp)))))
           (datum (first (errors-for form "oops")))
           (branch (second (getf datum :branches)))
           (conjunct (first (getf branch :errors))))
      (ok (eq :no-branch-matched (getf datum :kind)))
      (ok (eq :predicate-errored (getf (first (getf conjunct :errors)) :kind)))))
  (testing "an independently matching alternative still suffices"
    (ok (null (errors-for '(or (not (satisfies plusp)) string) "ok")))
    (ok (null (errors-for '(not (and integer (satisfies plusp))) "skipped")))))

(deftest negation-distinguishes-independent-mismatches-from-predicate-errors
  (flet ((check (form value expected)
           (let ((spec (normalize-spec-form `(not ,form))))
             (ok (eq expected (validp spec value)))
             (ok (eq expected (getf (explain-data spec value) :valid))))))
    (testing "one ordinary mismatch suffices for a collection or record"
      (check '(list-of (satisfies plusp)) '(-1 "x") t)
      (check '(list-of (satisfies plusp)) '("x" -1) t)
      (check '(list-of (satisfies plusp)) '(1 "x") nil)
      (check '(list-of (satisfies plusp) :min-length 2) '("x") t)
      (check '(vector-of (satisfies plusp)) #("x" -1) t)
      (check '(tuple (satisfies plusp) integer) '("x" nil) t)
      (check '(plist (:required (:id integer) (:amount (satisfies plusp)))) '(:amount "x") t)
      (check '(alist-of keyword (satisfies plusp)) '((:a . -1) (:b . "x")) t)
      (let ((table (make-hash-table)))
        (setf (gethash :a table) -1 (gethash :b table) "x")
        (check '(hash-table-of keyword (satisfies plusp)) table t)))
    (testing "negating a disjunction requires an independent mismatch in every branch"
      (check '(or integer (and list (list-of (satisfies plusp)))) '("x" -1) t)
      (check '(or integer (and list (list-of (satisfies plusp)))) '("x" 1) nil)
      (check '(or) '() t))))

(deftest collections-report-the-failing-position
  (testing "LIST-OF rejects a non list"
    (ok (eq :not-a-list (getf (first (errors-for '(list-of integer) 5)) :kind))))
  (testing "LIST-OF reports the index of every bad element"
    (let ((errors (errors-for '(list-of integer) '(1 "x" 3 "y"))))
      (ok (= 2 (length errors)))
      (ok (equal '((1) (3)) (mapcar (lambda (e) (getf e :path)) errors)))))
  (testing "VECTOR-OF rejects a non vector and reports indices"
    (ok (eq :not-a-vector (getf (first (errors-for '(vector-of integer) '(1 2))) :kind)))
    (ok (equal '((1)) (mapcar (lambda (e) (getf e :path))
                              (errors-for '(vector-of integer) #(1 "x"))))))
  (testing "TUPLE checks the length before the positions"
    (ok (eq :wrong-length (getf (first (errors-for '(tuple integer string) '(1))) :kind)))
    (ok (null (errors-for '(tuple integer string) '(1 "x"))))
    (ok (equal '((0)) (mapcar (lambda (e) (getf e :path))
                              (errors-for '(tuple integer string) '("a" "x"))))))
  (testing "nested collections accumulate the path root first"
    (ok (equal '((1 0))
               (mapcar (lambda (e) (getf e :path))
                       (errors-for '(list-of (list-of integer)) '((1) ("x"))))))))

(deftest references-resolve-at-call-time
  (let ((registry (make-hash-table-registry)))
    (registry-register-spec registry 'target (normalize-spec-form 'integer :name 'target))
    (let ((explainer (compile-explainer (normalize-spec-form 'target)
                                        :context (list :registry registry))))
      (testing "the reference resolves through the registry"
        (ok (null (funcall explainer 1 nil)))
        (ok (funcall explainer "x" nil)))
      (testing "redefining the target changes what an existing explainer accepts"
        (registry-register-spec registry 'target (normalize-spec-form 'string :name 'target))
        (ok (funcall explainer 1 nil))
        (ok (null (funcall explainer "x" nil))))
      (testing "an unregistered target signals UNKNOWN-SPEC when checked"
        (let ((other (compile-explainer (normalize-spec-form 'absent)
                                        :context (list :registry registry))))
          (ok (signals (funcall other 1 nil) 'unknown-spec)))))))

(deftest recursive-specs-can-be-checked
  (let ((registry (make-hash-table-registry)))
    (registry-register-spec registry 'int-tree
                            (normalize-spec-form '(or integer (tuple int-tree int-tree))
                                                 :name 'int-tree))
    (testing "a self referential spec terminates on well founded values"
      (let ((explainer (compile-explainer (normalize-spec-form 'int-tree)
                                          :context (list :registry registry))))
        (ok (null (funcall explainer 1 nil)))
        (ok (null (funcall explainer '(1 (2 3)) nil)))
        (ok (funcall explainer '(1 "x") nil))))))

(deftest explain-renders-the-checklist
  (let ((registry (make-hash-table-registry)))
    (registry-register-spec registry 'positive-money
                            (normalize-spec-form '(and integer (satisfies plusp))
                                                 :name 'positive-money))
    (testing "a failing conjunction prints exactly one line per conjunct, no duplicate"
      ;; Comparing the full rendering detects duplicate checklist entries.
      (let ((text (with-output-to-string (stream)
                    (explain 'positive-money -100 :stream stream :registry registry))))
        (ok (string= (format nil "-100 does not satisfy POSITIVE-MONEY~%  ✓ INTEGER~%  ✗ PLUSP~%")
                     text))))
    (testing "an unchecked conjunct is marked as such rather than as passing, no duplicate"
      (let ((text (with-output-to-string (stream)
                    (explain 'positive-money "foo" :stream stream :registry registry))))
        (ok (string= (format nil "~S does not satisfy POSITIVE-MONEY~%  ✗ INTEGER~%  · PLUSP~%"
                            "foo")
                     text))))
    (testing "a passing value says so and returns NIL"
      (let ((text (with-output-to-string (stream)
                    (ok (null (explain 'positive-money 1 :stream stream :registry registry))))))
        (ok (string= (format nil "1 satisfies POSITIVE-MONEY~%") text))))))

(defmacro finishes-within-seconds (seconds &body body)
  "Return true when BODY returns within SECONDS, NIL when it is still running then."
  #+sbcl
  `(handler-case (sb-ext:with-timeout ,seconds ,@body t)
     (sb-ext:timeout () nil))
  #-sbcl
  (declare (ignore seconds))
  #-sbcl
  `(progn ,@body t))

(defun circular-list-of-integers ()
  "Return a two-element list whose last cons points back at its first."
  (let ((cells (list 1 2)))
    (setf (cdr (last cells)) cells)
    cells))

(defun rendered-explanation (form value)
  "Return the EXPLAIN output for VALUE against FORM."
  (with-output-to-string (stream)
    (explain (normalize-spec-form form) value :stream stream)))

(deftest explain-renders-sequence-violations
  (testing "dotted and circular lists report why their structure is invalid"
    (ok (search "not a proper list" (rendered-explanation '(list-of integer) '(1 . 2))))
    (ok (search "not a proper list"
                (rendered-explanation '(list-of integer) (circular-list-of-integers)))))
  (testing "length errors report the actual length and the violated bound"
    (ok (search "too few elements (got 0, minimum 2)"
                (rendered-explanation '(list-of integer :min-length 2) nil)))
    (ok (search "too many elements (got 3, maximum 2)"
                (rendered-explanation '(vector-of integer :max-length 2) #(1 2 3)))))
  (testing "duplicates report the original index and the repeated element's path"
    (ok (search "duplicate element (first seen at index 0) at (1)"
                (rendered-explanation '(list-of integer :unique t) '(3 3)))))
  (testing "a tuple length mismatch reports the actual length and arity"
    (ok (search "wrong tuple length (got 1, expected 2)"
                (rendered-explanation '(tuple integer string) '(1))))))

(deftest explain-renders-map-count-violations
  (ok (search "too few entries (got 0, minimum 2)"
              (rendered-explanation '(hash-table-of keyword integer :min-count 2)
                                    (make-hash-table))))
  (ok (search "too many entries (got 2, maximum 1)"
              (rendered-explanation '(alist-of keyword integer :max-count 1)
                                    '((:one . 1) (:two . 2))))))

(deftest explain-abbreviates-wide-collection-bounds
  (let ((minimum (ash 1 5000))
        (*print-length* 2))
    (dolist (form `((list-of integer :min-length ,minimum)
                    (alist-of keyword integer :min-count ,minimum)))
      (let ((text (rendered-explanation form nil)))
        (ok (search "minimum #<INTEGER of 5001 bits>" text))
        (ok (< (length text) 300))))))

(deftest explain-keeps-collection-reasons-in-conjunctions
  (let ((text (rendered-explanation '(and list (list-of integer :min-length 2)) nil)))
    (ok (search "too few elements (got 0, minimum 2)" text))))

(deftest explain-keeps-collection-reasons-in-or-branches
  (testing "the collection detail is indented under the branch that reported it"
    (let ((text (rendered-explanation '(or (list-of integer :min-length 2) string) '(1))))
      (ok (search (format nil "  no branch matched~%~
                              ~4T✗ (:LIST-OF (:TYPE INTEGER) :MIN-LENGTH 2)~%~
                              ~6T✗ too few elements (got 1, minimum 2)~%~
                              ~4T✗ STRING~%")
                  text))))
  (testing "ordinary type failures still show one line per branch"
    (let ((text (rendered-explanation '(or integer string) #\a)))
      (ok (search (format nil "  no branch matched~%    ✗ INTEGER~%    ✗ STRING~%")
                  text)))))

(deftest explain-keeps-collection-reasons-in-or-conjunctions
  (let ((text (rendered-explanation '(or (and list (list-of integer :min-length 2)) string)
                                    '(1))))
    (ok (search (format nil "~4T✗ (:AND (:TYPE LIST) (:LIST-OF (:TYPE INTEGER) :MIN-LENGTH 2))~%~
                            ~6T✗ too few elements (got 1, minimum 2) for ~
                            (:LIST-OF (:TYPE INTEGER) :MIN-LENGTH 2)~%~
                            ~4T✗ STRING~%")
                text))))

(deftest explain-keeps-collection-reasons-in-nested-or-branches
  (testing "the collection detail belongs to the outer branch containing it"
    (let ((text (rendered-explanation '(or (or string (list-of integer :min-length 2)) symbol)
                                      '(1))))
      (ok (search (format nil "~4T✗ (:OR (:TYPE STRING) (:LIST-OF (:TYPE INTEGER) :MIN-LENGTH 2))~%~
                              ~6T✗ too few elements (got 1, minimum 2) for ~
                              (:LIST-OF (:TYPE INTEGER) :MIN-LENGTH 2)~%~
                              ~4T✗ SYMBOL~%")
                  text))))
  (testing "nested type-only failures keep the same summary"
    (let ((text (rendered-explanation '(or (or integer string) symbol) '(1))))
      (ok (search (format nil "  no branch matched~%~
                              ~4T✗ (:OR (:TYPE INTEGER) (:TYPE STRING))~%~
                              ~4T✗ SYMBOL~%")
                  text)))))

(defun deeply-nested-list (depth)
  "Return a list nested DEPTH levels deep around the integer 0."
  (let ((value 0))
    (dotimes (i depth value)
      (setf value (list value)))))

(deftest rendering-a-violation-terminates-whatever-the-printer-settings
  (let ((spec (normalize-spec-form '(list-of integer)))
        (*print-circle* nil)
        (*print-length* nil)
        (*print-level* nil))
    (testing "EXPLAIN prints a circular value in finite time"
      (ok (finishes-within-seconds 5
            (explain spec (circular-list-of-integers) :stream (make-broadcast-stream)))))
    (testing "EXPLAIN prints a deeply nested value without exhausting the stack"
      (ok (finishes-within-seconds 5
            (explain spec (list (deeply-nested-list 3000))
                     :stream (make-broadcast-stream)))))
    (testing "a SPEC-VIOLATION reports a circular value in finite time"
      (let ((violation (handler-case
                           (progn (cl-spec/src/validator:validate
                                   spec (circular-list-of-integers))
                                  nil)
                         (cl-spec/src/conditions:spec-violation (condition) condition))))
        (ok violation)
        (ok (finishes-within-seconds 5
              (format (make-broadcast-stream) "~A" violation)))))
    (testing "the rendering still names the value"
      (ok (search "does not satisfy"
                  (with-output-to-string (stream)
                    (explain spec (circular-list-of-integers) :stream stream)))))))

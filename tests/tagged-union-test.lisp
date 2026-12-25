;;;; tests/tagged-union-test.lisp

(defpackage #:cl-spec/tests/tagged-union-test
  (:use #:cl)
  (:import-from #:cl-spec/src/tagged-union
                #:tagged-union-spec #:tagged-union-tag-reader #:tagged-union-branches
                #:make-branch-definition
                #:tagged-union-branch)
  (:import-from #:cl-spec/src/function-spec #:failure-signature)
  (:import-from #:cl-spec/src/explain #:expected-descriptor)
  (:import-from #:cl-spec/src/conditions #:invalid-spec-form)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/main
                #:normalize-spec-form #:validp #:explain-data #:spec-data
                #:definition-digest #:spec-kind))

(in-package #:cl-spec/tests/tagged-union-test)

(defun outcome-kind (value)
  "A function tag reader for the canonical plist discriminator."
  (check-type value list)
  (getf value :kind))

(defun accepts-p (form value)
  "Check a DSL form, treating an unsupported declaration as a failed expectation."
  (handler-case (validp (normalize-spec-form form) value)
    (invalid-spec-form () nil)))

(defun refuses-form-p (form)
  "Recognize declaration refusal without catching unrelated errors."
  (handler-case (progn (normalize-spec-form form) nil)
    (invalid-spec-form () t)))

(defun outcome-union-form (&optional (tag-reader :kind))
  "The canonical returned-or-signaled union used across these tests."
  `(tagged-by ,tag-reader
     (:returned (plist (:required (:kind (member :returned)) (:values (list-of t)))
                       (:closed t)))
     (:signaled (plist (:required (:kind (member :signaled))
                                  (:condition-type (member simple-error))
                                  (:condition-report (nullable string)))
                       (:closed t)))))

(deftest tagged-by-dispatches-on-the-tag
  (let ((spec (normalize-spec-form (outcome-union-form))))
    (ok (validp spec '(:kind :returned :values (1 2))))
    (ok (validp spec '(:kind :signaled :condition-type simple-error :condition-report "x")))
    (ok (not (validp spec '(:kind :returned :values 1))))
    (ok (not (validp spec '(:kind :signaled :condition-type other-error :condition-report "x"))))
    (ok (not (validp spec '(:kind :other :values (1 2))))))
  (testing "a function tag reader is accepted and solved at validation time"
    (let ((spec (normalize-spec-form (outcome-union-form 'outcome-kind))))
      (ok (validp spec '(:kind :returned :values (1 2))))
      (ok (not (validp spec '(:kind :other :values (1 2))))))))

(deftest tagged-by-narrows-errors-to-one-branch
  (let* ((returned '(plist (:required (:kind (member :returned)) (:value integer))
                           (:closed t)))
         (signaled '(plist (:required (:kind (member :signaled)) (:value string))
                           (:closed t)))
         (union (normalize-spec-form `(tagged-by :kind
                                        (:returned ,returned)
                                        (:signaled ,signaled))))
         (disjunction (normalize-spec-form `(or ,returned ,signaled)))
         (value '(:kind :returned :value "bad")))
    (let ((union-errors (getf (explain-data union value) :errors)))
      (ok (plusp (length union-errors)))
      (ok (every (lambda (datum) (eq :returned (getf datum :branch))) union-errors))
      (ok (not (some (lambda (datum) (eq :signaled (getf datum :branch))) union-errors))))
    (testing "OR reports every alternative instead of the one the tag selected"
      (let ((or-errors (getf (explain-data disjunction value) :errors)))
        (ok (eq :no-branch-matched (getf (first or-errors) :kind)))))))

(deftest tagged-by-ignores-a-branch-the-tag-does-not-name
  ;; Every other test repeats the tag inside each branch, so a union that
  ;; admitted a value whenever any branch did was never observed.
  (let ((union (normalize-spec-form '(tagged-by :kind
                                       (:a (plist (:required (:n integer))))
                                       (:b (plist (:required (:s string))))))))
    (ok (validp union '(:kind :b :s "x")))
    (ok (not (validp union '(:kind :a :s "x"))))
    (ok (equal '(:a) (mapcar (lambda (datum) (getf datum :branch))
                             (getf (explain-data union '(:kind :a :s "x")) :errors))))))

(deftest tagged-by-no-branch-lists-known-tags
  (let* ((spec (normalize-spec-form (outcome-union-form)))
         (datum (first (getf (explain-data spec '(:kind :other :values (1 2))) :errors))))
    (ok (eq :no-branch (getf datum :kind)))
    (ok (eq :other (getf datum :observed-tag)))
    (ok (equal '(:returned :signaled) (getf datum :known-tags)))))

(deftest tagged-by-returns-branch-names
  (let* ((spec (normalize-spec-form (outcome-union-form)))
         (descriptor (expected-descriptor spec))
         (data (spec-data spec)))
    (ok (eq :tagged-union (getf descriptor :kind)))
    (ok (eq :kind (getf descriptor :tag-reader)))
    (ok (equal '(:returned :signaled)
               (mapcar (lambda (branch) (getf branch :name)) (getf descriptor :branches))))
    (ok (eq :tagged-union (getf data :kind)))
    (ok (eq :kind (getf data :tag-reader)))
    (ok (equal '((:name :returned :child-index 0) (:name :signaled :child-index 1))
               (getf data :branches)))
    (ok (equal (outcome-union-form) (getf data :source-form)))))

(deftest tagged-by-reader-failure-is-structured
  (let ((spec (normalize-spec-form (outcome-union-form))))
    (let ((datum (first (getf (explain-data spec 42) :errors))))
      (ok (eq :reader-errored (getf datum :kind)))
      (ok (getf datum :condition-type))))
  (testing "an undefined tag reader is an authoring error and still propagates"
    (let ((spec (normalize-spec-form (outcome-union-form 'tagged-undefined-reader))))
      (ok (handler-case (progn (validp spec '(:kind :returned :values ())) nil)
            (undefined-function () t))))))

(deftest negated-tagged-by-distinguishes-an-unreadable-tag-from-an-unknown-tag
  (let* ((form (outcome-union-form 'outcome-kind))
         (spec (normalize-spec-form `(not ,form)))
         (data (explain-data spec 42)))
    (ok (not (validp spec 42)))
    (ok (not (getf data :valid)))
    (ok (eq :reader-errored (getf (first (getf data :errors)) :kind)))
    (ok (validp spec '(:kind :other)))
    (ok (validp spec '(:kind :returned :values 1)))
    (ok (not (validp spec '(:kind :returned :values (1 2)))))
    (testing "a failed alternative cannot decide the unreadable branch"
      (ok (not (validp (normalize-spec-form `(not (or string ,form))) 42))))
    (testing "a matching alternative still suffices"
      (ok (validp (normalize-spec-form `(or ,form integer)) 42)))))

(deftest a-failed-keyword-tag-lookup-establishes-a-plist-mismatch
  (let* ((form '(tagged-by :kind (:a t)))
         (negated (normalize-spec-form `(not ,form)))
         (record (normalize-spec-form '(not (plist (:required (:kind (member :a))))))))
    (dolist (value '(42 "text" (:kind) (:kind . :a) nil (:kind :b) (:kind :a)))
      (let ((expected (validp record value)))
        (ok (eq expected (validp negated value)))
        (ok (eq expected (getf (explain-data negated value) :valid)))))
    (let ((datum (first (getf (explain-data (normalize-spec-form form) 42) :errors))))
      (ok (eq :reader-errored (getf datum :kind)))
      (ok (eq :kind (getf datum :tag-reader))))
    (ok (validp (normalize-spec-form `(not (or string ,form))) 42))))

(deftest tagged-by-keyword-reader-terminates-on-a-circular-plist
  (let ((spec (normalize-spec-form (outcome-union-form)))
        (circular (list :other :value)))
    (setf (cddr circular) circular)
    (testing "a circular plist that lacks the tag is a structured failure, not a hang"
      (let ((datum (first (getf (explain-data spec circular) :errors))))
        (ok (eq :reader-errored (getf datum :kind)))
        (ok (getf datum :condition-type))))
    (testing "VALIDP terminates and agrees with EXPLAIN-DATA"
      (ok (not (validp spec circular))))))

(deftest tagged-by-refuses-malformed-declarations
  (dolist (form '((tagged-by)
                  (tagged-by :kind)
                  (tagged-by 42 (:a integer))
                  (tagged-by :kind (:a))
                  (tagged-by :kind (:a integer extra))
                  (tagged-by :kind (nil integer))
                  (tagged-by :kind (:a integer) (:a string))
                  (tagged-by :kind (:a integer . string))
                  (tagged-by . :kind)))
    (ok (refuses-form-p form) (format nil "~S must be refused" form))))

(deftest tagged-by-introspection-and-digest
  (let* ((form (outcome-union-form))
         (data (spec-data (normalize-spec-form form))))
    (ok (getf data :definition-digest-complete))
    (let ((digest (getf data :definition-digest)))
      (dolist (other (list (outcome-union-form 'outcome-kind)
                           `(tagged-by :kind
                              (:returned (plist (:required (:kind (member :returned))
                                                          (:values (list-of t)))
                                                (:closed t)))
                              (:signaled (plist (:required (:kind (member :signaled))
                                                          (:condition-type t))
                                                (:closed t))))
                           `(tagged-by :kind
                              (:signaled (plist (:required (:kind (member :signaled))
                                                          (:condition-type (member simple-error))
                                                          (:condition-report (nullable string)))
                                                (:closed t)))
                              (:returned (plist (:required (:kind (member :returned))
                                                          (:values (list-of t)))
                                                (:closed t))))))
        (ok (not (equal digest (definition-digest (normalize-spec-form other))))
            (format nil "digest must cover ~S" other))))))

(deftest tagged-by-branch-lookup
  (let* ((spec (normalize-spec-form (outcome-union-form)))
         (branch (tagged-union-branch spec :signaled)))
    (ok (eq :plist (spec-kind branch)))
    (ok (equal '(:kind :condition-type :condition-report)
               (mapcar (lambda (field) (getf field :key)) (getf (spec-data branch) :fields))))
    (ok (handler-case (progn (tagged-union-branch spec :missing) nil)
          (invalid-spec-form () t)))
    (testing "a non-union designator is refused"
      (ok (handler-case (progn (tagged-union-branch (normalize-spec-form 'integer) :a) nil)
            (invalid-spec-form () t))))))

(deftest tagged-by-failure-identity
  (let* ((spec (normalize-spec-form
                `(tagged-by :kind
                   (:left (plist (:required (:kind (member :left)) (:value integer))
                                 (:closed t)))
                   (:right (plist (:required (:kind (member :right)) (:value string))
                                  (:closed t))))))
         (signature (lambda (value)
                      (failure-signature :return-spec (explain-data spec value) nil))))
    (testing "the tag reader occurs once in the signature, inside the expected descriptor"
      (let* ((data (explain-data spec 42))
             (current (failure-signature :return-spec data nil))
             (legacy (copy-list (first (getf data :errors)))))
        (ok (eq :kind (getf (getf legacy :expected) :tag-reader)))
        (ok (remf legacy :tag-reader))
        (ok (equal current (failure-signature :return-spec (list :errors (list legacy)) nil)))))
    (ok (not (equal (funcall signature '(:kind :left :value "bad"))
                    (funcall signature '(:kind :right :value 1)))))
    (ok (equal (funcall signature '(:kind :left :value "bad"))
               (funcall signature '(:kind :left :value "worse"))))
    (ok (equal (funcall signature '(:kind :other :value 1))
               (funcall signature '(:kind :another :value 2))))
    (ok (not (equal (funcall signature '(:kind :other :value 1))
                    (funcall signature '(:kind :left :value "bad")))))))

(deftest programmatic-tagged-union-invariants
  (let* ((child (normalize-spec-form 'integer))
         (branch (make-branch-definition :name :a :spec child))
         (spec (make-instance 'tagged-union-spec :tag-reader :kind
                                                :branches (list branch))))
    (ok (eq :tagged-union (spec-kind spec)))
    (ok (eq :kind (tagged-union-tag-reader spec)))
    (dolist (initargs (list (list :tag-reader :kind :branches nil)
                            (list :tag-reader :kind :branches (list branch branch))
                            (list :tag-reader :kind :branches (list :not-a-branch))
                            (list :tag-reader 42 :branches (list branch))
                            (list :tag-reader nil :branches (list branch))
                            (list :tag-reader :kind
                                  :branches (list (make-branch-definition
                                                   :name nil :spec child)))))
      (ok (handler-case (progn (apply #'make-instance 'tagged-union-spec initargs) nil)
            (invalid-spec-form () t))
          (format nil "~S must be refused" initargs)))
    (ok (equal (list branch) (tagged-union-branches spec)))
    (ok (handler-case (progn (reinitialize-instance spec :tag-reader 42) nil)
          (invalid-spec-form () t)))
    (ok (eq :kind (tagged-union-tag-reader spec)))
    (ok (handler-case (progn (reinitialize-instance spec :branches (list branch branch)) nil)
          (invalid-spec-form () t)))
    (ok (equal (list branch) (tagged-union-branches spec)))))

(deftest tagged-by-nested-unions-keep-the-branch-path
  (testing "an outer union does not overwrite the inner branch it wrapped"
    (let* ((spec (normalize-spec-form
                  '(tagged-by :outer-kind
                    (:wrapped (tagged-by :inner-kind
                                (:x (plist (:required (:inner-kind (member :x))
                                                     (:v integer))
                                           (:closed t)))
                                (:y (plist (:required (:inner-kind (member :y))
                                                     (:v string))
                                           (:closed t)))))
                    (:plain (plist (:required (:outer-kind (member :plain)) (:v integer))
                                   (:closed t))))))
           (datum (first (getf (explain-data spec
                                            '(:outer-kind :wrapped :inner-kind :x :v "bad"))
                               :errors)))
           (inner (first (getf (explain-data spec
                                            '(:outer-kind :wrapped :inner-kind :y :v 1))
                               :errors))))
      (ok (eq :x (getf datum :branch)))
      (ok (equal '(:wrapped :x) (getf datum :branch-path)))
      (ok (eq :y (getf inner :branch)))
      (ok (equal '(:wrapped :y) (getf inner :branch-path))))))

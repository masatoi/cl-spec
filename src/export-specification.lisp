;;;; src/export-specification.lisp

(defpackage #:cl-spec/src/export-specification
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:import-from #:cl-spec/src/description/catalog #:write-catalog)
  (:import-from #:cl-spec/src/function-spec #:call-check-result #:fixture-check-result)
  (:import-from #:cl-spec/src/property-runner #:property-result)
  (:import-from #:cl-spec/src/registry
                #:*registry* #:check-registry #:registry-observation #:registry-revision)
  (:import-from #:cl-spec/src/law-requirements #:normalized-obligation-key-p)
  (:import-from #:cl-spec/src/requirement-check #:check-requirement-evidence)
  (:import-from #:cl-spec/src/utils/arguments #:check-argument #:check-keyword-arguments)
  (:import-from #:cl-spec/src/utils/lists #:finite-list-p)
  (:export #:export-specification))

(in-package #:cl-spec/src/export-specification)

(defun selected-package (designator)
  (check-argument designator '(or null package string symbol character)
                  'export-specification :package)
  (when designator
    (or (find-package designator)
        (error 'invalid-argument :operator 'export-specification :argument :package
                                 :datum designator :reason "no such package"))))

(defun check-catalog-evidence (results evidence include-evidence)
  (unless include-evidence
    (check-argument results 'null 'export-specification :results)
    (check-argument evidence 'null 'export-specification :evidence))
  (unless (and (finite-list-p results)
               (every (lambda (result)
                        (typep result '(or property-result call-check-result fixture-check-result)))
                      results))
    (error 'invalid-argument :operator 'export-specification :argument :results :datum results
                             :reason "expected a list of saved check or property results"))
  (check-requirement-evidence evidence 'export-specification)
  (dolist (record evidence)
    (unless (and (normalized-obligation-key-p (getf record :key))
                 (keywordp (getf record :execution-status)))
      (error 'invalid-argument :operator 'export-specification :argument :evidence
                               :datum (getf record :target)
                               :reason "expected a normalized obligation key and execution status"))))

(defun export-specification (&rest arguments
                             &key package (format :markdown) include-evidence results evidence
                               stream (registry *registry*) &allow-other-keys)
  "Export REGISTRY declarations as Markdown, optionally limited to PACKAGE.
When INCLUDE-EVIDENCE is true, append the supplied RESULTS and requirement EVIDENCE.
With STREAM NIL, return the text. Write to an output stream or to standard output
for STREAM T, returning NIL. FORMAT is :MARKDOWN. No validation trials are run."
  (check-keyword-arguments arguments '(:package :format :include-evidence :results
                                      :evidence :stream :registry)
                           'export-specification)
  (let ((registry (check-registry registry 'export-specification))
        (package (selected-package package)))
    (check-argument format '(eql :markdown) 'export-specification :format)
    (check-argument include-evidence 'boolean 'export-specification :include-evidence)
    (check-argument stream '(or null (eql t) (and stream (satisfies output-stream-p)))
                    'export-specification :stream)
    (check-catalog-evidence results evidence include-evidence)
    (let ((revision (registry-revision registry))
          (text (with-output-to-string (output)
                  (write-catalog registry package output include-evidence results evidence))))
      (when (eq :changed (registry-observation registry revision))
        (error 'invalid-argument :operator 'export-specification :argument :registry
                                 :datum registry :reason "registry changed during export"))
      (if stream
          (progn (write-string text (if (eq stream t) *standard-output* stream)) nil)
          text))))

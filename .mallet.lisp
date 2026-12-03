;;;; .mallet.lisp
;;;;
;;;; The test suites listed below execute DSL macro expansions to exercise
;;;; registration and validation at runtime.

(:mallet-config
 (:extends :default)
 (:for-paths ("tests/dsl-test.lisp"
              "tests/property-runner-test.lisp"
              "tests/introspection-test.lisp"
              "tests/self-properties-test.lisp")
   (:disable :no-eval))
 ;; The declaration namespace is shared by the files under specs/.
 (:for-paths ("specs/package.lisp")
   (:disable :unused-imported-symbols)))

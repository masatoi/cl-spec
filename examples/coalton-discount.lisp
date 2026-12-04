;;;; examples/coalton-discount.lisp

(defpackage #:cl-spec/examples/coalton-discount
  (:use #:cl)
  (:import-from #:coalton #:coalton-toplevel #:define #:->)
  (:import-from #:cl-spec/main
                #:*registry* #:make-hash-table-registry
                #:defspec #:defspec-function #:defproperty)
  (:import-from #:cl-spec/src/backends/check-it)
  (:export #:amount-due #:register-example! #:credits-compose))

(in-package #:cl-spec/examples/coalton-discount)

(coalton-toplevel
  (coalton:declare amount-due
    (coalton:integer coalton-prelude:* coalton:integer -> coalton:integer))
  (define (amount-due total credit)
    "Return TOTAL in cents after applying CREDIT, with a minimum of zero."
    (coalton-prelude:max 0 (coalton-prelude:- total credit))))

(defun register-example! (&optional (registry (make-hash-table-registry)))
  "Register the discount contract and composition property in REGISTRY."
  (let ((*registry* registry))
    (defspec cents (range integer 0 *))

    (defspec-function amount-due
      "Require nonnegative amounts and apply credit up to the total."
      (:args (total cents) (credit cents))
      (:returns cents)
      (:post (= (- total result) (min total credit))))

    (defproperty credits-compose ((total cents) (first-credit cents) (second-credit cents))
      "Applying two credits separately gives the same amount due as applying their sum."
      (:about amount-due)
      (:trials (:normal 100))
      (= (amount-due (amount-due total first-credit) second-credit)
         (amount-due total (+ first-credit second-credit)))))
  registry)

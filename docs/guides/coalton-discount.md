# Check a Coalton function with cl-spec

The [discount example](../../examples/coalton-discount.lisp) computes an amount
due in integer cents. Coalton type-checks `amount-due`, which takes two
`Integer` arguments and returns an `Integer`. Common Lisp can call that same
function directly. [Coalton Lisp interop](https://coalton-lang.github.io/manual/topics/lisp-interop/)

The cl-spec function contract adds rules about the values. The inputs and
return value are nonnegative, and the difference between the original total
and the amount due equals the credit applied, capped at the original total.
The `credits-compose` property checks that applying two credits in succession
gives the same amount due as applying their sum.

## Run the example

Put cl-spec and a [Coalton checkout](https://github.com/coalton-lang/coalton#getting-started)
where ASDF can find them, such as `~/quicklisp/local-projects/`. Load the optional
example with Quicklisp to resolve its Coalton and Check-it dependencies.

```lisp
(ql:quickload "cl-spec/examples/coalton-discount")
```

```lisp
(cl-spec/examples/coalton-discount:amount-due 2500 725)  ; => 1775
(cl-spec/examples/coalton-discount:amount-due 2500 3000) ; => 0

(let* ((registry (cl-spec/examples/coalton-discount:register-example!))
       (target 'cl-spec/examples/coalton-discount:amount-due))
  (list :one-call
        (cl-spec:call-check-result-status
         (cl-spec:check-call target '(2500 3000) :registry registry))
        :generated-calls
        (cl-spec:property-result-status
         (cl-spec:check-function target :registry registry :trials 100 :seed 42))
        :composition
        (cl-spec:property-result-status
         (cl-spec:run-property 'cl-spec/examples/coalton-discount:credits-compose
                               :registry registry :seed 42))
        :negative-credit
        (handler-case (cl-spec:check-call target '(2500 -1) :registry registry)
          (cl-spec:invalid-call-arguments (condition)
            (cl-spec:invalid-call-arguments-reason condition)))))
;; => (:ONE-CALL :PASSED :GENERATED-CALLS :PASSED :COMPOSITION :PASSED
;;     :NEGATIVE-CREDIT :ARGUMENT-SPEC)
```

`register-example!` creates a fresh registry by default. Pass that registry to
the checkers as shown. `check-call` rejects a negative credit before invoking
Coalton, and `check-function` and `run-property` draw inputs with Check-it.

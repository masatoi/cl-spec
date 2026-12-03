;;;; tests/self-specs/state-observation-test.lisp

(defpackage #:cl-spec/tests/self-specs/state-observation-test
  (:use #:cl)
  (:import-from #:rove #:deftest #:testing #:ok)
  (:import-from #:cl-spec/specs #:register-specifications)
  (:import-from #:cl-spec/tests/state-observation-test
                #:capture-records
                #:observation-state
                #:opaque-box
                #:reset-counters
                #:run-anonymous-class-capture
                #:run-scenario
                #:with-capture-contract
                #:with-fresh-registry
                #:with-live-generator))

(in-package #:cl-spec/tests/self-specs/state-observation-test)

(deftest an-anonymous-class-capture-record-satisfies-the-public-self-spec
  (multiple-value-bind (result record) (run-anonymous-class-capture)
    (if result
        (with-fresh-registry
          (register-specifications)
          (ok (cl-spec:validp (cl-spec:find-spec 'cl-spec/specs::capture-value-record-data)
                              record)))
        (testing "anonymous-class construction unsupported"
          (ok t)))))

(deftest every-produced-capture-record-satisfies-the-public-self-spec
  (with-fresh-registry
    (with-live-generator (g13-args)
      (with-capture-contract (g13-target g13-args
                            (integer-value 100)
                            (nil-value nil)
                            (list-value (list 1 2 3))
                            (box (make-instance 'opaque-box)))
        (reset-counters)
        (let* ((result (run-scenario :name 'g13-target :scenario :correct))
               (records (capture-records (observation-state result))))
          (register-specifications)
          (let ((spec (cl-spec:find-spec
                       'cl-spec/specs::capture-value-record-data)))
            (testing "collected and unavailable producer records all validate"
              (ok (= 4 (length records)))
              (ok (every (lambda (record) (cl-spec:validp spec record)) records))
              (ok (equal '(:collected :collected :collected :unavailable)
                         (mapcar (lambda (record) (getf record :availability))
                                 records))))))))))

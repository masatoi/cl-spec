;;;; specs/state-machine.lisp

(defpackage #:cl-spec/specs/state-machine
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-state-machine-specifications))

(in-package #:cl-spec/specs)

(defun cl-spec/specs/state-machine:register-state-machine-specifications ()
  "Register the command sequence checker and the counter model law."
  (defgenerator counter-machine-generator ()
    (cl-spec/self-spec-fixtures:fresh-counter-machine))
  (defspec counter-machine-input (instance-of state-machine-property)
    (:generator counter-machine-generator))
  (defgenerator counter-command-trace-generator ()
    (loop repeat (random 7) collect (if (zerop (random 2)) :tick :drop)))
  (defspec machine-command-trace (satisfies command-trace-p)
    (:generator counter-command-trace-generator))
  (defspec-function cl-spec:check-state-machine
    "Checking a machine object on an admitted trace records its input and classified outcome."
    (:args (machine counter-machine-input) (commands machine-command-trace))
    (:pre (validp (second (first (cl-spec:property-arguments machine))) commands))
    (:returns (instance-of cl-spec:trial-observation))
    (:post (let ((reason (cl-spec:trial-observation-reason result))
                 (signature (cl-spec:trial-observation-signature result)))
             (and (eql (cl-spec:trial-observation-arguments-mutated-p result)
                       (not (same-value-p (list commands)
                                          (cl-spec:trial-observation-arguments result))))
                  (case (cl-spec:trial-observation-status result)
                    ((:passed :rejected) (not (or reason signature)))
                    (:failed (and (member reason '(:observation-mismatch :invariant-violation))
                                  (eq :state-machine (first signature))
                                  (eq reason (second signature))))
                    (:error (and (eq reason :machine-error)
                                 (eq :state-machine (first signature))
                                 (eq reason (second signature))
                                 (typep (cl-spec:trial-observation-condition result) 'error))))))))
  (defproperty counter-machine-reports-first-dropped-increment
      ((commands (list-of (member :tick :drop) :max-length 6)))
    "The counter fixture misses its first :DROP increment at that command's index."
    (:about cl-spec:check-state-machine)
    (:tags :cl-spec-self)
    (:trials (:smoke 5 :normal 20))
    (let* ((machine (cl-spec/self-spec-fixtures:fresh-counter-machine))
           (result (cl-spec:check-state-machine machine commands))
           (index (position :drop commands)))
      (if index
          (and (eq :failed (cl-spec:trial-observation-status result))
               (equal '(:state-machine :observation-mismatch :drop)
                      (cl-spec:trial-observation-signature result))
               (equal (list :index index :command :drop :expected (1+ index) :actual index)
                      (cl-spec:trial-observation-explanation result)))
          (eq :passed (cl-spec:trial-observation-status result))))))

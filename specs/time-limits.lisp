;;;; specs/time-limits.lisp

(defpackage #:cl-spec/specs/time-limits
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-deadline-properties))

(in-package #:cl-spec/specs)

#+(and sbcl sb-thread)
(defvar *self-deadline-events* nil
  "The setup, target, cleanup and continuation events in the deadline fixture.")

#+(and sbcl sb-thread)
(defun expire-self-deadline ()
  "Make the current phase clock due at the next checkpoint."
  ;; Keep the scheduled timer in the future so the checkpoint owns delivery.
  (let ((clock (first cl-spec/src/time-limits::*timer-scopes*)))
    (setf (cl-spec/src/time-limits::deadline-clock-deadline clock) (get-internal-real-time))))

#+(and sbcl sb-thread)
(defun self-deadline-target (value phase)
  "Return VALUE if the target phase may complete."
  (push :target *self-deadline-events*)
  (when (eq phase :target)
    (cl-spec:with-deadline-checkpoint (expire-self-deadline))
    (push :target-continued *self-deadline-events*))
  value)

(defun cl-spec/specs/time-limits:register-deadline-properties ()
  "Register checks for ordinary checkpoint semantics and supported timeout paths."
  (defproperty checkpoint-preserves-values-and-nonlocal-exits ((value integer))
    "A checkpoint preserves zero or multiple values and lets outward throws unwind."
    (:about cl-spec:check-deadline cl-spec:with-deadline-checkpoint)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cleanups 0))
      (and (null (cl-spec:check-deadline))
           (null (multiple-value-list (cl-spec:with-deadline-checkpoint (values))))
           (equal (list value nil)
                  (multiple-value-list (cl-spec:with-deadline-checkpoint (values value nil))))
           (equal (list :outward value)
                  (multiple-value-list
                   (catch 'self-checkpoint-exit
                     (cl-spec:with-deadline-checkpoint
                       (unwind-protect (throw 'self-checkpoint-exit (values :outward value))
                         (incf cleanups))))))
           (= 1 cleanups))))
  #+(and sbcl sb-thread)
  (defproperty checkpoint-delivers-expired-clock-and-observes-cleanup
      ((seed (range integer 0 100000)))
    "A due checkpoint stops its phase, runs cleanup as applicable and records the original limit."
    (:about cl-spec:check-deadline cl-spec:with-deadline-checkpoint
            cl-spec:check-function cl-spec:result-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (loop for (option phase limit cleanup-status cleanup-limit) in
          '((:timeout :target :run :completed nil)
            (:trial-timeout :target :trial :completed nil)
            (:cleanup-timeout :fixture-cleanup :cleanup :timeout :cleanup))
          always
          (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry))
                (*self-deadline-events* nil))
            (defspec-function self-deadline-target
              (:args (value (member 7)) (requested-phase (member :target :fixture-cleanup)))
              (:returns (member 7))
              (:fixture
               (:isolation :fresh) (:version 1)
               (:recipe (recipe (member 7)))
               (:setup (context)
                 (declare (ignore context))
                 (push :setup *self-deadline-events*)
                 (list recipe phase))
               (:cleanup (context)
                 (declare (ignore context recipe))
                 (push :cleanup *self-deadline-events*)
                 (when (eq phase :fixture-cleanup)
                   (cl-spec:with-deadline-checkpoint (expire-self-deadline))
                   (push :cleanup-continued *self-deadline-events*)))))
            (let* ((options (list option 60))
                   (run (cl-spec:check-function 'self-deadline-target :trials 1 :seed seed
                                                :options options))
                   (record (cl-spec:result-data run))
                   (timeout (getf record :timeout))
                   (cleanup (getf timeout :cleanup)))
              (and (eq :timeout (getf record :status))
                   (eql 2 (getf record :schema-version))
                   (eql 0 (getf record :trials))
                   (equal options (getf record :options))
                   (eq limit (getf timeout :limit))
                   (eql 1 (getf timeout :trial))
                   (eq phase (getf timeout :phase))
                   (eq cleanup-status (getf cleanup :status))
                   (eq cleanup-limit (getf cleanup :limit))
                   (equal '(:setup :target :cleanup) (reverse *self-deadline-events*))))))))

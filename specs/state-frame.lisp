;;;; specs/state-frame.lisp

(defpackage #:cl-spec/specs/state-frame
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:export #:register-state-frame-properties))

(in-package #:cl-spec/specs)

(defvar *self-frame-table* nil
  "The fresh table used by the current frame scenario.")

(defun self-frame-write (operation amount)
  "Update the allowed key and make the scenario's optional forbidden change."
  (setf (gethash :allowed *self-frame-table*) amount)
  (ecase operation
    (:allowed nil)
    (:insert (setf (gethash :locked *self-frame-table*) nil))
    (:replace (setf (gethash :locked *self-frame-table*) amount))
    (:remove (remhash :locked *self-frame-table*)))
  amount)

(defun cl-spec/specs/state-frame:register-state-frame-properties ()
  "Register checks for allowed writes and saved frame violations."
  (defproperty state-frames-report-only-forbidden-changes ((amount (range integer 1 30)))
    "Distinguish forbidden insertions, replacements and removals from an allowed write."
    (:about cl-spec:register-hash-table-state-observer cl-spec:check-call cl-spec:call-check-data)
    (:tags :cl-spec-self)
    (:trials (:smoke 2 :normal 5))
    (let ((cl-spec:*registry* (cl-spec:make-hash-table-registry)))
      (cl-spec:register-hash-table-state-observer
       :self-frame (lambda () *self-frame-table*) :version 1)
      (defspec-function self-frame-write
        (:args (operation (member :allowed :insert :replace :remove)) (amount integer))
        (:returns integer)
        (:modifies (:self-frame :allowed)))
      (flet ((present-value (record)
               (list (getf record :present :missing) (getf record :value :missing))))
        (loop for (operation before after) in
              (list '(:allowed (nil :missing) (nil :missing))
                    '(:insert (nil :missing) (t nil))
                    (list :replace '(t nil) (list t amount))
                    '(:remove (t nil) (nil :missing)))
              always
              (let ((*self-frame-table* (make-hash-table :test #'equal)))
                (when (first before)
                  (setf (gethash :locked *self-frame-table*) nil))
                (let ((checked (cl-spec:check-call 'self-frame-write (list operation amount))))
                  (setf (gethash :locked *self-frame-table*) :later)
                  (let* ((data (cl-spec:call-check-data checked))
                         (observation (getf data :observation))
                         (frame (getf (getf observation :state) :frame)))
                    (and (eql amount (gethash :allowed *self-frame-table*))
                         (if (eq operation :allowed)
                             (eq :passed (getf data :status))
                             (and (eq :failed (getf data :status))
                                  (eq :state-post (getf data :failure-phase))
                                  (eq :state-postcondition (getf observation :reason))
                                  (eq :violation (getf frame :status))
                                  (eq :self-frame (getf frame :observer))
                                  (eq :locked (getf frame :key))
                                  (equal before (present-value (getf frame :before)))
                                  (equal after (present-value (getf frame :after))))))))))))))

;;;; src/time-limits.lisp
(defpackage #:cl-spec/src/time-limits
  (:use #:cl)
  (:import-from #:cl-spec/src/conditions #:invalid-argument)
  (:export #:call-with-run-time-limits #:time-limits-requested-p #:time-limits-supported-p
           #:call-catching-run-timeout #:call-with-run-finalization
           #:with-trial-clock #:with-run-phase
           #:mark-run-phase #:run-timeout-data
           #:call-with-timed-fixture-cleanup #:current-shrink-candidate-phase
           #:with-timer-bookkeeping
           #:call-with-shrink-candidate #:with-native-shrink
           #:with-native-candidate #:with-native-shrink-draw
           #:call-with-run-limit-handoff #:run-clock-start))
(in-package #:cl-spec/src/time-limits)

(defstruct (run-limits (:copier nil))
  "The deadlines and private escape tag for one generated run."
  started deadline trial-ticks cleanup-ticks enclosing-clocks (tag (list nil)) timeout)

(defstruct (timed-phase (:copier nil))
  "An operation's deadline and the location reached when it expires."
  owner trial deadline limit name cleanup)

#+(and sbcl sb-thread)
(defstruct (deadline-clock (:constructor make-deadline-clock (deadline expire phase paused-timers))
                           (:copier nil))
  "An armed clock in the current thread."
  deadline expire phase paused-timers boundary timer outward-catches (armed-p t))

(defvar *run-limits* nil)
(defvar *active-run-limits* nil)
(defvar *trial-number* 1)
(defvar *trial-deadline* nil)
(defvar *timed-phase* nil)
(defvar *timer-scopes* nil)
(defvar *paused-timers* nil)

(defvar *backend-options-handoff* nil
  "The exact backend option list carrying the current run clock.")

(defvar *shrink-candidate-owners* nil
  "Active owners of recoverable shrink-candidate trial deadlines.")

(defvar *native-shrink-trial* nil
  "The ordinary trial whose native shrink candidates are being evaluated.")

(defvar *native-candidate-runner* nil
  "The backend's clock and rejection handler for a native candidate predicate.")

(defvar *native-candidate-active-p* nil
  "Whether this native candidate already has an active clock.")

(defun time-limits-requested-p (options)
  "Return true when OPTIONS requests a run, trial or cleanup time limit."
  (some (lambda (key) (getf options key)) '(:timeout :trial-timeout :cleanup-timeout)))

(defun time-limits-supported-p ()
  "Return whether this Lisp has current-thread timers."
  #+(and sbcl sb-thread) t
  #-(and sbcl sb-thread) nil)

(defmacro with-timer-bookkeeping (&body body)
  "Commit related counters together while a deadline can interrupt the thread."
  #+(and sbcl sb-thread) `(sb-sys:without-interrupts ,@body)
  #-(and sbcl sb-thread) `(progn ,@body))

(defun seconds-to-ticks (seconds)
  (when seconds (ceiling (* (rational seconds) internal-time-units-per-second))))

(defun call-with-run-limit-handoff (options function)
  "Transfer the current deadline to the backend invocation using OPTIONS."
  (let ((*backend-options-handoff* options))
    (funcall function)))

(defun run-clock-start ()
  "Return this timed run's start tick, or the current tick outside a timed run."
  (if *run-limits* (run-limits-started *run-limits*) (get-internal-real-time)))

(defun call-with-run-time-limits (options function
                                  &optional (operator 'call-with-run-time-limits))
  "Bind a new run clock or consume a caller's exact backend handoff."
  (when (and *backend-options-handoff* (eq options *backend-options-handoff*))
    (return-from call-with-run-time-limits
      (let ((*backend-options-handoff* nil))
        (funcall function))))
  (let* ((timed-p (time-limits-requested-p options))
         (ticks (seconds-to-ticks (getf options :timeout)))
         (started (when timed-p (get-internal-real-time))))
    (when (and timed-p (not (time-limits-supported-p)))
      (error 'invalid-argument :operator operator :argument :options
             :datum options :expected-type '(not (satisfies time-limits-requested-p))
             :reason "run time limits require threaded SBCL"))
    (let* ((*run-limits*
             (when timed-p
               (make-run-limits :started started :deadline (when ticks (+ started ticks))
                                :enclosing-clocks *timer-scopes*
                                :trial-ticks (seconds-to-ticks (getf options :trial-timeout))
                                :cleanup-ticks (seconds-to-ticks
                                                (or (getf options :cleanup-timeout) 1)))))
           (*active-run-limits* (if *run-limits* (cons *run-limits* *active-run-limits*)
                                   *active-run-limits*))
           (*trial-deadline* nil)
           (*trial-number* 1)
           (*native-shrink-trial* nil)
           (*native-candidate-runner* nil)
           (*native-candidate-active-p* nil))
      (funcall function))))

(defun run-timeout-data ()
  "Return the active run's owned timeout record, when expired."
  (when *run-limits* (run-limits-timeout *run-limits*)))

(defun call-catching-run-timeout (function on-timeout)
  "Call FUNCTION, or call ON-TIMEOUT with the owned record after its deadline escape."
  (if *run-limits*
      (let ((outcome (catch (run-limits-tag *run-limits*) (funcall function))))
        (if (run-timeout-data)
            (progn
              #+(and sbcl sb-thread) (check-enclosing-clocks-after-timeout *run-limits*)
              (funcall on-timeout (run-timeout-data)))
            outcome))
      (funcall function)))

(defun retain-incomplete-cleanup (previous cleanup)
  "Keep the first incomplete cleanup recorded for a cancellation."
  (if (and previous (not (eq :completed (getf previous :status))))
      previous
      cleanup))

(defun record-timeout-cleanup (owner cleanup)
  (setf (getf (run-limits-timeout owner) :cleanup)
        (retain-incomplete-cleanup (getf (run-limits-timeout owner) :cleanup) cleanup)))

(defun abort-run-for-timeout (owner trial phase limit cleanup)
  (unless (run-limits-timeout owner)
    (setf (run-limits-timeout owner)
          (list :limit limit :trial trial :phase phase)))
  (when cleanup (record-timeout-cleanup owner cleanup))
  (throw (run-limits-tag owner) nil))

#+(and sbcl sb-thread)
(defmacro current-unwind-block ()
  "Read the current thread's unwind-protect link using this SBCL's representation."
  (let ((accessor (find-symbol "CURRENT-UWP-BLOCK-SAP" "SB-DI")))
    (if (and accessor (macro-function accessor))
        `(,accessor)
        '(sb-int:descriptor-sap sb-vm::*current-unwind-protect-block*))))

#+(and sbcl sb-thread)
(defmacro current-catch-block ()
  (let ((accessor (find-symbol "CURRENT-CATCH-BLOCK-SAP" "SB-DI")))
    (if (and accessor (macro-function accessor))
        `(,accessor)
        '(sb-int:descriptor-sap sb-vm::*current-catch-block*))))

#+(and sbcl sb-thread)
(defun stack-block-link (block slot)
  (sb-sys:sap-ref-sap block (* slot sb-vm:n-word-bytes)))

#+(and sbcl sb-thread)
(defun local-catches-in-clock (clock)
  (let ((protections
          (loop for block = (current-unwind-block)
                  then (stack-block-link block sb-vm:unwind-block-uwp-slot)
                until (zerop (sb-sys:sap-int block))
                collect block into live
                when (sb-sys:sap= block (deadline-clock-boundary clock))
                  return live)))
    (loop for block = (current-catch-block)
            then (stack-block-link block sb-vm:catch-block-previous-catch-slot)
          until (zerop (sb-sys:sap-int block))
          for protection = (stack-block-link block sb-vm:catch-block-uwp-slot)
          while (member protection protections :test #'sb-sys:sap=)
          collect (cons block protection))))

#+(and sbcl sb-thread)
(defun live-stack-block-p (address first slot)
  (loop for block = first then (stack-block-link block slot)
        until (zerop (sb-sys:sap-int block))
        thereis (sb-sys:sap= address block)))

#+(and sbcl sb-thread)
(defun clock-deliverable-p (clock paused-timers)
  (and (deadline-clock-armed-p clock)
       (not (member clock paused-timers))
       (let ((catches (deadline-clock-outward-catches clock)))
         (or (null catches)
             (and (member clock *timer-scopes*)
                  (loop for (catch . protection) in catches
                        ;; An outward unwind leaves the protection before
                        ;; unlinking its catch. A redirect can unlink just
                        ;; the catch while retaining that enclosing extent.
                        thereis (and
                                 (live-stack-block-p protection (current-unwind-block)
                                                     sb-vm:unwind-block-uwp-slot)
                                 (not (live-stack-block-p catch (current-catch-block)
                                                          sb-vm:catch-block-previous-catch-slot)))))))))

#+(and sbcl sb-thread)
(defun retire-clock (clock)
  (setf (deadline-clock-armed-p clock) nil)
  (sb-ext:unschedule-timer (deadline-clock-timer clock)))

#+(and sbcl sb-thread)
(defun deliver-clock-timer (clock)
  (when (and (deadline-clock-armed-p clock) (not (member clock *paused-timers*)))
    (when (deadline-clock-outward-catches clock)
      (setf (deadline-clock-outward-catches clock)
            (delete-if-not (lambda (pair)
                             (live-stack-block-p (cdr pair) (current-unwind-block)
                                                 sb-vm:unwind-block-uwp-slot))
                           (deadline-clock-outward-catches clock)))
      (unless (deadline-clock-outward-catches clock)
        (retire-clock clock)))
    (when (clock-deliverable-p clock nil)
      (expire-clock clock nil))))

#+(and sbcl sb-thread)
(defun suspend-outward-clock (clock cleanup)
  (let ((phase (deadline-clock-phase clock)))
    (when phase (record-phase-cleanup phase cleanup)))
  (unless (deadline-clock-outward-catches clock)
    (let ((catches (local-catches-in-clock clock)))
      (cond
        (catches
         (setf (deadline-clock-outward-catches clock) catches)
         ;; The first callback may already have run while masked by cleanup.
         ;; The owning clock always cancels this timer on exit.
         (sb-ext:schedule-timer (deadline-clock-timer clock) 0 :repeat-interval 1/100))
        (t (retire-clock clock))))))

(defun call-before-deadline (deadline on-timeout function
                             &optional phase (paused-timers *paused-timers*))
  #-(and sbcl sb-thread) (declare (ignore phase paused-timers))
  (if (null deadline)
      (funcall function)
      #+(and sbcl sb-thread)
      (let* ((scope (make-deadline-clock deadline on-timeout phase paused-timers))
             (timer (sb-ext:make-timer (lambda () (deliver-clock-timer scope)))))
        (setf (deadline-clock-timer scope) timer)
        (sb-sys:without-interrupts
          (unwind-protect
               (let ((remaining (- deadline (get-internal-real-time)))
                     (*timer-scopes* (cons scope *timer-scopes*))
                     (*paused-timers* paused-timers))
                 (setf (deadline-clock-boundary scope) (current-unwind-block))
                 (when (<= remaining 0) (funcall on-timeout))
                 (sb-ext:schedule-timer timer (/ remaining internal-time-units-per-second))
                 (multiple-value-prog1 (sb-sys:with-local-interrupts (funcall function))
                   ;; A foreign call or an interrupt-safe extent can delay delivery.
                   (when (>= (get-internal-real-time) deadline) (funcall on-timeout))))
            (retire-clock scope))))
      #-(and sbcl sb-thread)
      (funcall on-timeout)))

(defun call-with-trial-clock (trial function)
  (let* ((ticks (when *run-limits* (run-limits-trial-ticks *run-limits*)))
         (*trial-number* trial)
         (*trial-deadline* (when ticks (+ (get-internal-real-time) ticks))))
    (funcall function)))

(defmacro with-trial-clock ((trial) &body body)
  "Use a fresh per-trial deadline, identified by one-based ordinary TRIAL."
  `(call-with-trial-clock ,trial (lambda () ,@body)))

(defun call-with-run-phase (phase function trial)
  (if (null *run-limits*)
      (funcall function)
      (let* ((run-deadline (run-limits-deadline *run-limits*))
             (trial-first (and *trial-deadline*
                               (or (null run-deadline) (< *trial-deadline* run-deadline))))
             (frame (make-timed-phase :owner *run-limits* :trial (or trial *trial-number*) :name phase
                                      :deadline (if trial-first *trial-deadline* run-deadline)
                                      :limit (if trial-first :trial :run)))
             (*timed-phase* frame))
        (call-before-deadline
         (timed-phase-deadline frame)
         (lambda ()
           (abort-run-for-timeout (timed-phase-owner frame) (timed-phase-trial frame)
                                  (timed-phase-name frame) (timed-phase-limit frame)
                                  (timed-phase-cleanup frame)))
         function frame))))

(defmacro with-run-phase ((phase &optional trial) &body body)
  "Bound BODY by the earliest active run or trial deadline."
  `(call-with-run-phase ,phase (lambda () ,@body) ,trial))

(defun call-with-run-finalization (trial function)
  "Run a finalization hook under the remaining deadline and return any timeout."
  (call-catching-run-timeout
   (lambda ()
     (with-run-phase (:finalization trial) (funcall function))
     nil)
   #'identity))

(defun call-with-shrink-candidate (trial function on-timeout)
  "Evaluate one candidate or call ON-TIMEOUT after its recoverable trial expiry."
  (flet ((attempt ()
           (with-trial-clock (trial)
             (with-run-phase (:shrinking) (funcall function)))))
    (let* ((run *run-limits*)
           (ticks (when run (run-limits-trial-ticks run))))
      (if (null ticks)
          (attempt)
          ;; The enclosing shrink phase owns the absolute run deadline. A separate
          ;; owner keeps this attempt's timeout private until its cleanup finishes.
          (let* ((*run-limits* (make-run-limits
                               :started (run-limits-started run) :trial-ticks ticks
                               :cleanup-ticks (run-limits-cleanup-ticks run)
                               :enclosing-clocks *timer-scopes*))
                 (*shrink-candidate-owners* (cons *run-limits* *shrink-candidate-owners*))
                 (*active-run-limits* (cons *run-limits* *active-run-limits*)))
            (call-catching-run-timeout
             #'attempt
             (lambda (timeout)
               (let ((cleanup (getf timeout :cleanup)))
                 (if (and (eq :trial (getf timeout :limit))
                          (or (null cleanup) (eq :completed (getf cleanup :status))))
                     (funcall on-timeout)
                     (abort-run-for-timeout run trial (getf timeout :phase)
                                            (getf timeout :limit) cleanup))))))))))

(defmacro with-native-shrink ((trial &optional candidate-runner) &body body)
  "Identify the failing trial and the backend's native candidate clock boundary."
  `(let ((*native-shrink-trial* (and *run-limits* ,trial))
         (*native-candidate-runner* ,candidate-runner))
     ,@body))

(defun call-with-native-candidate (function rejectable-p)
  (if (and *native-shrink-trial* (not *native-candidate-active-p*))
      (let ((*native-candidate-active-p* t))
        (if (and rejectable-p *native-candidate-runner*)
            (funcall *native-candidate-runner* *native-shrink-trial* function)
            (with-trial-clock (*native-shrink-trial*)
              (with-run-phase (:shrinking) (funcall function)))))
      (funcall function)))

(defmacro with-native-candidate (&body body)
  "Time one native candidate from its first preparation or validation step."
  `(call-with-native-candidate (lambda () ,@body) t))

(defmacro with-native-shrink-draw (&body body)
  "Time a native draw that needs to return a generated value."
  `(call-with-native-candidate (lambda () ,@body) nil))

(defun current-shrink-candidate-phase ()
  "Capture the phase owned by the current recoverable shrink candidate."
  (when (and *timed-phase* (eq (timed-phase-owner *timed-phase*) *run-limits*)
             (member *run-limits* *shrink-candidate-owners* :test #'eq))
    *timed-phase*))

(defun mark-run-phase (phase)
  "Record a phase reached by a running trial. Shrinking keeps its own phase."
  (when (and *timed-phase* (eq *run-limits* (timed-phase-owner *timed-phase*))
             (not (eq :shrinking (timed-phase-name *timed-phase*))))
    (setf (timed-phase-name *timed-phase*) phase)))

#+(and sbcl sb-thread)
(defun earliest-active-clock (clocks &optional excluded-phase (paused-timers *paused-timers*))
  (let ((earliest nil))
    (dolist (clock clocks earliest)
      (let ((phase (deadline-clock-phase clock)))
        (unless (or (not (clock-deliverable-p clock paused-timers))
                    (and phase (or (eq phase excluded-phase)
                                   (run-limits-timeout (timed-phase-owner phase)))))
          (when (or (null earliest)
                    (< (deadline-clock-deadline clock) (deadline-clock-deadline earliest)))
            (setf earliest clock)))))))

#+(and sbcl sb-thread)
(defun record-phase-cleanup (phase cleanup)
  (setf (timed-phase-cleanup phase)
        (retain-incomplete-cleanup (timed-phase-cleanup phase) cleanup)))

#+(and sbcl sb-thread)
(defun expire-clock (clock cleanup)
  ;; A repeating SBCL timer rearms when its callback unwinds. Cancel it before
  ;; delivering once so it cannot interrupt this timeout's own rollback.
  (when (deadline-clock-outward-catches clock) (retire-clock clock))
  (let ((phase (deadline-clock-phase clock)))
    (when (and phase cleanup) (record-phase-cleanup phase cleanup)))
  (funcall (deadline-clock-expire clock)))

#+(and sbcl sb-thread)
(defun check-enclosing-clocks-after-timeout (limits)
  ;; The private escape has landed. A single cleanup may have consumed more
  ;; than one clock while interrupts were deferred. Continue with the earliest
  ;; enclosing deadline before returning control to the application.
  (let ((clock (earliest-active-clock (run-limits-enclosing-clocks limits))))
    (when (and clock (<= (deadline-clock-deadline clock) (get-internal-real-time)))
      (expire-clock clock (getf (run-limits-timeout limits) :cleanup)))))

#+(and sbcl sb-thread (not (and win32 x86)))
(defmacro observing-unwind-destination ((destination protected) &body observation)
  "Observe a non-local exit, then continue it with this SBCL's native cleanup convention."
  ;; Mirror SBCL's INSPECT-UNWINDING translator, which is absent from delivered cores.
  (let* ((done (gensym "DONE")) (exit (gensym "EXIT")) (cleanup (gensym "CLEANUP"))
         (unwind (find-symbol "%UNWIND" "SB-C"))
         (template (first (sb-c::fun-info-templates
                           (sb-int:info :function :info 'sb-c:%continue-unwind))))
         (legacy-p (or (null unwind) (and template (sb-c::template-arg-types template))))
         (entry `(block ,exit
                   (sb-c::%within-cleanup :unwind-protect
                     (sb-c::%unwind-protect (sb-c::%escape-fun ,exit)
                                            ,(when legacy-p `(sb-c::%cleanup-fun ,cleanup)))
                     (return-from ,done ,protected))))
         (policy '(declare (optimize (sb-c::insert-debug-catch 0))))
         (body (if (and template (not legacy-p))
                   `(let ((,destination ,entry))
                      ,policy ,@observation
                      (sb-c:%continue-unwind))
                   (let ((start (gensym "START")) (count (gensym "COUNT")))
                     `(multiple-value-bind (,destination ,start ,count) ,entry
                        ,policy ,@observation
                        ,@(when legacy-p `((,cleanup)))
                        (,(if legacy-p 'sb-c:%continue-unwind unwind)
                          ,destination ,start ,count))))))
    (if legacy-p
        `(flet ((,cleanup ())) (block ,done ,body))
        `(block ,done ,body))))

#+(and sbcl sb-thread (not (and win32 x86)))
(defun destination-clocks (destination)
  "Return the suffix of active clocks whose protected code contains DESTINATION."
  (flet ((enclosing-block (block)
           (sb-sys:sap-ref-sap block (* sb-vm:unwind-block-uwp-slot sb-vm:n-word-bytes))))
    ;; Follow the live chain the same way SB-DI checks an unwind target. The
    ;; destination identifies a link in this chain. Only clock objects escape.
    (loop with target = (enclosing-block (sb-int:descriptor-sap destination))
          with reached-target = nil
          for block = (current-unwind-block) then (enclosing-block block)
          until (zerop (sb-sys:sap-int block))
          when (sb-sys:sap= block target) do (setf reached-target t)
          thereis (and reached-target
                       (member block *timer-scopes* :test #'sb-sys:sap=
                               :key #'deadline-clock-boundary)))))

#+(and sbcl sb-thread)
(defun finish-timed-cleanup (function frame pending body-returned-p surviving-clocks)
  (let* ((owner (or pending (timed-phase-owner frame)))
         (now (get-internal-real-time))
         (grace (+ now (min (run-limits-cleanup-ticks owner)
                            (run-limits-cleanup-ticks
                             (if frame (timed-phase-owner frame) owner)))))
         ;; The candidate's own trial deadline rejects it after cleanup. Keep
         ;; the original cleanup cap and the clocks that enclose the candidate.
         (candidate-deadline
           (when (and frame (not pending) (eq :trial (timed-phase-limit frame))
                      (member owner *shrink-candidate-owners* :test #'eq))
             (timed-phase-deadline frame)))
         ;; An in-flight timeout can yield to a clock enclosing its owner.
         (clocks (if pending (run-limits-enclosing-clocks pending) *timer-scopes*))
         (clock (earliest-active-clock clocks (when candidate-deadline frame)))
         (clock-phase (when clock (deadline-clock-phase clock)))
         (enclosing-clock (if (and frame (eq clock-phase frame))
                              (earliest-active-clock clocks frame)
                              clock))
         (deadline (when clock (deadline-clock-deadline clock)))
         (run-limit (if clock-phase (timed-phase-limit clock-phase) :cleanup))
         (already-due (and deadline (<= deadline now)))
         (expires-in-cleanup (and deadline (not already-due) (<= deadline grace)))
         (limit (if expires-in-cleanup run-limit :cleanup))
         ;; A transfer out of a cleanup also leaves that hook's timer mask.
         (surviving-clock
           (when surviving-clocks
             (earliest-active-clock surviving-clocks nil
                                    (deadline-clock-paused-timers (first surviving-clocks)))))
         (tag (list nil))
         (status (catch tag
                   (call-before-deadline (if expires-in-cleanup deadline grace)
                                         (lambda () (throw tag :timeout)) function nil
                                         *timer-scopes*)))
         (cleanup (if (eq :timeout status) (list :status :timeout :limit limit)
                      (list :status status)))
         (finished (get-internal-real-time))
         (candidate-expired-p
           (and candidate-deadline (<= candidate-deadline (min grace finished))))
         (underlying-expiry (or already-due (and expires-in-cleanup (eq status :timeout))))
         ;; Deferred delivery can leave the enclosing deadline due after the private timer fires.
         (expired-enclosing-clock
           (cond
             ((and underlying-expiry (eq clock enclosing-clock)) clock)
             ((and enclosing-clock
                   (<= (deadline-clock-deadline enclosing-clock) finished))
              enclosing-clock)))
         (delivery-clock
           (if (or body-returned-p pending)
               expired-enclosing-clock
               (when (and surviving-clock
                          (<= (deadline-clock-deadline surviving-clock) finished))
                 surviving-clock))))
    (when frame (record-phase-cleanup frame cleanup))
    (when pending (record-timeout-cleanup pending cleanup))
    (unless (or body-returned-p pending)
      ;; Watch an expired outward clock for evidence that rollback redirected
      ;; the exit. Future deadlines keep their ordinary callback.
      (loop for scopes on *timer-scopes*
            for clock = (first scopes)
            until (eq scopes surviving-clocks)
            when (and (deadline-clock-armed-p clock)
                      (<= (deadline-clock-deadline clock) finished))
              do (suspend-outward-clock clock cleanup)))
    (cond
      (delivery-clock (expire-clock delivery-clock cleanup))
      ((and body-returned-p (not pending) (or already-due candidate-expired-p (eq status :timeout)))
       (abort-run-for-timeout owner (timed-phase-trial frame)
                              (if (eq :shrinking (timed-phase-name frame))
                                  :shrinking :fixture-cleanup)
                              (cond (already-due run-limit)
                                    (candidate-expired-p :trial)
                                    (t limit))
                              cleanup)))))

(defun call-with-timed-fixture-cleanup (function cleanup &optional candidate-phase)
  "Run FUNCTION and CLEANUP with active deadlines and an optional CANDIDATE-PHASE."
  #-(and sbcl sb-thread) (declare (ignore candidate-phase))
  #+(and sbcl sb-thread)
  (when *active-run-limits*
    (return-from call-with-timed-fixture-cleanup
      (sb-sys:without-interrupts
        (let ((frame (or candidate-phase
                         (when (and *timed-phase*
                                    (eq (timed-phase-owner *timed-phase*) *run-limits*))
                           *timed-phase*)))
              (*timed-phase* (or candidate-phase *timed-phase*))
              (body-returned-p nil)
              (surviving-clocks nil)
              (prior-timeouts (remove-if-not #'run-limits-timeout *active-run-limits*)))
          (unwind-protect
               (multiple-value-prog1
                   #-(and win32 x86)
                   (observing-unwind-destination
                       (target (sb-sys:with-local-interrupts (funcall function)))
                     (setf surviving-clocks (destination-clocks target)))
                   #+(and win32 x86)
                   (sb-sys:with-local-interrupts (funcall function))
                 ;; Mark completion with interrupts disabled.
                 (setf body-returned-p t))
            (let ((pending (find-if (lambda (limits)
                                      (and (run-limits-timeout limits)
                                           (not (member limits prior-timeouts :test #'eq))))
                                    *active-run-limits*)))
              ;; Only a newly triggered run timeout lends grace to an untimed fixture.
              (if (or frame (and pending (not body-returned-p)))
                  (progn
                    (mark-run-phase :fixture-cleanup)
                    (sb-sys:allow-with-interrupts
                      (finish-timed-cleanup cleanup frame pending body-returned-p
                                            surviving-clocks)))
                  (sb-sys:with-local-interrupts (funcall cleanup)))))))))
  (unwind-protect (funcall function) (funcall cleanup)))

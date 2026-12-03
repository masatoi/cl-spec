;;;; specs/evidence.lisp

(defpackage #:cl-spec/specs/evidence
  (:use #:cl)
  (:import-from #:cl-spec/specs/package)
  (:import-from #:cl-spec/specs/fixture)
  (:export #:register-evidence-specifications))

(in-package #:cl-spec/specs)

(defun evidence-policy (trials)
  "Return the evidence policy a run of this bundle is held to for a TRIALS budget.

A :PASSED status says only that the observed trials found no violation.  This
policy is the separate claim, checked with CL-SPEC:ASSESS-EVIDENCE, that the run
completed its budget, that every one of its TRIALS reached a passed or failed
verdict, and that each declared case reached at least one verdict.  It inspects
saved facts only; it neither reruns the check nor proves the domain covered."
  (check-type trials (integer 1))
  (list :policy-version 1
        :requirements (list '(:kind :requested-trials-completed)
                            (list :kind :min-checked-trials :count trials)
                            '(:kind :all-declared-cases :min-checked 1))))

(defun checked-trial-threshold (policy)
  "Return the positive count of a valid minimum-trial policy in the self-contract's domain."
  (let ((requirements (getf policy :requirements)))
    (when (and (eql 1 (getf policy :policy-version))
               (consp requirements) (null (cdr requirements)))
      (let* ((requirement (car requirements))
             (count (getf requirement :count)))
        (and (eq :min-checked-trials (getf requirement :kind))
             (typep count '(integer 1 *))
             count)))))

(defun invalid-policy-condition-p (condition)
  "Recognize the public reason for an invalid evidence policy."
  (eq :invalid-policy (cl-spec:invalid-evidence-policy-reason condition)))

(defun fixture-threshold-assessment-p (data observation policy)
  "Check a single minimum-trial assessment against the verdict saved before assessment."
  (let* ((checked (fixture-checked-count observation))
         (threshold (checked-trial-threshold policy))
         (short (< checked threshold))
         (verdict (if short :insufficient :satisfied))
         (checks (getf data :checks))
         (check (first checks))
         (gaps (getf data :gaps))
         (gap (first gaps)))
    (and (eq (fixture-status observation) (getf data :execution-status))
         (equal policy (getf data :policy))
         (eq verdict (getf data :assessment))
         (= 1 (length checks))
         (equal (first (getf policy :requirements)) (getf check :requirement))
         (eq verdict (getf check :status))
         (eql checked (getf check :observed))
         (eql threshold (getf check :required))
         (if short
             (and (= 1 (length gaps))
                  (eq :checked-trials-below-minimum (getf gap :kind))
                  (eql checked (getf gap :observed))
                  (eql threshold (getf gap :required))
                  (equal '(:trial-report :checked) (getf gap :source)))
             (null gaps)))))

(defun cl-spec/specs/evidence:register-evidence-specifications ()
  "Register contracts for check summaries and evidence sufficiency."
  (defspec-function cl-spec:format-check-summary
    "A direct fixture check produces one line with its execution verdict and assessment."
    (:args (observation fresh-fixture-result))
    (:returns string)
    (:post (let ((status (fixture-status observation)))
             (and (search (format nil "~A | evidence not-assessed" (string-downcase status)) result)
                  (not (find #\Newline result))))))
  (defspec-function cl-spec:evidence-summary
    "A saved fixture verdict is reported separately from its single-call checked count."
    (:args (observation fresh-fixture-result))
    (:returns (plist (:required (:schema-version (member 1))
                                (:record-kind (member :evidence-summary))
                                (:assessment (member :not-assessed))
                                (:scope (member :single-call))
                                (:execution-status fixture-verdict))))
    (:post (let ((dimension (find :checked-trials (getf result :dimensions)
                                 :key (lambda (entry) (getf entry :kind)))))
             (and (eq (fixture-status observation) (getf result :execution-status))
                  (eq :collected (getf dimension :availability))
                  (eq :single-call (getf dimension :unit))
                  (eql (fixture-checked-count observation) (getf dimension :value))))))
  (defgenerator evidence-policy-generator ()
    (case (random 5)
      (0 (when (zerop (random 2))
           '(:policy-version 1 :requirements #((:kind :min-checked-trials :count 3)))))
      (1 '(:policy-version 1 :requirements ((:kind :min-checked-trials :count 0))))
      (2 '(:policy-version 1 :requirements ((:kind :min-checked-trials :count 1))))
      (otherwise (list :requirements (list (list :count (+ 2 (random 10))
                                                  :kind :min-checked-trials))
                       :policy-version 1))))
  (defspec evidence-policy-input
    (or null
        (plist (:required (:policy-version t)
                          (:requirements
                           (or null (tuple (plist (:required (:kind t) (:count t))
                                                   (:closed t))))))
               (:closed t)))
    (:generator evidence-policy-generator))
  (defspec threshold-assessment-data
    (plist (:required (:schema-version (member 1)) (:record-kind (member :evidence-assessment))
                      (:execution-status fixture-verdict) (:scope (member :single-call))
                      (:policy list) (:checks list) (:assessment (member :satisfied :insufficient))
                      (:gaps list) (:unknowns null))))
  (defspec-function cl-spec:assess-evidence
    "Check one minimum-trial threshold against a direct fixture's saved verdict.
The input also covers empty policies, empty requirements and malformed versions, kinds or counts."
    (:args (observation fresh-fixture-result) (policy evidence-policy-input))
    (:cases
     (:valid (:when (let ((count (checked-trial-threshold policy)))
                      (and count (<= count (fixture-checked-count observation)))))
             (:returns threshold-assessment-data)
             (:post (fixture-threshold-assessment-p result observation policy)))
     (:short (:when (let ((count (checked-trial-threshold policy)))
                      (and count (> count (fixture-checked-count observation)))))
             (:returns threshold-assessment-data)
             (:post (fixture-threshold-assessment-p result observation policy)))
     (:invalid (:when (null (checked-trial-threshold policy)))
               (:signals (and (type cl-spec:invalid-evidence-policy)
                              (satisfies invalid-policy-condition-p)))))))

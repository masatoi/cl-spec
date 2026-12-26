;;;; src/mutation-evidence.lisp

(defpackage #:cl-spec/src/mutation-evidence
  (:use #:cl)
  (:import-from #:cl-spec/main
                #:trial-observation-status #:trial-observation-signature
                #:trial-observation-arguments #:trial-observation-arguments-mutated-p
                #:trial-observation-case #:trial-observation-reason
                #:trial-observation-outcome #:trial-observation-explanation)
  (:import-from #:cl-spec/src/execution #:same-value-p)
  (:export #:scalar-p #:signature-equal-p #:evidence #:witness-data
           #:passing-verdict #:failure-verdict
           #:baseline-problem #:matching-calls-p #:verdict-counts))

(in-package #:cl-spec/src/mutation-evidence)

(defun scalar-p (value)
  "Recognize immutable values compared with EQL in mutation evaluations."
  (typep value '(or number symbol character)))

(defun signature-equal-p (left right)
  "Ignore cons sharing introduced by compilation and compare copied arrays by value."
  (tree-equal left right
              :test (lambda (a b)
                      (or (eql a b) (and (arrayp a) (arrayp b) (same-value-p a b))))))

(defun diagnostic-problem (observation)
  "Separate checker errors from unclassified shapes. Allow only flat, known mismatches."
  (labels ((callback-error-p (entry)
             (or (member (getf entry :kind) '(:predicate-errored :reader-errored))
                 (loop for key in '(:errors :branches :conjuncts)
                       thereis (some #'callback-error-p (getf entry key)))))
           (simple-p (entry)
             (and (member (getf entry :kind)
                          '(:not-member :type-failed :predicate-failed :out-of-range
                            :missing-values :extra-values :not-an-instance :negation-failed))
                  (not (or (getf entry :errors) (getf entry :branches)
                           (getf entry :conjuncts))))))
    (let ((errors (getf (trial-observation-explanation observation) :errors)))
      (cond ((some #'callback-error-p errors) :checker-error)
            ((and errors (every #'simple-p errors)) nil)
            (t :unsupported-diagnostic)))))

(defun scalar-outcome (outcome)
  "Retain returned scalar values or the type of a signal, dropping rendered messages."
  (when (consp outcome)
    (case (getf outcome :kind)
      (:returned (when (every #'scalar-p (getf outcome :values)) outcome))
      (:signaled (list :kind :signaled :condition-type (getf outcome :condition-type))))))

(defun evidence (observation)
  "Keep the original arguments, exact clause and outcome of one observed call."
  (when observation
    (let* ((reason (trial-observation-reason observation))
           (args (trial-observation-arguments observation))
           (outcome (scalar-outcome (trial-observation-outcome observation)))
           (problem
             (cond
               ((or (trial-observation-arguments-mutated-p observation)
                    (not (every #'scalar-p args)))
                :unsupported-input)
               ((not outcome) :unavailable-outcome)
               ((member reason '(:condition-spec :return-spec))
                (diagnostic-problem observation)))))
      (list :arguments args :status (trial-observation-status observation)
            :reason reason :case (trial-observation-case observation)
            :signature (trial-observation-signature observation)
            :outcome outcome :problem problem))))

(defun witness-data (arguments reference candidate)
  "Keep the observed difference independently of any contract violation."
  (let ((a (getf reference :outcome)) (b (getf candidate :outcome)))
    (list :arguments arguments :reference a :candidate b
          :different (and (eq :passed (getf reference :status))
                          (not (getf reference :problem)) (not (getf candidate :problem))
                          a b (not (equal a b))))))

(defun passing-verdict (role witness)
  "Distinguish an observed miss from an implementation with no demonstrated difference."
  (cond ((not (eq role :mutant)) '(:verdict :accepted))
        ((getf witness :different) '(:verdict :missed))
        (t '(:verdict :inconclusive :problem :unconfirmed-witness))))

(defun failure-verdict (observation role expected recheck)
  "Retest a matching violation on both implementations using the original raw arguments."
  (let ((status (getf observation :status))
        (reason (getf observation :reason))
        (signature (getf observation :signature)))
    (cond
      ((getf observation :problem)
       (list :verdict :inconclusive :problem (getf observation :problem)))
      ((eq role :reference) '(:verdict :inconclusive :problem :reference))
      ((and (eq role :alternative)
            (or (eq status :failed) (member reason '(:condition :condition-spec))))
       '(:verdict :false-rejection))
      ((and (eq status :error) (member reason '(:condition :condition-spec)))
       '(:verdict :investigate :problem :unexpected-condition))
      ((not (eq status :failed)) '(:verdict :inconclusive :problem :unchecked))
      ((not (signature-equal-p expected signature))
       '(:verdict :investigate :problem :unexpected-clause))
      (t
       (multiple-value-bind (ref retry) (funcall recheck (getf observation :arguments))
         (append
          (cond
            ((or (not (eq :passed (getf ref :status))) (getf ref :problem))
             '(:verdict :inconclusive :problem :reference))
            ((getf retry :problem) (list :verdict :inconclusive :problem (getf retry :problem)))
            ((and (eq :failed (getf retry :status))
                  (signature-equal-p signature (getf retry :signature))
                  (eq reason (getf retry :reason))
                  (eq (getf observation :case) (getf retry :case)))
             '(:verdict :detected))
            (t '(:verdict :investigate :problem :not-reproduced)))
          (list :recheck (list :reference ref :candidate retry))))))))

(defun baseline-problem (run inputs trials minimum expected expected-p)
  "Require all ordinary checks and every requested trial to be accounted for."
  (let ((checked (getf run :checked)) (rejected (getf run :rejected)))
    (cond ((getf run :problem) (getf run :problem))
          ((not (eq :passed (getf run :status))) :reference)
          ((or (not checked) (not rejected) (/= (length inputs) checked)
               (/= trials (+ checked rejected))) :incomplete-evidence)
          ((< checked minimum) :insufficient-checks)
          ((and expected-p (not (equal inputs expected))) :input-mismatch))))

(defun matching-calls-p (run calls inputs)
  "Check complete passed runs or the ordinary prefix before shrinking."
  (let ((checked (getf run :checked))
        (original (getf run :original)))
    (case (getf run :status)
      (:passed (and (= checked (length inputs)) (equal calls inputs)))
      (:failed
       (and original (plusp checked) (<= checked (length calls))
            (<= checked (length inputs))
            (equal (subseq calls 0 checked) (subseq inputs 0 checked))
            (equal (getf original :arguments) (nth (1- checked) inputs))))
      (:error
       ;; A signalling trial can reach the target without contributing a check.
       (and original (< checked (length inputs)) (< checked (length calls))
            (equal (subseq calls 0 (1+ checked)) (subseq inputs 0 (1+ checked)))
            (equal (getf original :arguments) (nth checked inputs)))))))

(defun verdict-counts (rows columns)
  "Count every verdict, including excluded and inconclusive implementations, per column."
  (loop for mode in columns
        append (list mode
                     (loop for key in '(:accepted :detected :missed :false-rejection
                                        :investigate :inconclusive :excluded)
                           append (list key (count key rows :key
                                                   (lambda (row)
                                                     (getf (getf row mode) :verdict))))))))

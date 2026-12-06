;;;; src/description/outline.lisp
;;;;
;;;; The presentation tree behind the human-readable DESCRIBE-* views, and its
;;;; plain-text renderer.  An outline is not a semantic representation: it is
;;;; built only from the structured data the introspection, requirement and
;;;; evidence APIs already return, and it holds headings, labelled lines and
;;;; typed inline values.  Keeping the values typed (a form, a name, a status)
;;;; rather than pre-printed is what lets a second renderer, such as Markdown,
;;;; reuse the same outline.
;;;;
;;;;   (:section (INLINE...) NODE...)   a heading and its children
;;;;   (:field (INLINE...) INLINE...)   a labelled line
;;;;   (:line INLINE...)                an unlabelled line
;;;;
;;;;   INLINE = string | (:form FORM) | (:name SYMBOL QUALIFIED-P)
;;;;          | (:status DOMAIN KEYWORD) | (:absent STRING)

(defpackage #:cl-spec/src/description/outline
  (:use #:cl)
  (:import-from #:cl-spec/src/description/status #:status-gloss)
  (:import-from #:cl-spec/src/utils/printing #:abbreviate-for-print)
  (:export #:outline-section #:outline-field #:outline-line
           #:as-form #:as-name #:as-status #:as-absent
           #:render-outline-text #:call-with-description-printing))

(in-package #:cl-spec/src/description/outline)

(defconstant +line-width+ 100
  "The column the renderer keeps a pretty-printed form within.")

(defconstant +label-width-limit+ 24
  "The widest label that still sets the value column of its sibling fields.")

(defconstant +unshared-print-limit+ 2000
  "The most objects a form may print as before its shared structure keeps labels.")

;;; Construction

(defun inline-list (title)
  "Return TITLE as a list of inlines; a string or single inline becomes a list."
  (if (and (consp title) (not (keywordp (first title))))
      title
      (list title)))

(defun flatten-nodes (children)
  "Return the nodes in CHILDREN in order.  NIL is dropped and a list that is not
itself a node is spliced at any depth, so a builder can return zero, one or
several nodes, or a list mixing them."
  (loop for child in children
        when child
          if (keywordp (first child))
            collect child
          else
            append (flatten-nodes child)))

(defun outline-section (title &rest children)
  "Return a section headed by TITLE with CHILDREN, flattened by FLATTEN-NODES."
  (list* :section (inline-list title) (flatten-nodes children)))

(defun outline-field (label &rest inlines)
  "Return a line whose LABEL sets a value column shared with its sibling fields."
  (list* :field (inline-list label) (remove nil inlines)))

(defun outline-line (&rest inlines)
  "Return an unlabelled line."
  (list* :line (remove nil inlines)))

(defun as-form (form)
  "An inline printed as Lisp data."
  (list :form form))

(defun as-name (symbol &optional qualified-p)
  "An inline naming SYMBOL, package-qualified when QUALIFIED-P."
  (list :name symbol qualified-p))

(defun as-status (domain status)
  "An inline printing STATUS itself followed by its gloss in DOMAIN."
  (list :status domain status))

(defun as-absent (text)
  "An inline stating that something is absent, unknown or not shown."
  (list :absent text))

;;; Printing environment

(defun call-with-description-printing (package function)
  "Call FUNCTION with fixed printer settings and *PACKAGE* bound to PACKAGE.

The settings do not depend on the caller's, so the same definition always prints
the same text.  Forms are printed relative to PACKAGE, the home package of the
described definition, so they read as they were written in its source."
  (with-standard-io-syntax
    (let ((*package* (or package (find-package '#:common-lisp-user)))
          (*print-readably* nil)
          (*print-case* :downcase)
          (*print-pretty* t)
          (*print-circle* t)
          (*print-right-margin* +line-width+)
          (*print-length* 50)
          (*print-level* 12))
      (funcall function))))

;;; Text rendering

(defun clean-text (string)
  "Replace control characters other than newline, so a saved string cannot
forge a line of the report."
  (substitute-if #\Space
                 (lambda (char)
                   (let ((code (char-code char)))
                     (and (not (char= char #\Newline))
                          (or (< code 32) (member code '(127 133 8232 8233))))))
                 string))

(defun qualified-name (symbol)
  "Print SYMBOL with its package prefix whatever the current package."
  (let ((*package* (find-package '#:keyword)))
    (prin1-to-string symbol)))

(defun prints-small-without-labels-p (object &optional (limit +unshared-print-limit+))
  "True when OBJECT is acyclic and prints as at most LIMIT objects without labels.

Without *PRINT-CIRCLE* the printer writes a shared substructure once for every
reference to it, so a form that is small in memory can print as a huge string.
The size counted here is that printed size, in which every cons, vector and atom
written counts as one, so sharing inflates it whatever the structure holding it.
Each distinct cons or vector is walked once and its expanded size memoized, and
the walk stops as soon as it meets a cycle, has visited LIMIT distinct conses and
vectors, or the expanded size passes LIMIT.  Its stack depth is bounded by LIMIT
too.  A form holding a multidimensional array is not estimated and keeps its
labels."
  (let ((sizes (make-hash-table :test #'eq))
        (visited 0))
    (labels ((give-up () (return-from prints-small-without-labels-p nil))
             (size (node)
               (cond
                 ((or (consp node) (and (vectorp node) (not (stringp node))))
                  (multiple-value-bind (known present) (gethash node sizes)
                    (cond
                      ((eq known :open) (give-up))
                      (present known)
                      (t
                       (when (> (incf visited) limit) (give-up))
                       (setf (gethash node sizes) :open)
                       (let ((total (if (consp node)
                                        (+ 1 (size (car node)) (size (cdr node)))
                                        (let ((sum 1))
                                          (loop for element across node
                                                do (incf sum (size element))
                                                   (when (> sum limit) (give-up)))
                                          sum))))
                         (when (> total limit) (give-up))
                         (setf (gethash node sizes) total))))))
                 ;; The printer writes a multidimensional array's elements too.
                 ;; Their printed size is not estimated: such a form keeps labels.
                 ((and (arrayp node) (not (vectorp node))) (give-up))
                 (t 1))))
      (size object)
      t)))

(defun form-text (form column)
  "Print FORM to fit within the line from COLUMN.

A source form that merely shares a tail, as a macro expansion or a copy may,
prints as it was written rather than with #N= labels a reader has to resolve.
Labels stay on when FORM contains a cycle, or when writing every shared
reference out would print more than +UNSHARED-PRINT-LIMIT+ objects."
  (let* ((printed (abbreviate-for-print form))
         (*print-right-margin* (max 40 (- +line-width+ column)))
         (*print-circle* (not (prints-small-without-labels-p printed))))
    (prin1-to-string printed)))

(defun inline-text (inline column)
  "Return the text of INLINE when it starts at COLUMN."
  (cond
    ((stringp inline) (clean-text inline))
    (t
     (ecase (first inline)
       (:form (form-text (second inline) column))
       (:name (if (third inline)
                  (qualified-name (second inline))
                  (prin1-to-string (second inline))))
       (:status (destructuring-bind (domain status) (rest inline)
                  (let ((gloss (status-gloss domain status)))
                    (format nil "~S [~A]" status
                            (or gloss "unrecognized status")))))
       (:absent (clean-text (second inline)))))))

(defun split-lines (text)
  "Split TEXT at newlines."
  (loop for start = 0 then (1+ end)
        for end = (position #\Newline text :start start)
        collect (subseq text start end)
        while end))

(defun write-inlines (inlines column stream)
  "Write INLINES separated by spaces, starting at COLUMN, then a newline.
Continuation lines of a multi-line inline are indented to where it started."
  (let ((current column))
    (loop for inline in inlines
          for first = t then nil
          do (unless first
               (write-char #\Space stream)
               (incf current))
             (let ((lines (split-lines (inline-text inline current))))
               (write-string (first lines) stream)
               (dolist (line (rest lines))
                 (terpri stream)
                 (dotimes (i current) (write-char #\Space stream))
                 (write-string line stream))
               (incf current (length (car (last lines)))))))
  (terpri stream))

(defun label-text (label)
  "Return the one-line text of a field LABEL."
  (substitute #\Space #\Newline
              (format nil "~{~A~^ ~}" (mapcar (lambda (inline) (inline-text inline 0)) label))))

(defun label-width (children)
  "Return the value column offset shared by the fields among CHILDREN."
  (loop for child in children
        when (eq :field (first child))
          maximize (min +label-width-limit+ (length (label-text (second child))))))

(defun render-node (node depth width stream)
  "Write NODE at DEPTH.  WIDTH is the label width of NODE's sibling fields."
  (let ((indent (* 2 depth)))
    (dotimes (i indent) (write-char #\Space stream))
    (ecase (first node)
      (:section
       (write-inlines (second node) indent stream)
       (let ((children (cddr node)))
         ;; At the top level a blank line sets each section apart from what
         ;; precedes and follows it.
         (loop with child-width = (label-width children)
               for previous = nil then child
               for child in children
               do (when (and (= depth 0) previous
                             (or (eq :section (first child)) (eq :section (first previous))))
                    (terpri stream))
                  (render-node child (1+ depth) child-width stream))))
      (:field
       (let* ((label (label-text (second node)))
              (pad (max 0 (- width (length label)))))
         (write-string label stream)
         (dotimes (i (+ 2 pad)) (write-char #\Space stream))
         (if (cddr node)
             (write-inlines (cddr node) (+ indent (length label) pad 2) stream)
             (terpri stream))))
      (:line
       (write-inlines (rest node) indent stream)))))

(defun render-outline-text (outline stream)
  "Write OUTLINE as indented plain text to STREAM.
Call it inside CALL-WITH-DESCRIPTION-PRINTING so forms print deterministically."
  (render-node outline 0 0 stream)
  nil)

;;;; src/description/markdown.lisp

(defpackage #:cl-spec/src/description/markdown
  (:use #:cl)
  (:import-from #:cl-spec/src/description/outline
                #:as-absent
                #:as-form
                #:call-with-description-printing)
  (:import-from #:cl-spec/src/description/status #:status-gloss)
  (:import-from #:cl-spec/src/schema #:canonical-digest)
  (:export #:as-anchor #:as-reference #:catalog-anchor #:catalog-form #:render-outline-markdown))

(in-package #:cl-spec/src/description/markdown)

(defconstant +form-visit-limit+ 2048)
(defconstant +form-depth-limit+ 48)
(defconstant +form-array-limit+ 1024)
(defconstant +form-literal-limit+ 4096)
(defconstant +form-output-limit+ 32768)
(defconstant +inline-form-width+ 80)

(defconstant +direct-anchor-input-limit+ 128)

(defconstant +catalog-anchor-limit+ 1024)

(defconstant +form-output-omission+ :output-size)

(defun form-omission-text (reason)
  "Describe why a form was left out of the catalog."
  (ecase reason
    (:unsupported "Form omitted because it contains an unsupported value")
    (:string-length "Form omitted due to the string length limit")
    (:array-size "Form omitted due to the array size limit")
    (:nesting-depth "Form omitted due to the nesting depth limit")
    (:traversal "Form omitted due to the traversal limit")
    (:literal-size "Form omitted due to the literal size limit")
    (:output-size "Form omitted due to the output size limit")))

(defun array-layout-size (array)
  "Count ARRAY's element and slice positions, or return NIL above the limit.
A zero final dimension does not erase the preceding slices from the printer's
work, even if ARRAY-TOTAL-SIZE is zero."
  (when (<= (array-total-size array) +form-array-limit+)
    (loop with slices = 1
          with positions = 1
          for dimension in (array-dimensions array)
          do (setf slices (* slices dimension))
             (incf positions slices)
             (when (> positions +form-array-limit+)
               (return nil))
          finally (return positions))))

(defun explicit-array-notation-p (array)
  "True when ordinary array notation would lose shape, type or backing elements."
  (let ((rank (array-rank array))
        (element-type (array-element-type array)))
    (cond
      ((array-has-fill-pointer-p array) t)
      ((stringp array) (not (equal element-type (array-element-type ""))))
      (t
       (or (and (> rank 1) (zerop (array-total-size array)))
           (and (not (eq element-type t))
                (not (and (= rank 1) (eq element-type 'bit)))))))))

(defun array-display-metadata (array)
  "Return the metadata printed alongside an explicit ARRAY literal."
  (list* :dimensions (array-dimensions array)
         :element-type (array-element-type array)
         (when (array-has-fill-pointer-p array)
           (list :fill-pointer (fill-pointer array)))))

(defun form-omission (value)
  "Return a reason to omit VALUE, or NIL for bounded ordinary Lisp data."
  (let ((seen (make-hash-table :test #'eq))
        (visits 0)
        (output-size 0))
    (labels ((omit (reason) (return-from form-omission reason))
             (charge (size)
               (when (> (incf output-size size) +form-output-limit+)
                 (omit +form-output-omission+)))
             (identifier-size (identifier)
               (let ((size (length identifier)))
                 (when (> size +form-literal-limit+)
                   (omit :literal-size))
                 size))
             (integer-size (integer)
               (let ((bits (integer-length integer)))
                 (when (> bits +form-literal-limit+)
                   (omit :literal-size))
                 ;; An integer needs no more decimal digits than binary digits.
                 (1+ bits)))
             (number-size (number)
               (etypecase number
                 (integer (integer-size number))
                 (ratio (+ 1 (integer-size (numerator number))
                           (integer-size (denominator number))))
                 (float 128)
                 (complex (+ 4 (number-size (realpart number))
                             (number-size (imagpart number))))))
             (walk (node depth)
               (when (> (incf visits) +form-visit-limit+)
                 (omit :traversal))
               (when (> depth +form-depth-limit+)
                 (omit :nesting-depth))
               ;; Account for separators and possible circularity labels.
               (charge 12)
               (typecase node
                 (symbol
                  (let ((package (symbol-package node)))
                    (charge (* 2 (+ (identifier-size (symbol-name node))
                                    (if package
                                        (identifier-size (package-name package))
                                        0))))))
                 (character (charge 16))
                 (number (charge (number-size node)))
                 (cons
                  (unless (gethash node seen)
                    (setf (gethash node seen) t)
                    (walk (car node) (1+ depth))
                    (let ((tail (cdr node)))
                      (walk tail (if (consp tail) depth (1+ depth))))))
                 (array
                  (unless (gethash node seen)
                    (setf (gethash node seen) t)
                    (let ((string-p (stringp node))
                          (element-depth (+ depth (max 1 (array-rank node)))))
                      (if string-p
                          (let ((size (array-total-size node)))
                            (when (> size +form-literal-limit+)
                              (omit :string-length))
                            (charge (* 2 size)))
                          (let ((positions (array-layout-size node)))
                            (when (> element-depth +form-depth-limit+)
                              (omit :nesting-depth))
                            (unless positions
                              (omit :array-size))
                            (charge (* 3 positions))))
                      (when (explicit-array-notation-p node)
                        (charge 24) ; Array and element delimiters.
                        (walk (array-display-metadata node) (1+ depth)))
                      (unless string-p
                        (dotimes (index (array-total-size node))
                          (walk (row-major-aref node index) element-depth))))))
                 (otherwise (omit :unsupported)))))
      (walk value 0)
      nil)))

(defun copy-form-data (value)
  "Detach a checked VALUE while preserving cycles and shared containers."
  (let ((copies (make-hash-table :test #'eq)))
    (labels ((copy-node (node)
               (or (gethash node copies)
                   (typecase node
                     (cons
                      (let ((copy (cons nil nil)))
                        (setf (gethash node copies) copy
                              (car copy) (copy-node (car node))
                              (cdr copy) (copy-node (cdr node)))
                        copy))
                     (array
                      (let ((copy (make-array (array-dimensions node)
                                              :element-type (array-element-type node)
                                              :fill-pointer (and (array-has-fill-pointer-p node)
                                                                 (fill-pointer node)))))
                        (setf (gethash node copies) copy)
                        (dotimes (index (array-total-size node))
                          (setf (row-major-aref copy index)
                                (copy-node (row-major-aref node index))))
                        copy))
                     (otherwise node)))))
      (copy-node value))))

(defun catalog-form (value)
  "Return VALUE as a detached, bounded form inline or an inline omission reason."
  (let ((reason (form-omission value)))
    (if reason
        (as-absent (form-omission-text reason))
        (as-form (copy-form-data value)))))

(defun as-reference (kind name)
  "Return a typed reference to NAME in the catalog's KIND section."
  (list :reference kind name))

(defun as-anchor (kind name)
  "Return the anchor marker for the section heading for KIND and NAME."
  (list :anchor kind name))

(defun write-encoded-name (name stream)
  "Write NAME as hyphen-delimited hexadecimal character codes."
  (loop for char across name
        for first-p = t then nil
        do (unless first-p
             (write-char #\- stream))
           (format stream "~(~X~)" (char-code char))))

(defun catalog-anchor (kind name)
  "Return a bounded stable ID for KIND and NAME when their identity can be encoded."
  (let ((package (symbol-package name)))
    (when package
      (let ((package-name (package-name package))
            (kind-name (symbol-name kind))
            (name (symbol-name name)))
        (if (<= (+ (length kind-name) (length package-name) (length name))
                +direct-anchor-input-limit+)
            (with-output-to-string (stream)
              (write-string "cl-spec-" stream)
              (write-encoded-name kind-name stream)
              (write-string "--" stream)
              (write-encoded-name package-name stream)
              (write-string "--" stream)
              (write-encoded-name name stream))
            (let ((digest (canonical-digest (list kind package-name name) :fnv1a64-v2)))
              (when digest
                (concatenate 'string "cl-spec-h2-" (subseq digest (1+ (position #\: digest)))))))))))

(defun safe-anchor-p (anchor)
  "True if ANCHOR can be used verbatim as a Markdown link fragment."
  (and (stringp anchor)
       (<= 1 (length anchor) +catalog-anchor-limit+)
       (every (lambda (char)
                (or (char<= #\a char #\z)
                    (char<= #\A char #\Z)
                    (char<= #\0 char #\9)
                    (char= char #\-)))
              anchor)))

(defun line-control-p (char)
  "True for a control character or a Unicode line or paragraph separator."
  (let ((code (char-code char)))
    (or (< code 32) (<= 127 code 159) (member code '(8232 8233)))))

(defun escape-display-controls (text &optional preserve-newlines-p (leading-spaces 0))
  "Show unsafe controls and LEADING-SPACES initial spaces, returning an escape flag."
  (flet ((escape-p (char)
           (and (line-control-p char)
                (not (and preserve-newlines-p (char= char #\Newline))))))
    (if (or (plusp leading-spaces) (some #'escape-p text))
        (values (with-output-to-string (stream)
                  (loop for char across text
                        for index from 0
                        do (cond
                             ((or (< index leading-spaces) (escape-p char))
                              (format stream "\\u{~4,'0X}" (char-code char)))
                             ((char= char #\\) (write-string "\\\\" stream))
                             (t (write-char char stream)))))
                t)
        (values text nil))))

(defun write-markdown-text (text stream)
  "Write TEXT as one line of Markdown prose with leading spaces and controls visible."
  (let ((leading-spaces (or (position-if-not (lambda (char) (char= char #\Space)) text)
                            (length text))))
    (multiple-value-bind (display escaped-p) (escape-display-controls text nil leading-spaces)
      (loop for char across display
            do (when (or (char= char (code-char 96)) (find char "\\*_{}[]<>()#+-.!|~&="))
                 (write-char #\\ stream))
               (write-char char stream))
      (when escaped-p
        (write-string (if (plusp leading-spaces)
                          " (display escapes applied)"
                          " (control characters escaped)")
                      stream)))))

(defun backtick-fence (text minimum)
  "Return a fence at least MINIMUM ticks long and longer than any run in TEXT."
  (let ((longest 0)
        (run 0))
    (loop for char across text
          do (if (char= char (code-char 96))
                 (setf longest (max longest (incf run)))
                 (setf run 0)))
    (make-string (max minimum (1+ longest)) :initial-element (code-char 96))))

(defun write-code-span (text stream &optional escaped-p)
  "Write a literal inline code span and indicate any display escapes."
  (let ((fence (backtick-fence text 1))
        (pad (and (plusp (length text))
                  (or (find (char text 0) (list #\Space (code-char 96)))
                      (find (char text (1- (length text))) (list #\Space (code-char 96)))))))
    (write-string fence stream)
    (when pad (write-char #\Space stream))
    (write-string text stream)
    (when pad (write-char #\Space stream))
    (write-string fence stream)
    (when escaped-p
      (write-string " (control characters escaped)" stream))))

(defun pprint-explicit-array (stream array)
  "Display ARRAY's metadata and every element in row-major order."
  (format stream "#<array~{ ~S ~S~} :elements " (array-display-metadata array))
  (if (stringp array)
      (progn
        (write-char #\" stream)
        (dotimes (index (array-total-size array))
          (let ((char (row-major-aref array index)))
            (when (find char '(#\" #\\))
              (write-char #\\ stream))
            (write-char char stream)))
        (write-char #\" stream))
      (pprint-logical-block (stream nil :prefix "(" :suffix ")")
        (dotimes (index (array-total-size array))
          (unless (zerop index)
            (write-char #\Space stream)
            (pprint-newline :fill stream))
          (write (row-major-aref array index) :stream stream))))
  (write-char #\> stream))

(defparameter *catalog-pprint-dispatch*
  (let ((dispatch (copy-pprint-dispatch nil)))
    (set-pprint-dispatch '(and array (satisfies explicit-array-notation-p))
                         #'pprint-explicit-array 0 dispatch)
    dispatch))

(defun form-code (form &key inline)
  "Return Lisp display code, any omission reason and whether controls were escaped."
  ;; A caller can build an outline with AS-FORM without going through CATALOG-FORM.
  (let ((reason (form-omission form)))
    (when reason
      (return-from form-code (values nil (form-omission-text reason)))))
  (let ((code (let ((*print-length* nil)
                    (*print-level* nil)
                    (*print-pprint-dispatch* *catalog-pprint-dispatch*))
                (prin1-to-string form))))
    (multiple-value-bind (display escaped-p) (escape-display-controls code (not inline))
      (if (<= (length display) +form-output-limit+)
          (values display nil escaped-p)
          (values nil (form-omission-text +form-output-omission+))))))

(defun symbol-code (symbol qualified-p)
  "Print SYMBOL with optional qualification, or explain a length omission."
  (let ((home (symbol-package symbol)))
    (if (or (> (length (symbol-name symbol)) +form-literal-limit+)
            (and home (> (length (package-name home)) +form-literal-limit+)))
        (let ((digest (canonical-digest symbol :fnv1a64-v2)))
          (if digest
              (format nil "Identifier omitted due to length limit (~A)" digest)
              "Identifier omitted due to length limit"))
        (let ((*package* (if qualified-p (find-package '#:keyword) *package*)))
          (prin1-to-string symbol)))))

(defun write-symbol-code (symbol qualified-p stream)
  "Write SYMBOL as inline code, with visible escapes for controls."
  (multiple-value-bind (code escaped-p) (escape-display-controls (symbol-code symbol qualified-p))
    (write-code-span code stream escaped-p)))

(defun write-markdown-inline (inline stream link-for)
  "Write INLINE using LINK-FOR to resolve typed references."
  (if (stringp inline)
      (write-markdown-text inline stream)
      (ecase (first inline)
        (:form
         (multiple-value-bind (code omission escaped-p) (form-code (second inline) :inline t)
           (if code
               (write-code-span code stream escaped-p)
               (write-markdown-text omission stream))))
        (:name (write-symbol-code (second inline) (third inline) stream))
        (:status
         (destructuring-bind (domain status) (rest inline)
           (write-symbol-code status nil stream)
           (write-string " \\[" stream)
           (write-markdown-text (or (status-gloss domain status) "unrecognized status") stream)
           (write-string "\\]" stream)))
        (:absent (write-markdown-text (second inline) stream))
        (:reference
         (destructuring-bind (kind name) (rest inline)
           (let* ((anchor (and link-for (funcall link-for kind name)))
                  (link-p (safe-anchor-p anchor)))
             (when link-p
               (write-char #\[ stream))
             (write-symbol-code name t stream)
             (when link-p
               (format stream "](#~A)" anchor))))))))

(defun write-markdown-inlines (inlines stream link-for)
  "Write INLINES separated by a single space."
  (loop for inline in inlines
        for first-p = t then nil
        do (unless first-p
             (write-char #\Space stream))
           (write-markdown-inline inline stream link-for)))

(defun block-code-p (code)
  "True if CODE would benefit from a fenced block in a Markdown body."
  (or (> (length code) +inline-form-width+)
      (find #\Newline code)
      (find #\Return code)))

(defun write-code-block (code indent stream)
  "Write CODE in a Lisp fence with INDENT at the start of every line."
  (let ((fence (backtick-fence code 3)))
    (format stream "~A~Alisp~%" indent fence)
    (loop for start = 0 then next
          for end = (position-if (lambda (char) (find char '(#\Newline #\Return)))
                                 code :start start)
          for next = (when end
                       (if (and (char= (char code end) #\Return)
                                (< (1+ end) (length code))
                                (char= (char code (1+ end)) #\Newline))
                           (+ end 2)
                           (1+ end)))
          do (write-string indent stream)
             (write-string code stream :start start :end next)
             (unless next (terpri stream))
          while next)
    (format stream "~A~A~%~%" indent fence)))

(defun write-markdown-body (inlines stream link-for &optional label)
  "Write INLINES as a paragraph, or as a bulleted field with LABEL."
  (let ((indent (if label "  " ""))
        (active-p (not (null label))))
    (when label
      (write-string "- **" stream)
      (write-markdown-inlines label stream link-for)
      (write-string ":**" stream))
    (dolist (inline inlines)
      (multiple-value-bind (code omission escaped-p)
          (when (and (consp inline) (eq (first inline) :form))
            (form-code (second inline)))
        (cond
          ((and code (block-code-p code))
           (when active-p
             (terpri stream)
             (terpri stream))
           (when escaped-p
             (format stream "~AControl characters escaped.~%~%" indent))
           (write-code-block code indent stream)
           (setf active-p nil))
          (t
           (if active-p
               (write-char #\Space stream)
               (write-string indent stream))
           (cond
             (code (write-code-span code stream escaped-p))
             (omission (write-markdown-text omission stream))
             (t (write-markdown-inline inline stream link-for)))
           (setf active-p t)))))
    (when active-p
      (terpri stream)
      (terpri stream))))

(defun anchor-inline-p (inline)
  "True for the anchor marker in a section title."
  (and (consp inline) (eq (first inline) :anchor)))

(defun write-markdown-node (node stream depth link-for)
  "Write NODE with its headings at DEPTH and resolved links."
  (ecase (first node)
    (:section
     (let ((title (second node)))
       (dolist (inline title)
         (when (anchor-inline-p inline)
           (destructuring-bind (kind name) (rest inline)
             (let ((anchor (if link-for
                               (funcall link-for kind name)
                               (catalog-anchor kind name))))
               (when (safe-anchor-p anchor)
                 (format stream "<a name=\"~A\"></a>~%~%" anchor))))))
       (format stream "~A " (make-string (min depth 6) :initial-element #\#))
       (write-markdown-inlines (remove-if #'anchor-inline-p title) stream link-for)
       (terpri stream)
       (terpri stream))
     (dolist (child (cddr node))
       (write-markdown-node child stream (1+ depth) link-for)))
    (:field (write-markdown-body (cddr node) stream link-for (second node)))
    (:line (write-markdown-body (rest node) stream link-for))))

(defun render-outline-markdown (outline stream &key (depth 1) link-for package)
  "Write OUTLINE to STREAM in fixed Markdown syntax and return NIL.

LINK-FOR is called with a reference's kind and name and may return a catalog
anchor ID. A reference whose anchor is unavailable prints its qualified name.
PACKAGE is the context for printing Lisp forms."
  (call-with-description-printing
   package (lambda () (write-markdown-node outline stream depth link-for)))
  nil)

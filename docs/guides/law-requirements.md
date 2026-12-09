# Law requirements and saved evidence

Use ordinary Common Lisp functions to express a reusable relation. Register
its identity and scope when a tool needs to discover what a target is required
to check. An obligation connects explicitly to one existing property or
Function Spec. The requirement report describes declared correspondence,
observed execution, policy sufficiency and declaration freshness separately.

## Start with the payment example

```lisp
(asdf:load-system "cl-spec/examples/payment-requirements")

(defparameter *payments* (cl-spec:make-hash-table-registry))
(cl-spec/examples/payment-requirements:register-payment-requirements! *payments*)

(defparameter *payment* 'cl-spec/examples/payment-laws:execute-payment)
(cl-spec:requirements-data *payment* :registry *payments*)
;; Each of the six obligations has :BINDING-STATUS :MISSING.

(cl-spec/examples/payment-laws:register-example! *payments*)
(defparameter *payment-check*
  (cl-spec:check-requirements *payment* :registry *payments* :seeds '(42)))
(getf *payment-check* :verdict) ; => :SATISFIED

(cl-spec:assess-requirements *payment* :registry *payments*
                            :evidence (getf *payment-check* :evidence))
(cl-spec:list-requirement-targets
 :law-set 'cl-spec/examples/payment-requirements:payment-laws :registry *payments*)
;; The payment, refund, transfer and webhook targets.
```

The [properties](../../examples/payment-laws.lisp) use the existing
`defproperty` API and the optional [Lisp law predicates](../../laws.lisp).
Each stateful trial builds a ledger. Sequential effect idempotency requires
a successful first effect, a duplicate outcome for the second attempt and
equal independently copied snapshots before and after that second attempt.
Snapshots include balances, operation status and applied keys. Failure
neutrality checks a rejected request against the full projection.
Noninterference observes a particular unrelated account. The transition
property checks an explicit reject, apply and repeat sequence. These scopes
describe a bounded in-memory example. Concurrent retries and crash recovery
would be separate obligations with different execution models and evidence.

`cl-spec/laws:deterministic-p` observes each return value before the next
invocation. Its default `equal` comparison snapshots conses, strings and bit
vectors. To compare the contents of a reused numeric vector, pass
`:observe #'copy-seq` and `:test #'equalp`. For a CLOS object or a circular
structure, an observer can project the relevant fields into detached values
that the comparator can handle. Use `:test #'eq` to compare the original
objects by identity.

## Declare a law and bind an obligation

```lisp
(defun canonicalize-label (label)
  (string-upcase (string-trim " " label)))

(cl-spec:defproperty label-canonicalization-is-idempotent
    ((label (member "abc" " ABC " " mixed Case ")))
  (:about canonicalize-label)
  (:trials (:normal 10))
  (cl-spec/laws:idempotent-p #'canonicalize-label label))

(cl-spec:deflaw idempotency
  "A second application preserves the result."
  (:revision 1)
  (:helpers cl-spec/laws:idempotent-p))
(cl-spec:deflaw-set label-laws
  (:law idempotency :domain :sample-labels :observation :result))
(cl-spec:deflaw-set normalization-laws
  (:law-set label-laws))
(cl-spec:defrequirements canonicalize-label
  (:include normalization-laws)
  (:bind (:law idempotency :observation :result :domain :sample-labels)
         (:property label-canonicalization-is-idempotent))
  (:policy (:policy-version 1
            :requirements ((:kind :min-checked-trials :count 10)))))
(cl-spec:check-requirements 'canonicalize-label :seeds '(42))
```

All three macros take literal declaration data and register it in `*registry*`.
Use `(:laws law-a law-b)` to group unscoped obligations in a set.
`(:include set-a set-b)` names law sets. In a `:bind` clause, a bare law name
matches the exact obligation with all five scope fields omitted. Spell out the
law and scope when binding a scoped obligation.

The law name, scope and target form the obligation's identity. Scope accepts
`:parameters`, `:condition`, `:domain`, `:observation` and
`:execution-model`. Values are ordinary finite data made of interned symbols,
strings, rational numbers, characters and conses. Omitted fields are NIL.
Top-level scope fields accept any order. The contents of each field use
structural equality, so authors should use a consistent representation for
unordered parameters. The scope describes how the property was written.
Application arguments, fixtures and observation functions are authored in
the executable specification.

Registration replaces the prior declaration in the same Registry and
namespace. A law and law set can share a symbol because references carry
their kind. Conflicting bindings for one obligation in a single declaration
signal `invalid-argument`. Forward references are allowed. Resolution
diagnoses unknown laws or sets, cycles and bindings that match no obligation.
It retains the set edges and immediate `:from-sets` for each obligation.
This preserves diamond provenance while avoiding one duplicate row per path.
An empty set is valid and produces an explicit `:empty` verdict if it imposes
no obligations.

A binding is `(OBLIGATION (:property NAME))`,
`(OBLIGATION (:function-spec NAME))` or
`(OBLIGATION (:not-applicable "reason"))`. A property's `:about` must name
the target. A Function Spec's binding name must equal the target.
The scope must match exactly. The author vouches for the semantic relation
between that body and the claimed law. For example, a property that always
returns true can satisfy the metadata and trial policy if an author
explicitly binds it.

## Public API

The macros call the corresponding registration functions. Use the functions
for declarations assembled from data or to pass an explicit registry.

| API | Purpose |
|---|---|
| `deflaw name [documentation] (:revision n) [(:helpers name ...)]` | Declare a named law and its revision. |
| `deflaw-set name &body clauses` | Compose scoped laws, unscoped laws and nested law sets. |
| `defrequirements target &body clauses` | Include law sets, bind obligations and optionally declare an evidence policy. |
| `register-law name &key revision description helpers registry` | Store a named law and its positive declared revision. |
| `register-law-set name members &key registry` | Store typed law and law set references. |
| `register-requirements target law-sets &key bindings policy registry` | Declare a target's obligations and version-one evidence policy. |
| `requirements-data target &key registry` | Inspect declarations, edges, scopes, links, definition identity and diagnostics. |
| `list-requirement-targets &key law law-set registry` | List declared targets with optional transitive filters. Both filters, when given, must match. |
| `check-requirements target &key seeds profile trials options registry` | Run distinct bound specs via `check-contracts` and capture evidence. |
| `assess-requirements target &key evidence registry` | Compare saved evidence with current declarations and policy without executing specifications. |

All functions default to `*registry*`. `clear-registry` clears these records
with the existing definitions. Declaration and query records are detached,
version-one Lisp plists. `schema-info` describes the requirement protocol.
The report connects to existing Semantic IR through typed executable
definition names and their `definition-digest`. Inspect those definitions
with `property-data` or `function-spec-data` when a body is needed.
No definition or result schema bump is needed. A cl-mcp client can query the
protocol through its Common Lisp REPL in an image that has loaded the
declarations. The adapter's existing `spec-list` and `spec-symbol` keep their
existing projections.

## Export a Markdown catalog

Use `export-specification` to inspect the registry as Markdown. It returns
a string by default. Pass an output stream to write the document, or use
`:stream t` for standard output.

```lisp
(cl-spec:export-specification :registry *payments*)

(cl-spec:export-specification
 :registry *payments*
 :package :cl-spec/examples/payment-laws
 :include-evidence t
 :evidence (getf *payment-check* :evidence))
```

The package filter uses the home package of each name. Resolution can still
reach definitions from other packages, which are shown by qualified name.
Pass a registry containing the declarations for a system to export that
system as a unit. The contract count uses targets discovered from the registry.
Obligation counts use the target and the full obligation key, including the
law name and scope. The evidence section also shows the verdict for each target
and explains unresolved graphs or unmatched bindings. Current targets without
a Law requirement show the verdict `:not-required`.

The declaration portion is identical with or without evidence. Pass saved
`run-property`, `check-function`, `check-call`, or `check-fixture` results
through `:results`. Pass saved requirement evidence records through
`:evidence`. The catalog runs no checks and does not query a generator
backend. Evidence for removed targets can appear in the history without
increasing the current counts. A registry without Law enumeration can
display the supplied evidence but cannot assess it against current obligations.

Each form is checked before copying. The initial limits are 2,048 traversal
visits, 48 nesting levels, 1,024 array positions, 4,096 characters per
string or identifier component, 4,096 bits per integer, and 32,768 printed
characters per form. A rejected form carries an omission reason. The limits
apply to display, while obligation matching retains the full scope. When
ordinary Lisp array notation would hide information, the catalog shows the
dimensions, element type, any fill pointer, and all elements in row-major
order. String arrays that use this display show their full storage as a quoted
string. The pre-copy limit includes the size of this metadata.
Code and prose show control characters that would be changed by Markdown
rendering as `\u{NNNN}` and mark where escaping was used. Leading spaces in
prose appear as `\u{0020}`. Backslashes are doubled in that notation.
Long names use compact anchors derived from their exact identity, with
suffixes assigned in catalog order if hashes collide. A name beyond the
identifier display limit shows an omission reason and a digest if available.
An identifier beyond the digest budget has no anchor. The evidence section
summarizes failures and omits argument values and recipes.

## Read the report

- `:status` records whether a requirement was declared. A required target's
  `:obligations` record their `:key`, `:law`, `:from-sets`, typed
  `:specification` and `:binding-status`.
- Each assessed row also has a `:status`, such as `:missing-specification`,
  `:target-mismatch`, `:not-applicable`, `:unverified`,
  `:insufficient-evidence`, `:violation`, `:execution-error`,
  `:stale-evidence`, `:evidence-unknown` or `:satisfied`. A required
  declaration with unresolved edges or unused bindings yields
  `:verdict :unsatisfied`. The corresponding facts remain in `:diagnostics`.
- A check retains the original runner output at `:suite` and saves the
  declaration and execution facts in `:evidence`. Pass the evidence list to
  `assess-requirements`. Evidence is trusted application data. Separate
  `run-property`, `check-call` and counterexample artifacts keep their
  existing result formats and do not carry this run's requirement context.
- Policy uses the existing Evidence Sufficiency checks. The suite baseline
  includes at least one checked trial and each declared contract case.
  Reassessment uses the current policy and saved measurements. A required
  obligation can be satisfied by one current passing run with sufficient
  evidence. A current violation or execution error still takes precedence.
  Runs are evaluated independently, with no pooling of trial counts.
  `:suite` separately reports its all-requested-runs verdict.

### Freshness and assurance

`:freshness :declarations-match` means the saved law, reachable set graph,
scoped link, and tracked executable declaration and dependencies match.
A change anywhere in the target's reachable composition conservatively
expires that target's saved obligations. An obligation removed or renamed by
a scope change appears in `:unused-evidence`. With missing digest information
or a Registry write observed during resolution or execution, matching
declaration evidence remains `:unknown`. The default Registry uses a write
counter to detect replacements through registration APIs and calls to
`clear-registry`, even when a callback restores the original declaration.
Direct slot edits can bypass the counter. During a check, keep the Registry
and executable bodies stable.

`:runtime-freshness :unknown` states the boundary of every judgement. Inspect
`:untracked`, `:declared-helpers`, digest omissions, and the existing
evidence subject's optional target-revision label. Function and helper bodies,
closure state, external state and backend identity can change outside a
definition digest. Increment a law's revision when changing its semantics or
shared implementation. A matching digest gives declaration identity within
its stated coverage. Static typing, mathematical proof and finite checks
answer different questions. The report's `:satisfied` verdict means the
declared checks meet the configured finite evidence policy.

[Prior art](../cl-spec-law-prior-art.ja.md) · [Baseline audit](../cl-spec-law-baseline.ja.md) · [Evaluation](../cl-spec-law-evaluation.ja.md)

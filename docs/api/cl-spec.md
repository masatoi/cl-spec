# cl-spec

Semantic IR, validation, structured explain, introspection, registry and the DSL.

System `cl-spec`, 316 exported symbols. Docstrings are reproduced from the source; accessor entries use their class slot's documentation, and a leading summary paragraph is followed by the rest of the docstring verbatim.

## Contents

**Macros**: [`defgenerator`](#defgenerator) · [`deflaw`](#deflaw) · [`deflaw-set`](#deflaw-set) · [`defproperty`](#defproperty) · [`defrequirements`](#defrequirements) · [`defspec`](#defspec) · [`defspec-function`](#defspec-function) · [`defstate-machine`](#defstate-machine) · [`with-deadline-checkpoint`](#with-deadline-checkpoint)

**Functions**: [`assess-evidence`](#assess-evidence) · [`assess-requirements`](#assess-requirements) · [`call-check-data`](#call-check-data) · [`call-check-result-failure-phase`](#call-check-result-failure-phase) · [`call-check-result-status`](#call-check-result-status) · [`capture-error-data`](#capture-error-data) · [`case-selection-error-data`](#case-selection-error-data) · [`check-call`](#check-call) · [`check-contracts`](#check-contracts) · [`check-deadline`](#check-deadline) · [`check-fixture`](#check-fixture) · [`check-function`](#check-function) · [`check-function-with-examples`](#check-function-with-examples) · [`check-requirements`](#check-requirements) · [`check-state-machine`](#check-state-machine) · [`clear-registry`](#clear-registry) · [`compile-explainer`](#compile-explainer) · [`compile-validator`](#compile-validator) · [`counterexample-artifact-data`](#counterexample-artifact-data) · [`coverage-schema`](#coverage-schema) · [`current-generator-backend`](#current-generator-backend) · [`definition-digest`](#definition-digest) · [`definition-metadata`](#definition-metadata) · [`describe-function`](#describe-function) · [`describe-property`](#describe-property) · [`describe-requirements`](#describe-requirements) · [`describe-spec`](#describe-spec) · [`deserialize-counterexample-artifact`](#deserialize-counterexample-artifact) · [`evidence-summary`](#evidence-summary) · [`explain`](#explain) · [`explain-data`](#explain-data) · [`export-specification`](#export-specification) · [`failure-identities-match-p`](#failure-identities-match-p) · [`find-function-spec`](#find-function-spec) · [`find-generator`](#find-generator) · [`find-property`](#find-property) · [`find-spec`](#find-spec) · [`fixture-check-data`](#fixture-check-data) · [`format-check-summary`](#format-check-summary) · [`function-check-result-function`](#function-check-result-function) · [`function-spec-argument-schema`](#function-spec-argument-schema) · [`function-spec-data`](#function-spec-data) · [`generation-budget-exhausted-attempts`](#generation-budget-exhausted-attempts) · [`generation-budget-exhausted-budget`](#generation-budget-exhausted-budget) · [`generation-budget-exhausted-path`](#generation-budget-exhausted-path) · [`generation-budget-exhausted-phase`](#generation-budget-exhausted-phase) · [`generation-budget-exhausted-rejections`](#generation-budget-exhausted-rejections) · [`generator-for`](#generator-for) · [`judge-contract-result`](#judge-contract-result) · [`list-function-specs`](#list-function-specs) · [`list-generators`](#list-generators) · [`list-properties`](#list-properties) · [`list-requirement-targets`](#list-requirement-targets) · [`list-specs`](#list-specs) · [`make-counterexample-artifact`](#make-counterexample-artifact) · [`make-hash-table-registry`](#make-hash-table-registry) · [`make-trial-observation`](#make-trial-observation) · [`normalize-spec-form`](#normalize-spec-form) · [`observation-failure-p`](#observation-failure-p) · [`properties-for`](#properties-for) · [`properties-with-tag`](#properties-with-tag) · [`property-data`](#property-data) · [`property-result-explanation`](#property-result-explanation) · [`property-result-failure-reason`](#property-result-failure-reason) · [`property-result-failure-signature`](#property-result-failure-signature) · [`recheck-counterexample`](#recheck-counterexample) · [`register-function-spec`](#register-function-spec) · [`register-generator`](#register-generator) · [`register-hash-table-state-observer`](#register-hash-table-state-observer) · [`register-law`](#register-law) · [`register-law-set`](#register-law-set) · [`register-property`](#register-property) · [`register-requirements`](#register-requirements) · [`register-spec`](#register-spec) · [`register-state-observer`](#register-state-observer) · [`replay-property`](#replay-property) · [`requirements-data`](#requirements-data) · [`result-data`](#result-data) · [`run-properties`](#run-properties) · [`run-property`](#run-property) · [`sample`](#sample) · [`schema-info`](#schema-info) · [`semantic-data`](#semantic-data) · [`serialize-counterexample-artifact`](#serialize-counterexample-artifact) · [`source-location-file`](#source-location-file) · [`source-location-package`](#source-location-package) · [`spec-data`](#spec-data) · [`state-post-error-data`](#state-post-error-data) · [`tagged-union-branch`](#tagged-union-branch) · [`trial-observation-arguments`](#trial-observation-arguments) · [`trial-observation-arguments-mutated-p`](#trial-observation-arguments-mutated-p) · [`trial-observation-case`](#trial-observation-case) · [`trial-observation-condition`](#trial-observation-condition) · [`trial-observation-condition-report`](#trial-observation-condition-report) · [`trial-observation-explanation`](#trial-observation-explanation) · [`trial-observation-outcome`](#trial-observation-outcome) · [`trial-observation-reason`](#trial-observation-reason) · [`trial-observation-signature`](#trial-observation-signature) · [`trial-observation-state`](#trial-observation-state) · [`trial-observation-status`](#trial-observation-status) · [`trial-observation-value`](#trial-observation-value) · [`validate`](#validate) · [`validp`](#validp)

**Generic functions**: [`backend-capabilities`](#backend-capabilities) · [`backend-default-trials`](#backend-default-trials) · [`compile-generator`](#compile-generator) · [`coverage-data`](#coverage-data) · [`definition-description`](#definition-description) · [`definition-validation-slots`](#definition-validation-slots) · [`evaluate-trial`](#evaluate-trial) · [`function-check-result-budget`](#function-check-result-budget) · [`generate-value`](#generate-value) · [`invalid-coverage-options-reason`](#invalid-coverage-options-reason) · [`invalid-evidence-policy-reason`](#invalid-evidence-policy-reason) · [`observe-trial`](#observe-trial) · [`property-argument-schema`](#property-argument-schema) · [`property-call-arguments-p`](#property-call-arguments-p) · [`property-named-arguments`](#property-named-arguments) · [`property-result-entity-kind`](#property-result-entity-kind) · [`registry-clear`](#registry-clear) · [`registry-find-function-spec`](#registry-find-function-spec) · [`registry-find-generator`](#registry-find-generator) · [`registry-find-property`](#registry-find-property) · [`registry-find-spec`](#registry-find-spec) · [`registry-list-function-specs`](#registry-list-function-specs) · [`registry-list-generators`](#registry-list-generators) · [`registry-list-properties`](#registry-list-properties) · [`registry-list-specs`](#registry-list-specs) · [`registry-properties-for`](#registry-properties-for) · [`registry-properties-with-tag`](#registry-properties-with-tag) · [`registry-register-function-spec`](#registry-register-function-spec) · [`registry-register-generator`](#registry-register-generator) · [`registry-register-property`](#registry-register-property) · [`registry-register-spec`](#registry-register-spec) · [`run-generated-test`](#run-generated-test) · [`spec-children`](#spec-children) · [`spec-kind`](#spec-kind) · [`unsupported-coverage-operation-reason`](#unsupported-coverage-operation-reason) · [`validate-definition`](#validate-definition)

**Accessors**: [`call-check-result-arguments`](#call-check-result-arguments) · [`call-check-result-definition`](#call-check-result-definition) · [`call-check-result-name`](#call-check-result-name) · [`call-check-result-observation`](#call-check-result-observation) · [`call-check-result-source-form`](#call-check-result-source-form) · [`capture-error-binding`](#capture-error-binding) · [`capture-error-captured`](#capture-error-captured) · [`capture-error-function`](#capture-error-function) · [`capture-error-index`](#capture-error-index) · [`capture-error-original-condition`](#capture-error-original-condition) · [`case-selection-error-case`](#case-selection-error-case) · [`case-selection-error-cases`](#case-selection-error-cases) · [`case-selection-error-function`](#case-selection-error-function) · [`case-selection-error-kind`](#case-selection-error-kind) · [`case-selection-error-original-condition`](#case-selection-error-original-condition) · [`custom-generator-documentation`](#custom-generator-documentation) · [`custom-generator-function`](#custom-generator-function) · [`custom-generator-name`](#custom-generator-name) · [`custom-generator-shrinker`](#custom-generator-shrinker) · [`custom-generator-source-form`](#custom-generator-source-form) · [`custom-generator-source-location`](#custom-generator-source-location) · [`function-check-result-case-report`](#function-check-result-case-report) · [`function-check-result-explanation`](#function-check-result-explanation) · [`function-check-result-failure-reason`](#function-check-result-failure-reason) · [`function-check-result-rejected`](#function-check-result-rejected) · [`function-check-result-shrunk-outcome`](#function-check-result-shrunk-outcome) · [`function-check-result-source-form`](#function-check-result-source-form) · [`function-spec-argument-generator`](#function-spec-argument-generator) · [`function-spec-argument-specs`](#function-spec-argument-specs) · [`function-spec-documentation`](#function-spec-documentation) · [`function-spec-fixture`](#function-spec-fixture) · [`function-spec-metadata`](#function-spec-metadata) · [`function-spec-name`](#function-spec-name) · [`function-spec-post-value-variables`](#function-spec-post-value-variables) · [`function-spec-postcondition-function`](#function-spec-postcondition-function) · [`function-spec-postconditions`](#function-spec-postconditions) · [`function-spec-precondition-function`](#function-spec-precondition-function) · [`function-spec-preconditions`](#function-spec-preconditions) · [`function-spec-return-spec`](#function-spec-return-spec) · [`function-spec-signal-spec`](#function-spec-signal-spec) · [`function-spec-source-form`](#function-spec-source-form) · [`function-spec-source-location`](#function-spec-source-location) · [`generation-budget-exhausted-report`](#generation-budget-exhausted-report) · [`generation-budget-exhausted-request`](#generation-budget-exhausted-request) · [`generator-unavailable-argument`](#generator-unavailable-argument) · [`generator-unavailable-kind`](#generator-unavailable-kind) · [`generator-unavailable-reason`](#generator-unavailable-reason) · [`generator-unavailable-spec`](#generator-unavailable-spec) · [`invalid-argument-argument`](#invalid-argument-argument) · [`invalid-argument-operator`](#invalid-argument-operator) · [`invalid-argument-reason`](#invalid-argument-reason) · [`invalid-backend-result-reason`](#invalid-backend-result-reason) · [`invalid-call-arguments-arguments`](#invalid-call-arguments-arguments) · [`invalid-call-arguments-errors`](#invalid-call-arguments-errors) · [`invalid-call-arguments-function`](#invalid-call-arguments-function) · [`invalid-call-arguments-reason`](#invalid-call-arguments-reason) · [`invalid-counterexample-artifact-reason`](#invalid-counterexample-artifact-reason) · [`invalid-function-spec-form-form`](#invalid-function-spec-form-form) · [`invalid-function-spec-form-reason`](#invalid-function-spec-form-reason) · [`invalid-generated-arguments-errors`](#invalid-generated-arguments-errors) · [`invalid-generated-arguments-generator`](#invalid-generated-arguments-generator) · [`invalid-generated-arguments-reason`](#invalid-generated-arguments-reason) · [`invalid-generated-arguments-value`](#invalid-generated-arguments-value) · [`invalid-generator-form-form`](#invalid-generator-form-form) · [`invalid-generator-form-reason`](#invalid-generator-form-reason) · [`invalid-property-form-form`](#invalid-property-form-form) · [`invalid-property-form-reason`](#invalid-property-form-reason) · [`invalid-spec-form-form`](#invalid-spec-form-form) · [`invalid-spec-form-reason`](#invalid-spec-form-reason) · [`not-implemented-operator`](#not-implemented-operator) · [`property-arguments`](#property-arguments) · [`property-body`](#property-body) · [`property-documentation`](#property-documentation) · [`property-function`](#property-function) · [`property-kind`](#property-kind) · [`property-metadata`](#property-metadata) · [`property-name`](#property-name) · [`property-result-budget`](#property-result-budget) · [`property-result-condition`](#property-result-condition) · [`property-result-counterexample`](#property-result-counterexample) · [`property-result-elapsed`](#property-result-elapsed) · [`property-result-failure-evidence`](#property-result-failure-evidence) · [`property-result-failure-phase`](#property-result-failure-phase) · [`property-result-generation-report`](#property-result-generation-report) · [`property-result-options`](#property-result-options) · [`property-result-profile`](#property-result-profile) · [`property-result-property`](#property-result-property) · [`property-result-provenance`](#property-result-provenance) · [`property-result-rejected`](#property-result-rejected) · [`property-result-schema-metadata`](#property-result-schema-metadata) · [`property-result-seed`](#property-result-seed) · [`property-result-shrink-report`](#property-result-shrink-report) · [`property-result-shrunk-counterexample`](#property-result-shrunk-counterexample) · [`property-result-shrunk-evidence`](#property-result-shrunk-evidence) · [`property-result-shrunk-outcome`](#property-result-shrunk-outcome) · [`property-result-status`](#property-result-status) · [`property-result-trials`](#property-result-trials) · [`property-source-form`](#property-source-form) · [`property-source-location`](#property-source-location) · [`property-tags`](#property-tags) · [`property-targets`](#property-targets) · [`property-trials`](#property-trials) · [`spec-description`](#spec-description) · [`spec-generator-name`](#spec-generator-name) · [`spec-metadata`](#spec-metadata) · [`spec-name`](#spec-name) · [`spec-source-form`](#spec-source-form) · [`spec-source-location`](#spec-source-location) · [`spec-violation-errors`](#spec-violation-errors) · [`spec-violation-path`](#spec-violation-path) · [`spec-violation-spec`](#spec-violation-spec) · [`spec-violation-value`](#spec-violation-value) · [`state-post-error-case`](#state-post-error-case) · [`state-post-error-form`](#state-post-error-form) · [`state-post-error-function`](#state-post-error-function) · [`state-post-error-index`](#state-post-error-index) · [`state-post-error-original-condition`](#state-post-error-original-condition) · [`unknown-function-spec-name`](#unknown-function-spec-name) · [`unknown-property-name`](#unknown-property-name) · [`unknown-spec-name`](#unknown-spec-name) · [`unsupported-stateful-operation-function`](#unsupported-stateful-operation-function) · [`unsupported-stateful-operation-operation`](#unsupported-stateful-operation-operation) · [`unsupported-stateful-operation-reason`](#unsupported-stateful-operation-reason) · [`validation-depth-exceeded-limit`](#validation-depth-exceeded-limit) · [`validation-depth-exceeded-spec`](#validation-depth-exceeded-spec)

**Classes**: [`call-check-result`](#call-check-result) · [`custom-generator`](#custom-generator) · [`fixture-check-result`](#fixture-check-result) · [`function-check-result`](#function-check-result) · [`function-spec`](#function-spec) · [`hash-table-registry`](#hash-table-registry) · [`property`](#property) · [`property-result`](#property-result) · [`spec`](#spec)

**Conditions**: [`capture-error`](#capture-error) · [`case-selection-error`](#case-selection-error) · [`cl-spec-error`](#cl-spec-error) · [`generation-budget-exhausted`](#generation-budget-exhausted) · [`generator-unavailable`](#generator-unavailable) · [`invalid-argument`](#invalid-argument) · [`invalid-backend-result`](#invalid-backend-result) · [`invalid-call-arguments`](#invalid-call-arguments) · [`invalid-counterexample-artifact`](#invalid-counterexample-artifact) · [`invalid-coverage-options`](#invalid-coverage-options) · [`invalid-evidence-policy`](#invalid-evidence-policy) · [`invalid-function-spec-form`](#invalid-function-spec-form) · [`invalid-generated-arguments`](#invalid-generated-arguments) · [`invalid-generator-form`](#invalid-generator-form) · [`invalid-property-form`](#invalid-property-form) · [`invalid-spec-form`](#invalid-spec-form) · [`no-generator-backend`](#no-generator-backend) · [`not-implemented`](#not-implemented) · [`spec-violation`](#spec-violation) · [`state-post-error`](#state-post-error) · [`unbound-target`](#unbound-target) · [`unknown-function-spec`](#unknown-function-spec) · [`unknown-property`](#unknown-property) · [`unknown-spec`](#unknown-spec) · [`unsupported-coverage-operation`](#unsupported-coverage-operation) · [`unsupported-seed`](#unsupported-seed) · [`unsupported-stateful-operation`](#unsupported-stateful-operation) · [`validation-depth-exceeded`](#validation-depth-exceeded)

**Structures**: [`counterexample-artifact`](#counterexample-artifact) · [`trial-observation`](#trial-observation)

**Variables**: [`*generator-backend*`](#generator-backend) · [`*reference-depth-limit*`](#reference-depth-limit) · [`*registry*`](#registry) · [`*spec-primitives*`](#spec-primitives)

## Macros

<a name="defgenerator"></a>
### defgenerator

*Macro* · `(name lambda-list &body body)`

Define a custom generator named NAME (specification §11).

```text
Use this when a spec cannot express how values should be produced, for example
when generation must satisfy a global invariant:

  (defgenerator small-integer ()
    (random 100))

  (defspec small (and integer (range 0 100)) (:generator small-integer))

BODY produces one value per draw and is compiled into a function of no
arguments, so LAMBDA-LIST must be empty.  A generator that took parameters would
need a syntax for a spec to pass them and §11 defines none, and accepting one
would call the body without the bindings its author wrote.

For DEFSPEC uses, the value is not re-validated against the spec that names it.
For DEFSPEC-FUNCTION's :ARGS-GENERATOR, the whole argument list is validated
before the precondition or target runs.  A generator that
draws outside its spec makes a property report a counterexample the contract
refuses, which is a true statement about the generator rather than a silent pass;
the AND generator's residual filter is bounded by a shared candidate budget and
signals GENERATION-BUDGET-EXHAUSTED instead of retrying without limit.

An optional leading (:SHRINK (VALUE) BODY...) clause after documentation supplies
an ordered finite list of candidate values. Its one binding must be a valid variable.
A leading string in BODY is documentation when anything follows it, and the
generated value when the string is the whole body -- the rule DEFPROPERTY uses.
BODY is called for a value, so a body that returns a check-it generator produces
that object as the value rather than drawing from it.
```

<a name="deflaw"></a>
### deflaw

*Macro* · `(name &body clauses)`

Register NAME as a law in the current registry.
An optional documentation string precedes a required (:REVISION N) and an
optional (:HELPERS NAME ...). Revision and helper names are literal data.

<a name="deflaw-set"></a>
### deflaw-set

*Macro* · `(name &body clauses)`

Register NAME as a law set in the current registry.
Use (:LAW NAME &amp;REST SCOPE) for a scoped obligation, (:LAWS NAME ...) for one
or more unscoped obligations, and (:LAW-SET NAME) for a nested set.

<a name="defproperty"></a>
### defproperty

*Macro* · `(name arguments &body body)`

Define a property named NAME over generated ARGUMENTS.

```text
ARGUMENTS is a list of (VARIABLE SPEC-FORM) bindings.  BODY may start with a
docstring, then option clauses (:ABOUT ...), (:KIND ...), (:TAGS ...),
(:TRIALS ...) and (:SHRINK ...), followed by the forms of the predicate.  A NIL
result or a signalled condition counts as a failure.

Bindings must be exact pairs with distinct, bindable required variables.
Each leading option appears at most once; unknown leading keyword options,
missing/extra single-option values and malformed trial tables are refused with
INVALID-PROPERTY-FORM at macroexpansion. Trial budgets are nonnegative integers
with unique keyword profiles. At least one predicate form is required.
After the first non-option form, remaining forms are ordinary Lisp code.

  (defproperty addition-preserves-order
      ((x positive-integer) (y positive-integer))
    (:about +)
    (:kind :monotonicity)
    (> (+ x y) x))
```

<a name="defrequirements"></a>
### defrequirements

*Macro* · `(target &body clauses)`

Register TARGET's law requirements in the current registry.
Use (:INCLUDE SET ...) for one or more sets, (:BIND OBLIGATION SPECIFICATION)
for each typed binding, and optionally (:POLICY PLIST). An OBLIGATION is
(:LAW NAME &amp;REST SCOPE) or a bare NAME for the exact unscoped obligation.

<a name="defspec"></a>
### defspec

*Macro* · `(name form &body options)`

Define a spec named NAME from spec DSL FORM.

```text
FORM is normalized into a Semantic IR object and registered in *REGISTRY*.
The original form and the definition site are kept on the resulting spec.

  (defspec positive-integer
    (and integer (range 1 *)))

OPTIONS is a list of clauses.  The only one this version accepts is
(:GENERATOR NAME), naming a DEFGENERATOR generator whose values the backend draws
instead of deriving them from FORM (specification §11).  For an AND, a generator
on the whole AND wins.  Otherwise a unique conjunct that carries a custom
generator is used as the generation source and the whole AND filters its draws;
two or more such conjuncts signal GENERATOR-UNAVAILABLE, because the backend never
silently picks one or ignores one.  See the bounded-AND addendum in §73.5.

NAME must be a symbol other than NIL, a keyword or a Common Lisp type name;
anything else signals INVALID-SPEC-FORM when the macro expands.
```

<a name="defspec-function"></a>
### defspec-function

*Macro* · `(name &body clauses)`

Attach a contract to the existing function NAME without redefining it.

```text
CLAUSES may start with a docstring, then any of (:ARGS (PARAMETER SPEC) ...),
(:ARGS-GENERATOR NAME), (:FIXTURE SUBCLAUSE ...), (:PRE FORM ...),
(:CAPTURE (NAME FORM) ...), (:MODIFIES (OBSERVER KEY-FORM ...) ...),
(:RETURNS SPEC), (:POST FORM ...),
(:POST-VALUES (NAME ...) FORM ...), (:SIGNALS SPEC), or (:STATE-POST FORM ...),
each at most once. :ARGS-GENERATOR names a DEFGENERATOR returning the whole proper
argument list. Its output is validated before :PRE and the target; it has no
automatic shrink strategy.  :PRE
sees the parameters. :POST sees them and RESULT, the primary returned value.
(:RETURNS (VALUES SPEC ...)) checks an exact return count, including zero.
:POST-VALUES is exclusive with :POST and requires one unique name per fixed return.
It binds the returned values and keeps RESULT as the primary value. Missing values
bind to NIL if a consumer runs the post predicate without return validation.
A FORM in :PRE, :POST, :POST-VALUES or :STATE-POST may be written as a named
condition, ((NAME) FORM) or ((NAME DOCUMENTATION) FORM), NAME a keyword unique in
its clause; the name labels the form and changes neither its evaluation nor the
failure identity.

:SIGNALS requires an error escaping the target to satisfy SPEC. Normal return
fails; :SIGNALS cannot coexist with :RETURNS or :POST. Warnings and non-error
signals keep their ordinary behavior and do not satisfy this clause.
PROGRAM-ERROR and UNDEFINED-FUNCTION (including subclasses) always remain
:CONDITION failures, even if SPEC would accept them.

Required, optional, rest and explicit keyword parameters are supported.
&OPTIONAL permits (PARAMETER SPEC [SUPPLIED-P]);
&REST takes one (PARAMETER WHOLE-LIST-SPEC) before any &KEY declarations.
Its predicate variable holds the raw remaining tail, including keyword pairs.
&KEY permits ((:KEY PARAMETER) SPEC [SUPPLIED-P]). A terminal &ALLOW-OTHER-KEYS
permits undeclared keywords. Predicates see NIL for omitted values and a boolean
supplied flag when declared. The first duplicate keyword value wins. Target
defaults are evaluated only by the target. Other lambda list keywords
and unknown clauses signal
INVALID-FUNCTION-SPEC-FORM rather than registering an unchecked claim
(specification §17, §73.1 D1).

:CAPTURE observes values before the call.  It appears at most once, at the top
level, and takes one or more exact (NAME FORM) bindings: NAME is a unique
bindable variable that collides with no argument, supplied-p variable,
:POST-VALUES name or RESULT, and each FORM runs once in declaration order and
sees the arguments and the capture values declared before it.  Only the primary
value is bound, and a captured NIL is a value rather than an absence.  A capture
variable is not a target argument: the argument schema, generator and actual
call are unchanged.  Capture observes a value, it does not copy the object, so
(:CAPTURE (BEFORE ACCOUNT)) does not preserve ACCOUNT's earlier contents; an
author who needs a pre-call representation reads a value out or copies the part
that matters.  Capture forms are contract-side code and must not modify the
inputs or anything reachable from them; cl-spec neither detects nor restores a
violation.

:STATE-POST checks state after the call.  A case-less contract may put one
top-level :STATE-POST; a case-carrying contract puts one inside each case, and
the two positions cannot be combined.  It takes one or more ordinary forms, runs
them in declaration order only after the outcome contract passed, and treats NIL
as a violation and a signalled error as a contract error.  It sees the arguments
and the capture values and binds no implicit RESULT, condition or raw outcome.
Its failure identity is (:STATE-POSTCONDITION INDEX), or
(:CASE NAME :STATE-POSTCONDITION INDEX) inside a case; a signalling form adds
its position too.  The target was called for such a failure, so it keeps the raw
outcome and counts as that case's call.

:FIXTURE declares recipe-backed state reconstruction, including setup and
cleanup. :ISOLATION :AROUND requires (:AROUND (TRIAL) FORM ...), which calls
TRIAL once with no arguments within the wrapper's dynamic extent. TRIAL runs
setup, call checks and cleanup. A state-observing contract without a fixture
cannot be shrunk, replayed from a past result or persisted as an artifact.

:CASES names the behaviour required of each admitted input, instead of one
outcome for all of them.  :CASES appears at most once and holds one or more
(:NAME [DOCSTRING] (:WHEN FORM) OUTCOME) cases; NAME is a unique keyword,
:WHEN takes exactly one form, and OUTCOME is exactly one of (:RETURNS SPEC),
(:SIGNALS SPEC) or (:EITHER (:RETURNS SPEC) (:SIGNALS SPEC)).  A :RETURNS case
may add :POST or :POST-VALUES with the rules above; a :SIGNALS case may not, in
this version.  An :EITHER admits a return and an error: a returned value must
satisfy its :RETURNS and the :POST or :POST-VALUES written inside it, and an error
its :SIGNALS.  It is for an outcome the documentation leaves open, never a way to
accept an error a check reported.  :ARGS, :ARGS-GENERATOR and the
common :PRE stay on the contract; a case cannot declare its own, nest :CASES,
or use :ELSE or a priority.

Selection is exclusive: after the common :PRE admits an input, every case's
:WHEN runs in declaration order and exactly one must be true.  :WHEN T is an
ordinary always-true form, not an implicit :ELSE, and :WHEN NIL is an ordinary
never-true one.  Zero matches, several matches, and a guard that signals are
contract-side selection errors: the target is not called, and the result is
:ERROR / :CONTRACT-ERROR with :FAILURE-PHASE :CASE-SELECTION and a structured
explanation naming the error and the cases.  A signal from a guard is such an
error even when it is a SPEC-VIOLATION; only the common :PRE treats that as a
refusal.  A selected case's own outcome judges the invocation by the established
rules, and its name joins the failure identity, so shrinking and rechecking stay
inside that case.

:CASES cannot be combined with a top-level :RETURNS, :SIGNALS, :POST,
:POST-VALUES or :STATE-POST.  CHECK-FUNCTION reports the cases that ran, and the ones no trial
reached, in FUNCTION-CHECK-RESULT-CASE-REPORT; :PASSED means no violation was
observed in the trials that ran, not that every case ran
(specification §17.2).

  (defspec-function remaining-balance
    (:args (balance (range integer 0 1000)) (amount (range integer 1 1000)))
    (:cases
      (:sufficient-funds
        (:when (<= amount balance))
        (:returns (range integer 0 *))
        (:post (= result (- balance amount))))
      (:insufficient-funds
        (:when (> amount balance))
        (:signals (type insufficient-funds)))))
```

<a name="defstate-machine"></a>
### defstate-machine

*Macro* · `(name trace &rest options)`

Register a model-based property named NAME in *REGISTRY*.

```text
TRACE is (VARIABLE COMMAND-SPEC &rest LIST-OF-OPTIONS). A command is a keyword
or a proper list (KEYWORD ARGUMENT*). RUN-PROPERTY generates lists of commands
and shrinks a failure. CHECK-STATE-MACHINE executes a supplied list directly.

:MODEL and :TARGET are forms evaluated once per sequence, including each shrink
candidate. They must supply independent initial states. :MODEL-STEP and
:TARGET-STEP are function designators called with their own state and a command.
Each returns exactly two values, the next state and an observation. :COMPARE compares
the model and target observations after each step and defaults to EQUAL.

Optional :ENABLED takes (MODEL COMMAND). A false result rejects the sequence
before executing that step. Optional :INVARIANT takes (MODEL TARGET) initially
and after each pair of agreeing steps. Checks stop at the first divergence,
violated invariant, inapplicable command or callback error. Treat command data
as read-only. :ABOUT, :TRIALS and :DOCUMENTATION are literal property metadata.
```

<a name="with-deadline-checkpoint"></a>
### with-deadline-checkpoint

*Macro* · `(&body body)`

Evaluate BODY, check the deadline on return, and preserve all its values.


## Functions

<a name="assess-evidence"></a>
### assess-evidence

*Function* · `(result policy)`

Assess explicit version-one POLICY against saved evidence, independently of status.

<a name="assess-requirements"></a>
### assess-requirements

*Function* · `(target &key evidence (registry *registry*))`

Compare saved CHECK-REQUIREMENTS evidence with TARGET's current declaration and policy.
EVIDENCE is a list of trusted version-one records produced by CHECK-REQUIREMENTS.
This query does not execute specifications. Evidence for other targets is ignored.

<a name="call-check-data"></a>
### call-check-data

*Function* · `(result)`

Return RESULT as a version 1 structured record.

```text
The declaration metadata captured before the call is reused as the envelope with
:RECORD-KIND :RESULT and :ENTITY-KIND :FUNCTION-SPEC, and the observation is
projected by OBSERVATION-DATA under :OBSERVATION.  :FAILURE-PHASE is lifted to
the top level because OBSERVATION-DATA does not carry it, so a reader does not
have to reach into the observation structure.  This is data, not prose: a caller
or an MCP projection reads :STATUS, :ARGUMENTS, :NAME and the observation
without re-running the target, its guards, its captures or its post forms.
```

<a name="call-check-result-failure-phase"></a>
### call-check-result-failure-phase

*Function* · `(result)`

Return the phase that produced RESULT's observation, or NIL.

```text
The classifier records :CASE-SELECTION when selection itself failed, :CAPTURE
when a capture form signalled, :STATE-POST when a state-post form failed or
signalled, and NIL for an ordinary target observation.  A :STATE-POST phase
means the target was called; the two pre-target phases mean it was not.  NIL is
also the answer for a passing or precondition-rejected invocation.
```

<a name="call-check-result-status"></a>
### call-check-result-status

*Function* · `(result)`

Return the status of the invocation RESULT checked.

```text
One of :PASSED, :FAILED, :ERROR or :REJECTED, from the observation.  :REJECTED
means the common :PRE refused the input, so the target was not called; it has no
failure reason or identity and is not a contract violation.
```

<a name="capture-error-data"></a>
### capture-error-data

*Function* · `(condition)`

Project CONDITION as the explanation plist a function-check result carries.

```text
The shape is fixed: :KIND is always :CAPTURE-ERROR, :BINDING and :INDEX name the
form that signalled, and :CONDITION-TYPE and :CONDITION-REPORT describe the
original condition.  The values completed before the failure are the
observation's state evidence, not part of this explanation.
```

<a name="case-selection-error-data"></a>
### case-selection-error-data

*Function* · `(condition)`

Project CONDITION as the explanation plist a function-check result carries.

```text
The shape is fixed: :KIND is always :CASE-SELECTION-ERROR, :CASE-ERROR is the
selection error kind, :FUNCTION names the contract, :CASES lists the ambiguous
matches, and :CASE, :CONDITION-TYPE and :CONDITION-REPORT describe the guard that
signalled.  Unused keys are NIL rather than absent, so a consumer reads one
shape for every kind.
```

<a name="check-call"></a>
### check-call

*Function* · `(function-designator arguments &rest keyword-arguments &key coverage (registry *registry*) &allow-other-keys)`

Check one caller-supplied invocation of a registered Function Spec.

```text
FUNCTION-DESIGNATOR names a registered contract, or is the FUNCTION-SPEC object
itself.  ARGUMENTS is the explicit raw argument list, following the contract's
declared call layout exactly as APPLY on the target would: required, &optional,
explicit &key, &allow-other-keys and &rest are all honoured by the same binding
machinery a generated trial uses.  REGISTRY defaults to CL-SPEC:*REGISTRY*.

No input is generated, no seed is drawn, no shrinking or replay happens and no
trial count is reported.  The contract's common :PRE is applied, :CAPTURE runs,
exactly one named case is selected, the target is called at most once, and the
effective :RETURNS / :SIGNALS / :POST / :POST-VALUES outcome and :STATE-POST are
classified by the shared single-trial path.  When that evaluator produces an
observation, a non-NIL CALL-CHECK-RESULT is returned, passing or failing; an
evaluation that propagates a condition returns nothing.

Signals UNKNOWN-FUNCTION-SPEC for an unregistered name, UNBOUND-TARGET when the
target is not fbound, and INVALID-CALL-ARGUMENTS when ARGUMENTS is not an
admissible call of the contract -- the last covers both a refused call shape and
a present argument that fails its declared spec, and calls no target.  A :PRE
refusal is not an error: it is reported as a result whose status is :REJECTED.

Error handling is the shared evaluator's, unchanged.  Ordinary contract-side
evaluation errors are reported as results with status :ERROR exactly as generated
checking reports them; :CAPTURE, a case guard and :STATE-POST each observe every
ERROR, so an UNDEFINED-FUNCTION or PROGRAM-ERROR there becomes that clause's
structured contract error (:CAPTURE-ERROR, CASE-SELECTION-ERROR or
STATE-POST-ERROR) with the matching failure phase.  Where the evaluator does not
intercept them -- a broken :PRE, :POST or return/signal-spec predicate --
UNDEFINED-FUNCTION and PROGRAM-ERROR propagate to the caller rather than being
published as a counterexample, exactly as in CHECK-FUNCTION.  A target that
signals either condition is an ordinary target observation with reason
:CONDITION.

A state-observing contract may be checked once, because the caller supplies the
fresh state explicitly.  This does not make that state restorable, reproducible
or persistable, and it does not relax any existing stateful restriction.
```

<a name="check-contracts"></a>
### check-contracts

*Function* · `(&rest keyword-arguments &key (names nil names-p) (package nil package-p) (tag nil tag-p) (seeds (quote (:fresh))) profile trials options examples (registry *registry*) (policy nil policy-p) &allow-other-keys)`

Run registered Function Specs and properties and return a CI verdict plist.

```text
Select at most one of :NAMES, :PACKAGE and :TAG. With none, run everything in
REGISTRY. NAMES is a list of symbols or (:FUNCTION-SPEC NAME) and (:PROPERTY NAME)
pairs. A bare symbol selects both kinds when registered under both. PACKAGE
selects names whose home package it designates. A missing package reports
:UNKNOWN-PACKAGE. TAG selects tagged properties.

For each item in SEEDS, run each selected target once. Defaults to (:FRESH).
Each :FRESH draws a seed per target. Fixed seeds are nonnegative integers.
TRIALS sets the Function Spec budget. A non-NIL PROFILE must be declared by
each selected property. With NIL, use the ordinary property budget. OPTIONS
goes to both generated runners. POLICY adds or strengthens generated evidence
requirements using the version-one ASSESS-EVIDENCE format. EXAMPLES is a list
of (NAME ARGS [EXPECTED-CASE]) rows checked once after generation with CHECK-CALL.

The report has :STATUS, :ENTRIES, :EXAMPLES and suite-level :PROBLEMS. Each run
entry records :KIND, :NAME, :SEED as decimal text, execution :STATUS and CI
:VERDICT. It includes the RESULT-DATA record and evidence :ASSESSMENT when
available. Example entries retain CALL-CHECK-DATA when available. Run deadlines
from OPTIONS yield timeout entries. On SBCL, caller deadlines and interrupts
propagate out of the suite.

The suite passes with a nonempty selection and seed list, passing generated
results with measured checked trials and every declared case checked, and passing
examples that reach any expected case. Unknown or missing results fail.
```

<a name="check-deadline"></a>
### check-deadline

*Function*

At a safe point in the current thread, deliver an expired deadline awaiting delivery.
Use the existing deadline and checker's timeout path, including a deadline held
during an outward fixture exit. Returns NIL when execution may continue.

<a name="check-fixture"></a>
### check-fixture

*Function* · `(function-designator recipe &rest keyword-arguments &key coverage (registry *registry*) &allow-other-keys)`

Check RECIPE once with the declared fixture, without generation, shrinking or replay.
The fixture may use :FRESH or :AROUND isolation.

<a name="check-function"></a>
### check-function

*Function* · `(function-designator &rest keyword-arguments &key trials seed (options nil options-p) (registry *registry*) &allow-other-keys)`

Check a function contract using evidence captured during each invocation.

```text
No target or predicate is called again to classify the result.  Shrinking still
executes candidate inputs; only candidates with the original failure identity are
accepted. Zero requested trials or a run rejected entirely by :PRE is :SKIPPED.
The check-it backend reports an invalid independently generated input as a generation error.

A contract with :CASES requires exactly one match when selection runs and judges
the invocation by the selected case's outcome. FUNCTION-CHECK-RESULT-CASE-REPORT
lists the declared cases, target calls and outcomes per case, selection errors,
and cases that were never called. A contract error while classifying the outcome
of a target call counts as that case's :ERROR and keeps the case in the failure
identity. Read :NEVER-CALLED alongside :PASSED to see which cases ran. TRIALS
minus REJECTED can include trials that stopped before selection, such as a
capture failure. Use each case's :CALLED for target calls and
:CASE-SELECTION-ERRORS for selection failures. A backend that neither opens
trial reporting nor records an observation leaves the report :NOT-COLLECTED.
A participating backend's zero-trial and first-draw-exhaustion runs report
known zeros.

A contract with :CAPTURE or :STATE-POST observes state.  Capture runs after the
common :PRE admits an input and before case selection; state-post runs only after
the outcome contract passed.  The per-case report adds :CAPTURE-ERRORS, a capture
failure counts no case as called, and a state-post violation or evaluation error
counts as that case's :FAILED or :ERROR. Without :FIXTURE it is not shrunk -- its
shrink report says :STATE-RESTORATION-UNAVAILABLE -- and replaying a past result
as :SEED is refused with UNSUPPORTED-STATEFUL-OPERATION before the target is
called, as is MAKE-COUNTEREXAMPLE-ARTIFACT with :STATEFUL-CONTRACT-UNSUPPORTED.
A new run with an integer seed is allowed; the seed reproduces a random stream,
not the initial object state, which the author must build.

With :FIXTURE, the runner generates recipes and reconstructs fresh state for each
trial and shrink candidate. A result supplied as :SEED requires matching complete
declaration identity, options, profile and budget. Cleanup failures stop the run
with phase :FIXTURE. :RUN-ERROR retains that evidence separately from any earlier
contract failure. Fixture results and artifacts use version 2.

OPTIONS accepts :TIMEOUT, :TRIAL-TIMEOUT and :CLEANUP-TIMEOUT in wall clock
seconds. The result retains these limits when replayed.
```

<a name="check-function-with-examples"></a>
### check-function-with-examples

*Function* · `(function-designator examples &rest keyword-arguments &key trials seed options (registry *registry*) &allow-other-keys)`

Check fixed examples of named Function Spec cases, then run ordinary CHECK-FUNCTION trials.

```text
EXAMPLES is a finite list of (EXPECTED-CASE RAW-ARGUMENT-LIST) rows owned by the
caller. Each expected keyword must name a declared case. The entire table is
validated before any call. A malformed table signals INVALID-ARGUMENT. An empty
table runs generation alone. FUNCTION-DESIGNATOR and the generation keywords
:TRIALS, :SEED, :OPTIONS and :REGISTRY follow CHECK-FUNCTION.

Each row calls CHECK-CALL once in table order. Its :CALL holds the direct result.
:ACTUAL-CASE comes from the recorded observation. A different case, or a target
outcome with no case, sets :REASON to :CASE-MISMATCH. :CALL retains the target
outcome even when the function also violated its return or error contract. If
CHECK-CALL signals an error, the row records :STATUS :ERROR, :REASON :CALL-ERROR
and :CONDITION. Subsequent rows and the generated phase still run.

Return a plist with :EXAMPLES, :EXAMPLE-COUNT, :GENERATED (the FUNCTION-CHECK-RESULT),
:GENERATED-TRIALS (actual ordinary trials), and :STATUS. An error in either phase
gives :ERROR. A failed or rejected example gives :FAILED. Otherwise take the
generated status, including :SKIPPED. CHECK-FUNCTION retains its normal error
signalling, seed, shrinking, case counts and replay behavior. It validates a
saved result supplied as :SEED after all fixed calls, whose effects persist
even when the generated phase signals an error.

Fixed rows use caller-supplied state and a private copy of *RANDOM-STATE*.
Only generated trials and their shrink candidates run fixture setup and cleanup.
```

<a name="check-requirements"></a>
### check-requirements

*Function* · `(target &key (seeds (quote (:fresh))) profile trials options (registry *registry*))`

Execute TARGET's bound obligations through CHECK-CONTRACTS and return a requirement report.
REGISTRY selects declarations and their references. Callbacks see the caller's *REGISTRY*.
SEEDS, PROFILE, TRIALS and OPTIONS are forwarded to the suite runner. Keep the Registry
and executable code stable during a check. :SUITE holds its original report and :EVIDENCE
holds saved records for ASSESS-REQUIREMENTS. Each distinct bound definition runs once per seed.

<a name="check-state-machine"></a>
### check-state-machine

*Function* · `(machine commands &rest keywords &key (registry *registry*) &allow-other-keys)`

Check COMMANDS exactly once against the registered state machine or its name.

```text
Return a TRIAL-OBSERVATION. A failed observation gives a zero-based :INDEX and
:COMMAND in its explanation. An initial invariant has NIL for both. A rejected
sequence identifies the first disabled command in TRIAL-OBSERVATION-VALUE.
Malformed command syntax signals INVALID-ARGUMENT. A sequence outside its
declared argument spec signals SPEC-VIOLATION. Both checks precede initialization.
This entry point runs in core and uses no generator.
```

<a name="clear-registry"></a>
### clear-registry

*Function* · `(&optional (registry *registry*))`

Remove every entry from REGISTRY and return REGISTRY.

<a name="compile-explainer"></a>
### compile-explainer

*Function* · `(spec &key context validity-only)`

Compile SPEC into a function of (VALUE PATH) returning structured errors.

```text
CONTEXT is a plist; :REGISTRY names the registry references resolve against.
The returned function returns an empty list exactly when VALUE satisfies SPEC,
which is what makes VALIDP and EXPLAIN-DATA incapable of disagreeing.  Each call
is one check: the reference bookkeeping of a check never leaks into another, not
even into a nested check a predicate starts.

With VALIDITY-ONLY the caller needs only whether the list is empty: the errors
are still returned, but their :PATH is not rendered and must not be read.
```

<a name="compile-validator"></a>
### compile-validator

*Function* · `(spec &key context)`

Compile SPEC into a function of one argument returning a generalized boolean.

```text
CONTEXT is a plist; :REGISTRY names the registry references resolve against.
The validator is a thin wrapper over the explainer so that the two can never
disagree about whether a value is admissible.
```

<a name="counterexample-artifact-data"></a>
### counterexample-artifact-data

*Function* · `(artifact)`

Return fresh data, marking digest details absent in older artifacts as not collected.

<a name="coverage-schema"></a>
### coverage-schema

*Function* · `(definition &key (registry *registry*))`

Describe statically observable input dimensions of a property or function spec.

```text
DEFINITION is a property or function spec object. Other inputs signal
INVALID-ARGUMENT. Required positional integer ranges have observation-only
boundary and sign dimensions. The exercise plan uses only plist dimensions.
```

<a name="current-generator-backend"></a>
### current-generator-backend

*Function*

Return *GENERATOR-BACKEND*, signalling NO-GENERATOR-BACKEND when it is NIL.

<a name="definition-digest"></a>
### definition-digest

*Function* · `(designator &key entity-kind (registry *registry*))`

Return DIGEST, COMPLETE-P and a stable list of digest omission records.
The fnv1a64-v2 format hashes acyclic substructures by content.
Missing or opaque declarations return NIL/NIL with explanatory omissions.
Extension programming errors propagate rather than becoming incompleteness.

<a name="definition-metadata"></a>
### definition-metadata

*Function* · `(definition &key (registry *registry*) (capabilities nil capabilities-p))`

Return version 1 metadata for a spec, property or function-spec definition.
Other objects, including custom-generator dependencies, signal TYPE-ERROR.
CAPABILITIES, when supplied, replaces the backend probe; execution uses this
to avoid compiling a disposable generator before constructing the actual one.

<a name="describe-function"></a>
### describe-function

*Function* · `(name &key (stream *standard-output*) (registry *registry*) (detail :summary) results policy evidence)`

Print what REGISTRY declares about the function NAME to STREAM.

```text
NAME is the function, not a contract designator: the view gathers its function
contract, the properties registered :ABOUT it and its law requirements.  When no
contract is registered the view says so and still shows the rest, so a missing
contract is visible rather than an error.

DETAIL selects one layer:
  :SUMMARY       arguments, preconditions, captures, cases, returns,
                 postconditions, state constraints, related properties and the
                 binding status of each required law (the default)
  :FULL          the summary plus normalized IR, dependencies and identity
  :VERIFICATION  argument generators, fixture, trial source, capabilities,
                 property trial tables and the evidence policy
  :EVIDENCE      the supplied RESULTS (saved CHECK-FUNCTION, CHECK-CALL,
                 CHECK-FIXTURE or RUN-PROPERTY results), assessed against
                 POLICY when given, and the requirement obligations assessed
                 against EVIDENCE, the :EVIDENCE list of CHECK-REQUIREMENTS
A definition without a supplied result, and an obligation without supplied
evidence, are reported as unverified.  RESULTS, POLICY and EVIDENCE are refused
with any other DETAIL.  STREAM may be T.  Returns NIL.

Nothing is run: the view projects FUNCTION-SPEC-DATA, PROPERTY-DATA,
REQUIREMENTS-DATA, ASSESS-REQUIREMENTS and EVIDENCE-SUMMARY, and compares each
result's saved definition digest with the current one.
```

<a name="describe-property"></a>
### describe-property

*Function* · `(name &key (stream *standard-output*) (registry *registry*) (detail :summary) results policy)`

Print a human-readable view of the property registered under NAME to STREAM.

```text
DETAIL is :SUMMARY (documentation, targets, arguments, body and the requirement
obligations bound to the property), :FULL (adding normalized IR, dependencies and
declaration identity), :VERIFICATION (trial table, generators and capabilities)
or :EVIDENCE.  :EVIDENCE shows RESULTS, a list of saved RUN-PROPERTY results,
and applies POLICY, a version-one evidence policy, when one is given; a property
without a supplied result is reported as unverified.  RESULTS and POLICY are
refused with any other DETAIL.  STREAM may be T.  Returns NIL.

This is a projection of PROPERTY-DATA and EVIDENCE-SUMMARY: it signals
UNKNOWN-PROPERTY for an unregistered NAME and never runs the property.
```

<a name="describe-requirements"></a>
### describe-requirements

*Function* · `(target &key (stream *standard-output*) (registry *registry*) (evidence nil evidence-p))`

Print TARGET's law requirements to STREAM.

```text
Without EVIDENCE the view projects REQUIREMENTS-DATA: the law sets, the evidence
policy, each obligation with its binding status, and any diagnostics.  A binding
status says whether an executable definition is bound, never whether it was
checked.  With EVIDENCE, a list of CHECK-REQUIREMENTS evidence records (possibly
empty), it projects ASSESS-REQUIREMENTS instead: each obligation shows its
assessed status and the report its verdict.  STREAM may be T.  Returns NIL.
```

<a name="describe-spec"></a>
### describe-spec

*Function* · `(name &key (stream *standard-output*) (registry *registry*) (detail :summary))`

Print a human-readable view of the spec registered under NAME to STREAM.

```text
DETAIL :SUMMARY (the default) shows the spec's kind, source form and generator;
:FULL adds the normalized IR tree, the definitions it names and its declaration
identity.  A spec has no execution evidence of its own, so no other detail is
accepted.  STREAM may be T for *STANDARD-OUTPUT*.  Returns NIL.

This is a projection of SPEC-DATA: it signals UNKNOWN-SPEC for an unregistered
NAME, as SPEC-DATA does, and runs no predicate.  Forms print relative to NAME's
home package with fixed printer settings, so the text is deterministic.
```

<a name="deserialize-counterexample-artifact"></a>
### deserialize-counterexample-artifact

*Function* · `(string)`

Decode and validate AV1 data without reader evaluation or symbol interning.

<a name="evidence-summary"></a>
### evidence-summary

*Function* · `(result)`

Summarize saved evidence without re-execution or an implicit verification policy.
RESULT is any result EVIDENCE-FACTS has a method for; anything else is refused
with INVALID-ARGUMENT.

<a name="explain"></a>
### explain

*Function* · `(spec-designator value &key (stream *standard-output*) (registry *registry*))`

Print a human readable rendering of (EXPLAIN-DATA SPEC-DESIGNATOR VALUE).

```text
Writes to STREAM and returns NIL.  This is a projection of EXPLAIN-DATA and
must not compute anything EXPLAIN-DATA does not already report.

The value is printed with *PRINT-CIRCLE* true and, unless the caller set
tighter limits, *PRINT-LENGTH* 20 and *PRINT-LEVEL* 8, so a circular or very
deep value is abbreviated rather than printed without end.  EXPLAIN-DATA keeps
the complete value.
```

<a name="explain-data"></a>
### explain-data

*Function* · `(spec-designator value &key (registry *registry*))`

Return a plist describing whether VALUE satisfies SPEC-DESIGNATOR and why not.

```text
  (:valid <boolean> :spec <symbol> :value <value> :path () :errors (<plist> ...))

This is the primary representation; EXPLAIN, condition reports and any JSON or
MCP projection are derived from it. A range type failure includes :EXPECTED-BASE-TYPE
(the declared type, or REAL by default) alongside the bounds in :EXPECTED.

A value nested more than *REFERENCE-DEPTH-LIMIT* references deep signals
VALIDATION-DEPTH-EXCEEDED instead of an answer, as VALIDP and VALIDATE do.
```

<a name="export-specification"></a>
### export-specification

*Function* · `(&rest arguments &key package (format :markdown) include-evidence results evidence stream (registry *registry*) &allow-other-keys)`

Export REGISTRY declarations as Markdown, optionally limited to PACKAGE.
When INCLUDE-EVIDENCE is true, append the supplied RESULTS and requirement EVIDENCE.
With STREAM NIL, return the text. Write to an output stream or to standard output
for STREAM T, returning NIL. FORMAT is :MARKDOWN. No validation trials are run.

<a name="failure-identities-match-p"></a>
### failure-identities-match-p

*Function* · `(original candidate)`

Compare observed failure signatures against the ORIGINAL trial.
False property results and conditions have distinct classes, and conditions
compare by type. Legacy primary-value return-spec/postcondition crossings retain
 their shared :RETURN-VALUE class; within each clause, shapes or indices must agree.
Fixed :RETURN-VALUES failures require the same clause and shape or post-form index;
this prevents a return-position violation from shrinking into a different post failure.
An unknown post-form identity never establishes a match, including clause crossings.
A function-spec case wraps that identity as (:CASE NAME . INNER): the case names
must be EQ and the inner comparison is exactly the one above, so the same
violation in a different case is a different failure while the rules inside a
case are unchanged.  A wrapped identity never matches an unwrapped one, so
evidence that names no case cannot be adopted for a case-carrying failure.
A signature is a list, or NIL for no failure; anything else is refused with
INVALID-ARGUMENT.

<a name="find-function-spec"></a>
### find-function-spec

*Function* · `(name &optional (registry *registry*))`

Return the function spec registered under NAME in REGISTRY, and found-p.

<a name="find-generator"></a>
### find-generator

*Function* · `(name &optional (registry *registry*))`

Return the custom generator registered under NAME, and a found-p second value.

<a name="find-property"></a>
### find-property

*Function* · `(name &optional (registry *registry*))`

Return the property registered under NAME in REGISTRY, and found-p.

<a name="find-spec"></a>
### find-spec

*Function* · `(name &optional (registry *registry*))`

Return the spec registered under NAME in REGISTRY, and a found-p second value.

<a name="fixture-check-data"></a>
### fixture-check-data

*Function* · `(result)`

Return a version-two record for a one-shot fixture execution.

```text
RESULT is what CHECK-FIXTURE returned; anything else is refused with
INVALID-ARGUMENT.
```

<a name="format-check-summary"></a>
### format-check-summary

*Function* · `(result &key (policy nil policy-p) stream)`

Return one line describing RESULT's saved execution status and evidence.

```text
With POLICY, report the explicit assessment, observed shortfalls and missing
measurements. Omitting POLICY shows unassessed evidence and any observed gaps.
Accepts the generated and direct results supported by EVIDENCE-SUMMARY.
Observed integer arguments include their saved checked bucket counts.
With an output STREAM, write the line and a newline and return NIL.
T selects standard output. Formatting never reruns the check.
```

<a name="function-check-result-function"></a>
### function-check-result-function

*Function* · `(result)`

Return the name of the function RESULT checked.

```text
The same symbol PROPERTY-RESULT-PROPERTY returns, under the name that says what
it is here.
```

<a name="function-spec-argument-schema"></a>
### function-spec-argument-schema

*Function* · `(contract &optional (layout (make-call-layout (function-spec-argument-specs contract))))`

Derive a raw argument schema with a fresh layout, or the supplied LAYOUT.
An installation may supply its private layout. Both paths isolate captured checks
from the contract's exposed layout cache.

<a name="function-spec-data"></a>
### function-spec-data

*Function* · `(function-spec-designator &key (registry *registry*))`

Return a plist describing the contract registered for FUNCTION-SPEC-DESIGNATOR.

```text
  (:name <symbol> :entity-kind :function-spec :kind :function-spec
   :documentation <string-or-nil>
   :arguments ((:variable <symbol> :spec <spec-data plist>) ...)
   :argument-generator <symbol-or-nil> :argument-schema <tuple spec-data>
   :preconditions (<form> ...) :returns <spec-data plist or NIL>
   :signals <spec-data plist or NIL>
   :postconditions (<form> ...) :source-form <form>
   :source-location (:file <string> :package <string>) :metadata <plist>
   [:capture ((:name <symbol> :form <form>) ...)]
   [:state-post (<form> ...)]
   [:modifies ((<observer> <key-form> ...) ...)]
   [:condition-names (<clause> (<entry-or-nil> ...) ...)]
   [:case-selection :exclusive
    :cases ((:name <keyword> :documentation <string-or-nil> :when <form>
             :outcome :returns-or-:signals-or-:either
             :returns <spec-data plist or NIL> :signals <spec-data plist or NIL>
             :postconditions (<form> ...)
             [:state-post (<form> ...)]
             [:post-value-variables (<symbol> ...)]
             [:condition-names (<clause> (<entry-or-nil> ...) ...)]) ...)])

A case-carrying contract adds :CASE-SELECTION and its ordered :CASES.  A case whose
:OUTCOME is :EITHER fills both :RETURNS and :SIGNALS; any other fills one.  A case-less
contract omits both keys, so its projection is exactly what it was.  Case guards
and case postconditions are compiled functions and are never projected; their
source forms are.

:CAPTURE lists the ordered capture bindings as declarations, not the values
observed at run time, and :STATE-POST lists the state-post forms.  A contract
that declares neither omits both keys, so its projection is unchanged.  Producing
this data runs no capture form, guard, state-post or target.

This is the projection that answers the two questions a caller asks before
editing a function: which inputs it accepts, and which output it must return
(§28).  :ARGUMENTS, :RETURNS and :SIGNALS carry normalized IR rather than the designators
as written, so a consumer reads one shape whether the contract named a spec or
inlined it.

:PRE and :POST are the forms as written.  Their compiled counterparts are not
projected: a function cannot be read, and a caller who wants to know whether
they hold runs CHECK-FUNCTION rather than inspecting them.

The root additionally carries :SCHEMA-VERSION, :RECORD-KIND, :ENTITY-KIND,
:DEFINITION-DIGEST, :DEFINITION-DIGEST-COMPLETE, :DEFINITION-DIGEST-COVERS and
:CAPABILITIES (SCHEMA-INFO, §38.1). These envelope keys are always present.
Argument, return, signals and argument-schema nodes are plain IR projections.
Fixed return declarations use :KIND :VALUES with ordered children. Explicit
:POST-VALUES adds :POST-VALUE-VARIABLES; ordinary :POST omits that key.

:CONDITION-NAMES appears only when a :PRE, :POST or :STATE-POST form was written
as a named condition.  It maps each such clause (:PRE, :POST or :STATE-POST) to
a list aligned with that clause's forms, in which an entry is NIL for an
unnamed form or (:NAME KEYWORD [:DOCUMENTATION STRING]).  The forms under
:PRECONDITIONS, :POSTCONDITIONS and :STATE-POST stay the bare forms that run,
so a contract without names projects exactly as before.

The plist is a fresh copy: changing it or its forms does not change the
registered contract, whose compiled functions could not follow the change.
```

<a name="generation-budget-exhausted-attempts"></a>
### generation-budget-exhausted-attempts

*Function* · `(condition)`

Return the candidate reservations the request made before exhaustion.

<a name="generation-budget-exhausted-budget"></a>
### generation-budget-exhausted-budget

*Function* · `(condition)`

Return the effective candidate budget of the exhausted request.

<a name="generation-budget-exhausted-path"></a>
### generation-budget-exhausted-path

*Function* · `(condition)`

Return the declaration path of the filter whose reservation was denied, or NIL.

<a name="generation-budget-exhausted-phase"></a>
### generation-budget-exhausted-phase

*Function* · `(condition)`

Return :GENERATION or :SHRINKING, the phase that owned the exhausted budget.

<a name="generation-budget-exhausted-rejections"></a>
### generation-budget-exhausted-rejections

*Function* · `(condition)`

Return the filter rejections the request recorded before exhaustion.

<a name="generator-for"></a>
### generator-for

*Function* · `(spec-designator &key context options (registry *registry*))`

Return a compiled generator for SPEC-DESIGNATOR using the current backend.

```text
SPEC-DESIGNATOR is either a symbol naming a registered spec or a spec object.
REGISTRY selects the root and all references, overriding any :REGISTRY entry in
CONTEXT. Other entries are forwarded in a shallow copy of the context plist.
The result is opaque to everything but the backend and GENERATE-VALUE.
```

<a name="judge-contract-result"></a>
### judge-contract-result

*Function* · `(result &optional (policy *default-contract-policy*))`

Return RESULT's CI verdict, evidence assessment and problems as three values.

```text
A passing verdict needs a passed execution status, no recorded condition and
sufficient evidence. By default, require at least one checked trial and one
checked trial per declared case. An explicit POLICY selects the version-one
evidence requirements as in ASSESS-EVIDENCE.
```

<a name="list-function-specs"></a>
### list-function-specs

*Function* · `(&optional (registry *registry*))`

Return the names of every function spec in REGISTRY, sorted.

<a name="list-generators"></a>
### list-generators

*Function* · `(&optional (registry *registry*))`

Return the names of every custom generator in REGISTRY, sorted.

<a name="list-properties"></a>
### list-properties

*Function* · `(&optional (registry *registry*))`

Return the names of every property in REGISTRY, sorted.

<a name="list-requirement-targets"></a>
### list-requirement-targets

*Function* · `(&key law law-set (registry *registry*))`

List registered requirement targets, optionally filtered by a reachable LAW or LAW-SET.
Supplying both filters requires both references to be reachable.

<a name="list-specs"></a>
### list-specs

*Function* · `(&optional (registry *registry*))`

Return the names of every spec in REGISTRY, sorted.

<a name="make-counterexample-artifact"></a>
### make-counterexample-artifact

*Function* · `(result &key (selection :selected))`

Freeze original and accepted shrunk evidence from RESULT.
SELECTION is :SELECTED (prefer shrunk), :ORIGINAL or :SHRUNK. Unsupported
evidence signals INVALID-COUNTEREXAMPLE-ARTIFACT; unsupported optional metadata
is represented by an unavailable placeholder and :METADATA-OMISSIONS.
A result without trial failure evidence is refused with the reason
:NOT-FAILURE-EVIDENCE when no trial failed and :RUN-ERROR when the run ended in
:ERROR before any trial failed, such as on an exhausted generation budget (a
fixture run reports :FIXTURE-LIFECYCLE-INCOMPLETE for a run error).  A
case-selection error never reached the target, so it is refused here rather
than persisted as a call that never happened.

<a name="make-hash-table-registry"></a>
### make-hash-table-registry

*Function*

Return a fresh empty HASH-TABLE-REGISTRY.

<a name="make-trial-observation"></a>
### make-trial-observation

*Function* · `(&key run property arguments arguments-mutated-p (status :passed) reason signature explanation condition condition-report (outcome :not-collected) value case state failure-phase lifecycle call-evidence (outcome-kind (and (consp outcome) (eq :kind (first outcome)) (second outcome))))`

Create the evidence record for one invocation.

```text
RUN is the observation log the trial belongs to and PROPERTY is the property
that was run.  The accessors below expose the invocation's arguments, outcome
and failure evidence; see OBSERVE-TRIAL for how they are filled in.
```

<a name="normalize-spec-form"></a>
### normalize-spec-form

*Function* · `(form &key name generator source-location)`

Normalize spec DSL FORM into a Semantic IR object.

```text
NAME is the symbol the resulting spec will be registered under, or NIL for an
anonymous inline spec.  GENERATOR names a custom generator the backend should
draw this spec's values from (§11), or NIL to have it derive them from the spec.
SOURCE-LOCATION is a plist as produced by
CL-SPEC/SRC/UTILS/SOURCE-LOCATION:CURRENT-SOURCE-LOCATION.  When FORM is parsed
from a symbol or a list, all three are attached to the top level node only;
children carry their own source form and nothing else.

When FORM is already a SPEC object -- the branch programmatic and agent-driven
composition relies on -- it is returned unchanged, and NAME/SOURCE-LOCATION are
NOT attached even when supplied.  A GENERATOR alongside one is refused rather
than dropped: NAME and SOURCE-LOCATION are missing metadata, while a generator is
a claim about where values come from, and dropping it would leave the backend
deriving them from the spec the definition said not to use.  SPEC's NAME slot has
no writer, and the same object may already be registered elsewhere or shared as
a child of another
spec, so setting it in place could rename that other registration or a nested
node out from under whoever else holds a reference to it. Attaching a
different name would require returning a copy instead, which would need a
clone protocol across every concrete SPEC subclass; nothing in this codebase
needs that yet, so it has not been built. Callers that must name an
already-built spec should register it directly (see
CL-SPEC/SRC/REGISTRY:REGISTER-SPEC) rather than relying on NAME here.

The returned spec keeps FORM verbatim in its SPEC-SOURCE-FORM slot.
```

<a name="observation-failure-p"></a>
### observation-failure-p

*Function* · `(observation)`

Return true when OBSERVATION records a failed or signalled trial.

<a name="properties-for"></a>
### properties-for

*Function* · `(target &optional (registry *registry*))`

Return the names of properties registered against TARGET in REGISTRY, sorted.

<a name="properties-with-tag"></a>
### properties-with-tag

*Function* · `(tag &optional (registry *registry*))`

Return the names of properties carrying TAG in REGISTRY, sorted.

<a name="property-data"></a>
### property-data

*Function* · `(property-designator &key (registry *registry*))`

Return a plist describing the registered property named by PROPERTY-DESIGNATOR.

```text
  (:name <symbol> :entity-kind :property :kind <author classification>
   :targets (<symbol> ...) :tags (<tag> ...)
   :documentation <string> :trials <plist>
   :arguments ((:variable <symbol> :spec <spec-data plist>) ...)
   :body (<form> ...) :source-form <form>
   :source-location (:file <string> :package <string>) :metadata <plist>)

The root additionally carries the seven schema envelope keys described by
SCHEMA-INFO: :SCHEMA-VERSION, :RECORD-KIND, :ENTITY-KIND, :DEFINITION-DIGEST,
:DEFINITION-DIGEST-COMPLETE, :DEFINITION-DIGEST-COVERS and :CAPABILITIES.
Nested specs are plain IR projections. :TRIALS is a profile table in this
definition record; result records carry executed counts under that key.
The body is the author's source rather than the compiled function (§39).

The plist is a fresh copy: changing it, its trial table or its forms does not
change the registered property.
```

<a name="property-result-explanation"></a>
### property-result-explanation

*Function* · `(result)`

Return the selected failure explanation; internal post-form tags are excluded.

```text
:CONTRACT-ERROR is included because a function-spec case-selection error records
its structured explanation there, and :STATE-POSTCONDITION because a violated
:state-post records the case, form position and source.  A contract-side error
that records no explanation still reads NIL, so the projection of existing
contract errors does not change.
```

<a name="property-result-failure-reason"></a>
### property-result-failure-reason

*Function* · `(result)`

Return the selected observation's reason, a stored generation reason, or NIL.

<a name="property-result-failure-signature"></a>
### property-result-failure-signature

*Function* · `(result)`

Return the selected observation's failure identity, or NIL on success.

<a name="recheck-counterexample"></a>
### recheck-counterexample

*Function* · `(artifact &key (registry *registry*) (state-policy :unconfirmed) (target-revision :unknown))`

Recheck saved input once without generation or shrinking.
Definition identity must be complete and matching, including the fixture version
for a fixture artifact. STATE-POLICY accepts :UNCONFIRMED, :STATELESS and :FIXTURE.
:STATELESS asserts that an ordinary (version 1) artifact needs no restoration.
:FIXTURE rebuilds the saved recipe of a fixture (version 2) artifact. After the
definition checks pass, :UNCONFIRMED or the policy for the other artifact
version returns :STATUS :UNSUPPORTED with :DETAIL :STATE-UNCONFIRMED and runs
nothing. A version 1 recheck also refuses a definition that now observes state
(:STATEFUL-CONTRACT-UNSUPPORTED) and recorded or detected input mutation.
REGISTRY resolves the definition and its declared specs. User callbacks retain the
caller's dynamic *REGISTRY*, as in generated and direct checks. Rechecking inside
an observed trial contributes no stages or counts to that trial's coverage.
Returns a :RECHECK record without mutating the saved artifact or original result.
:CLAUSE-MATCH compares the selected saved and observed
function declaration locations (:SAME or :DIFFERENT), or is :UNKNOWN when either
location is unavailable. It is independent of :STATUS and the shrink comparison.
In both versions an error the recheck itself meets, such as a target that is no
longer defined, is recorded as :STATUS :CONTRACT-ERROR rather than signalled.
A non-artifact, a non-registry or an unknown policy is the caller's mistake, not
a finding about the definition, so it is refused with INVALID-ARGUMENT before
anything runs rather than recorded as :CONTRACT-ERROR.

<a name="register-function-spec"></a>
### register-function-spec

*Function* · `(function-spec &optional (registry *registry*))`

Register FUNCTION-SPEC in REGISTRY under its own name and return it.

<a name="register-generator"></a>
### register-generator

*Function* · `(generator &optional (registry *registry*))`

Register GENERATOR in REGISTRY under its own name and return it.

<a name="register-hash-table-state-observer"></a>
### register-hash-table-state-observer

*Function* · `(name reader &key version (registry *registry*))`

Register an in-memory observer for the EQUAL hash table returned by READER.
Keys and values must be bounded AV1 data, with keys stable under EQUAL after
copying. VERSION is a required positive integer identifying the reader's scope
and meaning.

<a name="register-law"></a>
### register-law

*Function* · `(name &key revision description helpers (registry *registry*))`

Register the named semantic law and its explicit positive REVISION in REGISTRY.
DESCRIPTION and HELPERS document its meaning and external implementation dependencies.

<a name="register-law-set"></a>
### register-law-set

*Function* · `(name members &key (registry *registry*))`

Register NAME as a set of (:LAW NAME &amp;rest SCOPE) and (:LAW-SET NAME) references.
References may be forward references. REQUIREMENTS-DATA diagnoses unresolved edges.

<a name="register-property"></a>
### register-property

*Function* · `(property &optional (registry *registry*))`

Register PROPERTY in REGISTRY under its own name and return PROPERTY.

```text
The target and tag index keys are taken from the property object, which is why
this function lives here rather than in the registry: the registry deliberately
knows nothing about property objects.
```

<a name="register-requirements"></a>
### register-requirements

*Function* · `(target law-sets &key bindings policy (registry *registry*))`

Declare TARGET's LAW-SETS, exact obligation BINDINGS and evidence POLICY.
A binding pairs an obligation form with (:PROPERTY NAME), (:FUNCTION-SPEC NAME)
or (:NOT-APPLICABLE REASON). A NIL policy uses the CHECK-CONTRACTS baseline.

<a name="register-spec"></a>
### register-spec

*Function* · `(name spec &optional (registry *registry*))`

Register SPEC under NAME in REGISTRY and return SPEC.

```text
SPEC must be a spec object, such as NORMALIZE-SPEC-FORM returns; a DSL form or
any other value is refused with INVALID-SPEC-FORM before the registry changes.
The registry protocol underneath stores whatever it is handed, so this is the
public entry point that keeps a non-spec out of the registry.
```

<a name="register-state-observer"></a>
### register-state-observer

*Function* · `(name &key version snapshot compare project source (registry *registry*))`

Register three operations for NAME in REGISTRY.
SNAPSHOT () returns an independent view of the observed state. COMPARE (BEFORE
AFTER) returns a finite list of changed keys. PROJECT (SNAPSHOT KEY) returns a
bounded AV1 value and a boolean presence flag. The functions are captured at
registration. VERSION is a required positive integer. Supply SOURCE as stable
declaration data for any anonymous operation. Increase VERSION when an
operation's meaning or observed scope changes.

<a name="replay-property"></a>
### replay-property

*Function* · `(property-designator seed &rest keyword-arguments &key profile options (registry *registry*) &allow-other-keys)`

Re-run PROPERTY-DESIGNATOR from SEED and return a PROPERTY-RESULT.

```text
SEED is either the integer seed of an earlier run or the PROPERTY-RESULT that
run produced, since section 15 shows both spellings and an agent holding a
result should not have to dig the seed out of it.

PROFILE selects a trial count from the property's :TRIALS table (§33), exactly
as run-property does. The PROFILE must match the original run's PROFILE for the
replay to reproduce it faithfully — the seed alone is not sufficient, because a
different profile changes the trial count. When SEED is a PROPERTY-RESULT, that
result carries its own PROPERTY-RESULT-PROFILE, and this function uses it when
PROFILE is not supplied -- so the recommended spelling, passing the result with
no :PROFILE, is faithful. An explicitly supplied PROFILE always wins over the
result's for stateless properties. Fixture results require an unchanged budget. An
integer SEED carries no profile, so that spelling still requires the caller to
supply a matching PROFILE.  There is no :TRIALS argument, because the profile
decides the count: a keyword argument other than PROFILE, OPTIONS and REGISTRY
signals INVALID-ARGUMENT.

SEED must be a property-result or a non-negative integer, or an error is
signalled.

Passing a PROPERTY-RESULT asks to re-apply that past run.  A property whose
definition declares state constraints without a fixture refuses that, before the seed is
extracted, with UNSUPPORTED-STATEFUL-OPERATION: nothing restores its state.  An
integer SEED starts a new run and stays allowed.
```

<a name="requirements-data"></a>
### requirements-data

*Function* · `(target &key (registry *registry*))`

Return TARGET's version-one requirement graph, resolved obligations and binding diagnostics.
Resolve Registry declarations and definition identities without running a specification.

<a name="result-data"></a>
### result-data

*Function* · `(result)`

Return a versioned result record using metadata captured before execution.
RESULT must be a PROPERTY-RESULT, or INVALID-ARGUMENT is signalled.
For invalid independent draws, :GENERATION-ERROR contains :ARGUMENTS, :ERRORS and :REASON.
Never resolve the current registry to describe an old result. Manually constructed
results without captured metadata have an explicitly incomplete digest.

<a name="run-properties"></a>
### run-properties

*Function* · `(property-designators &rest keyword-arguments &key profile options (registry *registry*) &allow-other-keys)`

Run each property in PROPERTY-DESIGNATORS and return the results in order.

```text
Each run draws its own seed, so one failure can be replayed without re-running
the others.  PROFILE must be NIL or one of +TRIAL-PROFILES+; any other value
signals INVALID-ARGUMENT before the first property runs.  PROFILE selects each
property's trial count as in RUN-PROPERTY, and there is no :TRIALS argument here
either: a keyword argument other than PROFILE, OPTIONS and REGISTRY signals
INVALID-ARGUMENT.
```

<a name="run-property"></a>
### run-property

*Function* · `(property-designator &rest keyword-arguments &key (profile nil profile-p) seed (options nil options-p) (registry *registry*) &allow-other-keys)`

Run the property named by PROPERTY-DESIGNATOR and return a PROPERTY-RESULT.

```text
PROFILE selects a trial count from the property's :TRIALS table (§33).  SEED, when
supplied, reproduces an earlier run; when omitted a fresh seed is drawn and
recorded so the run can be replayed later.  OPTIONS is passed through to the
backend. :TIMEOUT and :TRIAL-TIMEOUT in OPTIONS are wall clock limits in seconds.
:CLEANUP-TIMEOUT caps fixture cleanup. With a result as SEED, omitted PROFILE
and OPTIONS inherit their saved values. An explicit NIL selects profile
:NORMAL or the empty option list.

There is no :TRIALS argument, which CHECK-FUNCTION has.  A property declares its
counts itself, as (:TRIALS (<profile> <count> ...)) in DEFPROPERTY, and a profile
that table leaves out runs the backend's default count.  A keyword argument
other than PROFILE, SEED, OPTIONS and REGISTRY signals INVALID-ARGUMENT.

A PROPERTY-RESULT supplied as SEED asks to re-apply a past run.  A property
whose definition declares state constraints without a fixture refuses that with
UNSUPPORTED-STATEFUL-OPERATION before generation, capture or the target, because
nothing restores its state.  An integer SEED starts a new run and stays allowed.
```

<a name="sample"></a>
### sample

*Function* · `(spec-designator &key (count 10) seed (branch nil branch-p) (generation-budget nil generation-budget-p) (registry *registry*))`

Return (VALUES VALUES REPORT) for COUNT values generated from SPEC-DESIGNATOR.

```text
VALUES is the sampled list.  REPORT is the generation report for this one
request: the bounded-filter candidate budget, attempts, rejections and phases.

SEED, when supplied, makes the whole sequence reproducible.  BRANCH, when
supplied, samples only the named branch of a tagged union, which is how a caller
aims generation at one alternative; an explicitly supplied NIL is an unknown
branch and is refused rather than read as "no branch requested", so a caller
forwarding a computed branch value is told when it is bad.  GENERATION-BUDGET,
when supplied, is the request-wide bounded-filter candidate budget; explicit zero
is not an omission.  Intended for inspecting what a spec admits, from the REPL or
from an agent.

A COUNT, SEED or GENERATION-BUDGET that is not a nonnegative integer (SEED may
also be NIL) signals INVALID-ARGUMENT before anything is generated.
```

<a name="schema-info"></a>
### schema-info

*Function*

Describe the Lisp record schemas, including the version-two fixture extension.

```text
A completed capture binding is an explicit tagged record

  (:name NAME :availability :collected :value VALUE)

or

  (:name NAME :availability :unavailable :reason :opaque-value :type TYPE)

where :AVAILABILITY is framework metadata and :VALUE is application data.
:VALUE appears only when availability is :COLLECTED, so a legal application
value that happens to look like the unavailable plist is still collected.
:CAPTURE-VALUE-STATES names the :AVAILABILITY values and :CAPTURE-VALUE-KEYS
the record keys.  An :UNAVAILABLE record's :TYPE is ordinary data:
:CAPTURE-VALUE-TYPE-FORMS names its forms -- :NAMED is a named type symbol,
:ANONYMOUS-CLASS is (:kind :anonymous-class :metaclass NAME) for a class with no
name, and :UNKNOWN is the symbol fallback for a type specifier this projection
cannot name -- so a live class object never enters the record.

Every call returns a fresh copy, so a caller may change what it is given.
```

<a name="semantic-data"></a>
### semantic-data

*Function* · `(symbol &key (registry *registry*))`

Return a routing table of what REGISTRY knows about SYMBOL.

```text
  (:symbol <symbol> :package <string-or-nil>
   :spec <symbol-or-nil> :function-spec <symbol-or-nil>
   :property <symbol-or-nil> :properties-about (<symbol> ...))

Every value is a name, or a list of names, never expanded content: pass
:SPEC to SPEC-DATA, and each of :PROPERTIES-ABOUT to PROPERTY-DATA, to fetch
the content itself. cl-mcp runs in the same Lisp image as cl-spec, so a
follow-up lookup is a function call rather than a round trip -- there is no
argument for inlining here that a round trip would otherwise supply. And
PROPERTY-DATA carries a property's body and source form while SPEC-DATA is
small, so inlining either here would make this response's size vary by an
order of magnitude depending on which symbol was asked about.

:SPEC and :FUNCTION-SPEC hold SYMBOL itself when something is registered under
it, NIL otherwise. This is redundant today, since lookup is by identity, but
it keeps the shape stable if lookup ever stops being identity, and lets the
caller pass the value straight into a follow-up call. :PROPERTY holds SYMBOL
when SYMBOL is itself the name of a registered property, which is a different
relationship from :PROPERTIES-ABOUT: the sorted names of properties registered
*about* SYMBOL (see PROPERTIES-FOR). A symbol can be both at once.

:PACKAGE is the name of SYMBOL's home package, or NIL when SYMBOL is
uninterned (specification §8).

SEMANTIC-DATA never signals for an unknown symbol: it returns the full shape
with every value NIL or empty. This is a deliberate asymmetry with SPEC-DATA,
which signals UNKNOWN-SPEC for an unregistered name. Callers such as cl-mcp's
describe_symbol call this on arbitrary symbols, most of which have nothing
registered, so signalling would force every caller to handle a condition for
what is the common case.

That guarantee covers an unknown symbol, not an unknown value: SYMBOL must be
a symbol, and passing anything else signals INVALID-ARGUMENT, a TYPE-ERROR,
before any lookup runs. A caller that takes a name from outside the image --
from JSON, say -- resolves it to a symbol first. Every key listed above is
always present, whatever its value: a key that appears and disappears with its
value would break JSON consumers, matching the rule SPEC-DATA already
follows.
```

<a name="serialize-counterexample-artifact"></a>
### serialize-counterexample-artifact

*Function* · `(artifact)`

Return bounded AV1 wire data, never a Lisp reader form.

<a name="source-location-file"></a>
### source-location-file

*Function* · `(location)`

Return the file namestring recorded in LOCATION, or NIL.
LOCATION may be NIL, in which case NIL is returned.

<a name="source-location-package"></a>
### source-location-package

*Function* · `(location)`

Return the package name recorded in LOCATION, or NIL.
LOCATION may be NIL, in which case NIL is returned.

<a name="spec-data"></a>
### spec-data

*Function* · `(spec-designator &key (registry *registry*))`

Return a plist describing the registered spec named by SPEC-DESIGNATOR.

```text
  (:name <symbol> :entity-kind :spec :kind <keyword> :generator <symbol or NIL>
   <node specific keys> :source-form <form>
   :source-location (:file <string> :package <string>)
   :children (<nested plist> ...))

:CHILDREN is present only on nodes that have children. A constrained LIST-OF or
VECTOR-OF adds :MIN-LENGTH, :MAX-LENGTH and :UNIQUE for the constraints it
declares; an unconstrained collection carries none of them. The root additionally
has :SCHEMA-VERSION, :RECORD-KIND, :ENTITY-KIND, :DEFINITION-DIGEST,
:DEFINITION-DIGEST-COMPLETE, :DEFINITION-DIGEST-COVERS and :CAPABILITIES (see
SCHEMA-INFO, specification §38.1). Children are plain IR projections.

The plist is a fresh copy: changing it does not change the registered spec.
```

<a name="state-post-error-data"></a>
### state-post-error-data

*Function* · `(condition)`

Project CONDITION as the explanation plist a function-check result carries.

```text
The shape is fixed: :KIND is always :STATE-POST-ERROR, :CASE, :INDEX and :FORM
name the offending clause position, and :CONDITION-TYPE and :CONDITION-REPORT
describe the original condition.  Expected values are not extracted.
```

<a name="tagged-union-branch"></a>
### tagged-union-branch

*Function* · `(spec name)`

Return the branch spec of tagged union SPEC named NAME.

```text
Signals INVALID-SPEC-FORM when SPEC is not a tagged union or NAME is unknown, so
a caller aiming generation at one branch is told which branches exist.
```

<a name="trial-observation-arguments"></a>
### trial-observation-arguments

*Function* · `(instance)`

Snapshot of the argument list the invocation received, or NIL.

<a name="trial-observation-arguments-mutated-p"></a>
### trial-observation-arguments-mutated-p

*Function* · `(instance)`

True when the invocation changed the structure of its arguments.

```text
Conses and arrays are compared with SAME-VALUE-P before and after the call.
Arbitrary objects and external state are not checkpointed or compared.
```

<a name="trial-observation-case"></a>
### trial-observation-case

*Function* · `(instance)`

Name of the selected function-spec case, or NIL.

```text
A case-less contract, a precondition refusal and a case-selection error all have
no selected case, so this is NIL for them.  A failure of a selected case carries
the name in its signature as well, which is what keeps shrinking and rechecking
inside one case.

A contract error raised while classifying a selected case still records that
case: the target was called for it, so the failure belongs to it and the case
report must count the call.
```

<a name="trial-observation-condition"></a>
### trial-observation-condition

*Function* · `(instance)`

The condition object the invocation signalled, or NIL.

<a name="trial-observation-condition-report"></a>
### trial-observation-condition-report

*Function* · `(instance)`

Text of CONDITION rendered at observation time, or NIL.

```text
The condition object is retained for inspection, but a report is captured
first because not every condition can be printed again later.
```

<a name="trial-observation-explanation"></a>
### trial-observation-explanation

*Function* · `(instance)`

Structured EXPLAIN-DATA for the failed check, or NIL.

<a name="trial-observation-outcome"></a>
### trial-observation-outcome

*Function* · `(instance)`

Observed outcome plist, or :NOT-COLLECTED when the evaluator did not
report one.

```text
Distinguishes a call that returned zero values from one that returned a single
NIL, which the primary VALUE alone cannot.
```

<a name="trial-observation-reason"></a>
### trial-observation-reason

*Function* · `(instance)`

Machine-readable failure reason keyword, or NIL when the invocation
passed or was rejected.

<a name="trial-observation-signature"></a>
### trial-observation-signature

*Function* · `(instance)`

Failure identity a shrink candidate must preserve, or NIL.

```text
Status and reason alone do not pin a failure down: the signature says which
return spec or postcondition form broke, so shrinking cannot cross from one
failure into another.
```

<a name="trial-observation-state"></a>
### trial-observation-state

*Function* · `(instance)`

State evidence for a :CAPTURE / :STATE-POST trial, or NIL.

```text
A contract that declares neither clause records NIL, so a featureless run's
evidence is unchanged.  The plist carries :CAPTURE and :STATE-POST entries with
the statuses and details fixed by the specification; capture values are copied
with the same evidence snapshot as the other fields.
```

<a name="trial-observation-status"></a>
### trial-observation-status

*Function* · `(instance)`

One of :PASSED, :REJECTED, :FAILED or :ERROR.

<a name="trial-observation-value"></a>
### trial-observation-value

*Function* · `(instance)`

Snapshot of the primary value the invocation returned, or NIL.

<a name="validate"></a>
### validate

*Function* · `(spec-designator value &key (registry *registry*))`

Return VALUE when it satisfies SPEC-DESIGNATOR, otherwise signal SPEC-VIOLATION.

```text
The signalled condition carries the structured error list produced by
EXPLAIN-DATA so that callers do not have to re-run the check.  A value nested
more than *REFERENCE-DEPTH-LIMIT* references deep signals VALIDATION-DEPTH-EXCEEDED,
which is neither an admission nor a SPEC-VIOLATION.
```

<a name="validp"></a>
### validp

*Function* · `(spec-designator value &key (registry *registry*))`

Return true when VALUE satisfies the spec named by SPEC-DESIGNATOR.

```text
SPEC-DESIGNATOR is either a symbol naming a registered spec or a spec object.
Signals UNKNOWN-SPEC when a symbol resolves to nothing, and
VALIDATION-DEPTH-EXCEEDED, rather than answering, when VALUE is nested more than
*REFERENCE-DEPTH-LIMIT* references deep.
```


## Generic functions

<a name="backend-capabilities"></a>
### backend-capabilities

*Generic function* · `(backend spec &key registry)`

Describe generation and shrinking with the spec object SPEC as the root.
Resolve a registered spec name with FIND-SPEC. For an enclosing property's input
schema, consult PROPERTY-DATA or the run's RESULT-DATA. Probing capabilities
does not draw values or run user predicates.

<a name="backend-default-trials"></a>
### backend-default-trials

*Generic function* · `(backend)`

Return the trial count BACKEND uses when a property names none.

```text
The core cannot read check-it's own default, so the backend answers for it.
```

<a name="compile-generator"></a>
### compile-generator

*Generic function* · `(backend spec &key context options)`

Compile SPEC into a BACKEND-specific generator object.

```text
CONTEXT carries resolution state such as the registry; OPTIONS carries
generation parameters such as size limits.  The returned object is opaque to
everything except BACKEND and GENERATE-VALUE.
```

<a name="coverage-data"></a>
### coverage-data

*Generic function* · `(result)`

Return copied saved coverage facts without executing or resolving definitions.

<a name="definition-description"></a>
### definition-description

*Generic function* · `(definition)`

Return values: declaration data, ordered child definitions,
registry links as (KIND . NAME) pairs, and whether the stored description is complete.
Do not invoke user code. Source locations and capabilities are excluded.

<a name="definition-validation-slots"></a>
### definition-validation-slots

*Generic function* · `(object)`

Append participating slot names from a definition and its subclasses.

<a name="evaluate-trial"></a>
### evaluate-trial

*Generic function* · `(property arguments &key context)`

Evaluate PROPERTY once, returning status, reason, signature,
explanation, condition and value. Status is :passed, :rejected, :failed or :error.
The optional seventh value is the captured target call outcome; the optional
eighth names the selected function-spec case, or NIL when none was selected; the
optional ninth is the failure phase the classifier recorded, or NIL for a target
observation.  A classifier records :CASE-SELECTION only when selection itself
failed, so nothing infers a phase from a condition's class; it records :CAPTURE
for a capture form that signalled and :STATE-POST for a state-post form that
failed or signalled, and only the latter means the target was called.  The
optional tenth is the trial's state evidence plist, or NIL when the contract
declares neither :CAPTURE nor :STATE-POST.
The first six keep their established meaning, so an existing specialization that
returns only those stays valid.
Backends call OBSERVE-TRIAL to capture these values with the input snapshot.
Specializations must classify during this invocation, never by rerunning it.

<a name="function-check-result-budget"></a>
### function-check-result-budget

*Generic function* · `(result)`

Return the trial budget stored in the shared property result.

<a name="generate-value"></a>
### generate-value

*Generic function* · `(backend compiled-generator &key seed)`

Produce one value from COMPILED-GENERATOR using BACKEND.

```text
SEED, when supplied, makes the value reproducible (specification §15).
```

<a name="invalid-coverage-options-reason"></a>
### invalid-coverage-options-reason

*Generic function* · `(condition)`

Return the reason coverage options were refused.

<a name="invalid-evidence-policy-reason"></a>
### invalid-evidence-policy-reason

*Generic function* · `(condition)`

Return the reason an evidence policy was refused.

<a name="observe-trial"></a>
### observe-trial

*Generic function* · `(property arguments &key context)`

Observe one execution input through its property's trial lifecycle.

<a name="property-argument-schema"></a>
### property-argument-schema

*Generic function* · `(property)`

Return the whole positional argument tuple spec compiled by a backend.

<a name="property-call-arguments-p"></a>
### property-call-arguments-p

*Generic function* · `(property arguments)`

Check raw call shape without running argument predicates or target code.

<a name="property-named-arguments"></a>
### property-named-arguments

*Generic function* · `(property arguments)`

Project raw call arguments to a plist of contract variable bindings.

<a name="property-result-entity-kind"></a>
### property-result-entity-kind

*Generic function* · `(result)`

Return :PROPERTY or :FUNCTION-SPEC, independently of author classification.

<a name="registry-clear"></a>
### registry-clear

*Generic function* · `(registry)`

Remove every entry from REGISTRY and return REGISTRY.

<a name="registry-find-function-spec"></a>
### registry-find-function-spec

*Generic function* · `(registry name)`

Return the function spec registered in REGISTRY under NAME.
Returns two values: the function spec (NIL when absent) and a found-p boolean.

<a name="registry-find-generator"></a>
### registry-find-generator

*Generic function* · `(registry name)`

Return the custom generator registered in REGISTRY under NAME.
Returns two values: the generator (NIL when absent) and a found-p boolean.

<a name="registry-find-property"></a>
### registry-find-property

*Generic function* · `(registry name)`

Return the property registered in REGISTRY under NAME.
Returns two values: the property (NIL when absent) and a found-p boolean.

<a name="registry-find-spec"></a>
### registry-find-spec

*Generic function* · `(registry name)`

Return the spec registered in REGISTRY under NAME.
Returns two values: the spec (NIL when absent) and a found-p boolean.

<a name="registry-list-function-specs"></a>
### registry-list-function-specs

*Generic function* · `(registry)`

Return the names of every function spec in REGISTRY, sorted.

<a name="registry-list-generators"></a>
### registry-list-generators

*Generic function* · `(registry)`

Return the names of every custom generator in REGISTRY, sorted.

<a name="registry-list-properties"></a>
### registry-list-properties

*Generic function* · `(registry)`

Return the names of every property in REGISTRY, sorted.

<a name="registry-list-specs"></a>
### registry-list-specs

*Generic function* · `(registry)`

Return the names of every spec in REGISTRY, sorted.

<a name="registry-properties-for"></a>
### registry-properties-for

*Generic function* · `(registry target)`

Return the names of properties registered against TARGET,
sorted.

<a name="registry-properties-with-tag"></a>
### registry-properties-with-tag

*Generic function* · `(registry tag)`

Return the names of properties carrying TAG, sorted.

<a name="registry-register-function-spec"></a>
### registry-register-function-spec

*Generic function* · `(registry name function-spec)`

Register FUNCTION-SPEC in REGISTRY under NAME, replacing any
previous definition.  Returns FUNCTION-SPEC.

<a name="registry-register-generator"></a>
### registry-register-generator

*Generic function* · `(registry name generator)`

Register GENERATOR in REGISTRY under NAME, replacing any
previous definition.  Returns GENERATOR.

<a name="registry-register-property"></a>
### registry-register-property

*Generic function* · `(registry name property &key targets tags)`

Register PROPERTY in REGISTRY under NAME.

```text
TARGETS is a list of symbols the property is about; TAGS is a list of tag
designators.  Reverse lookup uses their keys at the time of registration,
including when the caller later reuses either list.  Re-registering a name
replaces the previous definition and drops its stale index entries.
Returns PROPERTY.
```

<a name="registry-register-spec"></a>
### registry-register-spec

*Generic function* · `(registry name spec)`

Register SPEC in REGISTRY under NAME, replacing any previous
definition.  Returns SPEC.

<a name="run-generated-test"></a>
### run-generated-test

*Generic function* · `(backend property &key options)`

Run PROPERTY and return a validated backend outcome plist.
OPTIONS must contain :TRIALS, a nonnegative integer budget, and may carry :REGISTRY.
The outcome requires :STATUS (:passed, :failed, :error, :skipped or :timeout)
and :TRIALS, the count of completed ordinary trials, at most the budget.
An owned :TIMEOUT record identifies an unfinished phase and the trial reached.
:REJECTED counts precondition refusals in generated trials, excluding shrinking.
Admit generated arguments against PROPERTY-ARGUMENT-SCHEMA before invoking the body or target.
Reuse the generator's whole-call check when it has already admitted the draw.
Optional :CAPABILITIES reports :GENERATION and :SHRINKING from the actual compiled
generator, captured before trials; absent/NIL leaves result capabilities unknown.
Failures require :FAILURE (a TRIAL-OBSERVATION), :SHRUNK-OUTCOME (:none, :used or
:different-failure), and optionally :SHRUNK-FAILURE (an observed matching failure).
Only :used carries a shrink observation. Status describes the selected observation.
Backends must use OBSERVE-TRIAL, preserve original evidence, and never label an
untested shrink return value as a counterexample. :PASSED consumes the full budget.

<a name="spec-children"></a>
### spec-children

*Generic function* · `(spec)`

Return the child specs of SPEC as a list, in definition order.

```text
Leaf nodes return NIL.  Callers use this to walk the IR without knowing which
slot a particular class stores its children in.
```

<a name="spec-kind"></a>
### spec-kind

*Generic function* · `(spec)`

Return the canonical keyword identifying SPEC's node type.

```text
The keyword is part of the public introspection contract: SPEC-DATA and the
MCP/JSON projections use it as the discriminator, so it must stay stable even
if class names change.
```

<a name="unsupported-coverage-operation-reason"></a>
### unsupported-coverage-operation-reason

*Generic function* · `(condition)`

Return the unsupported coverage operation's reason.

<a name="validate-definition"></a>
### validate-definition

*Generic function* · `(object)`

Validate and normalize a definition, returning OBJECT.


## Accessors

<a name="call-check-result-arguments"></a>
### call-check-result-arguments

*Accessor* of `call-check-result` · `(object)`

Snapshot of the raw argument list the caller supplied.

<a name="call-check-result-definition"></a>
### call-check-result-definition

*Accessor* of `call-check-result` · `(object)`

Version 1 declaration metadata captured before the call.

```text
The same envelope DEFINITION-METADATA builds for a definition: schema version,
digest and its completeness, omissions, exclusions, capabilities and any state
constraints.  The digest identifies the declaration and the dependencies it
names, never the target implementation.
```

<a name="call-check-result-name"></a>
### call-check-result-name

*Accessor* of `call-check-result` · `(object)`

Symbol naming the Function Spec that was checked.

<a name="call-check-result-observation"></a>
### call-check-result-observation

*Accessor* of `call-check-result` · `(object)`

The TRIAL-OBSERVATION the shared single-trial path recorded.

```text
It carries the same status, reason, failure identity, explanation, condition,
observed outcome, values, selected case and state evidence a generated trial
records, so both public entry points agree for the same invocation.
```

<a name="call-check-result-source-form"></a>
### call-check-result-source-form

*Accessor* of `call-check-result` · `(object)`

The contract's source form as it was when the check ran.

<a name="capture-error-binding"></a>
### capture-error-binding

*Accessor* of `capture-error` · `(condition)`

Name of the :capture binding whose form signalled.

<a name="capture-error-captured"></a>
### capture-error-captured

*Accessor* of `capture-error` · `(condition)`

Ordered per-binding records completed before the failure.
Each record is (:name NAME :availability :collected :value VALUE) or
(:name NAME :availability :unavailable :reason :opaque-value :type TYPE).
TYPE is ordinary data -- a named type symbol, or
(:kind :anonymous-class :metaclass NAME) for a class with no name -- never a
live class object.
Only the bindings that finished are present; a later binding is never shown as
obtained, and a captured NIL is a :collected record with a NIL value rather
than an absence.  A value the diagnostic projection cannot preserve, or that
contains one at any depth, is reported unavailable whole and claims no :value
rather than exposing a live reference.

<a name="capture-error-function"></a>
### capture-error-function

*Accessor* of `capture-error` · `(condition)`

Name of the function whose contract was being checked.

<a name="capture-error-index"></a>
### capture-error-index

*Accessor* of `capture-error` · `(condition)`

Zero-based declaration position of the failing binding.

<a name="capture-error-original-condition"></a>
### capture-error-original-condition

*Accessor* of `capture-error` · `(condition)`

Condition the capture form signalled, or NIL.
Kept as a condition object for inspection; the explanation carries its type and
report text so evidence survives a condition that cannot be printed again.

<a name="case-selection-error-case"></a>
### case-selection-error-case

*Accessor* of `case-selection-error` · `(condition)`

Case whose :WHEN signalled, for :CASE-GUARD-ERROR.  NIL otherwise.

<a name="case-selection-error-cases"></a>
### case-selection-error-cases

*Accessor* of `case-selection-error` · `(condition)`

Case names that matched more than once, for :AMBIGUOUS-CASE.
NIL for the other kinds.

<a name="case-selection-error-function"></a>
### case-selection-error-function

*Accessor* of `case-selection-error` · `(condition)`

Name of the function whose contract was being checked.

<a name="case-selection-error-kind"></a>
### case-selection-error-kind

*Accessor* of `case-selection-error` · `(condition)`

:NO-MATCHING-CASE, :AMBIGUOUS-CASE or :CASE-GUARD-ERROR.

<a name="case-selection-error-original-condition"></a>
### case-selection-error-original-condition

*Accessor* of `case-selection-error` · `(condition)`

Condition the case guard signalled, or NIL.
Kept as a condition object for inspection; the explanation carries its type and
report text so evidence survives a condition that cannot be printed again.

<a name="custom-generator-documentation"></a>
### custom-generator-documentation

*Accessor* of `custom-generator` · `(object)`

The definition's docstring, or NIL.

<a name="custom-generator-function"></a>
### custom-generator-function

*Accessor* of `custom-generator` · `(object)`

Function of no arguments returning one generated
value.  The backend calls it once per draw.

<a name="custom-generator-name"></a>
### custom-generator-name

*Accessor* of `custom-generator` · `(object)`

Symbol this generator is registered under.  A spec
names it in a (:GENERATOR NAME) clause, and the backend resolves that name in
the same registry the spec was resolved in.

<a name="custom-generator-shrinker"></a>
### custom-generator-shrinker

*Accessor* of `custom-generator` · `(object)`

Optional function returning an ordered finite list of shrink candidates.

<a name="custom-generator-source-form"></a>
### custom-generator-source-form

*Accessor* of `custom-generator` · `(object)`

The whole DEFGENERATOR form, kept verbatim.

<a name="custom-generator-source-location"></a>
### custom-generator-source-location

*Accessor* of `custom-generator` · `(object)`

Source location plist, or NIL.

<a name="function-check-result-case-report"></a>
### function-check-result-case-report

*Accessor* of `function-check-result` · `(object)`

Per-case report of this run, or :NOT-COLLECTED.

```text
A plist with :SELECTION :EXCLUSIVE, :UNIT :NORMAL-TRIALS, :DECLARED-CASES,
:CASES, :CASE-SELECTION-ERRORS, :CAPTURE-ERRORS and :NEVER-CALLED; see
CHECK-FUNCTION.  The
counters come from the run's own ordinary trials and are snapshotted onto the
result, so two runs of one contract never share them.  A result that did not go
through a function-check run, and one whose backend never opened trial
reporting, both say :NOT-COLLECTED rather than reporting measured zeros.  A
participating backend opens reporting before its first draw, so zero trials and
a first draw that exhausted the generation budget report known zeros.

A trial that reached the target is counted for its selected case even when
classifying the result signalled, because the call happened and the case owned
it.  A case-selection error called no target, so it is counted separately and
never appears as a call of any case.  A capture failure called no target either:
it counts in :CAPTURE-ERRORS and is not a case-selection error.

:STATUS :PASSED means no violation was observed in the trials that ran.  It does
not mean every declared case ran; read :NEVER-CALLED before drawing that
conclusion.
```

<a name="function-check-result-explanation"></a>
### function-check-result-explanation

*Accessor* of `function-check-result` · `(object)`

EXPLAIN-DATA for :RETURN-SPEC or :CONDITION-SPEC failures.
For :MISSING-CONDITION, a plist with the :EXPECTED descriptor. Otherwise NIL.
The data explains which part of the declared outcome the invocation missed.

<a name="function-check-result-failure-reason"></a>
### function-check-result-failure-reason

*Accessor* of `function-check-result` · `(object)`

Which half of the contract broke:
:RETURN-SPEC, :POSTCONDITION, :MISSING-CONDITION, :CONDITION-SPEC,
:CONDITION, :CONTRACT-ERROR, or NIL.

```text
:CONTRACT-ERROR is not a half breaking: the contract's own predicate or spec
signalled on the value the function returned, so the fault may be either
side's.

It describes the counterexample this result puts forward -- the shrunk one
when there is one, the original otherwise -- and the status agrees with it.

There is no :PRECONDITION: the trial predicate answers true for every input
:PRE refuses, so one can never be the reason a run failed.

NIL on a passing or skipped run. Failure reasons come from the recorded
invocation, including for a function that would not answer the same way twice.
```

<a name="function-check-result-rejected"></a>
### function-check-result-rejected

*Accessor* of `function-check-result` · `(object)`

Generated argument lists the preconditions refused.

```text
TRIALS counts what the backend generated (§19, §73.3). TRIALS minus this
rejection count can include trials that stopped before case selection, such
as capture failures. Read FUNCTION-CHECK-RESULT-CASE-REPORT for target calls
and outcomes per case in ordinary trials.
```

<a name="function-check-result-shrunk-outcome"></a>
### function-check-result-shrunk-outcome

*Accessor* of `function-check-result` · `(object)`

What became of the shrink candidate: :USED, :NONE or
:DIFFERENT-FAILURE, or NIL when no failure was reported.

```text
A NIL SHRUNK-COUNTEREXAMPLE cannot say this on its own -- it reads the same
whether the shrinker found nothing smaller or produced a candidate the checker
refused to put forward -- and on a failing contract run the second reading is the
common one.  :USED means the value in SHRUNK-COUNTEREXAMPLE is the candidate.
:DIFFERENT-FAILURE means incompatible failures were rejected and no matching
reduction was observed. :NONE means no reduction was observed, including when
there were no arguments, shrinking was disabled, or argument mutation stopped it.
When a matching candidate is observed, :USED takes precedence over earlier
rejections. The original evidence remains available in every case.
```

<a name="function-check-result-source-form"></a>
### function-check-result-source-form

*Accessor* of `function-check-result` · `(object)`

The contract's own source form, as it was when
the run started.

```text
The run holds the contract by identity, but the result identified it only by
name.  Re-registering that name -- a reload, an edit -- leaves the result
saying "F passed" while the contract now under F is one F fails, with nothing
to notice it by.
```

<a name="function-spec-argument-generator"></a>
### function-spec-argument-generator

*Accessor* of `function-spec` · `(object)`

Name of a registered no-argument generator returning
the entire positional argument list, or NIL for independent argument generation.
Each draw is checked against the argument specs before preconditions or the target.

<a name="function-spec-argument-specs"></a>
### function-spec-argument-specs

*Accessor* of `function-spec` · `(object)`

Required (PARAMETER SPEC) pairs followed optionally by
&amp;OPTIONAL (PARAMETER SPEC [SUPPLIED-P]) and &amp;KEY ((:KEY PARAMETER) SPEC [SUPPLIED-P])
declarations. &amp;REST (PARAMETER WHOLE-LIST-SPEC) captures the raw remaining tail
before &amp;KEY. A terminal &amp;ALLOW-OTHER-KEYS permits extra keys. SPEC is normalized
to Semantic IR. Parameter and supplied-variable names are unique. Omitted values
bind to NIL in predicates without evaluating target defaults.

<a name="function-spec-documentation"></a>
### function-spec-documentation

*Accessor* of `function-spec` · `(object)`

Docstring of the contract, or NIL.

```text
This is the contract's own prose, not the function's: it says what the contract
claims, which is what an agent asking "what may I pass here" needs.
```

<a name="function-spec-fixture"></a>
### function-spec-fixture

*Accessor* of `function-spec` · `(object)`

Explicit recipe fixture, or NIL.

<a name="function-spec-metadata"></a>
### function-spec-metadata

*Accessor* of `function-spec` · `(object)`

Arbitrary plist for callers and future extensions.

<a name="function-spec-name"></a>
### function-spec-name

*Accessor* of `function-spec` · `(object)`

Package-qualified symbol naming the specified function.

<a name="function-spec-post-value-variables"></a>
### function-spec-post-value-variables

*Accessor* of `function-spec` · `(object)`

Use :PRIMARY for legacy post predicates, or an explicit
list of return names. Explicit predicates receive the full values list first.

<a name="function-spec-postcondition-function"></a>
### function-spec-postcondition-function

*Accessor* of `function-spec` · `(object)`

Compiled predicate over the return
value followed by the parameters, true when every :POST form holds, or NIL when
the contract has no :POST. To identify a failed form for shrinking, return
(values nil index :cl-spec-post-form-failure), where INDEX is its zero-based
position in POSTCONDITIONS. A one-value predicate remains valid, but its failures
have unknown form identity and cannot be accepted as shrink reductions.

<a name="function-spec-postconditions"></a>
### function-spec-postconditions

*Accessor* of `function-spec` · `(object)`

The :POST forms as written, kept for reading.
POSTCONDITION-FUNCTION is what actually runs.

<a name="function-spec-precondition-function"></a>
### function-spec-precondition-function

*Accessor* of `function-spec` · `(object)`

Compiled predicate over the parameters,
true when every :PRE form holds, or NIL when the contract has no :PRE.
DEFSPEC-FUNCTION compiles it so that a refusal returns
(values nil index :cl-spec-pre-form-failure), where INDEX is the zero-based
position of the first :PRE form that did not hold; a hand-built predicate may
return a plain NIL, and then no form is named.

```text
Compiled at macroexpansion time rather than interpreted at check time, because
§60 forbids runtime EVAL and a stored form cannot otherwise be run.
```

<a name="function-spec-preconditions"></a>
### function-spec-preconditions

*Accessor* of `function-spec` · `(object)`

The :PRE forms as written, kept for reading
(specification §19).  PRECONDITION-FUNCTION is what actually runs.

<a name="function-spec-return-spec"></a>
### function-spec-return-spec

*Accessor* of `function-spec` · `(object)`

Semantic IR object the return value must
satisfy, from :RETURNS, or NIL when the contract names none.

<a name="function-spec-signal-spec"></a>
### function-spec-signal-spec

*Accessor* of `function-spec` · `(object)`

Normalized spec required of an error escaping the target,
or NIL for an ordinary return contract. Normal return violates a signal contract.
Mutually exclusive with return-spec and postconditions. PROGRAM-ERROR and
UNDEFINED-FUNCTION are reserved execution failures, never accepted by this spec.

<a name="function-spec-source-form"></a>
### function-spec-source-form

*Accessor* of `function-spec` · `(object)`

The whole DEFSPEC-FUNCTION form, kept verbatim.

<a name="function-spec-source-location"></a>
### function-spec-source-location

*Accessor* of `function-spec` · `(object)`

Source location plist, or NIL.

<a name="generation-budget-exhausted-report"></a>
### generation-budget-exhausted-report

*Accessor* of `generation-budget-exhausted` · `(condition)`

Immutable snapshot of the request's generation report
at the moment the budget was exhausted.

<a name="generation-budget-exhausted-request"></a>
### generation-budget-exhausted-request

*Accessor* of `generation-budget-exhausted` · `(condition)`

Identity of the generation request whose budget ran out.

```text
Compared by the runner against the request it owns, so an inner public request's
or a target's condition of the same class is not misread as this request's own
depletion.  The live object is internal state, never wire metadata.
```

<a name="generator-unavailable-argument"></a>
### generator-unavailable-argument

*Accessor* of `generator-unavailable` · `(condition)`

Name of the property or function argument whose spec could
not be generated, or NIL when the request was not for an argument (SAMPLE).

<a name="generator-unavailable-kind"></a>
### generator-unavailable-kind

*Accessor* of `generator-unavailable` · `(condition)`

Keyword classifying the refusal, for a caller that dispatches on it:
:NO-STRATEGY (the node type has no generation strategy), :UNSUPPORTED-TYPE (no
generator for this Common Lisp type), :EMPTY-DOMAIN (the spec admits too few
values to draw what is asked), :UNREGISTERED-GENERATOR (a named custom generator
is not registered), :RECURSIVE-SPEC, :RANGE-TOO-WIDE, :UNIQUE-DOMAIN (UNIQUE
cannot enumerate the element domain), :AMBIGUOUS-GENERATOR (several AND
conjuncts name a custom generator), :REJECTED-DRAWS (generated values kept
failing the declared constraints) or :BUDGET-EXHAUSTED (a request-owned candidate
budget ran out; always the kind of GENERATION-BUDGET-EXHAUSTED).

<a name="generator-unavailable-reason"></a>
### generator-unavailable-reason

*Accessor* of `generator-unavailable` · `(condition)`

Human readable explanation, or NIL.

<a name="generator-unavailable-spec"></a>
### generator-unavailable-spec

*Accessor* of `generator-unavailable` · `(condition)`

Spec no generator could be derived from: the innermost node
that refused, which is not necessarily the spec the caller asked for.

<a name="invalid-argument-argument"></a>
### invalid-argument-argument

*Accessor* of `invalid-argument` · `(condition)`

Keyword or symbol naming the refused parameter.

<a name="invalid-argument-operator"></a>
### invalid-argument-operator

*Accessor* of `invalid-argument` · `(condition)`

Name of the public operator that refused the argument.

<a name="invalid-argument-reason"></a>
### invalid-argument-reason

*Accessor* of `invalid-argument` · `(condition)`

Why the value was refused when its type alone does not say,
or NIL.

<a name="invalid-backend-result-reason"></a>
### invalid-backend-result-reason

*Accessor* of `invalid-backend-result` · `(condition)`

Why the backend's returned value is invalid.

<a name="invalid-call-arguments-arguments"></a>
### invalid-call-arguments-arguments

*Accessor* of `invalid-call-arguments` · `(condition)`

Raw argument list the caller supplied.

<a name="invalid-call-arguments-errors"></a>
### invalid-call-arguments-errors

*Accessor* of `invalid-call-arguments` · `(condition)`

Structured EXPLAIN-DATA errors for the refused argument list.

<a name="invalid-call-arguments-function"></a>
### invalid-call-arguments-function

*Accessor* of `invalid-call-arguments` · `(condition)`

Name of the function spec the raw call was checked against.

<a name="invalid-call-arguments-reason"></a>
### invalid-call-arguments-reason

*Accessor* of `invalid-call-arguments` · `(condition)`

Which admission rule the list broke: :SHAPE or :ARGUMENT-SPEC.

<a name="invalid-counterexample-artifact-reason"></a>
### invalid-counterexample-artifact-reason

*Accessor* of `invalid-counterexample-artifact` · `(condition)`

Why the serialized artifact cannot be accepted.

<a name="invalid-function-spec-form-form"></a>
### invalid-function-spec-form-form

*Accessor* of `invalid-function-spec-form` · `(condition)`

The clause, or the slot value, that could not be accepted.

<a name="invalid-function-spec-form-reason"></a>
### invalid-function-spec-form-reason

*Accessor* of `invalid-function-spec-form` · `(condition)`

Human readable explanation, or NIL.

<a name="invalid-generated-arguments-errors"></a>
### invalid-generated-arguments-errors

*Accessor* of `invalid-generated-arguments` · `(condition)`

Local argument-schema errors from the admission check.

<a name="invalid-generated-arguments-generator"></a>
### invalid-generated-arguments-generator

*Accessor* of `invalid-generated-arguments` · `(condition)`

Name of the whole-argument generator, or NIL for independent draws.

<a name="invalid-generated-arguments-reason"></a>
### invalid-generated-arguments-reason

*Accessor* of `invalid-generated-arguments` · `(condition)`

Why the generated value cannot be used as arguments.

<a name="invalid-generated-arguments-value"></a>
### invalid-generated-arguments-value

*Accessor* of `invalid-generated-arguments` · `(condition)`

Snapshot of the generated argument list before validation.

<a name="invalid-generator-form-form"></a>
### invalid-generator-form-form

*Accessor* of `invalid-generator-form` · `(condition)`

The DEFGENERATOR form that could not be accepted.

<a name="invalid-generator-form-reason"></a>
### invalid-generator-form-reason

*Accessor* of `invalid-generator-form` · `(condition)`

Human readable explanation, or NIL.

<a name="invalid-property-form-form"></a>
### invalid-property-form-form

*Accessor* of `invalid-property-form` · `(condition)`

The rejected DEFPROPERTY name, bindings, body, or option clause.

<a name="invalid-property-form-reason"></a>
### invalid-property-form-reason

*Accessor* of `invalid-property-form` · `(condition)`

Human readable explanation, or NIL.

<a name="invalid-spec-form-form"></a>
### invalid-spec-form-form

*Accessor* of `invalid-spec-form` · `(condition)`

The spec DSL form that could not be normalized.

<a name="invalid-spec-form-reason"></a>
### invalid-spec-form-reason

*Accessor* of `invalid-spec-form` · `(condition)`

Human readable explanation, or NIL.

<a name="not-implemented-operator"></a>
### not-implemented-operator

*Accessor* of `not-implemented` · `(condition)`

Symbol naming the operator that is still a stub.

<a name="property-arguments"></a>
### property-arguments

*Accessor* of `property` · `(object)`

List of (VARIABLE SPEC) bindings the generator
fills in.  SPEC is a normalized Semantic IR object; a spec written as a bare
symbol becomes a REFERENCE-SPEC, so a property may name a spec defined later.

<a name="property-body"></a>
### property-body

*Accessor* of `property` · `(object)`

Forms of the property predicate, kept verbatim so that
introspection can show the author's source.

<a name="property-documentation"></a>
### property-documentation

*Accessor* of `property` · `(object)`

Human readable description, or NIL.

<a name="property-function"></a>
### property-function

*Accessor* of `property` · `(object)`

The predicate compiled from BODY.
Kept alongside BODY rather than instead of it: a compiled function cannot be
read, and reading the property is half of what it is for (specification §39).

<a name="property-kind"></a>
### property-kind

*Accessor* of `property` · `(object)`

Classification keyword such as :INVARIANT or
:ROUND-TRIP (specification §6).

<a name="property-metadata"></a>
### property-metadata

*Accessor* of `property` · `(object)`

Arbitrary plist for callers and future extensions.

<a name="property-name"></a>
### property-name

*Accessor* of `property` · `(object)`

Package-qualified symbol naming this property.

<a name="property-result-budget"></a>
### property-result-budget

*Accessor* of `property-result` · `(object)`

Resolved trial budget, or NIL on a manually built result.

<a name="property-result-condition"></a>
### property-result-condition

*Accessor* of `property-result` · `(object)`

Condition retained from the trial or a run-level error, or NIL.

<a name="property-result-counterexample"></a>
### property-result-counterexample

*Accessor* of `property-result` · `(object)`

Arguments of the first failing trial.

<a name="property-result-elapsed"></a>
### property-result-elapsed

*Accessor* of `property-result` · `(object)`

Wall clock seconds the run took, or NIL.

<a name="property-result-failure-evidence"></a>
### property-result-failure-evidence

*Accessor* of `property-result` · `(object)`

Observation from the original failing trial.

<a name="property-result-failure-phase"></a>
### property-result-failure-phase

*Accessor* of `property-result` · `(object)`

The backend phase when a generation budget or deadline was exhausted.

<a name="property-result-generation-report"></a>
### property-result-generation-report

*Accessor* of `property-result` · `(object)`

Bounded-filter generation report captured by the backend,
or :NOT-COLLECTED when the backend did not collect one.

<a name="property-result-options"></a>
### property-result-options

*Accessor* of `property-result` · `(object)`

Caller options captured before backend execution.

<a name="property-result-profile"></a>
### property-result-profile

*Accessor* of `property-result` · `(object)`

Effective profile the run resolved its trial count from.
TRIALS records only the trial the run stopped at, not the budget it was
allowed, and that budget cannot be recovered from it -- REPLAY-PROPERTY needs
this slot to reproduce a run faithfully when it is handed the result instead
of the bare seed.

<a name="property-result-property"></a>
### property-result-property

*Accessor* of `property-result` · `(object)`

Name of the property that was run.

<a name="property-result-provenance"></a>
### property-result-provenance

*Accessor* of `property-result` · `(object)`

Run environment captured before execution; unknown fields are explicit.

<a name="property-result-rejected"></a>
### property-result-rejected

*Accessor* of `property-result` · `(object)`

Generated trials refused before invoking a function target.

<a name="property-result-schema-metadata"></a>
### property-result-schema-metadata

*Accessor* of `property-result` · `(object)`

Definition metadata captured before the run, or NIL.

<a name="property-result-seed"></a>
### property-result-seed

*Accessor* of `property-result` · `(object)`

Random seed the run started from, for replay.

<a name="property-result-shrink-report"></a>
### property-result-shrink-report

*Accessor* of `property-result` · `(object)`

Candidate count, budget and termination captured by the backend.

<a name="property-result-shrunk-counterexample"></a>
### property-result-shrunk-counterexample

*Accessor* of `property-result` · `(object)`

Observed failing arguments accepted during shrinking.
The failure identity matches the original trial. This is not a proof of global
minimality; NIL means no observed reduction was accepted.

<a name="property-result-shrunk-evidence"></a>
### property-result-shrunk-evidence

*Accessor* of `property-result` · `(object)`

Observed accepted shrink, or NIL.

<a name="property-result-shrunk-outcome"></a>
### property-result-shrunk-outcome

*Accessor* of `property-result` · `(object)`

:USED, :NONE or :DIFFERENT-FAILURE on a failure, else NIL.

<a name="property-result-status"></a>
### property-result-status

*Accessor* of `property-result` · `(object)`

One of :PASSED, :FAILED, :ERROR, :SKIPPED, :TIMEOUT or :PENDING.

<a name="property-result-trials"></a>
### property-result-trials

*Accessor* of `property-result` · `(object)`

Number of trials actually executed.

<a name="property-source-form"></a>
### property-source-form

*Accessor* of `property` · `(object)`

The whole DEFPROPERTY form, kept verbatim.

<a name="property-source-location"></a>
### property-source-location

*Accessor* of `property` · `(object)`

Source location plist, or NIL.

<a name="property-tags"></a>
### property-tags

*Accessor* of `property` · `(object)`

Tag designators, indexed for reverse lookup.

<a name="property-targets"></a>
### property-targets

*Accessor* of `property` · `(object)`

Symbols this property is about, from :ABOUT.
Indexed for reverse lookup.

<a name="property-trials"></a>
### property-trials

*Accessor* of `property` · `(object)`

Per-profile trial counts, for example
(:SMOKE 10 :NORMAL 100) (specification §33).

<a name="spec-description"></a>
### spec-description

*Accessor* of `spec` · `(object)`

Human readable description, or NIL.

<a name="spec-generator-name"></a>
### spec-generator-name

*Accessor* of `spec` · `(object)`

Symbol naming a custom generator, defined with
DEFGENERATOR, that produces this spec's values; or NIL when the backend derives
one from the spec itself (specification §11).

```text
Attached to the top level node only, like NAME and SOURCE-LOCATION: a
(:GENERATOR NAME) clause belongs to the definition, not to each conjunct of it.
```

<a name="spec-metadata"></a>
### spec-metadata

*Accessor* of `spec` · `(object)`

Arbitrary plist for callers and future extensions.

<a name="spec-name"></a>
### spec-name

*Accessor* of `spec` · `(object)`

Package-qualified symbol this spec is registered under,
or NIL for an anonymous inline spec.

<a name="spec-source-form"></a>
### spec-source-form

*Accessor* of `spec` · `(object)`

Original DSL s-expression this spec was
normalized from.  Kept verbatim so introspection can show what the author
wrote rather than what the normalizer produced.

<a name="spec-source-location"></a>
### spec-source-location

*Accessor* of `spec` · `(object)`

Source location plist as produced by
CL-SPEC/SRC/UTILS/SOURCE-LOCATION:CURRENT-SOURCE-LOCATION, or NIL.

<a name="spec-violation-errors"></a>
### spec-violation-errors

*Accessor* of `spec-violation` · `(condition)`

Structured error list as produced by EXPLAIN-DATA.

<a name="spec-violation-path"></a>
### spec-violation-path

*Accessor* of `spec-violation` · `(condition)`

Path from the root value down to the failing part.

<a name="spec-violation-spec"></a>
### spec-violation-spec

*Accessor* of `spec-violation` · `(condition)`

Spec designator the value was checked against.

<a name="spec-violation-value"></a>
### spec-violation-value

*Accessor* of `spec-violation` · `(condition)`

Value that failed the check.

<a name="state-post-error-case"></a>
### state-post-error-case

*Accessor* of `state-post-error` · `(condition)`

Selected case name, or NIL for a case-less contract.

<a name="state-post-error-form"></a>
### state-post-error-form

*Accessor* of `state-post-error` · `(condition)`

The :state-post form that signalled.

<a name="state-post-error-function"></a>
### state-post-error-function

*Accessor* of `state-post-error` · `(condition)`

Name of the function whose contract was being checked.

<a name="state-post-error-index"></a>
### state-post-error-index

*Accessor* of `state-post-error` · `(condition)`

Zero-based position of the :state-post form that signalled.

<a name="state-post-error-original-condition"></a>
### state-post-error-original-condition

*Accessor* of `state-post-error` · `(condition)`

Condition the state-post form signalled, or NIL.
Kept as a condition object for inspection; the explanation carries its type and
report text so evidence survives a condition that cannot be printed again.

<a name="unknown-function-spec-name"></a>
### unknown-function-spec-name

*Accessor* of `unknown-function-spec` · `(condition)`

Symbol that has no registered function spec.

<a name="unknown-property-name"></a>
### unknown-property-name

*Accessor* of `unknown-property` · `(condition)`

Symbol that is not registered as a property.

<a name="unknown-spec-name"></a>
### unknown-spec-name

*Accessor* of `unknown-spec` · `(condition)`

Symbol that is not registered as a spec.

<a name="unsupported-stateful-operation-function"></a>
### unsupported-stateful-operation-function

*Accessor* of `unsupported-stateful-operation` · `(condition)`

Name of the state-observing function spec.

<a name="unsupported-stateful-operation-operation"></a>
### unsupported-stateful-operation-operation

*Accessor* of `unsupported-stateful-operation` · `(condition)`

The refused operation, such as :REPLAY.

<a name="unsupported-stateful-operation-reason"></a>
### unsupported-stateful-operation-reason

*Accessor* of `unsupported-stateful-operation` · `(condition)`

Machine-readable reason the operation is unsupported.

<a name="validation-depth-exceeded-limit"></a>
### validation-depth-exceeded-limit

*Accessor* of `validation-depth-exceeded` · `(condition)`

How many nested reference checks one check allows.

<a name="validation-depth-exceeded-spec"></a>
### validation-depth-exceeded-spec

*Accessor* of `validation-depth-exceeded` · `(condition)`

Name of the spec whose reference reached the limit.


## Classes

<a name="call-check-result"></a>
### call-check-result

*Class*

Structured evidence from checking one caller-supplied invocation.

```text
A dedicated record rather than a PROPERTY-RESULT: a direct check has no seed,
trial budget, profile, shrinking or generation, and filling those slots would
publish values that were never measured.  The observation inside keeps the
shared evidence model, and CALL-CHECK-DATA projects it with the existing
version 1 result envelope.  Created only by CHECK-CALL.
```

<a name="custom-generator"></a>
### custom-generator

*Class*

A value generator that a spec names instead of describing.

```text
An entity of its own rather than a slot on the spec, so that one generator can
be shared by several specs and found by name the way a spec or a contract can.
```

<a name="fixture-check-result"></a>
### fixture-check-result

*Class*

One recipe execution, with independent contract and lifecycle evidence.

<a name="function-check-result"></a>
### function-check-result

*Class* · extends property-result

Outcome of checking a function against its registered contract.

```text
A PROPERTY-RESULT, so one set of readers covers a DEFPROPERTY run and a
CHECK-FUNCTION run alike.  That is also the rule for which reader to reach for:
everything a property run also has -- STATUS, TRIALS, SEED, PROFILE, both
counterexamples, CONDITION, ELAPSED -- is read with PROPERTY-RESULT-, and only
what a contract run adds is read with FUNCTION-CHECK-RESULT-.  There is no
FUNCTION-CHECK-RESULT-STATUS, and asking for one is a reader error rather than
an undefined function, so it takes the whole enclosing form with it.

The inherited PROPERTY slot holds the specified function's name: the run's
identity is the contract, and the contract is registered under that name.  The
name alone does not pin the contract down, though -- re-registering it leaves
this result describing a definition that is no longer there -- so SOURCE-FORM
records what was actually run.
```

<a name="function-spec"></a>
### function-spec

*Class*

A contract attached to an existing function by name.

```text
The function is never redefined, so an existing codebase adopts cl-spec one
function at a time (specification §3.2).
```

<a name="hash-table-registry"></a>
### hash-table-registry

*Class*

In-image registry backed by hash tables.  The default backend.

<a name="property"></a>
### property

*Class*

A registered, executable statement about program behaviour.

<a name="property-result"></a>
### property-result

*Class*

Structured outcome of running one property.

```text
A property run is never reported as a bare boolean: the seed, the trial count
and the shrunk counterexample are what make a failure actionable.
```

<a name="spec"></a>
### spec

*Class*

Base class of every Semantic IR node.


## Conditions

<a name="capture-error"></a>
### capture-error

*Condition* · extends cl-spec-error

Signalled (as captured evidence) when a :capture form signals.

```text
Capture runs before the target, so the target was not called for such a trial:
this is a contract-side error, not a target failure, and it is neither a
counterexample nor a precondition rejection.

This is the condition carried by the trial observation of such a trial; it is
not raised out of CHECK-FUNCTION.
```

<a name="case-selection-error"></a>
### case-selection-error

*Condition* · extends cl-spec-error

Signalled (as captured evidence) when case selection is not unique.

```text
Selection is exclusive: exactly one case must match the admitted input.  Zero
matches, several matches and a guard that signalled are contract-side errors,
not target failures.  The target is not invoked for any of them, so none of them
is a target counterexample or a precondition rejection.

This is the condition carried by the trial observation of such a trial; it is
not raised out of CHECK-FUNCTION.
```

<a name="cl-spec-error"></a>
### cl-spec-error

*Condition* · extends error

Root of every condition signalled by cl-spec.

<a name="generation-budget-exhausted"></a>
### generation-budget-exhausted

*Condition* · extends generator-unavailable

Signalled when a request-owned candidate budget is exhausted.

```text
A subclass of GENERATOR-UNAVAILABLE, so a caller that already treats "this
generation could not complete" as one family keeps working, while a caller that
must tell a static no-strategy refusal from dynamic budget depletion handles this
type first.  The report and the message state explicitly that exhausting a
finite budget is not a proof that the spec admits no values.
```

<a name="generator-unavailable"></a>
### generator-unavailable

*Condition* · extends cl-spec-error

Signalled when an IR node has no generation strategy on this backend.

<a name="invalid-argument"></a>
### invalid-argument

*Condition* · extends cl-spec-error, type-error

Signalled when a public operator refuses an argument.

```text
Inherits from both roots, as UNBOUND-TARGET does: a caller trapping the framework
through CL-SPEC-ERROR (§21) catches it, and a caller who wrote the standard
TYPE-ERROR handler still reads TYPE-ERROR-DATUM and TYPE-ERROR-EXPECTED-TYPE.
The expected type defaults to T for refusals described by REASON alone.
OPERATOR and ARGUMENT say which call and which parameter were refused.

A keyword argument the operator does not take is refused as this same class, so
that a failure identity, which records the class, does not depend on whether a
value or a keyword was refused.  ARGUMENT and the datum are then both that
keyword, the expected type is (MEMBER ...) over the keywords the operator takes,
and the report has its own wording.
```

<a name="invalid-backend-result"></a>
### invalid-backend-result

*Condition* · extends cl-spec-error

A backend violated the required trial count or evidence protocol.

<a name="invalid-call-arguments"></a>
### invalid-call-arguments

*Condition* · extends cl-spec-error

Signalled by CHECK-CALL when caller-supplied arguments are inadmissible.

```text
Distinct from a precondition refusal and from a target contract violation: the
list is not an admitted invocation of the contract at all, so no target is
called.  :REASON is :SHAPE when the call layout refuses the list (arity,
malformed keyword tail, unknown key), and :ARGUMENT-SPEC when a present
argument fails the spec the contract declares for it.  :ERRORS carries the
structured EXPLAIN-DATA errors, so a caller does not have to re-run validation.
```

<a name="invalid-counterexample-artifact"></a>
### invalid-counterexample-artifact

*Condition* · extends cl-spec-error

Malformed, unsupported or excessive persisted counterexample data.

<a name="invalid-coverage-options"></a>
### invalid-coverage-options

*Condition* · extends cl-spec-error

Malformed or unsupported coverage options.

<a name="invalid-evidence-policy"></a>
### invalid-evidence-policy

*Condition* · extends cl-spec-error

An unsupported or malformed declarative evidence policy.

<a name="invalid-function-spec-form"></a>
### invalid-function-spec-form

*Condition* · extends cl-spec-error

Signalled when a function spec claims something the checker cannot honour.

```text
Specification §17 requires that a contract the checker cannot honour is refused
rather than partially accepted: one whose unsupported half is silently dropped
would report a verified result for a claim nothing checked.

Raised from two places, which is why the report does not name a macro: from
DEFSPEC-FUNCTION at macroexpansion time for syntax the MVP does not support,
and from the FUNCTION-SPEC class for a contract built directly through the
public CLOS API in a state its own consumers could not read.
```

<a name="invalid-generated-arguments"></a>
### invalid-generated-arguments

*Condition* · extends cl-spec-error

A generated argument set failed validation before the trial.

<a name="invalid-generator-form"></a>
### invalid-generator-form

*Condition* · extends cl-spec-error

Signalled when DEFGENERATOR cannot honour the definition it was given.

```text
The rule §17 follows for contracts: a definition this version cannot use is
refused rather than registered with part of its meaning dropped.  A generator
whose parameters were silently ignored would look like a working generator and
produce values from a body called without the bindings its author wrote.
```

<a name="invalid-property-form"></a>
### invalid-property-form

*Condition* · extends cl-spec-error

Signalled when DEFPROPERTY cannot parse a declaration fragment.

<a name="invalid-spec-form"></a>
### invalid-spec-form

*Condition* · extends cl-spec-error

Signalled when NORMALIZE-SPEC-FORM cannot make sense of a form.

<a name="no-generator-backend"></a>
### no-generator-backend

*Condition* · extends cl-spec-error

Signalled when generation is requested while *GENERATOR-BACKEND* is NIL.

<a name="not-implemented"></a>
### not-implemented

*Condition* · extends cl-spec-error

Signalled by skeleton stubs that carry a settled signature but no body.

<a name="spec-violation"></a>
### spec-violation

*Condition* · extends cl-spec-error

Signalled when a value fails to satisfy a spec.

<a name="state-post-error"></a>
### state-post-error

*Condition* · extends cl-spec-error

Signalled (as captured evidence) when a :state-post form signals.

```text
The target was called for this trial, so this is a contract-side evaluation
error that still owns the selected case and retains the captured target
outcome.

This is the condition carried by the trial observation of such a trial; it is
not raised out of CHECK-FUNCTION.
```

<a name="unbound-target"></a>
### unbound-target

*Condition* · extends cl-spec-error, undefined-function

Signalled when a contract's function is not defined.

```text
Inherits from both roots on purpose.  §21 promises a caller can trap the
framework as a whole, and CL-SPEC-ERROR calls itself the root of every
condition cl-spec signals -- a plain UNDEFINED-FUNCTION escaped that handler,
so one unadopted function lost a whole batch of checks.  It is still an
UNDEFINED-FUNCTION, because that is what it is, and a caller who wrote the
standard handler keeps it.
```

<a name="unknown-function-spec"></a>
### unknown-function-spec

*Condition* · extends cl-spec-error

Signalled when CHECK-FUNCTION is given a name with no contract.

```text
Distinct from a contract that holds: an agent that reads "nothing is
registered" as "nothing is wrong" would treat an unspecified function as a
verified one.
```

<a name="unknown-property"></a>
### unknown-property

*Condition* · extends cl-spec-error

Signalled when a property designator resolves to nothing.

<a name="unknown-spec"></a>
### unknown-spec

*Condition* · extends cl-spec-error

Signalled when a spec designator resolves to nothing.
When the name is a class outside COMMON-LISP, the report suggests the (TYPE NAME)
form.  A DEFTYPE name that is not a class gets no suggestion.

<a name="unsupported-coverage-operation"></a>
### unsupported-coverage-operation

*Condition* · extends cl-spec-error

The requested execution path cannot perform this coverage operation.

<a name="unsupported-seed"></a>
### unsupported-seed

*Condition* · extends cl-spec-error

Signalled when an integer seed cannot be honoured on this implementation.

<a name="unsupported-stateful-operation"></a>
### unsupported-stateful-operation

*Condition* · extends cl-spec-error

Signalled when a state-observing contract is asked to replay a past run.

```text
A :capture / :state-post contract observes state and never restores it, so
reapplying a saved run against an unrestored state is refused explicitly rather
than performed silently; the reason is :STATE-RESTORATION-UNAVAILABLE.  A
contract with a :FIXTURE rebuilds its initial state, so its past run replays
unless the run cannot be the same experiment: :DEFINITION-MISMATCH when the
declaration or fixture changed or the saved run is not a fixture run,
:INCOMPARABLE-DEFINITION when either declaration digest is incomplete, and
:RUN-OPTIONS-MISMATCH when the options, profile or trial budget differ.  A new
run with an integer seed is not this operation and is allowed.
```

<a name="validation-depth-exceeded"></a>
### validation-depth-exceeded

*Condition* · extends cl-spec-error

Signalled when a check descends through more nested references than it allows.

```text
Validating a recursive spec descends the control stack once per level of the
value, so a value nested deep enough would exhaust it.  The check stops at the
limit instead and makes no claim about the value: VALIDP, VALIDATE and
EXPLAIN-DATA signal this rather than answer, because answering NIL would call a
value invalid that nobody checked.
```


## Structures

<a name="counterexample-artifact"></a>
### counterexample-artifact

*Structure*

Immutable serialized evidence for one concrete counterexample.

<a name="trial-observation"></a>
### trial-observation

*Structure*

Evidence from one invocation, with snapshots of its conses and arrays. Arbitrary objects and external state are not
checkpointed. CONDITION retains the actual condition; CONDITION-REPORT is its
text at observation time.


## Variables

<a name="generator-backend"></a>
### *generator-backend*

*Variable*

The generator backend in effect, or NIL when none is installed.

```text
Loading the CL-SPEC/CHECK-IT system installs a CHECK-IT-BACKEND here.  Rebind
it to swap backends for a dynamic extent, for example in tests.

A rebinding does not cross a thread boundary.  §48 puts the time limit on the
execution host, so a host that runs checks off the calling thread has to carry
this value over itself -- PROGV, or an explicit argument.  Without that, a run
started on another thread reads the global value, and if a backend is installed
there it generates rather than reporting NO-GENERATOR-BACKEND.
```

<a name="reference-depth-limit"></a>
### *reference-depth-limit*

*Variable*

How many reference checks may be nested in one check before it is refused.

```text
Each reference reached inside another descends the control stack -- about half a
kilobyte per level for a plain recursive tuple, more when collections sit between
the references -- so a linked structure tens of thousands deep exhausted the
stack and, once the guard page had been spent, ended the process.  Past this many
nested references a check signals VALIDATION-DEPTH-EXCEEDED instead.  The spec
form itself is limited to +SPEC-FORM-DEPTH-LIMIT+ levels, so the value's depth
through references is the only unbounded recursion left.  Bind it higher for a
larger control stack, or lower for a smaller one.
```

<a name="registry"></a>
### *registry*

*Variable*

Registry the front-end functions in this package operate on by default.
Rebind it to isolate specs and properties, for example in tests.

```text
Dynamic bindings are thread-local. A host that runs checks off the calling
thread (§48) can bind *REGISTRY* there with PROGV. To pass a registry explicitly,
follow the entry point's signature. FIND-SPEC and LIST-SPECS take an optional
positional registry. VALIDP and CHECK-FUNCTION take :REGISTRY. User callbacks
that use the dynamic default need the binding on the executing thread.
```

<a name="spec-primitives"></a>
### *spec-primitives*

*Variable*

Spec DSL head names the MVP normalizer accepts (specification §9, §52).

```text
Heads are matched by SYMBOL-NAME, not by symbol identity: a DSL form is written
in the user's own package, so RANGE in (RANGE 1 *) there is not EQ to the RANGE
interned here.  Anything not named in this list is either a reference to a
registered spec or an error.
```


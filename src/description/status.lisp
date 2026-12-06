;;;; src/description/status.lisp
;;;;
;;;; Fixed glosses for the status keywords the human-readable views print.  A
;;;; view always prints the keyword itself and adds the gloss after it, so the
;;;; gloss explains a status and never replaces it.  Each gloss says what the
;;;; status establishes and, where a reader could mistake it for more, what it
;;;; does not.  A keyword without a gloss is printed as unrecognized rather
;;;; than guessed at, so a status code added later never reads as a good one.

(defpackage #:cl-spec/src/description/status
  (:use #:cl)
  (:export #:status-gloss))

(in-package #:cl-spec/src/description/status)

(defparameter *status-glosses*
  '((:contract
     (:registered . "a function contract is registered")
     (:not-registered . "No function contract is registered for this function"))
    (:binding
     (:bound . "bound to a registered definition (this is not evidence)")
     (:missing . "MISSING: the bound definition is not registered")
     (:unmapped . "MISSING: no specification is bound to this obligation")
     (:target-mismatch . "BINDING ERROR: the bound definition is not about this target")
     (:not-applicable . "declared not applicable"))
    (:obligation
     (:unverified . "no evidence was supplied for this obligation")
     (:satisfied . "a current run met the evidence policy (finite evidence, not a proof)")
     (:insufficient-evidence . "the supplied runs fall short of the evidence policy")
     (:stale-evidence . "the evidence predates a change to the declaration")
     (:evidence-unknown
      . "no judgement: the identity could not be compared or the assessment is inconclusive")
     (:violation . "VIOLATION: a run found a counterexample")
     (:execution-error . "a run ended in an error, not in a verdict")
     (:missing-specification . "MISSING: no executable specification is bound")
     (:target-mismatch . "BINDING ERROR: the bound definition is not about this target")
     (:not-applicable . "declared not applicable")
     (:unknown-law . "UNKNOWN LAW: the law is not registered"))
    (:requirement
     (:required . "requirements are declared for this target")
     (:not-required . "No requirement is declared for this target"))
    (:verdict
     (:satisfied . "every obligation is satisfied or declared not applicable")
     (:unsatisfied . "an obligation is not satisfied, or the declaration has diagnostics")
     (:not-required . "no requirement is declared for this target")
     (:empty . "the declared law sets impose no obligation")
     (:not-applicable . "every obligation is declared not applicable"))
    (:freshness
     (:declarations-match . "the saved declaration identity matches the current one")
     (:stale . "the declaration changed after this evidence was saved")
     (:unknown . "the declaration identity could not be compared"))
    (:execution
     (:passed . "every checked trial passed")
     (:failed . "a counterexample was found")
     (:error . "the run ended in an error, not in a verdict")
     (:rejected . "the precondition rejected the input; nothing was checked")
     (:skipped . "every input was rejected; nothing was checked")
     (:timeout . "the run stopped at its time limit")
     (:pending . "the run did not finish")
     (:condition-signalled . "the run signalled a condition and produced no result")
     (:not-registered . "the bound definition was not registered when the suite ran")
     (:unknown-profile . "the requested profile is not in the property's trial table")
     (:unsupported-result . "the run produced a result the suite cannot assess"))
    (:assessment
     (:not-assessed . "no policy requirement was assessed")
     (:satisfied . "this run meets the supplied policy (finite evidence, not a proof)")
     (:insufficient . "this run falls short of the supplied policy")
     (:unknown . "a measurement the policy needs was not collected"))
    (:declaration
     (:declaration-matches
      . "the result's definition digest equals the current one (bodies are not tracked)")
     (:declaration-changed . "the definition changed after this result was produced")
     (:not-comparable . "a definition digest is incomplete, so identity cannot be compared")
     (:definition-missing . "no definition with this name is registered now"))
    (:availability
     (:collected . "measured")
     (:not-collected . "not measured")
     (:not-applicable . "not applicable")))
  "Gloss tables by domain.  A domain groups the statuses of one record field,
because one keyword can mean different things in different fields.")

(defun status-gloss (domain status)
  "Return the gloss for STATUS in DOMAIN, or NIL when the status is unrecognized."
  (cdr (assoc status (cdr (assoc domain *status-glosses*)))))

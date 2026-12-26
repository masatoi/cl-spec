# cl-spec/mutation

Compare hand-written implementations of a pure function under one contract.

System `cl-spec/mutation`, 2 exported symbols. Docstrings are reproduced from the source; accessor entries use their class slot's documentation, and a leading summary paragraph is followed by the rest of the docstring verbatim.

## Contents

**Functions**: [`check-mutations`](#check-mutations) · [`target`](#target)

## Functions

<a name="check-mutations"></a>
### check-mutations

*Function* · `(name implementations &rest settings &key revision examples (seed nil seed-p) (trials nil trials-p) (minimum-checked 1) (expected-inputs nil expected-p) (registry *registry*) &allow-other-keys)`

Compare pure implementations against the function spec for TARGET in REGISTRY.

```text
NAME labels the contract and REVISION identifies the evaluated source. Supply
a nonempty list of raw argument lists as EXAMPLES. IMPLEMENTATIONS contains a
reference followed by alternatives, mutants or documented equivalents. Each
entry has a unique :ID, a :ROLE and a :FUNCTION, except equivalents which
instead require a :REASON. Mutants also need a :WITNESS from EXAMPLES and
the exact :EXPECTED failure signature. Use immutable scalar arguments and values.

Supply both SEED and TRIALS for generated comparisons. MINIMUM-CHECKED applies
to the complete reference run. EXPECTED-INPUTS may pin its admitted call list.
The returned plist keeps fixed checks, common inputs and first-failure runs
separate. No verdict changes execution status, evidence policy or a definition.
```

<a name="target"></a>
### target

*Function* · `(&rest arguments)`

Dispatch the evaluation contract to the current implementation.

```text
Declare a function spec for this symbol in a dedicated registry. CHECK-MUTATIONS
binds the implementation for each check without changing a global definition.
```


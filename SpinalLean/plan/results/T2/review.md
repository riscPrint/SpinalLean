# T2 mux slicing

Base `c43a12408754041aa4754316ad17f73894677eb7`. The [slicer](../../../automation/slice/MuxSlice.lean)
can remove a branch only if the selector reduces to a constant. A selector
that reads operand bits must stay live. A slice that drops such a selector
must fail the equality check.

## What Lean checks

For a trusted [T0 binding and request](../T0/review.md), `generate` asks
T0 for the exact hardware equality. It visits only the hardware side.
It applies the bound controls, substitutes local lets and follows one arm
of a closed `ite` or `cond`. The `ite` case uses its own decidability
instance. If the selector is open or cannot reduce, both arms remain.
An optional module name enables unfolding of generated nodes and record
projections. Supplying an operand restriction fails before slicing.

The result is a new function of the two original operands. `certify`
checks definitional equality after introducing both universally quantified
operands. It submits a reflexivity proof to Lean and checks its complete
type and axiom closure with T0. For example, the word case states

```lean
∀ a b : BitVec 64, aluOut 0#5 0#1 a b = sum32 a b
```

This equality lets another proof substitute the smaller term. The
original hardware-to-reference goal remains open. A test uses a deliberately
different reference and checks that T0 refuses a slice proof as evidence
for the original goal.

## Examples and faults

- [Tests.lean](../../../automation/slice/Tests.lean) imports only the
  [fixture model](../../../checker/fixtures/lean/Model.lean) from the
  checker. ADD, ADDW and the bypass case reduce to mux-free terms.
- The second circuit fixes the outer enable. Its inner selector reads
  bit 0 of the first operand. Removing this selector still gives the
  right result on inputs 0 and 1. On inputs 1 and 1 it gives 2 instead
  of 0. Lean proves the negation of the unrestricted equality. A failed
  proof attempt alone would not establish the fault.
- The checks also reject an oversized control value, a restriction to
  even inputs, a model with only a live mux, and a reused bridge theorem.
  The [five axiom reports](checks.txt) contain only the three allowed
  foundations.
- [Rocket.lean](Rocket.lean) imports the actual emitted model. It reads
  `io_out` using the same wiring as the
  [frozen adapter](../../../rocket/formal/spinallean/RocketModel.lean).
  It imports no stored arithmetic proofs. Both generated functions
  drop the other ALU operations. ADD retains no mux. ADDW keeps the
  mux on bit 31 of the sum. See the [printed functions and axiom reports](rocket.txt).
  For `0x7fffffff + 1`, ADD gives `0x80000000` and ADDW gives
  `0xffffffff80000000`.

## Replay

Use Bash in a clean checkout on macOS arm64 with Python 3.11 or later
and Lean 4.36.0. No random inputs or network requests are needed with
the toolchain installed. The first block uses only checked-in sources.

```sh
set -eo pipefail
r=$PWD/SpinalLean/plan/results/T2
(
  cd SpinalLean/automation/slice
  ../../../scripts/with-lock.sh boom bash -ec '
    lake build
    lake env lean -DwarningAsError=true MuxSlice.lean
    lake env lean -DwarningAsError=true Tests.lean > .lake/checks.txt
    diff -u "$1/checks.txt" .lake/checks.txt
  ' bash "$r"
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope T2 --base c43a12408754041aa4754316ad17f73894677eb7
git diff --check c43a12408754041aa4754316ad17f73894677eb7
```

For the additional ALU test, follow [Rocket generation](../../../integration/README.md)
through the emit command. Keep `OUT` set to the same absolute path.
[The script](rocket.sh) checks the model digest before loading it.
A different Lean file fails with `wrong Rocket v1 model digest`.

```sh
"$WS/scripts/with-lock.sh" boom "$r/rocket.sh" "$OUT/generated/RocketALU.lean"
```

Remove the private `.lake` directories under `automation/slice` and
`automation/goals` after the last job. The Rocket check removes its
temporary Lean output on exit.

The integration run also tested a control inside a selector. On the
original implementation the inner control reduced to true, but the outer
mux remained. The shape check detected it. Reducing nested selectors before
checking for free variables removes both muxes. The same run checked the
bridge in Lean and compared both recorded logs without changes.

## Limits

The request, adapters, selected namespace and Lean environment are trusted
inputs. This procedure can miss reductions. It does not reason from
arbitrary hypotheses, perform general Boolean inference or bound execution
time. It gives no ISA, RTL, processor or independent replay verdict.

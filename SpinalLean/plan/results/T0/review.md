# T0 hardware equality goals

Base `847c07d94edad83923962a4e48a4501cefa0d8c2` on `t3/implement-lean-equality-t0`.
The [package](../../../automation/goals/) and this results directory are the only changes.
An independent Opus review found no blocking issue.

## Claim and fault

The [example](../../../automation/goals/Tests.lean) fixes the two-bit selector
to 2 and the one-bit enable to 1. The named output must equal subtraction
modulo 16 for all 256 input pairs. The exact type is

```lean
∀ x y : BitVec 4, result 2#2 1#1 x y = difference x y
```

The active path adds the negated second input. The hand-written proof uses
`BitVec.add_neg_eq_sub`. The theorem `live` checks both operand orders and
changes each control separately. The faulty adapter returns zero when
`x.toNat ≥ 8`. The theorem `restricted` proves equality below 8 for this
adapter. The required negative check compares it with the unrestricted
goal for the **same faulty adapter**. The theorem `witness` checks the
excluded pair `(8, 1)`, where the faulty output is 0 and the reference is 7.

## Use from another task

Add a local Lake dependency on `HardwareEq` from `SpinalLean/automation/goals`.
Import `HardwareEq` and open `SpinalLean.HardwareEq`. The recipient supplies
both records and the expected theorem name. Keep these inputs independent
of the proof search.

1. Bind one model definition to one named output. List control ports in
   adapter order, then the two distinct input ports. Give every port a
   positive width. The reference takes just the two inputs in that order.
2. Set the requested names, ordered control values and reference definition.
   Use an empty restriction list. Call `reconstruct binding request` in
   `Lean.CoreM` to get the closed `Lean.Expr` for proof search.
3. Call `check binding request claim` in the checked environment. Use
   explicit universal binders and sized literals such as `2#2`. The check
   compares the theorem type before unfolding definitions. It allows
   renaming the binders. It checks the transitive axiom list against
   `propext`, `Classical.choice` and `Quot.sound`, as in the existing checker.

T1 can check each arithmetic target separately. T2 can bind the original
output and use the specialized slice as the two-input reference. T3 needs
separate statements for reset, preservation and consequence. This
combinational check cannot close those obligations.

## Replay

Run from the fork root in Bash. Use the package toolchain and Python 3.11
or later. The package has no external Lake dependencies. No seed is needed.

```sh
set -e
base=847c07d94edad83923962a4e48a4501cefa0d8c2
(
  cd SpinalLean/automation/goals
  ../../../scripts/with-lock.sh boom bash -ec '
    lake build
    lake env lean -DwarningAsError=true HardwareEq.lean
    lake env lean -DwarningAsError=true Tests.lean
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope T0 --base "$base"
git diff --check "$base"
```

The local tools were Lean 4.36.0 at `611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`,
Lake 5.0.0-src+611c117 and Python 3.15.2 on macOS arm64.
The disposable build directory is `SpinalLean/automation/goals/.lake/`.
Remove it after replay. Run the separate command for `Tests.lean` even if
`lake build` passes.

## Observed results

A clean build and both Lean commands passed with warnings treated as errors
on the source checks. The checker accepted `correct` and `packCorrect`.
The latter combines a two-bit input and a three-bit input into five bits
under one fixed control. All 18 `#guard_msgs` checks matched their expected
errors. The restricted proof failed with
`claim type mismatch for SpinalLean.HardwareEq.Tests.restricted`.
Adding a restriction to the request failed separately with
`operand restrictions are not permitted`.

The other checks rejected swapped and tied operands, a different selector
with the same effect, output and reference aliases, mismatched names or
widths, missing and duplicate controls, an out-of-range value and a
definition in place of a theorem. The initial test runs exposed a deprecated
lemma, an unused binder and a layout error in the second example. All three
were fixed before the clean run. Smoke, scope and whitespace checks passed.

The five `#print axioms` reports were

```text
'SpinalLean.HardwareEq.Tests.packCorrect' depends on axioms: [propext, Quot.sound]
'SpinalLean.HardwareEq.Tests.correct' depends on axioms: [propext, Quot.sound]
'SpinalLean.HardwareEq.Tests.live' does not depend on any axioms
'SpinalLean.HardwareEq.Tests.restricted' depends on axioms: [propext, Quot.sound]
'SpinalLean.HardwareEq.Tests.witness' does not depend on any axioms
```

## Integration checks

The original checker accepted a zero-control request using the same
definition on both sides. The new `circular` example exposes that case.
The checker now rejects it. A clean build matched all five axiom reports.
An additional local theorem supplied the exact requested type but derived
it from an extra axiom. The checker rejected the named dependency.

## Limits

The [goal builder](../../../automation/goals/HardwareEq.lean) trusts the Lean
environment, the recipient's port mapping and the meanings of both definitions.
The recipient must supply the correct adapter for the named output.
It must pass both operands to the hardware unchanged at full width.
The checker refuses a reference to the model itself. Different names
alone cannot establish independent definitions. The type
cannot detect a mislabeled physical wire or a replacement body under the same
name. The check assumes trusted local modules. It provides no isolation,
identity checks on input files, independent certificate replay, RTL comparison
or processor evidence. No production profile or registry entry changes.

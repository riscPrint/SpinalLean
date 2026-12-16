# T1 arithmetic proof automation

Base `b8517dfa04509a0242e2a1fd1fd8ab686a37e10b`. The only source changes
are in [automation/arithmetic](../../../automation/arithmetic/) and this directory.

## Claim and fault

Use the [fixture request](../../../checker/fixtures/contract.json). Bind
`out` to [aluOut](../../../checker/fixtures/lean/Model.lean). Pass `fn` (5 bits)
and `dw` (1 bit) first, then `in1` and `in2` in order. Both inputs and the
output are 64 bits. The [references](../../../checker/fixtures/lean/Reference.lean)
take the same operands. There are no operand restrictions.

```lean
∀ a b : BitVec 64, aluOut 0#5 1#1 a b = refAdd a b
∀ a b : BitVec 64, aluOut 0#5 0#1 a b = refAddw a b
```

The [examples](../../../automation/arithmetic/Examples.lean) use the two
fixture definitions directly. Lake omits the fixture proof file. The
[tactic](../../../automation/arithmetic/Arithmetic.lean) unfolds the supplied
pair of definitions. It resolves the fixed selectors and applies
`BitVec.setWidth_add` when the target width is at most the source width.
For ADDW this moves truncation from the sum to both operands. Both sides
then sign extend the same 32-bit sum. [T0](../../../automation/goals/HardwareEq.lean)
reconstructs each target from the binding and request. It checks the exact
theorem type and permits only `propext`, `Classical.choice` and `Quot.sound`
in the transitive axiom list.

The local mutant changes only `signExtend` to `zeroExtend`. ADD must still
pass. ADDW must fail for the pair `(0x7fffffff, 1)`. The low word has bit
31 set. The mutant returns `0x0000000080000000`. The reference returns
`0xffffffff80000000`. The kernel checks both values in `witness`. The
theorem `refuted` uses that pair to refute the universal mutant claim.

## Replay

Run in Bash from the fork root with clean Lake build directories in this
checkout. No network, external packages or random seed are required once
Lean 4.36.0 is installed.

```sh
set -e
base=b8517dfa04509a0242e2a1fd1fd8ab686a37e10b
(
  cd SpinalLean/automation/arithmetic
  ../../../scripts/with-lock.sh boom bash -ec '
    lake --version
    lake env lean --version
    lake build
    lake env lean -DwarningAsError=true Arithmetic.lean
    lake env lean -DwarningAsError=true --run Examples.lean
  '
)
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope T1 --base "$base"
git diff --check "$base"
```

Lake uses `SpinalLean/automation/arithmetic/.lake/` for T1 and the fixture
modules and `SpinalLean/automation/goals/.lake/` for T0. These build
directories can be removed after replay in an isolated checkout.

To see the fault directly after the build, remove only the diagnostic
guard from the input stream. Run this separately. Expect exit status 1.

```sh
(
  cd SpinalLean/automation/arithmetic
  ../../../scripts/with-lock.sh boom bash -ec '
    sed "/^-- Require the specific residual equality/,/^#guard_msgs in/d" Examples.lean | lake env lean -DwarningAsError=true --stdin
  '
)
```

## Observed results

Lean 4.36.0 (`611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9`), Lake
5.0.0-src+611c117 and Python 3.15.2 ran on macOS arm64. An initial macro
passed identifiers as simplifier entries and failed to elaborate. The
revised tactic unfolds those definitions first. It uses `ite_eq_left` and
`ite_eq_right` to avoid deprecated lemma names.

With both build directories absent, Lake built all 14 jobs. Both Lean
commands passed with warnings treated as errors. T0 accepted `add`, `addw`
and `mutantAdd`. The five `#print axioms` reports for those three theorems,
`witness` and `refuted` each listed only `[propext]`. The executable printed

```text
ADD 0x0000000080000000#64, ADDW 0xffffffff80000000#64, zero-extended ADDW 0x0000000080000000#64
```

Both `#guard_msgs` tests matched. T0 rejected reuse of the original
`addw` proof on the mutant with `claim type mismatch`. The separate
unguarded run exited 1 with this remaining goal.

```text
a✝ b✝ : BitVec 64
⊢ BitVec.zeroExtend 64 (BitVec.setWidth 32 a✝ + BitVec.setWidth 32 b✝) =
    BitVec.signExtend 64 (BitVec.setWidth 32 a✝ + BitVec.setWidth 32 b✝)
```

The checked refutation establishes the fault independently of that failed
proof attempt. Smoke, scope and whitespace checks passed.

## Limits

This checks two model results on a hand-written fixture. It trusts the
Lean kernel, local imports, fixed binding and reference bodies. It does
not check file identity, RTL correspondence, generated Sail semantics,
Rocket hardware, instruction execution or independent certificate replay.
No production contract, checker policy or registry entry changes.

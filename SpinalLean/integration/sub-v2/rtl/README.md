# SUB and SUBW RTL correspondence

This package proves the two `rtlCorrespondence` goals of the [proposed v2 request](../../../proposals/sub-v2/README.md) (S1b). For every pair of 64-bit operands, a fresh lowering of the production Verilog gives the same `io_out` as the pinned model at `fn = 10`.

```lean
SpinalLean.Cert.RV64.SUB.rtlCorrespondence : ∀ a b : BitVec 64, SpinalLean.rtlOut 10#5 1#1 a b = SpinalLean.rocketOut 10#5 1#1 a b
SpinalLean.Cert.RV64.SUBW.rtlCorrespondence : ∀ a b : BitVec 64, SpinalLean.rtlOut 10#5 0#1 a b = SpinalLean.rocketOut 10#5 0#1 a b
```

**This is not a SUB or SUBW result.** It says nothing about Sail. S1a proves the model results. S2 must replay all seven obligations independently.

| File | What |
|---|---|
| [SubModelSteps.lean](SubModelSteps.lean) | Closed forms of the pinned model at `fn = 10`. Proof steps only. |
| [SubCorrespondence.lean](SubCorrespondence.lean) | `rtlOut := RocketRtl.out` and the two goals |
| [SubLostBorrow.lean](SubLostBorrow.lean) | Results for the lost-borrow RTL: SUB fails, SUBW holds |
| [lost-borrow/RocketALU.v](lost-borrow/RocketALU.v) | The production RTL with one line changed. The adder is two 32-bit adders. Bit 32 gets no borrow from the low word. |
| [correspondence.json](correspondence.json), [lost-borrow/record.json](lost-borrow/record.json) | Records of the last run |
| [rtl.py](rtl.py), [test_rtl.py](test_rtl.py) | The check and the negative controls |

## Check

Use the [setup](../../../README.md#setup) tools and the pinned Yosys. Make the model and the RTL in one elaboration of the pinned source. See [the Rocket fixture](../../../rocket/formal/spinallean/README.md#direct-model-and-rtl-comparison). Set `GEN` to that output directory. Run from the fork root.

```sh
scripts/with-lock.sh boom python3 -B SpinalLean/integration/sub-v2/rtl/rtl.py --generated "$GEN"
(cd SpinalLean/integration/sub-v2/rtl &&
  S1B_GENERATED="$GEN" ../../../../scripts/with-lock.sh boom python3 -B -m unittest -v)
```

The first command does these steps in order:

1. It checks every S1 pin. This includes the digest of the [physical port map](../../../rtl/rocket-v1.binding.json). It stops before any lowering if a pin differs.
2. It checks that `RocketALU.lean` has the recorded model digest. The model, its manifest and the production RTL must come from one elaboration of the pinned source.
3. It compiles the model, the [pinned adapter](../../../rocket/formal/spinallean/RocketModel.lean) and the model steps.
4. It lowers the production RTL and the lost-borrow RTL again with the pinned frontend. Each RTL and netlist digest must belong to the named target. Verilator and the lowered netlist must agree on the ten S1 table rows.
5. On production it compiles the two goals. A probe elaborates each type from [goals.txt](../../../proposals/sub-v2/goals.txt) and compares it with the theorem. `rtlOut` must be exactly `RocketRtl.out`. Only `propext`, `Classical.choice` and `Quot.sound` are accepted.
6. On the lost-borrow RTL the same proof must fail. The SUB theorem must stop on its residual goal. The SUBW script also fails there, because it follows the production netlist. `SubLostBorrow.lean` must compile on this lowering. It refutes SUB and proves the SUBW correspondence.
7. It compares both records with the fresh run. `--write` replaces the lost-borrow RTL and both records. Review each change.

## Lost borrow

At `in1 = 0x100000000`, `in2 = 1` the low word borrows. SUB requires `0x00000000ffffffff`. The lost-borrow RTL gives `0x00000001ffffffff`. SUBW requires `0xffffffffffffffff` and both RTL files give it. The S1 row `in1 = 0`, `in2 = 1` also borrows. There the lost-borrow SUB gives `0x00000000ffffffff`. The other eight table rows agree. The check requires the borrow pair to separate the two RTL files. For every operand pair, `SubLostBorrow.lean` proves that SUB subtracts each word alone and that SUBW still equals the model. It refutes the SUB correspondence at the pair above.

## Negative controls

| Control | Expected result |
|---|---|
| Exchange the two 64-bit input ports, the two input names, or `io_out` with `io_adder_out` in the map | `input.map` before lowering. Nothing is written. |
| The same input port swap, lowered past the digest by the test | Both proofs fail. The RTL computes `b - a`. |
| The same output swap, lowered past the digest | The SUB proof **passes**, since `io_adder_out` is also `a - b` at `fn = 10`. Only SUBW fails. |
| The same name swap, lowered past the digest | Both proofs **pass**. The Lean arguments follow port order. Only the digest finds this swap. |
| The lost-borrow RTL under the production name, or the reverse | `rtl.label` |
| The production proof on the lost-borrow lowering | Both theorems fail. SUB stops on `unsolved goals`. SUBW fails because the script follows the production netlist. `SubLostBorrow.subw` proves SUBW for this lowering. |
| `SubLostBorrow.lean` on the production lowering | `sub` stops on `unsolved goals`. In `sub_refuted`, `decide` proves the instance false. The `subw` script follows the split netlist and fails. |
| A table without the borrow pair | `rtl.operands` |
| `rtlOut := rocketOut` with `rfl` proofs | `rtl.shared` |
| Exchanged binders in the SUB statement | `statement.type`. The theorem is true but has another type. |
| A changed `RocketALU.lean` | `model.pin` |
| A v1 request, a netlist of another target, a changed axiom list | `record.request`, `rtl.label`, `record.stale` |

The output and name swaps show that the proofs alone cannot find every wrong map. The digest check in step 1 is necessary.

## Limits

The results are two-state and combinational with `fn = 10`. Trust Yosys, the RTL frontend, the cell semantics, the model generator and the Lean kernel. The lost-borrow RTL is a token edit, not a SpinalHDL elaboration. The digests depend on the pinned Yosys build. The model is recompiled from a fresh elaboration in each run. This package does not export proofs, check Sail or change the v1 checker, pins or binding.

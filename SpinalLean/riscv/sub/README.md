# Sail reference for RV64 SUB and SUBW

This package defines `SpinalLean.sailSub` and `SpinalLean.sailSubw` from the pinned generated Sail clauses. It proves their results for all pairs of 64-bit operands. It extends the [ADD and ADDW pilot](../README.md) and uses its interpreter, operand state, audit commands, toolchain and stored model.

It is a separate Lake package. The [Rocket v1 request](../../contracts/rocket-v1.json) does not name these results. The pilot and the compatibility export do not import this package. No SUB or SUBW hardware result is proved here.

## Check the proofs

```sh
scripts/check.sh          # Lean 4.29.0: build, kernel replay, audit, negative tests
tests/mutate-model.sh     # two changed models, each must break the proofs
scripts/compat.sh         # Lean 4.36.0: the same checks, then a term comparison
```

Run `check.sh` first. It calls `../scripts/prepare.sh`, so the first run downloads Lean and `lean-sail`. The first run of `compat.sh` also downloads Lean 4.36.0. Set `LEAN_TARGET` to check an existing installation. Each run verifies the toolchain files against the pinned archives. Later runs work offline. The builds are heavy. On a shared machine, run them through `scripts/with-lock.sh boom` from the repository root.

Output goes to `.build/` and `.lake/` here and in the parent directory. Delete these four directories to clean up. `compat.sh` compares `.build/evidence/` with `evidence/compat/` and fails if they differ.

## Claims

| Claim | Theorem |
|---|---|
| SUB result | `sailSub_eq`: `sailSub a b = a - b` |
| SUBW result | `sailSubw_eq`: `sailSubw a b = (a.setWidth 32 - b.setWidth 32).signExtend 64` |
| Success and destination in the reference state | `run_sub_reference`, `run_subw_reference`: the instruction retires, writes `x3`, and changes nothing else |
| Success and destination for every register choice and state | `execute_sub_wrote`, `execute_subw_wrote` |
| The top-level Sail `execute` runs the same clauses | `execute_sub_dispatched`, `execute_subw_dispatched` |

The last two rows assume only that the Sail reads of `rs1` and `rs2` succeed. They cover shared registers, for example `rd = rs1`. Their conclusion `Wrote rd v s s'` in [Destination.lean](SpinalLeanRiscvSub/Destination.lean) says:

- A Sail read of `rd` returns the result if `rd` is not `x0`.
- The state does not change if `rd` is `x0`.
- A read of any other integer register returns its old value.
- At most one entry of the full register map changes. The map also holds the PC and the CSRs.
- Memory and the other state fields do not change.

[Arithmetic.lean](SpinalLeanRiscvSub/Arithmetic.lean) also gives unsigned and signed integer readings. It proves that SUBW ignores the upper operand words.

| Boundary | SUB | SUBW |
|---|---|---|
| `0 - 1` | `0xffffffffffffffff` | `0xffffffffffffffff` |
| `0x100000000 - 1`, borrow across bit 32 | `0x00000000ffffffff` | `0xffffffffffffffff` |
| Minimum minus 1 | `0x7fffffffffffffff` | `0x000000007fffffff` |
| Maximum minus -1 | `0x8000000000000000` | `0xffffffff80000000` |
| `a - a` | 0 | 0 |

## Defects that the claims exclude

[Defects.lean](SpinalLeanRiscvSub/Defects.lean) gives the exact operands that show each defect. `0 - 1` shows all three.

| Defect | Visible exactly when |
|---|---|
| SUB with exchanged operands | `a - b` is neither 0 nor 2^63 |
| SUBW with exchanged operands | the low word of `a - b` is neither 0 nor 2^31 |
| SUBW with zero extension | bit 31 of `a - b` is set |

The `*_refuted` theorems prove that no proof can accept these defects for all operands. Each file in `tests/negative/` must fail with the error on its first line. These files try the defects, proofs on restricted operands, an extra axiom and a hand-written reference. `mutate-model.sh` changes the generated clauses themselves. One model exchanges the operands of SUB and SUBW. The other zero-extends SUBW only. The proofs of the pilot must still pass on both models.

## Lean 4.36

The sources here build on both versions without a patch. `compat.sh` applies the two [approved patches](../../compat/README.md) to a temporary copy of the model and the pilot. It then repeats the kernel replay, the audit and the negative tests. It compares each kernel term with 4.29 and proves in the 4.36 kernel that the changed model definitions are equal. This comparison must reject a base term with exchanged operands and one with zero extension.

The limits of the [compatibility experiment](../../compat/README.md) apply. The comparison uses the target core library. It does not show that the toolchains or the complete Sail models are equal. `compat.sh` writes no reference export for the checker.

## Trust and limits

- The references and the arithmetic, success and destination theorems use only `propext`, `Classical.choice` and `Quot.sound`. The two `execute` theorems also list the external axioms of `RiscvExtras.lean`, as in the pilot. See [evidence/audit.txt](evidence/audit.txt).
- The trusted parts are those of the [pilot](../README.md#dependencies-and-trust). Also review `Wrote` and the definitions in [Reference.lean](SpinalLeanRiscvSub/Reference.lean).
- Retirement here means that the Sail clause returns `Retire_Success`. There is no claim about decode, PC update, interrupts or a hardware retirement.
- There is no claim about an ALU, its control inputs or RTL. A SUB or SUBW hardware claim needs a new reviewed contract revision.
- The configuration is the one of the pilot. It is not a BOOM profile.

[evidence/results.md](evidence/results.md) records the runs.

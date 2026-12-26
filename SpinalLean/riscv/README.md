# Sail reference for RV64 ADD and ADDW

This package gives SpinalLean its RISC-V reference. It defines `SpinalLean.sailAdd` and `SpinalLean.sailAddw` from Lean code that the official Sail compiler generates. It proves their arithmetic for all pairs of 64-bit operands.

The package implements work package B1 and the Sail side of B2. It does not use the SpinalHDL backend, Rocket or RTL. The [plan](../../docs/FORMAL_VERIFICATION_PLAN.md) defines the work packages. The [request](../contracts/rocket-v1.json) names the two references.

See the separate [SUB and SUBW reference proofs](sub/README.md). They do not change the Rocket v1 export.

## Check the proofs

```sh
scripts/check.sh
```

You need Git, curl, Python 3.9 or later, `zstd`, tar with Zstandard support and about 4 GB of disk space. The first run downloads Lean and `lean-sail`. Later runs work offline. The script does not use `elan` and does not change a global toolchain. All output goes to `.build/` and `.lake/`. Delete both directories to clean up.

The script does these steps:

1. It verifies the installed Lean files against the pinned archive. It compares the `lean-sail` commit and each model file with the pins.
2. It builds the generated model and the proofs.
3. It runs `leanchecker --fresh`. This checks every declaration again in an empty kernel environment.
4. It audits the dependencies and compares the report with [evidence/audit.txt](evidence/audit.txt).
5. It checks each file in `tests/negative/` with `lake env lean --json`. Lean must exit 1 with one error on the last line of that file. The first line must give the exact audit error or the expected type after `-- expect: `. For type errors the supplied term must also match. Any output on stderr fails the test.

The compatibility runner uses the same [negative checks](scripts/check_negative.py) on both Lean versions. Run `python3 -B tests/test_negative.py -v` to test the checks with simulated failures.

`tests/mutate-model.sh` changes the generated clauses in a temporary copy. ADDW zero-extends and ADD subtracts. Both proofs must fail.

## Generate the model again

```sh
scripts/generate.sh
```

This script builds the Sail compiler in a private opam root. It runs the `generated_lean_rv64d` target of `sail-riscv`. It then compares the output with [model/SHA256SUMS](model/SHA256SUMS). You also need opam, CMake, a C++ compiler, GMP, pkg-config, Python 3 and Z3. The script takes about 15 minutes and 3 GB. `--update` replaces the stored model. Use it only in a reviewed contract revision.

The stored archive holds the unmodified generator output, the configuration and the upstream licence.

## Pins

[pins.env](pins.env) is the source of truth.

| Input | Pin |
|---|---|
| RISC-V model | `riscv/sail-riscv` release `2026-11-02-a83603b` |
| Configuration | `rv64d_v256_e64.json`, all modules |
| Sail compiler | `rems-project/sail` commit `0f510569` |
| Lean support library | `rems-project/lean-sail` tag `v8` |
| Lean | 4.29.0, selected by the Sail compiler |

Upstream CI passed its full Lean build with this model and this compiler. The newer 0.17.1 model release does not work: Sail 0.20.3 rejects an `Sdtrig` register type, and the Lean build fails in upstream CI.

## How the references connect to Sail

| File | Content |
|---|---|
| [Execution.lean](SpinalLeanRiscv/Execution.lean) | Runs a Sail computation with the interpreter from `lean-sail`. Proves the effect of the generated ADD and ADDW clauses for every register index and every state where the two source reads succeed. |
| [Reference.lean](SpinalLeanRiscv/Reference.lean) | Defines both references. Each one puts the operands in `x1` and `x2`, runs the generated clause, and reads `x3`. |
| [Arithmetic.lean](SpinalLeanRiscv/Arithmetic.lean) | Proves the closed forms. |
| [Dispatch.lean](SpinalLeanRiscv/Dispatch.lean) | Proves that the top-level Sail `execute` runs the same clauses. |
| [Audit.lean](SpinalLeanRiscv/Audit.lean) | Defines the dependency audit commands. |

The definitions contain no arithmetic formula and no default value. The formulas appear only in theorems:

```lean
theorem sailAdd_eq  (a b : BitVec 64) : sailAdd a b = a + b
theorem sailAddw_eq (a b : BitVec 64) : sailAddw a b = (a.setWidth 32 + b.setWidth 32).signExtend 64
```

`execute_add` and `execute_addw` state the value that Sail gives to its register write. This is before the model discards writes to `x0`, as the request requires.

`sailAddw_witness` proves that 0x7fffffff plus 1 gives 0xffffffff80000000. `zeroExtendedAddw_ne_iff` proves that a zero-extending ADDW is wrong exactly when bit 31 of the low-word sum is set.

## Use the references in a hardware proof

Add this package as a local Lake dependency. Run `scripts/prepare.sh` first. Import `SpinalLeanRiscv.Arithmetic`. Use Lean 4.29.0. Repeat the two `require` entries from [lakefile.toml](lakefile.toml) with adjusted paths, because Lake uses the entries of the root package.

Rewrite with `sailAdd_eq` or `sailAddw_eq`, then prove the bit-vector goal. Do not close the goal with `native_decide`. If you use `bv_decide`, check its axioms: it can add compiler trust that the audit rejects.

## Dependencies and trust

The references and arithmetic theorems use only `propext`, `Classical.choice` and `Quot.sound`.

The two theorems about the top-level `execute` also list external axioms from the official `RiscvExtras.lean`. They declare operations such as floating-point arithmetic and reservations. `execute` covers every instruction, so it refers to them. The ADD and ADDW clauses do not.

You must trust these parts:

- The Lean kernel and the three foundations. The certificate uses Lean 4.36 to elaborate a model generated for 4.29. The [term comparison](../compat/evidence/summary.txt) found 59 changed Lean library constants in the reference dependencies. It did not prove the two libraries equivalent.
- The selection of `execute_RTYPE` and `execute_RTYPEW`. [Dispatch.lean](SpinalLeanRiscv/Dispatch.lean) checks their connection to `execute` separately. The certificate export omits those dispatch theorems.
- The Sail compiler and its Lean backend. No proof connects the Sail source to the generated Lean.
- The `lean-sail` library, which defines the Sail primitives and the sequential interpreter. This interpreter selects choice zero and ignores barrier and architectural exception effects. The two arithmetic clauses only read two registers and write one. Review the interpreter before extending this argument to instructions with other effects.
- The official Sail model as a statement of the ISA.
- The definitions in `Execution.lean` and `Reference.lean`. Review them with the contract.

## Limits

The review at `8c43bf8c` found that a discarded proof could make a handwritten formula pass a dependency check. The transport test could also omit changed declarations of unsupported kinds. The checker pins the exact reference export for this pilot. The updated audit checks the exact interpreter calls by definitional equality. The [transport check](../compat/README.md) classifies each changed declaration in the model dependency graph.

- The scope is the ALU result of ADD and ADDW. There is no claim about decode, operand selection, `x0` suppression, retirement or a core.
- The configuration is the official RV64 default. It enables extensions that BOOM does not have. It is not a BOOM profile. Both clauses depend on XLEN, not on those extensions.
- The audit in this package is a self-check. The independent checker must apply its own contract. `#audit_uses` finds a dependency but does not prove that a definition has the correct meaning.
- This package supplies the reference only. The [bundled Rocket fixture](../rocket/formal/spinallean/README.md) uses the Lean 4.36 compatibility build to prove both results.

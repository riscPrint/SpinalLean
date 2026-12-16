# P5u external function parameters

Base `cbeade0336405c92e082f5e248777a0142b2cfa3`. This experiment uses the two
[reviewed imports](../P5a/review.md). It changes no generated source,
approved export, axiom policy or processor claim.

## Question

Can the Lean kernel check ADD dispatch for every implementation of the
external operations? A parameter of the correct type in the wrong position
must fail the binding check. Reattaching even one original operation must
fail the dependency audit.

## Construction

[Parameters.lean](../../../profiles/add/parameters/Parameters.lean) reads
the elaborated `execute` and `ext_decode` definitions and their transitive
dependencies. It takes the external operations from the axiom sets. Each
must come from `LeanRV64D.RiscvExtras`. Only `plat_term_write` needs a
universe argument. The check requires level 1 at every affected use.
The quantifier for this operation covers functions over `Type` at that
level. When composing the roots, use the same argument for
`sys_enable_experimental_extensions` in both.

The code builds 434 definitions in a new namespace. It takes dependencies
first. Each definition receives its external operations in name order.
All uses of one operation refer to the same parameter. All other constants
stay unchanged. An affected type, unsupported declaration, cycle, changed
count or unexpected universe stops the run.

For each external type, Lean proves `Nonempty` without external axioms.
The default witnesses serve only this purpose. No default enters a model.
The kernel checks both original functions against the copies applied to the
original external operations by reflexivity. Each equality has the original
constant on the right. A separate check reconstructs the exact application
on the left from the original dependency list.

[Tests.lean](../../../profiles/add/parameters/Tests.lean) also proves
`CheckParameters.add`. For **every** assignment of the 73 parameters and
all register indices, the new dispatcher applied to
`.RTYPE (rs2, rs1, rd, .ADD)` equals the generated
`execute_RTYPE rs2 rs1 rd .ADD`. This is an equality of computations
before interpretation. The proof imposes no condition on the register file.

## Evidence

| Object checked | External operations as inputs | External axioms retained |
|---|---:|---:|
| Open dispatcher | 73 | 0 |
| Open decoder | 1 | 0 |
| Universal ADD dispatch proof | 73 | 0 |
| Equality with original dispatcher | 0 | 73 |
| Equality with original decoder | 0 | 1 |

The open functions and the ADD theorem use only `propext`,
`Classical.choice` and `Quot.sound`. Specialization to the original
functions retains **all** original dependencies. The script compares the
complete printed lists with [P5a](../../../profiles/add/import/evidence/axioms.txt).
This is a separate check from the proof of the universal statement.

- Swapping `riscv_f16Add` and `riscv_f16Sub` still gives a well-typed
  application of the expected type. The kernel distinguishes the two
  constants. The same exact binding check used for the positive case
  rejects this application. No claim of differing ADD results is needed.
- Supplying `sys_enable_experimental_extensions` directly to the open
  decoder makes the audit fail with that exact unapproved dependency.
  The test requires the diagnostic.

An earlier trial tried to reduce the entire dispatcher after a parameter
swap. I stopped that comparison after more than six minutes. It gave
no verdict. The final test compares the binding directly.

## Reproduce

Use Bash at the fork root with the [P5a tools](../P5a/review.md).
Start without `SpinalLean/profiles/add/import/.build` for a clean run.
The first run needs network access. No random seed is used.

```sh
scripts/with-lock.sh boom SpinalLean/profiles/add/parameters/check.sh
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5u --base cbeade0336405c92e082f5e248777a0142b2cfa3
git diff --check cbeade0336405c92e082f5e248777a0142b2cfa3
```

[The script](../../../profiles/add/parameters/check.sh) runs P5a first.
It compiles the new declarations in a fresh directory for each Lean
version. It checks the proofs, negative controls and axiom lists and
compares the two result logs. It removes its temporary directory on exit.
Remove the private import build after all dependent jobs stop.

The first local run used a private copy of the rebuilt P5a projects on
macOS arm64. It rechecked the toolchains, source pins and import evidence.
Both Lean 4.29.0 and 4.36.0 passed with identical P5u output. The original
Sail suite is separate. An independent run from the committed sources rebuilt
both P5a projects without Lake caches. It reproduced the checks on both Lean
versions, including the two negative controls. This check does not compare 4.29 and 4.36 terms
for equivalence. It does not establish the actual decode, NTL hint effects,
PC update, RTL correspondence or a processor proof. No new trust root
or export is approved by this experiment.

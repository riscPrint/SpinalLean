# P5c ADD dispatch review

Base `7da97ef2b774324cb336a89155351302a0cb0387`. This change owns
[dispatch](../../../profiles/add/dispatch/) and this result directory.
It supplies intermediate lemmas for [P0](../../../profiles/add/README.md).
It cannot authorize an export.

## Statement and use

[SpinalLeanRiscv.P5c](../../../profiles/add/dispatch/P5c.lean) imports the
existing dispatch proof. In namespace `SpinalLean.P5c`, the ADD theorem is

```lean
theorem dispatch_add (rs2 rs1 rd : regidx) :
    execute (.RTYPE (rs2, rs1, rd, .ADD)) = execute_RTYPE rs2 rs1 rd .ADD
```

Both sides are generated `SailM ExecutionResult` computations. There is no
state, exception, distinctness or decode premise. The generated index
contains five bits. All indices, including x0 and aliases, are allowed.
The theorem does not assert that every ADD word decodes to RTYPE.

For each row, the named theorem proves
`execute (.NTL h) = pure (execute_NTL h)` for that exact constructor.
The word column identifies the P0 case. Proving the mapping is P5b work.

| Word | h | Theorem |
|---|---|---|
| `0x00200033` | `.NTL_P1` | `dispatch_ntl_p1` |
| `0x00300033` | `.NTL_PALL` | `dispatch_ntl_pall` |
| `0x00400033` | `.NTL_S1` | `dispatch_ntl_s1` |
| `0x00500033` | `.NTL_ALL` | `dispatch_ntl_all` |

Build this module in the matching P5a project. After proving the decoder
result from the independent image, rewrite the instruction passed to
`execute` in the continuation. Use `rw [dispatch_add]` or the matching
NTL theorem. The equality holds before interpretation. It also applies
inside `Riscv.run` with the state left by the preceding operations.
No proof here replaces the decoder, constructs a new state per step or
uses an RVFI report as input.

## Effects

Source lines refer to `model/LeanRV64D/` in the pinned archive.
`InstsEnd.lean:74623-74635` selects the two branches.
`add_effects` unfolds the generated clause at lines 70187-70210 and
uses the free monad laws in
[Execution.lean](../../../riscv/SpinalLeanRiscv/Execution.lean).
It proves the top computation reads `rX_bits rs1`, then `rX_bits rs2`,
then calls `wX_bits rd (a + b)` at width 64 and returns
`RETIRE_SUCCESS` if all operations succeed. No extra dispatch effect
appears. This equality retains the accessors and their errors.

In `Regs.lean:650-738`, x0 reads zero and discards writes. A nonzero write
updates the register and looks up the register name for a callback.
The lookup has a pattern failure path. The final callback returns unit
in `Callbacks.lean:255-256`. The sequential interpreter in lean-sail
`Sail/ArchSemSequential.lean:50-97` throws `.Unreachable` on a missing
register. This work does not prove successful access or state projection
for every legal P0 state.

`execute_NTL` at `InstsEnd.lean:70739-70740` returns success.
`ntl_effects` proves that top dispatch is pure success for every hint.
The audit checks that the interpreter returns the entire input state
unchanged. No GPR access occurs. The adapter still owes the encoded
source observations. PC setup and advancement are separate operations.

## Clean reproduction

At the fork root use Bash and the [P5a prerequisites](../P5a/review.md).
Start without `SpinalLean/profiles/add/import/.build`. That disposable
directory holds both Lake projects, the toolchains and all logs. The
first run needs network access. No random seed is used.

```sh
set -e
base=7da97ef2b774324cb336a89155351302a0cb0387
d=SpinalLean/profiles/add
python3 -B scripts/spinallean_tasks.py show P5c
scripts/with-lock.sh boom "$d/import/run.sh"
scripts/with-lock.sh boom "$d/dispatch/check.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5c --base "$base"
git diff --check "$base"
```

For the original reference suite, stage the unpatched inputs in the
private P5a source directory after the import run.

```sh
r="$d/import/.build/riscv"
cp -R SpinalLean/riscv/{SpinalLeanRiscv,SpinalLeanRiscv.lean,lakefile.toml,lake-manifest.json,tests,evidence} "$r/"
scripts/with-lock.sh boom "$r/scripts/check.sh"
```

Remove the private `$d/import/.build` after all jobs stop. Keep the
unmerged checkout for independent reproduction.

## Checks and failure reasons

[check.sh](../../../profiles/add/dispatch/check.sh) first rechecks the
P5a evidence and its eight controls. Run the full import procedure first.
A cached inventory alone does not establish fresh inputs. The script
stages P5c in each private project and runs these commands with its
pinned toolchain. Here `$here` is the absolute dispatch directory.

```sh
lake build SpinalLeanRiscv.P5c
lake env lean -DwarningAsError=true SpinalLeanRiscv/P5c.lean
lake env lean -DwarningAsError=true "$here/Audit.lean"
```

[Audit.lean](../../../profiles/add/dispatch/Audit.lean) compares the
elaborated theorem types with separate goals before unfolding. This
keeps the generated constructors visible. Each negative test uses
`#guard_msgs` to require its specific error. A failure in an import,
proof or other declaration fails the run.

* `wrongClause` proves valid SUB dispatch. The ADD goal rejects both
  SUB occurrences. An interpreter example distinguishes the results
  on x1 = 7 and x2 = 9 with rd = x3. ADD writes 16. SUB writes
  `0xfffffffffffffffe`. This test alone uses the pilot operand state.
* `extraPremise` has the correct ADD conclusion but requires normal
  retirement for every interpreter state. This excludes exceptions.
  The extra binder fails the unconditional type check even when the
  proof ignores it.
* Submitting `dispatch_ntl_pall` for NTL_P1 fails the constructor check.
  Both reduce to pure success. A comparison of reduced results would
  miss this substitution.

The first two diagnostics are `REJECTED wrongClause: expected unconditional
RTYPE ADD dispatch` and `REJECTED extraPremise: expected unconditional
RTYPE ADD dispatch`. The third requires `REJECTED SpinalLean.P5c.dispatch_ntl_pall:
expected NTL dispatch for LeanRV64D.ntl_type.NTL_P1`. These are local
regression checks. They are outside the trusted checker.

## Local results and axioms

Both Lean 4.29.0 and 4.36.0 printed
`PASS P5c dispatch examples, negative controls and axiom comparison only`.
The two P5c files passed with warnings as errors. Lake also replayed
existing dependency warnings from Vmem and, on 4.36, Execution.
Smoke, scope and whitespace checks passed. Smoke checks repository
structure and examples only.

The two `p5c-audit.txt` logs were byte-identical. Their SHA-256 was
`65c68d1fddcb39a4c9f1f1ddb556518389fff11792a157206f9090e74d44ceb1`.
Each of the five dispatch theorems and both effect theorems printed
the same 76 axiom names as
[the P5a execute list](../../../profiles/add/import/evidence/axioms.txt#L5-L80).
I checked the printed sets against that file as well as the in-process
`collectAxioms` checks.

* Lean contributes `propext`, `Classical.choice` and `Quot.sound`.
* `LeanRV64D.RiscvExtras` contributes all 67 floating-point functions
  listed there, plus `cancel_reservation`, `get_16_random_bits`,
  `load_reservation`, `match_reservation`, `plat_term_write` and
  `sys_enable_experimental_extensions`.

These are transitive dependencies of the unrestricted `execute` in
each statement, even for pure NTL. The selected computations do not
call those 73 external functions. The dependency check gives no
permission to trust them. No approved set changed. The export remains
open.

## Local procedure and limits

I used macOS arm64, Python 3.15.2 and Git 2.56.1. I made a private
APFS copy with `cp -cR` of the integrator's rebuilt P5a
`.serial-build/P5a-check/SpinalLean/profiles/add/import/.build` at
`$d/import/.build`. I ran the locked import procedure in this checkout.
It checked both complete toolchains, the pinned sources, the compatibility
guards and the P5a evidence. For the separate unpatched reference run I
also copied the matching private base caches before running the reference
command above.

```sh
for p in generated/model lean-sail; do
  cp -cR "$d/import/.build/base/.build/$p/.lake" "$r/.build/$p/"
done
```

The original 4.29.0 suite passed its fresh kernel replay of
`SpinalLeanRiscv.Dispatch`, dependency comparison and ten negative tests.
That replay covers the original module only. No shared cache was used
in place or modified.

The integrator rebuilt both P5a imports without Lake caches. The
[dispatch audit](../../../profiles/add/dispatch/Audit.lean) now also
checks the exact type of `add_effects`, including the order of register
reads. Both audit logs still have the digest above. The separate clean
4.29.0 run reproduced the kernel replay, dependency audit and all ten
negative tests. The 73 external operations remain visible on the
original dispatcher. These results do not authorize a new export.

[The P5a report](../P5a/review.md) records differences between the
toolchains. The two checks use separate project trees and the same
P5c source. No equality across toolchains, executable code generation,
new reference digest, decoder proof, processor verification or hardware
result follows. The processor contract retains **RVFI fidelity** and
**translation fidelity**. Neither assumption enters these lemmas.
P5b, P5 and the state, observation and progress obligations remain
separate. The integrator owns review and registry changes.

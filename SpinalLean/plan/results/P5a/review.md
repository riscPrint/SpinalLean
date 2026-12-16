# P5a ADD import review

Base `e37ef67e0f6aa588a251e73bb22570cc6671de11`. Only
[the import example](../../../profiles/add/import/) and this record change.
The check asks whether both pinned Lean environments can import the P0
roots with the expected types, dependencies and axiom reports. The Rocket
clause digest must fail even if every Lean check succeeds.

## Reproduce

Use a clean fork checkout with Bash, Python 3.11+, Git, curl, rsync, patch,
tar with zstd support, zstd and sha256sum or shasum. Run at the fork root.
The first run needs network access for the pinned Lean releases and lean-sail.
There is no random seed.

```sh
d=SpinalLean/profiles/add/import
scripts/with-lock.sh boom "$d/run.sh"
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope P5a --base e37ef67e0f6aa588a251e73bb22570cc6671de11
git diff --check e37ef67e0f6aa588a251e73bb22570cc6671de11
```

The disposable directory is `$d/.build`. It holds private toolchains,
sources, Lake projects, logs and term dumps. Remove it after the jobs stop.
For an individual audit after the run, use the same checked toolchain as
the project. Run this example in Bash on a supported host.

```sh
(
  here="$PWD/SpinalLean/profiles/add/import"
  source "$here/.build/riscv/scripts/common.sh"
  source SpinalLean/compat/pins.env
  for side in base target; do
    version=$LEAN_VERSION
    if [[ $side == target ]]; then version=$TARGET_VERSION; fi
    (cd "$here/.build/$side" &&
      PATH="$BUILD/lean-$version-$LEAN_PLATFORM/bin:/usr/bin:/bin" lake env lean "$here/Audit.lean")
  done
)
```

## Local result

On macOS arm64 the locked command printed
`PASS P5a import inventory and negative controls only`. Both toolchain
trees matched the pinned archives. The two audit logs were byte-identical.
The repeat run reproduced the snapshot. Smoke, task scope and whitespace
checks passed. Smoke checked the repository and examples only.

This run used private copies of the release archives, lean-sail sources
and matching per-version compatibility caches. Lake built DecodeExt and
the P5a module for each version. The first comparison produced the initial
snapshot for review. The runner never writes to the tracked evidence.
The integrator then rebuilt both projects on macOS arm64 with no Lake
caches. Only pinned toolchain archives were staged for that run.
All evidence files matched. The two audit logs matched byte for byte.
The expanded checks below passed on this output. Use a fresh
`profiles/add/import/.build` for an independent run. Linux was not tested.
No full compatibility or Rocket replay ran as part of this task.

## Inputs and scope

The runner checks each complete toolchain against its release archive,
all [stored members](../../../riscv/model/SHA256SUMS) and both unpatched
[tree hashes](../../../compat/pins.env). It uses sail-riscv
`a83603b6995428b9df2c464f98e18a7b0ae488fe`, `rv64d_v256_e64.json`
and lean-sail `1e5b216bf881ef08da160db63b44ecda430802d6`.
It applies the existing support patch on both sides. Only 4.36 gets the
five checked guards in `Defs.lean`. They suppress runtime code generation
errors. A successful import gives no evidence that the interpreter runs
as compiled code. The support patch affects the pilot reference and its
test. The P5a module imports the interpreter through `SpinalLeanRiscv.Execution`
and the decoder through `LeanRV64D.DecodeExt`. It does not use the pilot
operand state or the pilot theorems.

[P0](../../../profiles/add/README.md) supplies an immutable little-endian
image at the reference PC, including address zero. The input to
`ext_decode` is a 32-bit word. No RVFI value supplies it. The roots exclude
platform fetch and hart stepping. An unrestricted `execute` still contains
branches for other instructions and their platform effects.

## Effect review

The line numbers below refer to the unpatched archive under
`model/LeanRV64D/`. These are source observations and static dependencies.
No branch or state projection theorem was attempted.

* `DecodeExt.lean:238` calls `encdec_backwards`. In
  `InstsEnd.lean:328-340`, the enabled NTL branch precedes ordinary ADD.
  For rd = rs1 = x0, rs2 = 2, 3, 4, 5 map to NTL_P1, NTL_PALL, NTL_S1,
  NTL_ALL respectively. See `ZihintntlTypes.lean:283-307` and
  `PlatformConfig.lean:1287,6131`. The pure `execute_NTL` returns success.
  Dispatch lifts it with `pure`. It does not read or write GPRs.
  The adapter still owes both encoded operand observations for all four.
* Before ordinary ADD, `InstsEnd.lean:349` tests Zicfilp. The enable check
  reads `cur_privilege` and, in M mode, bit 10 of `mseccfg`. See
  `PlatformConfig.lean:5672,6112-6115,6199,6267-6269`. The mutual recursion
  compiles through shared definitions. The audit checks the register names
  and field accessor directly. A later state construction must account
  for these reads even with no pending landing pad. Do not assume an
  absent register returns zero.
* `InstsEnd.lean:557-582,74623-74635` uses RTYPE (rs2, rs1, rd, ADD).
  The ADD clause at 70187 reads rs1 then rs2 and calls `wX_bits`.
  `Regs.lean:650-738` supplies x0 as zero and discards writes to it.
  A nonzero write includes register name lookup and a callback.
  The full lookup contains a pattern failure path. The final callback
  and the PC callback return unit in `Callbacks.lean:252-256`.
* `Step.lean:498` inlines the PC setup. The local `preparePC` spells out
  the operation in `SailM`. The generated step puts it inside `SailME.run`.
  The import test does not prove the two contexts equivalent.
  The operation reads PC, adds 4 at width 64
  and writes nextPC. It does not call the branch helper `set_next_pc`.
  After normal success P0 requires `tick_pc ()`. It reads nextPC, writes
  PC and reads PC for the callback (`PcAccess.lean:248-250`).
* `SpinalLean.Riscv.run` uses `interpretSailEffects` in
  `Sail/ArchSemSequential.lean:50-97`. Missing registers throw
  `.Unreachable`. Writes insert values. The interpreter propagates errors
  and selects zero for a nonempty finite choice. It rejects empty choices,
  missing memory bytes and tagged memory. It models byte memory, cycle
  counts and printed messages. It ignores barriers, write announcements,
  cache and TLB operations, translation markers and exception notifications.
  The static dispatch graph includes memory, barriers and undefined choices.
  Excluding those effects on P0 inputs remains a proof obligation.

## Dependencies on both toolchains

The [audit](../../../profiles/add/import/Audit.lean) checks required names
separately for each root. The table counts non-internal definitions under
`LeanRV64D.Functions` in each `#audit_uses` report, including the root if it
qualifies. The sets overlap. This count excludes support functions, types,
constructors and recursors. The full lists are in each project's `audit.txt`.
The [effect inventory](../../../profiles/add/import/evidence/effects.txt)
selects non-internal `Sail.ArchSem.PreSail` definitions from the same
closure. An empty list for the interpreter means it consumes effects
through a different namespace.

| Root | Generated functions | Lean axioms | External axioms |
|---|---:|---|---:|
| ext_decode | 254 | propext, Quot.sound, Classical.choice | 1 |
| execute | 1405 | propext, Quot.sound, Classical.choice | 73 |
| execute_RTYPE | 26 | propext, Quot.sound | 0 |
| execute_NTL | 2 | none | 0 |
| preparePC | 0 | propext | 0 |
| tick_pc | 2 | propext | 0 |
| run | 0 | propext, Quot.sound, Classical.choice | 0 |

The [axiom report](../../../profiles/add/import/evidence/axioms.txt)
lists all names from `#print axioms` and the reference audit. The union
contains 76 distinct axioms. Of 73 from `LeanRV64D.RiscvExtras`, 67 are
floating-point operations. The others are `cancel_reservation`,
`load_reservation`, `match_reservation`, `get_16_random_bits`,
`plat_term_write` and `sys_enable_experimental_extensions`. The last is
also the decoder's one external axiom. The general `hartSupports`
definition includes experimental extensions. This dependency does not
show that a legal ADD uses an experimental extension. The inventory
grants no new axiom permission. Any later proof retaining unapproved
dependencies must stay open.

## Comparison and controls

The [summary](../../../profiles/add/import/evidence/summary.txt) records
the explicit roots, Lean commits and SHA-256 of each dump and audit.
[Model changes](../../../profiles/add/import/evidence/changes-model.txt)
and [toolchain changes](../../../profiles/add/import/evidence/changes-core.txt)
list every differing or one-sided name. A is Lean 4.29.0. B is Lean 4.36.0.

| Group | A total | B total | Same text | Changed text | A only | B only |
|---|---:|---:|---:|---:|---:|---:|
| Generated model, Sail and local support | 5925 | 5934 | 5211 | 710 | 4 | 13 |
| Lean library | 1352 | 1530 | 1194 | 94 | 64 | 242 |

Among the seven roots, `execute_RTYPE` and `tick_pc` differ directly.
The other five have matching text. Dependencies with changed text include
`encdec_backwards`, `encdec_ntl_backwards`, `encdec_reg_backwards`,
`wX`, `FreeM.bind`, `FreeM.liftM` and `interpretInstructionEffect`.
[Dump.lean](../../../compat/lean/Dump.lean) follows types, values,
constructors and recursor rules. It omits theorem bodies and ignores
binder names and metadata. Use the separate Lean axiom checks for proof
dependencies. No equality check transported these terms between versions.
A text difference alone does not show different behavior. In the toolchain,
`Decidable.isTrue` and `Decidable.isFalse` change from constructors to
definitions. The import audit does not prove transport of these changes.

After matching the snapshot, [check.sh](../../../profiles/add/import/check.sh)
substitutes the actual `REFERENCE_SHA256` from the pilot into the target
model digest field. It also removes each of the seven root lines in separate
copies. Checking the explicit list matters because `execute` itself
depends on `execute_NTL`. The run produced these diagnostics.

```text
REJECTED: clause-only reference digest cannot cover decode and dispatch
REJECTED: missing explicit root ext_decode
REJECTED: missing explicit root execute
REJECTED: missing explicit root execute_RTYPE
REJECTED: missing explicit root execute_NTL
REJECTED: missing explicit root preparePC
REJECTED: missing explicit root tick_pc
REJECTED: missing explicit root run
```

These are regression checks on the import inventory. They authorize no
export. P5b, P5c and P5 still need the decode and dispatch proofs, effect
analysis for legal inputs, compatibility review and independent replay.
This example makes no hardware, RVFI, translation, retirement or progress
claim. No approved input, registry or public library export changed.

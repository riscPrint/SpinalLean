# SpinalLean integration

This directory runs work package C3. It connects the generated model, the [RTL frontend](../rtl/README.md) and the [checker](../checker/README.md) on real hardware.

**Full replay on macOS arm64.** The [production report](evidence/rocket-accepted.json) records seven proved obligations. The [mutant report](evidence/rocket-rejected.json) records a changed RTL definition and a failed ADDW proof. Both runs used the same proof export with a fresh target binding and manifest. The macOS sandbox denied network access to the checker and its child processes. The original reviewer passed 57 checker tests and five RTL-only runs. The updated checker passed 58 tests. Its [execution record](evidence/rocket-execution.json) identifies the binary and requested network policy. The new reports add nine Python file digests. All other report fields matched after replay with the original proof and a saved elaboration.

**RTL-only test.** For the frozen Rocket RTL, the checker reports `rtl-correspondence` as `PROVED` for ADD and ADDW. This means that the emitted Verilog and the generated Lean model give the same `io_out` for all operand pairs, with `fn = 0` and the required `dw`. **It does not say that the result is correct.** This negative control omits the reference. The checker must refuse that package.

| File | What |
|---|---|
| `common.py` | The two roles: `Producer` (untrusted proof author) and `bind_and_check` (recipient) |
| `rocket/check.py` | RTL-only control runs and their expected results |
| `rocket/RocketMutant.lean` | True but insufficient facts about the mutant |
| `evidence/rocket-rtl.json` | Hashes and results of the last recorded run |

## Replay the full contract

Run from the fork root in Bash with the [required tools](../README.md#setup) on PATH. The preparation script fetches the public hardware revision and adds the bundled fixture. Preserve the reports before removing the disposable BOOM directory. The fixture checks the hardware sources. Local hardware edits can change the target. Use Lean 4.36.0 in PATH and a new output directory. The compatibility script checks the reference export with the checker in this checkout.

```sh
set -e
WS="$PWD"
unset RVW_SPINAL_SOURCE
BOOM="$(mktemp -d)/boom"
"$WS/scripts/prepare-rocket.sh" "$BOOM"
export PATH="$(cd SpinalLean/backend && dirname "$(elan which lean)"):$PATH"
BACKEND="$WS/SpinalLean/backend"
RISCV="$WS/SpinalLean/riscv"
COMPAT="$WS/SpinalLean/compat"
CHECKER="$WS/SpinalLean/checker"
"$RISCV/scripts/prepare.sh"
"$WS/scripts/with-lock.sh" boom "$COMPAT/run.sh" --keep "$RISCV"
cd "$BOOM"
OUT="$BOOM/generated/spinallean/combined"
CORE="$BOOM/formal/spinallean"
"$WS/scripts/with-lock.sh" boom python3 -B "$CORE/correspondence.py" \
  --backend "$BACKEND" --rtl "$CHECKER/../rtl" --out "$OUT"
python3 -B "$CORE/sail.py" --rtl "$CHECKER/../rtl" --compat "$COMPAT" --out "$OUT"
python3 -B "$CHECKER/../integration/rocket/replay.py" --generated "$OUT" \
  --evidence "$CORE/evidence" --reference "$COMPAT/.build/reference.ndjson" \
  --proof "$OUT/sail-proof.ndjson" --out "$OUT/replay" --deny-network
```

The producer reports in the fixture set `independentCertificateReplay` to false. Only the separate replay command runs the recipient checker. The last command uses the macOS sandbox to block network access for the checker and its children. On other systems omit the flag and arrange network isolation separately. The checker still runs local tools including Yosys. The initial preparation can download dependencies.

The recipient must supply the hardware evidence, generated model and Sail reference independently. Only the proof may come from the worker. The runner checks the source hashes, exports the recipient model again, and builds the binding and package. It tests the same proof on a zero-extension mutant with a fresh binding. The command succeeds only if all seven production obligations pass and replay detects the mutant. Inspect `replay/correct/report.json` and `replay/mutant/report.json`. The runner also writes `replay/execution.json` with the checker binary digest, input digests and the network policy requested by the caller. This record does not independently prove sandbox enforcement.

The Rocket runner checks both RTL digests and the hardware records from the fixture. The checker pins the model export, the frontend sources and the RTL-to-netlist digest pairs. A different lowering or new target needs separate review. The mutant must retain a proved ADD result and fail ADDW. The binding alone cannot establish the hardware source revision.

The reference uses the generated RV64D clauses with operands in x1 and x2 and a result in x3. The Lean 4.36 compatibility patch suppresses compiler diagnostics on selected declarations. The audit of `8c43bf8c` accepted those guard locations for this exact reference. Review changes to guard placement and the [reference assumptions](../riscv/README.md#limits) before approving another export. The proof depends on the model generator, the selected clauses and interpreter, and the [checker trust assumptions](../checker/README.md#what-you-must-trust). It covers two-state combinational results for fixed controls. It does not cover a complete core.

## Reproduce the RTL-only test

You need the Lean toolchain in `../checker/lean-toolchain`, Python 3.11 or later and the pinned Yosys. Use the preparation and PATH steps above through the export command. Set these variables to absolute paths:

| Variable | Path |
|---|---|
| `WS` | This fork root |
| `BOOM` | The spinal-boom checkout |
| `BACKEND` | `SpinalLean/backend` in this fork |
| `OUT` | A new disposable directory |

1. Generate the model and the RTL in one elaboration. This step compiles the core, so it uses the lock.

   ```sh
   cd "$BOOM"
   "$WS/scripts/with-lock.sh" boom python3 -B formal/spinallean/run.py emit "$OUT/generated" --backend "$BACKEND"
   ```

2. Run the checks. They take about two minutes.

   ```sh
   python3 "$WS/SpinalLean/integration/rocket/check.py" \
     --evidence "$BOOM/formal/spinallean/evidence" --core "$BOOM/formal/spinallean" \
     --generated "$OUT/generated" --out "$OUT/rocket" --record "$OUT/rocket-rtl.json"
   diff "$OUT/rocket-rtl.json" "$WS/SpinalLean/integration/evidence/rocket-rtl.json"
   ```

3. Delete `$OUT`.

The script stops if the RTL, the generated model and their records do not have one elaboration. A different build of Yosys or of the Lean library changes the hashes in the record. It must not change the results.

## Runs

| Run | RTL | ADD | ADDW | Why |
|---|---|---|---|---|
| `correct` | production | `PROVED` | `PROVED` | |
| `correct-checker-view` | production | `PROVED` | `PROVED` | The package omits the RTL view. The proof uses the checker's view. |
| `mutant-old-package` | mutant | `PROVED` | `KERNEL_REJECTED` | The package is refused with `REDEFINED`. It carries the view of the production RTL. |
| `mutant-checker-view` | mutant | `PROVED` | `KERNEL_REJECTED` | The old proof does not fit the changed hardware. |
| `mutant-restricted-domain` | mutant | `PROVED` | `CLAIM_MISMATCH` | The theorem is true, but it excludes sums with bit 31 set. |

The mutant is the ALU with a zero-extended ADDW. Its ADD result is correct, so `PROVED` for ADD is right. `RocketMutant.lean` also proves that the full ADDW claim is false for the mutant, at 0x7fffffff plus 1.

The RTL-only runs omit `--reference`. For each operation, both Sail claims report `REFERENCE_MISSING`. `independent-replay` stays `UNKNOWN`. The script fails if a run closes one of these claims.

`RocketModel.lean` also contains two theorems about local formulas. They are steps in the proof. The checker does not count them as Sail evidence.

## Trust

The recipient trusts the parts in the [checker's list](../checker/README.md#what-you-must-trust). The recipient also trusts the model export: `rocketOut` must come from the generated file and the reviewed adapter. If the adapter is wrong, the correspondence proof or the later Sail proof fails. The proof files and the producer's RTL view are not trusted.

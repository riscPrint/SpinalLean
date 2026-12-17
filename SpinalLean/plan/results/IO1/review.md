# IO1 review record

Base `58ec02bb51d179013d23739eca5194054fc85632` on
`t3/spinallean-io1-drivers`.

Goal: classify the five AnalogDriver types and the inout direction. Specify
digital drive, float, resolution and limits. Fault: treat conflicting active
drivers as a fixed Boolean. The result is
[digital net resolution v1](../../../proposals/resolution/README.md). The
change adds that directory and this record. It changes no emitter, gate,
inventory, registry or checker.

Assumptions: two-state inputs, settled values, equal drive strength. The
external driver is one explicit `(enable, data)` pair for each bit.

## Reproduce from the fork root

Python 3.15.2, Lean 4.36.0, Temurin JDK 21.0.13, Icarus Verilog 14.0 devel
`s20251012-154-g50ca27fdf`, GHDL 6.0.0-dev `4.1.0.r1379.gbababe6b1` and
Verilator 5.049 devel `v5.048-26-g25d4827bd` on macOS arm64. No random
seeds. The bench applies every input value. `check.py` took about 35 s. It
ran without the shared lock. The sbt build used the lock.

```sh
base=58ec02bb51d179013d23739eca5194054fc85632
python3 -B scripts/spinallean_tasks.py show IO1
(cd SpinalLean/proposals/resolution && lean Resolution.lean)
python3 -B SpinalLean/proposals/resolution/check.py
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IO1 --base "$base"
git diff --check "$base"
```

The default run uses the released SpinalHDL 1.15.0 jars and Scala 2.13.14.
This run uses the core sources of this checkout and Scala 2.13.12.

```sh
scripts/with-lock.sh boom sbt -batch '++2.13.12!' core/compile idslplugin/packageBin \
  'export core/Runtime/fullClasspath' | tee classpath.log
(
  export SCALA_VERSION=2.13.12
  export SPINAL_CLASSPATH="$(grep '/core/target/scala-2.13/classes:' classpath.log | tail -1)"
  export SPINAL_PLUGIN="$PWD/idslplugin/target/scala-2.13/spinalhdl-idsl-plugin_2.13-dev.jar:$PWD/idslpayload/target/scala-2.13/classes"
  python3 -B SpinalLean/proposals/resolution/check.py
)
```

The negative run puts the IO1 fault in the model. Expect exit 1 for both values.

```sh
for value in false true; do
  sed "s/  | .level a, .level b => if a = b then .level a else .conflict/  | .level a, .level b => if a = b then .level a else .level $value/" \
    SpinalLean/proposals/resolution/Resolution.lean | (cd SpinalLean/proposals/resolution && lean --stdin)
done
```

## Observed results

- Lean exited 0. `order`, `exact`, `persists` and `external` depend only on
  `propext`.
- The released and source builds gave identical `check.py` output. In each
  build, Icarus Verilog and GHDL accepted 1400 rows each from 14 designs. The
  rows cover 0, 1, z and x. A second resolver in Python agreed on each row.
- SpinalHDL refused OneEnum in both printers with `???`. It also refused an
  inferred enum encoding, an inout port without Analog, two joined inout ports
  and a variable bit index.
- PhaseAnalog discarded the condition in CondChild and CondAlias. It removed
  the connection in CondLost. SpinalHDL printed all three without an error.
  It also printed the loop in Feedback.

| Fault | Rejected rows |
|---|---|
| The last assignment wins (Override) | 6 of 32 |
| The connection keeps its condition (CondChild) | 3 of 8 |
| The alias keeps its condition (CondAlias) | 6 of 16 |
| The external driver is hidden (OneBool) | 6 of 16 |
| An out port has no outside driver (OutPort) | 6 of 16 |
| Verilator result for a conflict (Override) | 14 of 32. Some rows read 0 and some read 1. |
| Verilator result for float and conflict (Internal) | 6 of 16. Float reads 0 and conflict reads 1. |

- With the fault in `join`, Lean exited 1 for 0 and for 1. It gave seven
  errors each time. The proofs at lines 80 and 96 gave two errors each.
  The checks at lines 132, 145 and 147 gave one each.
- Smoke, scope and whitespace checks passed.

## Limits

This is the spec suite. The fixtures test small designs in two simulators.
They do not prove that PhaseAnalog or a printer is correct for every design.
No emitted Lean model, synthesis, hardware or independent RTL proof exists
for a bus. The emitter still refuses all of these designs.

GHDL accepted the generated VHDL with `--std=08`. Other standards were not
tested. The text checks for EnumWire, InPort, OutPort, Feedback and CondLost
confirm the printed form only.

IO2 needs two decisions that this record does not make. The check for rules 1, 4 and 5
must run before PhaseAnalog, outside the write paths of IO2. The manifest
needs a field for the float policy.

## Review probes

The integrator repeated the release and source probes under the build
lock. Both runs reproduced the two additional failures found in review.
The Icarus Verilog bench in `dropped_drivers` checks these cases.

| Case | Source expectation | Generated Verilog |
|---|---|---|
| Overlap, input 01 | Conflict on bit 1 | 0 |
| SelfLink, drive bits 1 and 0 with 1 and 0 | Conflict | 10 |
| SelfLink, release bit 0 | Bit 0 reads 1 | 1z |

Lean rejected all three observations against the source drivers. The
regular vector benches share one external enable across the port. The
SelfLink probe controls the two bits separately. The two probes show
why the compiler must check the source before PhaseAnalog. They do
not add support for analog ports.

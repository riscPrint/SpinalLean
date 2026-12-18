# IP1 review record

Base `58ec02bb51d179013d23739eca5194054fc85632` on
`t3/spinallean-ip1-bindings`. The only changes are
[the proposal](../../../proposals/blackbox/README.md) and this directory.

## Claim and faults

A black box contract binds implementation bytes, parameters, pins, clock
wiring, a transition relation, latency and caller conditions to one
instance path. The check must fail in these two cases.

1. The instance has the same module name, parameter and ports, but other
   implementation bytes.
2. A result that the design requires from the box appears as a condition
   on the environment.

Assumptions: two-state values, at most one rising clock, synchronous
reset. The guarantee of each box stays `ASSUMED`. The checker always
reports `accepted: false`.

The second review added three faults. A false proof must not pass the
recipient replay. A pinned RTL file must not depend on other files or share a
module name with other RTL. A box must not hide a same-edge path in a witness.

## Replay from the fork root

macOS arm64, Python 3.15.2 and 3.11, Lean 4.36.0, Icarus Verilog from the
OSS CAD Suite, JDK 21, sbt 1.10.7, Scala 2.13.14. There is no random seed.

```sh
base=58ec02bb51d179013d23739eca5194054fc85632
python3 -B scripts/spinallean_tasks.py show IP1
python3 -B -m unittest discover -s SpinalLean/proposals/blackbox -v
python3 -B -m SpinalLean.proposals.blackbox.check --top Top \
  --binding-sha256 a0460b57b9eb9821449be071266ab54664df3d4ae3116e50ea76bf1ffc19a34c \
  --binding SpinalLean/proposals/blackbox/example/binding.json \
  --sites SpinalLean/proposals/blackbox/example/sites.json \
  --root SpinalLean/proposals/blackbox
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" SpinalLean/proposals/blackbox/BlackBox.lean \
  | diff -u SpinalLean/plan/results/IP1/axioms.txt -
PYTHONPATH=. python3 -B SpinalLean/plan/results/IP1/replay.py
(unset RVW_SPINAL_SOURCE; scripts/with-lock.sh boom bash SpinalLean/plan/results/IP1/check.sh)
RVW_SPINAL_SOURCE="$PWD" scripts/with-lock.sh boom bash SpinalLean/plan/results/IP1/check.sh
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope IP1 --base "$base"
git add -N SpinalLean && git diff --check "$base"
```

Show the name fault by hand. Expect exit code 2, no standard output and
`Top/div: implementation sources differ from the contract`.

```sh
temp=$(mktemp -d)
good=$(shasum -a 256 < SpinalLean/proposals/blackbox/example/ExtDiv.v | cut -d' ' -f1)
bad=$(shasum -a 256 < SpinalLean/proposals/blackbox/example/name_only/ExtDiv.v | cut -d' ' -f1)
sed "s/$good/$bad/" SpinalLean/proposals/blackbox/example/sites.json > "$temp/sites.json"
python3 -B -m SpinalLean.proposals.blackbox.check --top Top \
  --binding-sha256 a0460b57b9eb9821449be071266ab54664df3d4ae3116e50ea76bf1ffc19a34c \
  --binding SpinalLean/proposals/blackbox/example/binding.json \
  --sites "$temp/sites.json" --root SpinalLean/proposals/blackbox
rm -r "$temp"
```

`replay.py` takes several minutes. Each case that passes the inspection runs
`leanchecker --fresh`, which checks all of `Init` and `Std` again. `check.sh`
also runs `replay.py`.

## Observations

* **Checker.** All 15 test methods passed on Python 3.15.2 and 3.11. The
  example returned `STRUCTURE_ONLY` and `accepted: false`. Both boxes
  showed the guarantee as `assumed` and the environment as open. The slot also
  showed `independence` as `assumed`. An
  environment condition that reads `q` gave `q is an output. State it in
  the guarantee.`
* **Lean.** The file passed. [The axiom output](axioms.txt) contains only
  `propext`, `Classical.choice` and `Quot.sound`. `nameOnly` proves
  `y * b ≤ a` for the correct relation and refutes it for the decoy with
  `a = 1`, `b = 2`. `fullDrops_hidden` proves that this fault agrees with
  `slot` on every legal input. `fullDrops_fails` refutes `Moore`. The other
  fault theorems refute an empty relation, a closed environment, an unmet
  condition, a same-edge bypass and a reset with low priority.
  `emptyBypass_hidden` proves that each run of this fault obeys `slot`.
  `emptyBypass_fails` refutes `Independent` for it. `slotBoxIndependent` proves
  `Independent` for a Lean model of the two registers of `ExtSlot`.
* **Replay.** `replay.py` checked the compiled statements, vocabulary and axioms
  and the fresh kernel replay for both examples and for a slot with a same-edge
  `q.d` entry. It refused 18 faulty relations. Each reason was the exact
  expected text. A reason that prints a type or a kernel message was compared
  up to that part. Only the kernel replay found the false proof with
  `debug.skipKernelTC`. Lean itself reported no axioms for it.
* **Leaf RTL.** Icarus Verilog matched the Lean tables on 4368 rows. These
  are 240 legal divider inputs, 4096 slot inputs and 32 slot states. 3584 slot
  rows are legal and also give the outputs after one edge. A state row counts the
  inputs that change a raw output pin. The driver sets the slot state directly.
  The divider decoy differed on 180 divider rows only. The `full_drops` decoy
  differed on 480 slot rows, all illegal, and on the 16 full states. The
  `empty_bypass` decoy differed only on the 16 empty states. There 120 of 128
  inputs changed `q`.
* **Spinal.** [The probe](BlackBoxProbe.scala) gave the 26 lines in
  [facts.txt](facts.txt) on the SpinalHDL 1.15.0 release and on this
  source tree. Spinal accepted two different `Ext` modules in one design,
  a missing source path, a wrong inline port width, a loop through a box,
  an inline decoy next to a correct source path and a soft reset domain. It
  connected the reset pin in the same way for synchronous and asynchronous
  domains. The Lean backend refused both box designs. A component with the
  default `setDefinitionName` kept the name of a black box. For each example
  design the `modules` list agreed with the `module` lines of the emitted Verilog.
* **Sites.** On both axes the site list extracted from a Scala version of the
  example matched [sites.json](../../../proposals/blackbox/example/sites.json).
  The checker refused seven extracted faulty callers with the unchanged
  binding: a real component with the name `ExtDiv`, inline decoy, boot reset, soft reset, asynchronous reset, gated
  clock and a clock from a box output. Only the last one had a path to the
  clock pin.
* Smoke, scope and whitespace checks passed.

The scripts remove their own files in `$TMPDIR` and
`SpinalLean/backend/target/ip1`. The sbt jobs made these ignored directories in
the checkout: `SpinalLean/backend/target`, `SpinalLean/backend/project/{project,target}`,
`project/{project,target}`, and `target` in `core`, `idslpayload`, `idslplugin` and
`sim`. I removed them after the jobs stopped.

## Changes after the first review

| Finding | Change | Test that fails without it |
|---|---|---|
| The table skipped slot outputs before an illegal edge, but `Guarantee` uses them. | `tb.v` and `BlackBox.lean` print all 4096 rows and clock only legal rows. `firstViolation` and `slotAfterViolation` state the boundary. | `full_drops/ExtSlot.v` differs on 480 rows. All are illegal. The old table accepted it. |
| An empty `environment` list removed the open obligation and the arcs. | The report always lists `environment`. A box that is not Moore has an arc from each input to each output. | `test_environment_stays_open` |
| Boot and soft reset were invisible. An internal clock was accepted by name. | `resetKind`, `softReset` and a canonical clock or `null`. A path to a clock pin fails. | `test_clock`, `test_latency` and six extracted callers in `check.sh` |
| Inline text was not recorded. | `inline` must be `false`. | `test_implementation`, and an extracted box with the correct file and an inline decoy |
| The relation digest did not cover imports. | Only `Init` and `Std` of one toolchain. No `include_str`. | `test_relation` |
| A theorem name did not fix its statement or axioms. | The report gives rebuilt statements. The README gives the recipient rules. | `replay.py` |

## Changes after the second review

The old `replay.py` accepted the first four cases at commit
`c5b540c741943e6b025cc014868cebce5a3a9fa2`. I repeated that before the change.

| Finding | Change | Test that fails without it |
|---|---|---|
| `debug.skipKernelTC` with a false proof of `Moore sameCycle` | `leanchecker --fresh` checks the compiled module. | `replay.py`: `kernel` |
| An axiom with a spoofed `#print axioms` line | [Inspect.lean](Inspect.lean) reads the axioms from the compiled module. Output is ignored. | `replay.py`: `forged uses forged` |
| The same spoof with `#exit`, so that the added text was not read | The recipient adds no text. The named theorem must be in the module. | `replay.py`: `no constant forged` |
| `macro_rules` that rewrites `Moore` or `Total` to `True` | The inspector builds the expected type as a term and compares it with the compiled type. | `replay.py`: two cases, `does not have the type` |
| The vocabulary of the relation was not compared. | [Vocabulary.lean](../../../proposals/blackbox/Vocabulary.lean) is the recipient's copy. The inspector compares it and all constants below it. | `replay.py`: `Moore differs` |
| A pinned file could use `` `include ``, `$readmem*` or a helper with no pin. | The checker permits a short list of directives and system tasks. Each instance needs a pinned definition. | `test_source_dependencies` |
| A real component could have the name of a box. Two boxes could define one helper in two ways. | Sites list the emitted `modules`. All definitions share one namespace. | `test_module_namespace`, and the extracted caller `component` in `check.sh` |
| `q = valid ? data : ~d` passed the table as an open value. | `Independent` covers the witness. It is `ASSUMED` and in the report. `tb.v` compares the raw pins for all inputs in each state. | `empty_bypass/ExtSlot.v` in `check.sh`, `emptyBypass_fails` in Lean |

The first record gave 182 rows for the divider decoy. That was a count of `diff`
output lines. `check.sh` now compares row by row. The correct count is 180.

## Changes after the third review

The recheck of `5a35c274e` found three false passes. The recipient replay
accepted a recursive `unsafe def` as a proof of `Moore sameCycle`. It accepted
the same for `Total` of an empty relation with all latencies `0`. It accepted an
unsafe contract value with an unsafe proof. `leanchecker --fresh` skips unsafe
and partial declarations and gives no message. I confirmed this with an
ill-typed definition from `addDecl` with `debug.skipKernelTC`. The checker
refused it as `safe` and exited with 0 as `unsafe` and as `partial`.

| Finding | Change | Test that fails without it |
|---|---|---|
| A proof root can be an unsafe definition. | [Inspect.lean](Inspect.lean) requires a theorem for `total` and `late`. | `replay.py`: `recursive unsafe proof of Moore`, `recursive unsafe proof of Total for an empty relation`, `safe definition in place of a theorem` |
| The contract and the proofs can use unsafe or partial declarations. | The inspector follows all constants below the contract value and below each proof. It refuses each unsafe or partial declaration. | `replay.py`: `unsafe empty contract with a recursive unsafe proof` |
| The texts said that `leanchecker` checks every declaration. | Inspect.lean, replay.py and the README say that it skips unsafe and partial declarations. | None. Text only. |
| `disable` can stop a named block of the caller. | The checker refuses `disable`. | `test_caller_resolved_calls` |
| A call of a function or task that the module does not define selects a body of the caller. | The checker refuses it. A name after a label, a delay or an event is never an instance name. | `test_caller_resolved_calls` |
| An escaped name can hold a macro, a string or a comment. | The checker refuses `` ` ``, `"`, `//` and `/*` in an escaped name. | `test_caller_resolved_calls` |

Each replay case now gives an exact reason. I ran the new cases with the
`Inspect.lean` of `5a35c274e`. It accepted the three unsafe cases and the safe
definition. A safe definition is checked by the kernel, so it was not a false
pass. The new rule requires a theorem. The old inspector refused
`axiom with spoofed output` as `axioms: forged uses forged`. The kernel replay
refused four other cases with `uncaught exception: while replaying declaration`.
The new inspector refuses all of them first, with the unsafe or partial name.

The interrupted call rule missed a call after a label, a delay or an event,
when that name was also a pinned module. It also missed `@(a or f(b))`. Six
cases of `test_caller_resolved_calls` fail with that rule.

`check.sh` was not run again on either axis. The leaf RTL, the probe and the
example sites did not change. Its `replay.py` step is the focused replay above.
Its extracted callers use the changed checker. A recheck must run it.

## Limits

* The probe covers Verilog output from small designs. It does not cover
  VHDL, SystemVerilog interfaces or one file per component.
* Simulation of `ExtSlot` covers one edge from each state. It does not
  establish the guarantee for a sequence, for X values or for real timing. The
  independence sweep sets both registers. It does not prove `Independent` for
  the RTL. A box with hidden state needs another test.
* No emitter change, RTL proof, Yosys run or Lean emission of a black box
  was made. IP2 and IP3 own them. The environment theorems apply to a
  hand-written caller, not to generated Lean.
* Compilation runs code from the relation with the rights of the user. The replay
  does not protect against code that changes the toolchain, the scripts or
  the compiled files. `leanchecker` uses the Lean kernel again. It is not an
  independent checker. The inspector and the Python code are trusted.
* The inspector compares field names. It does not compare field types with port
  widths. IP2 must do this.
* The RTL check is a word search. It is not a parser. It refuses most vendor
  files, because they use macros. It does not see tool options or the effect of
  one file on a later file. IP2 must use an RTL front end.
* The call rule reads words. It does not find an unnamed instance of a user
  primitive if a function or task of the same module has the same name. v1
  defers this case to IP2. The rule refuses some harmless files, for example an
  instance in a generate `case` item or a gate with a delay and a name.
* The `modules` list comes from the probe. The checker cannot detect a false list.
* The import rule is a text search. It can refuse a comment that has the
  word `import`.
* The site extractor in the probe handles this fixture only. It is
  evidence that the fields exist in the checked graph. It is not the IP2
  implementation. A changed top-level design needs a new extraction.
* Independent review is pending. The integrator owns the registry.

## Integration

An independent Claude Opus 5.5 adversarial review accepted
`8ea85b886fbc9c9c6c01a9fd983ba3c3ae503119`. The reviewer ran `check.sh` on
both builds. Each run matched 4368 leaf rows, replayed the 3 positive
proofs in the kernel and refused the 18 negative replay cases. The 15
Python tests passed. The checker refused the 7 extracted callers. The
example reported `STRUCTURE_ONLY` and `accepted: false`.

The integrator confirmed that the diff from `58ec02bb5` stays inside the
paths of `show IP1`. Main changed no file of these paths after `58ec02bb5`.
The integrator merged the commit as
`51876feb82755a64628f6dd782395ebbf7545c68` on `1865d8eb7`, with no
conflict. Its Git tree is `8c26732b1de6321708b714ae702a3fe7a34037ec`. The paths of `show IP1` in the
merge are byte-identical to the reviewed commit. The merge changes no
other file.

The text corrections at `c76ad189e` give 18 refused replay cases, not 19,
and state that v1 accepts IEEE 1364-2005 Verilog only. The word search
can misread SystemVerilog keywords. IP2 owns that case.

Before the P5tConfig merge, the integrator ran `check.sh` on a `git
archive` of `c76ad189e` under the boom lock, once with the released
SpinalHDL and once with `RVW_SPINAL_SOURCE` set to the archive. Both runs
matched 4368 leaf rows, checked the 3 positive replays, refused the 18
negative cases and the 7 callers, and printed `Compiler facts and the
extracted site list matched.` P5tConfig changes no input of `check.sh`.

The runs below used a `git archive` of main at
`5b5e5cf234b388ac70887d306e9c3e9671efed32`, in a directory that is not
below a Git checkout. That tree contains the B0, IP1, V10, IR7 and P5tConfig
merges and the text corrections at `c76ad189e`.

| Build | Scala | Tests | Passed | Failed |
|---|---|---|---:|---:|
| SpinalHDL 1.15.0 | 2.13.14 | all suites | 208 | 0 |
| This fork, no Git | 2.13.14 | all suites | 208 | 0 |
| SpinalHDL 1.15.0 | 2.12.18 | all suites | 208 | 0 |
| This fork, no Git | 2.12.18 | all suites | 208 | 0 |

Each run completed 28 suites and skipped no test. The 208 tests are the
207 tests of the N5m integration plus the IR7 PrioritySpec test. Each run
printed the IR7 mutant lines `part with a=1 b=1 c=0: Lean and RTL 0x95,
mutant 0xa9` and `part with a=1 b=1 c=1: Lean and RTL 0x9c, mutant 0xa8`.
Each run reported 768 and 2048 differing vectors for the two N5m capture
mutants. The B0 unit tests ran on the same archive with `B0_BORB` set to a
bare fetch of the pin: 36 of 36 passed on Python 3.15.2 and on Python
3.11.18.

Smoke, the planner check and `git diff --check` passed on the merged tree.
Logs and XML reports are in the workspace directory
`.spinallean-paused-20261216/evidence/b0-ip1-v10-ir7-p5tconfig-merged/`. They are not in this fork.

The integrator did not repeat the faults. The [limits](#limits) still
apply, except that the independent review is now done. IP1 is a
specification with a probe. It gives no emitter support, no RTL proof and
no Lean emission of a black box. IP2 and IP3 own them.

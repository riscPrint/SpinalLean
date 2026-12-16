# F0 review record

Base `dc13009b5a0925a9285404ebb9a485e1f006f4e5` on
`t3/spinallean-f0-formal-spec`. The [v1 proposal](../../../proposals/formal/README.md)
defines formal observations for one rising clock. The [reference probes](../../../proposals/formal/check.py)
and this record complete the change. No emitter, hardware or registry
changes. The integrator added eight probes after independent review.

## Replay from the fork root

Put Python 3.11+, Yosys with yosys-smtbmc and Z3 on PATH. The run used
Python 3.15.2, Yosys 0.64+174 `18b832247-dirty` and Z3 4.15.5 on macOS
arm64. No seed or network access is needed for the tests. The source
review used the linked files at Yosys
`18b832247bfd6511d9274aeed645b455a3d90d1f`. The local build reports
a dirty tree. Its identity with that source is unverified.

```sh
base=dc13009b5a0925a9285404ebb9a485e1f006f4e5
python3 --version
yosys -V
z3 --version
python3 -B scripts/spinallean_tasks.py show F0
python3 -B SpinalLean/proposals/formal/check.py
python3 -B scripts/spinallean-smoke.py
python3 -B scripts/spinallean_tasks.py scope F0 --base "$base"
git diff --check "$base"
```

Each probe uses a fresh temporary directory. The runner checks the
return code and diagnostic or solver status. It removes the directory
after each case. These are its commands for the five-edge example.
The other cases change the bound or stop at the frontend rejection.

```sh
yosys -q -p 'read_verilog -formal probe.v; prep -top probe; async2sync; write_smt2 -stbv -wires probe.smt2'
yosys-smtbmc -s z3 --presat -t 6 probe.smt2
yosys-smtbmc -s z3 -c -t 6 probe.smt2
```

## Observations

All 21 cases matched. Step numbers below refer to SMT states.

| Probe | Observed result |
|---|---|
| History, hit, wrong history | Checks passed through step 5. Cover hit at 5. Changing the sample from the disabled edge made the assertion fail at 5. |
| Cold history, no clock | An uninitialized past bit broke the zero claim at step 1. Yosys rejected the continuous call with `only allowed in clocked blocks`. |
| Stable, Changed, Rose and Fell | For each operator, an inline `$anyconst(1)` produced two cells and failed the constant-input check at step 2. A separate wire produced one cell and passed through step 2. The runner checks the cell count with `select -assert-count`. |
| Arbitrary q, simulation fault | At step 1 the first check failed with arbitrary initial q. The same check passed with a simulation-only zero assignment visible to `-formal`. The proposal rejects this input. |
| Require 1 then 0 | ANY_SEQ passed. ANY_CONST gave PREUNSAT at 2. ALL_SEQ and ALL_CONST gave PREUNSAT at 1. |
| Require stability | ALL_CONST passed. ALL_SEQ gave PREUNSAT at 2. |

Smoke passed 9 planner, 5 RVFI and 11 ADD tests. The RVFI example returned
`STRUCTURE_ONLY` with `accepted=false`. Scope and whitespace checks passed.

PREUNSAT reports infeasible assumptions. The ALL_CONST and ALL_SEQ stability probes test only
feasibility. A preliminary quantified probe with extra unused input ports
gave solver `unknown`. The final choice probes use only a clock port.
The runner treats unknown as failure.

These are bounded checks of hand-written Verilog fragments. Source inspection
connects the decision tables to the checked IR and printer. No generation,
Scala build, simulation, Lean proof or RTL correspondence check was run.
The tests do not establish reachability of every IR class, actual inlining,
typed vector or enum behavior, or unbounded safety. F1 through F4 still
need to check the actual lowering and refusals.

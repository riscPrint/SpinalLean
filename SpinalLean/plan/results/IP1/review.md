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

## Replay from the fork root

macOS arm64, Python 3.15.2 and 3.11, Lean 4.36.0, Icarus Verilog from the
OSS CAD Suite, JDK 21, sbt 1.10.7, Scala 2.13.14. There is no random seed.

```sh
base=58ec02bb51d179013d23739eca5194054fc85632
python3 -B scripts/spinallean_tasks.py show IP1
python3 -B -m unittest discover -s SpinalLean/proposals/blackbox -v
python3 -B -m SpinalLean.proposals.blackbox.check --top Top \
  --binding-sha256 a90b0e275e816996f85d87aa1a39c6346e168549de82c1da2711e9a14a55a250 \
  --binding SpinalLean/proposals/blackbox/example/binding.json \
  --sites SpinalLean/proposals/blackbox/example/sites.json \
  --root SpinalLean/proposals/blackbox
lean +"$(cat SpinalLean/plan/lean/lean-toolchain)" SpinalLean/proposals/blackbox/BlackBox.lean \
  | diff -u SpinalLean/plan/results/IP1/axioms.txt -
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
  --binding-sha256 a90b0e275e816996f85d87aa1a39c6346e168549de82c1da2711e9a14a55a250 \
  --binding SpinalLean/proposals/blackbox/example/binding.json \
  --sites "$temp/sites.json" --root SpinalLean/proposals/blackbox
rm -r "$temp"
```

## Observations

* **Checker.** All 10 test methods passed on both Python versions. The
  example returned `STRUCTURE_ONLY` and `accepted: false`. Both boxes
  showed the guarantee as `assumed`. The manual name fault gave the
  expected exit code and diagnostic. An environment condition that reads
  `q` gave `q is an output. State it in the guarantee.`
* **Lean.** The file passed. [The axiom output](axioms.txt) contains only
  `propext` and `Quot.sound`. `nameOnly` proves `y * b ≤ a` for the correct
  relation and refutes it for the decoy with `a = 1`, `b = 2`. The other
  fault theorems refute an empty relation, a closed environment, an unmet
  condition, a same-edge bypass and a reset with low priority.
  `assumedGuarantee` gives the exact type error in the file.
* **Leaf RTL.** Icarus Verilog matched the Lean tables on 3824 rows. These
  are 240 legal divider inputs and 3584 legal single edges of the slot.
  The driver sets the slot state directly. The decoy differed on 182
  divider rows and on no other row.
* **Spinal.** [The probe](BlackBoxProbe.scala) gave the 19 lines in
  [facts.txt](facts.txt) on the SpinalHDL 1.15.0 release and on this
  source tree. Spinal accepted two different `Ext` modules in one design,
  a missing source path, a wrong inline port width and a loop through a
  box. It connected the reset pin in the same way for synchronous and
  asynchronous domains. The Lean backend refused both box designs.
* **Sites.** The site list extracted from a Scala version of the example
  matched [sites.json](../../../proposals/blackbox/example/sites.json).
  This includes source digests, polarity and both wiring paths.
* Smoke, scope and whitespace checks passed.

The scripts remove their temporary files. I removed the sbt `target`
directories after the jobs stopped.

## Limits

* The probe covers Verilog output from small designs. It does not cover
  VHDL, SystemVerilog interfaces or one file per component.
* Simulation of `ExtSlot` covers one edge from each state. It does not
  establish the guarantee for a sequence, for X values or for real timing.
* No emitter change, RTL proof, Yosys run or Lean emission of a black box
  was made. IP2 and IP3 own them. The environment theorems apply to a
  hand-written caller, not to generated Lean.
* The site extractor in the probe handles this fixture only. It is
  evidence that the fields exist in the checked graph. It is not the IP2
  implementation.
* Independent review is pending. The integrator owns the registry.

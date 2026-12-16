# N1 review record

Base `fc1bec5da816c0bcd32b2bdce3626e26700819c9`, branch
`t3/spec-native-generatelean-api`. Keep this isolated checkout until integration.
The parent owns the claim. Independent reproduction and approval are pending.

[The proposal](../../../proposals/native/README.md) fixes one checked
elaboration per native call. A second evaluation or core dependency on an
ISA fails review. The only other inputs added are the
[fake Scala probe](../../../proposals/native/Probe.scala) and
[runner](../../../proposals/native/check.sh). No seeds or hardware inputs.

## Reproduce from the fork root

Use JDK 21 on PATH. Coursier needs the Scala compiler artifacts cached or
network access. The run used Temurin 21.0.13+9, Coursier 2.1.27 and
Python 3.15.2.

```sh
python3 -B scripts/spinallean_tasks.py show N1
scripts/with-lock.sh boom bash SpinalLean/proposals/native/check.sh
python3 -B scripts/spinallean_tasks.py scope N1 --base fc1bec5da816c0bcd32b2bdce3626e26700819c9
python3 -B scripts/spinallean-smoke.py
git diff --check fc1bec5da816c0bcd32b2bdce3626e26700819c9
```

## Observed results

* Scala 2.12.18 and 2.13.12 from the root build list and 2.13.14 from the
  backend all passed the release, N5 and N6 simulations. Each checked both
  overloads, typed reports, explicit v1 and a throwing paired generator.
  All nine runs detected the extra evaluation with `generator calls=2`.
* Each compiler rejected the N6 negative file with exactly two diagnostics.
  The imported extension lost to the member. The stale client got
  `value rtl is not a member of spinal.core.internals.lean.LeanOnlyReport[Probe.Top]`.
  The injected core reference to `spinal.lib.misc.lean.riscv.RiscV.RV64G`
  got `object lib is not a member of package spinal`.
* Scope passed. Smoke passed 8 planner tests and 5 RVFI tests. The example
  returned `STRUCTURE_ONLY` with `accepted=false`. No proof was replayed.
  The first smoke run parsed Scala type parameters as a link. Spacing
  the signatures fixed the Markdown check. The runner removed
  `SpinalLean/proposals/native/probe.cm6is02g` (generated sources, classes
  and compiler diagnostics) on exit.

## Review boundaries

The source review covered the two root builds, their shared compiler list,
the backend release and source settings, the phase order, retry path,
naming, serializer and all 18 extension calls. See the linked source in
the proposal. The probe uses real Scala compilers with fake Spinal classes.
It checks overload resolution, type aliases and a call counter. It does
not exercise the IDSL plugin, native code, build packaging, generation,
cleanup or proofs. No sbt or Mill build is claimed for this spec.

At implementation, require the same client against the core jar alone
on both root builds. Check for duplicate classes on both backend axes.
Repeat IR2, ArtifactSpec and StrictnessSpec. Compare identical children
and a width mutant in both modes. Test stale outputs, a throwing generator,
a failing sink and a swapped RTL file. Confirm v1 Rocket bytes and unchanged
plain Verilog, SystemVerilog and VHDL output before integration.

## Integrator checks

Opus independently reviewed revision `5ee287825` against both builds,
the printer and the existing clients. The review found no blocking issue.
The proposal now states the compatibility requirements for the RVFI
validator, unmanaged sources and a source checkout before N4.

The integrator reran all nine probes and all three compiler rejection
pairs. On the unmodified parent revision sbt compiled core and lib, and
Mill 1.1.0 compiled core, on Scala 2.12.18 and 2.13.12.

For a separate type check, the integrator put the four proposed methods
inside the real SpinalConfig in a disposable source copy. Each body was
`???`. The proposed types used an empty LeanDesign class. The public
example compiled in a separate package with the real compiler plugin
on both Scala versions under both build systems. This establishes that
the proposed declarations and client type check. None of these checks
runs a native emitter.

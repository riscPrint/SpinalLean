#!/usr/bin/env python3
"""Replay the N5 faults in a disposable export of REV (default HEAD).

Run from the fork root with JDK 21 and sbt on PATH:

    scripts/with-lock.sh boom python3 -B SpinalLean/plan/results/N5/faults.py [REV]

The unchanged export must pass N5Spec. Each fault changes one or two places
in core and must fail N5Spec with the expected text. The source axis and
Scala 2.13.14 are used. The export is removed on exit.
"""
import os
import shutil
import subprocess
import sys
import tempfile

STANDALONE = "core/src/main/scala/spinal/core/internals/lean/NativeStandalone.scala"
PHASE = "core/src/main/scala/spinal/core/internals/Phase.scala"
LEGACY = "core/src/main/scala/spinal/core/internals/lean/SpinalLean.scala"

# (name, file, [(old, new)], text that the failed run must print)
FAULTS = [
    ("retry after a failure (second elaboration)", PHASE, [(
        "    val report = SpinalVerilogBoot.runChecked(native.config)(gen)(native.configure)\n",
        "    val report = try SpinalVerilogBoot.runChecked(native.config)(gen)(native.configure) catch {\n"
        "      case _: Throwable => val again = lean.NativeStandalone(config, options)\n"
        "        return again.finish(SpinalVerilogBoot.runChecked(again.config)(gen)(again.configure))\n"
        "    }\n")],
     "the generator ran again after a failure"),
    ("invalidate a prior result only at translation", STANDALONE, [(
        "    phases.insert(naming + 1, Invalidate)\n", "")],
     "a failed check left or published files"),
    ("run the Verilog printer before translation", STANDALONE, [
        ("    checkEdits(required, phases.toList)\n",
         "    checkEdits(required, phases.toList)\n    phases.insert(phases.size - 1, new PhaseVerilog(pc, report))\n"),
        ('    if (report.rtlSourcesPaths.nonEmpty) throw new IllegalStateException("SpinalLean: standalone output has RTL sources")\n',
         "")],
     "standalone output wrote other files"),
    ("require a Verilog file in the output set", STANDALONE, [(
        "NativeOutputs.Names(top, None)", 'NativeOutputs.Names(top, Some(top + ".v"))')],
     "expected regular file"),
    ("keep the replaced global data in the report", STANDALONE, [
        ("    report.globalData = context.globalData\n", ""),
        ('    if (!(top.globalData eq report.globalData)) throw new IllegalStateException("SpinalLean: global data changed after elaboration")\n', "")],
     "report kept the compiler state replaced by provenance"),
    ("share the caller's memory policy list", STANDALONE, [(
        "      memBlackBoxers = ArrayBuffer[Phase]() ++ user.memBlackBoxers,\n",
        "      memBlackBoxers = user.memBlackBoxers,\n")],
     "generation changed the caller's configuration"),
    ("accept any inserter edit", STANDALONE, [("    checkEdits(required, phases.toList)\n", "")],
     "Expected exception java.lang.IllegalArgumentException to be thrown"),
    ("follow a link at the target directory", STANDALONE, [(
        "    last.fold(parent)(parent.resolve)\n",
        "    last.fold(parent)(n => { val p = parent.resolve(n); if (Files.exists(p)) p.toRealPath() else p })\n")],
     'did not contain "symbolic link"'),
    ("accept a null phase from an inserter", STANDALONE, [(
        '    if (actual.contains(null)) refuse("added a null phase")\n', "")],
     "a null phase was not refused before elaboration"),
    ("publish at translation, before the last global check", STANDALONE, [
        ("    outputs.publish(stage => LeanPrinter.write(snapshot.design)(bytes => Files.write(stage.resolve(outputs.names.lean), bytes))) {\n"
         "      hashes => NativeManifest.generated(run, outputs.names, snapshot, hashes)\n"
         "    }\n", ""),
        ('        if (snapshot.top.definition != outputs.names.top) throw new IllegalStateException("SpinalLean: top renamed during translation")\n',
         '        if (snapshot.top.definition != outputs.names.top) throw new IllegalStateException("SpinalLean: top renamed during translation")\n'
         "        outputs.publish(stage => LeanPrinter.write(snapshot.design)(bytes => Files.write(stage.resolve(outputs.names.lean), bytes))) {\n"
         "          hashes => NativeManifest.generated(NativeManifest.Run(runId, options, pc.config), outputs.names, snapshot, hashes)\n"
         "        }\n")],
     "published before the last global check of runChecked"),
    ("share the caller's flags", STANDALONE, [("      flags = user.flags.clone(),\n", "")],
     "a user phase changed the caller's flags"),
    ("share the caller's scope properties", STANDALONE, [(
        "      scopeProperties = user.scopeProperties.clone())\n", "      scopeProperties = user.scopeProperties)\n")],
     "a user phase changed the caller's scope properties"),
    # Audit A1: inserted phases and graph edits after the checks.
    ("accept an inserted phase inside the checks", STANDALONE, [(
        "    if (actual.indexWhere(_ eq Checked) - from != last - first)\n"
        '      refuse("added a phase between PhaseCheckIoBundle and the end of the checks")\n', "")],
     "inside the checks: Expected exception java.lang.IllegalArgumentException"),
    ("accept a declared netlist phase after the checks", STANDALONE, [(
        "    if (actual.drop(from).exists(p => !required.exists(_ eq p) && p.hasNetlistImpact))\n"
        '      refuse("added a netlist phase after PhaseCheckIoBundle")\n', "")],
     "netlist phase after the checks: Expected exception java.lang.IllegalArgumentException"),
    # Audit A1 revision: the two translations with identity labels must agree.
    ("translate a graph changed after the checks (no comparison)", STANDALONE, [(
        "      val same = checked != null && checked == shape(translation, top, labels)\n",
        "      val same = true\n")],
     "source: Expected exception java.lang.IllegalStateException"),
    ("compare the translations without their Lean text", STANDALONE, [(
        "      List(m.namespace, m.text, m.inputs,", "      List(m.namespace, m.inputs,")],
     "bit index: Expected exception java.lang.IllegalStateException"),
    ("compare only the top component", STANDALONE, [
        ("      Right(List(s.design.modules.map(module), s.design.coverage, s.components.map { e =>\n",
         "      Right(List(s.design.modules.takeRight(1).map(module), s.design.coverage, s.components.takeRight(1).map { e =>\n")],
     "child bit index: Expected exception java.lang.IllegalStateException"),
    ("compare refusals without their problems", STANDALONE, [(
        "      case e: UnsupportedDesignException => Left(e.problems.toList)\n",
        "      case e: UnsupportedDesignException => Left(Nil)\n")],
     "refused design: Expected exception java.lang.IllegalStateException"),
    ("label objects by their names", STANDALONE, [(
        "      val s = translation.snapshot(top, labels)\n", "      val s = translation.snapshot(top)\n")],
     "java.lang.IllegalStateException: SpinalLean: a phase changed the graph after PhaseCheckCrossClock"),
    # Audit A2: noAssert drops assertions before translation.
    ("accept noAssert on the native path", STANDALONE, [(
        '    if (config.noAssert) invalid("noAssert", "must be false")\n', "")],
     "noAssert was accepted on the native path"),
    ("accept noAssert on the legacy paired path", LEGACY, [(
        '    require(!config.noAssert, "SpinalLean: noAssert must be false. It drops assertions before translation.")\n', "")],
     "noAssert was accepted on the legacy paired path"),
    ("check noAssert only when attaching", LEGACY, [(
        "      SpinalLean.checkConfig(pc.config)\n", "")],
     "noAssert was accepted in a copy of an attached configuration"),
]


def main() -> int:
    rev = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
    work = tempfile.mkdtemp(prefix="n5-faults-")
    try:
        archive = subprocess.run(["git", "archive", rev], check=True, stdout=subprocess.PIPE).stdout
        subprocess.run(["tar", "-x", "-C", work], input=archive, check=True)
        backend = os.path.join(work, "SpinalLean", "backend")
        env = dict(os.environ, RVW_SPINAL_SOURCE=work)

        def run(label: str):
            log = os.path.join(work, label.replace(" ", "-") + ".log")
            with open(log, "w") as out:
                code = subprocess.run(["sbt", "-batch", "++2.13.14!", "testOnly spinallean.N5Spec"],
                                      cwd=backend, env=env, stdout=out, stderr=subprocess.STDOUT).returncode
            with open(log) as f:
                return code, f.read()

        def summary(text: str) -> str:
            return "\n".join("    " + l.strip() for l in text.splitlines()
                             if "*** FAILED ***" in l or "Tests: succeeded" in l)

        code, text = run("baseline")
        print(f"baseline: exit {code}\n{summary(text)}")
        if code != 0:
            return 1
        failures = 0
        for name, path, edits, expected in FAULTS:
            full = os.path.join(work, path)
            with open(full) as f:
                original = f.read()
            mutated = original
            for old, new in edits:
                if mutated.count(old) != 1:
                    raise SystemExit(f"{name}: edit does not apply once: {old!r}")
                mutated = mutated.replace(old, new)
            with open(full, "w") as f:
                f.write(mutated)
            try:
                code, text = run(name)
            finally:
                with open(full, "w") as f:
                    f.write(original)
            line = next((l.strip() for l in text.splitlines() if expected in l), None)
            detected = code != 0 and line is not None
            failures += not detected
            print(f"{name}: {'detected' if detected else 'NOT DETECTED'} (exit {code})\n{summary(text)}\n    reason: {line}")
        return 1 if failures else 0
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())

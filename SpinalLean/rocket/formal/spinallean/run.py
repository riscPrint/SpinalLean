#!/usr/bin/env python3
"""Real Rocket ALU fixture for SpinalLean. See README.md.

  run.py                                    regenerate evidence/: emit and replay the ALU and the ADDW mutant
  run.py emit DIR [--phase CLASS]... [--phase-classpath CP]
                                            emit RocketALU.v and elaboration.json, with external phases
  run.py replay RTL                         replay ADD and ADDW vectors on any emitted RocketALU.v
"""
import argparse
import difflib
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
BUILD = ROOT / "generated/spinallean/run"  # disposable; ignored by git
EVIDENCE = HERE / "evidence"
PINNED = "24c1ddd6887cbe7310a72ec9b8a6468bd069519b"  # source.revision in SpinalLean/contracts/rocket-v1.json
HARDWARE = ["src/main", "src/test", ":(top,glob)*.sbt", "project", "lib",
            ":(exclude)project/target", ":(exclude)project/project/target",
            ":(exclude)src/test/scala/boom/spinallean"]
REQUEST = "spinallean.rocket.results.v1"
REFERENCE = "3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b"
ALU = Path("src/main/scala/rocketchip/rocket/ALU.scala")


def run(*command, **options):
    return subprocess.run([str(c) for c in command], cwd=ROOT, check=True, text=True, **options)


def output(*command):
    return run(*command, stdout=subprocess.PIPE).stdout.strip()


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def sbt_settings():
    """Use sbt settings with production classes first. Only the mutant prepends a different ALU."""
    lines = output("sbt", "-batch", "--error", "Test/compile",
                   "print Compile/scalacOptions", "print scalaVersion", "print sbtVersion",
                   "print Compile/classDirectory", "export Test/fullClasspath").splitlines()
    options = [line[2:] for line in lines if line.startswith("* -")]
    assert any("spinalhdl-idsl-plugin" in option for option in options), lines
    scala, sbt, main, cp = lines[-4:]
    entries = cp.split(os.pathsep)
    entries.remove(main)
    jars = [Path(e) for e in entries if Path(e).name.startswith("spinalhdl-")]
    jars.extend(Path(o.removeprefix("-Xplugin:")) for o in options if o.startswith("-Xplugin:"))
    tools = {"scala": scala, "sbt": sbt, "spinalJars": {j.name: sha256(j) for j in sorted(jars)}}
    classes = Path(main) / "rocketchip/rocket"
    tools["productionClasses"] = {name: sha256(classes / name)
                                  for name in ("ALU.class", "ALU$.class", "AbstractALU.class")}
    return os.pathsep.join([main, *entries]), options, tools


def phase_inputs(extra):
    records = []
    for entry in map(Path, extra):
        if entry.is_dir():
            files = {str(f.relative_to(entry)): sha256(f) for f in sorted(entry.rglob("*")) if f.is_file()}
            records.append({"directory": entry.name, "files": files})
        else:
            records.append({"file": entry.name, "sha256": sha256(entry)})
    return records


def provenance(tools):
    return {"requestId": REQUEST, "hardwareRevision": PINNED,
            "hardwareTree": output("git", "rev-parse", f"{PINNED}:src/main"),
            "aluSource": {"path": str(ALU), "sha256": sha256(ROOT / ALU)},
            "tools": tools}


def backend_inputs(backend):
    cp = subprocess.check_output(["sbt", "-batch", "--error", "compile", "export Compile/fullClasspath"],
                                 cwd=backend, text=True).strip().splitlines()[-1]
    adapter = BUILD / "adapter"
    shutil.rmtree(adapter, ignore_errors=True)
    adapter.mkdir(parents=True)
    run("java", "-cp", cp, "scala.tools.nsc.Main", "-classpath", cp, "-d", adapter, HERE / "AttachLean.scala")
    return [str(adapter), *cp.split(os.pathsep)]


def emit(classpath, out, phases=(), backend=False):
    shutil.rmtree(out, ignore_errors=True)
    origin = classpath.split(os.pathsep)[0]
    config = ["-Drocket.configurator=boom.spinallean.AttachLean"] if backend else []
    run("java", "-Xss64m", "-Xmx4g", *config, f"-Drocket.origin={origin}", "-cp", classpath,
        "boom.spinallean.EmitRocketAlu", out, *phases)
    return out / "RocketALU.v"


def compile_mutant(classpath, options, out):
    """Compile a patched copy of ALU.scala alone. Its classes shadow the production ones on the class path."""
    shutil.rmtree(out, ignore_errors=True)
    source, classes = out / "source", out / "classes"
    (source / ALU).parent.mkdir(parents=True)
    classes.mkdir()
    shutil.copy(ROOT / ALU, source / ALU)
    run("patch", "-s", "-p1", "-d", source, "-i", HERE / "addw-zero-extend.patch")
    library = next(p for p in classpath.split(":") if "/scala-library-" in p)
    compiler = [library.replace("scala-library", name) for name in ("scala-compiler", "scala-reflect", "scala-library")]
    run("java", "-Xss64m", "-cp", ":".join(compiler), "scala.tools.nsc.Main", *options,
        "-classpath", classpath, "-d", classes, source / ALU)
    return source / ALU, f"{classes}:{classpath}"


def replay(rtl, work):
    """Build the given RTL file with Verilator and run the vectors. Returns the parsed summary."""
    shutil.rmtree(work, ignore_errors=True)
    before = sha256(rtl)
    run("verilator", "--cc", "--exe", "--build", "--top-module", "RocketALU", "--Mdir", work,
        Path(rtl).resolve(), HERE / "replay.cpp", stdout=subprocess.DEVNULL)
    result = subprocess.run([str(work / "VRocketALU")], stdout=subprocess.PIPE, text=True)
    if result.returncode not in (0, 1):
        sys.exit(f"replay crashed with status {result.returncode}")
    assert sha256(rtl) == before
    summary = {"rtlSha256": before, **json.loads(result.stdout)}
    assert (result.returncode == 1) == any(op["mismatches"] for op in summary["operations"])
    return summary


def write_json(path, value):
    path.write_text(json.dumps(value, indent=2) + "\n")


def check(condition, message):
    if not condition:
        sys.exit(f"FAIL, not true: {message}")
    print(f"ok: {message}")


def check_pinned():
    changed = output("git", "diff", "--name-only", PINNED, "--", *HARDWARE)
    untracked = output("git", "ls-files", "--others", "--", *HARDWARE)
    check(not changed and not untracked, f"hardware sources equal {PINNED}")


def check_backend_binding(data, elaboration):
    reference = json.loads((EVIDENCE / "correct/elaboration.json").read_bytes())
    for key in ("class", "parameters", "module", "ports"):
        check(elaboration[key] == reference[key], f"pinned ALU {key}")
    check(data["top"] == data["rtl"]["module"] == reference["module"], "backend top")
    expected = sorted((p["rtl"], p["rtl"], p["direction"], p["width"]) for p in reference["ports"])
    actual = sorted((p["rtl"], p["lean"], p["direction"], p["width"]) for p in data["ports"])
    check(actual == expected, "backend RTL and Lean port mapping")


def regenerate():
    check_pinned()
    classpath, options, tools = sbt_settings()
    correct_rtl = emit(classpath, BUILD / "correct")
    check(sha256(correct_rtl) == REFERENCE, "production RTL matches the frozen fixture")
    mutant_source, mutant_classpath = compile_mutant(classpath, options, BUILD / "mutant-build")
    mutant_rtl = emit(mutant_classpath, BUILD / "mutant")
    correct = replay(correct_rtl, BUILD / "correct-verilator")
    mutant = replay(mutant_rtl, BUILD / "mutant-verilator")

    add, addw = correct["operations"]
    check(add["mismatches"] == addw["mismatches"] == 0,
          f"production ALU matches all {add['vectors']} ADD and {addw['vectors']} ADDW vectors")
    add, addw = mutant["operations"]
    check(add["mismatches"] == 0, "mutant ADD matches every vector")
    check(0 < addw["mismatches"] == addw["zeroExtendedMismatches"] == addw["lowSumBit31Set"] < addw["vectors"],
          f"mutant ADDW fails exactly the {addw['mismatches']} vectors with sum bit 31 set, by zero extension")
    check(addw["examples"][0] == {"in1": "0x000000007fffffff", "in2": "0x0000000000000001",
                                  "expected": "0xffffffff80000000", "actual": "0x0000000080000000"},
          "0x7fffffff + 1 exposes the mutant")

    shutil.rmtree(EVIDENCE, ignore_errors=True)
    for name, rtl, summary in (("correct", correct_rtl, correct), ("mutant", mutant_rtl, mutant)):
        target = EVIDENCE / name
        target.mkdir(parents=True)
        shutil.copy(rtl, target)
        shutil.copy(rtl.parent / "elaboration.json", target)
        write_json(target / "replay.json", summary)
    (EVIDENCE / "rtl.diff").write_text("".join(difflib.unified_diff(
        correct_rtl.read_text().splitlines(True), mutant_rtl.read_text().splitlines(True),
        "correct/RocketALU.v", "mutant/RocketALU.v")))
    java = subprocess.run(["java", "-version"], stderr=subprocess.PIPE, text=True, check=True).stderr.splitlines()
    info = provenance({**tools, "verilator": output("verilator", "--version"), "java": java[1]})
    info["aluSource"]["mutantSha256"] = sha256(mutant_source)
    write_json(EVIDENCE / "provenance.json", info)
    print(f"evidence written to {EVIDENCE.relative_to(ROOT)}")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command")
    emit_args = commands.add_parser("emit")
    emit_args.add_argument("dir", type=Path)
    emit_args.add_argument("--phase", action="append", default=[])
    emit_args.add_argument("--phase-classpath", default="")
    emit_args.add_argument("--backend", type=Path, help="SpinalLean/backend sbt project")
    commands.add_parser("replay").add_argument("rtl", type=Path)
    args = parser.parse_args()

    if args.command == "emit":
        out = args.dir.resolve()
        extra = [str(Path(p).resolve()) for p in args.phase_classpath.split(os.pathsep) if p]
        if out.exists() and any(out.iterdir()):
            sys.exit(f"{out} is not empty")
        check_pinned()
        classpath, _, tools = sbt_settings()
        if args.backend:
            extra.extend(backend_inputs(args.backend.resolve()))
        inputs = phase_inputs(extra)
        rtl = emit(os.pathsep.join([classpath, *extra]), out, args.phase, bool(args.backend))
        check(sha256(rtl) == REFERENCE, "emitted RTL matches the frozen fixture")
        check(inputs == phase_inputs(extra), "external phase inputs unchanged")
        check_pinned()
        generated = {}
        if args.backend:
            manifest = out / "RocketALU.spinallean.json"
            data = json.loads(manifest.read_bytes())
            check_backend_binding(data, json.loads((out / "elaboration.json").read_bytes()))
            check(data["status"] == "GENERATED" and data["rtl"]["sha256"] == REFERENCE
                  and data["lean"]["sha256"] == sha256(out / "RocketALU.lean"), "shared elaboration hashes")
            generated = {"backendManifestSha256": sha256(manifest), "leanSha256": data["lean"]["sha256"]}
        write_json(out / "provenance.json", {**generated,
            **provenance(tools), "phaseClasspath": inputs, "rtlSha256": REFERENCE,
            "elaborationSha256": sha256(out / "elaboration.json"),
        })
    elif args.command == "replay":
        summary = replay(args.rtl.resolve(), BUILD / "replay-verilator")
        print(json.dumps(summary, indent=2))
        sys.exit(any(op["mismatches"] for op in summary["operations"]))
    else:
        regenerate()


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        sys.exit(f"FAIL: {error.cmd[0]} exited with status {error.returncode}")

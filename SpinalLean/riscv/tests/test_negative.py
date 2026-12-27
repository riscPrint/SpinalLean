"""Fault injection for the shared Sail runner. No Lean installation is needed."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

CHECK = Path(__file__).resolve().parents[1] / "scripts/check_negative.py"
FILE = "tests/negative/Fault.lean"
AUDIT = "REJECTED bad: unapproved dependencies [assumed]"
GOAL = "candidate a b = Riscv.sailAdd? a b"
TYPE = "Type mismatch\n  rfl\nhas type\n  ?m.8 = ?m.8\nbut is expected to have type\n  " + GOAL


def message(data=AUDIT, file=FILE, line=2, severity="error"):
    return json.dumps(dict(fileName=file, pos=dict(line=line), severity=severity, data=data)) + "\n"


class Negative(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        (self.root / FILE).parent.mkdir(parents=True)
        lake = self.root / "lake"
        lake.write_text("""#!/bin/sh
[ "$*" = "env lean --json tests/negative/Fault.lean" ] || exit 9
printf '%s' "$OUT"
printf '%s' "$ERR" >&2
if [ "$STATUS" = kill ]; then kill -KILL $$; fi
exit "$STATUS"
""")
        lake.chmod(0o755)

    def check(self, ok, out=message(), status=1, err="", header="-- expect: " + AUDIT, command="#audit bad"):
        if header is not None:
            (self.root / FILE).write_text(header + "\n" + command + "\n")
        result = subprocess.run([sys.executable, "-I", "-c",
                                 "import runpy, sys, pathlib; runpy.run_path(sys.argv[1])['check'](pathlib.Path(sys.argv[2]))",
                                 str(CHECK), FILE], cwd=self.root, text=True, capture_output=True,
                                env=dict(os.environ, PATH=str(self.root), OUT=out, ERR=err, STATUS=str(status)))
        self.assertEqual(result.returncode, 0 if ok else 1, result.stderr)
        self.assertEqual(result.stdout, f"PASS rejected {FILE}\n" if ok else "")
        if not ok:
            self.assertIn("FAIL", result.stderr)

    def test_inventory(self):
        directory = self.root / "tests/negative"
        for option, package in [([], CHECK.parents[1]), (["--sub"], CHECK.parents[1] / "sub")]:
            names = sorted(p.name for p in (package / "tests/negative").glob("*.lean"))
            self.assertEqual(len(names), 10)
            for files in ([], names[:1], names[:-1], names + ["Extra.lean"], names[:-1] + ["Renamed.lean"]):
                with self.subTest(package=package, files=files):
                    for path in directory.iterdir():
                        path.unlink()
                    for name in files:
                        (directory / name).touch()
                    result = subprocess.run([sys.executable, "-I", CHECK, *option], cwd=self.root,
                                            text=True, capture_output=True)
                    self.assertEqual(result.returncode, 1)
                    self.assertIn("negative test inventory", result.stderr)

    def test_expected_audit_with_warning(self):
        self.check(True, out=message("uses sorry", line=1, severity="warning") + message())

    def test_type_mismatch(self):
        kwargs = dict(header="-- expect: " + GOAL, command="example : " + GOAL + " := rfl")
        self.check(True, message(TYPE), **kwargs)
        for data in (TYPE + " + 1", TYPE.replace("rfl", "other"), "timeout checking " + GOAL):
            with self.subTest(data=data):
                self.check(False, message(data), **kwargs)

    def test_sub_goals(self):
        goal = "swappedSub a b = sailSub a b"
        command = "example : ∀ a b : BitVec 64, " + goal + " := fun a b => (sailSub_eq a b).symm"
        data = TYPE.replace("rfl", "Eq.symm (sailSub_eq a b)").replace(GOAL, goal)
        for diagnostic in (data, data.replace("sailSub_eq", "sailSubw_eq"), data + " + 1"):
            self.check(diagnostic == data, message(diagnostic), header="-- expect: " + goal, command=command)
        goal = "swappedSub 0 1 = 0 - 1"
        command = "example : swappedSub 0 1 = sailSub 0 1 := by rw [sailSub_eq]; decide"
        data = f"Tactic `decide` proved that the proposition\n  {goal}\nis false"
        for diagnostic in (data, data.replace("swappedSub", "other"), data + " PANIC"):
            self.check(diagnostic == data, message(diagnostic), header="-- expect: " + goal, command=command)

    def test_wrong_status(self):
        for status in (0, 2, 124, 137, "kill"):
            with self.subTest(status=status):
                self.check(False, status=status)

    def test_missing_or_empty_expectation(self):
        for header in (None, "", "-- expect:   ", "-- wrong: " + AUDIT):
            with self.subTest(header=header):
                self.check(False, header=header)

    def test_unrelated_diagnostic(self):
        for out in ("", message(line=1), message(file="Other.lean"), message(severity="information"),
                    message() + message(), message("missing module") + message(),
                    message() + "PANIC\n", message("timeout: " + AUDIT), message(AUDIT + " and others"),
                    message(severity="warning") + message("unknown identifier")):
            with self.subTest(out=out):
                self.check(False, out)
        self.check(False, err="uncaught exception")


class Mutant(unittest.TestCase):
    def test_sub_report(self):
        sub = CHECK.parents[1] / "sub"
        script = (sub / "scripts/compat.sh").read_text()
        gate = "reject() {" + script.split("reject() {", 1)[1].split('say "DONE"', 1)[0]
        setup = """
set -euo pipefail
SUB=$1 OUT=$2 W=$2
mkdir "$W/dump"
python3() { :; }
die() { echo "$*" >&2; exit 1; }
say() { :; }
equal() {
  cat "$SUB/tests/expected-${1##*/}.txt"
  if [[ ${1##*/} == "$injected" ]]; then echo 'error: unrelated failure' >&2; fi
  return 1
}
"""
        for injected in ("none", "swap", "zero"):
            with tempfile.TemporaryDirectory() as tmp:
                result = subprocess.run(["bash", "-c", setup + gate, "test", sub, tmp],
                                        env=dict(os.environ, injected=injected), text=True, capture_output=True)
                self.assertEqual(result.returncode, int(injected != "none"), result)
                if injected != "none":
                    self.assertIn(f"unexpected {injected} defect report", result.stderr)

    def test_build_rejections(self):
        script = CHECK.parents[1] / "tests/mutate-model.sh"
        gate = script.read_text().split("lake build LeanRV64D.InstsEnd\n")[1]
        setup = """
set -euo pipefail
ROOT=$1 BUILD=$2
lake() { printf '%s' "$log"; return "$code"; }
"""
        error = "error: SpinalLeanRiscv/Execution.lean:"
        first = (error + "68:58: unsolved goals\n⊢ run (do wX_bits rd (a - b) pure RETIRE_SUCCESS) s = "
                 "run (do wX_bits rd (a + b) pure RETIRE_SUCCESS) s\n")
        word = "(Sail.BitVec.extractLsb a 31 0 + Sail.BitVec.extractLsb b 31 0)"
        second = (error + f"80:34: unsolved goals\n⊢ run (do wX_bits rd (zero_extend {word}) pure RETIRE_SUCCESS) s = "
                  f"run (do wX_bits rd (sign_extend {word}) pure RETIRE_SUCCESS) s\n")
        good = first + second + "error: Lean exited with code 1\nerror: build failed\n"
        with tempfile.TemporaryDirectory() as tmp:
            for code, log in [(1, good), (0, good), (137, good), (2, good), (1, good + "PANIC\n"),
                              (1, good.replace("Execution", "Other")), (1, good.replace("68:", "80:")),
                              (1, good.replace("unsolved goals", "unknown identifier")), (1, second),
                              (1, good.replace("a + b", "a - b")), (1, good.replace("sign_extend", "zero_extend")),
                              (1, good.replace("⊢", "quoted")), (1, first + good)]:
                with self.subTest(code=code, log=log):
                    result = subprocess.run(["bash", "-c", setup + gate, "test", CHECK.parents[1], tmp],
                                            env=dict(os.environ, code=str(code), log=log), capture_output=True)
                    self.assertEqual(result.returncode, 0 if (code, log) == (1, good) else 1, result)


if __name__ == "__main__":
    unittest.main()

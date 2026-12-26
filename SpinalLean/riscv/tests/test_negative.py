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
        result = subprocess.run([sys.executable, "-I", CHECK], cwd=self.root, text=True, capture_output=True,
                                env=dict(os.environ, PATH=str(self.root), OUT=out, ERR=err, STATUS=str(status)))
        self.assertEqual(result.returncode, 0 if ok else 1, result.stderr)
        self.assertEqual(result.stdout, f"PASS rejected {FILE}\n" if ok else "")
        if not ok:
            self.assertIn("FAIL", result.stderr)

    def test_expected_audit_with_warning(self):
        self.check(True, out=message("uses sorry", line=1, severity="warning") + message())

    def test_type_mismatch(self):
        kwargs = dict(header="-- expect: " + GOAL, command="example : " + GOAL + " := rfl")
        self.check(True, message(TYPE), **kwargs)
        for data in (TYPE + " + 1", TYPE.replace("rfl", "other"), "timeout checking " + GOAL):
            with self.subTest(data=data):
                self.check(False, message(data), **kwargs)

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


if __name__ == "__main__":
    unittest.main()

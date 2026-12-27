"""Negative tests for the checks in checks.sh. They need no Lean. Run: python3 -m unittest discover -s tests -v"""

import hashlib
import json
import re
import shutil
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

COMPAT = Path(__file__).resolve().parent.parent
MODEL = COMPAT.parent / "riscv" / "model" / "lean-rv64d.tar.gz"
DEFS = "LeanRV64D/Defs.lean"
GUARD = "#guard_msgs (drop error) in\n"


def call(script, *args):
    """Run shell code with the functions and pins of run.sh."""
    setup = 'set -euo pipefail; sha256() { if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi; }; . "$1/checks.sh"; . "$1/pins.env"; shift; '
    return subprocess.run(["bash", "-c", setup + script, "bash", COMPAT, *args], capture_output=True, text=True)


class Case(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="spinallean-compat-"))
        self.addCleanup(shutil.rmtree, self.tmp)

    def accept(self, result):
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)

    def refuse(self, result, reason):
        self.assertNotEqual(result.returncode, 0)
        self.assertIn(reason, result.stderr)


class ExportReports(Case):
    def test_exact_reports(self):
        kernel = "Lean default kernel accepts the solution\n"
        nanoda = ('Checked 6037 declarations with no typechecker errors, 1 pretty printer errors: [\n'
                  '    "Unable to print axioms",\n]\n')
        for k, n in [(kernel, nanoda), ("", nanoda), (kernel, ""), (kernel, nanoda.replace("6037", "6038")),
                     (kernel, nanoda.splitlines()[0] + "\n"), (kernel + "PANIC\n", nanoda),
                     (kernel, nanoda + "extra\n")]:
            with self.subTest(k=k, n=n):
                (self.tmp / "leanchecker.log").write_text(k)
                (self.tmp / "nanoda.log").write_text(n)
                result = call('check_export_reports "$1"', self.tmp)
                if (k, n) == (kernel, nanoda):
                    self.accept(result)
                else:
                    self.refuse(result, "unexpected")


class Guards(Case):
    """Use the stored model and the tracked patch."""

    def setUp(self):
        super().setUp()
        with tarfile.open(MODEL) as tar:
            tar.extractall(self.tmp / "in", members=[m for m in tar if m.name.startswith("model/")])
        self.base, self.patched = self.tmp / "in" / "model", self.tmp / "patched"
        shutil.copytree(self.base, self.patched)
        patch = (COMPAT / "patches" / "generated-model.patch").read_bytes()
        subprocess.run(["patch", "-s", "-d", self.patched, "-p1"], input=patch, check=True)

    def check(self):
        return call('check_guards "$1" "$2" "${GUARD_SITES[@]}"', self.base, self.patched)

    def edit(self, change):
        path = self.patched / DEFS
        text = path.read_text()
        self.assertNotEqual(change(text), text)
        path.write_text(change(text))

    def test_tracked_patch(self):
        self.accept(self.check())
        self.assertEqual((self.patched / DEFS).read_text().count(GUARD), 5)

    def test_extra_guard_at_another_declaration(self):
        self.edit(lambda t: t.replace("inductive checked_cbop where", GUARD + "inductive checked_cbop where"))
        self.refuse(self.check(), "not exactly the approved guards")

    def test_moved_guard(self):
        self.edit(lambda t: t.replace(GUARD + "inductive Step where", "inductive Step where")
                  .replace("inductive checked_cbop where", GUARD + "inductive checked_cbop where"))
        self.refuse(self.check(), "not exactly the approved guards")

    def test_missing_guard(self):
        self.edit(lambda t: t.replace(GUARD, "", 1))
        self.refuse(self.check(), "not exactly the approved guards")

    def test_changed_declaration(self):
        self.edit(lambda t: t.replace("  compressed : Bool\n", "  compressed : Bool := true\n"))
        self.refuse(self.check(), "not exactly the approved guards")

    def test_guard_in_another_file(self):
        other = self.patched / "LeanRV64D" / "InstsEnd.lean"
        other.write_text(other.read_text() + GUARD + "example : True := trivial\n")
        self.refuse(self.check(), "files other than")

    def test_new_file(self):
        (self.patched / "LeanRV64D" / "New.lean").write_text("")
        self.refuse(self.check(), "files other than")

    def test_site_text_must_match(self):
        result = call('check_guards "$1" "$2" "763:inductive instruction where"', self.base, self.patched)
        self.refuse(result, "line 763")

    def test_error_lines(self):
        tracked = (COMPAT / "evidence" / "blocker.txt").read_text()
        blocker = self.tmp / "blocker.txt"
        for text, good in ((tracked, True), (tracked + "   1 line 900: NAME was not compiled\n", False),
                           (re.sub(r".* line 1866: .*\n", "", tracked), False)):
            blocker.write_text(text)
            result = call('check_blockers "$1" "${GUARD_SITES[@]}"', blocker)
            self.accept(result) if good else self.refuse(result, "not the approved guard sites")


class Counts(Case):
    """count_lines must give the tracked blocker.txt with the BSD and the GNU format of `uniq -c`."""

    def test_tracked_bytes(self):
        tracked = (COMPAT / "evidence" / "blocker.txt").read_text()
        raw = self.tmp / "raw"
        raw.write_text("".join(int(n) * (rest + "\n") for n, rest in (s.split(None, 1) for s in tracked.splitlines())))
        gnu = self.tmp / "gnu-format"
        gnu.mkdir()
        (gnu / "uniq").write_text("#!/bin/sh\nexec awk 'NR > 1 && $0 != p {printf \"%7d %s\\n\", n, p; n = 0} "
                                  "{p = $0; n++} END {if (NR) printf \"%7d %s\\n\", n, p}'\n")
        (gnu / "uniq").chmod(0o755)
        paths = {"system": "", "GNU format": gnu}
        if shutil.which("guniq"):  # GNU coreutils with the g prefix, as Homebrew installs it
            (self.tmp / "guniq").mkdir()
            (self.tmp / "guniq" / "uniq").symlink_to(shutil.which("guniq"))
            paths["guniq"] = self.tmp / "guniq"
        for name, path in paths.items():
            with self.subTest(name):
                result = call('PATH="$1${1:+:}$PATH" count_lines < "$2"', path, raw)
                self.accept(result)
                self.assertEqual(result.stdout, tracked)
                if path:  # control: the plain GNU output differs from the tracked bytes
                    self.assertNotEqual(call('PATH="$1:$PATH" uniq -c < "$2"', path, raw).stdout, tracked)


class Terms(Case):
    def setUp(self):
        super().setUp()
        for side in "ab":
            (self.tmp / side).mkdir()
            for part in ("model", "core"):
                (self.tmp / side / f"{part}.txt").write_text(f"def {part}.x levels=0 terms=[0]\n  0: nat 1\n")

    def check(self):
        return call('same_terms "$1" "$2"', self.tmp / "a", self.tmp / "b")

    def test_equal(self):
        self.accept(self.check())

    def test_changed_term(self):
        for part in ("model", "core"):
            with self.subTest(part):
                self.setUp()
                (self.tmp / "b" / f"{part}.txt").write_text(f"def {part}.x levels=0 terms=[0]\n  0: nat 2\n")
                self.refuse(self.check(), f"{part}.txt is missing or differs")

    def test_missing_or_empty_dump(self):
        (self.tmp / "b" / "core.txt").unlink()
        self.refuse(self.check(), "core.txt is missing or differs")
        for side in "ab":
            (self.tmp / side / "core.txt").write_text("")
        self.refuse(self.check(), "core.txt is missing or differs")


class Evidence(Case):
    def setUp(self):
        super().setUp()
        shutil.copytree(COMPAT / "evidence", self.tmp / "tracked")
        shutil.copytree(COMPAT / "evidence", self.tmp / "new")

    def check(self):
        return call('check_evidence "$1" "$2"', self.tmp / "tracked", self.tmp / "new")

    def test_equal(self):
        self.accept(self.check())

    def test_difference_is_refused_and_nothing_is_overwritten(self):
        summary = self.tmp / "new" / "summary.txt"
        summary.write_text(summary.read_text().replace("0 not shown", "1 not shown"))
        self.refuse(self.check(), "1 not shown")
        self.assertEqual((self.tmp / "tracked" / "summary.txt").read_bytes(),
                         (COMPAT / "evidence" / "summary.txt").read_bytes())

    def test_missing_and_extra_file(self):
        (self.tmp / "new" / "audit-target.txt").unlink()
        self.refuse(self.check(), "audit-target.txt")
        shutil.copy(COMPAT / "evidence" / "audit-target.txt", self.tmp / "new")
        (self.tmp / "new" / "extra.txt").write_text("")
        self.refuse(self.check(), "extra.txt")


class Reference(Case):
    def test_digest(self):
        export = self.tmp / "reference.ndjson"
        export.write_text("{}\n")
        good = hashlib.sha256(b"{}\n").hexdigest()
        self.accept(call('check_reference "$1" "$2"', export, good))
        self.refuse(call('check_reference "$1" "$REFERENCE_SHA256"', export), "the approved export is e4b29b64")

    def test_pin_is_the_production_profile_of_the_checker(self):
        pin = call('echo "$REFERENCE_SHA256"').stdout.strip()
        contract = (COMPAT.parent / "contracts" / "rocket-v1.json").read_bytes()
        source = (COMPAT.parent / "checker" / "SpinalLeanChecker" / "Check.lean").read_text()
        profile = source[source.index(hashlib.sha256(contract).hexdigest()):]
        self.assertEqual(re.search(r'referenceSha := some "(\w+)"', profile).group(1), pin)
        accepted = json.loads((COMPAT.parent / "integration" / "evidence" / "rocket-accepted.json").read_text())
        self.assertIn(pin, json.dumps(accepted))

    def test_loader_cannot_be_skipped(self):
        script, pins = (COMPAT / "run.sh").read_text(), (COMPAT / "pins.env").read_text()
        self.assertNotIn("SKIPPED", script)
        self.assertNotIn("CHECKER_REV", script + pins)
        self.assertRegex((COMPAT / "evidence" / "summary.txt").read_text(),
                         r"(?m)^SpinalLean checker loader: LOADED: \d+ declarations")


if __name__ == "__main__":
    unittest.main()

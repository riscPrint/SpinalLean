"""Exercise the shell gate with archived Lean diagnostics and local checker doubles."""
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
SL = HERE.parents[2]


def install(path, body):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("#!/bin/bash\nset -eu\n" + body)
    path.chmod(0o755)


class Runner(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.root = root = Path(cls.tmp.name)
        add = root / "profiles/add"
        imports = add / "import"
        build = imports / ".build"
        tc = {("Darwin", "arm64"): "darwin_aarch64", ("Linux", "x86_64"): "linux",
              ("Linux", "aarch64"): "linux_aarch64"}[platform.system(), platform.machine()]
        tools = build / "riscv/.build" / f"lean-4.36.0-{tc}/bin"
        shutil.copytree(HERE, add / "replay")
        for record in ("P5e", "P5u"):
            path = Path("plan/results") / record / "evidence"
            shutil.copytree(SL / path, root / path)
        shutil.copytree(HERE.parent / "import/evidence", imports / "evidence")
        shutil.copytree(imports / "evidence", build / "evidence")
        (build / "target").mkdir()
        for dest, source in [(imports, "profiles/add/import/check.sh"),
                             (add / "parameters", "profiles/add/parameters/Parameters.lean"),
                             (add / "composition", "profiles/add/composition/P5j.lean"),
                             (root / "compat", "compat/pins.env"), (root / "compat", "compat/checks.sh"),
                             (build / "riscv", "riscv/pins.env"), (build / "riscv/scripts", "riscv/scripts/common.sh")]:
            dest.mkdir(parents=True, exist_ok=True)
            shutil.copy(SL / source, dest)
        install(tools / "lean", "echo 4.36.0")
        install(tools / "lake", """
if [[ $1 == build ]]; then
  mkdir -p .lake/build/bin
  cp "$ROOT_FIXTURE/runner" .lake/build/bin/replay
else
  for name in open link required open-hidden link-changed; do
    echo '{"in":1,"str":{"pre":0,"str":"SpinalLean.Add.Open.LeanRV64D.Functions.execute_F_BIN_RM_TYPE_H"}}' > "$8/$name.ndjson"
    echo '{"def":{"name":1,"levelParams":[],"type":0}}' >> "$8/$name.ndjson"
  done
  echo dependency > "$8/open-source.txt"
  echo dependency > "$8/link-source.txt"
fi
""")
        install(root / "runner", """
echo dependency > "${!#}"
name=$(basename "$2" .ndjson)
if [[ $CASE == partial-open && $name == open ]]; then
  sed -n '1p;/^OK SpinalLean.P5j.open_word has exactly/p;$p' "$REPORTS/P5e/evidence/open.txt"
  exit 0
fi
[[ "$CASE" != extra-$name ]] || echo 'FAIL STATEMENT: wrong proof'
if [[ $name == link ]]; then cat "$REPORTS/P5u/evidence/link.txt"
elif [[ $name == link-changed ]]; then cat "$ROOT_FIXTURE/profiles/add/replay/expected-link-changed.txt"
else cat "$REPORTS/P5e/evidence/$name.txt"; fi
case $name in
  open|link) exit 0 ;;
  *) [[ "$CASE" != zero-$name && "$CASE" != timeout-broken ]] || exit 0; exit 1 ;;
esac
""")
        install(tools / "leanchecker", """
[[ "$CASE" != silent-kernel ]] || exit 0
echo "Lean default kernel accepts the solution"
[[ "$CASE" != failed-kernel ]] || exit 1
""")
        install(tools / "nanoda_bin", """
case $(cat "$1") in
  *open-hidden.ndjson*)
    case $CASE in
      crash) kill -KILL $$ ;;
      missing) echo 'Error: missing export'; exit 1 ;;
      extra) echo 'Error: unrelated failure' ;;
    esac
    if [[ $CASE == wrong-axiom ]]; then
      echo 'Error: export file declares unpermitted axiom "riscv_f16Sub"'
    else
      echo 'Error: export file declares unpermitted axiom "riscv_f16Add"'
    fi
    echo
    echo 'run with `-h` or `--help` for help'
    [[ "$CASE" != wrong-exit ]] || exit 0
    exit 1 ;;
  *open.ndjson*) count=12964; [[ "$CASE" != silent-open ]] || exit 0 ;;
  *link.ndjson*)
    count=13906
    case $CASE in
      timeout|timeout-broken) exec /bin/sleep 8 ;;
      timeout-changed) echo change >> link.ndjson; exec /bin/sleep 8 ;;
      crash-link) kill -KILL $$ ;;
      fake-timeout) echo 'Error: missing file'; exit 142 ;;
      silent-link) exit 0 ;;
      wrong-count) count=12964 ;;
      changed) echo change >> link.ndjson ;;
    esac ;;
esac
echo "Checked $count declarations with no typechecker errors, 1 pretty printer errors: ["
[[ "$CASE" != truncated ]] || exit 0
echo '    "Unable to print axioms",'
echo ']'
[[ "$CASE" != failed-link || $count != 13906 ]] || exit 1
""")

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def check(self, case, expected, reason=""):
        logs = self.root / case
        env = dict(PATH=os.environ["PATH"], TMPDIR=str(self.root), CASE=case, ROOT_FIXTURE=str(self.root),
                   REPORTS=str(SL / "plan/results"), P5E_LOGS=str(logs), P5E_NANODA_LINK="1")
        result = subprocess.run([self.root / "profiles/add/replay/check.sh"], env=env, text=True,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=20)
        self.assertEqual(result.returncode, expected, result.stdout)
        self.assertIn(reason, result.stdout)
        self.assertEqual("PASS target P5e" in result.stdout, expected == 0, result.stdout)
        self.assertEqual("PASS P5e on Lean" in result.stdout, expected == 0, result.stdout)
        self.assertEqual("UNKNOWN P5e" in result.stdout, expected == 2, result.stdout)
        self.assertTrue((logs / "target/exports.sha256").is_file())
        return logs

    def test_complete(self):
        logs = self.check("complete", 0)
        self.assertEqual((logs / "target/nanoda-all.log").read_bytes(),
                         (SL / "plan/results/P5u/evidence/nanoda-all.txt").read_bytes())
        for name in ("open", "link", "open-hidden"):
            self.assertTrue((logs / f"target/nanoda-{name}.log").read_text())

    def test_timeout(self):
        logs = self.check("timeout", 2)
        self.assertIn("UNKNOWN P5e", (logs / "target.txt").read_text())

        target = logs / "target"
        statuses = (target / "statuses.log").read_text().splitlines()
        self.assertEqual([line.split(":")[0] for line in statuses], [
            "open", "link", "leanchecker-open", "leanchecker-link", "nanoda-open",
            "open-hidden", "open-axiom", "link-changed", "leanchecker-open-hidden",
            "leanchecker-open-axiom", "nanoda-open-hidden", "nanoda-link"])
        self.assertIn("timed out", statuses[-1])
        self.assertEqual((target / "hashes.log").read_text().splitlines(),
                         [f"{name}.ndjson: OK" for name in (
                             "open", "link", "required", "open-hidden", "link-changed", "open-axiom")])

    def test_stale_logs_before_import(self):
        logs = self.root / "stale"
        logs.mkdir()
        (logs / "target.txt").write_text("PASS target P5e stale\n")
        result = subprocess.run([self.root / "profiles/add/replay/check.sh"], text=True, capture_output=True,
                                env=dict(PATH=os.environ["PATH"], TMPDIR=str(self.root), P5E_LOGS=str(logs)))
        self.assertEqual(result.returncode, 1)
        self.assertIn("P5E_LOGS is not empty", result.stderr)
        self.assertNotIn("PASS P5a", result.stdout)
        self.assertEqual((logs / "target.txt").read_text(), "PASS target P5e stale\n")

    def test_faults(self):
        cases = {
            "silent-open": "unexpected nanoda report for open",
            "silent-link": "unexpected nanoda report for link",
            "wrong-count": "unexpected nanoda report for link",
            "truncated": "unexpected nanoda report for open",
            "crash-link": "nanoda-link expected exit 0, got -9",
            "failed-link": "nanoda-link expected exit 0, got 1",
            "fake-timeout": "nanoda-link expected exit 0, got 142",
            "silent-kernel": "unexpected leanchecker report for open",
            "failed-kernel": "leanchecker-open expected exit 0, got 1",
            "crash": "nanoda-open-hidden expected exit 1, got -9",
            "missing": "unexpected nanoda report for open-hidden",
            "extra": "unexpected nanoda report for open-hidden",
            "wrong-axiom": "unexpected nanoda report for open-hidden",
            "wrong-exit": "nanoda-open-hidden expected exit 1, got 0",
            "extra-open-hidden": "unexpected replay report for open-hidden",
            "partial-open": "unexpected replay report for open",
            "changed": "link.ndjson: FAILED",
            "timeout-changed": "link.ndjson: FAILED",
            "timeout-broken": "open-hidden expected exit 1, got 0",
        }
        for name in ("open-hidden", "open-axiom", "link-changed"):
            cases["zero-" + name] = f"{name} expected exit 1, got 0"
        for case, reason in cases.items():
            with self.subTest(case=case):
                self.check(case, 1, reason)


if __name__ == "__main__":
    unittest.main()

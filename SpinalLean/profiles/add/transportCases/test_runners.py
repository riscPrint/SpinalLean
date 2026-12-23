"""Regression tests for the shell logic of the transport runners. They need no Lean and no P5a import.

Each test copies one case and its inputs to a temporary tree, replaces the P5a import check by a stub, and
puts a fake `lake` and `lean` where the runner looks for the pinned toolchains. The unchanged `check.sh` then
runs. The fake Lean prints the tracked expected reports, so this tests only the runner, never a proof.
Run from the fork root: python3 -B -m unittest discover -s SpinalLean/profiles/add/transportCases -v
"""

import hashlib
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
SL = HERE.parents[2]

# The name in the target-dump-as-base control and the theorem that each mutant must fail.
CASES = {
    "Enable": ("check_stateen_bit._mutual",
               {"stateenMask": "check_stateen_bit_reads", "maskValue": "check_stateen_bit_run"}),
    "Config": ("architecture", {}),
    "Decode": ("encdec_backwards", {}),
}

# Messages of the pinned Lean 4.29.0 and 4.36.0 binaries for a resource limit, not for a false statement.
LIMITS = {
    "heartbeats": "(deterministic) timeout at `whnf`, maximum number of heartbeats (200000) has been reached",
    "kernel timeout": "(kernel) deterministic timeout",
    "recursion": "maximum recursion depth has been reached",
    "kernel recursion": "(kernel) deep recursion detected",
    "stack": "Stack overflow detected. Aborting.",
    "memory": "(kernel) excessive memory consumption detected",
    "out of memory": "out of memory",
    "simp steps": "`simp` failed: maximum number of steps exceeded",
}

FAKE_LAKE = """#!/bin/bash
# Fake `lake env CMD`: run CMD with a LEAN_PATH, as Lake does.
[[ $1 == env ]] && shift
export LEAN_PATH=fake
exec "$@"
"""

FAKE_LEAN = r"""#!/bin/bash
# Fake Lean. It prints the tracked expected report of the case instead of checking a proof.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
case ${1-} in
  --short-version) cat "$here/version"; exit 0 ;;
  --githash) echo fake; exit 0 ;;
esac
out='' file=''
while (($#)); do
  case $1 in -o) out=$2; shift ;; *.lean) file=$1 ;; esac
  shift
done
[[ -n $out ]] && : > "$out"
side=$(cat "$here/side")
report() { grep -v '^#' "$FAKE_CASE/$1" | grep -v '^$' || true; }
case $file in
  */mutant-*)
    dir=${file%/*}
    label=${dir##*/mutant-$side-}
    theorem=${FAKE_THEOREM:-decode_term}
    for pair in ${FAKE_THEOREMS:-}; do [[ ${pair%%=*} == "$label" ]] && theorem=${pair#*=}; done
    line=$(( $(grep -n "^theorem $theorem " "$file" | cut -d: -f1) + 1 ))
    case $FAKE_MUTANT in
      pass) exit 0 ;;
      outside) echo "$file:1:0: error: unknown identifier"; exit 1 ;;
      reject) echo "$file:$line:2: error: type mismatch"; exit 1 ;;
      *) echo "$file:$line:2: error: $FAKE_MUTANT"; exit 1 ;;
    esac ;;
  *Native.lean) report "expected-$side.txt" ;;
  */Transport.lean | */P5b.lean) ;;
  *)
    if [[ $P5T_BASE == "$P5T_TARGET" ]]; then
      echo "$file:1:0: error: the base value of LeanRV64D.Functions.$FAKE_SAME is the target value"
      exit 1
    fi
    report expected.txt ;;
esac
"""


class Runner(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="spinallean-runners-"))
        self.addCleanup(shutil.rmtree, self.tmp)

    def tree(self, case, recorded=None):
        """Copy the case and its inputs to a new tree. `recorded` replaces the P5a hash of both model dumps."""
        sl = Path(tempfile.mkdtemp(dir=self.tmp)) / "SpinalLean"
        add, imports = sl / "profiles/add", sl / "profiles/add/import"
        for name in ("checks.sh", "pins.env", "lean/Transport.lean"):
            (sl / "compat" / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(SL / "compat" / name, sl / "compat" / name)
        shutil.copytree(HERE / case, add / "transportCases" / case)
        shutil.copytree(SL / "profiles/add/decode", add / "decode")
        (imports / "evidence").mkdir(parents=True)
        (imports / "check.sh").write_text("#!/usr/bin/env bash\nexit 0\n")
        (imports / "check.sh").chmod(0o755)
        riscv = imports / ".build/riscv"
        shutil.copytree(SL / "riscv/scripts", riscv / "scripts")
        shutil.copy(SL / "riscv/pins.env", riscv / "pins.env")
        summary = []
        for side in ("base", "target"):
            dump = imports / ".build" / side / "dump/model.txt"
            dump.parent.mkdir(parents=True)
            dump.write_text(f"{side} model\n")
            digest = recorded or hashlib.sha256(dump.read_bytes()).hexdigest()
            summary.append(f"{side} {digest}  dump/model.txt\n")
        (imports / "evidence/summary.txt").write_text("".join(summary))
        # The toolchain directories exactly as the real common.sh and pins.env name them.
        dirs = subprocess.run(
            ["bash", "-c", 'source "$1/scripts/common.sh"; source "$2"; '
             'echo "$LEAN_HOME"; echo "$BUILD/lean-$TARGET_VERSION-$LEAN_PLATFORM"; '
             'echo "$LEAN_VERSION"; echo "$TARGET_VERSION"', "bash", riscv, sl / "compat/pins.env"],
            capture_output=True, text=True, check=True).stdout.split("\n")
        for side, home, version in (("base", dirs[0], dirs[2]), ("target", dirs[1], dirs[3])):
            bin_dir = Path(home) / "bin"
            bin_dir.mkdir(parents=True)
            for name, text in (("lake", FAKE_LAKE), ("lean", FAKE_LEAN), ("version", version + "\n"),
                               ("side", side + "\n")):
                (bin_dir / name).write_text(text)
                (bin_dir / name).chmod(0o755)
        return add / "transportCases" / case

    def run_case(self, case, mutant="reject", recorded=None):
        same, theorems = CASES[case]
        env = {k: v for k, v in os.environ.items() if not k.startswith(("LEAN", "LAKE", "ELAN"))}
        here = self.tree(case, recorded)
        env.update(FAKE_CASE=str(here), FAKE_SAME=same, FAKE_MUTANT=mutant,
                   FAKE_THEOREMS=" ".join(f"{k}={v}" for k, v in theorems.items()))
        return subprocess.run(["bash", here / "check.sh"], capture_output=True, text=True, env=env)

    def fails_closed(self, result, message):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("FAIL: " + message, result.stderr)
        self.assertNotIn("command not found", result.stderr)
        self.assertNotIn("PASS ", result.stdout)

    def test_expected_rejections_pass(self):
        for case in CASES:
            with self.subTest(case=case):
                result = self.run_case(case)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn("REJECTED target dump as base: the base value is the target value", result.stdout)
                self.assertTrue(result.stdout.splitlines()[-2].startswith(f"PASS P5t{case} "), result.stdout)
                mutants = [l for l in result.stdout.splitlines() if " mutant " in l]
                self.assertEqual(len(mutants), {"Enable": 4, "Config": 0, "Decode": 8}[case], result.stdout)
                self.assertTrue(all(l.startswith("REJECTED ") for l in mutants), mutants)

    def test_failed_check_names_its_reason(self):
        for case in CASES:
            with self.subTest(case=case):
                self.fails_closed(self.run_case(case, recorded="0" * 64),
                                  "base dump/model.txt is ")

    def test_mutant_without_error_in_theorem(self):
        for case in ("Enable", "Decode"):
            for mutant, message in (("pass", "mutant passed on base"), ("outside", "mutant failed outside")):
                with self.subTest(case=case, mutant=mutant):
                    result = self.run_case(case, mutant)
                    self.fails_closed(result, "the ")
                    self.assertIn(message, result.stderr)

    def test_resource_limit_is_not_a_rejection(self):
        for name, error in LIMITS.items():
            with self.subTest(limit=name):
                self.fails_closed(self.run_case("Enable", error), "the stateenMask mutant hit a resource limit on base")


if __name__ == "__main__":
    unittest.main()

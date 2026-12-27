"""Regression tests for the shell logic of the transport runners. They need no Lean and no P5a import.

Each test copies one case and its inputs to a temporary tree, replaces the P5a import check by a stub, and
puts a fake `lake` and `lean` where the runner looks for the pinned toolchains. The unchanged `check.sh` then
runs. The fake Lean prints the tracked expected reports, and for each mutant an output that the test gives. The
mutant outputs follow the forms of the real outputs on Lean 4.29.0 and 4.36.0. So this tests only the runner,
never a proof.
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
# The two runners with a mutant control, and the label of their first mutant.
MUTANTS = {"Enable": "stateenMask", "Decode": "with swapped rs1 and rs2"}

# The output of the fake Lean for a mutant. @FILE@ is the mutant file, @THEOREM@ the theorem that the mutant must
# fail, @LINE@ a line inside it and @END@ the last line of the file, outside the theorem.
PROOF = "@FILE@:@LINE@:2: error: Tactic `rfl` failed: The left-hand side\n  encdec_backwards (encode 0 d i j)"
AUDIT = "@FILE@:@END@:0: error: SpinalLean.Add.Case.@THEOREM@ uses the axioms [sorryAx]"
# The forms of a real rejection on Lean 4.29.0 and 4.36.0: the proof fails inside the theorem, later proofs
# can fail too, and the audit stops at the theorem, which the failed proof closed with sorryAx.
GENUINE = PROOF + "\n" + AUDIT
GENUINE_FORMS = (
    GENUINE,
    "@FILE@:@LINE@:2: error: Type mismatch\n  h\nhas type\n@FILE@:@END@:6: error: Tactic `rewrite` failed: Did "
    "not find an occurrence of the pattern\n@FILE@:@END@:4: error: unsolved goals\n⊢ False\n" + AUDIT,
    PROOF + "\n@FILE@:@END@:2: error: Tactic `rfl` failed: The left-hand side\n@FILE@:@END@:39: error: This "
    "simp argument is unused:\n  h\n" + AUDIT,
)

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
    theorem=decode_term
    for pair in ${FAKE_THEOREMS:-}; do [[ ${pair%%=*} == "$label" ]] && theorem=${pair#*=}; done
    line=$(( $(grep -n "^theorem $theorem " "$file" | cut -d: -f1) + 1 ))
    text=${FAKE_MUTANT//@FILE@/$file}
    text=${text//@LINE@/$line}
    text=${text//@THEOREM@/$theorem}
    text=${text//@END@/$(wc -l < "$file" | tr -d ' ')}
    [[ -n $text ]] && printf '%b\n' "$text"
    exit "$FAKE_EXIT" ;;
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

    def tree(self, case, recorded=None, patch=None):
        """Copy the case and its inputs to a new tree. `recorded` replaces the P5a hash of both model dumps.
        `patch` is a pair (old, new): the copied check.sh gets new in place of its one line old."""
        sl = Path(tempfile.mkdtemp(dir=self.tmp)) / "SpinalLean"
        add, imports = sl / "profiles/add", sl / "profiles/add/import"
        for name in ("checks.sh", "pins.env", "lean/Transport.lean"):
            (sl / "compat" / name).parent.mkdir(parents=True, exist_ok=True)
            shutil.copy(SL / "compat" / name, sl / "compat" / name)
        shutil.copytree(HERE / case, add / "transportCases" / case)
        if (HERE / "mutant.sh").exists():
            shutil.copy(HERE / "mutant.sh", add / "transportCases/mutant.sh")
        if patch:
            check = add / "transportCases" / case / "check.sh"
            text = check.read_text()
            self.assertEqual(text.count(patch[0] + "\n"), 1, patch[0])
            check.write_text(text.replace(patch[0] + "\n", patch[1] + "\n"))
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

    def run_case(self, case, mutant=GENUINE, status=1, recorded=None, patch=None):
        same, theorems = CASES[case]
        env = {k: v for k, v in os.environ.items() if not k.startswith(("LEAN", "LAKE", "ELAN"))}
        here = self.tree(case, recorded, patch)
        env.update(FAKE_CASE=str(here), FAKE_SAME=same, FAKE_MUTANT=mutant, FAKE_EXIT=str(status),
                   FAKE_THEOREMS=" ".join(f"{k}={v}" for k, v in theorems.items()))
        return subprocess.run(["bash", here / "check.sh"], capture_output=True, text=True, env=env)

    def fails_closed(self, result, message):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn("FAIL: " + message, result.stderr)
        self.assertNotIn("command not found", result.stderr)
        self.assertNotIn("PASS ", result.stdout)

    def mutant_fails_closed(self, outputs, message):
        """Each (fake Lean output, exit status) for every mutant must stop both runners with message."""
        for case, label in MUTANTS.items():
            for mutant, status in outputs:
                with self.subTest(case=case, mutant=mutant, status=status):
                    result = self.run_case(case, mutant, status)
                    self.fails_closed(result, f"the {label} mutant ")
                    self.assertIn(message, result.stderr)

    def test_expected_rejections_pass(self):
        for case in CASES:
            for mutant in GENUINE_FORMS:
                with self.subTest(case=case, mutant=mutant):
                    result = self.run_case(case, mutant)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    lines = result.stdout.splitlines()
                    self.assertIn("REJECTED target dump as base: the base value is the target value", lines)
                    self.assertTrue(lines[-2].startswith(f"PASS P5t{case} "), result.stdout)
                    mutants = [l for l in lines if " mutant " in l]
                    self.assertEqual(len(mutants), {"Enable": 4, "Config": 0, "Decode": 8}[case], result.stdout)
                    self.assertTrue(all(l.startswith("REJECTED ") for l in mutants), mutants)
                    # Each REJECTED line of expected-base.txt, expected-target.txt and expected.txt has its
                    # removal control, with the same text, in this order.
                    controls = []
                    for report, name, count in (
                            ("base", "expected-base.txt", {"Enable": 4, "Config": 5, "Decode": 2}),
                            ("target", "expected-target.txt", {"Enable": 4, "Config": 5, "Decode": 2}),
                            ("transport", "expected.txt", {"Enable": 1, "Config": 0, "Decode": 3})):
                        prefix = f"REJECTED {report} report without: "
                        want = [prefix + l for l in (HERE / case / name).read_text().splitlines()
                                if l.startswith("REJECTED ")]
                        self.assertEqual(len(want), count[case], name)
                        self.assertEqual([l for l in lines if l.startswith(prefix)], want, report)
                        controls += want
                    self.assertEqual([l for l in lines if " report without: " in l], controls)

    def test_failed_check_names_its_reason(self):
        for case in CASES:
            with self.subTest(case=case):
                self.fails_closed(self.run_case(case, recorded="0" * 64),
                                  "base dump/model.txt is ")

    def test_roots_bad_dump_uses_die(self):
        here = self.tree("roots", recorded="0" * 64)
        result = subprocess.run(["bash", here / "check.sh"], capture_output=True, text=True)
        self.assertEqual(result.returncode, 1, result.stderr)
        self.fails_closed(result, "base dump/model.txt is ")

    def test_roots_cross_control(self):
        # Exercise the real control in isolation. All earlier phases already passed.
        script = (HERE / "roots/check.sh").read_text().split("# The rebuilt terms must come", 1)[1]
        control = script[script.index("\n"):]
        setup = """
set -euo pipefail
source "$1/checks.sh"
tmp=$2 here=$3 TARGET_VERSION=4.36.0 LEAN_VERSION=4.29.0
cross() { printf '%s' "$report"; return "$status_code"; }
"""
        report = ("KERNEL Lean 4.36.0: rebuild the Lean 4.29.0 terms, compare with the Lean 4.36.0 constants\n"
                  f"{HERE}/roots/Roots.lean:167:0: error: the Lean 4.29.0 block "
                  "LeanRV64D.Functions.check_CSR_access differs from P5a\n")
        for code, output in [(1, report), (0, report), (137, report), (2, report), (1, report + "PANIC\n"),
                             (1, report.replace("Roots.lean", "Other.lean")), (1, "")]:
            with self.subTest(code=code, output=output):
                result = subprocess.run(["bash", "-c", setup + control, "test", SL / "compat", self.tmp,
                                         HERE / "roots"], env=dict(os.environ, report=output, status_code=str(code)),
                                        text=True, capture_output=True)
                self.assertEqual(result.returncode, 0 if (code, output) == (1, report) else 1, result)

    def test_mutant_that_passes(self):
        self.mutant_fails_closed([("", 0), (GENUINE, 0)], "passed on base")

    def test_mutant_without_error_in_theorem(self):
        self.mutant_fails_closed([
            ("", 1),
            ("@FILE@:1:0: error: unsolved goals", 1),
            ("@FILE@:@END@:0: error: unsolved goals\n" + GENUINE, 1),
            ("@FILE@:1:0: error: unsolved goals\n" + GENUINE, 1),
            # An error in another file, first or after the rejection.
            ("@FILE@.lean:@LINE@:2: error: unsolved goals\n" + AUDIT, 1),
            ("/elsewhere/P5b.lean:@LINE@:2: error: unsolved goals\n" + AUDIT, 1),
            (PROOF + "\n/elsewhere/P5b.lean:1:0: error: unsolved goals\n" + AUDIT, 1),
        ], "failed outside")

    def test_resource_limit_is_not_a_rejection(self):
        self.mutant_fails_closed([(f"@FILE@:@LINE@:2: error: {error}", 1) for error in LIMITS.values()]
                                 + [(GENUINE + "\n" + LIMITS["stack"], 134)], "hit a resource limit on base")

    def test_abnormal_exit_is_not_a_rejection(self):
        self.mutant_fails_closed([(GENUINE, status) for status in (2, 127, 134, 137, 139)],
                                 "stopped Lean with exit status")
        self.mutant_fails_closed([(GENUINE + "\n" + crash, 1) for crash in (
            "INTERNAL PANIC: unreachable code has been reached", "PANIC at Lean.Expr.bindingBody!",
            "uncaught exception: failed to read file", "Segmentation fault: 11",
        )], "crashed Lean on base")
        self.mutant_fails_closed([(GENUINE + "\nerror: build failed", 1)], "has an error without a position")

    def test_error_in_theorem_must_be_a_proof_failure(self):
        self.mutant_fails_closed([(f"@FILE@:@LINE@:2: {error}\n" + AUDIT, 1) for error in (
            "error(lean.unknownIdentifier): Unknown identifier `decodeTerm`",
            "error: unknown identifier 'decodeTerm'",
            "error: unexpected token 'by'; expected term",
            "error: declaration uses 'sorry'",
            "error: ",
            "error: unsolved",
        )] + [(PROOF + "\n@FILE@:@END@:0: error: " + error + "\n" + AUDIT, 1) for error in (
            "unknown constant 'x'",
            "declaration uses 'sorry'",
            "This simp argument is used",
        )], "proof failure on base")

    def test_audit_must_name_the_theorem_with_sorryax(self):
        self.mutant_fails_closed([(PROOF, 1), (PROOF + "\n@FILE@:@END@:2: error: unsolved goals", 1)],
                                 "has no audit line for")
        self.mutant_fails_closed([(PROOF + "\n" + AUDIT.replace("@THEOREM@", name), 1)
                                  for name in ("other_term", "x_@THEOREM@", "@THEOREM@.x")]
                                 + [(PROOF + "\n" + AUDIT.replace("[sorryAx]", axioms), 1) for axioms in (
                                     "[sorryAx, Classical.choice]", "[Lean.ofReduceBool]", "[sorryAx] ", "[]")],
                                 "has an audit error for another theorem or axiom")
        self.mutant_fails_closed([(GENUINE + "\n" + AUDIT, 1), (GENUINE + "\n" + PROOF, 1)],
                                 "has an error after the audit")

    def test_report_control_notices_a_removed_rejection(self):
        # A comparison that accepts any report for expected.txt must stop the run at the REJECTED control.
        for case in MUTANTS:
            with self.subTest(case=case):
                broken = '  local missing=0 line; [[ $1 == */expected.txt && $2 == */fault.txt ]] && return 0'
                result = self.run_case(case, patch=("  local missing=0 line", broken))
                self.fails_closed(result, "accepted a report without: REJECTED ")


if __name__ == "__main__":
    unittest.main()

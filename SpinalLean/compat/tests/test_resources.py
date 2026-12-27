"""Check the CPU limits and build barrier without compiling the model."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest


COMPAT = Path(__file__).resolve().parents[1]


class Resources(unittest.TestCase):
    def shell(self, body, threads="20", memory="16Gi", fail=False):
        with tempfile.TemporaryDirectory() as out:
            # common.sh creates .build relative to its own location. Keep
            # that side effect out of the subsequent clean reference build.
            scripts = Path(out) / "riscv/scripts"
            scripts.mkdir(parents=True)
            shutil.copyfile(COMPAT.parent / "riscv/scripts/common.sh", scripts / "common.sh")
            shutil.copyfile(COMPAT.parent / "riscv/pins.env", scripts.parent / "pins.env")
            env = dict(os.environ, LEAN_NUM_THREADS=threads, SPINALLEAN_MEMORY=memory,
                       LEAN_PATH="untrusted", LAKE_HOME="untrusted", OUT=out)
            result = subprocess.run(
                ["bash", "-ec", 'source "$OUT/riscv/scripts/common.sh"; source checks.sh; ' + body],
                env=env, cwd=COMPAT, text=True, capture_output=True, timeout=15)
            self.assertEqual(result.returncode != 0, fail, result)
            return result

    def test_scrub(self):
        self.shell('[[ $LEAN_NUM_THREADS == 20 && ! -v LEAN_PATH && ! -v LAKE_HOME ]]')
        for value in ("-1", "0", "02", "20 -x", "1+1", "1000"):
            self.assertIn("Invalid LEAN_NUM_THREADS", self.shell(":", value, fail=True).stderr)

    def test_bounds(self):
        for args in ("--jobs 9", "--threads 21", "--jobs 0", "--threads 2 --jobs 3",
                     "--jobs 1+2", "--threads -1", "--unknown 5"):
            self.shell("resources " + args, fail=True)
        self.shell('resources --threads 6 --jobs 5; [[ $LEAN_NUM_THREADS == 6 && $JOBS == 5 ]]')
        self.shell("resources --jobs 5", memory="8Gi", fail=True)
        self.shell("resources; [[ $JOBS == 2 ]]", threads="2")

    def test_parallel_and_failure_barrier(self):
        for a, b in ((0, 0), (1, 0), (0, 2), (1, 2)):
            result = self.shell(f'''
resources
TARGETS=(model audit)
in_base() (echo "$LEAN_NUM_THREADS $*"; touch "$OUT/start"; return {a})
in_target() (echo "$LEAN_NUM_THREADS $*"; sleep 0.1; touch "$OUT/end"; return {b})
trap 'test -e "$OUT/start" && test -e "$OUT/end" && cat "$OUT/base.log" "$OUT/target.log"' EXIT
build_pair
''', threads="19", fail=bool(a or b))
            self.assertEqual(result.stdout.splitlines(), ["9 lake build model audit", "10 lake build model audit"])
            if a or b:
                self.assertIn(f"base={a} target={b}", result.stderr)

    def test_sequential(self):
        self.shell('''
resources
TARGETS=(model)
in_base() (touch "$OUT/ready")
in_target() (test -e "$OUT/ready" && test "$LEAN_NUM_THREADS" = 10)
build_pair
[[ $JOBS == 4 ]]
''', threads="10", memory="8Gi")

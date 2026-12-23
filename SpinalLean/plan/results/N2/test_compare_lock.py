"""SL-A6: compare.py must not wait for its own boom lock.

Run from the fork root:

    python3 -B -m unittest discover -s SpinalLean/plan/results/N2 -p 'test_compare_lock.py'

Every case uses a fresh RVW_LOCK_DIR, a copy of scripts/with-lock.sh and
scripts/lock.py, a stub sbt and stubbed git and tar calls. No real sbt runs
and the machine-wide lock queue is not touched. Each child process group has
a time limit and is killed on timeout.
"""
import json
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time
import types
import unittest
import importlib.util

HERE = Path(__file__).resolve().parent
FORK = HERE.parents[3]
LIMIT_S = 60

STUB_SBT = """#!/usr/bin/env python3
import json, os, subprocess, sys
status = json.loads(subprocess.check_output([sys.executable, "-I", os.environ["STUB_LOCK_PY"],
                                              "--status", "boom"]))
with open(os.environ["STUB_SBT_LOG"], "a") as log:
    log.write(json.dumps({"pid": os.getpid(), "held": status["held"],
                          "owner": (status.get("owner") or {}).get("pid"),
                          "args": sys.argv[1:]}) + "\\n")
"""


def drive(calls_log):
    """Run compare.main() with git, tar and the manifest check stubbed. The
    with-lock.sh call goes to the real subprocess.run."""
    spec = importlib.util.spec_from_file_location("compare", HERE / "compare.py")
    compare = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(compare)

    def note(args):
        with open(calls_log, "a") as log:
            log.write(json.dumps([str(a) for a in args]) + "\n")

    def check_output(args, **kw):
        note(args)
        if args[:2] == ["git", "rev-parse"]:
            return "0" * 40 + "\n"
        return b""

    def run(args, **kw):
        note(args)
        if args[0] == "git":
            return subprocess.CompletedProcess(args, 0)
        if args[0] == "tar":
            (Path(kw["cwd"]) / compare.BACKEND / "src/test/scala/spinallean").mkdir(parents=True)
            return subprocess.CompletedProcess(args, 0)
        return subprocess.run(args, **kw)

    compare.subprocess = types.SimpleNamespace(check_output=check_output, run=run)
    compare.records = lambda folder: {}
    compare.main()


class CompareLock(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="sl-a6-")).resolve()
        root = self.tmp / "root"
        (root / "scripts").mkdir(parents=True)
        for name in ("with-lock.sh", "lock.py"):
            shutil.copy2(FORK / "scripts" / name, root / "scripts" / name)
        bin_dir = self.tmp / "bin"
        bin_dir.mkdir()
        (bin_dir / "sbt").write_text(STUB_SBT)
        (bin_dir / "sbt").chmod(0o755)
        self.root = root
        self.locks = self.tmp / "locks"
        self.sbt_log = self.tmp / "sbt.jsonl"
        self.calls_log = self.tmp / "calls.jsonl"
        self.env = {k: v for k, v in os.environ.items() if not k.startswith(("RVW_", "GIT_"))}
        self.env.update(PATH=f"{bin_dir}{os.pathsep}{os.environ['PATH']}", RVW_LOCK_DIR=str(self.locks),
                        RVW_LOCK_POLL_S="0.05", STUB_LOCK_PY=str(root / "scripts/lock.py"),
                        STUB_SBT_LOG=str(self.sbt_log), PYTHONDONTWRITEBYTECODE="1")
        self.procs = []

    def tearDown(self):
        for p in self.procs:
            if p.poll() is None:
                with_group(p, signal.SIGKILL)
                p.wait()
        shutil.rmtree(self.tmp, ignore_errors=True)

    # ------------------------------------------------------------------ helpers

    def driver(self):
        return [sys.executable, "-B", str(Path(__file__).resolve()), "--drive", str(self.calls_log)]

    def start(self, args, env=None):
        p = subprocess.Popen(args, cwd=self.root, env=env or self.env, start_new_session=True,
                             stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.procs.append(p)
        return p

    def finish(self, p, limit=LIMIT_S):
        try:
            out, err = p.communicate(timeout=limit)
        except subprocess.TimeoutExpired:
            with_group(p, signal.SIGKILL)
            out, err = p.communicate()
            self.fail(f"timed out after {limit}s (self-wait?)\n{err}")
        return p.returncode, out, err

    def lines(self, path):
        return [json.loads(l) for l in path.read_text().splitlines()] if path.exists() else []

    def status(self):
        out = subprocess.check_output([sys.executable, "-I", str(self.root / "scripts/lock.py"),
                                       "--status", "boom"], env=self.env, text=True)
        return json.loads(out)

    def until(self, test, what):
        end = time.monotonic() + 20
        while not test():
            if time.monotonic() > end:
                self.fail(f"timed out waiting for {what}")
            time.sleep(0.05)

    def assert_stopped(self, args, env=None):
        rc, _out, err = self.finish(self.start(args, env))
        self.assertNotEqual(rc, 0, err)
        self.assertIn("compare.py: stopped before any work", err)
        self.assertIn("python3 -B SpinalLean/plan/results/N2/compare.py", err)
        self.assertEqual(self.lines(self.calls_log), [], "work started")
        self.assertEqual(self.lines(self.sbt_log), [], "sbt ran")
        st = self.status()
        self.assertFalse(st["held"])
        self.assertEqual(st["waiting"], 0)

    def assert_four_locked_calls(self):
        calls = self.lines(self.sbt_log)
        self.assertEqual(len(calls), 4, calls)
        for c in calls:
            self.assertTrue(c["held"], c)
            self.assertEqual(c["owner"], c["pid"], c)   # with-lock.sh took it for this very call
        self.assertEqual(sorted(c["args"][1] for c in calls),
                         ["++2.12.18!", "++2.12.18!", "++2.13.14!", "++2.13.14!"])
        locked = [c for c in self.lines(self.calls_log) if c[1:3] == ["boom", "sbt"]]
        self.assertEqual(len(locked), 4)
        self.assertTrue(all(c[0] == str(self.root / "scripts/with-lock.sh") for c in locked))

    # ------------------------------------------------------------------ nested

    def test_nested_exec_stops(self):
        self.assert_stopped([str(self.root / "scripts/with-lock.sh"), "boom", *self.driver()])

    def test_nested_shell_child_stops(self):
        self.assert_stopped([str(self.root / "scripts/with-lock.sh"), "boom", "sh", "-c", '"$@"',
                             "sh", *self.driver()])

    def test_nested_without_variable_stops(self):
        # The owner record still names this process after env drops RVW_LOCKS_HELD.
        self.assert_stopped([str(self.root / "scripts/with-lock.sh"), "boom", "env",
                             "-u", "RVW_LOCKS_HELD", *self.driver()])

    def test_held_ancestor_without_descriptor_stops(self):
        # A Python holder whose child does not inherit the descriptor.
        code = ("import importlib.util, subprocess, sys\n"
                "s = importlib.util.spec_from_file_location('lock', 'scripts/lock.py')\n"
                "m = importlib.util.module_from_spec(s); s.loader.exec_module(m)\n"
                "with m.held('boom'):\n"
                "    sys.exit(subprocess.run(sys.argv[1:]).returncode)\n")
        self.assert_stopped([sys.executable, "-B", "-c", code, *self.driver()])

    # ------------------------------------------------------------------ ordinary

    def test_standalone_locks_each_call(self):
        rc, out, err = self.finish(self.start(self.driver()))
        self.assertEqual(rc, 0, err)
        self.assertEqual(out.count("matched all 0 manifests"), 2, out)
        self.assert_four_locked_calls()
        self.assertFalse(self.status()["held"])

    def test_standalone_waits_for_other_holder(self):
        gate = self.tmp / "release"
        holder = self.start([str(self.root / "scripts/with-lock.sh"), "boom", sys.executable, "-c",
                             f"import os, time\nwhile not os.path.exists({str(gate)!r}): time.sleep(0.05)"])
        self.until(lambda: self.status()["held"], "the holder")
        # A forged entry for the real lock file must not let it skip the wait.
        st = os.stat(self.locks / "boom.flock")
        env = dict(self.env, RVW_LOCKS_HELD=f"boom:{holder.pid}:0:{st.st_dev}:{st.st_ino}")
        p = self.start(self.driver(), env)
        self.until(lambda: self.status()["waiting"] == 1, "compare.py to queue")
        time.sleep(1.0)
        self.assertIsNone(p.poll(), "compare.py stopped while another job held the lock")
        self.assertEqual(self.lines(self.sbt_log), [], "sbt ran while another job held the lock")
        gate.touch()
        self.assertEqual(self.finish(holder)[0], 0)
        rc, _out, err = self.finish(p)
        self.assertEqual(rc, 0, err)
        self.assert_four_locked_calls()


def with_group(p, sig):
    try:
        os.killpg(p.pid, sig)
    except ProcessLookupError:
        pass


if __name__ == "__main__":
    if sys.argv[1:2] == ["--drive"]:
        drive(sys.argv[2])
    else:
        unittest.main()

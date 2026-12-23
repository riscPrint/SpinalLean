"""Check the legacy manifest format against the last implementation with ujson.

Run it standalone from the fork root, not under scripts/with-lock.sh:

    python3 -B SpinalLean/plan/results/N2/compare.py [REV]

It takes the boom lock itself for each of its four sbt runs. Python closes
inherited descriptors in its children, so a run inside an outer boom lock
would wait for itself. The script stops before any work in that case.
"""
from collections import Counter
from hashlib import sha256
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

BASE = "5708f48746ac44e031bd59672ffc87888b96ef7f"
HERE = Path(__file__).resolve().parent
ROOT = Path.cwd()
BACKEND = Path("SpinalLean/backend")
SRC = Path("core/src/main/scala/spinal/core/internals/lean")


def fixtures(dst, rev, scala, old=None):
    files = [BACKEND, "scripts/sbt", "scripts/lock.py", "scripts/with-lock.sh"]
    if subprocess.check_output(["git", "ls-tree", rev, str(SRC)]):
        files.append(SRC)
    dst.mkdir()
    with (dst / "sources.tar").open("wb") as out:
        subprocess.run(["git", "archive", rev, *files], stdout=out, check=True)
    subprocess.run(["tar", "-xf", "sources.tar"], cwd=dst, check=True)
    backend = dst / BACKEND
    suite = "testOnly spinallean.ByteSurvey spinallean.StrictnessSpec spinallean.ArtifactSpec"
    spec = backend / "src/test/scala/spinallean"
    # v1 records Scala call sites. Keep the two suites and their designs
    # fixed across revisions, including their line numbers and API calls.
    # Run current callers separately in the normal backend matrix.
    for filename in ("ArtifactSpec.scala", "StrictnessSpec.scala", "Designs.scala", "SequentialDesigns.scala"):
        path = spec / filename
        path.write_bytes(subprocess.check_output(["git", "show", f"{BASE}:{path.relative_to(dst)}"]))
    shutil.copy(HERE / "ByteSurvey.scala", spec)
    if old:
        shutil.copy(HERE / "OldSurvey.scala", spec)
        suite += " spinallean.OldSurvey"
        for d in old.glob("v1case*"):
            shutil.copytree(d, backend / "target/from-v1" / d.name)
    # A temporary directory inside a Git project can inherit a changing HEAD
    # in SpinalHDL's default Verilog header. Keep this input fixed for both builds.
    env = {key: value for key, value in os.environ.items() if not key.startswith("GIT_")}
    env.update(RVW_SPINAL_SOURCE="", GIT_CEILING_DIRECTORIES=str(dst.resolve()))
    subprocess.run([ROOT / "scripts/with-lock.sh", "boom", "sbt", "-batch", f"++{scala}!", suite],
                   cwd=backend, env=env, check=True)
    return backend / "target/lean-tests"


def records(folder):
    results = {}
    counts = Counter()
    for path in sorted(folder.glob("*/*.spinallean.json")):
        raw = path.read_bytes()
        obj = json.loads(raw)
        counts[obj["schema"], obj["status"]] += 1
        if obj["status"] == "GENERATED":
            for key in ("lean", "rtl"):
                artifact = obj[key]
                if sha256((path.parent / artifact["file"]).read_bytes()).hexdigest() != artifact["sha256"]:
                    raise SystemExit(f"Hash mismatch for {path}, {key}")
        results[path.relative_to(folder)] = raw
    if sum(p.parts[0].startswith("v1case") for p in results) != 40:
        raise SystemExit("Missing v1 fixture")
    if len(results) != 79:
        raise SystemExit(f"Expected the 79 historical manifests, found {len(results)}")
    print(counts)
    return results


def outer_lock():
    """Why this process is already inside a boom lock, or None.

    The checks use the lock module's validated descriptor test and the owner
    record of a busy lock. They can only stop the run. Every sbt call still
    takes the lock through with-lock.sh."""
    spec = importlib.util.spec_from_file_location("spinallean_lock", ROOT / "scripts/lock.py")
    lock = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(lock)
    env, _ = lock.child_env()
    if any(t.split(":")[0] == "boom" for t in env.get(lock.ENV, "").split(",")):
        return "it holds an inherited boom lock descriptor"
    paths = lock._Paths("boom")
    owner = lock._read_owner(paths) if lock._busy(paths) else None
    pid = owner.get("pid") if isinstance(owner, dict) else None
    if pid == os.getpid():
        return "the boom lock owner record names this process"
    if isinstance(pid, int) and pid in lock._ancestors():
        return f"the boom lock is held by its ancestor pid {pid}"
    return None


def main():
    why = outer_lock()
    if why:
        raise SystemExit(f"compare.py: stopped before any work because {why}. Its own with-lock.sh "
                         "calls would wait for that lock. Run it standalone from the fork root: "
                         "python3 -B SpinalLean/plan/results/N2/compare.py [REV]")
    requested = sys.argv[1] if len(sys.argv) > 1 else "HEAD"
    rev = subprocess.check_output(["git", "rev-parse", "--verify", "--end-of-options",
                                   requested + "^{commit}"], text=True).strip()
    for scala in ("2.13.14", "2.12.18"):
        with TemporaryDirectory() as tmp:
            old = fixtures(Path(tmp) / "base", BASE, scala)
            new = fixtures(Path(tmp) / "new", rev, scala, old)
            a, b = records(old), records(new)
            changed = sorted(str(p) for p in a.keys() | b.keys() if a.get(p) != b.get(p))
            if changed:
                raise SystemExit(f"Different manifests on Scala {scala}: {changed}")
            print(f"Scala {scala} matched all {len(a)} manifests and checked 40 failed regenerations.")


if __name__ == "__main__":
    main()

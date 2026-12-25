#!/usr/bin/env python3
"""Fast incremental developer runner for SpinalLean.

Combines two speedups for edit-test loops on Mac and Linux workstations:
1. Hot sbt build server (`sbtn` / `sbt --client`) so JVM startup, project load,
   and Zinc state stay warm in memory (~1-2 s incremental compile+launch).
2. Affected-only test and Lean package selection based on git diff and a
   dynamically scanned Scala/Lake dependency graph.

Usage:
  python3 scripts/spinallean_dev.py test                 # run only affected Scala specs & Lean packages
  python3 scripts/spinallean_dev.py test --base HEAD~1   # include changes since HEAD~1
  python3 scripts/spinallean_dev.py test --all           # run full backend suite + core Lean packages
  python3 scripts/spinallean_dev.py test --dry-run       # print selection without executing
  python3 scripts/spinallean_dev.py daemon status|start|stop
"""
from __future__ import annotations

import argparse
import json
import os
import platform
import re
import shlex
import shutil
import subprocess
import sys
import time
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Set, Tuple

BACKEND_REL = Path("SpinalLean/backend")
TEST_DIR_REL = BACKEND_REL / "src/test/scala/spinallean"
EMITTER_DIR_REL = Path("core/src/main/scala/spinal/core/internals/lean")
CORE_LEAN_PACKAGES = ("SpinalLean/rtl", "SpinalLean/plan/lean", "SpinalLean/checker")

# Focused core emitter modules -> affected ScalaTest specs (plus conservative fallback to ALL
# whenever Translator/LeanPrinter/SpinalLean/LeanModel/Dependencies/Support or unknown files change).
FOCUSED_EMITTER_SPECS: Dict[str, Set[str]] = {
    "Naming.scala": {
        "NamesSpec", "SuffixSpec", "ConstructSpec", "N5mSpec", "N5gSpec", "N5Spec", "ArtifactSpec",
    },
    "ManifestJson.scala": {
        "ArtifactSpec", "N2Spec", "N3Spec", "N3aSpec", "N4Spec", "N4bSpec", "N4cSpec",
        "N5Spec", "N5mSpec", "N5sSpec", "OptionsSpec", "ProvenanceSpec",
    },
    "ManifestWriter.scala": {
        "ArtifactSpec", "N2Spec", "N3Spec", "N3aSpec", "N4Spec", "N4bSpec", "N4cSpec",
        "N5Spec", "N5mSpec", "N5sSpec", "OptionsSpec",
    },
    "NativeManifest.scala": {
        "N5Spec", "N5mSpec", "N5sSpec", "N5gSpec", "ArtifactSpec", "OptionsSpec",
    },
    "NativeOutputs.scala": {
        "N5sSpec", "N5Spec", "N5mSpec", "N5gSpec", "N4cSpec",
    },
    "NativeSnapshot.scala": {
        "N5gSpec", "N5mSpec", "N5Spec", "N5sSpec", "NamesSpec",
    },
    "NativeStandalone.scala": {
        "N5Spec", "N5gSpec", "N5mSpec", "N5sSpec", "N4cSpec", "PhaseTraceSpec",
    },
    "Provenance.scala": {
        "ProvenanceSpec", "NamesSpec", "N5mSpec", "SwitchSpec",
    },
    "Memory.scala": {
        "MEM1Spec", "QA2Spec", "ConstructSpec", "StrictnessSpec",
    },
    "Clocking.scala": {
        "QA3Spec", "QA4Spec", "SequentialProofSpec", "ConstructSpec", "SLA6Spec", "StrictnessSpec",
    },
}

RELEASE_ONLY_EXCLUDED_SPECS = {"N5Spec", "N6Spec"}


def repo_root(start: Optional[Path] = None) -> Path:
    base = (start or Path(__file__).resolve().parent.parent).resolve()
    try:
        out = subprocess.check_output(
            ["git", "-C", str(base), "rev-parse", "--show-toplevel"],
            stderr=subprocess.DEVNULL,
            text=True,
        ).strip()
        if out:
            return Path(out).resolve()
    except (subprocess.CalledProcessError, FileNotFoundError):
        pass
    return base


def scan_backend_test_graph(root: Path) -> Tuple[Set[str], Dict[str, Set[str]]]:
    """Scan `SpinalLean/backend/src/test/scala/spinallean/*.scala`.

    Returns:
      all_specs: set of spec names (e.g. 'ConstructSpec')
      helper_to_specs: map from helper filename (e.g. 'Equivalence.scala') to the
        transitive set of spec names that reference it.
    """
    test_dir = root / TEST_DIR_REL
    if not test_dir.is_dir():
        return set(), {}

    texts: Dict[str, str] = {}
    specs: Set[str] = set()
    helpers: List[str] = []
    for path in sorted(test_dir.glob("*.scala")):
        name = path.name
        texts[name] = path.read_text(encoding="utf-8", errors="replace")
        if name.endswith("Spec.scala"):
            specs.add(name[:-6])
        else:
            helpers.append(name)

    # Direct reverse edges: symbol(file) -> files mentioning that word.
    direct: Dict[str, Set[str]] = {h: set() for h in helpers}
    for h in helpers:
        stem = h[:-6]
        pat = re.compile(rf"\b{re.escape(stem)}\b")
        for other_name, txt in texts.items():
            if other_name != h and pat.search(txt):
                direct[h].add(other_name)

    # Transitive closure to specs.
    helper_to_specs: Dict[str, Set[str]] = {}
    for h in helpers:
        visited: Set[str] = {h}
        stack = list(direct[h])
        affected: Set[str] = set()
        while stack:
            cur = stack.pop()
            if cur in visited:
                continue
            visited.add(cur)
            if cur.endswith("Spec.scala"):
                affected.add(cur[:-6])
            elif cur in direct:
                stack.extend(direct[cur] - visited)
        helper_to_specs[h] = affected

    return specs, helper_to_specs


def scan_lean_packages(root: Path) -> Tuple[Dict[str, Path], Dict[str, Set[str]]]:
    """Discover Lean packages (`lakefile.toml`) under `SpinalLean/` and their reverse path deps."""
    sl_dir = root / "SpinalLean"
    pkgs: Dict[str, Path] = {}
    if not sl_dir.is_dir():
        return pkgs, {}

    for lf in sorted(sl_dir.rglob("lakefile.toml")):
        if ".lake" in lf.parts:
            continue
        pkg_dir = lf.parent
        rel = pkg_dir.relative_to(root).as_posix()
        pkgs[rel] = pkg_dir

    rev_deps: Dict[str, Set[str]] = {k: set() for k in pkgs}
    path_re = re.compile(r'^\s*path\s*=\s*"([^"]+)"', re.MULTILINE)
    for rel, pkg_dir in pkgs.items():
        txt = (pkg_dir / "lakefile.toml").read_text(encoding="utf-8", errors="replace")
        for m in path_re.finditer(txt):
            dep_dir = (pkg_dir / m.group(1)).resolve()
            try:
                dep_rel = dep_dir.relative_to(root).as_posix()
            except ValueError:
                continue
            if dep_rel in rev_deps:
                rev_deps[dep_rel].add(rel)

    return pkgs, rev_deps


def changed_files(root: Path, base_ref: Optional[str]) -> List[str]:
    """Return sorted repo-relative paths of changed/untracked files."""
    found: Set[str] = set()

    def run_git(args: List[str]) -> List[str]:
        out = subprocess.check_output(
            ["git", "-C", str(root)] + args, text=True, stderr=subprocess.PIPE
        )
        return [line.strip() for line in out.splitlines() if line.strip()]

    if base_ref:
        found.update(run_git(["diff", "--name-only", f"{base_ref}...HEAD"]))
    found.update(run_git(["diff", "--name-only"]))
    found.update(run_git(["diff", "--cached", "--name-only"]))
    found.update(run_git(["ls-files", "--others", "--exclude-standard"]))
    return sorted(found)


def select_targets(
    root: Path,
    files: Iterable[str],
    run_all: bool = False,
    spinal_source_set: Optional[bool] = None,
) -> Dict[str, object]:
    """Compute affected Scala specs and Lean packages with human-readable reasons."""
    if spinal_source_set is None:
        spinal_source_set = bool(os.environ.get("RVW_SPINAL_SOURCE", "").strip())

    all_specs, helper_to_specs = scan_backend_test_graph(root)
    pkgs, rev_deps = scan_lean_packages(root)
    eligible_specs = (
        set(all_specs) if spinal_source_set else (all_specs - RELEASE_ONLY_EXCLUDED_SPECS)
    )

    if run_all:
        core_pkgs = [p for p in CORE_LEAN_PACKAGES if p in pkgs]
        return {
            "mode": "all",
            "scala_all": True,
            "scala_specs": sorted(eligible_specs),
            "lean_packages": core_pkgs,
            "reasons": ["--all requested"],
        }

    scala_all = False
    selected_specs: Set[str] = set()
    selected_lean: Set[str] = set()
    reasons: List[str] = []

    test_prefix = TEST_DIR_REL.as_posix() + "/"
    emitter_prefix = EMITTER_DIR_REL.as_posix() + "/"
    backend_prefix = BACKEND_REL.as_posix() + "/"

    for f in files:
        norm = Path(f).as_posix()
        # 1. Scala backend test files
        if norm.startswith(test_prefix) and norm.endswith(".scala"):
            name = Path(norm).name
            if name.endswith("Spec.scala"):
                spec = name[:-6]
                selected_specs.add(spec)
                reasons.append(f"{norm} -> {spec}")
            elif name in helper_to_specs:
                deps = helper_to_specs[name]
                selected_specs.update(deps)
                reasons.append(f"{norm} -> {len(deps)} dependent specs")
            else:
                scala_all = True
                reasons.append(f"{norm} -> all backend specs (unmapped test helper)")
            continue

        # 2. Core Lean emitter files
        if norm.startswith(emitter_prefix) and norm.endswith(".scala"):
            name = Path(norm).name
            if name in FOCUSED_EMITTER_SPECS:
                deps = FOCUSED_EMITTER_SPECS[name]
                selected_specs.update(deps)
                reasons.append(f"{norm} -> {len(deps)} focused emitter specs")
            else:
                scala_all = True
                reasons.append(f"{norm} -> all backend specs (core emitter)")
            continue

        # 3. Other backend build/main files
        if norm.startswith(backend_prefix) and (
            norm.endswith(".sbt")
            or "/project/" in norm
            or "/src/main/" in norm
            or norm.endswith("build.properties")
        ):
            scala_all = True
            reasons.append(f"{norm} -> all backend specs (backend build/main)")
            continue

        # 4. Lean packages (longest matching prefix)
        matched_pkg = None
        for pkg_rel in sorted(pkgs.keys(), key=len, reverse=True):
            if norm == pkg_rel or norm.startswith(pkg_rel + "/"):
                matched_pkg = pkg_rel
                break
        if matched_pkg and (
            norm.endswith(".lean")
            or norm.endswith("lakefile.toml")
            or norm.endswith("lean-toolchain")
            or norm.endswith("lake-manifest.json")
        ):
            # Include package and transitive reverse dependents
            stack = [matched_pkg]
            seen: Set[str] = set()
            while stack:
                cur = stack.pop()
                if cur in seen:
                    continue
                seen.add(cur)
                selected_lean.add(cur)
                stack.extend(rev_deps.get(cur, set()) - seen)
            reasons.append(f"{norm} -> lake build {', '.join(sorted(seen))}")

    if scala_all:
        final_specs = sorted(eligible_specs)
    else:
        final_specs = sorted(s for s in selected_specs if s in eligible_specs)

    return {
        "mode": "affected",
        "scala_all": scala_all,
        "scala_specs": final_specs,
        "lean_packages": sorted(selected_lean),
        "reasons": reasons,
    }


def find_sbtn() -> Optional[str]:
    direct = shutil.which("sbtn")
    if direct:
        return direct
    sbt_home = os.environ.get("SBT_HOME", "").strip()
    candidates: List[Path] = []
    if sbt_home:
        candidates.append(Path(sbt_home) / "bin")
    sbt_bin = shutil.which("sbt")
    if sbt_bin:
        candidates.append(Path(sbt_bin).resolve().parent)

    sys_name = platform.system().lower()
    mach = platform.machine().lower()
    if sys_name == "darwin":
        names = ["sbtn-universal-apple-darwin", "sbtn"]
    elif sys_name == "linux" and mach in ("x86_64", "amd64"):
        names = ["sbtn-x86_64-pc-linux", "sbtn"]
    elif sys_name == "linux" and mach in ("aarch64", "arm64"):
        names = ["sbtn-aarch64-pc-linux", "sbtn"]
    else:
        names = ["sbtn"]

    for d in candidates:
        for n in names:
            p = d / n
            if p.is_file() and os.access(p, os.X_OK):
                return str(p)
    return None


def daemon_env(base_env: Optional[Dict[str, str]] = None) -> Dict[str, str]:
    """Return environment suitable for persistent sbt server (`sbtn` / `sbt --client`)."""
    env = dict(os.environ if base_env is None else base_env)
    opts = env.get("SBT_OPTS", "")
    if opts:
        tokens = [
            t
            for t in shlex.split(opts)
            if t != "-Dsbt.server.autostart=false"
        ]
        env["SBT_OPTS"] = " ".join(tokens)
    return env


def active_json_path(root: Path) -> Path:
    return root / BACKEND_REL / "project/target/active.json"


def daemon_status(root: Path) -> Tuple[bool, str]:
    aj = active_json_path(root)
    if not aj.is_file():
        return False, "stopped (no project/target/active.json)"
    try:
        data = json.loads(aj.read_text(encoding="utf-8"))
    except Exception as exc:
        return False, f"stale active.json ({exc})"
    uri = data.get("uri", "")
    sock_path = uri[len("local://") :] if uri.startswith("local://") else ""
    if sock_path and not os.path.exists(sock_path):
        return False, f"stopped (socket missing: {sock_path})"
    return True, f"running ({uri})"


def run_sbt_command(
    root: Path,
    sbt_cmd: str,
    use_daemon: bool,
    extra_concurrency: Optional[int] = None,
) -> int:
    backend_dir = root / BACKEND_REL
    cmds: List[str] = []
    if extra_concurrency and extra_concurrency > 0:
        cmds.append(f"set Global / concurrentRestrictions += Tags.limitAll({extra_concurrency})")
    cmds.append(sbt_cmd)

    if use_daemon:
        sbtn = find_sbtn()
        env = daemon_env()
        if sbtn:
            # sbtn auto-starts and reuses the persistent sbt server for backend_dir.
            proc = subprocess.run([sbtn] + cmds, cwd=str(backend_dir), env=env)
            return proc.returncode
        proc = subprocess.run(["sbt", "--client"] + cmds, cwd=str(backend_dir), env=env)
        return proc.returncode

    proc = subprocess.run(["sbt", "-batch"] + cmds, cwd=str(backend_dir))
    return proc.returncode


def cmd_daemon(args: argparse.Namespace, root: Path) -> int:
    action = args.action
    if action == "status":
        alive, msg = daemon_status(root)
        print(f"sbt daemon: {msg}")
        return 0 if alive else 1
    if action == "start":
        alive, msg = daemon_status(root)
        if alive:
            print(f"sbt daemon already {msg}")
            return 0
        t0 = time.monotonic()
        # `compile` warms the server and project model in one shot.
        rc = run_sbt_command(root, "Test/compile", use_daemon=True)
        dt = time.monotonic() - t0
        print(f"sbt daemon start + Test/compile: rc={rc} ({dt:.1f}s)")
        return rc
    if action == "stop":
        alive, msg = daemon_status(root)
        if not alive:
            print(f"sbt daemon already {msg}")
            return 0
        rc = run_sbt_command(root, "shutdown", use_daemon=True)
        print(f"sbt daemon shutdown: rc={rc}")
        return rc
    return 2


def cmd_test(args: argparse.Namespace, root: Path) -> int:
    files = [] if args.all else changed_files(root, args.base)
    plan = select_targets(root, files, run_all=args.all)

    scala_specs: List[str] = plan["scala_specs"]  # type: ignore[assignment]
    lean_pkgs: List[str] = plan["lean_packages"]  # type: ignore[assignment]
    reasons: List[str] = plan["reasons"]  # type: ignore[assignment]

    if args.no_scala:
        scala_specs = []
    if args.no_lean:
        lean_pkgs = []

    if args.dry_run:
        print(json.dumps({
            "changed_files": files,
            "mode": plan["mode"],
            "scala_all": plan["scala_all"],
            "scala_specs": scala_specs,
            "lean_packages": lean_pkgs,
            "reasons": reasons,
            "sbtn": find_sbtn(),
            "daemon": not args.no_daemon,
        }, indent=2))
        return 0

    if not scala_specs and not lean_pkgs:
        print("No affected Scala specs or Lean packages found. Pass --all or --base <ref>.")
        return 0

    for r in reasons[:12]:
        print(f"  [select] {r}")
    if len(reasons) > 12:
        print(f"  [select] ... and {len(reasons) - 12} more")

    t_start = time.monotonic()
    scala_s = 0.0
    lean_s = 0.0

    if scala_specs:
        if plan["scala_all"]:
            sbt_cmd = "test"
            label = f"all ({len(scala_specs)} specs)"
        else:
            fq = " ".join(f"spinallean.{s}" for s in scala_specs)
            sbt_cmd = f"testOnly {fq}"
            label = ", ".join(scala_specs)
        mode_tag = "hot-daemon" if not args.no_daemon else "batch"
        print(f"[scala/{mode_tag}] running {label}")
        t0 = time.monotonic()
        rc = run_sbt_command(
            root,
            sbt_cmd,
            use_daemon=not args.no_daemon,
            extra_concurrency=args.concurrency,
        )
        scala_s = time.monotonic() - t0
        if rc != 0:
            print(f"[scala] FAILED rc={rc} ({scala_s:.1f}s)")
            return rc
        print(f"[scala] PASS ({scala_s:.1f}s)")

    if lean_pkgs:
        t0 = time.monotonic()
        for pkg in lean_pkgs:
            print(f"[lean] lake build in {pkg}")
            proc = subprocess.run(["lake", "build"], cwd=str(root / pkg))
            if proc.returncode != 0:
                print(f"[lean] FAILED in {pkg} rc={proc.returncode}")
                return proc.returncode
        lean_s = time.monotonic() - t0
        print(f"[lean] PASS ({lean_s:.1f}s)")

    total_s = time.monotonic() - t_start
    print(f"[done] scala={scala_s:.1f}s lean={lean_s:.1f}s total={total_s:.1f}s")
    return 0


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Fast incremental SpinalLean dev runner")
    sub = parser.add_subparsers(dest="command", required=True)

    p_test = sub.add_parser("test", help="Run affected (or all) Scala specs and Lean packages")
    p_test.add_argument("--base", default=None, help="Git base ref (e.g. HEAD~1 or origin/spinallean)")
    p_test.add_argument("--all", action="store_true", help="Run full backend suite and core Lean packages")
    p_test.add_argument("--dry-run", action="store_true", help="Print selected targets without running")
    p_test.add_argument("--no-daemon", action="store_true", help="Use cold sbt -batch instead of hot sbt server")
    p_test.add_argument("--no-scala", action="store_true", help="Skip Scala backend tests")
    p_test.add_argument("--no-lean", action="store_true", help="Skip Lean lake builds")
    p_test.add_argument("--concurrency", type=int, default=None, help="Optional sbt Tags.limitAll cap")

    p_daemon = sub.add_parser("daemon", help="Manage the hot sbt build server")
    p_daemon.add_argument("action", choices=["start", "status", "stop"])

    args = parser.parse_args(argv)
    root = repo_root()
    if args.command == "daemon":
        return cmd_daemon(args, root)
    if args.command == "test":
        return cmd_test(args, root)
    return 2


if __name__ == "__main__":
    raise SystemExit(main())

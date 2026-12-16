"""Read the contribution contracts. Never execute commands from a work package."""
import argparse
import json
import re
import subprocess
from dataclasses import asdict, dataclass
from pathlib import Path
from graphlib import TopologicalSorter

ROOT = Path(__file__).resolve().parents[1]
PLAN = ROOT / "SpinalLean/plan"
SRC = "core/src/main/scala/spinal/core/internals/lean/"
TEST = "SpinalLean/backend/src/test/scala/spinallean/"
LIB = "lib/src/main/scala/spinal/lib/misc/lean/riscv/"
SUITES = {"unit", "emit", "native", "spec", "lib", "bind", "sim", "lean", "rtl"}


@dataclass(frozen=True)
class Task:
    id: str
    needs: list[str]
    write: list[str]
    suite: str
    goal: str
    fault: str


def require(condition, error):
    if not condition:
        raise ValueError(error)


def expand(token):
    if token in {"@planner", "@plannerTests"}:
        return "scripts/" + ("test_" if token == "@plannerTests" else "") + "spinallean_tasks.py"
    if token in {"@SpinalLean", "@Support", "@LeanModel", "@Clocking", "@Translator"}:
        return SRC + token[1:] + ".scala"
    for prefix, target in (("@tests/", TEST), ("@src/", SRC), ("@lib/", LIB),
                           ("core/", "core/"), ("lib/", "lib/"), ("", "SpinalLean/")):
        if token.startswith(prefix):
            suffix = token[len(prefix):]
            require(all(re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9._-]*", part)
                        for part in suffix.removesuffix("/").split("/")), f"bad path {token}")
            return target + suffix


def read_rows(doc):
    for line in doc.splitlines():
        line = line.strip()
        if not line.startswith("|") or line.startswith(("| ID |", "|---")):
            continue
        fields = [s.strip() for s in line[1:-1].split("|")]
        require(line.endswith("|") and len(fields) == 6 and all(fields), f"invalid row {line}")
        key, deps, paths, suite, goal, fault = fields
        require(re.fullmatch(r"[A-Z][A-Za-z0-9-]*", key) and suite in SUITES, f"invalid task {key}")
        write = [expand(p) for p in paths.split()]
        write.append(f"SpinalLean/plan/results/{key}/")
        if "@Support" in paths.split():
            write.extend(["SpinalLean/backend/inventory.tsv", TEST + "ConstructSpec.scala",
                          TEST + "Coverage.scala"])
        if suite in {"emit", "native", "unit"}:
            write.append(TEST + key + "Spec.scala")
        if suite == "lib":
            write.append(LIB.replace("/main/", "/test/") + key + "Spec.scala")
        yield Task(key, [] if deps == "-" else deps.split(), write, suite, goal, fault)


def graph(rows):
    tasks = {}
    for row in rows:
        require(row.id not in tasks, f"duplicate task {row.id}")
        tasks[row.id] = row
    require(tasks, "no tasks")
    for row in tasks.values():
        require(set(row.needs) <= tasks.keys(), f"missing dependency for {row.id}")
    list(TopologicalSorter({t.id: t.needs for t in tasks.values()}).static_order())
    return tasks


def inventory(lines, tasks):
    require(lines[0].split("\t") == ["kind", "class", "gate", "disposition", "task"], "inventory header")
    classes = set()
    for line in lines[1:]:
        kind, name, gate, state, key = line.split("\t")
        require(name.startswith("spinal.core.") and name not in classes and kind in {"E", "S", "ES"}
                and key in tasks and ((gate == "listed" and state == "gated")
                or (gate == "other" and state in {"signal", "gap", "investigate"})), f"inventory row {line}")
        classes.add(name)
    require(classes, "empty inventory")
    return len(classes)


def validate_done(done, tasks, root=ROOT):
    require(isinstance(done, dict) and done.keys() <= tasks.keys(), "unknown completion")
    for key, item in done.items():
        require(set(tasks[key].needs) <= done.keys(), f"open prerequisite for {key}")
        require(isinstance(item, dict) and item.keys() == {"reviewer", "commit"}
                and isinstance(item["reviewer"], str) and item["reviewer"].strip()
                and re.fullmatch("[0-9a-f]{40}", str(item["commit"])), f"invalid review for {key}")
        result = root / f"SpinalLean/plan/results/{key}/review.md"
        require(result.is_file() and result.resolve().is_relative_to(root) and result.read_text().strip(),
                f"missing evidence for {key}")


def overlap(a, b):
    return any(x == y or x.startswith(y.rstrip("/") + "/") or y.startswith(x.rstrip("/") + "/")
               for x in a.write for y in b.write)


def batch(ready):
    chosen = []
    for task in ready:
        if not any(overlap(task, other) for other in chosen):
            chosen.append(task)
    return chosen


def outside(task, paths):
    return sorted(name for name in paths if not any(
        name == area or (area.endswith("/") and name.startswith(area)) for area in task.write))


def changed(base):
    require(base and re.fullmatch("[0-9a-f]{7,40}", base), "scope requires --base COMMIT_SHA")
    def git(*args):
        data = subprocess.check_output(["git", *args], cwd=ROOT)
        return {p.decode("utf-8", "surrogateescape") for p in data.split(b"\0") if p}

    # Treat renames as two changes so moves out of scope are caught.
    return (git("diff", "--no-renames", "--name-only", "-z", base, "--") |
            git("ls-files", "-z", "--others", "--exclude-standard"))


def load():
    docs = [PLAN / name for name in ("compiler.md", "verification.md")]
    tasks = graph(row for doc in docs for row in read_rows(doc.read_text()))
    count = inventory((PLAN.parent / "backend/inventory.tsv").read_text().splitlines(), tasks)
    done = json.loads((PLAN / "completed.json").read_text())
    validate_done(done, tasks)
    return tasks, done, count


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["check", "ready", "batch", "show", "json", "scope"])
    parser.add_argument("id", nargs="?")
    parser.add_argument("--base", help="base commit SHA for scope")
    args = parser.parse_args()
    tasks, done, count = load()
    ready = [t for t in tasks.values() if t.id not in done and set(t.needs) <= done.keys()]
    if args.action == "scope":
        if args.id not in tasks or not args.base:
            parser.error("scope requires a known ID and --base COMMIT_SHA")
        extra = outside(tasks[args.id], changed(args.base))
        if extra:
            raise SystemExit("Outside declared paths:\n" + "\n".join(extra))
        print("All detected changes fall within declared paths.")
    elif args.action == "check":
        print(f"{len(tasks)} tasks, {len(done)} closed, {len(ready)} ready, "
              f"{len(batch(ready))} in one disjoint batch, {count} inventory entries")
    elif args.action in {"ready", "batch"}:
        for task in (ready if args.action == "ready" else batch(ready)):
            print(task.id, task.suite, task.goal)
    else:
        if args.action == "show" and args.id not in tasks:
            parser.error("show requires a known task ID")
        def describe(t):
            return dict(asdict(t), closed=done.get(t.id), waiting=sorted(set(t.needs) - done.keys()),
                        conflicts=[other.id for other in ready if t != other and overlap(t, other)])
        print(json.dumps(describe(tasks[args.id]) if args.action == "show" else
                         [describe(t) for t in tasks.values()], indent=2))


if __name__ == "__main__":
    main()

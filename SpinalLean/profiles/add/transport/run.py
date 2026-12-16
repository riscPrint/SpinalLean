"""Check the local Lean results against the whole P5a model inventory."""

from collections import Counter
import os
from pathlib import Path
import subprocess
import sys

HERE = Path(__file__).resolve().parent
IMPORT = HERE.parent / "import"
BASE = IMPORT / ".build/base/dump"
LIST = IMPORT / "evidence/changes-model.txt"
LABEL = {"different": "CHECKED", "only-A": "REBUILT", "only-B": "TARGET"}
FOUNDATIONS = {"propext", "Classical.choice", "Quot.sound"}


def inventory(rows):
    expected = {}
    for row in rows:
        tag, kind, name = row.split()
        if tag not in LABEL or kind not in ("def", "theorem") or name in expected:
            raise ValueError(f"unexpected P5a entry {row}")
        expected[name] = tag, kind
    counts = Counter(tag for tag, _ in expected.values())
    if counts != {"different": 710, "only-A": 4, "only-B": 13}:
        raise ValueError(f"wrong P5a inventory {counts}")
    return expected


def proof_gaps(log):
    gaps = {}
    for line in log.splitlines():
        if not line.startswith("  NOT SHOWN "):
            continue
        if not line.startswith("  NOT SHOWN def "):
            raise ValueError(line)
        name, reason = line.removeprefix("  NOT SHOWN def ").split(": ", 1)
        if name in gaps:
            raise ValueError(f"duplicate diagnostic for {name}")
        if reason == "no bounded rfl proof":
            gaps[name] = "NO_PROOF"
        elif reason == "per-declaration kernel timeout":
            gaps[name] = "TIMEOUT"
        elif reason == "(kernel) application type mismatch":
            gaps[name] = "TYPE_MISMATCH"
        elif reason.startswith("the target has no constant "):
            gaps[name] = "ABSENT:" + reason.split()[-1]
        else:
            # Never demote an inventory error or unexpected diagnostic.
            raise ValueError(line)
    return gaps


def account(expected, allowed, code, log):
    if code != 0:
        raise ValueError(f"Lean exited with status {code}")
    if any(s in log for s in ("maximum recursion depth", "error:", "warning:", "panic")):
        raise ValueError("Lean reported an error")
    results = {}
    for line in log.splitlines():
        if not line.startswith(("CHECKED ", "REBUILT ", "TARGET ", "OPEN ")):
            continue
        status, kind, name, *rest = line.split()
        if name not in expected or name in results or expected[name][1] != kind:
            raise ValueError(f"unexpected result for {name}")
        tag = expected[name][0]
        if status == "OPEN":
            if (tag, kind) != ("different", "def") or rest:
                raise ValueError(f"unexpected open entry {name}")
        elif status != LABEL[tag] or (status == "TARGET" and rest):
            raise ValueError(f"wrong result type for {name}")
        axioms = rest[0].split(",") if rest else []
        if len(rest) > 1 or not set(axioms) <= allowed:
            raise ValueError(f"unexpected dependencies for {name}")
        results[name] = status, axioms
    missing = expected.keys() - results.keys()
    if missing:
        raise ValueError(f"missing result for {min(missing)}")
    unresolved = {n for n, (status, _) in results.items() if status == "OPEN"}
    if unresolved != proof_gaps(log).keys():
        raise ValueError("diagnostics and open proofs disagree")
    if log.splitlines()[-1:] != [f"P5T FINISHED {int(bool(unresolved))}"]:
        raise ValueError("incomplete or inconsistent Lean log")
    return results


def controls(expected, allowed, log):
    def reject(reason, code, changed):
        try:
            account(expected, allowed, code, changed)
        except ValueError as error:
            if reason not in str(error):
                raise
            print(f"REJECTED {error}")
        else:
            raise ValueError(f"accepted fault: {reason}")

    first = next(line for line in log.splitlines() if line.startswith("CHECKED def "))
    reject("missing result", 0, log.replace(first + "\n", "", 1))
    reject("unexpected result", 0, first + "\n" + log)
    reject("Lean reported an error", 0, "maximum recursion depth has been reached\n" + log)
    reject("inconsistent", 0, log.rsplit("P5T FINISHED", 1)[0])
    reject("status 124", 124, log)
    reject("dependencies", 0, log.replace(first, " ".join(first.split()[:3]) + " sorryAx", 1))


def work(rows, lines):
    if lines[:1] != ["task\tname"]:
        raise ValueError("missing work table header")
    assigned = set()
    for line in lines[1:]:
        task, name = line.split("\t")
        if not task.startswith("P5t") or not task[3:].isalpha() or name in assigned:
            raise ValueError(f"invalid work entry for {name}")
        assigned.add(name)
    if assigned != {name for name, (status, _) in rows.items() if status == "OPEN"}:
        raise ValueError("work does not cover exactly the open definitions")


def report(rows, expected, log):
    gaps = proof_gaps(log)
    out = ["tag\tkind\tname\tresult\tdependencies_or_gap"]
    for name, (tag, kind) in expected.items():
        status, axioms = rows[name]
        detail = gaps.get(name) or ",".join(axioms) or "-"
        out.append("\t".join((tag, kind, name, status, detail)))
    return "\n".join(out) + "\n"


def verify_names():
    # The target gives the four decoder array-size proofs new suffixes.
    # Check the complete statement dumps, ignoring only the name.
    def helpers(path):
        prefix = "theorem LeanRV64D.Functions.encdec_backwards._proof_"
        return {s.split()[1].rsplit("_", 1)[1]: s.split(" ", 2)[2].strip()
                for s in path.read_text().split("\n\n") if s.startswith(prefix)}

    before = helpers(BASE / "model.txt")
    after = helpers(IMPORT / ".build/target/dump/model.txt")
    if set(before) != {"1", "2", "3", "4"} or set(before) != set(after):
        raise ValueError("changed decoder helper set")
    for key, body in before.items():
        if after[str(5 - int(key))] != body:
            raise ValueError(f"statement changed for decoder helper {key}")


def main():
    verify_names()
    expected = inventory(LIST.read_text().splitlines())
    external = {s.split()[1] for s in (BASE / "model.txt").read_text().splitlines()
                if s.startswith("axiom ")}
    if len(external) != 73:
        raise ValueError("unexpected number of model axioms")
    allowed = external | FOUNDATIONS
    env = dict(os.environ, P5T_BASE=str(BASE), P5T_CHANGES=str(LIST))
    result = subprocess.run(
        ["lean", "-s131072", "-DwarningAsError=true", str(HERE / "Check.lean")],
        env=env, timeout=600, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
    )
    try:
        rows = account(expected, allowed, result.returncode, result.stdout)
    except ValueError:
        print(result.stdout, end="")
        raise
    controls(expected, allowed, result.stdout)
    work(rows, (HERE / "work.tsv").read_text().splitlines())
    evidence = report(rows, expected, result.stdout)
    actual = IMPORT / ".build/transport.tsv"
    actual.write_text(evidence)
    if evidence != (HERE / "results.tsv").read_text():
        raise ValueError(f"review the changed evidence in {actual}")
    counts = Counter(status for status, _ in rows.values())
    print(f"ACCOUNTED {len(rows)} entries: {dict(counts)}")
    if counts["OPEN"]:
        print("UNKNOWN: local proofs remain open")
        return 2
    print("All local model checks succeeded. Toolchain equivalence remains outside this result.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (ValueError, subprocess.TimeoutExpired) as error:
        sys.exit(f"UNKNOWN: {error}")

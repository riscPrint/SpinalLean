"""Run the P5e checkers on one fresh set of exports. Use the target toolchain PATH."""
from contextlib import redirect_stdout
from io import StringIO
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import time

FOUNDATIONS = ["propext", "Classical.choice", "Quot.sound"]
HIDDEN = "SpinalLean.Add.Open.LeanRV64D.Functions.execute_F_BIN_RM_TYPE_H"
F1_ERROR = ('Error: export file declares unpermitted axiom "riscv_f16Add"\n\n'
            'run with `-h` or `--help` for help\n')


def leak(axiom):
    return [f"FAIL EXTERNAL_AXIOM: {root} depends on axiom {axiom}"
            for root in ("SpinalLean.Add.Open.LeanRV64D.Functions.execute", "SpinalLean.P5j.open_word")]


# Replay.lean reports each failure, then the distinct codes in order of first occurrence.
FAILURES = {
    "open-hidden": ["FAIL LINK_IN_OPEN_EXPORT: riscv_f16Add", *leak("riscv_f16Add")],
    "open-axiom": [*leak(HIDDEN),
                   "FAIL EXTRA: LeanRV64D.f_bin_rm_op_H.casesOn is in the export but no root needs it",
                   "FAIL EXTRA: LeanRV64D.Functions.execute_F_BIN_RM_TYPE_H.match_1 is in the export but no root needs it"],
    "link-changed": ["FAIL STATEMENT: SpinalLean.P5j.original_word does not have the required statement"],
}


def run(name, cmd, expected=0, limit=None):
    log = Path(name + ".log")
    start = time.monotonic()
    with log.open("wb") as stream:
        try:
            result = subprocess.run(cmd, stdout=stream, stderr=subprocess.STDOUT, timeout=limit)
        except subprocess.TimeoutExpired:
            # subprocess.run has killed and reaped this child. A child exit of 142 is not a timer.
            with Path("statuses.log").open("a") as status:
                print(f"{name}: timed out after {limit} s", file=status)
            sys.exit(2)
    elapsed = int(time.monotonic() - start)
    with Path("statuses.log").open("a") as status:
        print(f"{name}: exit {result.returncode} after {elapsed} s", file=status)
    if name.startswith("nanoda-"):
        print(f"nanoda {name[7:]}.ndjson: exit {result.returncode} after {elapsed} s")
    report = log.read_text()
    if result.returncode != expected:
        sys.exit(f"FAIL: {name} expected exit {expected}, got {result.returncode}\n{report}")
    return report


def replay(name, deps):
    mode = name.split("-")[0]
    failures = FAILURES.get(name, [])
    inputs = [name + ".ndjson"]
    if mode == "link":
        inputs.append("open.ndjson")
    cmd = ["replay/.lake/build/bin/replay", mode, *inputs, "required.ndjson",
           "../execute.txt", "../decode.txt", deps + "-replay.txt"]
    report = run(name, cmd, int(bool(failures)))
    lines = report.splitlines()
    # P5u supersedes both link exports. The changed-link transcript comes
    # from d0d36637ebe6409abbfefdc9a9bc3b70, art/full/target/link-changed.log.
    record = "P5u" if name == "link" else "P5e"
    expected = Path(__file__).resolve().parents[3] / "plan/results" / record / "evidence" / (name + ".txt")
    if name == "link-changed":
        expected = Path(__file__).with_name("expected-link-changed.txt")
    if report != expected.read_text():
        sys.exit(f"FAIL: unexpected replay report for {name}, expected {expected}")
    codes = dict.fromkeys(line.split(":")[0][5:] for line in failures)
    verdict = f"REJECTED {mode}: [{', '.join(codes)}]" if failures else f"ACCEPTED {mode}"
    count = re.fullmatch(rf"read {mode} export: ([1-9][0-9]*) declarations", lines[0]) if lines else None
    if (not count or lines[-1] != verdict
            or any(not line.startswith(("read ", "OK ", "FAIL ")) for line in lines[:-1])
            or sorted(line for line in lines if line.startswith("FAIL ")) != sorted(failures)):
        sys.exit(f"FAIL: unexpected replay report for {name}\n" + "\n".join(lines))
    if mode == "open" and lines.count(
            "OK SpinalLean.P5j.open_word has exactly the required statement for all 73 inputs") != 1:
        sys.exit(f"FAIL: {name} missing open_word statement check")
    if name == "link" and lines.count("OK SpinalLean.P5j.original_word is Composes ext_decode execute selected") != 1:
        sys.exit("FAIL: missing original_word statement check")
    print(verdict)
    return count[1]


def leanchecker(name):
    report = run("leanchecker-" + name, ["leanchecker", "--from-export", name + ".ndjson"])
    if report != "Lean default kernel accepts the solution\n":
        sys.exit(f"FAIL: unexpected leanchecker report for {name}\n{report}")
    print(report, end="")


def nanoda(name, count=None):
    config = Path(f"nanoda-{name}.json")
    permitted = FOUNDATIONS.copy()
    limit = None
    if name == "link":
        limit = int(os.environ.get("P5E_NANODA_LINK") or "600")
        if limit <= 0:
            sys.exit("FAIL: P5E_NANODA_LINK must be positive")
        externals = [n for root in ("execute", "decode") for n in Path(f"../{root}.txt").read_text().splitlines()]
        permitted.extend(dict.fromkeys(externals))
    config.write_text(json.dumps(dict(export_file_path=str(Path(name + ".ndjson").resolve()),
                                      permitted_axioms=permitted, unpermitted_axiom_hard_error=True,
                                      nat_extension=True, string_extension=True, print_success_message=True)))
    fault = name == "open-hidden"
    report = run("nanoda-" + name, ["nanoda_bin", config], int(fault), limit)
    # The pinned binary reports this one formatting error even on success.
    expected = F1_ERROR if fault else (
        f'Checked {count} declarations with no typechecker errors, 1 pretty printer errors: [\n'
        '    "Unable to print axioms",\n]\n')
    if report != expected:
        sys.exit(f"FAIL: unexpected nanoda report for {name}\n{report}")
    print(report, end="")


if __name__ == "__main__":
    counts = {root: replay(root, root) for root in ("open", "link")}
    deps = []
    for root in counts:
        path = Path(root + "-replay.txt")
        subprocess.run(["diff", "-u", root + "-source.txt", path], check=True)
        with path.open() as stream:
            size = sum(1 for line in stream if line.strip())
        if not size:
            sys.exit(f"FAIL: empty dependency list for {root}")
        deps.append(f"{root} {size} lines")
    print("dependency lists of the replay equal the elaborated environment: " + ", ".join(deps))
    for root in counts:
        leanchecker(root)
    nanoda("open", counts["open"])
    # Keep the published transcript order. statuses.log records execution order.
    controls = StringIO()
    try:
        with redirect_stdout(controls):
            replay("open-hidden", "hidden")
            replay("open-axiom", "axiom")
            replay("link-changed", "changed")
            leanchecker("open-hidden")
            leanchecker("open-axiom")
            nanoda("open-hidden")
        nanoda("link", counts["link"])
    finally:
        print(controls.getvalue(), end="")
    Path("nanoda-all.log").write_bytes(b"".join(
        Path(f"nanoda-{name}.log").read_bytes() for name in ("open", "link", "open-hidden")))

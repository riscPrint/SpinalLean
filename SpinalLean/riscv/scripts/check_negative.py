"""Check the Sail negative tests in the current Lake project on either pinned Lean version."""
import json
from pathlib import Path
import subprocess
import sys


ADD = {"DecoyAdd", "DecoyAddw", "DefaultResult", "ExtraAxiom", "NativeEvaluation", "PresetResult",
       "RestrictedOperands", "Sorry", "SubstituteReference", "SwappedRegisters"}
SUB = {"ExtraAxiom", "RestrictedSub", "RestrictedSubw", "SubstituteReference", "SwappedSub",
       "SwappedSubWitness", "SwappedSubw", "SwappedSubwWitness", "ZeroExtendedSubw", "ZeroExtendedSubwWitness"}


def matches(want, command, data):
    if command.startswith("#audit"):
        return data == want
    # Check the supplied term and the complete expected type, not a quotation elsewhere.
    term = command.rsplit(" := ", 1)[-1]
    if term in ("by rw [sailSub_eq]; decide", "by rw [sailSubw_eq]; decide"):
        return data == f"Tactic `decide` proved that the proposition\n  {want}\nis false"
    terms = {"rfl": "rfl", "restricted": "restricted",
             "fun a b => (sailSub_eq a b).symm": "Eq.symm (sailSub_eq a b)",
             "fun a b => (sailSubw_eq a b).symm": "Eq.symm (sailSubw_eq a b)"}
    actual, sep, goal = data.partition("\nbut is expected to have type\n")
    return (term in terms and actual.startswith(f"Type mismatch\n  {terms[term]}\nhas type\n")
            and bool(sep) and goal.strip() == want)


def check(path):
    if not path.is_file() or path.is_symlink():
        sys.exit(f"FAIL {path}: expected a regular test file")
    lines = path.read_text().rstrip().splitlines()
    prefix = "-- expect: "
    if not lines or not lines[0].startswith(prefix) or not (want := lines[0][len(prefix):].strip()):
        sys.exit(f"FAIL {path}: missing or empty expectation")
    result = subprocess.run(["lake", "env", "lean", "--json", path], capture_output=True, text=True)
    if result.returncode != 1 or result.stderr:
        sys.exit(f"FAIL {path}: expected exit 1 and empty stderr, got {result.returncode}\n"
                 f"{result.stderr}{result.stdout}")
    try:
        errors = []
        for line in result.stdout.splitlines():
            msg = json.loads(line)
            if msg["severity"] == "error":
                errors.append(msg)
            elif msg["severity"] not in ("information", "warning"):
                raise ValueError("unknown severity")
        error, = errors
        if (Path(error["fileName"]).resolve() != path.resolve() or error["pos"]["line"] != len(lines)
                or not matches(want, lines[-1], error["data"])):
            raise ValueError("wrong file, line or reason")
    except (ValueError, KeyError, TypeError, AttributeError) as exc:
        sys.exit(f"FAIL {path}: expected one final-line error for {want!r} ({exc})\n{result.stdout}")
    print(f"PASS rejected {path}")


if __name__ == "__main__":
    if sys.argv[1:] not in ([], ["--sub"]):
        sys.exit("usage: check_negative.py [--sub]")
    expected = {name + ".lean" for name in (SUB if sys.argv[1:] else ADD)}
    tests = sorted(Path("tests/negative").rglob("*.lean"))
    actual = {str(path.relative_to("tests/negative")) for path in tests}
    if actual != expected:
        sys.exit(f"FAIL negative test inventory: missing {sorted(expected - actual)}, extra {sorted(actual - expected)}")
    for test in tests:
        check(test)

"""Check the Sail negative tests in the current Lake project on either pinned Lean version."""
import json
from pathlib import Path
import subprocess
import sys


def matches(want, command, data):
    if command.startswith("#audit"):
        return data == want
    # Check the supplied term and the complete expected type, not a quotation elsewhere.
    term = command.rsplit(" := ", 1)[-1]
    actual, sep, goal = data.partition("\nbut is expected to have type\n")
    return (term in ("rfl", "restricted") and actual.startswith(f"Type mismatch\n  {term}\nhas type\n")
            and bool(sep) and goal.strip() == want)


def check(path):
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
    tests = sorted(Path("tests/negative").glob("*.lean"))
    if not tests:
        sys.exit("FAIL: no negative tests")
    for test in tests:
        check(test)

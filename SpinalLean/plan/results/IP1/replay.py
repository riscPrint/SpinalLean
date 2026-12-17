"""Check the rebuilt `total` and `late` statements in Lean, as an IP2 recipient must. Run from the fork root.

The statement comes from the contract record. The supplied theorem is only a proof term.
"""
import copy
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path

from SpinalLean.proposals.blackbox.check import TOOLCHAIN, statements

BOX = Path("SpinalLean/proposals/blackbox")
ALLOWED = {"propext", "Classical.choice", "Quot.sound"}


def replay(c, extra=""):
    """Return None, or the reason for a refusal."""
    source = (BOX / c["relation"]["file"]).read_text() + extra
    names = []
    for key, statement in statements(c).items():
        names.append(f"IP1Replay.{key}")
        source += f"\ntheorem {names[-1]} : {statement} := {c['relation'][key]}\n#print axioms {names[-1]}\n"
    with tempfile.TemporaryDirectory() as temp:
        path = Path(temp, "Replay.lean")
        path.write_text(source)
        # Without LEAN_PATH, only the toolchain modules are visible.
        env = {k: v for k, v in os.environ.items() if k != "LEAN_PATH"}
        r = subprocess.run(["lean", "+" + TOOLCHAIN, path], env=env, capture_output=True, text=True)
    if r.returncode:
        return "statement"
    for name in names:
        found = re.search(rf"^'{re.escape(name)}' (does not depend on any axioms|depends on axioms: \[([^]]*)\])", r.stdout, re.M)
        if not found or not {a.strip() for a in (found[2] or "").split(",") if a.strip()} <= ALLOWED:
            return "axioms"
    return None


def main():
    div, slot = (json.loads((BOX / f"example/{n}.json").read_text()) for n in ("divider", "slot"))

    def change(c, key, name):
        c = copy.deepcopy(c)
        c["relation"][key] = name
        return c

    # A same-edge entry gives one `Late` statement for each output.
    mixed = change(slot, "late", "mixedLate")
    mixed["latency"]["q"]["d"] = 0
    mixed_proof = "\ntheorem mixedLate : " + statements(mixed)["late"] + " :=\n  ⟨fun _ _ _ _ _ => ⟨id, rfl⟩, fun _ _ _ _ _ => ⟨id, rfl⟩⟩\n"
    bypass = change(slot, "contract", "SpinalLean.BlackBox.V1.sameCycle")
    cases = [
        ("divider", div, "", None),
        ("slot", slot, "", None),
        ("slot with a same-edge q.d entry", mixed, mixed_proof, None),
        ("theorem with a weaker statement", change(slot, "total", "weak"), "\ntheorem weak : True := trivial\n", "statement"),
        ("theorem for another contract", bypass, "", "statement"),
        ("theorem from sorry", change(slot, "total", "gap"),
         "\ntheorem gap : SpinalLean.BlackBox.V1.Total SpinalLean.BlackBox.V1.slot := sorry\n", "axioms"),
        ("theorem from a new axiom", change(slot, "late", "claim"),
         "\naxiom claim : SpinalLean.BlackBox.V1.Moore SpinalLean.BlackBox.V1.slot\n", "axioms"),
    ]
    for name, c, extra, expected in cases:
        actual = replay(c, extra)
        if actual != expected:
            raise SystemExit(f"{name}: expected {expected}, found {actual}")
        print(f"{name}: " + (f"refused ({actual})" if actual else "statements and axioms checked"))


if __name__ == "__main__":
    main()

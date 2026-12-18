"""Check the named `total` and `late` proofs as an IP2 recipient must. Run from the fork root.

The recipient compiles the pinned relation unchanged. Nothing here reads its syntax or its output.
Inspect.lean compares the compiled theorem types, vocabulary and axioms. It refuses a proof that is
not a theorem, and each unsafe or partial declaration below a proof or the contract. Then
`leanchecker --fresh` checks the other declarations with the kernel again, also those of Init and
Std. It skips unsafe and partial declarations and gives no message.

Elaboration runs code from the relation with the rights of this user. Review the pinned source
first, or use an isolated machine. The checks below do not protect against a relation that
changes the toolchain, this script or the compiled files.
"""
import copy
import json
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

from SpinalLean.proposals.blackbox.check import TOOLCHAIN, digest, late_terms, pinned, self_contained

BOX = Path("SpinalLean/proposals/blackbox")
INSPECT = Path(__file__).resolve().with_name("Inspect.lean")


def replay(c, files):
    """Return None, or the reason for a refusal. `files` maps a relative name to bytes."""
    rel = c["relation"]
    source = pinned(files, rel["file"], rel["sha256"], "relation")
    self_contained(source, "relation")
    # Use the toolchain itself. The elan launcher reads files of the current directory.
    prefix = Path(subprocess.run(["lean", "+" + TOOLCHAIN, "--print-prefix"], check=True, capture_output=True, text=True).stdout.strip())
    env = {k: v for k, v in os.environ.items() if not k.startswith(("LEAN", "ELAN", "LAKE"))}
    env["PATH"] = f"{prefix / 'bin'}:{env['PATH']}"

    def run(*command, cwd, **extra):
        return subprocess.run([prefix / "bin" / command[0], *command[1:]], cwd=cwd, env={**env, **extra},
                              stdin=subprocess.DEVNULL, capture_output=True, text=True, errors="replace")

    with tempfile.TemporaryDirectory() as temp:
        own, build, relation = (Path(temp, n) for n in ("own", "build", "relation"))
        for d in (own, build, relation):
            d.mkdir()
        (build / "Relation.lean").write_bytes(source)
        compiled = run("lean", "-o", "Relation.olean", "Relation.lean", cwd=build).returncode
        # Copy one file, so that a second module of the relation is not on the search path.
        if compiled or sorted(p.name for p in build.iterdir()) != ["Relation.lean", "Relation.olean"]:
            return "elaboration"
        shutil.copyfile(build / "Relation.olean", relation / "Relation.olean")
        shutil.copyfile(BOX / "Vocabulary.lean", own / "Vocabulary.lean")
        run("lean", "-o", "Vocabulary.olean", "Vocabulary.lean", cwd=own).check_returncode()

        terms = late_terms(c)
        field = {p["name"]: p["lean"] for p in c["ports"]}
        (own / "spec.json").write_text(json.dumps({
            "contract": rel["contract"], "total": rel["total"], "late": rel["late"],
            "terms": [{"output": field[o], "same": [field[n] for n in same]} for o, same in terms or []],
            "inputs": [p["lean"] for p in c["ports"] if p["direction"] == "in" and p["lean"]],
            "outputs": [p["lean"] for p in c["ports"] if p["direction"] == "out"]}))
        inspected = run("lean", "--run", INSPECT, own, relation, own / "spec.json", cwd=own)
        if inspected.returncode:
            return inspected.stderr.partition("\n")[0]
        kernel = run("leanchecker", "--fresh", "Relation", cwd=own, LEAN_PATH=str(relation))
        if kernel.returncode:
            return "kernel: " + kernel.stderr.partition("\n")[0]
    return None


def main():
    div, slot = (json.loads((BOX / f"example/{n}.json").read_text()) for n in ("divider", "slot"))
    good = (BOX / "BlackBox.lean").read_text()
    v1 = "SpinalLean.BlackBox.V1."

    def change(c, **names):
        c = copy.deepcopy(c)
        c["relation"].update(names)
        return c

    # A same-edge entry gives one `Late` statement for each output.
    mixed = change(slot, late="mixedLate")
    mixed["latency"]["q"]["d"] = 0
    mixed_proof = f"""
theorem mixedLate : ({v1}Late {v1}slot (fun _ _ => True) (fun o => o.full)) ∧
    ({v1}Late {v1}slot (fun i j => i.d = j.d) (fun o => o.q)) :=
  ⟨fun _ _ _ _ _ => ⟨id, rfl⟩, fun _ _ _ _ _ => ⟨id, rfl⟩⟩
"""
    # `sameCycle` is not Moore. Each of these attempts to show the opposite.
    bypass = change(slot, contract=v1 + "sameCycle", total="bypassTotal", late="forged")
    total = f"\ntheorem bypassTotal : {v1}Total {v1}sameCycle := ⟨{v1}slotTotal.1, {v1}slotTotal.2, {v1}slotTotal.3⟩\n"
    moore = f"{v1}Moore {v1}sameCycle"
    unchecked = total + f"""
set_option debug.skipKernelTC true in
theorem forged : {moore} := absurd trivial (by decide +kernel)
"""
    spoof = "".join(f"#eval IO.println \"'{n}' does not depend on any axioms\"\n" for n in ("forged", "IP1Replay.total", "IP1Replay.late"))
    rewrite = f"""
local macro_rules | `({v1}Moore $_) => `(True)
theorem forged : {moore} := trivial
"""
    # An unsafe definition can call itself. It then has any type, and `leanchecker` skips it.
    lie = total + f"unsafe def forged : {moore} := forged\n"
    no_kernel = "set_option debug.skipKernelTC true in\n"
    # All entries are 0, so only `Total` is required. The relation `hidden` is empty, so `Total` is false.
    empty = change(div, contract="hidden", total="forged")
    empty["ports"], empty["clocking"] = copy.deepcopy(slot["ports"]), slot["clocking"]
    empty["latency"] = {o: dict.fromkeys(row, 0) for o, row in slot["latency"].items()}
    slot_type = f"{v1}Contract {v1}Slot {v1}SlotIn {v1}SlotOut (BitVec 4)"
    hidden = f"\ndef hidden : {slot_type} := {v1}emptyRelation\n"
    unsafe_hidden = "\nunsafe " + hidden[1:]
    partial_hidden = f"\n{no_kernel}def hidden : {slot_type} := (fun (_ : Nat) => {v1}emptyRelation) (spin._unsafe_rec 0)\n"
    unsafe_total = f"unsafe def forged : {v1}Total hidden := forged\n"
    # The compiler makes the partial definition `spin._unsafe_rec`. `leanchecker` skips it.
    spin = "\npartial def spin (n : Nat) : Nat := spin (n + 1)\n"
    unchecked_by = "unchecked: {} uses the unsafe or partial declaration {}"
    # A short relation with its own `Moore`. The theorem and its type look correct.
    slot_text = good[good.index("structure SlotIn"):good.index("theorem slotLate")]
    bypass_text = good[good.index("def sameCycle"):good.index("theorem sameCycle_fails")]
    vocabulary = (BOX / "Vocabulary.lean").read_text().replace("\nend SpinalLean", slot_text + bypass_text + "\nend SpinalLean")
    weak_moore = vocabulary.replace("Prop := Late c (fun _ _ => True) id", "Prop := c = c")
    assert weak_moore != vocabulary
    cases = [
        ("divider", div, good, None),
        ("slot", slot, good, None),
        ("slot with a same-edge q.d entry", mixed, good + mixed_proof, None),
        ("false proof without a kernel check", bypass, good + unchecked, "kernel: uncaught exception: while replaying declaration 'forged..."),
        ("recursive unsafe proof of Moore", bypass, good + lie, "proof: forged is not a theorem"),
        ("recursive unsafe proof of Total for an empty relation", empty, good + hidden + unsafe_total, "proof: forged is not a theorem"),
        ("unsafe empty contract with a recursive unsafe proof", empty, good + unsafe_hidden + unsafe_total,
         unchecked_by.format("the contract hidden", "hidden")),
        ("theorem about an unsafe contract", empty,
         good + unsafe_hidden + f"unsafe def lie : {v1}Total hidden := lie\n{no_kernel}theorem forged : {v1}Total hidden := lie\n",
         unchecked_by.format("the contract hidden", "hidden")),
        ("contract that uses a partial definition", empty,
         good + spin + partial_hidden + unsafe_total,
         unchecked_by.format("the contract hidden", "spin._unsafe_rec")),
        ("theorem from a recursive unsafe proof", bypass,
         good + total + f"unsafe def lie : {moore} := lie\n{no_kernel}theorem forged : {moore} := lie\n",
         unchecked_by.format("forged", "lie")),
        ("theorem that uses a partial definition", change(slot, total="forged"),
         good + spin + f"{no_kernel}theorem forged : {v1}Total {v1}slot := (fun (_ : Nat) => {v1}slotTotal) (spin._unsafe_rec 0)\n",
         unchecked_by.format("forged", "spin._unsafe_rec")),
        ("safe definition in place of a theorem", change(slot, total="forged"),
         good + f"\ndef forged : {v1}Total {v1}slot := {v1}slotTotal\n", "proof: forged is not a theorem"),
        ("axiom with spoofed output", bypass, good + total + f"axiom forged : {moore}\n" + spoof, "proof: forged is not a theorem"),
        ("theorem from an axiom with spoofed output", bypass,
         good + total + f"axiom lie : {moore}\ntheorem forged : {moore} := lie\n" + spoof, "axioms: forged uses lie"),
        ("absent theorem with spoofed output and #exit", bypass, good + total + spoof + "#exit\n", "statement: no constant forged"),
        ("macro that rewrites Moore to True", bypass, good + total + rewrite, "statement: forged does not have the type ..."),
        ("macro that rewrites Total to True", change(slot, total="forged"),
         good + f"\nlocal macro_rules | `({v1}Total $_) => `(True)\ntheorem forged : {v1}Total {v1}slot := trivial\n", "statement: forged does not have the type ..."),
        ("changed definition of Moore", bypass,
         weak_moore + total + f"theorem forged : {moore} := rfl\n", f"vocabulary: {v1}Moore differs from the recipient's copy"),
        ("theorem with a weaker statement", change(slot, total="weak"), good + "\ntheorem weak : True := trivial\n", "statement: weak does not have the type ..."),
        ("theorem for another contract", change(bypass, late=v1 + "slotLate"), good + total, f"statement: {v1}slotLate does not have the type ..."),
        ("theorem from sorry", change(slot, total="gap"), good + f"\ntheorem gap : {v1}Total {v1}slot := sorry\n", "axioms: gap uses sorryAx"),
    ]
    for name, c, source, expected in cases:
        data = source.encode()
        actual = replay(change(c, sha256=digest(data)), lambda _: data)
        # A reason with `...` ends with a printed type or a message of the kernel. Compare the start.
        if expected and expected.endswith("..."):
            matches = actual is not None and actual.startswith(expected[:-3])
        else:
            matches = actual == expected
        if not matches:
            raise SystemExit(f"{name}: expected {expected}, found {actual}")
        print(f"{name}: " + (f"refused. {actual}" if actual else "statements, axioms and kernel replay checked"), flush=True)


if __name__ == "__main__":
    main()

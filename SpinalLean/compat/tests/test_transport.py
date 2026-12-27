#!/usr/bin/env python3
"""Regression tests for compare.py and lean/Transport.lean.

Usage: test_transport.py --base <Lean root> --target <Lean root> [--real <build directory of run.sh --keep>]

Each small case builds one module for the base and one for the target, dumps both, compares them and runs the
transport check. A rejected case must fail with the expected text. `--real` also changes the base dump of the Sail
reference and needs the target project and both dumps. All output goes to a temporary directory.
"""
import argparse
import os
import re
import subprocess
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

COMPAT = Path(__file__).resolve().parent.parent
MODULE = "SpinalLeanRiscv"  # Dump.lean and Transport.lean treat this module as part of the model.

COMMON = """
inductive Op | add | sub
structure Pair where
  (x y : Nat)
def same.{u} {A : Type u} (a : A) : A := have b := a; b
def text : String := "a: b [0] \\n\\n c"
def choose (o : Op) (n : Nat) : Nat := match o with | .add => n + 1 | .sub => n - 1
axiom given : Nat
axiom bound : 1 < 4
opaque hidden : Nat := 3
theorem holds (n : Nat) (h : n < 4) : n < 5 := Nat.lt_succ_of_lt h
"""
ROOT = """
noncomputable def root (p : Pair) : Nat × String := (same (choose .add p.x) + given + hidden + (Fin.mk 1 bound : Fin 4).val, text)
theorem root_holds (p : Pair) : p.x < 4 → p.x < 5 := holds p.x
"""
VALID = COMMON + ROOT

# name, base source, target source, text that the rejection must contain (None: the case must pass), more roots
CASES = [
    ("identical", VALID, VALID, None),
    ("universe parameter renamed", VALID, VALID.replace(".{u}", ".{w}").replace("Type u", "Type w"), None),
    ("definition equal by rfl", VALID, VALID.replace("=> n + 1", "=> Nat.succ n"), None),
    ("polymorphic definition equal by rfl", VALID, VALID.replace("have b := a; b", "a"), None),
    ("statement equal by rfl", VALID, VALID.replace(": n < 5 :=", ": Nat.lt n (4 + 1) :="), None),
    ("helpers on one side only",
     COMMON.replace("=> n + 1", "=> up n").replace("def choose", "theorem low : 1 < 4 := by decide\n"
         "def up (n : Nat) : Nat := n + (Fin.mk 1 low : Fin 4).val\ndef choose") + ROOT,
     COMMON.replace("=> n + 1", "=> step n").replace("def choose", "theorem small : 1 < 4 := by decide\n"
         "def step (n : Nat) : Nat := n + (Fin.mk 1 small : Fin 4).val\ndef choose") + ROOT, None),
    ("definition with another value", VALID, VALID.replace("=> n + 1", "=> n + 2"),
     "NOT SHOWN def choose: no proof by rfl or by the monad laws"),
    ("definition with another type", VALID + "def r : Nat := 1\n", VALID + "def r : Int := 1\n",
     "NOT SHOWN def r: ", "r"),
    ("constructor order", VALID, VALID.replace("| add | sub", "| sub | add"),
     "NOT SHOWN constructor Op.add: changed, and this kind cannot be checked"),
    ("constructor order, inductive type", VALID, VALID.replace("| add | sub", "| sub | add"),
     "NOT SHOWN inductive Op: changed, and this kind cannot be checked"),
    ("constructor added", VALID, VALID.replace("| add | sub", "| add | sub | xor").replace("| .sub =>", "| _ =>"),
     "NOT SHOWN inductive Op: changed, and this kind cannot be checked"),
    ("constructor fields", VALID, VALID.replace("(x y : Nat)", "(x y z : Nat)"),
     "NOT SHOWN constructor Pair.mk: changed, and this kind cannot be checked"),
    ("recursor", VALID + "noncomputable def r := @Op.rec\n",
     (VALID + "noncomputable def r := @Op.rec\n").replace("| add | sub", "| sub | add"),
     "NOT SHOWN recursor Op.rec: changed, and this kind cannot be checked", "r"),
    ("weaker statement", VALID, VALID.replace("(h : n < 4) : n < 5 := Nat.lt_succ_of_lt h",
     "(h : n < 4) : n < 6 := Nat.lt_succ_of_lt (Nat.lt_succ_of_lt h)").replace("p.x < 5 := holds p.x", "p.x < 5 := Nat.lt_succ_of_lt"),
     "NOT SHOWN theorem holds: (kernel) declaration type mismatch", "holds"),
    ("axiom with another statement", VALID, VALID.replace("bound : 1 < 4", "bound : Nat.lt 1 4"),
     "NOT SHOWN axiom bound: changed, and this kind cannot be checked"),
    ("opaque constant with another value", VALID, VALID.replace(":= 3", ":= 4"),
     "NOT SHOWN opaque hidden: changed, and this kind cannot be checked"),
    ("definition becomes an axiom", VALID, VALID.replace('def text : String := "a: b [0] \\n\\n c"', "axiom text : String"),
     "NOT SHOWN def text: the target has the kind axiom"),
    ("definition becomes opaque", VALID, VALID.replace("def text", "opaque text"),
     "NOT SHOWN def text: the target has the kind opaque"),
    ("axiom becomes a definition", VALID, VALID.replace("axiom given : Nat", "def given : Nat := 0"),
     "NOT SHOWN axiom given: the target has the kind def"),
    ("theorem becomes an axiom", VALID, re.sub("theorem (holds .*) := .*", r"axiom \1", VALID),
     "NOT SHOWN theorem holds: the target has the kind axiom", "holds"),
    ("unsafe definition", VALID + "unsafe def u : Nat := 1\n", VALID + "unsafe def u : Nat := 0 + 1\n",
     "NOT SHOWN def u: changed, and this kind cannot be checked", "u"),
    ("axiom in the target only", VALID, COMMON.replace("=> n + 1", "=> n + extra").replace("def choose", "axiom extra : Nat\nnoncomputable def choose") + ROOT,
     "NOT SHOWN axiom extra: only in the target, and this kind cannot be checked"),
    ("inductive type in the target only", VALID, COMMON.replace("=> n + 1", "=> n + (Box.mk 1).rec id").replace("def choose", "inductive Box | mk (n : Nat)\nnoncomputable def choose") + ROOT,
     "NOT SHOWN inductive Box: only in the target, and this kind cannot be checked"),
    ("inductive type in the base only", COMMON.replace("=> n + 1", "=> n + (Box.mk 1).rec id").replace("def choose", "inductive Box | mk (n : Nat)\nnoncomputable def choose") + ROOT, VALID,
     "NOT SHOWN inductive Box: only in the base, and this kind cannot be checked"),
    ("target helper proved with an axiom", VALID, COMMON.replace("=> n + 1", "=> n + (Fin.mk 1 small : Fin 4).val")
     .replace("def choose", "axiom cheat : 1 < 4\ntheorem small : 1 < 4 := cheat\ndef choose") + ROOT,
     "NOT SHOWN def choose: the check uses the axioms [cheat]"),
]


def edit(text, old, new):
    assert text.count(old) >= 1, old
    return text.replace(old, new)


def block(text, start):
    i = text.index(start)
    return text[i:text.index("\n\n", i)] if "\n\n" in text[i:] else text[i:].rstrip("\n")


# Changes of the files that the check reads. name, change of the dump, change of the list, expected text.
# The pair of modules is the one with helpers on one side only.
def keep(text):
    return text


FILES = [
    ("empty list", keep, lambda t: "", "NOT SHOWN def choose: different, but the difference list does not say so"),
    ("change left out of the list", keep, lambda t: edit(t, "different def choose\n", ""),
     "NOT SHOWN def choose: different, but the difference list does not say so"),
    ("change listed as only-A", keep, lambda t: edit(t, "different def choose", "only-A def choose"),
     "NOT SHOWN def choose: listed as only-A, but the target uses it"),
    ("changed root listed as only-A", lambda t: t.replace(block(t, "theorem root_holds "), block(t, "theorem root_holds ").replace("nat 5", "nat 6")),
     lambda t: t + "only-A theorem root_holds\n", "NOT SHOWN theorem root_holds: only in the base, and no checked change uses it"),
    ("wrong kind in the list", keep, lambda t: edit(t, "different def choose", "different theorem choose"),
     "NOT SHOWN theorem choose: listed as different, but the dump and the target do not agree with that"),
    ("target helper left out of the list", keep, lambda t: edit(t, "only-B def step\n", ""),
     "NOT SHOWN def step: only-B, but the difference list does not say so"),
    ("unknown target declaration in the list", keep, lambda t: t + "only-B def ghost\n",
     "NOT SHOWN def ghost: listed as only-B, but the dump and the target do not agree with that"),
    ("unknown tag in the list", keep, lambda t: t + "ignored def choose\n", "list entry ignored def choose"),
    ("false proof statement in the base", lambda t: inside("theorem low ", "nat 4", "nat 0")(t), keep,
     "NOT SHOWN theorem low: only in the base, and it cannot be proved again"),
    ("declaration left out of the dump", lambda t: t.replace(block(t, "def same "), ""), keep,
     "the base dump has no declaration same"),
    ("declaration twice in the dump", lambda t: t + "\n" + block(t, "def same ") + "\n", keep, "the base dump names a declaration twice"),
    ("empty dump", lambda t: "", keep, "the base dump is empty"),
    ("number of universe parameters", lambda t: edit(t, "def same levels=1", "def same levels=2"), keep,
     "NOT SHOWN def same: different, but the difference list does not say so"),
    ("constructor index", lambda t: edit(t, "constructor Op.add levels=0 index=0", "constructor Op.add levels=0 index=1"), keep,
     "NOT SHOWN constructor Op.add: changed, and this kind cannot be checked"),
    ("term that cannot be parsed", lambda t: t.replace(block(t, "def text "), re.sub(r"str .*", "unexpected", block(t, "def text "))), keep,
     "NOT SHOWN def text: node unexpected"),
]
PAIR = "helpers on one side only"


def swap_ropw(t):
    a, b = "LeanRV64D.ropw.ADDW", "LeanRV64D.ropw.SUBW"
    t = edit(t, f"ctors=[{a}, {b}", f"ctors=[{b}, {a}")
    t = edit(t, f"constructor {a} levels=0 index=0", f"constructor {a} levels=0 index=1")
    return edit(t, f"constructor {b} levels=0 index=1", f"constructor {b} levels=0 index=0")


def inside(start, old, new):
    return lambda t: edit(t, block(t, start), edit(block(t, start), old, new))


REAL = [
    ("unchanged", keep, None),
    ("zero-extending ADDW", inside("def LeanRV64D.Functions.execute_RTYPEW ", "Functions.sign_extend", "Functions.zero_extend"),
     "NOT SHOWN def LeanRV64D.Functions.execute_RTYPEW: no proof"),
    ("ADDW and SUBW exchanged", swap_ropw, "NOT SHOWN inductive LeanRV64D.ropw: changed, and this kind cannot be checked"),
    ("zero extension in the sailAddw_eq statement", inside("theorem SpinalLean.sailAddw_eq ", "BitVec.signExtend", "BitVec.setWidth"),
     "NOT SHOWN theorem SpinalLean.sailAddw_eq: (kernel) declaration type mismatch"),
    ("ADDW clause without a body", lambda t: edit(t, "def LeanRV64D.Functions.execute_RTYPEW ", "axiom LeanRV64D.Functions.execute_RTYPEW "),
     "NOT SHOWN axiom LeanRV64D.Functions.execute_RTYPEW: the target has the kind def"),
    ("lost inductive type", lambda t: t + "\ninductive LeanRV64D.lost levels=0 params=0 indices=0 ctors=[] terms=[0]\n  0: sort S(0)\n",
     "NOT SHOWN inductive LeanRV64D.lost: only in the base, and this kind cannot be checked"),
]


def run(lean, path, *args, cwd=None):
    env = {"PATH": f"{lean}/bin:/usr/bin:/bin", "HOME": os.environ.get("HOME", "/"),
           "LEAN_PATH": str(path), "LEAN_NUM_THREADS": "1"}
    r = subprocess.run([str(a) for a in args], env=env, cwd=cwd, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    return r.returncode, r.stdout


def must(result):
    assert result[0] == 0, result[1]


def compare(a, b, prefix):
    must(run("/usr", "", sys.executable, "-I", COMPAT / "compare.py", a, b, "test", prefix))
    return Path(f"{prefix}-model.txt")


def verdict(name, result, want):
    code, out = result
    # A crash of Lean is not a rejection: the check itself must print the reason.
    ok = code == 0 and "NOT SHOWN" not in out if want is None else code == 1 and want in out
    print(f"{'PASS' if ok else 'FAIL'} {'accepted' if want is None else 'rejected'}: {name}", flush=True)
    if not ok:
        print(f"  exit {code}, expected: {want}\n{out}", flush=True)
    return ok


def prepare(args, work, case):
    name, sources, roots = case[0], case[1:3], ["root", "root_holds", *case[4:]]
    top = work / re.sub(r"\W+", "-", name)
    for side, lean, source in zip(("base", "target"), (args.base, args.target), sources):
        d = top / side
        d.mkdir(parents=True)
        (d / f"{MODULE}.lean").write_text(source, encoding="utf-8")
        must(run(lean, d, "lean", "-j1", "-o", d / f"{MODULE}.olean", d / f"{MODULE}.lean", cwd=d))
        must(run(lean, d, "lean", "-j1", "--run", COMPAT / "lean/Dump.lean", d, MODULE, *roots, cwd=d))
    return top, compare(top / "base", top / "target", top / "list")


def transport(args, top, dump, changes):
    return run(args.target, top / "target", "lean", "-j1", "--run", COMPAT / "lean/Transport.lean", dump, changes, MODULE, cwd=top)


def small(args, work, case):
    top, changes = prepare(args, work, case)
    return verdict(case[0], transport(args, top, top / "base", changes), case[3])


def files(args, top, changes, i, case):
    name, change_dump, change_list, want = case
    d = top / f"files-{i}"
    d.mkdir()
    text = (top / "base/model.txt").read_text(encoding="utf-8")
    (d / "model.txt").write_text(change_dump(text), encoding="utf-8")
    (d / "list").write_text(change_list(changes.read_text(encoding="utf-8")), encoding="utf-8")
    return verdict(name, transport(args, top, d, d / "list"), want)


def real(args, work, i, case):
    name, change, want = case
    base, target = args.real / "dump/base", args.real / "dump/target"
    d = work / f"real-{i}"
    d.mkdir()
    (d / "model.txt").write_text(change((base / "model.txt").read_text(encoding="utf-8")), encoding="utf-8")
    (d / "core.txt").write_bytes((base / "core.txt").read_bytes())
    ok = True
    # The list of the changed dump, then the list of the correct dump.
    for title, changes in (("", compare(d, target, d / "list")), (", old list", compare(base, target, d / "old"))):
        r = run(args.target, "", "lake", "env", "lean", "-j1", "--run", COMPAT / "lean/Transport.lean", d, changes, MODULE, cwd=args.real / "target")
        ok &= verdict(f"Sail reference, {name}{title}", r, want)
    return ok


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--base", type=Path, required=True)
    p.add_argument("--target", type=Path, required=True)
    p.add_argument("--real", type=Path)
    p.add_argument("--jobs", type=int, default=4)
    args = p.parse_args()
    if not 1 <= args.jobs <= 8:
        p.error("--jobs must be in 1..8")
    for name in ("base", "target", "real"):
        if getattr(args, name):
            setattr(args, name, getattr(args, name).resolve())
    with tempfile.TemporaryDirectory() as tmp, ThreadPoolExecutor(args.jobs) as pool:
        work = Path(tmp).resolve()
        top, changes = prepare(args, work / "files", next(c for c in CASES if c[0] == PAIR))
        jobs = [pool.submit(small, args, work, c) for c in CASES]
        jobs += [pool.submit(files, args, top, changes, i, c) for i, c in enumerate(FILES)]
        if args.real:
            jobs += [pool.submit(real, args, work, i, c) for i, c in enumerate(REAL)]
        results = [j.result() for j in jobs]
    print(f"{sum(results)} of {len(results)} transport cases passed")
    return 0 if all(results) else 1


if __name__ == "__main__":
    sys.exit(main())

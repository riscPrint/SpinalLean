"""Check the scope facts of Roots.lean again from the two P5roots dumps, and run the scope controls.

Usage:
  scope.py BASE_DUMP TARGET_DUMP FORWARD REVERSE TABLE

BASE_DUMP and TARGET_DUMP are the P5roots dump directories of Lean 4.29.0 and Lean 4.36.0 (model.txt and
core.txt). FORWARD and REVERSE are the fact tables of Roots.lean in the Lean 4.36.0 and the Lean 4.29.0
kernel. TABLE is the new classification of classify.py.

This file repeats the closure rules of Roots.lean on the dumped blocks, independently of Lean:

  narrow  Follow the terms of a block. Do not expand a theorem. This closure decides SELECTED and the rebuild.
  wide    The rule of compat/lean/Dump.lean: the type of a theorem, the terms of every other block and the
          constructors of an inductive type. The five roots must give each dump exactly. This closure
          decides the LIBRARY rows and the domain guard.

It checks that the facts of both kernels equal its own result: the narrow names, the LIBRARY names, the
changed model names outside the narrow closure, the domain rows and the guard. A changed model name of
the domain is covered only if the kernel proved it (a PROOF fact). A fact table with more than one GUARD
or STATEMENT fact, or with a DOMAIN name twice, stops the run. Then it changes one input at a time. Each
control must give its stated result, or the run stops.
"""

import copy
import sys
from pathlib import Path

OBS = "SpinalLean.P5roots.obs"
OBSP0 = "SpinalLean.P5roots.obsP0"
P0SEL = "SpinalLean.P5roots.p0_sel"
ROOTS = [OBS, OBSP0, P0SEL, "SpinalLean.P5roots.obsOnlyAdd", "SpinalLean.P5roots.obsOnlyHint"]
BASE, TARGET = "4.29.0", "4.36.0"
MARK = '\n  999999: str "simulated change"'


class Block:
    def __init__(self, text, model):
        self.text = text.strip()
        head, *body = self.text.split("\n")
        self.header = head.split(" terms=[")[0]
        self.kind, self.name = self.header.split(" ")[:2]
        self.model = model
        self.uses = []
        for line in body:
            p = ": ".join(line.split(": ")[1:]).split(" ")
            if len(p) == 4 and p[0] == "proj":
                self.uses.append(p[1])
            elif len(p) >= 2 and p[1].startswith("["):
                self.uses.append(p[0])
        self.ctors = []
        if self.kind == "inductive" and " ctors=[" in self.header:
            inner = self.header.split(" ctors=[", 1)[1].split("]", 1)[0]
            self.ctors = [c for c in inner.split(", ") if c]


def load(d):
    out = {}
    for f, model in (("model.txt", True), ("core.txt", False)):
        for t in (Path(d) / f).read_text().split("\n\n"):
            if t.strip():
                b = Block(t, model)
                if b.name in out:
                    raise ValueError(f"{d} names {b.name} twice")
                out[b.name] = b
    return out


def closure(dump, start, wide, ctors=True, theorems=True, skip=()):
    seen, todo = set(), list(start)
    while todo:
        n = todo.pop()
        if n in seen or n in skip:
            continue
        seen.add(n)
        b = dump.get(n)
        if b is None or b.kind == "theorem" and not (wide and theorems):
            continue
        todo.extend(b.uses)
        if wide and ctors:
            todo.extend(b.ctors)
    return seen


def is_local(n):
    return n.startswith(("SpinalLean.P5j.", "SpinalLean.P5roots."))


def perturb(dump, names):
    out = dict(dump)
    for n in names:
        out[n] = copy.copy(dump[n])
        out[n].text += MARK
    return out


def scope(base, target, proved, lib_rule=None, skip=()):
    """The scope facts of one kernel. base is the other version's dump, target the kernel's own dump."""
    lib_rule = lib_rule or {}
    differs = lambda n: n not in base or n not in target or base[n].text != target[n].text
    mine = lambda n: n in base and (base[n].model or is_local(n))
    model_any = lambda n: any(n in d and d[n].model for d in (base, target)) or is_local(n)
    s_base, s_target = closure(base, [OBS], False), closure(target, [OBS], False)
    r_base, r_target = closure(base, [OBSP0], False), closure(target, [OBSP0], False)
    w_base = closure(base, [OBS], True, skip=skip, **lib_rule)
    w_target = closure(target, [OBS], True, skip=skip, **lib_rule)
    library = {n for n in w_base if not mine(n) and differs(n)}
    only_kernel = {n for n in w_target if not (n in target and (target[n].model or is_local(n))) and n not in base}
    listed = library | only_kernel
    wide_only = {n for n in w_base | w_target if model_any(n) and differs(n)} - s_base - s_target

    def domain_of(d):
        return closure(d, [u for u in d[P0SEL].uses if u not in (OBS, OBSP0)], True)

    domain = {}
    for n in domain_of(base) | domain_of(target):
        if differs(n):
            if model_any(n):
                domain[n] = ("model", "PROVED" if n in proved else "UNCOVERED")
            else:
                domain[n] = ("toolchain", "LIBRARY" if n in listed else "UNCOVERED")
    keep = lambda names: {n for n in names if model_any(n)}
    return {
        "S": keep(s_base | s_target), "R": keep(r_base | r_target),
        "B": {n for n in s_base if n in base and base[n].model or is_local(n)},
        "LIB": listed, "LIB_SPLIT": (len(library), len(only_kernel)), "WIDE_ONLY": wide_only,
        "DOMAIN": domain, "GUARD": "OK" if all(c != "UNCOVERED" for _, c in domain.values()) else "FAILED",
        "STATEMENT": "identical" if base[P0SEL].text == target[P0SEL].text else "different",
    }


def read_facts(path):
    return parse_facts(Path(path).read_text())


def parse_facts(text):
    facts = {"S": set(), "R": set(), "B": set(), "LIB": set(), "WIDE_ONLY": set(), "DOMAIN": {}, "PROOF": set(),
             "GUARD": None, "STATEMENT": None}
    for line in text.splitlines():
        kind, *rest = line.split("\t")
        if kind in ("S", "R", "B", "WIDE_ONLY", "PROOF"):
            facts[kind].add(rest[0])
        elif kind == "LIB":
            facts["LIB"].add(rest[0])
        elif kind == "DOMAIN":
            if len(rest) != 3 or rest[0] in facts["DOMAIN"]:
                raise ValueError(f"a malformed or repeated DOMAIN fact: {line}")
            facts["DOMAIN"][rest[0]] = (rest[1], rest[2])
        elif kind in ("GUARD", "STATEMENT"):
            if facts[kind] is not None:
                raise ValueError(f"a second {kind} fact: {line}")
            facts[kind] = rest[1]
    return facts


def compare(label, facts, mine):
    for key in ("S", "R", "B", "LIB", "WIDE_ONLY", "DOMAIN", "GUARD", "STATEMENT"):
        if facts[key] != mine[key]:
            a, b = facts[key], mine[key]
            if isinstance(a, (set, dict)):
                a, b = sorted(set(a) - set(b))[:5], sorted(set(b) - set(a))[:5]
            raise ValueError(f"the {label} facts differ in {key}: only Lean {a}, only here {b}")


def library_rows(table):
    return {line.split("\t")[4] for line in Path(table).read_text().splitlines() if line.startswith("LIBRARY\t")}


def main(argv):
    base, target = load(argv[0]), load(argv[1])
    forward, reverse = read_facts(argv[2]), read_facts(argv[3])
    rows = library_rows(argv[4])
    for version, d in ((BASE, base), (TARGET, target)):
        if closure(d, ROOTS, True) != set(d):
            raise ValueError(f"the Dump.lean rule does not give the Lean {version} dump from the five roots")
    print(f"DUMP RULE: the five roots give all {len(base)} Lean {BASE} and {len(target)} Lean {TARGET} dumped names")

    kernels = ((TARGET, forward, base, target), (BASE, reverse, target, base))
    for version, facts, other, own in kernels:
        mine = scope(other, own, facts["PROOF"])
        compare(f"Lean {version} kernel", facts, mine)
        covers = [c for _, c in mine["DOMAIN"].values()]
        a, b = mine["LIB_SPLIT"]
        print(f"KERNEL Lean {version}: the facts equal this check; LIBRARY {a} + {b} = {len(mine['LIB'])} names,"
              f" {len(mine['WIDE_ONLY'])} changed model names outside the narrow closure, domain {len(covers)}"
              f" changed names, {covers.count('LIBRARY')} LIBRARY, {covers.count('PROVED')} PROVED,"
              f" {covers.count('UNCOVERED')} uncovered, guard {mine['GUARD']}")
    if rows != forward["LIB"] | reverse["LIB"] or forward["LIB"] != reverse["LIB"]:
        raise ValueError("the LIBRARY rows of the table are not the LIBRARY names of both kernels")
    print(f"TABLE: {len(rows)} LIBRARY rows, the same names in both kernels")

    # 1. The closure rule. Each narrower rule must lose dumped names; the narrow rule also loses LIBRARY rows.
    for label, rule in (("without constructors", {"ctors": False}), ("without theorem types", {"theorems": False}),
                        ("of the rebuild (narrow, as merged in b68b68cff)", {"ctors": False, "theorems": False})):
        missing = [len(set(d) - closure(d, ROOTS, True, **rule)) for d in (base, target)]
        lost = set()
        for version, facts, other, own in kernels:
            lost |= forward["LIB"] - scope(other, own, facts["PROOF"], lib_rule=rule)["LIB"]
        if not all(missing):
            raise ValueError(f"the rule {label} still gives both dumps")
        shown = [n for n in ("List.map", "Std.DHashMap.Internal.AssocList.erase") if n in lost]
        if lost and len(shown) != 2:
            raise ValueError(f"the rule {label} loses LIBRARY rows but keeps List.map or AssocList.erase")
        text = f", and it loses {len(lost)} LIBRARY rows, among them {' and '.join(shown)}" if lost else \
            f"; it keeps all {len(rows)} LIBRARY rows"
        print(f"REJECTED the rule {label}: the five roots miss {missing[0]} Lean {BASE} and {missing[1]}"
              f" Lean {TARGET} dumped names{text}")

    # 2. Facts or a table without a reproduced LIBRARY row.
    for name in ("List.map", "Std.DHashMap.Internal.AssocList.erase"):
        bad = dict(forward, LIB=forward["LIB"] - {name})
        try:
            compare("changed", bad, scope(base, target, forward["PROOF"]))
        except ValueError:
            print(f"REJECTED Lean {TARGET} kernel facts without the LIBRARY row {name}")
        else:
            raise ValueError(f"accepted facts without {name}")
        if rows - {name} == forward["LIB"] | reverse["LIB"]:
            raise ValueError(f"accepted a table without {name}")
        print(f"REJECTED a table without the LIBRARY row {name}")

    # 3. Fact tables with an ambiguous guard or an incomplete or repeated domain. Each must stop the check.
    #    classify.py cannot notice the same DOMAIN fact missing in both kernels; this comparison does.
    name = "Std.DHashMap.Internal.AssocList.getCast?"
    for version, path, other, own in ((TARGET, argv[2], base, target), (BASE, argv[3], target, base)):
        lines = Path(path).read_text().splitlines()
        row = [line for line in lines if line.startswith(f"DOMAIN\t{name}\t")]
        rest = [line for line in lines if not line.startswith(("GUARD\t", "DOMAIN\t"))]
        guard = [line for line in lines if line.startswith("GUARD\t")]
        domain = [line for line in lines if line.startswith("DOMAIN\t")]
        if len(row) != 1 or guard != ["GUARD\tp0_sel\tOK"]:
            raise ValueError(f"the Lean {version} kernel facts lack the DOMAIN fact {name} or the OK guard")
        same = parse_facts("\n".join(rest + domain + guard) + "\n")
        compare(f"reordered Lean {version} kernel", same, scope(other, own, same["PROOF"]))
        for label, changed, reason in (
                ("GUARD FAILED then OK", rest + domain + ["GUARD\tp0_sel\tFAILED"] + guard, "a second GUARD fact"),
                ("the GUARD OK and no DOMAIN facts", rest + guard, "facts differ in DOMAIN"),
                (f"the DOMAIN fact {name} twice", rest + domain + row + guard, "repeated DOMAIN fact"),
                (f"no DOMAIN fact {name}", rest + [d for d in domain if d not in row] + guard,
                 "facts differ in DOMAIN")):
            try:
                bad = parse_facts("\n".join(changed) + "\n")
                compare("changed", bad, scope(other, own, bad["PROOF"]))
            except ValueError as e:
                if reason not in str(e):
                    raise ValueError(f"the control '{label}' failed for another reason: {e}")
                print(f"REJECTED Lean {version} kernel facts with {label}")
            else:
                raise ValueError(f"accepted Lean {version} kernel facts with {label}")

    # 4. Simulated changes of the Lean 4.36.0 dump. Each runs both kernel directions on the changed dump.
    def simulate(names, skip=()):
        changed = perturb(target, names)
        out = [scope(base, changed, forward["PROOF"], skip=skip), scope(changed, base, reverse["PROOF"], skip=skip)]
        return out

    for label, names, skip, uncovered in (
            ("LeanRV64D.Privilege.Machine changes (a model constructor outside the narrow closure of obs; the"
             " statement and obsP0 use it, the wide closure of obs reaches it as a constructor of"
             " LeanRV64D.Privilege)",
             ["LeanRV64D.Privilege.Machine"], (), ["LeanRV64D.Privilege.Machine"]),
            ("obs loses its Std.ExtDHashMap.get? path and Std.ExtDHashMap.get? changes",
             ["Std.ExtDHashMap.get?"], ["Std.ExtDHashMap.get?"], ["Std.ExtDHashMap.get?"])):
        results = simulate(names, skip)
        if any(r["STATEMENT"] != "identical" for r in results):
            raise ValueError("the simulated change touched the statement of p0_sel")
        for r in results:
            got = sorted(n for n, (_, c) in r["DOMAIN"].items() if c == "UNCOVERED")
            if r["GUARD"] != "FAILED" or got != uncovered:
                raise ValueError(f"the control '{label}' gives the guard {r['GUARD']} and uncovered {got}")
        print(f"REJECTED {label}: identical p0_sel statements, the domain guard fails in both kernels,"
              f" uncovered {', '.join(uncovered)}")
    if all(r["GUARD"] == "OK" for r in simulate([], ["Std.ExtDHashMap.get?"])):
        print("NOTE obs without its Std.ExtDHashMap.get? path and no change: the guard stays OK, because the wide"
              " closure of obs reaches every changed domain name another way")
    else:
        raise ValueError("the cut of the get? path alone changes the guard")

    name = "BitVec.extractLsb"
    results = simulate([name])
    if any(r["GUARD"] != "OK" or name not in r["LIB"] or r["DOMAIN"].get(name) != ("toolchain", "LIBRARY")
           or len(r["LIB"]) != len(rows) + 1 for r in results) or name in rows:
        raise ValueError(f"the change of {name} is not one more covered LIBRARY row")
    print(f"ACCEPTED {name} changes (a statement name in the closure of obs): one more LIBRARY row in both"
          f" kernels, {len(rows) + 1} rows, the domain guard stays OK")
    print("PASS P5roots scope: the facts of both kernels equal this check, controls rejected")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

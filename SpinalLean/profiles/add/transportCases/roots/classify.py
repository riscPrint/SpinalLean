"""Classify every P5t ledger entry for the selected P0 computation.

Usage:
  classify.py LEDGER FORWARD REVERSE NATIVE_BASE NATIVE_TARGET OUTPUT
  classify.py --controls LEDGER FORWARD REVERSE NATIVE_BASE NATIVE_TARGET TRACKED

LEDGER is profiles/add/transport/results.tsv. FORWARD is the fact table of Roots.lean in the Lean 4.36.0
kernel, which rebuilds the Lean 4.29.0 terms. REVERSE is the fact table in the Lean 4.29.0 kernel, which
rebuilds the Lean 4.36.0 terms. NATIVE_BASE and NATIVE_TARGET are the reports of RootsNative.lean on
Lean 4.29.0 and Lean 4.36.0.

Classes:
  SELECTED  The closure of `obs` reaches the entry on one version or both. Its change can affect the
            observable result. PROVED needs a proof in each kernel. A kernel proves an entry if it rebuilds
            the other version's term and proves it equal to its own constant, or if the entry is only on
            the kernel's side and `observable_transport` holds in that kernel. Otherwise the entry is OPEN.
            PROVED is conditional on every LIBRARY row. An entry that only the wide closure of `obs`
            (the rule of Dump.lean) reaches is outside the rebuild and stays OPEN.
  BYPASSED  The closure of `p0` reaches the entry, the closure of `obs` does not. On every P0 word and every
            allowed state, `p0_sel` replaces `p0` by `obs`. NOT_RELIED needs `p0_sel` on both Lean versions,
            identical statements and the domain guard in each kernel: every changed name in the wide
            closure of the statement, besides `obs` and `obsP0`, is a LIBRARY row of that kernel or a model
            declaration that the kernel proved. A missing or failed guard gives OPEN. So does a guard that
            is not exactly one GUARD fact, a domain without DOMAIN facts or with a name twice, and two
            kernels whose DOMAIN facts name different (name, kind) pairs.
  OUTSIDE   Neither closure reaches the entry.
  LIBRARY   A changed toolchain constant in the wide closure of `obs`. Always ASSUMED. The evidence column
            gives the local check in each kernel, which is no proof of the library.

A sample of P0 words never decides a class. Only the closures of `obs` and `p0` and the theorems do.
"""

import sys
from pathlib import Path

HEADER = "class\tstatus\ttag\tkind\tname\tp5t\tevidence"
P0_SEL = "PROVED p0_sel: the pinned ext_decode and execute, every P0 word"
SAMPLES = {
    "ONLYADD": "REJECTED sample add x1, x1, x2: the word ntl.p1 dispatches to a hint",
    "ONLYHINT": "REJECTED sample ntl.p1: the word add x1, x1, x2 dispatches to the ADD clause",
}
RTYPE = "LeanRV64D.Functions.execute_RTYPE"
DOMAIN_NAME = "Std.DHashMap.Internal.AssocList.getCast?"


def read_ledger(path):
    lines = Path(path).read_text().splitlines()
    if lines[0] != "tag\tkind\tname\tresult\tdependencies_or_gap\trenamed_target":
        raise ValueError("unexpected ledger header")
    rows = []
    for line in lines[1:]:
        tag, kind, name, result, gap, _ = line.split("\t")
        rows.append((tag, kind, name, result, gap))
    if len(rows) != 727 or len({r[2] for r in rows}) != 727:
        raise ValueError("the ledger must name 727 distinct entries")
    return rows


def read_facts(path):
    return parse_facts(Path(path).read_text())


def parse_facts(text):
    """The facts of one kernel. GUARD and DOMAIN keep every row, in order: guard() decides on them."""
    facts = {"S": set(), "R": set(), "B": set(), "ONLYADD": set(), "ONLYHINT": set(), "WIDE_ONLY": set(),
             "PROOF": {}, "OPEN": {}, "LIB": {}, "DOMAIN": [], "ROOT": None, "STATEMENT": None, "GUARD": []}
    for line in text.splitlines():
        kind, *rest = line.split("\t")
        if kind in ("S", "R", "B", "ONLYADD", "ONLYHINT", "WIDE_ONLY"):
            facts[kind].add(rest[0])
        elif kind == "PROOF":
            facts["PROOF"][rest[0]] = rest[1:]
        elif kind == "OPEN":
            facts["OPEN"][rest[0]] = rest[1]
        elif kind == "LIB":
            facts["LIB"][rest[0]] = tuple(rest[1:])
        elif kind == "ROOT":
            facts["ROOT"] = rest[1]
        elif kind == "STATEMENT":
            facts["STATEMENT"] = rest[1]
        elif kind == "DOMAIN":
            if len(rest) != 3:
                raise ValueError(f"unexpected fact {line}")
            facts["DOMAIN"].append(tuple(rest))
        elif kind == "GUARD":
            if len(rest) != 2 or rest[0] != "p0_sel" or rest[1] not in ("OK", "FAILED"):
                raise ValueError(f"unexpected guard {line}")
            facts["GUARD"].append(rest[1])
        elif kind not in ("IMPORT", "CLOSURE"):
            raise ValueError(f"unexpected fact {line}")
    model = model_names(facts["S"])
    if not model or not model <= facts["R"] or not facts["B"] <= facts["S"]:
        raise ValueError("the closures must nest: rebuilt side within obs, its model part within p0")
    if facts["ROOT"] not in ("PROVED", "OPEN") or facts["STATEMENT"] not in ("identical", "different"):
        raise ValueError("missing root or statement fact")
    if set(facts["PROOF"]) & set(facts["OPEN"]):
        raise ValueError("an entry is both proved and open")
    covers = {cover for _, _, cover in facts["DOMAIN"]}
    if not covers <= {"LIBRARY", "PROVED", "UNCOVERED"} or (facts["GUARD"] == ["OK"] and "UNCOVERED" in covers):
        raise ValueError("the domain rows do not support the guard")
    return facts


def model_names(names):
    return {n for n in names if not n.startswith(("SpinalLean.P5j.", "SpinalLean.P5roots."))}


def proved_on(report):
    return P0_SEL in Path(report).read_text().splitlines()


def guard(facts):
    """The domain guard of one kernel: OK, MISSING, AMBIGUOUS, FAILED, EMPTY or DUPLICATE.

    Only OK gives BYPASSED entries credit. OK needs exactly one GUARD fact, OK, and at least one DOMAIN
    fact, each with a distinct name and covered by a LIBRARY row or a proof of this kernel.
    """
    if not facts["GUARD"]:
        return "MISSING"
    if len(facts["GUARD"]) != 1:
        return "AMBIGUOUS"
    if facts["GUARD"] != ["OK"]:
        return "FAILED"
    names = [name for name, _, _ in facts["DOMAIN"]]
    if not names:
        return "EMPTY"
    if len(set(names)) != len(names):
        return "DUPLICATE"
    for name, kind, cover in facts["DOMAIN"]:
        if (kind, cover) not in (("toolchain", "LIBRARY"), ("model", "PROVED")):
            return "FAILED"
        if cover == "LIBRARY" and name not in facts["LIB"] or cover == "PROVED" and name not in facts["PROOF"]:
            return "FAILED"
    return "OK"


def guards(forward, reverse):
    """The domain guard of each kernel. Both kernels compute the domain from both dumps, so an OK guard
    also needs the same (name, kind) pairs as the other kernel. Otherwise the guard is MISMATCHED."""
    g36, g29 = guard(forward), guard(reverse)
    pairs = [{(name, kind) for name, kind, _ in f["DOMAIN"]} for f in (forward, reverse)]
    if pairs[0] != pairs[1]:
        g36, g29 = ("MISMATCHED" if g == "OK" else g for g in (g36, g29))
    return g36, g29


def kernel(facts, name, version):
    """The result of one kernel for one SELECTED entry: (proved, text)."""
    if name in facts["PROOF"]:
        what, local, deep = facts["PROOF"][name]
        if deep == "-":
            return True, f"{version}: {local}"
        return True, f"{version}: rebuilt term = own constant by {local}, Deep by {deep}"
    if name in facts["OPEN"]:
        return False, f"{version}: OPEN {facts['OPEN'][name]}"
    if name not in facts["B"]:
        if facts["ROOT"] == "PROVED":
            return True, f"{version}: only on this side, inside observable_transport"
        return False, f"{version}: only on this side, observable_transport OPEN"
    return False, f"{version}: not checked"


def classify(ledger, forward, reverse, pins, selected=None):
    if forward["S"] != reverse["S"] or forward["R"] != reverse["R"] or forward["WIDE_ONLY"] != reverse["WIDE_ONLY"]:
        raise ValueError("the two kernels report different closures")
    selected = forward["S"] if selected is None else selected
    rows = [HEADER]
    both = (pins == (True, True) and forward["STATEMENT"] == reverse["STATEMENT"] == "identical"
            and guards(forward, reverse) == ("OK", "OK"))
    for tag, kind, name, result, gap in sorted(ledger, key=lambda r: r[2]):
        p5t = result if result != "OPEN" else f"OPEN:{gap}"
        if name in selected:
            cls = "SELECTED"
            ok36, text36 = kernel(forward, name, "4.36.0 kernel")
            ok29, text29 = kernel(reverse, name, "4.29.0 kernel")
            status = "PROVED" if ok36 and ok29 else "OPEN"
            evidence = f"{text36}; {text29}"
        elif name in forward["WIDE_ONLY"]:
            cls, status = "SELECTED", "OPEN"
            evidence = "reached from obs only through theorem types or constructors, outside the rebuild"
        elif name in forward["R"]:
            cls = "BYPASSED"
            if both:
                status = "NOT_RELIED"
                evidence = "p0_sel on Lean 4.29.0 and 4.36.0, identical statements, domain guard OK in both kernels"
            else:
                status = "OPEN"
                evidence = "p0_sel is missing on a Lean version, the statements differ or a domain guard is not OK"
        else:
            cls, status, evidence = "OUTSIDE", "NOT_REACHED", "neither closure reaches it"
        rows.append("\t".join((cls, status, tag, kind, name, p5t, evidence)))
    for name in sorted(forward["LIB"].keys() | reverse["LIB"].keys()):
        kinds = {v[0] for v in (forward["LIB"].get(name), reverse["LIB"].get(name)) if v}
        local = "; ".join(f"{version} kernel: {facts['LIB'][name][1]}" for version, facts in
                          (("4.36.0", forward), ("4.29.0", reverse)) if name in facts["LIB"])
        rows.append("\t".join(("LIBRARY", "ASSUMED", "toolchain", "/".join(sorted(kinds)), name, "-", local)))
    return "\n".join(rows) + "\n"


def counts(table):
    out = {}
    for line in table.splitlines()[1:]:
        cls, status = line.split("\t")[:2]
        out[(cls, status)] = out.get((cls, status), 0) + 1
    return out


def changed_rows(a, b):
    left = {line.split("\t")[4]: line for line in a.splitlines()[1:]}
    right = {line.split("\t")[4]: line for line in b.splitlines()[1:]}
    return sorted(n for n in left.keys() | right.keys() if left.get(n) != right.get(n))


def status_changes(a, b):
    """Rows whose class or status differs. The evidence text alone does not count."""
    left = {line.split("\t")[4]: tuple(line.split("\t")[:2]) for line in a.splitlines()[1:]}
    right = {line.split("\t")[4]: tuple(line.split("\t")[:2]) for line in b.splitlines()[1:]}
    return sorted(n for n in left.keys() | right.keys() if left.get(n) != right.get(n))


def controls(ledger, forward_path, reverse_path, base, target, tracked):
    forward, reverse = read_facts(forward_path), read_facts(reverse_path)
    text = Path(tracked).read_text()
    pins = (proved_on(base), proved_on(target))
    if classify(ledger, forward, reverse, pins) != text:
        raise ValueError("the tracked table is not the table of these facts")
    table = {line.split("\t")[4]: line.split("\t") for line in text.splitlines()[1:]}
    bypassed = sorted(n for n, r in table.items() if r[0] == "BYPASSED")
    selected = sorted(n for n, r in table.items() if r[0] == "SELECTED" and r[1] == "PROVED")

    def reject(label, other, expect):
        moved = status_changes(text, other)
        if not moved:
            raise ValueError(f"the control '{label}' leaves every status unchanged")
        if expect is not None and set(moved) != set(expect):
            raise ValueError(f"the control '{label}' changes other rows: {sorted(set(moved) ^ set(expect))[:5]}")
        return moved

    for i, version in enumerate(("4.29.0", "4.36.0")):
        one = list(pins)
        one[i] = False
        moved = reject(f"no p0_sel on {version}", classify(ledger, forward, reverse, tuple(one)), bypassed)
        print(f"REJECTED p0_sel missing on Lean {version}: {len(moved)} BYPASSED entries stay OPEN")
    other = dict(reverse, STATEMENT="different")
    moved = reject("different statements", classify(ledger, forward, other, pins), bypassed)
    print(f"REJECTED different p0_sel statements: {len(moved)} BYPASSED entries stay OPEN")

    # The domain guard of each kernel. Each variant is a changed fact file, read again by parse_facts.
    if guards(forward, reverse) != ("OK", "OK"):
        raise ValueError("the domain guards of the two kernels are not OK")
    changed_in = {}
    for label, facts, path in (("4.36.0", forward, forward_path), ("4.29.0", reverse, reverse_path)):
        lines = Path(path).read_text().splitlines()
        domain = [i for i, line in enumerate(lines) if line.startswith("DOMAIN\t")]
        at = [i for i, line in enumerate(lines) if line.startswith("GUARD\t")]
        listed = sorted(n for n, _, cover in facts["DOMAIN"] if cover == "LIBRARY")
        spare = sorted(set(facts["LIB"]) - {n for n, _, _ in facts["DOMAIN"]})
        if len(at) != 1 or not domain or not listed or not spare:
            raise ValueError(f"the facts of the Lean {label} kernel lack a guard, domain or spare LIBRARY row")
        name = DOMAIN_NAME if DOMAIN_NAME in listed else listed[0]
        drop = next(i for i in domain if lines[i].split("\t")[1] == name)
        extra = f"DOMAIN\t{spare[0]}\ttoolchain\tLIBRARY"

        def edit(remove=(), insert=(), replace=None):
            out = [replace.get(i, line) if replace else line for i, line in enumerate(lines) if i not in remove]
            return "\n".join(out + list(insert)) + "\n"

        variants = (
            ("FAILED", edit(replace={at[0]: "GUARD\tp0_sel\tFAILED",
                                     drop: f"DOMAIN\t{name}\ttoolchain\tUNCOVERED"})),
            ("MISSING", edit(remove={at[0]})),
            (f"no LIBRARY row {name}",
             edit(remove={i for i, line in enumerate(lines) if line.startswith(f"LIB\t{name}\t")})),
            ("FAILED then OK", edit(insert=["GUARD\tp0_sel\tFAILED", lines[at[0]]], remove={at[0]})),
            ("OK twice", edit(insert=[lines[at[0]]])),
            ("OK without DOMAIN facts", edit(remove=set(domain))),
            (f"with the DOMAIN fact {name} twice", edit(insert=[lines[drop]])),
            (f"without the DOMAIN fact {name}", edit(remove={drop})),
            (f"with the extra DOMAIN fact {spare[0]}", edit(insert=[extra])),
            (f"with {spare[0]} in place of {name}", edit(replace={drop: extra})),
        )
        changed_in[label] = dict(variants)
        for what, changed in variants:
            bad = parse_facts(changed)
            args = (bad, reverse) if label == "4.36.0" else (forward, bad)
            moved = reject(f"domain guard {what} in {label}", classify(ledger, *args, pins), bypassed)
            print(f"REJECTED domain guard {what} in the Lean {label} kernel: {len(moved)} BYPASSED entries stay OPEN,"
                  f" guards {'/'.join(guards(*args))}")
    # The same fault in both kernels. The comparison of the two kernels cannot notice it; guard() must.
    for what in ("FAILED then OK", "OK twice", "OK without DOMAIN facts", f"with the DOMAIN fact {DOMAIN_NAME} twice"):
        args = tuple(parse_facts(changed_in[label][what]) for label in ("4.36.0", "4.29.0"))
        moved = reject(f"domain guard {what} in both kernels", classify(ledger, *args, pins), bypassed)
        print(f"REJECTED domain guard {what} in both kernels: {len(moved)} BYPASSED entries stay OPEN,"
              f" guards {'/'.join(guards(*args))}")
    # The same DOMAIN fact missing in both kernels looks complete here. scope.py rejects it: it computes the
    # domain again from the dumps.
    # A changed model name that only the wide closure of obs reaches is outside the rebuild.
    name = bypassed[0]
    wide = (dict(forward, WIDE_ONLY=forward["WIDE_ONLY"] | {name}), dict(reverse, WIDE_ONLY=reverse["WIDE_ONLY"] | {name}))
    reject("wide only", classify(ledger, *wide, pins), [name])
    print(f"REJECTED a BYPASSED entry that only the wide closure of obs reaches: {name} stays SELECTED OPEN")

    # Proof in one kernel only.
    empty = dict(reverse, PROOF={}, OPEN={}, ROOT="OPEN")
    moved = reject("no Lean 4.29.0 kernel run", classify(ledger, forward, empty, pins), selected)
    print(f"REJECTED proof in the Lean 4.36.0 kernel only: {len(moved)} SELECTED entries stay OPEN")
    empty = dict(forward, PROOF={}, OPEN={}, ROOT="OPEN")
    moved = reject("no Lean 4.36.0 kernel run", classify(ledger, empty, reverse, pins), selected)
    print(f"REJECTED proof in the Lean 4.29.0 kernel only: {len(moved)} SELECTED entries stay OPEN")
    for label, facts in (("4.36.0", forward), ("4.29.0", reverse)):
        side_only = sorted(n for n in selected if n not in facts["B"] and n not in facts["PROOF"])
        if side_only:
            other = dict(facts, ROOT="OPEN")
            args = (other, reverse) if label == "4.36.0" else (forward, other)
            moved = reject(f"open root in {label}", classify(ledger, *args, pins), side_only)
            print(f"REJECTED observable_transport open in the Lean {label} kernel: {len(moved)} entries only on"
                  f" that side stay OPEN")
        if RTYPE not in facts["PROOF"]:
            raise ValueError(f"no proof of execute_RTYPE in the Lean {label} kernel")
        other = dict(facts, PROOF={k: v for k, v in facts["PROOF"].items() if k != RTYPE})
        args = (other, reverse) if label == "4.36.0" else (forward, other)
        reject(f"no proof of execute_RTYPE in {label}", classify(ledger, *args, pins), [RTYPE])
        print(f"REJECTED missing proof of execute_RTYPE in the Lean {label} kernel: the entry stays OPEN")

    # The listed fault: take the instructions of a sample as the only reachable ones.
    for key, label in (("ONLYADD", "add x1, x1, x2"), ("ONLYHINT", "ntl.p1")):
        for version, report in (("4.29.0", base), ("4.36.0", target)):
            if SAMPLES[key] not in Path(report).read_text().splitlines():
                raise ValueError(f"the kernel did not refute the sample {label} on Lean {version}")
        sample, full = model_names(forward[key]), model_names(forward["S"])
        if forward[key] != reverse[key] or not sample < full:
            raise ValueError(f"unexpected closure of the sample {label}")
        other = classify(ledger, forward, reverse, pins, selected=forward[key])
        moved = status_changes(text, other)
        released = [n for n in moved if table[n][0] == "SELECTED"]
        if set(moved) != set(released):
            raise ValueError(f"the sample {label} changes rows outside SELECTED")
        if key == "ONLYHINT" and RTYPE not in released:
            raise ValueError("the sample ntl.p1 must release execute_RTYPE")
        if moved:
            shown = ", ".join(n.rsplit(".", 1)[-1] for n in released[:4])
            print(f"REJECTED sample {label}: {len(released)} SELECTED entries would become BYPASSED ({shown}, ...)"
                  f" and the kernel refutes the sample on both Lean versions")
        else:
            print(f"REJECTED sample {label}: the kernel refutes the sample on both Lean versions;"
                  f" its closure lacks {len(full - sample)} model names of obs, none of them a ledger entry")


def main(argv):
    if argv[:1] == ["--controls"]:
        controls(read_ledger(argv[1]), argv[2], argv[3], argv[4], argv[5], argv[6])
        return 0
    ledger, forward, reverse = read_ledger(argv[0]), read_facts(argv[1]), read_facts(argv[2])
    pins = (proved_on(argv[3]), proved_on(argv[4]))
    table = classify(ledger, forward, reverse, pins)
    Path(argv[5]).write_text(table)
    for (cls, status), n in sorted(counts(table).items()):
        print(f"CLASS {cls} {status}: {n}")
    print(f"PINS p0_sel on Lean 4.29.0: {pins[0]}, on Lean 4.36.0: {pins[1]};"
          f" observable_transport in the Lean 4.36.0 kernel {forward['ROOT']}, in the Lean 4.29.0 kernel"
          f" {reverse['ROOT']}")
    for label, facts, status in zip(("4.36.0", "4.29.0"), (forward, reverse), guards(forward, reverse)):
        covers = [cover for _, _, cover in facts["DOMAIN"]]
        print(f"GUARD p0_sel domain in the Lean {label} kernel: {status}; {len(covers)} changed names,"
              f" {covers.count('LIBRARY')} LIBRARY rows, {covers.count('PROVED')} proved model names,"
              f" {covers.count('UNCOVERED')} uncovered")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

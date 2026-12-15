"""Write a netlist as Lean source.

The generated file holds the same netlist twice. `netlist` is data that the Lean audit compares with
the Yosys JSON. The functions `n<id>` and the output functions are ordinary `BitVec` definitions for
later proofs. The theorem `correspondence` connects the two, so errors in the functions cannot pass.
"""

from __future__ import annotations

import re
from itertools import groupby

from .errors import unsupported
from .netlist import Cell, Netlist, Seg, Sig, sig_width

RESERVED = re.compile(
    r"(?:(?:n|t|r|e|s|o|c)\d+|env|i|h|hi|ho|outs|vals|netlist|valid|inputsOf|wellFormed|correspondence|Inputs"
    r"|at|by|def|do|else|end|example|fun|have|if|in|import|let|match|open|show|set_option|then|theorem"
    r"|variable|where|with|from|for|mut|return|section|namespace|deriving|instance|structure|class|universe"
    r"|private|protected|local|infix|notation|prefix|postfix|macro|syntax|axiom|abbrev|opaque|calc|nomatch"
    r"|unless|try|catch|finally|using|exists|forall|Type|Prop|Sort)"
)


def check_name(name: str) -> None:
    if not re.fullmatch(r"[a-z][A-Za-z0-9_]*", name) or RESERVED.fullmatch(name):
        raise unsupported("binding.name", f"{name!r} cannot be a Lean name here")


def emit(nl: Netlist, module: str, input_names: list[str], output_names: dict[str, str], header: str) -> str:
    """`input_names[k]` names input k. `output_names` maps each output port to a function name."""
    for name in [*input_names, *output_names.values()]:
        check_name(name)
    names = [*input_names, *output_names.values()]
    if len(set(names)) != len(names):
        raise unsupported("binding.name", "two ports have the same Lean name")
    base = len(nl.inputs)
    by_id = {c.id: c for c in nl.cells}

    def net_fn(k: int, _w: int) -> str:
        return f"i.{input_names[k]}" if k < base else f"(n{k} i)"

    def net_env(k: int, w: int) -> str:
        return f"(env {k} {w})"

    def net_vals(k: int, w: int) -> str:
        return f"(envOf (vals i) {k} {w})"

    out: list[str] = []
    put = out.append
    put(header)
    put("import SpinalLeanRtl.Lemmas\n")
    put("set_option maxRecDepth 100000")
    put("set_option linter.unusedVariables false\n")
    put(f"namespace {module}")
    put("open SpinalLean.Rtl\n")
    put("structure Inputs where")
    for name, (port, w) in zip(input_names, nl.inputs):
        put(f"  /-- `{port}` -/\n  {name} : BitVec {w}")
    put("")

    # 1. The netlist as data.
    for c in nl.cells:
        put(f"def c{c.id} : Cell := {_deep_cell(c)}")
    put("\ndef netlist : Netlist where")
    put(f'  top := "{nl.top}"')
    put("  inputs := [" + ", ".join(f'("{p}", {w})' for p, w in nl.inputs) + "]")
    put("  cells := [" + ", ".join(f"c{c.id}" for c in nl.cells) + "]")
    put("  outputs := [" + ", ".join(f'⟨"{p}", {w}, {_deep(s)}⟩' for p, w, s in nl.outputs) + "]\n")
    put("theorem wellFormed : netlist.wellFormed = true := by decide +kernel\n")

    # 2. The functions.
    for c in nl.cells:
        put(f"/-- `{c.type}` at {c.src or 'unknown'} -/")
        put(f"@[rtl_net] def n{c.id} (i : Inputs) : BitVec {c.width} := {_rhs(c, net_fn)}")
    put("")
    params = " ".join(f"({n} : BitVec {w})" for n, (_, w) in zip(input_names, nl.inputs))
    args = " ".join(input_names)
    struct = "⟨" + ", ".join(input_names) + "⟩"
    for port, w, sig in nl.outputs:
        fn = output_names[port]
        put(f"/-- Output `{port}`. -/")
        put(f"@[rtl_net] def {fn} {params} : BitVec {w} :=")
        put(f"  let i : Inputs := {struct}\n  {_shallow(sig, net_fn)}")
    put("")

    # 3. Every permitted valuation agrees with the functions.
    put("def inputsOf (env : Env) : Inputs := ⟨" + ", ".join(f"env {k} {w}" for k, (_, w) in enumerate(nl.inputs)) + "⟩\n")
    put("section\nvariable {env : Env} (h : netlist.Valid env)\ninclude h\n")
    for k, c in enumerate(nl.cells):
        goal = f"env {c.id} {c.width} = {_rhs(c, net_env)}"
        hole = ""
        if c.op == "pmux":
            put(f"theorem o{c.id} : Op.OneHot0 [{', '.join(_shallow(s, net_env) for s, _ in c.arms)}] :=")
            put(f"  {_one_hot(c, by_id, net_env)}")
            hole = f" (o{c.id} h)"
        put(f"theorem r{c.id} : {goal} := (h.cell (c := c{c.id}) {k} rfl){hole}")
        deps = [f"t{d} h" for d in sorted(c.reads()) if d >= base]
        put(f"theorem t{c.id} : env {c.id} {c.width} = n{c.id} (inputsOf env) := by")
        put(f"  have e := r{c.id} h")
        if deps:
            put(f"  rw [{', '.join(deps)}] at e")
        put("  exact e")
    put("\nend\n")

    # 4. The functions give a permitted valuation for every input.
    vals = [f"⟨{w}, i.{n}⟩" for n, (_, w) in zip(input_names, nl.inputs)] + [f"⟨{c.width}, n{c.id} i⟩" for c in nl.cells]
    put(f"def vals (i : Inputs) : List Val := [{', '.join(vals)}]\n")
    put("section\nvariable (i : Inputs)\n")
    for k, (n, (_, w)) in enumerate(zip(input_names, nl.inputs)):
        put(f"theorem e{k} : envOf (vals i) {k} {w} = i.{n} := envOf_eq rfl")
    for c in nl.cells:
        put(f"theorem e{c.id} : envOf (vals i) {c.id} {c.width} = n{c.id} i := envOf_eq rfl")
        put(f"theorem s{c.id} : c{c.id}.Holds (envOf (vals i)) := by")
        if c.op == "pmux":
            put("  intro _")
        put(f"  show envOf (vals i) {c.id} {c.width} = {_rhs(c, net_vals)}")
        put(f"  rw [{', '.join(f'e{d} i' for d in [c.id, *sorted(c.reads())])}] <;> rfl")
    chain = "⟨" + ", ".join([*(f"s{c.id} i" for c in nl.cells), "trivial"]) + "⟩" if nl.cells else "trivial"
    put("\ntheorem valid : netlist.Valid (envOf (vals i)) :=")
    put(f"  AllHold.mem (cs := netlist.cells) {chain}")
    put("\nend\n")

    # 5. The complete meaning of the RTL.
    put("/-- For every input, the RTL has exactly one output behaviour: the functions above. -/")
    put(f"theorem correspondence {params} (outs : List (String × Val)) :")
    runs_in = "[" + ", ".join(f'("{p}", ⟨{w}, {n}⟩)' for n, (p, w) in zip(input_names, nl.inputs)) + "]"
    runs_out = "[" + ", ".join(f'("{p}", ⟨{w}, {output_names[p]} {args}⟩)' for p, w, _ in nl.outputs) + "]"
    put(f"    netlist.Runs {runs_in} outs ↔\n      outs = {runs_out} := by")
    put("  constructor")
    put("  · rintro ⟨env, h, hi, ho⟩")
    env_in = "[" + ", ".join(f'("{p}", (⟨{w}, env {k} {w}⟩ : Val))' for k, (p, w) in enumerate(nl.inputs)) + "]"
    put(f"    have hi : {env_in} = {runs_in} := hi")
    for k in range(base):
        put(f"    obtain ⟨e{k}, hi⟩ := cons_inj hi")
    if base:
        put(f"    subst {' '.join(f'e{k}' for k in range(base))}")
    env_out = "[" + ", ".join(f'("{p}", (⟨{w}, {_shallow(s, net_env)}⟩ : Val))' for p, w, s in nl.outputs) + "]"
    put(f"    have ho : {env_out} = outs := ho")
    used = sorted({s.id for _, _, sig in nl.outputs for s in sig if s.id is not None})
    if any(d >= base for d in used):
        put(f"    rw [{', '.join(f't{d} h' for d in used if d >= base)}] at ho")
    put("    exact ho.symm")
    put("  · rintro rfl")
    put(f"    let i : Inputs := {struct}")
    put("    refine ⟨envOf (vals i), valid i, ?_, ?_⟩")
    vals_in = "[" + ", ".join(f'("{p}", (⟨{w}, {net_vals(k, w)}⟩ : Val))' for k, (p, w) in enumerate(nl.inputs)) + "]"
    put(f"    · show {vals_in} = _")
    put(f"      rw [{', '.join(f'e{k} i' for k in range(base))}] <;> rfl" if base else "      rfl")
    vals_out = "[" + ", ".join(f'("{p}", (⟨{w}, {_shallow(s, net_vals)}⟩ : Val))' for p, w, s in nl.outputs) + "]"
    put(f"    · show {vals_out} = _")
    put(f"      rw [{', '.join(f'e{d} i' for d in used)}] <;> rfl" if used else "      rfl")
    put(f"\nend {module}")
    return "\n".join(out) + "\n"


def _bool(b: bool) -> str:
    return "true" if b else "false"


def _join(sig: Sig, one, rep, cat) -> str:
    """Render a connection. Join equal neighbours, so that a sign extension stays readable."""
    parts: list[tuple[int, str]] = []
    for seg, run in groupby(sig):
        n = len(list(run))
        parts.append((n * seg.len, one(seg) if n == 1 else rep(seg.len, n, one(seg))))
    width, text = parts.pop()
    for w, part in reversed(parts):
        text = cat(w, width, part, text)
        width += w
    return text


def _deep(sig: Sig) -> str:
    def one(s: Seg) -> str:
        if s.id is None:
            return f"(.const {s.len} {s.value})"
        return f"(.net {s.id} {s.width})" if s.len == s.width else f"(.slice {s.id} {s.width} {s.lo} {s.len})"

    return _join(
        sig,
        one,
        lambda w, n, s: f"(@Sig.rep {w} {n} {s})",
        lambda w, v, hi, lo: f"(@Sig.cat {w} {v} {hi} {lo})",
    )


def _shallow(sig: Sig, net) -> str:
    def one(s: Seg) -> str:
        if s.id is None:
            return f"{s.value}#{s.len}"
        whole = net(s.id, s.width)
        return whole if s.len == s.width else f"({whole}.extractLsb' {s.lo} {s.len})"

    return _join(sig, one, lambda w, n, s: f"(BitVec.replicate {n} {s})", lambda w, v, hi, lo: f"({hi} ++ {lo})")


def _rhs(c: Cell, net) -> str:
    if c.op == "pmux":
        arms = ", ".join(f"({_shallow(s, net)}, {_shallow(b, net)})" for s, b in c.arms)
        return f"Op.pmux {_shallow(c.inputs['A'], net)} [{arms}]"
    ports = " ".join(_shallow(c.inputs[p], net) for p in ("A", "B", "S") if p in c.inputs)
    return f"Op.mux {ports}" if c.op == "mux" else f"Op.{c.op} {_bool(c.signed)} {c.width} {ports}"


def _deep_cell(c: Cell) -> str:
    name = '"' + c.name.replace("\\", "\\\\").replace('"', '\\"') + '"'
    if c.op == "mux":
        return f".mux {name} {c.id} {c.width} {_deep(c.inputs['A'])} {_deep(c.inputs['B'])} {_deep(c.inputs['S'])}"
    if c.op == "pmux":
        arms = ", ".join(f"({_deep(s)}, {_deep(b)})" for s, b in c.arms)
        return f".pmux {name} {c.id} {c.width} {_deep(c.inputs['A'])} [{arms}]"
    kind = "bin" if "B" in c.inputs else "un"
    widths = f"(wa := {sig_width(c.inputs['A'])})" + (f" (wb := {sig_width(c.inputs['B'])})" if kind == "bin" else "")
    ports = " ".join(_deep(c.inputs[p]) for p in ("A", "B") if p in c.inputs)
    return f".{kind} {name} .{c.op} {_bool(c.signed)} {c.id} {c.width} {widths} {ports}"


def _one_hot(c: Cell, by_id: dict[int, Cell], net) -> str:
    """Prove that the selects of a `$pmux` are exclusive.

    Yosys compares one `case` subject with constant labels. Each select is one `$eq` or a
    `$reduce_or` of several.
    """
    where = c.src or c.name

    def whole(sig: Sig) -> Cell | None:
        s = sig[0]
        return by_id.get(s.id) if len(sig) == 1 and s.id is not None and s.len == s.width else None

    def label(sig: Sig) -> tuple[Sig, int] | None:
        eq = whole(sig)
        if eq and eq.type == "$eq" and not eq.signed and eq.width == 1:
            b = eq.inputs["B"]
            if len(b) == 1 and b[0].id is None and sig_width(eq.inputs["A"]) == b[0].len:
                return eq.inputs["A"], b[0].value
        return None

    subject: Sig | None = None
    for s, _ in c.arms:
        cell = whole(s)
        first = label(s) or (label(cell.inputs["A"][:1]) if cell and cell.type == "$reduce_or" else None)
        if first:
            subject = first[0]
            break
    if subject is None:
        raise unsupported("pmux.selects", "cannot show that the $pmux selects are exclusive", where)
    width, x = sig_width(subject), _shallow(subject, net)

    def key(sig: Sig) -> tuple[str, list[int]]:
        """A proof of `Keyed x sig labels`."""
        found = label(sig)
        if found and found[0] == subject:
            return f"(Keyed.of_eq (r{sig[0].id} h) (keyed_eq {x} {found[1]}#{width}))", [found[1]]
        cell = whole(sig)
        if cell and cell.type == "$reduce_or" and not cell.signed and cell.width == 1:
            parts = [key((s,)) for s in cell.inputs["A"]]
            proof = f"(Keyed.any {parts[-1][0]})"
            for p, _ in reversed(parts[:-1]):
                proof = f"(KeyedAny.cat (Keyed.any {p}) {proof})"
            return f"(Keyed.of_eq (r{sig[0].id} h) (KeyedAny.reduceOr {proof}))", [v for _, vs in parts for v in vs]
        raise unsupported("pmux.selects", "cannot show that the $pmux selects are exclusive", where)

    keys = [key(s) for s, _ in c.arms]
    labels = [v for _, vs in keys for v in vs]
    if len(set(labels)) != len(labels):
        raise unsupported("pmux.selects", "a case label occurs twice", where)
    chain = "KeyedList.nil"
    for proof, _ in reversed(keys):
        chain = f"(KeyedList.cons {proof} {chain})"
    kss = "[" + ", ".join("[" + ", ".join(f"{v}#{width}" for v in vs) + "]" for _, vs in keys) + "]"
    return f"oneHot_of_keys (x := {x}) (kss := {kss}) {chain} (by decide +kernel)"

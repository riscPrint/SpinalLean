"""Run Yosys on one Verilog file and turn its JSON netlist into checked cells.

This module accepts a fixed list of cells. For each cell it checks every parameter against the real
connection widths. It accounts for every module section, port, net bit and cell, or it rejects the
design.
"""

from __future__ import annotations

import json
import re
import shutil
import subprocess
import tempfile
from dataclasses import dataclass, field
from pathlib import Path

from .errors import Reject, invalid, unsupported

# A different Yosys build may lower the same text differently. Review the change, then edit this pin.
YOSYS_VERSION = "0.64+174"
YOSYS_COMMIT = "18b832247"
YOSYS_SCRIPT = (
    "read_verilog -nosynthesis -noautowire rtl.v",
    "hierarchy -check -top {top}",
    "proc -noopt -norom",
    "flatten -noscopeinfo",
    "check -assert",
    "write_json netlist.json",
)

MAX_WIDTH = 128

UNARY = {
    "$pos": "pos", "$not": "not", "$neg": "neg", "$reduce_and": "reduceAnd", "$reduce_or": "reduceOr",
    "$reduce_bool": "reduceOr", "$reduce_xor": "reduceXor", "$reduce_xnor": "reduceXnor",
    "$logic_not": "logicNot",
}  # fmt: skip
BINARY = {
    "$and": "and", "$or": "or", "$xor": "xor", "$xnor": "xnor", "$add": "add", "$sub": "sub",
    "$logic_and": "logicAnd", "$logic_or": "logicOr", "$eq": "eq", "$ne": "ne", "$lt": "lt",
    "$le": "le", "$gt": "gt", "$ge": "ge",
}  # fmt: skip
SHIFT = {"$shl": "shl", "$sshl": "shl", "$shr": "shr", "$sshr": "sshr"}

# Yosys adds these itself. The source scan has already rejected attributes written by the user.
CELL_ATTRIBUTES = {"src", "full_case"}
NET_ATTRIBUTES = {"src", "single_bit_vector", "hdlname", "unused_bits"}


@dataclass(frozen=True)
class Seg:
    """Part of a connection: a constant (`id` is None) or bits `lo..lo+len` of a net."""

    len: int
    id: int | None = None
    width: int = 0
    lo: int = 0
    value: int = 0


Sig = tuple[Seg, ...]  # most significant part first


@dataclass
class Cell:
    name: str
    type: str
    op: str  # the Lean constructor, or "mux" or "pmux"
    signed: bool
    width: int
    inputs: dict[str, Sig]
    arms: list[tuple[Sig, Sig]] = field(default_factory=list)
    src: str = ""
    id: int = -1

    def reads(self) -> set[int]:
        sigs = [*self.inputs.values(), *(s for arm in self.arms for s in arm)]
        return {seg.id for sig in sigs for seg in sig if seg.id is not None}


@dataclass
class Netlist:
    top: str
    inputs: list[tuple[str, int]]  # input k is net k
    cells: list[Cell]  # in evaluation order; cell k is net len(inputs) + k
    outputs: list[tuple[str, int, Sig]]


def sig_width(sig: Sig) -> int:
    return sum(s.len for s in sig)


# ---------------------------------------------------------------- Yosys


def yosys_identity(yosys: str) -> str:
    try:
        out = subprocess.run([yosys, "--version"], capture_output=True, text=True, timeout=60)
    except OSError as e:
        raise Reject("UNKNOWN", "tool.yosys", f"cannot run Yosys: {e}") from e
    version = out.stdout.strip()
    if not version.startswith(f"Yosys {YOSYS_VERSION} (git sha1 {YOSYS_COMMIT}"):
        raise Reject("UNKNOWN", "tool.yosys-version", f"expected {YOSYS_VERSION} {YOSYS_COMMIT}, found: {version}")
    return version


def run_yosys(yosys: str, rtl: bytes, top: str, timeout: int = 600) -> bytes:
    """Run the fixed script in an empty directory, so that paths cannot affect the result."""
    if not re.fullmatch(r"[A-Za-z_]\w*", top):
        raise invalid("binding.top", f"bad module name {top!r}")
    with tempfile.TemporaryDirectory(prefix="spinallean-rtl-") as tmp:
        (Path(tmp) / "rtl.v").write_bytes(rtl)
        script = "; ".join(YOSYS_SCRIPT).format(top=top)
        # `-e .` turns every warning into an error.
        cmd = [shutil.which(yosys) or yosys, "-q", "-e", ".", "-p", script]
        try:
            run = subprocess.run(cmd, cwd=tmp, capture_output=True, text=True, timeout=timeout)
        except subprocess.TimeoutExpired as e:
            raise Reject("TIMEOUT", "tool.yosys-timeout", f"Yosys did not finish in {timeout} s") from e
        if run.returncode != 0:
            text = (run.stderr + run.stdout).strip()
            where = re.search(r"rtl\.v:\d+", text)
            raise unsupported("yosys.error", text[-2000:], where and where.group())
        return (Path(tmp) / "netlist.json").read_bytes()


# ---------------------------------------------------------------- JSON checks


def _no_duplicates(pairs):
    out = dict(pairs)
    if len(out) != len(pairs):
        raise invalid("json.duplicate", "the JSON netlist has a duplicate key")
    return out


def _param(params: dict, name: str, where: str) -> int:
    value = params.get(name)
    if not isinstance(value, str) or not re.fullmatch(r"[01]+", value):
        raise unsupported("cell.parameter", f"parameter {name} is {value!r}", where)
    return int(value, 2)


def _src(attributes: dict) -> str:
    return re.sub(r"[^\w.:|\-]", "?", str(attributes.get("src", "")))


def read_netlist(data: bytes, top: str, input_order: list[str]) -> Netlist:
    modules = json.loads(data, object_pairs_hook=_no_duplicates)["modules"]
    if set(modules) != {top}:
        raise unsupported("module.count", f"expected only {top}, found {sorted(modules)}")
    mod = modules[top]
    for key, value in mod.items():
        if key in ("memories", "processes"):
            if value:
                raise unsupported(f"module.{key}", f"the design contains {key}")
        elif key not in ("attributes", "ports", "cells", "netnames", "parameter_default_values"):
            raise unsupported("module.section", f"unknown JSON section {key}")

    drivers: dict[int, tuple[int, int]] = {}
    widths: dict[int, int] = {}
    names: dict[int, str] = {}

    def check_width(width: int, what: str, where: str) -> None:
        if not 1 <= width <= MAX_WIDTH:
            raise unsupported("width.range", f"{what} has width {width}; accepted: 1 to {MAX_WIDTH}", where)

    def drive(key: int, name: str, bits: list, where: str) -> None:
        widths[key], names[key] = len(bits), name
        for off, bit in enumerate(bits):
            if not isinstance(bit, int):
                raise invalid("net.constant-driver", f"{name} drives constant {bit!r}", where)
            if bit in drivers:
                raise invalid("net.multiple-drivers", f"{name} and {names[drivers[bit][0]]} drive one bit", where)
            drivers[bit] = (key, off)

    def resolve(bits: list, what: str, where: str) -> Sig:
        """Join adjacent bits into segments, from the least significant bit."""
        segs: list[Seg] = []
        for bit in bits:
            if isinstance(bit, str):
                if bit not in ("0", "1"):
                    raise unsupported("net.unknown-bit", f"{what} has a constant {bit} bit", where)
                last = segs[-1] if segs else None
                if last and last.id is None:
                    segs[-1] = Seg(last.len + 1, value=last.value | int(bit) << last.len)
                else:
                    segs.append(Seg(1, value=int(bit)))
                continue
            if bit not in drivers:
                raise invalid("net.undriven", f"{what} reads an undriven bit", where)
            key, off = drivers[bit]
            last = segs[-1] if segs else None
            if last and last.id == key and last.lo + last.len == off:
                segs[-1] = Seg(last.len + 1, key, widths[key], last.lo)
            else:
                segs.append(Seg(1, key, widths[key], off))
        return tuple(reversed(segs))

    # Ports. Temporary keys: input k is k, and cell k is len(inputs) + k.
    ports = mod["ports"]
    for name, port in ports.items():
        if port["direction"] not in ("input", "output"):
            raise unsupported("port.direction", f"port {name} is {port['direction']}")
        check_width(len(port["bits"]), f"port {name}", name)
        if port.get("signed"):
            raise unsupported("port.signed", f"port {name} is signed; bind an unsigned port")
    actual = [n for n, p in ports.items() if p["direction"] == "input"]
    if sorted(actual) != sorted(input_order):
        raise invalid("binding.inputs", f"the module inputs are {sorted(actual)}, the binding has {sorted(input_order)}")
    inputs = [(n, len(ports[n]["bits"])) for n in input_order]
    for k, (name, _) in enumerate(inputs):
        drive(k, name, ports[name]["bits"], name)

    raw = list(mod["cells"].items())
    for k, (name, cell) in enumerate(raw):
        where = _src(cell["attributes"]) or name
        if cell["type"] not in UNARY | BINARY | SHIFT and cell["type"] not in ("$mux", "$pmux"):
            raise unsupported("cell.type", f"cell {cell['type']} is not supported", where)
        extra = set(cell["attributes"]) - CELL_ATTRIBUTES
        if extra:
            raise unsupported("cell.attribute", f"cell attributes {sorted(extra)}", where)
        y = cell["connections"].get("Y")
        if y is None:
            raise invalid("cell.ports", f"{name} has no output", where)
        check_width(len(y), f"the output of {cell['type']}", where)
        drive(len(inputs) + k, name, y, where)

    cells = []
    for k, (name, cell) in enumerate(raw):
        cells.append(_read_cell(name, cell, resolve, check_width))
        cells[-1].id = len(inputs) + k

    outputs = []
    for name, port in ports.items():
        if port["direction"] == "output":
            outputs.append((name, len(port["bits"]), resolve(port["bits"], f"output {name}", name)))
    for name, net in mod["netnames"].items():
        extra = set(net["attributes"]) - NET_ATTRIBUTES
        if extra:
            raise unsupported("net.attribute", f"net {name} has attributes {sorted(extra)}", _src(net["attributes"]))
        resolve(net["bits"], f"net {name}", _src(net["attributes"]) or name)

    return _order(Netlist(top, inputs, cells, outputs))


def _read_cell(name: str, cell: dict, resolve, check_width) -> Cell:
    kind, params, conns = cell["type"], cell["parameters"], cell["connections"]
    src = _src(cell["attributes"])
    where = src or name

    def expect(want_params: dict[str, int], want_ports: set[str]) -> None:
        if set(params) != set(want_params) or set(conns) != want_ports:
            raise unsupported("cell.shape", f"{kind} has parameters {sorted(params)} and ports {sorted(conns)}", where)
        for key, value in want_params.items():
            if _param(params, key, where) != value:
                raise invalid("cell.width", f"{kind} parameter {key} is {_param(params, key, where)}, not {value}", where)

    sigs = {p: resolve(b, f"{kind} port {p}", where) for p, b in conns.items() if p != "Y"}
    width = len(conns["Y"])
    size = {p: len(b) for p, b in conns.items()}

    if kind == "$mux":
        expect({"WIDTH": width}, {"A", "B", "S", "Y"})
        if (size["A"], size["B"], size["S"]) != (width, width, 1):
            raise invalid("cell.width", f"$mux port widths are {size}", where)
        return Cell(name, kind, "mux", False, width, sigs, src=src)

    if kind == "$pmux":
        n = size.get("S", 0)
        expect({"WIDTH": width, "S_WIDTH": n}, {"A", "B", "S", "Y"})
        if size["A"] != width or size["B"] != n * width or n < 1:
            raise invalid("cell.width", f"$pmux port widths are {size}", where)
        arms = [
            (
                resolve(conns["S"][k : k + 1], "$pmux port S", where),
                resolve(conns["B"][k * width : (k + 1) * width], "$pmux port B", where),
            )
            for k in range(n)
        ]
        return Cell(name, kind, "pmux", False, width, {"A": sigs["A"]}, arms, src)

    for p in sigs:
        check_width(size[p], f"{kind} port {p}", where)
    signed = _param(params, "A_SIGNED", where)
    if signed > 1:
        raise invalid("cell.parameter", "A_SIGNED is not a flag", where)
    if kind in UNARY:
        expect({"A_SIGNED": signed, "A_WIDTH": size.get("A", 0), "Y_WIDTH": width}, {"A", "Y"})
        return Cell(name, kind, UNARY[kind], bool(signed), width, sigs, src=src)
    b_signed = _param(params, "B_SIGNED", where)
    want = {"A_SIGNED": signed, "A_WIDTH": size.get("A", 0), "B_SIGNED": b_signed, "B_WIDTH": size.get("B", 0), "Y_WIDTH": width}
    expect(want, {"A", "B", "Y"})
    if b_signed != (0 if kind in SHIFT else signed):
        raise unsupported("cell.signedness", f"{kind} has A_SIGNED={signed} and B_SIGNED={b_signed}", where)
    return Cell(name, kind, (BINARY | SHIFT)[kind], bool(signed), width, sigs, src=src)


def _order(nl: Netlist) -> Netlist:
    """Sort cells so that each one reads only earlier nets. Keep the Yosys order where possible."""
    base = len(nl.inputs)
    by_id = {c.id: c for c in nl.cells}
    new_id = {k: k for k in range(base)}
    done: list[Cell] = []
    state: dict[int, int] = {}
    for root in nl.cells:
        stack = [(root, iter(sorted(root.reads())))] if root.id not in state else []
        state.setdefault(root.id, 1)
        while stack:
            cell, pending = stack[-1]
            for dep in pending:
                if dep < base or state.get(dep) == 2:
                    continue
                if state.get(dep) == 1:
                    raise unsupported("net.loop", "combinational loop", by_id[dep].src or by_id[dep].name)
                state[dep] = 1
                stack.append((by_id[dep], iter(sorted(by_id[dep].reads()))))
                break
            else:
                stack.pop()
                state[cell.id] = 2
                new_id[cell.id] = base + len(done)
                done.append(cell)

    def move(sig: Sig) -> Sig:
        return tuple(s if s.id is None else Seg(s.len, new_id[s.id], s.width, s.lo) for s in sig)

    for cell in done:
        cell.id = new_id[cell.id]
        cell.inputs = {p: move(s) for p, s in cell.inputs.items()}
        cell.arms = [(move(s), move(b)) for s, b in cell.arms]
    return Netlist(nl.top, nl.inputs, done, [(n, w, move(s)) for n, w, s in nl.outputs])

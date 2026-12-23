"""Inputs outside the subset. Each one must stop with a stable code."""

import copy
import json

import pytest
import support

from spinallean_rtl import cli
from spinallean_rtl.binding import check_contract, read_binding
from spinallean_rtl.errors import Reject
from spinallean_rtl.netlist import read_netlist, run_yosys
from spinallean_rtl.source import check_source

HEAD = "module T (input wire [3:0] io_a, input wire [3:0] io_b, output wire [3:0] io_y);\n"
BIND = support.binding("T", {"a": 4, "b": 4}, {"y": 4})


def code(text: str, tmp_path, bind=BIND) -> str:
    with pytest.raises(Reject) as e:
        support.lower(tmp_path, text, bind)
    assert not (tmp_path / "DUT.lean").exists()
    return e.value.code


SOURCE = {
    "source.directive": "`ifdef SYNTHESIS\nassign io_y = io_a;\n`else\nassign io_y = io_b;\n`endif\n",
    "source.pragma": "assign io_y = io_a; // synopsys translate_off\n",
    "source.attribute": "(* keep *) assign io_y = io_a;\n",
    "source.string": 'assign io_y = "a";\n',
    "source.escaped-name": "wire \\x+y ; assign io_y = io_a;\n",
    "source.system-task": "assign io_y = $clog2(io_a);\n",
    "source.unknown-bit": "assign io_y = 4'b10x1;\n",
    "source.hash": "assign #1 io_y = io_a;\n",
    "source.sensitivity": "reg [3:0] r; always @(io_a) r = io_a & io_b; assign io_y = r;\n",
    "source.event": "reg [3:0] r; always @(*) begin @(*) r = io_a; end assign io_y = r;\n",
    "source.keyword": "reg [3:0] r; initial r = 4'h0; assign io_y = r;\n",
}


@pytest.mark.parametrize("want", SOURCE)
def test_source_scan(want, tmp_path):
    assert code(HEAD + SOURCE[want] + "endmodule\n", tmp_path) == want


@pytest.mark.parametrize("word", ["casez", "casex", "inout", "function", "while", "posedge", "wand", "generate"])
def test_source_keywords(word):
    with pytest.raises(Reject) as e:
        check_source(f"module T;\n\n{word}\n")
    assert (e.value.code, e.value.where) == ("source.keyword", "rtl.v:3")


def test_source_accepts_comments_and_timescale():
    check_source("`timescale 1ns/1ps\n// initial `define 4'bx\n/* casez\n # */ module T; endmodule\n")


YOSYS = {
    "multiply": ("assign io_y = io_a * io_b;", "cell.type"),
    "divide": ("assign io_y = io_a / io_b;", "cell.type"),
    "power": ("assign io_y = io_a ** io_b;", "cell.type"),
    "variable-index": ("assign io_y = {3'b000,io_a[io_b[1:0]]};", "cell.type"),
    "case-equality": ("assign io_y = {3'b000,(io_a === io_b)};", "cell.type"),
    "latch": ("reg [3:0] r; always @(*) begin if(io_b[0]) begin r = io_a; end end assign io_y = r;", "cell.type"),
    "loop": ("wire [3:0] w; assign w = (w ^ io_a); assign io_y = w;", "yosys.error"),
    "two-drivers": ("assign io_y = io_a; assign io_y = io_b;", "yosys.error"),
    "undriven": ("wire [3:0] w; assign io_y = (io_a & w);", "yosys.error"),
    "undeclared": ("assign io_y = io_c;", "yosys.error"),
    "out-of-range": ("assign io_y = {3'b000,io_a[7]};", "yosys.error"),
    "missing-module": ("Other u (.io_y (io_y));", "yosys.error"),
    "memory": ("reg [3:0] m [0:3]; assign io_y = m[io_a[1:0]];", "module.memories"),
    "syntax": ("assign io_y = ;", "yosys.error"),
    # Yosys drops the unreachable default and leaves `x` for "no match".
    "all-labels": (
        "reg [3:0] r; always @(*) case(io_b[0]) 1'b0 : r = io_a; 1'b1 : r = io_b; default : r = 4'h0; endcase "
        "assign io_y = r;",
        "net.unknown-bit",
    ),
    # Yosys gives the inner result the value `x` in the branches that do not use it.
    "nested-if": (
        "reg [3:0] r; always @(*) begin r = io_a; if(io_b[0]) begin r = 4'h1; end "
        "else if(io_b[1]) begin r = 4'h2; end end assign io_y = r;",
        "net.unknown-bit",
    ),
    "too-wide": ("wire [199:0] w; assign w = ({200{io_a[0]}} + 200'd1); assign io_y = w[3:0];", "width.range"),
}


@pytest.mark.parametrize("name", YOSYS)
def test_design_outside_subset(name, tmp_path):
    body, want = YOSYS[name]
    assert code(f"{HEAD}{body}\nendmodule\n", tmp_path) == want


@pytest.fixture(scope="module")
def mini_json():
    return run_yosys("yosys", support.MINI.encode(), "MiniAlu")


def first(mod, kind):
    return next(c for c in mod["cells"].values() if c["type"] == kind)


def edit(kind, part, key, value):
    return lambda m: first(m, kind)[part].__setitem__(key, value)


def set_bit(kind, port, value):
    return lambda m: first(m, kind)["connections"][port].__setitem__(0, value)


def duplicate_driver(m):
    first(m, "$add")["connections"]["Y"][0] = first(m, "$not")["connections"]["Y"][0]


def duplicate_label(m):
    eqs = [c for c in m["cells"].values() if c["type"] == "$eq" and len(c["connections"]["A"]) == 5]
    eqs[0]["connections"]["B"] = eqs[1]["connections"]["B"]


def other_subject(m):
    eqs = [c for c in m["cells"].values() if c["type"] == "$eq" and len(c["connections"]["A"]) == 5]
    eqs[-1]["connections"]["A"] = first(m, "$not")["connections"]["A"][:5]


TAMPER = {
    "unknown cell": (edit("$xor", "attributes", "keep", "1"), "cell.attribute"),
    "parameter is wrong": (edit("$add", "parameters", "A_WIDTH", f"{63:032b}"), "cell.width"),
    "parameter is unknown": (edit("$add", "parameters", "A_WIDTH", "x" * 32), "cell.parameter"),
    "parameter is extra": (edit("$add", "parameters", "EXTRA", "1"), "cell.shape"),
    "mixed signs": (edit("$add", "parameters", "B_SIGNED", "1"), "cell.signedness"),
    "signed shift amount": (edit("$sshr", "parameters", "B_SIGNED", "1"), "cell.signedness"),
    "connection is extra": (edit("$add", "connections", "C", ["0"]), "cell.shape"),
    "x operand": (set_bit("$add", "A", "x"), "net.unknown-bit"),
    "z operand": (set_bit("$mux", "S", "z"), "net.unknown-bit"),
    "undriven operand": (set_bit("$add", "A", 999999), "net.undriven"),
    "constant output": (set_bit("$add", "Y", "0"), "net.constant-driver"),
    "two drivers": (duplicate_driver, "net.multiple-drivers"),
    "memory": (lambda m: m.__setitem__("memories", {"m": {}}), "module.memories"),
    "new section": (lambda m: m.__setitem__("extra", {}), "module.section"),
    "inout port": (lambda m: m["ports"]["io_out"].__setitem__("direction", "inout"), "port.direction"),
    "net attribute": (lambda m: m["netnames"]["slt"]["attributes"].__setitem__("init", "0"), "net.attribute"),
}
ORDER = [p["port"] for p in support.MINI_BINDING["inputs"]]


@pytest.mark.parametrize("name", TAMPER)
def test_netlist_outside_subset(name, mini_json):
    design = json.loads(mini_json)
    change, want = TAMPER[name]
    change(design["modules"]["MiniAlu"])
    with pytest.raises(Reject) as e:
        read_netlist(json.dumps(design).encode(), "MiniAlu", ORDER)
    assert e.value.code == want


def test_loop_in_netlist(mini_json):
    design = json.loads(mini_json)
    add = first(design["modules"]["MiniAlu"], "$add")
    add["connections"]["A"] = add["connections"]["Y"]
    with pytest.raises(Reject) as e:
        read_netlist(json.dumps(design).encode(), "MiniAlu", ORDER)
    assert e.value.code == "net.loop"


@pytest.mark.parametrize("change", [duplicate_label, other_subject])
def test_pmux_selects_must_be_exclusive(change, tmp_path, mini_json, monkeypatch):
    """Yosys leaves `$pmux` undefined for two active selects, so the proof of exclusion is required."""
    design = json.loads(mini_json)
    change(design["modules"]["MiniAlu"])
    monkeypatch.setattr(cli, "run_yosys", lambda *a: json.dumps(design).encode())
    assert code(support.MINI, tmp_path, support.MINI_BINDING) == "pmux.selects"


def test_duplicate_json_key():
    with pytest.raises(Reject) as e:
        read_netlist(b'{"modules": {"T": {}, "T": {}}}', "T", [])
    assert e.value.code == "json.duplicate"


def bind_with(change):
    bind = copy.deepcopy(support.MINI_BINDING)
    change(bind)
    return bind


@pytest.mark.parametrize(
    "change, want",
    [
        (lambda b: b["unobserved"].pop(), "binding.outputs"),
        (lambda b: b["inputs"].pop(), "binding.inputs"),
        (lambda b: b["inputs"][0].__setitem__("width", 4), "binding.inputs"),
        (lambda b: b["outputs"][0].__setitem__("width", 32), "binding.outputs"),
        (lambda b: b["outputs"][0].__setitem__("port", "io_adder_out"), "binding.duplicate"),
        (lambda b: b["inputs"][0].__setitem__("name", "n12"), "binding.name"),
        (lambda b: b["inputs"][0].__setitem__("name", "in1"), "binding.name"),
        (lambda b: b.__setitem__("extra", 1), "binding.schema"),
        (lambda b: b.__setitem__("top", "x; shell"), "binding.top"),
    ],
)
def test_bad_binding(change, want, tmp_path):
    assert code(support.MINI, tmp_path, bind_with(change)) == want


def test_contract_ports_are_fixed():
    contract = json.loads(support.CONTRACT.read_text())
    approved = dict(support.MINI_BINDING, top="RocketALU")
    check_contract(read_binding(approved), contract)
    with pytest.raises(Reject, match="physical port map"):
        check_contract(read_binding(support.MINI_BINDING), contract)

    def wrong_output(b):
        b["outputs"][0]["port"] = "io_adder_out"
        b["unobserved"][0]["port"] = "io_out"

    def wrong_inputs(b):
        b["inputs"][2]["port"], b["inputs"][3]["port"] = "io_in2", "io_in1"

    def hide_output(b):
        # Observe the adder instead of the real result. Widths agree, names do not.
        b["outputs"][0]["name"] = "adder"

    def extra_output(b):
        b["outputs"].append({"name": "cmp", **b["unobserved"].pop()})

    for change in (wrong_output, wrong_inputs, hide_output, extra_output, lambda b: b["inputs"].pop()):
        with pytest.raises(Reject) as e:
            check_contract(read_binding(dict(bind_with(change), top="RocketALU")), contract)
        assert e.value.code == "binding.contract"


def test_other_yosys_version_is_rejected(tmp_path):
    fake = tmp_path / "yosys"
    fake.write_text("#!/bin/sh\necho 'Yosys 0.63 (git sha1 0000000)'\n")
    fake.chmod(0o755)
    with pytest.raises(Reject) as e:
        cli.yosys_identity(str(fake))
    assert e.value.code == "tool.yosys-version"


def test_exit_codes(tmp_path, capsys):
    rtl, bind = tmp_path / "t.v", tmp_path / "b.json"
    bind.write_text(json.dumps(BIND))
    args = ["lower", "--rtl", str(rtl), "--binding", str(bind), "--module", "T", "--out", str(tmp_path / "out")]
    for body, want in (("assign io_y = io_a;", 0), ("assign io_y = io_a * io_b;", 2)):
        rtl.write_text(f"{HEAD}{body}\nendmodule\n")
        assert cli.main(args) == want
    report = json.loads(capsys.readouterr().out.split("\n}\n")[1] + "\n}")
    assert report == {"status": "UNSUPPORTED", "code": "cell.type", "message": "cell $mul is not supported", "where": report["where"]}
    assert report["where"].startswith("rtl.v:2")
    assert cli.main([*args[:-1], str(tmp_path / "out"), "--contract", str(tmp_path / "missing.json")]) == 1


# The audit repeats the reader rules that the Lean literal cannot show (SL-A4). Each change is made
# to the real MiniAlu netlist after lowering, so only the audit sees it. `None` means that
# `netlist.py` accepts the change. Only the source scan stops those inputs; see the README.
POLICY = {
    "signed input": (lambda m: m["ports"]["io_in1"].__setitem__("signed", 1), "port.signed", "port io_in1 is signed"),
    "signed output": (lambda m: m["ports"]["io_out"].__setitem__("signed", 1), "port.signed", "port io_out is signed"),
    "cell attribute": (edit("$xor", "attributes", "keep", "1"), "cell.attribute", "the cell has attribute keep"),
    "net attribute": (
        lambda m: m["netnames"]["slt"]["attributes"].__setitem__("init", "0"),
        "net.attribute",
        "net slt: the net has attribute init",
    ),
    "module attribute": (lambda m: m["attributes"].__setitem__("blackbox", "1"), None, "module has attribute blackbox"),
    "dynports value": (
        lambda m: m["attributes"].__setitem__("dynports", "00000000000000000000000000000010"),
        None,
        "module attribute dynports is",
    ),
    "parameter": (lambda m: m.__setitem__("parameter_default_values", {"K": "0011"}), None, "module has parameters"),
}


@pytest.fixture(scope="module")
def mini_view(tmp_path_factory, lean):
    design = support.lower(tmp_path_factory.mktemp("mini"), support.MINI, support.MINI_BINDING)
    lean.compile(design.directory / "DUT.lean")
    return design.directory


def audit_text(lean, directory, name: str, text: str) -> str:
    path = directory / f"{name.replace(' ', '-')}.json"
    path.write_text(text)
    with pytest.raises(Reject) as e:
        lean.audit(directory, "DUT", path)
    assert e.value.code == "audit.failed"
    return e.value.message


def test_audit_accepts_the_unchanged_netlist(lean, mini_view):
    assert lean.audit(mini_view, "DUT", mini_view / "netlist.json").startswith("audit ok:")


@pytest.mark.parametrize("name", POLICY)
def test_audit_applies_reader_policy(name, lean, mini_view):
    change, python, message = POLICY[name]
    design = json.loads((mini_view / "netlist.json").read_text())
    change(design["modules"]["MiniAlu"])
    text = json.dumps(design)
    if python is None:
        read_netlist(text.encode(), "MiniAlu", ORDER)
    else:
        with pytest.raises(Reject) as e:
            read_netlist(text.encode(), "MiniAlu", ORDER)
        assert e.value.code == python
    assert message in audit_text(lean, mini_view, name, text)


def test_audit_rejects_duplicate_keys(lean, mini_view):
    """Edit the text, because a JSON library would merge the two keys."""
    raw = (mini_view / "netlist.json").read_text()
    for old, new in (('"modules": {', '"modules": {"MiniAlu": {}, '), ('"A_SIGNED": ', '"A_SIGNED": "0", "A_SIGNED": ')):
        text = raw.replace(old, new, 1)
        with pytest.raises(Reject) as e:
            read_netlist(text.encode(), "MiniAlu", ORDER)
        assert e.value.code == "json.duplicate"
        assert "duplicate object key" in audit_text(lean, mini_view, "duplicate", text)


def test_audit_policy_on_hand_written_netlists(tmp_path, lean):
    """Zero and too large widths cannot pass `netlist.py`. Hand-written pairs test the audit alone."""
    source = support.FIXTURES.parent / "lean/AuditPolicy.lean"
    (tmp_path / source.name).write_text(source.read_text())
    lean.compile(tmp_path / source.name)


# Yosys adds the module attribute `dynports` when a `localparam` gives the range of a port, a wire or a
# reg, in either port style. The netlist is the same as with a literal range, so the audit accepts it.
NON_ANSI = "module T (io_a, io_b, io_y);\n"
LOCALPARAM = {
    "non-ANSI ports": NON_ANSI + "  localparam W = 8;\n  input [W-1:0] io_a;\n  input [W-1:0] io_b;\n"
    "  output [W-1:0] io_y;\n  assign io_y = io_a ^ io_b;\nendmodule\n",
    "non-ANSI wire": NON_ANSI + "  localparam W = 8;\n  input [7:0] io_a;\n  input [7:0] io_b;\n  output [7:0] io_y;\n"
    "  wire [W-1:0] t;\n  assign t = io_a ^ io_b;\n  assign io_y = t;\nendmodule\n",
    "ANSI wire": "module T (input [7:0] io_a, input [7:0] io_b, output [7:0] io_y);\n  localparam W = 8;\n"
    "  wire [W-1:0] t;\n  assign t = io_a ^ io_b;\n  assign io_y = t;\nendmodule\n",
}


@pytest.mark.parametrize("name", LOCALPARAM)
def test_audit_accepts_yosys_dynports(name, tmp_path, lean):
    text = LOCALPARAM[name]
    design = support.lower(tmp_path, text, support.binding("T", {"a": 8, "b": 8}, {"y": 8}))
    support.prove(design, lean)
    attributes = json.loads(design.directory.joinpath("netlist.json").read_text())["modules"]["T"]["attributes"]
    assert attributes["dynports"] == "00000000000000000000000000000001"
    assert design.manifest["lowering"] == {"status": "LOWERED", "kernelChecked": True, "audited": True}
    support.assert_same_as_verilator(design, lean, [(0, 0), (0xA5, 0x0F), (0xFF, 0x01), (0x80, 0x7F)])


def test_source_scan_rejects_a_written_dynports():
    with pytest.raises(Reject) as e:
        check_source("(* dynports = 1 *)\nmodule T (input io_a, output io_y);\n  assign io_y = io_a;\nendmodule\n")
    assert (e.value.code, e.value.where) == ("source.attribute", "rtl.v:1")

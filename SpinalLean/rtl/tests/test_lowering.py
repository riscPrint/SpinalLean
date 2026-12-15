"""Accepted designs: proofs, agreement with Verilator and detection of wrong hardware."""

import itertools
import json
import random
import re
from dataclasses import replace

import pytest
import support
from fixtures import cells

from spinallean_rtl import cli, emit, netlist
from spinallean_rtl.errors import Reject

MASK = 2**64 - 1
CORNERS = [0, 1, 2, 31, 32, 63, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 1 << 32, 1 << 63, (1 << 63) - 1, MASK]


def alu_vectors() -> list[tuple[int, ...]]:
    """Inputs (fn, dw, in1, in2): all controls with corner operands, then seeded random operands."""
    rng = random.Random(20261215)
    out = [(fn, dw, a, b) for fn in range(32) for dw in (0, 1) for a in CORNERS for b in CORNERS]
    out += [(rng.randrange(32), rng.randrange(2), rng.getrandbits(64), rng.getrandbits(64)) for _ in range(4000)]
    return out


def compile_proofs(design, lean):
    proofs = design.directory / "FixtureProofs.lean"
    proofs.write_text((support.FIXTURES.parent / "lean/FixtureProofs.lean").read_text())
    lean.compile(proofs)


def test_mini_alu(tmp_path, lean):
    design = support.prove(support.lower(tmp_path, support.MINI, support.MINI_BINDING), lean)
    assert design.manifest["lowering"] == {"status": "LOWERED", "kernelChecked": True, "audited": True}
    assert design.manifest["obligations"] == {"rtl-correspondence": "UNKNOWN"}
    total = sum(row["count"] for row in design.manifest["cells"]["census"])
    cells_json = json.loads((tmp_path / "netlist.json").read_text())["modules"]["MiniAlu"]["cells"]
    assert total == design.manifest["cells"]["total"] == len(cells_json)
    compile_proofs(design, lean)
    for name in ("add", "addw"):
        lean.axioms(tmp_path, "FixtureProofs", f"DUT.{name}")
    support.assert_same_as_verilator(design, lean, alu_vectors())


def test_every_operator_exhaustively(tmp_path, lean):
    text, widths = cells.source()
    bind = support.binding("Cells", {"a": 3, "b": 2}, {f"y{k}": w for k, w in enumerate(widths)})
    design = support.prove(support.lower(tmp_path, text, bind), lean)
    used = {row["type"] for row in design.manifest["cells"]["census"]}
    supported = set(netlist.UNARY) | set(netlist.BINARY) | set(netlist.SHIFT) | {"$mux", "$pmux"}
    assert supported - used == {"$pmux"}  # test_case_statements_and_hierarchy covers `$pmux`
    support.assert_same_as_verilator(design, lean, list(itertools.product(range(8), range(4))))


def test_case_statements_and_hierarchy(tmp_path, lean):
    text = (support.FIXTURES / "cases.v").read_text()
    bind = support.binding("Cases", {"s": 3, "a": 2}, {n: 2 for n in ("many", "repeated", "bit", "chain", "child")})
    design = support.prove(support.lower(tmp_path, text, bind), lean)
    assert "$pmux" in {row["type"] for row in design.manifest["cells"]["census"]}
    support.assert_same_as_verilator(design, lean, list(itertools.product(range(8), range(4))))


def test_wires_only(tmp_path, lean):
    text = "module W (input wire [2:0] io_a, output wire [3:0] io_y, output wire io_z);\n"
    text += "assign io_y = {io_a[0],io_a};\nassign io_z = 1'b1;\nendmodule\n"
    design = support.prove(support.lower(tmp_path, text, support.binding("W", {"a": 3}, {"y": 4, "z": 1})), lean)
    assert design.manifest["cells"]["total"] == 0
    support.assert_same_as_verilator(design, lean, [(a,) for a in range(8)])


# name: (old text, new text, (fn, dw, in1, in2), correct result, the operation proof that must fail)
MUTANTS = {
    "addw-zero-extension": ("{32{out_1[31]}}", "{32{1'b0}}", (0, 0, 0x7FFFFFFF, 1), 0xFFFFFFFF80000000, "addw"),
    "addw-wrong-sign-bit": ("{32{out_1[31]}}", "{32{out_1[30]}}", (0, 0, 0x7FFFFFFF, 1), 0xFFFFFFFF80000000, "addw"),
    "carry-dropped": (
        "(io_in1 + in2_inv)",
        "{(io_in1[63:32] + in2_inv[63:32]),(io_in1[31:0] + in2_inv[31:0])}",
        (0, 1, 0xFFFFFFFF, 1), 1 << 32, "add",
    ),
    "add-ignores-top-bit": ("(io_in1 + in2_inv)", "(io_in1[62:0] + in2_inv)", (0, 1, 1 << 63, 0), 1 << 63, "add"),
    "subtract-for-add": ("(io_fn[3] ? (~ io_in2)", "((! io_fn[3]) ? (~ io_in2)", (0, 1, 5, 3), 8, "add"),
    "add-label-removed": ("5'h0, 5'h0a :", "5'h0a :", (0, 1, 5, 3), 8, "add"),
    "width-select-inverted": ("(io_dw == 1'b0);", "(io_dw == 1'b1);", (0, 1, 0x80000000, 0), 0x80000000, "add"),
    "shift-direction": (">>> shamt", "<<< shamt", (5, 1, 8, 1), 4, None),
    "shift-unsigned": ("$signed(_zz_shout_r) >>>", "_zz_shout_r >>>", (11, 1, 1 << 63, 63), MASK, None),
    "signed-comparison": ("(io_fn[1] ? io_in2[63] : io_in1[63])", "(io_fn[1] ? io_in1[63] : io_in2[63])", (12, 1, MASK, 0), 1, None),
}  # fmt: skip


@pytest.fixture(scope="module")
def correct_rows(tmp_path_factory):
    """Verilator results of the unchanged fixture for every mutant vector."""
    design = support.lower(tmp_path_factory.mktemp("good"), support.MINI, support.MINI_BINDING)
    return dict(zip(MUTANTS, support.verilate(design, [m[2] for m in MUTANTS.values()])))


@pytest.mark.parametrize("name", MUTANTS)
def test_mutant_is_detected(name, tmp_path, lean, correct_rows):
    """The lowering must keep a hardware defect visible: in simulation, in the kernel and in a proof."""
    old, new, vector, correct, theorem = MUTANTS[name]
    assert support.MINI.count(old) == 1
    bad = support.lower(tmp_path, support.MINI.replace(old, new), support.MINI_BINDING)
    support.prove(bad, lean)
    column = support.output_order(bad).index("io_out")
    [bad_row] = support.verilate(bad, [vector])
    assert correct_rows[name][column] == correct != bad_row[column]
    assert lean.simulate(bad.directory, "DUT", [vector]) == [bad_row]

    fn, dw, a, b = vector
    witness = bad.directory / "Witness.lean"
    witness.write_text(
        f"import DUT\ntheorem witness : DUT.out {fn}#5 {dw}#1 {a}#64 {b}#64 = {bad_row[column]}#64 := by decide +kernel\n"
        f"theorem wrong : DUT.out {fn}#5 {dw}#1 {a}#64 {b}#64 ≠ {correct}#64 := by decide +kernel\n"
    )
    if theorem:
        spec = {"add": "a + b", "addw": "((a + b).setWidth 32).signExtend 64"}[theorem]
        with witness.open("a") as f:
            f.write(
                f"theorem refuted : ¬ ∀ a b : BitVec 64, DUT.out {fn}#5 {dw}#1 a b = {spec} :=\n"
                f"  fun h => absurd (h {a}#64 {b}#64) (by decide +kernel)\n"
            )
    lean.compile(witness)
    lean.axioms(bad.directory, "Witness", "wrong")
    if theorem:
        lean.axioms(bad.directory, "Witness", "refuted")
        with pytest.raises(Reject) as e:
            compile_proofs(bad, lean)
        source = (support.FIXTURES.parent / "lean/FixtureProofs.lean").read_text().split(f"theorem {theorem} ")
        first = source[0].count("\n") + 1
        failed = {int(n) for n in re.findall(r"FixtureProofs\.lean:(\d+):\d+: error", e.value.message)}
        assert failed & set(range(first, first + source[1].split("\n\n")[0].count("\n") + 1))
        assert "timeout" not in e.value.message and "maxRecDepth" not in e.value.message


# Each change imitates a generator error. The kernel accepts the file, because the data and the
# functions agree. Only the audit can see the difference from the Yosys netlist.
def swap_operands(nl):
    c = next(c for c in nl.cells if c.op == "sshr" or c.op == "xor")
    c.inputs["A"], c.inputs["B"] = c.inputs["B"], c.inputs["A"]


def drop_sign(nl):
    next(c for c in nl.cells if c.op == "sshr").signed = False


def move_slice(nl):
    for c in nl.cells:
        for p, sig in c.inputs.items():
            for k, s in enumerate(sig):
                if s.id is not None and s.lo > 0:
                    c.inputs[p] = (*sig[:k], replace(s, lo=s.lo - 1), *sig[k + 1 :])
                    return


def change_operator(nl):
    next(c for c in nl.cells if c.op == "add").op = "sub"


def swap_mux(nl):
    c = next(c for c in nl.cells if c.op == "mux" and c.width == 64)
    c.inputs["A"], c.inputs["B"] = c.inputs["B"], c.inputs["A"]


def change_constant(nl):
    for c in nl.cells:
        if c.op == "mux" and c.width == 64:
            continue
        for p, sig in c.inputs.items():
            if sig[0].id is None and c.op == "or" or (c.op == "add" and sig[0].id is None):
                c.inputs[p] = (replace(sig[0], value=sig[0].value ^ 1), *sig[1:])
                return
    raise AssertionError("no constant found")


def swap_outputs(nl):
    (n0, w0, s0), (n1, w1, s1), *_ = nl.outputs
    nl.outputs[:2] = [(n0, w0, s1), (n1, w1, s0)]


def exchange_arms(nl):
    c = next(c for c in nl.cells if c.op == "pmux")
    (s0, b0), (s1, b1), *rest = c.arms
    c.arms = [(s0, b1), (s1, b0), *rest]


def forget_cell(nl):
    used = {s.id for c in nl.cells for sig in [*c.inputs.values(), *(x for a in c.arms for x in a)] for s in sig}
    used |= {s.id for _, _, sig in nl.outputs for s in sig}
    last = nl.cells[-1]
    assert last.id in used
    nl.outputs = [(n, w, (netlist.Seg(w, value=0),)) if sig[0].id == last.id else (n, w, sig) for n, w, sig in nl.outputs]
    nl.cells.pop()


@pytest.mark.parametrize(
    "fault",
    [swap_operands, drop_sign, move_slice, change_operator, swap_mux, change_constant, swap_outputs, exchange_arms, forget_cell],
    ids=lambda f: f.__name__,
)
def test_audit_finds_generator_errors(fault, tmp_path, lean, monkeypatch):
    real = cli.read_netlist

    def faulty(*args):
        nl = real(*args)
        fault(nl)
        return nl

    monkeypatch.setattr(cli, "read_netlist", faulty)
    design = support.lower(tmp_path, support.MINI, support.MINI_BINDING)
    with pytest.raises(Reject) as e:
        support.prove(design, lean)
    assert e.value.code == "audit.failed", e.value.message
    assert (tmp_path / "DUT.olean").exists()


def test_kernel_finds_wrong_function(tmp_path, lean, monkeypatch):
    """A wrong function next to correct data cannot compile."""
    real = emit.emit

    def faulty(*args):
        text = real(*args)
        line = next(x for x in text.splitlines() if x.startswith("@[rtl_net] def n") and "Op.add" in x)
        return text.replace(line, line.replace("Op.add", "Op.sub"))

    monkeypatch.setattr(cli, "emit", faulty)
    design = support.lower(tmp_path, support.MINI, support.MINI_BINDING)
    with pytest.raises(Reject) as e:
        support.prove(design, lean)
    assert e.value.code == "lean.failed"


@pytest.mark.parametrize("proof", ["sorry", "by native_decide", "made_up"])
def test_unapproved_axiom_is_rejected(proof, tmp_path, lean):
    (tmp_path / "Bad.lean").write_text(f"axiom made_up : 2 + 2 = 4\ntheorem bad : 2 + 2 = 4 := {proof}\n")
    with pytest.raises(Reject) as e:
        lean.compile(tmp_path / "Bad.lean")
        lean.axioms(tmp_path, "Bad", "bad")
    assert e.value.code in ("lean.sorry", "lean.axioms")


def test_output_is_reproducible(tmp_path):
    files = ("DUT.lean", "netlist.json", "manifest.json")
    runs = [support.lower(tmp_path / d, support.MINI, support.MINI_BINDING).directory for d in ("one", "two/deep")]
    for name in files:
        first, second = ((r / name).read_bytes() for r in runs)
        assert first == second
        assert str(tmp_path).encode() not in first


@pytest.mark.parametrize("fault", ["swap", "weaken"])
def test_checker_binds_theorem_to_ports(fault, tmp_path, lean, monkeypatch):
    def broken(nl, module, inputs, outputs, header):
        if fault == "swap":
            outputs["io_out"], outputs["io_adder_out"] = outputs["io_adder_out"], outputs["io_out"]
        text = emit.emit(nl, module, inputs, outputs, header)
        if fault == "weaken":
            return text.replace("theorem correspondence ", "theorem correspondence (_ : True) ")
        return text

    monkeypatch.setattr(cli, "emit", broken)
    design = support.lower(tmp_path, support.MINI, support.MINI_BINDING)
    with pytest.raises(Reject) as failure:
        support.prove(design, lean)
    assert failure.value.code == "binding.statement", failure.value.message


def test_failed_lower_invalidates_old_evidence(tmp_path):
    for name in ("DUT.olean", "manifest.json"):
        (tmp_path / name).write_text("stale")
    with pytest.raises(Reject):
        support.lower(tmp_path, support.MINI + "\n`ifdef SYNTHESIS\n", support.MINI_BINDING)
    assert not (tmp_path / "manifest.json").exists()
    assert not (tmp_path / "DUT.olean").exists()

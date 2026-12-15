"""Tests of the Yosys route. Run: python3 -m unittest discover -s tests -v

They use `MiniAlu`, a hand-written fixture, and stand-in definitions. An accepted fixture is not
evidence for M3. `integration/rocket/check.py` checks the Rocket RTL.
"""

import json
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT.parent / "integration"))

from common import RTL, Producer, Toolchain, bind_and_check, declarations, drop, names_in, run, statuses

YOSYS = ROOT / "fixtures/yosys"
CONTRACT = YOSYS / "contract.json"
PORT_MAP = RTL / "tests/fixtures/mini_alu.binding.json"
MINI = RTL / "tests/fixtures/mini_alu.v"
NS = "SpinalLean.YosysFixture"
CLAIMS = [f"{NS}.Cert.FIXTURE.{op}.{kind}" for op in ("ADD", "ADDW")
          for kind in ("sailSemantics", "modelResult", "rtlCorrespondence")]
ADD, ADDW = ("FIXTURE.ADD", "rtl-correspondence"), ("FIXTURE.ADDW", "rtl-correspondence")


def lean_fixture(name):
    return (ROOT / f"fixtures/lean/{name}.lean").read_text().replace("SpinalLean.Fixture", NS)


def setUpModule():
    global TMP, TOOLS, PRODUCER, MODEL, REFERENCE, PROOF, MUTANT
    tmp = tempfile.TemporaryDirectory(prefix="spinallean-view-")
    unittest.addModuleCleanup(tmp.cleanup)
    TMP, TOOLS = Path(tmp.name), Toolchain()
    PRODUCER = Producer(TOOLS, TMP / "producer")
    PRODUCER.view(MINI, PORT_MAP, CONTRACT, "MiniRtl")
    for name in ("Reference", "Model"):
        PRODUCER.compile(name, lean_fixture(name))
    PRODUCER.compile("Proof", (YOSYS / "Proof.lean").read_text())
    MODEL = PRODUCER.export("Model", [f"{NS}.aluOut"])
    REFERENCE = PRODUCER.export("Reference", [f"{NS}.{n}" for n in ("refAdd", "refAddw", "specAdd", "specAddw")])
    PROOF = PRODUCER.export("Proof", CLAIMS)
    MUTANT = TMP / "mutant.v"
    text = MINI.read_text()
    MUTANT.write_text(text.replace("{{32{out_1[31]}},out_1[31 : 0]}", "{{32{1'b0}},out_1[31 : 0]}"))
    assert MUTANT.read_text() != text


class Recipient(unittest.TestCase):
    def check(self, rtl=MINI, proof=None, model=None, reference="fixture", arguments=(), **options):
        work = Path(tempfile.mkdtemp(dir=TMP))
        return bind_and_check(TOOLS, work, contract=CONTRACT, rtl=rtl, top="MiniAlu", model=model or MODEL,
                              proof=proof or PROOF, reference=REFERENCE if reference == "fixture" else reference,
                              arguments=("--lower-rtl", "--fixture", *arguments), **options)

    def rtl(self, old, new):
        path = Path(tempfile.mkdtemp(dir=TMP)) / "rtl.v"
        text = MINI.read_text().replace(old, new)
        self.assertNotEqual(text, MINI.read_text())
        path.write_text(text)
        return path

    def assertOpen(self, report, claim, status, code):
        self.assertFalse(report["accepted"])
        self.assertEqual(statuses(report)[claim], (status, code), report)

    def test_accepts_the_complete_fixture_and_labels_it(self):
        with tempfile.TemporaryDirectory() as tmp, mock.patch.dict(os.environ, TMPDIR=tmp):
            report = self.check()
            self.assertEqual(os.listdir(tmp), [], "the checker left temporary files")
        self.assertTrue(report["accepted"], report)
        self.assertTrue(report["fixture"])
        self.assertIn("not evidence for M3", report["notice"])
        self.assertEqual(report["rtlView"]["top"], "MiniAlu")
        from common import sha256
        self.assertEqual(report["rtlView"]["frontendSha256"],
                         {p.name: sha256(p) for p in (RTL / "spinallean_rtl").glob("*.py")})

    @unittest.skipUnless(shutil.which("sandbox-exec"), "needs macOS sandbox-exec")
    def test_lowering_needs_no_network(self):
        policy = "(version 1)(allow default)(deny network*)"
        self.assertTrue(self.check(prefix=("sandbox-exec", "-p", policy))["accepted"])

    def test_missing_reference_stays_open(self):
        report = self.check(reference=None)
        got = statuses(report)
        self.assertFalse(report["accepted"])
        self.assertEqual((got[ADD], got[ADDW]), (("PROVED", None), ("PROVED", None)))
        for op in ("FIXTURE.ADD", "FIXTURE.ADDW"):
            for evidence in ("sail-semantics", "model-result"):
                self.assertEqual(got[op, evidence], ("UNKNOWN", "REFERENCE_MISSING"))
        self.assertEqual(got["*", "independent-replay"], ("UNKNOWN", None))

    def test_mutant_with_the_old_proof(self):
        own = names_in(PROOF, "MiniRtl") | {f"{NS}.rtlOut"}
        stripped = drop(PROOF, own, TMP / "stripped.ndjson")
        self.assertTrue(self.check(proof=stripped)["accepted"])
        report = self.check(rtl=MUTANT, proof=stripped)
        self.assertOpen(report, ADDW, "UNKNOWN", "KERNEL_REJECTED")
        report = self.check(rtl=MUTANT)
        self.assertOpen(report, ADDW, "UNKNOWN", "KERNEL_REJECTED")
        self.assertIn("REDEFINED", [r["code"] for r in report["rejections"]])

    def test_formula_in_place_of_the_rtl(self):
        """The mutant is bound. The package defines `rtlOut` as the correct formula."""
        text = (YOSYS / "Proof.lean").read_text()
        producer = Producer(TOOLS, TMP / "formula")
        for name in ("Reference", "Model"):
            producer.compile(name, lean_fixture(name))
        text = text.replace("import MiniRtl\n", "").replace("open SpinalLean.Rtl\n", "").replace("MiniRtl.out", "aluOut")
        start, end = text.index("theorem Cert.FIXTURE.ADD.rtl"), text.index("theorem Cert.FIXTURE.ADDW.sail")
        text = text[:start] + text[end:text.index("theorem Cert.FIXTURE.ADDW.rtl")]
        for op, dw in (("ADD", 1), ("ADDW", 0)):
            text += (f"theorem Cert.FIXTURE.{op}.rtlCorrespondence : ∀ a b : BitVec 64, "
                     f"rtlOut 0#5 {dw}#1 a b = aluOut 0#5 {dw}#1 a b := fun _ _ => rfl\n\n")
        producer.compile("Formula", text + f"end {NS}\n")
        report = self.check(rtl=MUTANT, proof=producer.export("Formula", CLAIMS))
        self.assertOpen(report, ADDW, "UNKNOWN", "REDEFINED")
        self.assertOpen(report, ADD, "UNKNOWN", "REDEFINED")

    def test_unsupported_rtl(self):
        for old, new in (("always @(*) begin\n    io_out", "always @(posedge io_dw) begin\n    io_out"),
                         ("  assign slt", "`ifdef SYNTHESIS\n`endif\n  assign slt")):
            self.assertOpen(self.check(rtl=self.rtl(old, new)), ADD, "UNSUPPORTED", "RTL_UNSUPPORTED")

    def test_other_observed_port(self):
        ports = {n: f"io_{n}" for n in ("in1", "in2", "fn", "dw")} | {"out": "io_adder_out"}
        self.assertOpen(self.check(ports=ports), ADD, "UNKNOWN", "BINDING_MISMATCH")

    def test_rocket_rejects_another_model_even_with_an_agreeing_binding(self):
        report = bind_and_check(TOOLS, TMP / "changed-model",
                                contract=ROOT.parent / "contracts/rocket-v1.json",
                                rtl=MINI, top="RocketALU", model=MODEL, proof=PROOF,
                                reference=None, arguments=())
        self.assertFalse(report["accepted"])
        self.assertIn("MODEL_UNAPPROVED", [r["code"] for r in report["rejections"]])

    def test_tool_failures_are_not_a_pass(self):
        self.assertOpen(self.check(arguments=("--yosys", "/usr/bin/true")), ADD, "UNKNOWN", "RTL_FRONTEND_FAILED")
        self.assertOpen(self.check(arguments=("--timeout", "1")), ADD, "TIMEOUT", "TIMEOUT")

    def test_environment_cannot_replace_the_frontend(self):
        fake, marker = TMP / "fake", TMP / "executed"
        (fake / "spinallean_rtl").mkdir(parents=True)
        for path in (fake / "spinallean_rtl/__init__.py", fake / "json.py"):
            path.write_text(f"open({str(marker)!r}, 'w')\n")
        with mock.patch.dict(os.environ, PYTHONPATH=str(fake), LEAN_PATH=str(fake), LEAN_SYSROOT=str(fake)):
            self.assertTrue(self.check()["accepted"])
        self.assertFalse(marker.exists())

    def test_model_must_not_be_the_view(self):
        producer = Producer(TOOLS, TMP / "loop")
        producer.view(MINI, PORT_MAP, CONTRACT, "MiniRtl")
        producer.compile("Model", f"import MiniRtl\ndef {NS}.aluOut := MiniRtl.out\n")
        report = self.check(model=producer.export("Model", [f"{NS}.aluOut"]))
        self.assertOpen(report, ADD, "INVALID_MODEL", "MODEL_INVALID")

    def test_reference_presence_must_match_the_binding(self):
        report = self.check(reference=None, manifest={"referenceSha256": "0" * 64})
        self.assertIn("STALE_EVIDENCE", [r["code"] for r in report["rejections"]])


class FaultyFrontend(unittest.TestCase):
    """`addView` must find each fault without help from the Python frontend."""

    def view(self, edit=None, port_map=PORT_MAP, rtl=MINI):
        """Lower the RTL, change the generated Lean file and export it."""
        producer = Producer(TOOLS, Path(tempfile.mkdtemp(dir=TMP)) / "view")
        run(sys.executable, "-m", "spinallean_rtl", "lower", "--rtl", rtl, "--binding", port_map,
            "--module", "MiniRtl", "--out", producer.work, cwd=RTL)
        text = (producer.work / "MiniRtl.lean").read_text()
        changed = edit(text) if edit else text
        self.assertEqual(edit is None, changed == text)
        (producer.work / "MiniRtl.lean").write_text(changed)
        run(TOOLS.bin / "lean", "-o", "MiniRtl.olean", "MiniRtl.lean", cwd=producer.work, env=producer.env)
        names = [f"MiniRtl.{n}" for n in ("correspondence", "out", "netlist")]
        return producer.export("MiniRtl", names), producer.work / "netlist.json"

    def add(self, view, netlist):
        env = TOOLS.env(ROOT / ".lake/build/lib/lean", RTL / ".lake/build/lib/lean")
        return run(TOOLS.bin / "lean", "--run", ROOT / "tests/lean/CheckView.lean", CONTRACT, PORT_MAP, view,
                   netlist, TOOLS.bin.parent, env=env).strip()

    def assertRefused(self, result, detail):
        self.assertTrue(result.startswith("RTL_INVALID "), result)
        self.assertIn(detail, result)

    def test_unchanged_view(self):
        self.assertRegex(self.add(*self.view()), r"^OK \d+$")

    def test_netlist_of_other_rtl(self):
        view, _ = self.view()
        _, other = self.view(rtl=MUTANT)
        self.assertRefused(self.add(view, other), "audit:")

    def test_changed_netlist_cell(self):
        view, netlist = self.view()
        text = netlist.read_text()
        self.assertIn('"type": "$add"', text)
        netlist.write_text(text.replace('"type": "$add"', '"type": "$sub"', 1))
        self.assertRefused(self.add(view, netlist), "audit:")

    def test_other_output_under_the_observed_name(self):
        port_map = json.loads(PORT_MAP.read_text())
        port_map["outputs"][0]["port"] = "io_adder_out"
        port_map["unobserved"][0]["port"] = "io_out"
        path = TMP / "swapped.json"
        path.write_text(json.dumps(port_map))
        self.assertRefused(self.add(*self.view(port_map=path)), "statement of the correspondence")

    def test_weaker_theorem(self):
        def weaken(text):
            return (text.replace("theorem correspondence", "theorem full")
                    .replace("\nend MiniRtl", "\ntheorem correspondence : True := trivial\n\nend MiniRtl"))
        self.assertRefused(self.add(*self.view(weaken)), "statement of the correspondence")

    def test_unproved_theorem(self):
        def skip(text):
            start = text.index("theorem correspondence")
            return text[:text.index(":= by", start)] + ":= sorry\n\nend MiniRtl\n"
        self.assertRefused(self.add(*self.view(skip)), "sorryAx")

    def test_changed_cell_semantics(self):
        view, netlist = self.view()
        records = [(r, name) for _, r, name in declarations(view)]
        bodies = {name: r["def"] for r, name in records if "def" in r}
        bodies["SpinalLean.Rtl.Op.or"]["value"] = bodies["SpinalLean.Rtl.Op.and"]["value"]
        view.write_text("".join(json.dumps(r) + "\n" for r, _ in records))
        self.assertRefused(self.add(view, netlist), "SpinalLean.Rtl.Op.or differs from the trusted definition")


if __name__ == "__main__":
    unittest.main()

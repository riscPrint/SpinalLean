"""Swapped ports, a shared model, the faulty SUB and stale records. Run under the boom lock.

Set S1B_GENERATED to the output of `run.py emit --backend`. A missing model is a failure, not a skip.
"""

from copy import deepcopy
import json
import os
from pathlib import Path
import re
import shutil
import tempfile
import unittest
from unittest import mock

import rtl
from rtl import CLAIMS, PAIRS, PROOF, RTL, Lean, Reject, cli

SUB, SUBW = CLAIMS["RV64.SUB"], CLAIMS["RV64.SUBW"]


def swapped(kind):
    """The S1 map with two ports of equal width exchanged."""
    data = json.loads(rtl.BINDING.read_bytes())
    if kind == "input ports":
        a, b = data["inputs"][2:]
        a["port"], b["port"] = b["port"], a["port"]
    elif kind == "input names":
        a, b = data["inputs"][2:]
        a["name"], b["name"] = b["name"], a["name"]
    elif kind == "output ports":
        out, adder = data["outputs"][0], data["unobserved"][0]
        out["port"], adder["port"] = adder["port"], out["port"]
    return data


class RtlTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory(prefix="spinallean-s1b-test-")
        cls.addClassCleanup(work.cleanup)
        cls.work = Path(work.name)
        cls.lean = Lean()
        cls.generated = Path(os.environ["S1B_GENERATED"]).resolve()
        rtl.model(cls.generated, cls.work / "model", cls.lean)
        cls.production = rtl.prove(rtl.lower("production", cls.work / "production"), cls.lean)
        cls.results = rtl.faults.evaluate(cls.production, cls.lean)
        cls.stored = {n: json.loads((rtl.HERE / p).read_bytes())
                      for n, p in (("production", "correspondence.json"), ("lost-borrow", "lost-borrow/record.json"))}

    def reject(self, code, message, call, *args):
        with self.assertRaises(Reject) as e:
            call(*args)
        self.assertEqual(e.exception.code, code)
        self.assertRegex(e.exception.message, message)
        return e.exception

    def copy(self, name):
        """A copy of the compiled production lowering, for a second proof file."""
        target = self.work / name
        shutil.copytree(self.production.directory, target)
        return rtl.support.Design(target, self.production.binding, self.production.manifest)

    def bypass(self, name, binding):
        """Lower production with another map through the frontend alone. Only tests skip the digest."""
        directory = self.work / name
        directory.mkdir()
        (directory / "rtl.v").write_bytes(RTL["production"].read_bytes())
        (directory / "binding.json").write_text(json.dumps(binding))
        manifest = cli.lower(directory / "rtl.v", directory / "binding.json", rtl.MODULE, directory, rtl.REQUEST, "yosys")
        return rtl.prove(rtl.support.Design(directory, binding, manifest), self.lean)

    def kernel_rejects(self, design, theorems):
        with self.assertRaises(Reject) as e:
            rtl.correspond(design, self.lean)
        self.assertEqual(e.exception.code, "lean.failed")
        rtl.check_rejected(e.exception.message, (rtl.HERE / f"{PROOF}.lean").read_text(), theorems)

    def test_swapped_map_stops_before_lowering(self):
        """The named fault. Each swap of two equal-width ports changes the map digest."""
        for kind in ("input ports", "input names", "output ports"):
            with self.subTest(kind=kind):
                target = self.work / f"{kind.replace(' ', '-')}.binding.json"
                target.write_text(json.dumps(swapped(kind)))
                with mock.patch.object(rtl, "BINDING", target):
                    self.reject("input.map", "S1 map", rtl.lower, "production", self.work / "map")
                self.assertFalse((self.work / "map").exists())

    def test_swapped_input_ports_fail_both_proofs(self):
        """Without the digest, io_in2 becomes the third argument. Both proofs fail on b - a."""
        self.kernel_rejects(self.bypass("input-ports", swapped("input ports")), [SUB.removeprefix("SpinalLean."),
                                                                               SUBW.removeprefix("SpinalLean.")])

    def test_swapped_output_ports_pass_sub(self):
        """io_adder_out also equals a - b at fn = 10. Only SUBW fails, so only the digest stops the swap for SUB."""
        self.kernel_rejects(self.bypass("output-ports", swapped("output ports")), [SUBW.removeprefix("SpinalLean.")])

    def test_swapped_input_names_pass_both(self):
        """The Lean arguments follow port order, not names. The proofs cannot see this swap. The digest can."""
        design = self.bypass("input-names", swapped("input names"))
        self.assertEqual(sorted(rtl.correspond(design, self.lean)), ["RV64.SUB", "RV64.SUBW"])
        self.assertNotEqual(design.manifest["artifacts"]["binding"], self.production.manifest["artifacts"]["binding"])

    def test_shared_model_as_rtl(self):
        source = (rtl.HERE / f"{PROOF}.lean").read_text()
        shared = source.replace("def rtlOut := RocketRtl.out", "def rtlOut := rocketOut")
        self.assertNotEqual(shared, source)
        for name in CLAIMS.values():
            short = name.removeprefix("SpinalLean.")
            shared = re.sub(rf"(theorem {re.escape(short)} :\n.*\n)(?:  .*\n)+", r"\1  intro _ _; rfl\n", shared)
        self.reject("rtl.shared", "rtlOut is .*rocketOut, not RocketRtl.out", rtl.correspond, self.copy("shared"), self.lean, shared)

    def test_changed_statement(self):
        """Exchanged binders give a true theorem of another type. It must not count."""
        source = (rtl.HERE / f"{PROOF}.lean").read_text()
        old = "theorem Cert.RV64.SUB.rtlCorrespondence :\n    ∀ a b : BitVec 64,"
        self.assertEqual(source.count(old), 1)
        changed = source.replace(old, old.replace("∀ a b", "∀ b a"))
        self.reject("statement.type", SUB, rtl.correspond, self.copy("statement"), self.lean, changed)

    def test_faulty_sub_rejected(self):
        """The production label refuses the lost-borrow pair. The kernel refuses its SUB proof."""
        bad = RTL["lost-borrow"].read_bytes()
        self.reject("rtl.label", "expected production, found lost-borrow RTL and lost-borrow netlist",
                    rtl.lower, "production", self.work / "label", bad)
        self.reject("rtl.label", "expected lost-borrow, found production RTL and production netlist",
                    rtl.lower, "lost-borrow", self.work / "label2", RTL["production"].read_bytes())
        design = rtl.prove(rtl.lower("lost-borrow", self.work / "lost-borrow"), self.lean)
        self.kernel_rejects(design, [SUB.removeprefix("SpinalLean."), SUBW.removeprefix("SpinalLean.")])
        results = rtl.faults.evaluate(design, self.lean)
        # The first table row (0, 1) also borrows from the high word.
        self.reject("rtl.operands", "production gives 0x00000000ffffffff for RV64.SUB at \\(0x0, 0x1\\)",
                    rtl.check_operands, "production", results)
        differ = {(d["in1"], d["actual"]) for d in rtl.check_operands("lost-borrow", results)}
        self.assertIn(("0x0000000100000000", "0x00000001ffffffff"), differ)

    def test_lost_borrow_results_reject_production(self):
        """The closed form and the refutation fail on production, the refutation for a false instance."""
        design = self.copy("refute")
        with self.assertRaises(Reject) as e:
            rtl.lost_borrow(design, self.lean)
        message = e.exception.message
        source = (rtl.HERE / f"{rtl.LOST}.lean").read_text()
        # The subw script fits only the split netlist. SubCorrespondence proves SUBW for production.
        rtl.check_rejected(message, source, ["sub", "sub_refuted", "subw"],
                           {"sub": "unsolved goals", "sub_refuted": "Tactic `decide` proved that the proposition"})
        self.assertRegex(message, r"error: Tactic `decide` proved that the proposition\n  ¬RocketRtl\.out .*\nis false")

    def test_operands(self):
        self.assertEqual(rtl.check_operands("production", self.results), [])
        self.reject("rtl.operands", "lost-borrow gives 0xffffffffffffffff for RV64.SUB at \\(0x0, 0x1\\)",
                    rtl.check_operands, "lost-borrow", self.results)
        # A table without the borrow pair cannot serve as the control, even if another row differs.
        rows = rtl.faults.vectors()
        keep = [k for k, (_, (_, _, a, b), _) in enumerate(rows) if (a, b) != rtl.BORROW]
        with mock.patch.object(rtl.faults, "vectors", lambda: [rows[k] for k in keep]):
            lost = [rtl.expected("lost-borrow", r, a, b, w) for r, (_, _, a, b), w in (rows[k] for k in keep)]
            self.reject("rtl.operands", "borrow pair does not separate", rtl.check_operands, "lost-borrow", lost)

    def test_model_pin(self):
        changed = self.work / "changed-model"
        shutil.copytree(self.generated, changed)
        with (changed / "RocketALU.lean").open("a") as f:
            f.write("\n")
        self.reject("model.pin", "recorded model", rtl.check_generated, changed)

    def test_v1_record(self):
        record = deepcopy(self.stored["production"])
        record["requestId"] = "spinallean.rocket.results.v1"
        self.reject("record.request", "v2 request", rtl.check_record, "production", record, self.stored["production"])

    def test_changed_record(self):
        record = deepcopy(self.stored["lost-borrow"])
        record["netlistSha256"] = PAIRS["production"][1]
        self.reject("rtl.label", "lost-borrow RTL and production netlist", rtl.check_record, "lost-borrow",
                    record, self.stored["lost-borrow"])
        record = deepcopy(self.stored["production"])
        record["proved"][SUB] = []
        self.reject("record.stale", "in proved$", rtl.check_record, "production", record, self.stored["production"])


if __name__ == "__main__":
    unittest.main()

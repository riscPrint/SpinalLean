"""Wrong labels, records and operands. Run under the boom lock: this uses Yosys, Lean and Verilator."""

from copy import deepcopy
import json
from pathlib import Path
import re
import tempfile
import unittest
from unittest import mock

import faults
from faults import PAIRS, RTL, Lean, Reject


class FaultTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        work = tempfile.TemporaryDirectory(prefix="spinallean-s1f-test-")
        cls.addClassCleanup(work.cleanup)
        cls.work = Path(work.name)
        cls.lean = Lean()
        cls.production = faults.prove(faults.lower("production", cls.work / "production"), cls.lean)
        cls.results = faults.evaluate(cls.production, cls.lean)
        cls.stored = {n: json.loads((faults.HERE / n / "provenance.json").read_bytes()) for n in faults.FAULTS}

    def reject(self, code, message, call, *args):
        with self.assertRaises(Reject) as e:
            call(*args)
        self.assertEqual(e.exception.code, code)
        self.assertRegex(e.exception.message, message)

    def test_exchange_is_complete_and_reversible(self):
        good, bad = RTL["production"].read_bytes(), RTL["input-swap"].read_bytes()
        self.assertEqual(faults.swap_inputs(good), bad)
        self.assertEqual(faults.swap_inputs(bad), good)
        split = b"\n);\n"
        self.assertEqual(good.split(split)[0], bad.split(split)[0])
        self.assertEqual(sum(a != b for a, b in zip(good.splitlines(), bad.splitlines(), strict=True)), 48)

    def test_production_is_not_the_swap(self):
        """The named fault. Each half of the production pair carries the swapped label."""
        (rtl, netlist), (bad_rtl, bad_netlist) = PAIRS["production"], PAIRS["input-swap"]
        check = faults.check_label
        self.reject("fault.label", "production RTL and production netlist", check, "input-swap", rtl, netlist)
        self.reject("fault.label", "input-swap RTL and production netlist", check, "input-swap", bad_rtl, netlist)
        self.reject("fault.label", "production RTL and input-swap netlist", check, "input-swap", rtl, bad_netlist)
        self.reject("fault.label", "production RTL and production netlist", faults.lower, "input-swap",
                    self.work / "label", RTL["production"].read_bytes())
        record = deepcopy(self.stored["input-swap"])
        record["netlistSha256"] = netlist
        self.reject("fault.label", "input-swap RTL and production netlist", faults.check_record, "input-swap",
                    record, self.stored["input-swap"])

    def test_faults_are_not_interchangeable(self):
        self.reject("fault.label", "zero-extension RTL and zero-extension netlist", faults.check_label,
                    "input-swap", *PAIRS["zero-extension"])
        self.reject("fault.label", "input-swap RTL and input-swap netlist", faults.check_label,
                    "zero-extension", *PAIRS["input-swap"])

    def test_elaboration_origin(self):
        faults.check_elaboration(faults.EVIDENCE / "mutant/elaboration.json", "zero-extension")
        self.reject("fault.origin", "correct/elaboration.json does not describe the zero-extension RTL",
                    faults.check_elaboration, faults.EVIDENCE / "correct/elaboration.json", "zero-extension")

    def test_operands_reject_production_without_pins(self):
        self.assertEqual(faults.check_operands("production", self.results), [])
        for name in faults.FAULTS:
            with self.subTest(name=name):
                self.reject("fault.operands", "table has 0xffffffffffffffff", faults.check_operands, name, self.results)

    def test_kernel_rejects_production(self):
        """The refutations must fail on their false instance, not on a resource limit."""
        for name, theorems in (("input-swap", ["sub_refuted", "subw_refuted"]), ("zero-extension", ["subw_refuted"])):
            with self.subTest(name=name), self.assertRaises(Reject) as e:
                faults.refute(name, self.production, self.lean)
            message = e.exception.message
            self.assertEqual(e.exception.code, "lean.failed")
            self.assertNotRegex(message, "timeout|maxRecDepth|unknown")
            source = (faults.HERE / f"{faults.FAULTS[name][0]}.lean").read_text().splitlines()
            false = re.findall(r"\.lean:(\d+):\d+: error: Tactic `decide` proved that the proposition\n"
                               r"  ¬RocketRtl\.out .*\nis false", message)
            failed = {int(n) for n in false}
            self.assertEqual(len(failed), len(theorems))
            for theorem in theorems:
                start = next(i for i, line in enumerate(source, 1) if line.startswith(f"theorem {theorem} "))
                end = source.index("", start)
                self.assertTrue(failed & set(range(start, end + 1)), f"{theorem} did not fail")

    def test_v1_record(self):
        record = deepcopy(self.stored["zero-extension"])
        record["requestId"] = "spinallean.rocket.results.v1"
        self.reject("record.request", "v2 request", faults.check_record, "zero-extension",
                    record, self.stored["zero-extension"])

    def test_changed_record(self):
        record = deepcopy(self.stored["input-swap"])
        record["operands"][0]["actual"] = record["operands"][0]["expected"]
        self.reject("record.stale", "in operands$", faults.check_record, "input-swap",
                    record, self.stored["input-swap"])

    def test_swapped_port_map(self):
        """A second swap in the map hides the RTL fault. Stop before lowering."""
        data = json.loads(faults.BINDING.read_bytes())
        a, b = data["inputs"][2:]
        a["name"], b["name"] = b["name"], a["name"]
        target = self.work / "swapped.binding.json"
        target.write_text(json.dumps(data))
        with mock.patch.object(faults, "BINDING", target):
            self.reject("input.map", "S1 map", faults.lower, "input-swap", self.work / "map")
        self.assertFalse((self.work / "map").exists())


if __name__ == "__main__":
    unittest.main()

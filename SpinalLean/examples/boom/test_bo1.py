import copy
import json
from pathlib import Path
import sys
import tempfile
import unittest

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import bo1  # noqa: E402  adds SpinalLean/rvfi to the path
import check as rvfi  # noqa: E402


class BO1(unittest.TestCase):
    def setUp(self):
        self.pin, self.evidence, self.record, self.fault = (
            bo1.load(here / f"{n}.json") for n in ("pin", "evidence", "record", "fault"))

    def refuse(self, message, evidence=None, record=None):
        with self.assertRaisesRegex(ValueError, message):
            bo1.check_evidence(self.pin, evidence or self.evidence)
            bo1.check_record(self.pin, self.evidence, record or self.record)

    def test_stored_record(self):
        bo1.check_evidence(self.pin, self.evidence)
        bo1.check_record(self.pin, self.evidence, self.record)

    def test_rocket_report_is_not_processor_coverage(self):
        self.assertEqual({**self.fault, "processorCoverage": []}, self.record)  # one change only
        self.refuse("combinational-alu-result for standalone RocketALU is not processor coverage of BoomFormalTop",
                    record=self.fault)

    def test_renamed_rocket_report_keeps_its_scope(self):
        claim = self.fault["processorCoverage"][0]
        report = bo1.load(bo1.root / claim["report"])
        report["observed"]["top"] = report["rtlView"]["top"] = "BoomFormalTop"
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "boom-accepted.json"
            path.write_text(json.dumps(report))
            self.refuse("component evidence under scope combinational-alu-result",
                        record={**self.fault, "processorCoverage": [{**claim, "report": str(path)}]})

    def test_unknown_contract_is_not_processor_coverage(self):
        claim = {"requirement": "RV64.ADD", "report": "SpinalLean/examples/boom/record.json"}
        self.refuse("no approved processor contract", record={**self.record, "processorCoverage": [claim]})

    def test_result_and_target_cannot_change(self):
        self.refuse("changes the observed result", record={**self.record, "result": "GENERATED"})
        self.refuse("another target", record={**self.record, "top": "RocketALU"})

    def test_retirement_list_is_exact(self):
        for change, message in (
                (lambda e: e["retirement"].pop(), "lane count"),
                (lambda e: e["retirement"][1].pop(), "lane 1: unexpected fields"),
                (lambda e: e["retirement"][1][0].update(rtl=e["retirement"][0][0]["rtl"]), "not a distinct top output"),
                (lambda e: e["ports"].remove(next(p for p in e["ports"] if p["rtl"] == e["retirement"][0][0]["rtl"])),
                 "not a distinct top output")):
            evidence = copy.deepcopy(self.evidence)
            change(evidence)
            self.refuse(message, evidence=evidence)

    def test_logic_must_not_read_a_clock(self):
        evidence = copy.deepcopy(self.evidence)
        evidence["clockUse"]["readsAsData"].append("BoomFormalTop: DataAssignmentStatement")
        self.refuse("logic reads a clock", evidence=evidence)

    def test_binding_validator_refuses_this_manifest(self):
        channels = [{f["field"]: f["rtl"] for f in lane if f["field"] in bo1.WIDTHS} for lane in self.evidence["retirement"]]
        binding = {"schema": "spinallean.rvfi.rv64.v1", "top": self.pin["top"], "channels": channels}
        manifest = {"schema": self.evidence["manifest"]["schema"], "status": self.evidence["manifest"]["status"],
                    "top": self.pin["top"], "ports": self.evidence["ports"]}
        with self.assertRaisesRegex(ValueError, "expected a generated sequential manifest"):
            rvfi.check(binding, manifest, self.pin["top"], len(channels))


if __name__ == "__main__":
    unittest.main()

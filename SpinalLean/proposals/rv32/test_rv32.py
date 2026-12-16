"""Offline examples for RV1b. Run from the fork root."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from SpinalLean.proposals.rv32.check import check
from SpinalLean.rvfi.check import check as check_rv64

HERE = Path(__file__).resolve().parent
BINDING = (HERE / "example.json").read_bytes()
MANIFEST = (HERE / "example.manifest.json").read_bytes()
TARGET = dict(top="Pair32", lanes=2, xlen=32,
              binding_sha256="ccc8a8e03d462036d6d56dfc88815cfa62173d32a452a5181b18f9059d9f9166")


def encode(obj):
    return json.dumps(obj).encode()


class Rv32Test(unittest.TestCase):
    def setUp(self):
        self.binding = json.loads(BINDING)
        self.manifest = json.loads(MANIFEST)
        self.ports = {p["rtl"]: p for p in self.manifest["ports"]}

    def reject(self, reason, binding=BINDING, manifest=MANIFEST, **changes):
        with self.assertRaisesRegex(ValueError, reason):
            check(binding, manifest, **(TARGET | changes))

    def test_pair(self):
        report = check(BINDING, MANIFEST, **TARGET)
        self.assertEqual(report, {
            "status": "STRUCTURE_ONLY", "accepted": False, "schema": "spinallean.rvfi.rv32.v1",
            "top": "Pair32", "lanes": 2, "xlen": 32, "bindingSha256": TARGET["binding_sha256"],
            "manifestSha256": "bb40083c371e32852838db33e14fd499d1c90ab4ee57316519950ae8ef1233b2",
        })
        self.assertEqual(len(self.ports), 42)
        self.manifest["ports"].reverse()
        check(BINDING, encode(self.manifest), **TARGET)

    def test_each_field(self):
        # The hand-written manifest supplies the expected widths independently.
        for i, lane in enumerate(self.binding["channels"]):
            self.assertEqual(len(lane), 21)
            for field, name in lane.items():
                with self.subTest(lane=i, field=field):
                    port = self.ports[name]
                    width = port["width"]
                    port["width"] = {1: 2, 2: 1, 4: 8, 5: 4, 32: 64, 64: 32}[width]
                    self.reject(f"channel {i} {field}: expected {width}-bit output",
                                manifest=encode(self.manifest))
                    port["width"] = width
                    incomplete = json.loads(BINDING)
                    del incomplete["channels"][i][field]
                    self.reject(f"channel {i} must bind exactly", encode(incomplete))

    def test_metadata_and_memory(self):
        for name, width, field, expected in [
            ("a_word", 16, "insn", 32), ("a_address", 34, "mem_addr", 32),
            ("a_read_en", 32, "mem_rmask", 4), ("a_write_en", 1, "mem_wmask", 4),
            ("a_fire", True, "valid", 1), ("a_left", 32.0, "rs1_rdata", 32),
        ]:
            self.ports[name]["width"] = width
            self.reject(f"channel 1 {field}: expected {expected}-bit output",
                        manifest=encode(self.manifest))
            self.ports[name]["width"] = expected
        self.ports["a_fire"]["direction"] = "in"
        self.reject("channel 1 valid: expected 1-bit output", manifest=encode(self.manifest))

    def test_selection(self):
        for xlen in (64, True, 32.0, "32", None):
            self.reject("select XLEN", xlen=xlen)
            self.reject("binding xlen", encode(self.binding | {"xlen": xlen}))
        for key in TARGET:
            with self.assertRaises(TypeError):
                check(BINDING, MANIFEST, **{k: v for k, v in TARGET.items() if k != key})
        del self.binding["xlen"]
        self.reject("schema, keys or top", encode(self.binding))
        self.reject("schema, keys or top", top="Other")
        self.reject("positive retirement width", lanes=0)
        self.reject("channel count", lanes=1)

    def test_separate_versions(self):
        with self.assertRaisesRegex(ValueError, "binding schema"):
            check_rv64(self.binding, self.manifest, "Pair32", 2)
        for schema in ("spinallean.rvfi.rv64.v1", "spinallean.rvfi.rv32.v2"):
            self.reject("binding schema", encode(self.binding | {"schema": schema}))
        for change in ({"schema": "spinallean.generated.sequential.v2"},
                       {"status": "FAILED"}, {"top": "Other"}, {"ports": {}}):
            self.reject("sequential v1", manifest=encode(self.manifest | change))

    def test_invalid_fields(self):
        lane = self.binding["channels"][1]
        for name in ("a_fire", "b_index", "absent", "", None, 64, ["a_index"]):
            lane["order"] = name
            self.reject("channel 1 order: missing or reused port", encode(self.binding))
        lane["order"] = "a_index"
        for key in ("Order", "bus_rmask", "bus_wmask", "mem_paddr"):
            lane[key] = "extra"
            self.reject("channel 1 must bind exactly", encode(self.binding))
            del lane[key]
        self.binding["channels"].pop()
        self.reject("channel count", encode(self.binding))

    def test_duplicates(self):
        self.reject("duplicate JSON key order",
                    BINDING.replace(b'"order":', b'"order":"b_index","order":', 1))
        self.reject("duplicate JSON key width",
                    manifest=MANIFEST.replace(b'"width":', b'"width":1,"width":', 1))
        self.manifest["ports"].append(self.ports["b_fire"])
        self.reject("duplicate manifest port b_fire", manifest=encode(self.manifest))

    def test_identity(self):
        for left, right in [(b"a_left", b"a_right"), (b"a_", b"b_")]:
            swapped = BINDING.replace(left, b"@").replace(right, left).replace(b"@", right)
            self.reject("binding differs from reviewed SHA-256", swapped)

    def test_cli_faults(self):
        command = [sys.executable, "-B", "-m", "SpinalLean.proposals.rv32.check",
                   "--top", "Pair32", "--lanes", "2", "--binding-sha256", TARGET["binding_sha256"],
                   "--binding", str(HERE / "example.json")]
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "manifest.json"
            command.extend(["--manifest", str(path)])
            for name, width, reason in [
                ("a_index", 32, "channel 1 order: expected 64-bit output"),
                ("a_result", 64, "channel 1 rd_wdata: expected 32-bit output"),
            ]:
                port = self.ports[name]
                original = port["width"]
                port["width"] = width
                path.write_bytes(encode(self.manifest))
                port["width"] = original
                result = subprocess.run(command + ["--xlen", "32"], capture_output=True, text=True)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertEqual(result.stdout, "")
                self.assertTrue(result.stderr.rstrip().endswith("error: " + reason), result.stderr)
                print("Rejected:", reason)
            path.write_bytes(MANIFEST)
            result = subprocess.run(command, capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertIn("required: --xlen", result.stderr)

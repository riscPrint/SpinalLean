import copy
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import b0  # noqa: E402  adds SpinalLean/rvfi to the path

BORB = os.environ.get("B0_BORB")  # optional: a Git repository that contains the pinned commit


class Offline(unittest.TestCase):
    def setUp(self):
        self.pin, self.dirty, self.default = (b0.load(here / f"{n}.json") for n in ("pin", "fault-dirty", "fault-default"))

    def refuse(self, message, pin):
        with self.assertRaisesRegex(ValueError, message):
            b0.check(pin)

    def field(self, pin, name):
        return next(f for f in pin["rvfi"]["fields"] if f["field"] == name)

    def test_stored_pin(self):
        s = b0.check(self.pin)
        self.assertEqual((s["top"], s["lanes"], s["accepted"], s["coverage"]), ("CPU", 1, False, []))
        self.assertEqual(s["constant"], {"halt": "False", "intr": "False", "mode": 'B"11"', "ixl": 'B"10"'})
        self.assertEqual(len(s["wired"]) + len(s["constant"]), len(b0.WIDTHS))

    def test_value_from_a_signal_default_is_refused(self):
        expected = copy.deepcopy(self.pin)
        self.field(expected, "rd_addr").update(driver="src/main/execute/IntAlu.scala:132", **{"class": "constant", "value": "0"})
        self.assertEqual(json.dumps(self.default, sort_keys=True), json.dumps(expected, sort_keys=True))  # one change only
        self.refuse(r"rd_addr: src/main/execute/IntAlu.scala:132 \(an assignment to RESULT\) is not the RVFI driver", self.default)

    def test_wired_field_cannot_state_a_value(self):
        pin = copy.deepcopy(self.pin)
        self.field(pin, "rd_addr")["value"] = "0"
        self.refuse("rd_addr: only a constant driver can state a value", pin)
        pin = copy.deepcopy(self.pin)
        self.field(pin, "mode")["value"] = 'B"00"'
        self.refuse('mode: the driver is not the constant B"00"', pin)

    def test_configuration_value_must_be_the_quoted_default(self):
        pin = copy.deepcopy(self.pin)
        next(p for p in pin["configuration"] if p["name"] == "cExtensionEnabled")["value"] = False
        self.refuse("cExtensionEnabled: False is not the quoted default true", pin)
        pin = copy.deepcopy(self.pin)
        pin["toolchain"]["spinalhdl"]["value"] = "1.15.0"
        self.refuse("spinalhdl: 1.15.0 is not the quoted value", pin)

    def test_fields_are_exact(self):
        pin = copy.deepcopy(self.pin)
        pin["rvfi"]["fields"].pop()
        self.refuse("not the RV64 binding fields", pin)
        pin = copy.deepcopy(self.pin)
        self.field(pin, "order")["declared"] = self.field(pin, "insn")["declared"]
        self.refuse("order: .* does not declare a 64-bit field", pin)

    def test_payload_lines_must_assign(self):
        pin = copy.deepcopy(self.pin)
        rs1 = next(p for p in pin["payloads"] if p["symbol"] == "RS1")
        rs1["assignments"].append("src/main/formal/RvfiPlugin.scala:74")  # reads RS1
        self.refuse("RS1: src/main/formal/RvfiPlugin.scala:74 does not assign it", pin)

    def test_dirty_fault_changes_only_build_values(self):
        self.assertEqual(b0.check(self.dirty)["commit"], self.pin["commit"])  # offline rules cannot see a dirty source
        diff = {k for k in self.pin if self.pin[k] != self.dirty[k]}
        self.assertEqual(diff, {"toolchain", "blobs", "quotes"})


def git(repo, *args):
    return subprocess.run(["git", "-C", str(repo), "-c", "user.name=b0", "-c", "user.email=b0@example.invalid", *args],
                          check=True, capture_output=True, text=True).stdout


class Synthetic(unittest.TestCase):
    """A small repository with a committed source and an uncommitted edit."""

    SOURCE = ["object Core {", "  val RS1 = Payload(Bits(64 bits))", "  RS1.assignDontCare()", "  down(RS1) := data",
              "  io.rvfi.rs1_rdata := up(RS1)", "  io.rvfi := plugin.io.rvfi", "  val w = config.xlen", "}"]

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.repo = Path(self.tmp.name)
        git(self.repo, "init", "-q")
        (self.repo / "src").mkdir()
        (self.repo / "src/Core.scala").write_text("\n".join(self.SOURCE) + "\n")
        (self.repo / "build.sbt").write_text('val spinalVersion = "1.12.3"\n')
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-q", "-m", "pin")
        c = git(self.repo, "rev-parse", "HEAD").strip()
        q = lambda f, n: {"file": f, "line": n, "text": (self.repo / f).read_text().splitlines()[n - 1].strip()}  # noqa: E731
        self.pin = {
            "commit": c, "tree": git(self.repo, "rev-parse", "HEAD^{tree}").strip(),
            "blobs": {f: git(self.repo, "rev-parse", f"HEAD:{f}").strip() for f in ("src/Core.scala", "build.sbt")},
            "quotes": [q("build.sbt", 1), q("src/Core.scala", 3), q("src/Core.scala", 4), q("src/Core.scala", 5)],
            "absent": [{"file": "src/Core.scala", "text": "rvfi.trap", "claim": "no trap driver"}],
            "configuration": [{"name": "xlen", "reads": ["src/Core.scala:7"]}],
            "payloads": [{"symbol": "RS1", "assignments": ["src/Core.scala:3", "src/Core.scala:4"]}],
            "rvfi": {"connect": "src/Core.scala:6", "fields": [{"field": "rs1_rdata", "driver": "src/Core.scala:5"}]},
            "submodules": {"gitlinks": [], "unpinned": []},
        }

    def tearDown(self):
        self.tmp.cleanup()

    def test_clean(self):
        r = b0.verify(self.pin, self.repo)
        self.assertEqual((r["dirty"], r["readFrom"]), ([], "commit objects"))

    def test_dirty_work_tree_is_reported_and_not_read(self):
        (self.repo / "build.sbt").write_text('val spinalVersion = "1.15.0"\n')
        r = b0.verify(self.pin, self.repo)
        self.assertEqual(r["dirtyPinned"], ["build.sbt"])
        pin = copy.deepcopy(self.pin)
        pin["quotes"][0]["text"] = 'val spinalVersion = "1.15.0"'
        with self.assertRaisesRegex(ValueError, "build.sbt:1 differs at"):
            b0.verify(pin, self.repo)
        pin["blobs"]["build.sbt"] = git(self.repo, "hash-object", "build.sbt").strip()
        with self.assertRaisesRegex(ValueError, "build.sbt: blob differs from the pin"):
            b0.verify(pin, self.repo)

    def test_unlisted_default_is_found(self):
        pin = copy.deepcopy(self.pin)
        pin["payloads"][0]["assignments"].remove("src/Core.scala:3")
        with self.assertRaisesRegex(ValueError, r"RS1: assignments at \w+ are \['src/Core.scala:3', 'src/Core.scala:4'\]"):
            b0.verify(pin, self.repo)

    def test_second_rvfi_driver_and_reads_are_found(self):
        (self.repo / "src/Extra.scala").write_text("  io.rvfi.rs1_rdata.assignDontCare()\n  val x = config.xlen\n")
        git(self.repo, "add", ".")
        git(self.repo, "commit", "-q", "-m", "extra")
        pin = copy.deepcopy(self.pin)
        pin["commit"] = git(self.repo, "rev-parse", "HEAD").strip()
        pin["tree"] = git(self.repo, "rev-parse", "HEAD^{tree}").strip()
        with self.assertRaisesRegex(ValueError, r"xlen: reads at"):
            b0.verify(pin, self.repo)
        pin["configuration"][0]["reads"].append("src/Extra.scala:2")
        with self.assertRaisesRegex(ValueError, r"rs1_rdata: RVFI drivers at"):
            b0.verify(pin, self.repo)

    def test_other_tree_is_refused(self):
        pin = copy.deepcopy(self.pin)
        pin["tree"] = "0" * 40
        with self.assertRaisesRegex(ValueError, "tree differs"):
            b0.verify(pin, self.repo)


@unittest.skipUnless(BORB, "set B0_BORB to a repository that contains the pinned commit")
class Borb(unittest.TestCase):
    def setUp(self):
        self.pin = b0.load(here / "pin.json")

    def test_pin(self):
        self.assertEqual(b0.verify(self.pin, BORB)["verified"], len(self.pin["quotes"]))

    def test_dirty_fault(self):
        with self.assertRaisesRegex(ValueError, "build.sbt: blob differs from the pin"):
            b0.verify(b0.load(here / "fault-dirty.json"), BORB)

    def test_dropped_dont_care_default(self):
        pin = copy.deepcopy(self.pin)
        next(p for p in pin["payloads"] if p["symbol"] == "RS1")["assignments"].remove("src/main/dispatch/SrcPlugin.scala:100")
        with self.assertRaisesRegex(ValueError, r"RS1: assignments at e9ebe4c are \['src/main/dispatch/SrcPlugin.scala:100'"):
            b0.verify(pin, BORB)


if __name__ == "__main__":
    unittest.main()

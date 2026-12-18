import copy
import json
import os
import re
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import b0  # noqa: E402  adds SpinalLean/rvfi to the path

BORB = os.environ.get("B0_BORB")  # optional: a Git repository that contains the pinned commit
RVFI = "src/main/formal/RvfiPlugin.scala"


def field(pin, name):
    return next(f for f in pin["rvfi"]["fields"] if f["field"] == name)


def drop_read(pin, symbol, read):
    """A copy of PIN with READ removed from the oneHop list of SYMBOL and of the fields that read SYMBOL."""
    pin = copy.deepcopy(pin)
    next(p for p in pin["payloads"] if p["symbol"] == symbol)["oneHop"].remove(read)
    return one_hop(pin)


def one_hop(pin):
    """Set the oneHop list of each wired field to the oneHop lists of the field's direct payloads that PIN lists."""
    reads = {p["symbol"]: p["oneHop"] for p in pin["payloads"]}
    for f in pin["rvfi"]["fields"]:
        if f["class"] == "wired":
            f["oneHop"] = sorted({r for s in f["payloads"] if s in reads for r in reads[s]})
    return pin


def forge(pin, kind):
    """A copy of PIN with a payload removed. Every quoted line stays."""
    pin = copy.deepcopy(pin)

    def drop(symbols, gap=None):
        pin["payloads"] = [p for p in pin["payloads"] if p["symbol"] not in symbols]
        pin["gaps"] = [g for g in pin["gaps"] if g["id"] != gap]

    if kind == "A":  # rs1_rdata and rs2_rdata cite their own driver lines; RS1, RS2 and rs-dont-care deleted
        for name in ("rs1_rdata", "rs2_rdata"):
            field(pin, name).update(payloads=[], via=[field(pin, name)["driver"]])
        drop({"RS1", "RS2"}, "rs-dont-care")
    elif kind in ("B", "B-via"):  # BRANCH_TAKEN deleted from pc_wdata and the payload list
        field(pin, "pc_wdata")["payloads"].remove("BRANCH_TAKEN")
        if kind == "B-via":
            field(pin, "pc_wdata")["via"].remove(f"{RVFI}:87")
        drop({"BRANCH_TAKEN"})
    elif kind in ("C", "C-via"):  # RESULT and rd-unqualified deleted
        for name in ("rd_addr", "rd_wdata"):
            f = field(pin, name)
            f["payloads"] = []
            if kind == "C-via":
                f["via"] = [f["driver"]]
        drop({"RESULT"}, "rd-unqualified")
    elif kind == "alias":  # the local value result = up(RESULT) omitted
        field(pin, "rd_addr")["via"] = []
    return one_hop(pin)


class Offline(unittest.TestCase):
    def setUp(self):
        self.pin, self.dirty, self.default = (b0.load(here / f"{n}.json") for n in ("pin", "fault-dirty", "fault-default"))

    def refuse(self, message, pin):
        with self.assertRaisesRegex(ValueError, message):
            b0.check(pin)

    def field(self, pin, name):
        return field(pin, name)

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

    def test_payload_on_a_driver_or_via_line_must_be_listed(self):
        self.refuse(f"rs1_rdata: {RVFI}:74 reads payload RS1, which the field does not list", forge(self.pin, "A"))
        self.refuse(f"pc_wdata: {RVFI}:87 reads payload BRANCH_TAKEN, which the field does not list", forge(self.pin, "B"))
        self.refuse(f"rd_addr: {RVFI}:77 reads payload RESULT, which the field does not list", forge(self.pin, "C"))
        self.refuse("rd_addr: payload RESULT is not read on the driver or via lines", forge(self.pin, "alias"))

    def test_offline_check_cannot_see_an_omitted_line(self):
        for kind in ("B-via", "C-via"):  # verify refuses these. See Borb.
            b0.check(forge(self.pin, kind))

    def test_original_order_and_valid_entries_are_refused(self):
        pin = copy.deepcopy(self.pin)
        self.field(pin, "order").update(payloads=[], oneHop=[])
        self.refuse(f"order: {RVFI}:54 reads payload COMMIT, which the field does not list", pin)
        pin = copy.deepcopy(self.pin)
        self.field(pin, "valid").update(payloads=["COMMIT", "LANE_SEL"], oneHop=[])
        self.refuse("valid: payload LANE_SEL has no recorded assignments", pin)

    def test_one_hop_is_the_reads_of_the_direct_payloads(self):
        for name, change in (("valid", lambda h: h.append("PC")), ("valid", lambda h: h.remove("LANE_SEL")),
                             ("rs1_addr", lambda h: h.remove("DECODED_INSTRUCTION")), ("rd_addr", lambda h: h.remove("LEGAL")),
                             ("rd_wdata", lambda h: h.remove("RD_ADDR")), ("rs1_rdata", lambda h: h.remove("VALID"))):
            pin = copy.deepcopy(self.pin)
            change(self.field(pin, name)["oneHop"])
            self.refuse(f"{name}: oneHop must be the oneHop lists of its direct payloads", pin)

    def test_payload_reads_guard(self):
        self.refuse(r"RS1_ADDR: src/main/decode/Decode.scala:149 reads payload DECODED_INSTRUCTION, which its oneHop list omits",
                    drop_read(self.pin, "RS1_ADDR", "DECODED_INSTRUCTION"))
        self.refuse(r"COMMIT: src/main/execute/writeBack.scala:18 reads payload LANE_SEL, which its oneHop list omits",
                    drop_read(self.pin, "COMMIT", "LANE_SEL"))
        pin = copy.deepcopy(self.pin)
        next(p for p in pin["payloads"] if p["symbol"] == "PC")["oneHop"].append("PC")
        self.refuse("PC: its oneHop list repeats a payload or names the payload itself", pin)

    def test_offline_check_cannot_see_a_read_behind_a_local(self):
        for symbol, read in (("RS1", "RS1_ADDR"), ("RESULT", "EXECUTION_UNIT"), ("TRAP", "SPEC_EPOCH"),
                             ("DECODED_INSTRUCTION", "INSTRUCTION")):
            b0.check(drop_read(self.pin, symbol, read))  # verify refuses these. See Borb.

    def test_unused_payload_entry_is_refused(self):
        pin = copy.deepcopy(self.pin)
        src = "src/main/dispatch/SrcPlugin.scala"
        pin["quotes"] += [{"file": src, "line": 39, "text": "val IMMED = Payload(Bits(64 bits))"},
                          {"file": src, "line": 102, "text": "IMMED.assignDontCare()"}]
        pin["payloads"].append({"symbol": "IMMED", "declared": f"{src}:39", "assignments": [f"{src}:102"], "oneHop": []})
        self.refuse("IMMED: no RVFI field reads this payload", pin)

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
              "  io.rvfi.rs1_rdata := up(RS1)", "  io.rvfi := plugin.io.rvfi", "  val w = config.xlen",
              "  val RESULT = Payload(Bits(64 bits))", "  down(RESULT) := data", "  val result = up(RESULT)",
              "  io.rvfi.rd_wdata := result", "}"]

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
            "payloads": [{"symbol": "RS1", "declared": "src/Core.scala:2", "assignments": ["src/Core.scala:3", "src/Core.scala:4"],
                          "oneHop": []},
                         {"symbol": "RESULT", "declared": "src/Core.scala:8", "assignments": ["src/Core.scala:9"], "oneHop": []}],
            "rvfi": {"connect": "src/Core.scala:6", "fields": [
                {"field": "rs1_rdata", "driver": "src/Core.scala:5", "class": "wired", "payloads": ["RS1"], "via": []},
                {"field": "rd_wdata", "driver": "src/Core.scala:11", "class": "wired", "payloads": ["RESULT"],
                 "via": ["src/Core.scala:10"]}]},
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

    def test_local_alias_is_followed(self):
        pin = copy.deepcopy(self.pin)
        pin["rvfi"]["fields"][1]["via"] = []
        with self.assertRaisesRegex(ValueError, r"rd_wdata: local value lines at \w+ are \['src/Core.scala:10'\]"):
            b0.verify(pin, self.repo)
        pin["rvfi"]["fields"][1]["payloads"] = []
        with self.assertRaisesRegex(ValueError, r"rd_wdata: direct payloads at \w+ are \['RESULT'\]"):
            b0.verify(pin, self.repo)

    def test_payload_needs_its_declaration(self):
        pin = copy.deepcopy(self.pin)
        pin["payloads"][1]["declared"] = "src/Core.scala:10"
        with self.assertRaisesRegex(ValueError, "RESULT: src/Core.scala:10 is not its Payload declaration"):
            b0.verify(pin, self.repo)

    def test_one_hop_reads_are_derived(self):
        pin = copy.deepcopy(self.pin)
        pin["payloads"][0]["oneHop"] = ["RESULT"]
        with self.assertRaisesRegex(ValueError, r"RS1: one-hop reads at \w+ are \[\]"):
            b0.verify(pin, self.repo)

    def test_other_tree_is_refused(self):
        pin = copy.deepcopy(self.pin)
        pin["tree"] = "0" * 40
        with self.assertRaisesRegex(ValueError, "tree differs"):
            b0.verify(pin, self.repo)


class Derivation(unittest.TestCase):
    """The one-hop derivation on small sources. NAMES are the Payload declarations."""

    NAMES = {"A", "B", "C", "D", "E", "X"}

    def hop(self, source, line, symbol="X"):
        return b0.hop("s.scala", source.splitlines(), line, self.NAMES, symbol)

    def test_when_chain_reads_earlier_conditions(self):
        src = "object S {\n  when(up(A)) {\n    down(X) := up(B)\n  }.elsewhen(up(C)) {\n    down(X) := False\n  } otherwise {\n    down(X) := up(D)\n  }\n}"
        self.assertEqual(self.hop(src, 3), {"A", "B"})
        self.assertEqual(self.hop(src, 5), {"A", "C"})
        self.assertEqual(self.hop(src, 7), {"A", "C", "D"})

    def test_switch_and_inline_is(self):
        src = "object S {\n  val t = Bool()\n  switch(up(A)) {\n    is(k) { t := up(B) }\n    default { t := False }\n  }\n  down(X) := t\n}"
        self.assertEqual(self.hop(src, 7), {"A", "B"})

    def test_multi_line_statement_and_bit_select(self):
        src = "object S {\n  val d =\n    (up(A) === 1) ? b |\n    c\n  d(0) := up(B)\n  down(X) := d\n}"
        self.assertEqual(self.hop(src, 6), {"A", "B"})

    def test_if_and_foreach(self):
        src = ("object S {\n  if(p) {\n    down(X) := up(A)\n  } else {\n    down(X) := up(B)\n  }\n"
               "  ctrls.filter(_ => up(C)).foreach {\n    case (i, c) => c.up(X).setAsReg().init(False)\n  }\n}")
        self.assertEqual(self.hop(src, 3), {"A"})
        self.assertEqual(self.hop(src, 8), set())  # the foreach head is not read; X itself is excluded
        with self.assertRaisesRegex(ValueError, "s.scala:4: the derivation does not follow this block"):
            self.hop(src, 5)  # else does not occur in the followed Borb files

    def test_names_after_a_dot(self):
        src = "object S {\n  val e = 1\n  down(X) := up(Obj.A) && other.e && up(X)\n}"
        self.assertEqual(self.hop(src, 3), {"A"})

    def test_unsupported_blocks_are_refused(self):
        for src, at in (("object S {\n  def f(): Bool = {\n    down(X) := up(A)\n  }\n}", 2),
                        ("object S {\n  xs.map {\n    down(X) := up(A)\n  }\n}", 2),
                        ("object S {\n  when(up(A)) {\n  }\n  .elsewhen(up(B)) {\n    down(X) := up(C)\n  }\n}", 4)):
            with self.assertRaisesRegex(ValueError, f"s.scala:{at}: the "):
                self.hop(src, at + 1)

    def test_direct_derivation_keeps_its_guard(self):
        src = "object S {\n  when(up(A)) {\n  }.elsewhen(up(B)) {\n    io.rvfi.x := up(C)\n  }\n}"
        self.assertEqual(self.hop(src, 4), {"A", "B", "C"})
        with self.assertRaisesRegex(ValueError, "s.scala:3: the derivation does not follow this block"):
            b0.derive("s.scala", src.splitlines(), 4, self.NAMES)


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

    def refuse(self, message, pin):
        with self.assertRaisesRegex(ValueError, message):
            b0.verify(pin, BORB)

    def test_deleted_payloads_are_derived(self):
        self.refuse(r"rs1_rdata: direct payloads at e9ebe4c are \['RS1'\]$", forge(self.pin, "A"))
        for kind in ("B", "B-via"):
            self.refuse(r"pc_wdata: direct payloads at e9ebe4c are \['BRANCH_TAKEN', 'BRANCH_TARGET', 'PC'\]$", forge(self.pin, kind))
        for kind in ("C", "C-via"):
            self.refuse(r"rd_addr: direct payloads at e9ebe4c are \['RESULT'\]$", forge(self.pin, kind))

    def test_local_result_alias_is_required(self):
        self.refuse(rf"rd_addr: local value lines at e9ebe4c are \['{RVFI}:77'\]$", forge(self.pin, "alias"))

    def test_one_hop_reads_are_derived(self):
        """verify alone, without the offline guard. A read behind a local value passes check (see Offline)."""
        for symbol, read, derived in (
                ("RS1_ADDR", "DECODED_INSTRUCTION", ["DECODED_INSTRUCTION"]),
                ("RS2_ADDR", "DECODED_INSTRUCTION", ["DECODED_INSTRUCTION"]),
                ("COMMIT", "LANE_SEL", ["LANE_SEL"]),
                ("RS1", "RS1_ADDR", ["RS1TYPE", "RS1_ADDR", "VALID"]),
                ("DECODED_INSTRUCTION", "INSTRUCTION", ["INSTRUCTION"])):
            self.refuse(rf"{symbol}: one-hop reads at e9ebe4c are {re.escape(str(derived))}$", drop_read(self.pin, symbol, read))
        for symbol, read in (("RESULT", "RD_ADDR"), ("RESULT", "LEGAL"), ("RESULT", "VALID"), ("RESULT", "LANE_SEL"),
                             ("RESULT", "EXECUTION_UNIT"), ("TRAP", "SPEC_EPOCH"), ("BRANCH_TAKEN", "LANE_SEL")):
            self.refuse(rf"{symbol}: one-hop reads at e9ebe4c are \[.*'{read}'", drop_read(self.pin, symbol, read))
        pin = copy.deepcopy(self.pin)
        next(p for p in pin["payloads"] if p["symbol"] == "PC")["oneHop"].append("TRAP")
        self.refuse(r"PC: one-hop reads at e9ebe4c are \[\]$", one_hop(pin))

    def test_when_condition_is_required(self):
        pin = copy.deepcopy(self.pin)
        field(pin, "order")["via"].remove(f"{RVFI}:57")
        b0.check(pin)
        self.refuse(rf"order: local value lines at e9ebe4c are \['{RVFI}:51', '{RVFI}:54', '{RVFI}:57', '{RVFI}:58'\]$", pin)


if __name__ == "__main__":
    unittest.main()

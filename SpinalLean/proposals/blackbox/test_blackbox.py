"""Positive example and one named rejection per rule of the black box contract v1."""
import copy
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from SpinalLean.proposals.blackbox.check import TOOLCHAIN, check, digest, statements

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
# The reviewed pin. A change to any bound byte changes it.
BINDING_SHA256 = "a0460b57b9eb9821449be071266ab54664df3d4ae3116e50ea76bf1ffc19a34c"


def raw(name):
    return (HERE / name).read_bytes()


def encode(value):
    return json.dumps(value).encode()


class BlackBoxTest(unittest.TestCase):
    def setUp(self):
        self.files = {}
        self.binding = json.loads(raw("example/binding.json"))
        self.sites = json.loads(raw("example/sites.json"))
        self.div = json.loads(raw("example/divider.json"))
        self.slot = json.loads(raw("example/slot.json"))
        self.site_div, self.site_slot = self.sites["instances"]

    def read(self, name):
        return self.files[name] if name in self.files else raw(name)

    def run_check(self, **change):
        """Pin the current contracts again, as a reviewer would, then check."""
        for path, name, c in (("Top/div", "example/divider.json", self.div), ("Top/slot", "example/slot.json", self.slot)):
            self.files[name] = encode(c)
            if path in self.binding["instances"]:
                self.binding["instances"][path]["sha256"] = digest(self.files[name])
        binding = encode(self.binding)
        args = {"top": "Top", "binding_sha256": digest(binding), **change}
        return check(binding, encode(self.sites), self.read, **args)

    def rejects(self, message, **change):
        with self.assertRaisesRegex(ValueError, message):
            self.run_check(**change)

    def cases(self, *cases):
        for change, message in cases:
            with self.subTest(message):
                self.setUp()
                change()
                self.rejects(message)

    def test_example(self):
        r = check(raw("example/binding.json"), raw("example/sites.json"), raw, top="Top", binding_sha256=BINDING_SHA256)
        self.assertEqual((r["status"], r["accepted"]), ("STRUCTURE_ONLY", False))
        div, slot = r["instances"]
        self.assertEqual(div["assumed"], ["guarantee"])
        self.assertEqual(slot["assumed"], ["guarantee", "independence"])
        self.assertEqual(div["open"], ["environment", "total"])
        self.assertEqual(slot["open"], ["environment", "total", "late"])
        self.assertEqual((div["describedEnvironment"], slot["describedEnvironment"]), (["nonzero-divisor"], ["no-overflow"]))
        v1 = "SpinalLean.BlackBox.V1."
        self.assertEqual(div["statements"], {"total": f"{v1}Total {v1}divider"})
        self.assertEqual(slot["statements"], {"total": f"{v1}Total {v1}slot", "late": f"{v1}Moore {v1}slot"})
        self.assertEqual(TOOLCHAIN, (ROOT / "SpinalLean/plan/lean/lean-toolchain").read_text().strip())
        # Port order has no meaning. The mutation helper accepts the unchanged example.
        self.site_slot["ports"].reverse()
        self.run_check()

    def test_name_only(self):
        """Equal module, parameter, ports and wiring. Only the implementation differs."""
        self.site_div["sources"] = [digest(raw("example/name_only/ExtDiv.v"))]
        self.rejects("implementation sources differ")
        self.setUp()
        self.files["example/ExtDiv.v"] = raw("example/name_only/ExtDiv.v")
        self.rejects("example/ExtDiv.v differs from its SHA-256")
        self.setUp()
        self.div["implementation"]["sources"] = []
        self.site_div["sources"] = []
        self.rejects("a module name without source bytes identifies no implementation")

    def test_assumed_guarantee(self):
        """A required result must not enter as an environment condition."""
        self.slot["environment"].append(
            {"id": "data-correct", "inputs": ["d", "q"], "state": False, "text": "q is the last word pushed"})
        self.rejects("environment data-correct: q is an output. State it in the guarantee.")
        self.setUp()
        self.slot["evidence"][0]["status"] = "PROVED"
        self.rejects("evidence: expected exactly the keys")
        self.setUp()
        self.slot["evidence"][0]["method"] = "proof"
        report = self.run_check()
        self.assertEqual(report["instances"][1]["assumed"], ["guarantee", "independence"])
        self.assertFalse(report["accepted"])

    def test_binding(self):
        def unbound():
            del self.binding["instances"]["Top/slot"]

        def extra():
            self.binding["instances"]["Top/ghost"] = self.binding["instances"]["Top/slot"]

        def duplicate():
            self.sites["instances"].append(copy.deepcopy(self.site_slot))

        def swapped():
            i = self.binding["instances"]
            i["Top/div"]["contract"], i["Top/slot"]["contract"] = "example/slot.json", "example/divider.json"
            self.div, self.slot = self.slot, self.div
            self.files = {}

        self.cases((unbound, r"unbound black box Top/slot \(ExtSlot\)"), (extra, "Top/ghost matches no black box"),
                   (duplicate, "duplicate site Top/slot"), (swapped, "differs from its SHA-256"),
                   (lambda: self.binding.update(schema="spinallean.blackbox.binding.v2"), "unexpected binding schema"),
                   (lambda: self.sites.update(top="Other"), "unexpected site schema or top"),
                   (lambda: self.sites.update(instances=[]), "no black box"),
                   (lambda: self.div.update(schema="spinallean.blackbox.v2"), "unexpected contract schema"))
        self.setUp()
        self.rejects("reviewed SHA-256", binding_sha256="0" * 64)
        with self.assertRaisesRegex(ValueError, "duplicate JSON key"):
            data = raw("example/binding.json").replace(b'"top"', b'"top": "Top", "top"', 1)
            check(data, raw("example/sites.json"), raw, top="Top", binding_sha256=digest(data))

    def test_contract_port(self):
        c = self.slot["ports"]
        for port in range(len(c)):
            for key, value in (("name", "other"), ("width", 5), ("direction", "out" if c[port]["direction"] == "in" else "in"),
                               ("type", "SInt")):
                with self.subTest(port=c[port]["name"], key=key):
                    self.setUp()
                    self.site_slot["ports"][port][key] = value
                    if value == 5 and c[port]["type"] == "Bool":
                        self.rejects("Bool has width 1")
                    elif key == "name":
                        self.rejects("port names differ")
                    else:
                        self.rejects(f"port {c[port]['name']}: {key} differs from the contract")

        def set_div(key, value):
            return lambda: self.div["ports"][0].update({key: value})

        self.cases((set_div("width", True), "positive integer"), (set_div("width", 4.0), "positive integer"),
                   (set_div("width", 0), "positive integer"), (set_div("direction", "inout"), "direction must be in or out"),
                   (set_div("type", "Enum"), "unsupported type"), (set_div("name", "b"), "duplicate port b"),
                   (set_div("lean", "b"), "two ports use the Lean field b"), (set_div("lean", None), "expected a Lean name"),
                   (lambda: self.site_slot["ports"].pop(), "port names differ"),
                   (lambda: self.slot["ports"][0].update(lean="clk"), "the clock has no value"))

    def test_implementation(self):
        def parameter(value):
            return lambda: self.site_div["parameters"].update(WIDTH=value)

        def two_sources():
            # The same module name with other bytes at a second site.
            decoy = digest(raw("example/name_only/ExtDiv.v"))
            other = copy.deepcopy(self.div)
            other["implementation"]["sources"] = [{"file": "example/name_only/ExtDiv.v", "sha256": decoy}]
            self.files["other.json"] = encode(other)
            self.binding["instances"]["Top/div2"] = {"contract": "other.json", "sha256": digest(self.files["other.json"])}
            self.sites["instances"].append({**copy.deepcopy(self.site_div), "path": "Top/div2", "sources": [decoy]})

        self.cases((parameter({"type": "int", "value": 5}), "parameters differ"),
                   (parameter({"type": "bool", "value": True}), "parameters differ"),
                   (parameter({"type": "int", "value": True}), "only an exact int, bool or string"),
                   (parameter({"type": "verilog", "value": "W+1"}), "only an exact int, bool or string"),
                   (lambda: self.site_div.update(module="Other"), "module Other differs"),
                   (lambda: self.site_div.update(blackBox=False), "not emitted as a black box"),
                   # The source digests still match. The inline text is a second ExtDiv.
                   (lambda: self.site_div.update(inline=True), "Top/div: v1 refuses inline RTL"),
                   (lambda: self.site_div.update(inline=None), "Top/div: v1 refuses inline RTL"),
                   (lambda: self.site_div.pop("inline"), "site: expected exactly the keys"),
                   (lambda: self.div["implementation"].update(language="vhdl"), "only Verilog"),
                   (lambda: self.div["relation"].update(sha256="0" * 64), "relation: BlackBox.lean differs"),
                   (lambda: self.div["relation"].update(file="../x.lean"), "not a plain relative path"),
                   (two_sources, "ExtDiv has two implementations"))

    def pin_divider(self, source, *more):
        """Pin this Verilog text as the divider, in the contract and at the site."""
        names = [f"pinned{n}.v" for n in range(1 + len(more))]
        self.files.update(zip(names, (source, *more)))
        self.div["implementation"]["sources"] = [{"file": n, "sha256": digest(self.files[n])} for n in names]
        self.site_div["sources"] = [digest(self.files[n]) for n in names]

    def test_source_dependencies(self):
        """The pinned bytes must not select other bytes, an option or a module that has no pin."""
        good = raw("example/ExtDiv.v")

        def body(text):
            return lambda: self.pin_divider(good.replace(b"  assign y = a / b;", text.encode()))

        self.cases((body('`include "divider_core.vh"'), "source pinned0.v: v1 refuses the directive `include"),
                   (body('initial $readmemh("rom.hex", rom);'), r"v1 refuses the system task \$readmemh"),
                   (body('initial $readmemb("rom.bin", rom);'), r"v1 refuses the system task \$readmemb"),
                   (body('/* // */ `include "x.vh"'), "refuses the directive `include"),
                   (body('// "\n`include "x.vh"'), "refuses the directive `include"),
                   (body('// comment\r`include "x.vh"'), "refuses the directive `include"),
                   (body("`ifdef FAST\nassign y = a;\n`endif"), "refuses the directive `ifdef"),
                   (body("assign y = a / b `EXTRA;"), "refuses the directive `EXTRA"),
                   (body('initial if ($test$plusargs("x")) ;'), r"refuses the system task \$test\$plusargs"),
                   (body("defparam Top.slot.W = 1;"), "v1 refuses defparam"), (body("import core::*;"), "v1 refuses import"),
                   (body("assign y = Top.a;"), "refuses the hierarchical name after Top"),
                   (body("assign y = u[0].y;"), "refuses the hierarchical name after ]"),
                   (body("Core core (a, b, y);"), "no pinned source defines Core"),
                   (body("Core #(.W(4)) core (a, b, y);"), "no pinned source defines Core"),
                   (body("Core /* u */ \\u! [1:0] (a, b, y);"), "no pinned source defines Core"),
                   (body("\\Core  core (a, b, y);"), "no pinned source defines Core"),
                   (body("core_udp (y, a, b);"), "v1 refuses the call of core_udp"),
                   (lambda: self.pin_divider(good.replace(b"ExtDiv #", b"Other #")), "the sources do not define module ExtDiv"),
                   (lambda: self.pin_divider(good, good), "the sources define module ExtDiv twice"))
        for text in ('// `include "x.vh" $readmemh\nassign y = a / b;', 'wire [8*9:1] s = "`include \\" $readmemh"; assign y = a / b;',
                     "assign y = $unsigned(a) / b;", "Core core (.a(a), .b(b), .y(y));"):
            with self.subTest(text):
                self.setUp()
                core = b"`timescale 1ns/1ps\nmodule \\Core (input [3:0] a, b, output [3:0] y); assign y = a / b; endmodule\n"
                self.pin_divider(good.replace(b"  assign y = a / b;", text.encode()), core)
                self.run_check()

    def test_caller_resolved_calls(self):
        """A call of a function or task that the module does not define selects a body of the caller."""
        good = raw("example/ExtDiv.v")
        # A pinned module with the name of a label, delay or event below. The instance rule accepts it.
        blk = b"module blk; endmodule\n"

        def body(text, *more):
            return lambda: self.pin_divider(good.replace(b"  assign y = a / b;", text.encode()), *more)

        call = "v1 refuses the call of {}, because its module does not define it"
        self.cases((body("assign y = f(a);"), call.format("f")),
                   (body("assign y = f (* keep *) (a);"), call.format("f")),
                   (body("assign y = a; initial t;"), call.format("t")),
                   (body("assign y = a; initial t(a);"), call.format("t")),
                   (body("assign y = a; initial #2 t;"), call.format("t")),
                   (body("assign y = a; initial @* t;"), call.format("t")),
                   (body("assign y = a; initial @(a) t(a);"), call.format("t")),
                   (body("assign y = a; initial if (a) t; else t2;"), call.format("t")),
                   (body("assign y = a; initial if (a) ; else t2;"), call.format("t2")),
                   (body("assign y = a; initial case (a) 1: t; endcase"), call.format("t")),
                   (body("assign y = a; initial case (a) 1: ; default: t(a); endcase"), call.format("t")),
                   (body("assign y = a; initial @(a or f(b)) ;"), call.format("f")),
                   (body("assign y = a; initial begin (* x *) t; end"), call.format("t")),
                   (body("localparam P = f(1); assign y = a;"), call.format("f")),
                   (body("wire [f(1):0] w; assign y = a;"), call.format("f")),
                   (body("reg [3:0] r; initial r = #(1) f(a); assign y = a;"), call.format("f")),
                   (body("assign y = a; initial begin : blk t; end", blk), call.format("t")),
                   (body("assign y = a; initial begin : blk t(a); end", blk), call.format("t")),
                   (body("assign y = a; initial begin : blk #(1) t(a); end", blk), call.format("t")),
                   (body("assign y = a; initial #blk t(a);", blk), call.format("t")),
                   (body("assign y = a; initial @blk t;", blk), call.format("t")),
                   # The other module defines `f`. Each module has its own functions.
                   (body("assign y = f(a);", b"module Core; function f(input x); f = x; endfunction endmodule\n"), call.format("f")),
                   (body("assign y = a; initial begin : b task t; ; endtask end"), "v1 refuses a task in an inner scope"),
                   (body("assign y = \\a`EXTRA ;"), "v1 refuses the escaped name \\\\a`EXTRA"),
                   (body('assign y = \\a"b ;'), "v1 refuses the escaped name"),
                   (body("assign y = \\a//b ;"), "v1 refuses the escaped name"),
                   (body("assign y = \\a/*b ;"), "v1 refuses the escaped name"))
        for text in ("function [3:0] f (input [3:0] x); f = x; endfunction\nassign y = f(a) / b;",
                     "function [3:0] g;\ninput [3:0] x;\ng = x;\nendfunction\nassign y = g(a) / b;",
                     "task automatic t; ; endtask\ninitial begin t; #1 t; end\nassign y = a / b;",
                     "assign y = b ? a / b : a;",
                     "reg [3:0] r; always @* case (a) 1: r = a; default: r = b ? a : b; endcase\nassign y = r;",
                     "wire w; and g (w, a[0], b[0]); or (w, a[1], b[1]);\nassign y = a / b;"):
            with self.subTest(text):
                self.setUp()
                self.pin_divider(good.replace(b"  assign y = a / b;", text.encode()))
                self.run_check()

    def test_module_namespace(self):
        """One Verilog namespace holds the compiler output, the boxes and their helpers."""
        def emitted(*names):
            return lambda: self.sites.update(modules=list(names))

        def helpers(other, module=b"Shared"):
            def change():
                core = b"module Shared (input [3:0] a, output [3:0] y); assign y = a; endmodule\n"
                slot = raw("example/ExtSlot.v")
                self.pin_divider(raw("example/ExtDiv.v"), core)
                self.files["slot.v"], self.files["slot_core.v"] = slot, core.replace(b"= a;", other).replace(b"Shared", module)
                sources = [{"file": n, "sha256": digest(self.files[n])} for n in ("slot.v", "slot_core.v")]
                self.slot["implementation"]["sources"] = sources
                self.site_slot["sources"] = [x["sha256"] for x in sources]
            return change

        def helper_component():
            helpers(b"= a;")()
            self.sites["modules"].append("Shared")

        self.cases((emitted("Top", "ExtDiv"), "Top/div: the compiler also emits a module ExtDiv"),
                   (emitted("Top", "ExtSlot"), "Top/slot: the compiler also emits a module ExtSlot"),
                   (emitted("ExtSlot_1"), "modules: expected each emitted module once, with the top"),
                   (emitted("Top", "Top"), "modules: expected each emitted module once, with the top"),
                   (lambda: self.sites.pop("modules"), "sites: expected exactly the keys"),
                   (helpers(b"= ~a;"), "Top/slot: module Shared has two implementations in this design"),
                   (helpers(b"= ~a;", b"\\Shared "), "Top/slot: module Shared has two implementations in this design"),
                   (helper_component, "the compiler also emits a module Shared"))
        for change in (emitted("Top", "ExtDiv_1"), helpers(b"= a;"), helpers(b"= ~a;", b"Other")):
            self.setUp()
            change()
            self.run_check()

    def test_relation(self):
        """The relation is one file. Its names go into the statements that the recipient rebuilds."""
        def relation(source):
            def change():
                self.files["BlackBox.lean"] = source
                for c in (self.div, self.slot):
                    c["relation"]["sha256"] = digest(source)
            return change

        def name(key, value):
            return lambda: self.slot["relation"].update({key: value})

        good = raw("BlackBox.lean")
        refused = [b"import Vendor.Slot\n", b"import Lean\n", b"import Initial\n", b"import Std.\xc2\xabx\xc2\xbb\n", b"import\n  Vendor\n",
                   b"import Std import Vendor\n", b"public import Vendor\n", b"/- -/ import Vendor\n", b"import Std\nimport all Vendor\n"]
        self.cases(*((relation(line + good), "relation: v1 refuses the import in") for line in refused),
                   (relation(good + b'def x := include_str "vendor.txt"\n'), "relation: v1 refuses include_str"),
                   (name("toolchain", "leanprover/lean4:v4.35.0"), "v1 uses only leanprover/lean4:v4.36.0"),
                   (name("total", "slotTotal\naxiom x : False"), "total: expected a Lean name"),
                   (name("contract", "slot (x)"), "contract: expected a Lean name"),
                   (name("late", ""), "late: expected a Lean name"),
                   (lambda: self.slot["ports"][4].update(lean="d + 1"), "port d lean: expected a Lean name"))
        self.setUp()
        relation(b"import Init\nimport Std.Tactic.BVDecide\n" + good)()
        self.run_check()
        self.slot["latency"]["q"]["d"] = 0
        late = "SpinalLean.BlackBox.V1.Late SpinalLean.BlackBox.V1.slot"
        self.assertEqual(statements(self.slot)["late"], f"({late} (fun i j => True) (fun o => o.full)) ∧ "
                                                        f"({late} (fun i j => i.d = j.d) (fun o => o.q))")

    def test_clock(self):
        def both(control, value):
            def change():
                self.slot["clocking"][control] = value
                self.site_slot["clocking"][control] = value
            return change

        reset = self.slot["clocking"]["reset"]
        domain = self.site_slot["domain"]

        def caller(**change):
            return lambda: self.site_slot.update(domain={**domain, **change})

        self.cases((both("edge", "falling"), "only a rising edge"),
                   (both("reset", {**reset, "kind": "async"}), "only a synchronous reset"),
                   (both("reset", {**reset, "port": "clk"}), "one pin has two control roles"),
                   (both("reset", {**reset, "port": "d"}), "control d must be a Bool input"),
                   (lambda: self.site_slot["clocking"]["reset"].update(active="low"), "wiring differs"),
                   (lambda: self.site_slot["clocking"].update(reset=None), "wiring differs"),
                   (caller(resetKind="async"), "only a synchronous caller reset"),
                   (caller(resetKind="boot"), "refuses a boot reset"), (caller(resetKind="boot", reset=False), "refuses a boot reset"),
                   (caller(resetKind=None), "unknown resetKind"), (caller(softReset=True), "refuses a soft reset"),
                   (caller(softReset=None), "softReset: expected true or false"), (caller(reset="sync"), "reset: expected true or false"),
                   (lambda: self.site_slot["domain"].pop("resetKind"), "domain: expected exactly the keys"),
                   (lambda: self.site_slot["domain"].pop("softReset"), "domain: expected exactly the keys"),
                   (caller(clock=None), "not a direct top-level input"),
                   (caller(reset=False), "caller domain has no reset"), (caller(edge="falling"), "another edge"),
                   (caller(enable=True), "must use the caller clock enable"),
                   (lambda: self.site_div.update(domain=domain), "the contract has no clock"))
        self.setUp()
        both("reset", None)()
        self.assertTrue(self.run_check()["instances"][1]["ignoresDomainReset"])
        # A domain with no reset signal has no reset, whatever its kind says.
        self.site_slot["domain"].update(reset=False, resetKind="async")
        self.assertFalse(self.run_check()["instances"][1]["ignoresDomainReset"])
        self.setUp()
        second = {**copy.deepcopy(self.site_slot), "path": "Top/slot2"}
        second["domain"]["clock"] = "clk2"
        self.sites["instances"].append(second)
        self.files["slot2.json"] = encode(self.slot)
        self.binding["instances"]["Top/slot2"] = {"contract": "slot2.json", "sha256": digest(self.files["slot2.json"])}
        self.rejects("one caller clock, found")
        second["domain"]["clock"] = "clk"
        self.run_check()

    def test_latency(self):
        def entry(value):
            return lambda: self.slot["latency"]["q"].update(d=value)

        self.cases((entry(2), "integer 0 or 1"), (entry(True), "integer 0 or 1"), (entry(None), "integer 0 or 1"),
                   (lambda: self.slot["latency"]["q"].pop("d"), "each output and each input"),
                   (lambda: self.slot["latency"]["q"].update(clk=1), "each output and each input"),
                   (lambda: self.slot["latency"].pop("full"), "each output and each input"),
                   (lambda: self.slot["relation"].update(late=None), "needs a Lean theorem"),
                   (lambda: self.div["latency"]["y"].update(a=1), "latency 1 needs a clock"),
                   (lambda: self.div["relation"].update(late="x"), "no latency 1 entry"),
                   # `push` reads `full`. A same-edge answer closes the loop.
                   (lambda: self.slot["latency"]["full"].update(push=0), "same-edge cycle through Top/slot/full Top/slot/push"),
                   # No logic loop. The box owes `full` only after `push` meets its condition.
                   (entry(0), "same-edge cycle through Top/slot/full Top/slot/push"),
                   (lambda: self.sites["paths"].append({"from": ["Top/div", "y"], "to": ["Top/div", "b"]}),
                    "same-edge cycle through Top/div/y Top/div/b"),
                   (lambda: self.sites["paths"].append({"from": ["Top/div", "y"], "to": ["Top/slot", "clk"]}),
                    "a box output reaches the clock pin Top/slot/clk"),
                   (lambda: self.sites["paths"].append({"from": ["Top/div", "a"], "to": ["Top/div", "b"]}), "unknown box out pin"),
                   (lambda: self.sites["paths"].append({"from": ["Top/no", "y"], "to": ["Top/div", "b"]}), "unknown box out pin"))

    def test_environment_stays_open(self):
        """The JSON conditions explain the Lean `env`. An empty list must not close it or cut an arc."""
        self.div["environment"] = []
        div = self.run_check()["instances"][0]
        self.assertEqual((div["open"], div["describedEnvironment"]), (["environment", "total"], []))
        self.slot["environment"] = []
        self.assertEqual(self.run_check()["instances"][1]["open"], ["environment", "total", "late"])
        # `q` reads `d` at the same edge. The slot is not Moore, so `full` also waits for `push`.
        self.slot["latency"]["q"]["d"] = 0
        self.rejects("same-edge cycle through Top/slot/full Top/slot/push")
        # A condition list that omits `push` gives the same result.
        self.slot["environment"] = [{"id": "partial", "inputs": ["rst"], "state": True, "text": "rst only"}]
        self.rejects("same-edge cycle through Top/slot/full Top/slot/push")

    def test_environment(self):
        def slot(**change):
            return lambda: self.slot["environment"][0].update(change)

        self.cases((slot(inputs=["full"]), "full is an output"), (slot(inputs=["clk"]), "clk is not a data input"),
                   (slot(inputs=[]), "name at least one input"), (slot(text=" "), "expected nonblank text"),
                   (lambda: self.slot["environment"].append(self.slot["environment"][0]), "duplicate environment condition"),
                   (lambda: self.slot.pop("environment"), "expected exactly the keys"),
                   (lambda: self.div["environment"][0].update(state=True), "only a clocked box has state"),
                   (lambda: self.div["evidence"][0].update(limits=""), "expected nonblank text"),
                   (lambda: self.div["evidence"][0].update(sha256="0" * 64), "example/tb.v differs"))

    def test_cli(self):
        def run(sites, pin):
            return subprocess.run([sys.executable, "-B", "-m", "SpinalLean.proposals.blackbox.check", "--top", "Top",
                                   "--binding-sha256", pin, "--binding", HERE / "example/binding.json",
                                   "--sites", sites, "--root", HERE], cwd=ROOT, capture_output=True, text=True)

        good = run(HERE / "example/sites.json", BINDING_SHA256)
        self.assertEqual((good.returncode, json.loads(good.stdout)["accepted"]), (0, False))
        self.site_div["sources"] = [hashlib.sha256(raw("example/name_only/ExtDiv.v")).hexdigest()]
        with tempfile.TemporaryDirectory() as temp:
            sites = Path(temp, "sites.json")
            sites.write_bytes(encode(self.sites))
            bad = run(sites, BINDING_SHA256)
        self.assertEqual((bad.returncode, bad.stdout), (2, ""))
        self.assertIn("Top/div: implementation sources differ from the contract", bad.stderr)


if __name__ == "__main__":
    unittest.main()

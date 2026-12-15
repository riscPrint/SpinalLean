"""Fixture tests for the independent checker. Run: python3 -m unittest discover -s tests -v

The tests play both sides. `Worker` compiles and exports proofs with the Lean toolchain.
`spinallean-check` sees only the files that a recipient would have. No test is M3 evidence.
"""

import copy
import hashlib
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
FIXTURES = ROOT / "fixtures"
CONTRACT = FIXTURES / "contract.json"
ROCKET = ROOT.parent / "contracts" / "rocket-v1.json"
CHECKER = ROOT / ".lake" / "build" / "bin" / "spinallean-check"
NS = "SpinalLean.Fixture"
CLAIMS = [f"{NS}.Cert.FIXTURE.{op}.{kind}" for op in ("ADD", "ADDW")
          for kind in ("sailSemantics", "modelResult", "rtlCorrespondence")]
ADDW_MODEL = f"{NS}.Cert.FIXTURE.ADDW.modelResult"
RTL = (FIXTURES / "alu.v").read_text()
ZERO_EXTEND_RTL = RTL.replace("{{32{sum[31]}}, sum[31:0]}", "{32'd0, sum[31:0]}")
MODEL = (FIXTURES / "lean" / "Model.lean").read_text()
ZERO_EXTEND_MODEL = MODEL.replace("signExtend 64", "setWidth 64")
PROOF = (FIXTURES / "lean" / "Proof.lean").read_text()
REFERENCE = (FIXTURES / "lean" / "Reference.lean").read_text()


def run(*cmd, **kw):
    return subprocess.run([str(c) for c in cmd], capture_output=True, text=True, **kw)


def sha(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def replace_theorem(source, name, text):
    """Replace the theorem `name` in a Lean source with `text`."""
    start = source.index(f"theorem {name} ")
    end = source.index("\n\n", start)
    return source[:start] + text + source[end:]


ADDW_NAME = "Cert.FIXTURE.ADDW.modelResult"
ADDW_TYPE = "∀ a b : BitVec 64, aluOut 0#5 0#1 a b = refAddw a b"


class Worker:
    """An untrusted proof author with a private workspace."""

    def __init__(self, tmp):
        self.tmp, self.count = Path(tmp), 0

    def export(self, sources, module, names, options=()):
        """Compile {module: source} in order. Return the export of `names` from `module`."""
        self.count += 1
        work = self.tmp / f"work{self.count}"
        work.mkdir()
        # leanexport also invokes lean by name outside the project's toolchain directory.
        env = {**os.environ, "PATH": str(LEAN) + os.pathsep + os.environ["PATH"],
               "LEAN_PATH": f"{work}:{ROOT / '.lake/build/lib/lean'}"}
        for name, text in sources.items():
            (work / f"{name}.lean").write_text(text)
            r = run(LEAN / "lean", "-o", f"{name}.olean", f"{name}.lean", cwd=work, env=env)
            if r.returncode:
                raise AssertionError(r.stdout + r.stderr)
        r = run(LEAN / "leanexport", *options, module, "--", *names, cwd=work, env=env)
        if r.returncode:
            raise AssertionError(r.stdout + r.stderr)
        out = work / "out.ndjson"
        out.write_text(r.stdout)
        return out

    def prove(self, proof=PROOF, names=CLAIMS, rtl=RTL, model=MODEL, reference=REFERENCE):
        path = self.tmp / f"rtl{self.count}.v"
        path.write_text(rtl)
        proof = proof.replace("@CONTRACT@", str(CONTRACT)).replace("@RTL@", str(path))
        return self.export({"Reference": reference, "Model": model,
                            "LowerRtl": (FIXTURES / "lean" / "LowerRtl.lean").read_text(),
                            "Proof": proof}, "Proof", names)


def setUpModule():
    global LEAN, TMP, WORKER, HONEST, MODEL_EXPORT, REFERENCE_EXPORT, VERSION
    r = run("lake", "build", cwd=ROOT)
    if r.returncode:
        raise AssertionError(r.stdout + r.stderr)
    LEAN = Path(run("lake", "env", "lean", "--print-prefix", cwd=ROOT).stdout.strip()) / "bin"
    VERSION = {"version": run(LEAN / "lean", "--short-version").stdout.strip(),
               "githash": run(LEAN / "lean", "--githash").stdout.strip()}
    TMP = tempfile.TemporaryDirectory(prefix="spinallean-checker-")
    unittest.addModuleCleanup(TMP.cleanup)
    WORKER = Worker(TMP.name)
    HONEST = WORKER.prove()
    MODEL_EXPORT = WORKER.export({"Model": MODEL}, "Model", [f"{NS}.aluOut"])
    REFERENCE_EXPORT = WORKER.export({"Reference": REFERENCE}, "Reference",
                                     [f"{NS}.{n}" for n in ("refAdd", "refAddw", "specAdd", "specAddw")])


class Records:
    """An export as JSON records, for forging."""

    def __init__(self, path):
        self.lines = [json.loads(x) for x in Path(path).read_text().splitlines()]
        self.names = {0: ""}
        for x in self.lines:
            if "in" in x:
                part = x.get("str") or x["num"]
                leaf = str(part.get("str", part.get("i")))
                pre = self.names[part["pre"]]
                self.names[x["in"]] = f"{pre}.{leaf}" if pre else leaf

    def find(self, kind, name):
        return next(x for x in self.lines if kind in x and self.names[x[kind]["name"]] == name)

    def save(self):
        fd, path = tempfile.mkstemp(dir=TMP.name)
        with os.fdopen(fd, "w") as f:
            f.writelines(json.dumps(x) + "\n" for x in self.lines)
        return Path(path)


class CheckerCase(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(dir=TMP.name))

    def check(self, proof=None, rtl=RTL, model=None, reference=None, contract=CONTRACT,
              edit_binding=None, edit_manifest=None, extra=None, fixture=True, args=(), prefix=(),
              swap_rtl=None, crash=False):
        """Bind the recipient's files, build a package with agreeing hashes and run the checker."""
        d = self.dir
        shutil.rmtree(d)
        (d / "package").mkdir(parents=True)
        (d / "rtl.v").write_text(rtl)
        shutil.copy(model or MODEL_EXPORT, d / "model.ndjson")
        shutil.copy(reference or REFERENCE_EXPORT, d / "reference.ndjson")
        ids = {"contractSha256": sha(contract), "rtlSha256": sha(d / "rtl.v"),
               "modelSha256": sha(d / "model.ndjson"), "referenceSha256": sha(d / "reference.ndjson")}
        ports = {"in1": "io_in1", "in2": "io_in2", "fn": "io_fn", "dw": "io_dw", "out": "io_out"}
        binding = {"schema": "spinallean.binding.v1", "contractSha256": ids["contractSha256"],
                   "source": json.loads(Path(contract).read_text())["source"], "parameters": {"xLen": 64},
                   "rtl": {"sha256": ids["rtlSha256"], "top": "FixtureAlu", "ports": ports},
                   "modelSha256": ids["modelSha256"], "referenceSha256": ids["referenceSha256"],
                   "lean": dict(VERSION)}
        manifest = {"schema": "spinallean.package.v1", **ids}
        for edit, obj in ((edit_binding, binding), (edit_manifest, manifest)):
            if edit:
                edit(obj)
        (d / "binding.json").write_text(json.dumps(binding))
        (d / "package" / "manifest.json").write_text(json.dumps(manifest))
        shutil.copy(proof or HONEST, d / "package" / "proof.ndjson")
        if extra:
            extra(d / "package")
        if swap_rtl is not None:
            (d / "rtl.v").write_bytes(swap_rtl)
        r = run(*prefix, CHECKER, "--contract", contract, "--binding", d / "binding.json",
                "--rtl", d / "rtl.v", "--model", d / "model.ndjson", "--reference",
                d / "reference.ndjson", "--package", d / "package",
                *(["--fixture"] if fixture else []), *args)
        if crash:
            self.assertNotEqual(r.returncode, 0)
            self.assertEqual(r.stdout, "")
            return None
        self.assertNotEqual(r.returncode, 2, r.stderr)
        self.assertEqual(r.stderr, "")
        report = json.loads(r.stdout)
        self.assertEqual(r.returncode, 0 if report["accepted"] else 1)
        return report

    def status(self, report, claim):
        return next(o for o in report["obligations"] if o.get("claim") == claim)

    def assertOpen(self, report, claim, code, status="UNKNOWN"):
        self.assertFalse(report["accepted"])
        o = self.status(report, claim)
        self.assertEqual((o["status"], o.get("code")), (status, code), o)

    def assertRejected(self, report, code):
        self.assertFalse(report["accepted"])
        self.assertIn(code, [r["code"] for r in report["rejections"]])


class Honest(CheckerCase):
    def test_accepts_the_complete_fixture_and_labels_it(self):
        report = self.check()
        self.assertTrue(report["accepted"], report)
        self.assertEqual({o["status"] for o in report["obligations"]}, {"PROVED"})
        self.assertEqual([o["claim"] for o in report["obligations"][:-1]], CLAIMS)
        self.assertEqual(report["obligations"][-1]["evidence"], "independent-replay")
        self.assertTrue(report["fixture"])
        self.assertIn("not evidence for M3", report["notice"])
        self.assertEqual(report["contract"]["scope"], "fixture-only")
        self.assertEqual(report["identities"]["binding"], sha(self.dir / "binding.json"))
        self.assertEqual(report["observed"]["top"], "FixtureAlu")
        self.assertEqual(report["observed"]["ports"]["out"], "io_out")

    def test_accepts_helper_types_and_lemmas(self):
        helper = ("inductive Op where | add | addw\n\n"
                  "structure Wrap where\n  op : Op\n  bits : BitVec 64\n\n"
                  f"theorem {ADDW_NAME} : {ADDW_TYPE} := by\n  intro a b\n"
                  "  have : (Wrap.mk Op.addw (refAddw a b)).bits = refAddw a b := rfl\n"
                  "  rw [← this]\n  simp [aluOut, refAddw, BitVec.setWidth_add]")
        report = self.check(WORKER.prove(replace_theorem(PROOF, ADDW_NAME, helper)))
        self.assertTrue(report["accepted"], report)

    @unittest.skipUnless(shutil.which("sandbox-exec"), "needs macOS sandbox-exec")
    def test_replay_needs_no_network_process_or_write(self):
        policy = ("(version 1)(allow default)(deny network*)(deny process-fork)(deny file-write*)"
                  "(deny process-exec)"
                  f'(allow process-exec (literal "{CHECKER.resolve()}"))')
        blocked = run("sandbox-exec", "-p", policy, "/bin/echo", "x")
        self.assertNotEqual(blocked.returncode, 0)
        self.assertTrue(self.check(prefix=("sandbox-exec", "-p", policy))["accepted"])


class Claims(CheckerCase):
    def forge(self, text, names=CLAIMS, **kw):
        return self.check(WORKER.prove(replace_theorem(PROOF, ADDW_NAME, text), names), **kw)

    def test_missing_claim(self):
        report = self.check(WORKER.prove(names=[c for c in CLAIMS if c != ADDW_MODEL]))
        self.assertOpen(report, ADDW_MODEL, "MISSING_CLAIM")
        self.assertEqual(self.status(report, CLAIMS[0])["status"], "PROVED")
        self.assertEqual(report["obligations"][-1]["status"], "UNKNOWN")

    def test_restricted_domain_cannot_hide_zero_extension(self):
        """The mutated hardware is bound. The proof is valid, but it excludes bit 31."""
        proof = replace_theorem(PROOF, ADDW_NAME, f"""theorem {ADDW_NAME} :
    ∀ a b : BitVec 64, (a + b).getLsbD 31 = false → aluOut 0#5 0#1 a b = refAddw a b := by
  intro a b h
  have m : ((a + b).setWidth 32).msb = false := by
    simpa [BitVec.msb_eq_getLsbD_last] using h
  have e : a.setWidth 32 + b.setWidth 32 = (a + b).setWidth 32 := by
    simp [BitVec.setWidth_add]
  rw [refAddw, e, BitVec.signExtend_eq_setWidth_of_msb_false m]
  rfl""")
        low = proof.index("theorem low_word")
        proof = proof[:low] + proof[proof.index("theorem Cert.FIXTURE.ADD.sail"):]
        proof = replace_theorem(proof, "Cert.FIXTURE.ADDW.rtlCorrespondence",
                                "theorem Cert.FIXTURE.ADDW.rtlCorrespondence :\n"
                                "    ∀ a b : BitVec 64, rtlOut 0#5 0#1 a b = aluOut 0#5 0#1 a b := by\n"
                                "  intro a b\n"
                                "  show (0#32 ++ BitVec.extractLsb' 0 32 (a + b) : BitVec 64) = "
                                "((a + b).setWidth 32).setWidth 64\n"
                                "  apply BitVec.eq_of_getLsbD_eq\n  intro i hi\n"
                                "  rw [BitVec.getLsbD_append]\n"
                                "  by_cases h : i < 32 <;> simp [h, hi]")
        export = WORKER.prove(proof, rtl=ZERO_EXTEND_RTL, model=ZERO_EXTEND_MODEL)
        model = WORKER.export({"Model": ZERO_EXTEND_MODEL}, "Model", [f"{NS}.aluOut"])
        report = self.check(export, rtl=ZERO_EXTEND_RTL, model=model)
        self.assertOpen(report, ADDW_MODEL, "CLAIM_MISMATCH")
        # Every other claim is true of the mutant, so only the statement check catches it.
        self.assertEqual(report["rejections"], [])
        self.assertEqual([o["requirement"] for o in report["obligations"] if o["status"] != "PROVED"],
                         ["FIXTURE.ADDW", "*"])

    def test_contradictory_assumption(self):
        report = self.forge(f"theorem {ADDW_NAME} :\n    ∀ a b : BitVec 64, False → "
                            "aluOut 0#5 0#1 a b = refAddw a b := by\n  intro a b h\n  exact h.elim")
        self.assertOpen(report, ADDW_MODEL, "CLAIM_MISMATCH")

    def test_other_operation_under_the_required_name(self):
        report = self.forge(f"theorem {ADDW_NAME} :\n    ∀ a b : BitVec 64, "
                            "aluOut 0#5 1#1 a b = refAdd a b := by\n  intro a b\n  simp [aluOut, refAdd]")
        self.assertOpen(report, ADDW_MODEL, "CLAIM_MISMATCH")

    def test_monitor_result_in_place_of_the_observed_output(self):
        report = self.forge(f"theorem {ADDW_NAME} :\n    ∀ a b : BitVec 64, "
                            "refAddw a b = refAddw a b := fun _ _ => rfl")
        self.assertOpen(report, ADDW_MODEL, "CLAIM_MISMATCH")

    def test_definition_is_not_a_theorem(self):
        x = Records(HONEST)
        t = x.find("thm", ADDW_MODEL)
        t["def"] = {**t.pop("thm"), "hints": "abbrev", "safety": "safe"}
        self.assertOpen(self.check(x.save()), ADDW_MODEL, "NOT_A_THEOREM")


class Axioms(CheckerCase):
    def forge(self, text, names=CLAIMS):
        return self.check(WORKER.prove(replace_theorem(PROOF, ADDW_NAME, text), names))

    def test_sorry(self):
        report = self.forge(f"theorem {ADDW_NAME} : {ADDW_TYPE} := sorry")
        self.assertOpen(report, ADDW_MODEL, "UNAPPROVED_AXIOM")

    def test_extra_axiom(self):
        report = self.forge(f"axiom trust : {ADDW_TYPE}\n\ntheorem {ADDW_NAME} : {ADDW_TYPE} := trust")
        self.assertOpen(report, ADDW_MODEL, "UNAPPROVED_AXIOM")
        self.assertRejected(report, "UNAPPROVED_AXIOM")

    def test_unused_axiom_rejects_the_package(self):
        report = self.check(WORKER.prove(
            PROOF.replace("theorem low_word", "axiom unused : False\n\ntheorem low_word"),
            CLAIMS + [f"{NS}.unused"]))
        self.assertRejected(report, "UNAPPROVED_AXIOM")

    def unchecked(self, fact, tactic):
        """A true claim whose proof term also contains a fact from an unchecked evaluation."""
        return (f"theorem {ADDW_NAME} : {ADDW_TYPE} := by\n  intro a b\n"
                f"  have fact : {fact} := by {tactic}\n"
                "  have claim : aluOut 0#5 0#1 a b = refAddw a b := by\n"
                "    simp [aluOut, refAddw, BitVec.setWidth_add]\n"
                "  exact (And.intro fact claim).right")

    def test_native_evaluation(self):
        report = self.forge(self.unchecked("(2 : Nat) ^ 10 = 1024", "native_decide"))
        self.assertOpen(report, ADDW_MODEL, "UNAPPROVED_AXIOM")

    def test_unchecked_solver_verdict(self):
        fact = "∀ x y : BitVec 8, (x &&& y) + (x ||| y) = x + y"
        source = replace_theorem(PROOF, ADDW_NAME, self.unchecked(fact, "intro x y; bv_decide"))
        report = self.check(WORKER.prove("import Std.Tactic.BVDecide\n" + source))
        self.assertOpen(report, ADDW_MODEL, "UNAPPROVED_AXIOM")


class Targets(CheckerCase):
    def test_rtl_that_differs_from_the_binding(self):
        self.assertRejected(self.check(swap_rtl=ZERO_EXTEND_RTL.encode()), "TARGET_MISMATCH")

    def test_other_bound_target_with_an_agreeing_manifest(self):
        report = self.check(rtl=ZERO_EXTEND_RTL)
        self.assertRejected(report, "REDEFINED")
        self.assertOpen(report, f"{NS}.Cert.FIXTURE.ADDW.rtlCorrespondence", "REDEFINED")

    def test_kernel_rejects_the_old_proof_for_the_other_target(self):
        """The package omits its own RTL definition, so only the proof term can fail."""
        x = Records(HONEST)
        x.lines.remove(x.find("def", f"{NS}.rtlOut"))
        self.assertTrue(self.check(x.save())["accepted"])
        report = self.check(x.save(), rtl=ZERO_EXTEND_RTL)
        self.assertOpen(report, f"{NS}.Cert.FIXTURE.ADDW.rtlCorrespondence", "KERNEL_REJECTED")
        self.assertEqual(self.status(report, f"{NS}.Cert.FIXTURE.ADD.rtlCorrespondence")["status"],
                         "PROVED")

    def test_stale_manifest(self):
        for key in ("contractSha256", "rtlSha256", "modelSha256", "referenceSha256"):
            with self.subTest(key):
                self.assertRejected(self.check(edit_manifest=lambda m: m.update({key: "0" * 64})),
                                    "STALE_EVIDENCE")

    def test_changed_reference_with_agreeing_binding(self):
        weak = REFERENCE.replace(".signExtend 64", ".setWidth 64")
        export = WORKER.export({"Reference": weak}, "Reference",
                               [f"{NS}.{n}" for n in ("refAdd", "refAddw", "specAdd", "specAddw")])
        self.assertRejected(self.check(reference=export), "REFERENCE_UNAPPROVED")

    def test_changed_reference_definition(self):
        weak = REFERENCE.replace("(a.setWidth 32 + b.setWidth 32).signExtend 64",
                                 "(a.setWidth 32 + b.setWidth 32).setWidth 64")
        proof = replace_theorem(PROOF, "Cert.FIXTURE.ADDW.sailSemantics", "")
        proof = replace_theorem(proof, ADDW_NAME, f"theorem {ADDW_NAME} : {ADDW_TYPE} := sorry")
        names = [c for c in CLAIMS if c != f"{NS}.Cert.FIXTURE.ADDW.sailSemantics"]
        report = self.check(WORKER.prove(proof, names, reference=weak))
        self.assertRejected(report, "REDEFINED")
        self.assertOpen(report, ADDW_MODEL, "REDEFINED")

    def test_binding_for_other_source_or_toolchain(self):
        self.assertRejected(self.check(edit_binding=lambda b: b["source"].update(revision="x")),
                            "BINDING_MISMATCH")
        self.assertRejected(self.check(edit_binding=lambda b: b["lean"].update(githash="x")),
                            "TOOLCHAIN_MISMATCH")
        self.assertRejected(self.check(edit_binding=lambda b: b.pop("parameters")), "BINDING_INVALID")

    def test_hash_implementation(self):
        for n in (0, 1, 55, 56, 63, 64, 65, 119, 120, 1000):
            data = bytes(i * 7 % 256 for i in range(n))
            report = self.check(swap_rtl=data)
            self.assertEqual(report["identities"]["rtl"], hashlib.sha256(data).hexdigest())

    def test_unsupported_rtl(self):
        claim = f"{NS}.Cert.FIXTURE.ADD.rtlCorrespondence"
        shortcut = RTL.replace("  assign io_adder", "`ifdef FORMAL\n  assign io_adder")
        cases = {
            "formal-only shortcut": shortcut,
            "sequential logic": RTL.replace("  wire [63:0] sum;", "  reg [63:0] sum;"),
            "width extension": RTL.replace("{{32{sum[31]}}, sum[31:0]}", "sum[31:0]"),
            "extra input": RTL.replace("  input  wire        io_dw,", "  input wire io_dw, input wire hide,"),
            "combinational loop": RTL.replace("assign sum = io_in1", "assign sum = word"),
            "two drivers": RTL.replace("  assign io_adder", "  assign sum = io_in1;\n  assign io_adder"),
            "undriven": RTL.replace("  assign sum = io_in1 + io_in2;\n", ""),
            "wrong top": RTL.replace("FixtureAlu", "Other"),
            "second module": RTL + "module X (input a); endmodule\n",
        }
        for name, rtl in cases.items():
            with self.subTest(name):
                self.assertNotEqual(rtl, RTL)
                self.assertOpen(self.check(rtl=rtl), claim, "RTL_UNSUPPORTED", "UNSUPPORTED")

    def test_invalid_model(self):
        cases = {
            "axiom": "axiom magic : BitVec 64\n\nnoncomputable def aluOut (_ : BitVec 5) (_ : BitVec 1) "
                     "(_ _ : BitVec 64) : BitVec 64 := magic",
            "type": "def aluOut (_ : BitVec 5) (_ : BitVec 1) (a _ : BitVec 32) : BitVec 32 := a",
            "sorry": "def aluOut (_ : BitVec 5) (_ : BitVec 1) (_ _ : BitVec 64) : BitVec 64 := sorry",
        }
        for name, body in cases.items():
            with self.subTest(name):
                model = WORKER.export({"Model": f"namespace {NS}\n{body}\nend {NS}\n"}, "Model",
                                      [f"{NS}.aluOut"])
                self.assertOpen(self.check(model=model), CLAIMS[0], "MODEL_INVALID", "INVALID_MODEL")

    def test_model_must_not_read_the_reference(self):
        body = (f"import Reference\nnamespace {NS}\ndef aluOut (_ : BitVec 5) (dw : BitVec 1) "
                f"(a b : BitVec 64) : BitVec 64 := if dw = 1#1 then refAdd a b else refAddw a b\nend {NS}\n")
        export = WORKER.export({"Reference": REFERENCE, "Model": body}, "Model", [f"{NS}.aluOut"])
        self.assertOpen(self.check(model=export), CLAIMS[0], "MODEL_INVALID", "INVALID_MODEL")
        x = Records(export)
        for name in ("refAdd", "refAddw"):
            x.lines.remove(x.find("def", f"{NS}.{name}"))
        self.assertOpen(self.check(model=x.save()), CLAIMS[0], "MODEL_INVALID", "INVALID_MODEL")

    def test_frontend_meaning(self):
        """The kernel evaluates the lowered RTL on the defect from the acceptance criteria."""
        for rtl, word in ((RTL, "0xffffffff80000000"), (ZERO_EXTEND_RTL, "0x80000000")):
            WORKER.prove(f"""import LowerRtl
lower_rtl out "@CONTRACT@" "@RTL@"
example : out 0#5 0#1 0x7fffffff#64 1#64 = {word}#64 := by decide
example : out 0#5 1#1 0x7fffffff#64 1#64 = 0x80000000#64 := by decide
example : out 0#5 1#1 0xffffffffffffffff#64 2#64 = 1#64 := by decide
example : out 3#5 0#1 0x1234#64 1#64 = 0x1234#64 := by decide
""", names=["out"], rtl=rtl)


class UntrustedPackage(CheckerCase):
    def test_extra_files_are_refused_and_never_run(self):
        marker = Path(TMP.name) / "executed"
        for name in ("lakefile.lean", "check.sh", "Proof.olean", "plugin.dylib", "contract.json"):
            def add(package):
                f = package / name
                f.write_text(f"#!/bin/sh\ntouch {marker}\n")
                f.chmod(0o755)
            with self.subTest(name):
                self.assertRejected(self.check(extra=add), "UNEXPECTED_FILE")
        self.assertFalse(marker.exists())

    def test_links_are_refused(self):
        def link(package):
            (package / "proof.ndjson").unlink()
            (package / "proof.ndjson").symlink_to(HONEST)
        self.assertRejected(self.check(extra=link), "UNEXPECTED_FILE")

    def test_metadata_is_not_proof(self):
        self.assertRejected(self.check(edit_manifest=lambda m: m.update(status="PROVED")),
                            "MANIFEST_INVALID")
        empty = Records(HONEST)
        empty.lines = empty.lines[:1]
        report = self.check(empty.save())
        for claim in CLAIMS:
            self.assertOpen(report, claim, "MISSING_CLAIM")

    def test_forged_proof_term(self):
        x = Records(HONEST)
        x.find("thm", ADDW_MODEL)["thm"]["value"] = x.find("thm", CLAIMS[1])["thm"]["value"]
        report = self.check(x.save())
        self.assertOpen(report, ADDW_MODEL, "KERNEL_REJECTED")
        self.assertRejected(report, "KERNEL_REJECTED")

    def test_invalid_unused_declaration_rejects_the_package(self):
        x = Records(HONEST)
        name = max(x.names) + 1
        bad = copy.deepcopy(x.find("thm", CLAIMS[0]))
        bad["thm"].update(name=name, all=[name], value=x.find("thm", ADDW_MODEL)["thm"]["value"])
        x.lines += [{"in": name, "str": {"pre": 0, "str": "unused"}}, bad]
        report = self.check(x.save())
        self.assertRejected(report, "KERNEL_REJECTED")
        self.assertEqual({o["status"] for o in report["obligations"][:-1]}, {"PROVED"})
        self.assertEqual(report["obligations"][-1]["status"], "UNKNOWN")

    def test_unsafe_declaration(self):
        for safety in ("unsafe", "partial"):
            x = Records(HONEST)
            name = max(x.names) + 1
            d = copy.deepcopy(x.find("def", f"{NS}.aluOut"))
            d["def"].update(name=name, all=[name], safety=safety)
            x.lines += [{"in": name, "str": {"pre": 0, "str": "helper"}}, d]
            self.assertRejected(self.check(x.save()), "UNSAFE_DECLARATION")

    def test_reserved_name(self):
        report = self.check(WORKER.prove(
            PROOF.replace("theorem low_word", "theorem Checker.FIXTURE.ADD : True := trivial\n\ntheorem low_word"),
            CLAIMS + [f"{NS}.Checker.FIXTURE.ADD"]))
        self.assertRejected(report, "RESERVED_NAME")

    def test_malformed_export(self):
        def broken(edit):
            x = Records(HONEST)
            edit(x)
            return x.save()

        def inductive(x):
            next(l for l in x.lines if "inductive" in l)["inductive"]["types"][0]["ctors"] = [0]

        cases = {
            "other toolchain": (lambda x: x.lines[0]["meta"]["lean"].update(githash="x"), "TOOLCHAIN_MISMATCH"),
            "other format": (lambda x: x.lines[0]["meta"]["format"].update(version="9"), "MALFORMED"),
            "duplicate": (lambda x: x.lines.append(x.find("thm", CLAIMS[0])), "MALFORMED"),
            "unknown record": (lambda x: x.lines.append({"run": "x"}), "MALFORMED"),
            "missing constructor": (inductive, "MALFORMED"),
        }
        for name, (edit, code) in cases.items():
            with self.subTest(name):
                self.assertRejected(self.check(broken(edit)), code)

    def test_unbound_variable(self):
        def forged(index):
            x = Records(HONEST)
            ie = max(l["ie"] for l in x.lines if "ie" in l) + 1
            t = x.find("thm", ADDW_MODEL)
            x.lines.insert(x.lines.index(t), {"ie": ie, "bvar": index})
            t["thm"]["value"] = ie
            return x.save()
        self.assertOpen(self.check(forged(70000)), ADDW_MODEL, "MALFORMED")
        # Lean aborts the process above its own limit. There is no report and no success.
        self.check(forged(2**21), crash=True)

    def test_timeout_is_not_a_pass(self):
        report = self.check(args=("--timeout", "0"))
        self.assertOpen(report, CLAIMS[0], "TIMEOUT", "TIMEOUT")


class Contracts(CheckerCase):
    def test_changed_contract(self):
        base = json.loads(CONTRACT.read_text())
        cases = {
            "dropped requirement": lambda c: c["requirements"].pop(),
            "restricted operands": lambda c: c["operandRestrictions"].append("(in1 + in2)[31] == 0"),
            "dropped evidence": lambda c: c["requiredEvidence"].remove("rtl-correspondence"),
        }
        for name, edit in cases.items():
            with self.subTest(name):
                c = copy.deepcopy(base)
                edit(c)
                path = Path(TMP.name) / "changed.json"
                path.write_text(json.dumps(c))
                self.assertRejected(self.check(contract=path), "CONTRACT_UNAPPROVED")

    def test_fixture_contract_needs_the_fixture_flag(self):
        self.assertRejected(self.check(fixture=False), "CONTRACT_UNAPPROVED")
        self.assertRejected(self.check(contract=ROCKET), "CONTRACT_UNAPPROVED")

    def test_rocket_rejects_stand_in_reference(self):
        """Stand-in definitions show the real statements. They are not Rocket or Sail evidence."""
        ids = ("ADD", "ADDW")
        source = (REFERENCE + MODEL).replace("SpinalLean.Fixture", "SpinalLean")
        source = source.replace("refAdd", "sailAdd").replace("aluOut", "rocketOut")
        both = "\n".join(l for l in source.splitlines() if not l.startswith("/-!"))
        proof = both + """
theorem SpinalLean.Cert.RV64.ADD.modelResult :
    ∀ a b : BitVec 64, SpinalLean.rocketOut 0#5 1#1 a b = SpinalLean.sailAdd a b := by
  intro a b; simp [SpinalLean.rocketOut, SpinalLean.sailAdd]
theorem SpinalLean.Cert.RV64.ADDW.modelResult :
    ∀ a b : BitVec 64, SpinalLean.rocketOut 0#5 0#1 a b = SpinalLean.sailAddw a b := by
  intro a b; simp [SpinalLean.rocketOut, SpinalLean.sailAddw, BitVec.setWidth_add]
"""
        export = lambda names: WORKER.export({"Rocket": proof}, "Rocket", [f"SpinalLean.{n}" for n in names])
        report = self.check(export([f"Cert.RV64.{i}.modelResult" for i in ids]), contract=ROCKET,
                            model=export(["rocketOut"]), reference=export(["sailAdd", "sailAddw"]),
                            fixture=False)
        self.assertFalse(report["accepted"])
        self.assertFalse(report["fixture"])
        self.assertRejected(report, "REFERENCE_UNAPPROVED")


if __name__ == "__main__":
    unittest.main()

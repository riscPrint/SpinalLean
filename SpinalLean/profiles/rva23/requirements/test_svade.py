"""Hand-checked cases and negative controls for the P2 spec. No proof replay."""
import hashlib
from itertools import product
import json
from pathlib import Path
import subprocess
import sys
import tarfile
import tempfile
import unittest

if __package__:
    from .svade import HERE, ID, leaf
else:
    from svade import HERE, ID, leaf

SL = HERE.parents[2]
OFF = dict(svadu=False, m_adue=False, h_adue=False)


class Leaf(unittest.TestCase):
    def test_all_bit_pairs(self):
        # Column order A,D = 00 01 10 11. Use an independent expected table.
        for access, code, cases in (
            ("fetch", 12, "FFCC"), ("load", 13, "FFCC"),
            ("store", 15, "FFFC"), ("amo", 15, "FFFC"),
            ("manage", 15, "FFCC"), ("zero", 15, "FFFC"),
            ("prefetch", None, "BBBB"),
        ):
            for (a, d), case in zip(product((False, True), repeat=2), cases, strict=True):
                with self.subTest(access=access, a=a, d=d):
                    result = leaf("S", "Sv39", access, a=a, d=d, **OFF)
                    self.assertEqual(result, {"F": f"fault {code}", "C": "continue", "B": "bypass"}[case])

    def test_effective_controls(self):
        for m, h, expected in (
            (False, False, ("fault 15", "fault 15", "fault 23")),
            (True, False, ("update required", "fault 15", "update required")),
            (True, True, ("update required",) * 3),
        ):
            for stage, fault in zip(("S", "VS", "G"), expected, strict=True):
                cfg = dict(svadu=True, m_adue=m, h_adue=h, a=True, d=False)
                for width in ("39", "48", "57"):
                    mode = "Sv" + width + ("x4" if stage == "G" else "")
                    self.assertEqual(leaf(stage, mode, "store", **cfg), fault)
                self.assertEqual(leaf(stage, "Bare", "store", **cfg), "bypass")
                self.assertEqual(leaf(stage, mode, "load", **cfg), "continue")
                if fault == "update required":
                    cfg.update(a=False, d=True)
                    self.assertEqual(leaf(stage, mode, "fetch", **cfg), "update required")

    def test_implicit_read_uses_original_cause(self):
        for access, cause in (("fetch", 20), ("load", 21), ("store", 23)):
            self.assertEqual(leaf("G", "Sv39x4", access, a=False, d=False, implicit_read=True, **OFF),
                             f"fault {cause}")
        self.assertEqual(leaf("G", "Sv39x4", "store", a=True, d=False, implicit_read=True, **OFF),
                         "continue")

    def test_invalid_inputs(self):
        valid = dict(stage="VS", mode="Sv39", access="load", a=True, d=True, **OFF)
        for change in (dict(m_adue=True), dict(svadu=True, h_adue=True), dict(a=None),
                       dict(mode="Sv39x4"), dict(stage="M"), dict(implicit_read=True), dict(access="other")):
            with self.subTest(change=change), self.assertRaises(ValueError):
                leaf(**(valid | change))


class Inventory(unittest.TestCase):
    def run_example(self, code, message, old="", new=""):
        data = (HERE / "svade.tsv").read_text(encoding="utf-8")
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "example.tsv"
            path.write_text(data.replace(old, new, 1), encoding="utf-8")
            result = subprocess.run([sys.executable, "-B", str(HERE / "svade.py"), str(path)],
                                    capture_output=True, text=True)
        self.assertEqual(result.returncode, code, result.stderr)
        self.assertEqual((result.stderr if code else result.stdout).strip(), message)

    def test_open(self):
        self.run_example(0, f"{ID}: inventory only, all open")

    def test_unobserved(self):
        self.run_example(1, "rejected: leaf: unobserved cannot establish PROVED, expected open",
                         "#leaf-decision\topen", "#leaf-decision\tPROVED")

    def test_structure_only(self):
        rvfi = SL / "rvfi"
        result = subprocess.check_output([sys.executable, "-B", str(rvfi / "check.py"),
                                          "--top", "Demo", "--lanes", "1",
                                          "--binding", str(rvfi / "example.json"),
                                          "--manifest", str(rvfi / "example.manifest.json")])
        report = json.loads(result)
        self.assertEqual(report["status"], "STRUCTURE_ONLY")
        self.assertIs(report["accepted"], False)
        self.run_example(1, "rejected: event: STRUCTURE_ONLY cannot establish PROVED, expected open",
                         "example.json\topen", "example.json\tPROVED")

    def test_substituted_evidence(self):
        self.run_example(1, "rejected: controls: expected unobserved", "unobserved", "PROVED")

    def test_wrong_link(self):
        self.run_example(1, "rejected: leaf: wrong or missing review link", "#leaf-decision", "#configuration")

    def test_missing_effects(self):
        row = next(line for line in (HERE / "svade.tsv").read_text().splitlines(True) if "\teffects\t" in line)
        self.run_example(1, "rejected: missing obligations: effects", row, "")

    def test_p1_and_model_inputs(self):
        rows = (HERE.parent / "index/index.tsv").read_text().splitlines()
        self.assertTrue(any(row.startswith(ID + "\tRVA23S64.privileged\tS\tmandatory\t3.1.2.2\t250-251\t-\topen\t")
                            for row in rows))
        model = SL / "riscv/model"
        hashes = {name: digest for digest, name in
                  (line.split() for line in (model / "SHA256SUMS").read_text().splitlines())}
        with tarfile.open(model / "lean-rv64d.tar.gz") as archive:
            for name in ("config.json", "model/LeanRV64D/PlatformConfig.lean", "model/LeanRV64D/VmemPte.lean",
                         "model/LeanRV64D/Vmem.lean", "model/LeanRV64D/VmemPtw.lean"):
                self.assertEqual(hashlib.sha256(archive.extractfile(name).read()).hexdigest(), hashes[name], name)

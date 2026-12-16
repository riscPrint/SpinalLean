"""P3 fixture checks. Run unittest discovery from the fork root."""
import csv
from copy import deepcopy
import json
import subprocess
import sys
import unittest

from SpinalLean.profiles.rva23.check.closure import EXAMPLE, check

TEXT = EXAMPLE.read_text(encoding="utf-8")
SVADE = "RVA23S64.Svade"
SUMMARY = "P3 fixture only: 14 requirements, 21 receipts. No proof replayed."


class Closure(unittest.TestCase):
    def setUp(self):
        self.data = json.loads(TEXT)
        self.rows = self.data["requirements"]

    def reject(self, reason, data=None):
        with self.assertRaisesRegex(ValueError, reason):
            check(json.dumps(self.data if data is None else data))

    def test_example(self):
        self.assertEqual(check(TEXT), SUMMARY)
        self.assertEqual(check(json.dumps(self.data, sort_keys=True)), SUMMARY)

    def test_source_coverage(self):
        # Compare the example to the independent P1 and P2 inventories.
        base = EXAMPLE.parents[1]
        with (base / "index/index.tsv").open(encoding="utf-8") as source:
            index = {r["id"]: r for r in csv.DictReader(source, delimiter="\t")}
        members = {k for k, row in index.items() if row["parent"] == "RVA23S64.Sha"}
        roots = {"RVA23S64." + k for k in ("Svbare", "Sv39", "Sha", "Svade", "Sv48", "Sv57")}
        self.assertEqual(set(self.rows), roots | members)
        for name in self.rows:
            level = "optional" if name in ("RVA23S64.Sv48", "RVA23S64.Sv57") else "mandatory"
            self.assertEqual(index[name]["level"], level)
        with (base / "requirements/svade.tsv").open(encoding="utf-8") as source:
            parts = {r["obligation"] for r in csv.DictReader(source, delimiter="\t")}
        self.assertEqual(set(self.rows[SVADE]), parts)

    def test_remove_each_requirement(self):
        for name in self.rows:
            with self.subTest(name=name):
                data = deepcopy(self.data)
                del data["requirements"][name]
                self.reject("missing " + name, data)

    def test_remove_each_obligation(self):
        for name, row in self.rows.items():
            for part in row:
                with self.subTest(name=name, part=part):
                    data = deepcopy(self.data)
                    del data["requirements"][name][part]
                    self.reject(f"{name}: missing {part}", data)

    def test_wrong_or_unresolved_receipts(self):
        for name, part, key, reason in (
            (SVADE, "event", "structure", "STRUCTURE_ONLY"),
            (SVADE, "leaf", "test", "TEST"),
            (SVADE, "leaf", "claim", "producer-claim"),
            (SVADE, "leaf", "f17", "another obligation"),
            ("RVA23S64.Sv39", "support", "f03", "another obligation"),
            ("RVA23S64.Sv39", "support", "open", "UNKNOWN"),
        ):
            with self.subTest(key=key):
                data = deepcopy(self.data)
                data["requirements"][name][part] = key
                self.reject(f"{name}/{part}: .*{reason}", data)

    def test_no_inline_evidence(self):
        for value in ("PROVED", "", "https://example.org/proof", "../requirements/svade.tsv",
                      "f16#PROVED", None, ["f16"], {"id": "f16", "status": "PROVED"}):
            with self.subTest(value=value):
                self.rows[SVADE]["leaf"] = value
                self.reject("Svade/leaf: expected a known fixture receipt ID")

    def test_configuration(self):
        for group, key, value, reason in (
            ("choices", "Sv48", False, "Sv57 requires Sv48"),
            ("parameters", "m_adue", True, "menvcfg.ADUE requires Svadu"),
            ("parameters", "h_adue", True, "henvcfg.ADUE requires menvcfg.ADUE"),
            ("choices", "Svadu", True, "Svadu: unsupported"),
            ("parameters", "xlen", 32, "xlen: unsupported"),
            ("parameters", "xlen", 64.0, "xlen: expected int"),
            ("parameters", "environment", "guest", "environment: unsupported"),
            ("parameters", "endian", "big", "endian: unsupported"),
            ("parameters", "h_adue", 0, "h_adue: expected bool"),
            ("choices", "Sv57", 1, "Sv57: expected bool"),
            ("choices", "Sv57", "true", "Sv57: expected bool"),
            ("parameters", "asidlen", 16, "unexpected asidlen"),
            ("choices", "Zkr", False, "unexpected Zkr"),
        ):
            with self.subTest(key=key, value=value):
                data = deepcopy(self.data)
                data[group][key] = value
                self.reject(reason, data)

    def test_consistent_downgrade(self):
        self.data["choices"]["Sv57"] = False
        del self.rows["RVA23S64.Sv57"]
        self.reject("Sv57: unsupported")

    def test_schema(self):
        for key, value, reason in (
            ("schema", "v2", "expected spinallean.profile.fixture.v1"),
            ("request", "RVA23S64", "expected .*p3-svade-v1"),
            ("requirements", [], "requirements: expected object"),
            ("receipts", {"test": "PROVED"}, "unexpected receipts"),
            ("status", "PROVED", "unexpected status"),
        ):
            with self.subTest(key=key):
                self.reject(reason, self.data | {key: value})
        for group in ("choices", "parameters"):
            data = deepcopy(self.data)
            data[group].popitem()
            self.reject(f"{group}: missing", data)
        self.rows[SVADE]["status"] = "PROVED"
        self.reject("unexpected status")
        self.rows["RVA23S64.Svadu"] = {"support": "f01"}
        self.reject("unexpected RVA23S64.Svadu")

    def test_duplicate_json_keys(self):
        for key in ("request", "xlen", "Sv48", SVADE, "leaf"):
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "duplicate JSON key " + key):
                field = json.dumps(key) + ":"
                check(TEXT.replace(field, field + "null, " + field, 1))

    def test_cli_faults(self):
        for fault, reason in (("delete", "requirements: missing RVA23S64.Svade"),
                              ("promote", "RVA23S64.Svade/leaf: TEST with status PROVED "
                                          "cannot close this obligation")):
            with self.subTest(fault=fault):
                data = deepcopy(self.data)
                if fault == "delete":
                    del data["requirements"][SVADE]
                else:
                    data["requirements"][SVADE]["leaf"] = "test"
                result = subprocess.run(
                    [sys.executable, "-B", "-m", "SpinalLean.profiles.rva23.check.closure", "-"],
                    text=True, input=json.dumps(data), capture_output=True,
                )
                self.assertEqual(result.returncode, 1)
                self.assertEqual(result.stdout, "")
                self.assertEqual(result.stderr.strip(), "rejected: " + reason)

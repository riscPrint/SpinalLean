"""Examples and faults for the RV64I inventory. Run with unittest discovery."""
from itertools import combinations
from pathlib import Path
import shutil
import tempfile
import unittest

import check


class Inventory(unittest.TestCase):
    def setUp(self):
        self.folder = Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.restore()

    def restore(self):
        for filename in check.SNAPSHOT:
            shutil.copyfile(check.HERE / filename, self.folder / filename)

    def change(self, filename, old, new):
        path = self.folder / filename
        text = path.read_text(encoding="utf-8")
        self.assertIn(old, text)
        path.write_text(text.replace(old, new), encoding="utf-8")

    def test_inventory(self):
        self.assertEqual(check.check(self.folder),
                         "P4 inventory only: 52 primary patterns, 2 subcases, 30 rules, all open")

    def test_patterns(self):
        rows = check.table(self.folder / "instructions.tsv",
                           "id family parent mask match line status", check.FAMILIES)

        def matches(word):
            return {key.removeprefix("RV64I.v1.") for key, row in rows.items()
                    if word & int(row["mask"], 16) == int(row["match"], 16)}

        # Two patterns overlap exactly when their common fixed bits agree.
        overlaps = set()
        for a, b in combinations(rows.values(), 2):
            fixed = int(a["mask"], 16) & int(b["mask"], 16)
            if not (int(a["match"], 16) ^ int(b["match"], 16)) & fixed:
                overlaps.add(frozenset((a["id"], b["id"])))
        self.assertEqual(overlaps, {
            frozenset(("RV64I.v1.FENCE", "RV64I.v1." + subcase))
            for subcase in ("FENCE.TSO", "PAUSE")
        })
        self.assertEqual(matches(0x8330808f), {"FENCE"})  # pattern only
        for rs2 in range(2, 6):
            self.assertEqual(matches((rs2 << 20) | 0x33), {"ADD"})
        self.assertEqual(matches(0x00000013), {"ADDI"})
        self.assertEqual(matches(0x8330000f), {"FENCE", "FENCE.TSO"})
        self.assertEqual(matches(0x0100000f), {"FENCE", "PAUSE"})
        self.assertEqual(matches(0x1330808f), {"FENCE"})  # reserved fm and nonzero rs1, rd
        for op, name in [(0x1013, "SLLI"), (0x5013, "SRLI"), (0x40005013, "SRAI")]:
            for amount in range(64):
                word = op | (amount << 20)
                self.assertEqual(matches(word), {name})
                self.assertEqual(matches(word | 8), {name + "W"} if amount < 32 else set())
        # No hit alone says nothing about the cause or outcome.
        for word in (0, 0x12340000, 0xffffffff, 0x100f, 0x1073, 0x02000033):
            self.assertEqual(matches(word), set())

    def test_all_reserved_trap(self):
        for choice in ("unspecified", "normal-fence"):
            self.change("rules.tsv", f"\t{choice}\t", "\tmandatory-trap\t")
        with self.assertRaisesRegex(ValueError, "reserved.*expected policy=.*got mandatory-trap"):
            check.check(self.folder)

    def test_specific_reserved_rules(self):
        for key, policy in [("reserved", "unspecified"), ("reserved-word-shift", "unspecified"),
                            ("reserved-fence", "normal-fence"), ("illegal", "illegal-instruction")]:
            with self.subTest(key=key):
                self.restore()
                line = next(line for line in (self.folder / "rules.tsv").read_text().splitlines()
                            if line.startswith("RV64I.v1." + key + "\t"))
                self.change("rules.tsv", line, line.replace(policy, "mandatory-trap"))
                with self.assertRaisesRegex(ValueError, f"{key}: expected policy={policy}"):
                    check.check(self.folder)

    def test_omissions(self):
        for filename in ("instructions.tsv", "rules.tsv"):
            path = self.folder / filename
            original = path.read_text(encoding="utf-8")
            for line in original.splitlines()[1:]:
                with self.subTest(key=line.split("\t")[0]):
                    path.write_text(original.replace(line + "\n", ""), encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, "missing IDs"):
                        check.check(self.folder)
            path.write_text(original, encoding="utf-8")

    def test_reject_changes(self):
        for file, old, new, reason in [
            ("instructions.tsv", "open", "PROVED", "expected open"),
            ("rules.tsv", "open", "passed", "expected open"),
            ("rules.tsv", "option\tseparate", "option\trequired", "expected policy=separate"),
            ("rules.tsv", "environment\teei", "environment\tfixed", "expected policy=eei"),
            ("instructions.tsv", "v1.ADD\t", "v1.MUL\t", "unexpected ID"),
            ("instructions.tsv", "v1.ADD\t", "v1.ADDI\t", "duplicate"),
            ("instructions.tsv", "v1.ADD\t", "v2.ADD\t", "unexpected ID"),
            ("instructions.tsv", "ordering\tRV64I.v1.FENCE", "ordering\t-", "expected parent"),
            ("instructions.tsv", "fc00707f", "fe00707f", "changed P4 snapshot"),
            ("instructions.tsv", "status", "status\tevidence", "unexpected columns"),
            ("rules.tsv", "no required outcome", "a mandatory trap", "changed P4 snapshot"),
            ("sources.sha256", "intro.adoc", "other.adoc", "changed P4 snapshot"),
        ]:
            with self.subTest(change=new):
                self.restore()
                self.change(file, old, new)
                with self.assertRaisesRegex(ValueError, reason):
                    check.check(self.folder)


if __name__ == "__main__":
    unittest.main()

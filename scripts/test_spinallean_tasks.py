import itertools
import tempfile
import unittest
from pathlib import Path

import spinallean_tasks as plan


def row(key="A", needs="-", area="x/"):
    return f"| {key} | {needs} | {area} | spec | expected | defect |"


def tasks(*lines):
    return plan.graph(plan.read_rows("\n".join(lines)))


class Contracts(unittest.TestCase):
    def test_invalid_graphs(self):
        for lines in ([], [row(), row()], [row("A", "B")], [row("A", "B"), row("B", "A")],
                      [row().replace("defect", "")], [row().replace("spec", "unknown")]):
            with self.subTest(lines=lines), self.assertRaises(ValueError):
                tasks(*lines)

    def test_indented_rows(self):
        group = tasks("  " + row(), "  " + row("B", "A"))
        self.assertEqual(group["B"].needs, ["A"])

    def test_invalid_areas(self):
        for area in ("../x", "core/../lib", "/tmp", "@typo/x", "x//y"):
            with self.subTest(area=area), self.assertRaises(ValueError):
                tasks(row(area=area))

    def test_disjoint_batch(self):
        group = tasks(row(), row("B", area="x/foo"), row("C", area="xx/bar"))
        self.assertEqual([t.id for t in plan.batch(group.values())], ["A", "C"])
        actual, _, _ = plan.load()
        for a, b in itertools.combinations(plan.batch(actual.values()), 2):
            self.assertFalse(plan.overlap(a, b))

    def test_shared_prerequisites(self):
        group, _, _ = plan.load()

        def upstream(key):
            found = set()
            todo = list(group[key].needs)
            while todo:
                parent = todo.pop()
                if parent not in found:
                    found.add(parent)
                    todo.extend(group[parent].needs)
            return found

        for key, required in {
            "K3": {"K2", "QA3", "N2"},
            "RV3": {"V0", "P5b", "P5c", "V3a", "V4a", "N6"},
            "V6": {"V5d", "V5e", "API1", "RV3"},
            "A4": {"MEM6a", "MEM6b", "MEM6c", "QA2", "X1a"},
        }.items():
            self.assertLessEqual(required, upstream(key), key)
        for task in group.values():
            if plan.SRC + "Support.scala" in task.write:
                self.assertIn("QA1", upstream(task.id))
                self.assertIn("SpinalLean/backend/inventory.tsv", task.write)
                self.assertIn(plan.TEST + "ConstructSpec.scala", task.write)

    def test_s1b_needs_the_s1f_module_it_imports(self):
        # S1b's rtl.py imports faults.py from the S1f area and uses its pins, pairs and table.
        group, _, _ = plan.load()
        source = (plan.ROOT / "SpinalLean/integration/sub-v2/rtl/rtl.py").read_text()
        self.assertIn('HERE.parent / "faults"', source)
        self.assertIn("import faults", source)
        self.assertIn("SpinalLean/integration/sub-v2/faults/", group["S1f"].write)
        self.assertIn("S1f", group["S1b"].needs)

    def test_relocated_compiler_ownership(self):
        group, _, _ = plan.load()
        core = "core/src/main/scala/spinal/core/internals/lean/"
        tests = "SpinalLean/backend/src/test/scala/spinallean/"
        legacy = "SpinalLean/backend/src/main/scala/spinallean/"
        self.assertIn(core + "EnumEncoding.scala", group["E1"].write)
        self.assertIn(core + "LeanModel.scala", group["E1"].write)
        self.assertIn(tests + "E1Spec.scala", group["E1"].write)
        self.assertIn(core + "Translator.scala", group["E2"].write)
        self.assertIn(core + "Support.scala", group["E2"].write)
        self.assertIn(tests + "ConstructSpec.scala", group["E2"].write)
        self.assertIn(tests + "Coverage.scala", group["E2"].write)
        self.assertTrue(plan.overlap(group["N4c"], group["E1"]))
        self.assertTrue(plan.overlap(group["N5"], group["E2"]))
        stale = legacy + "Translator.scala"
        self.assertEqual(plan.outside(group["E2"], [stale]), [stale])
        self.assertTrue((plan.ROOT / core / "Translator.scala").is_file())
        self.assertFalse((plan.ROOT / stale).exists(), "second editable translator in the facade")

    def test_scope_uses_exact_files_and_subtrees(self):
        task = tasks(row(area="@Translator rvfi/example/"))["A"]
        allowed = [plan.SRC + "Translator.scala", "SpinalLean/rvfi/example/test.py"]
        extra = [plan.SRC + "Translator.scala.bak", "SpinalLean/rvfi/example2/test.py"]
        self.assertEqual(plan.outside(task, allowed + extra), sorted(extra))

    def test_inventory_requires_a_unique_entry_and_owner(self):
        header = "kind\tclass\tgate\tdisposition\ttask"
        entry = "E\tspinal.core.Example\tother\tgap\tA"
        for data in ([entry, entry], [entry[:-1] + "B"], [entry.replace("other", "listed")]):
            with self.assertRaises(ValueError):
                plan.inventory([header, *data], tasks(row()))

    def test_review_requires_file_identity_and_dependencies(self):
        group = tasks(row(), row("B", "A"))
        review = dict(reviewer="second", commit="a" * 40)
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp).resolve()
            with self.assertRaises(ValueError):
                plan.validate_done({"A": review}, group, root)
            for key in group:
                path = root / f"SpinalLean/plan/results/{key}/review.md"
                path.parent.mkdir(parents=True)
                path.write_text("fixture")
            for data in ({"B": review}, {"A": {}}, {"C": review}):
                with self.assertRaises(ValueError):
                    plan.validate_done(data, group, root)
            plan.validate_done(dict.fromkeys(group, review), group, root)


if __name__ == "__main__":
    unittest.main()

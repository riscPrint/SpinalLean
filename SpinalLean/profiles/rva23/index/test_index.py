"""Exercise the command on disposable copies of the three data files."""
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

HERE = Path(__file__).resolve().parent


class Inventory(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.directory = Path(scratch.name)
        for name in ("index.tsv", "dependencies.tsv", "sources.sha256"):
            shutil.copyfile(HERE / name, self.directory / name)

    def run_check(self, code, message):
        result = subprocess.run(
            [sys.executable, "-B", str(HERE / "check.py"), str(self.directory)],
            capture_output=True, text=True, check=False,
        )
        self.assertEqual(result.returncode, code, result.stderr)
        self.assertEqual(result.stderr.strip() if code else result.stdout.strip(), message)

    def change(self, key, field=None, value=None, filename="index.tsv"):
        path = self.directory / filename
        rows = [line.split("\t") for line in path.read_text().splitlines()]
        row, = [row for row in rows if row[0] == key]
        if field:
            row[rows[0].index(field)] = value
        else:
            rows.remove(row)
        path.write_text("".join("\t".join(row) + "\n" for row in rows))

    def test_inventory(self):
        self.run_check(0, "P1 inventory only: 106 entries, 53 dependency notes, all open")

    def test_missing_mandatory_group(self):
        self.change("RVA23S64.Sha")
        self.run_check(1, "rejected: missing IDs: RVA23S64.Sha")

    def test_inherited_pass(self):
        self.change("RVA23U64.M", "status", "PASS from RV64G")
        self.run_check(1, "rejected: RVA23U64.M: expected open, got PASS from RV64G")

    def test_substitute_inheritance(self):
        self.change("RVA23S64.unprivileged", "includes", "RV64G")
        self.run_check(1, "rejected: RVA23S64.unprivileged: expected includes=RVA23U64.mandatory, got RV64G")

    def test_missing_inherited_extension(self):
        self.change("RVA23U64.V")
        self.run_check(1, "rejected: missing IDs: RVA23U64.V")

    def test_missing_empty_class(self):
        self.change("RVA23S64.development")
        self.run_check(1, "rejected: missing IDs: RVA23S64.development")

    def test_promote_option(self):
        self.change("RVA23S64.Svadu", "level", "mandatory")
        self.run_check(1, "rejected: RVA23S64.Svadu: expected level=optional, got mandatory")

    def test_wrong_privilege(self):
        self.change("RVA23S64.Shvstvala", "privilege", "U")
        self.run_check(1, "rejected: RVA23S64.Shvstvala: expected privilege=VS, got U")

    def test_missing_dependency(self):
        self.change("Sv57", filename="dependencies.tsv")
        self.run_check(1, "rejected: dependencies.tsv: changed P1 snapshot")

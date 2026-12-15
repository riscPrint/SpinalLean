"""Tests of the toolchain check with small stand-in archives. They need zstd and no network.

The stand-in `lean` reports the correct version and commit in every case. Only the archive decides.
"""

import hashlib
import os
import platform
import shutil
import subprocess
import tarfile
import tempfile
import unittest
from pathlib import Path

COMPAT = Path(__file__).resolve().parent.parent
RISCV = COMPAT.parent / "riscv"
PLATFORM = {("Darwin", "arm64"): "darwin_aarch64", ("Linux", "x86_64"): "linux",
            ("Linux", "aarch64"): "linux_aarch64"}[platform.system(), platform.machine()]
BASE, TARGET = "4.29.0", "4.36.0"


class Install(unittest.TestCase):
    def setUp(self):
        self.tmp = Path(tempfile.mkdtemp(prefix="spinallean-install-")).resolve()
        self.addCleanup(shutil.rmtree, self.tmp)
        self.riscv, self.compat = self.tmp / "riscv", self.tmp / "compat"
        shutil.copytree(RISCV / "scripts", self.riscv / "scripts")
        shutil.copytree(COMPAT, self.compat, ignore=shutil.ignore_patterns(".build", "tests", "__pycache__"))
        self.build = self.riscv / ".build"
        self.build.mkdir()
        self.base_sha, self.target_sha = self.archive(BASE), self.archive(TARGET)
        (self.riscv / "pins.env").write_text(f"LEAN_VERSION={BASE}\nLEAN_SHA256_{PLATFORM}={self.base_sha}\n")
        pins = (self.compat / "pins.env").read_text().splitlines()
        (self.compat / "pins.env").write_text("\n".join(
            f"TARGET_SHA256_{PLATFORM}={self.target_sha}" if p.startswith(f"TARGET_SHA256_{PLATFORM}=") else p
            for p in pins) + "\n")

    def archive(self, version):
        name = f"lean-{version}-{PLATFORM}"
        top = self.tmp / name
        (top / "bin").mkdir(parents=True)
        (top / "lib" / "lean").mkdir(parents=True)
        (top / "bin" / "lean").write_text(f"#!/bin/sh\necho 'Lean (version {version}, commit 611c117bfaf7b7ae)'\n")
        (top / "bin" / "lean").chmod(0o755)
        (top / "lib" / "lean" / "Init.olean").write_bytes(b"kernel data")
        (top / "lib" / "libleanshared.so").symlink_to("lean/Init.olean")
        with tarfile.open(self.tmp / "a.tar", "w") as tar:
            tar.add(top, name)
        target = self.build / f"{name}.tar.zst"
        subprocess.run(["zstd", "-q", "--rm", self.tmp / "a.tar", "-o", target], check=True)
        shutil.rmtree(top)
        return hashlib.sha256(target.read_bytes()).hexdigest()

    def install(self, version=BASE, *tree):
        args = [] if version == BASE and not tree else [version, self.base_sha if version == BASE else self.target_sha, *tree]
        return subprocess.run(["bash", self.riscv / "scripts" / "install-lean.sh", *args], capture_output=True, text=True)

    def tree(self, version):
        return self.build / f"lean-{version}-{PLATFORM}"

    def refuse(self, result, reason):
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn(reason, result.stderr)

    def test_fresh_and_cached_install(self):
        for version in (BASE, TARGET):
            for _ in range(2):
                result = self.install(version)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertIn("equals the pinned archive, 3 files", result.stdout)

    def test_cached_tree_is_compared_on_every_run(self):
        changes = {
            "changed: bin/lean": lambda t: (t / "bin/lean").write_text((t / "bin/lean").read_text() + "# other\n"),
            "changed: lib/lean/Init.olean": lambda t: (t / "lib/lean/Init.olean").write_bytes(b"Kernel data"),
            "missing: lib/lean/Init.olean": lambda t: (t / "lib/lean/Init.olean").unlink(),
            "extra: lib/lean/Extra.olean": lambda t: (t / "lib/lean/Extra.olean").write_bytes(b""),
            "changed: lib/libleanshared.so": lambda t: ((t / "lib/libleanshared.so").unlink(),
                                                        (t / "lib/libleanshared.so").symlink_to("/tmp/other")),
        }
        for version in (BASE, TARGET):
            for reason, change in changes.items():
                with self.subTest(version=version, reason=reason):
                    shutil.rmtree(self.tree(version), ignore_errors=True)
                    self.assertEqual(self.install(version).returncode, 0)
                    change(self.tree(version))
                    self.refuse(self.install(version), reason)

    def test_stand_in_binary_without_an_install(self):
        """The old script accepted each tree that had an executable bin/lean."""
        for version in (BASE, TARGET):
            (self.tree(version) / "bin").mkdir(parents=True)
            lean = self.tree(version) / "bin" / "lean"
            lean.write_text(f"#!/bin/sh\necho 'Lean (version {version}, commit 611c117bfaf7b7ae)'\n")
            lean.chmod(0o755)
            self.refuse(self.install(version), "missing: lib/lean/Init.olean")

    def test_archive_digest(self):
        for version in (BASE, TARGET):
            path = self.build / f"lean-{version}-{PLATFORM}.tar.zst"
            path.write_bytes(path.read_bytes() + b"\0")
            self.refuse(self.install(version), "Checksum mismatch")
            self.assertFalse(self.tree(version).exists())

    def test_named_tree_is_checked_and_not_changed(self):
        self.assertEqual(self.install(TARGET).returncode, 0)
        other = self.tmp / "elan"
        self.tree(TARGET).rename(other)
        self.assertEqual(self.install(TARGET, other).returncode, 0)
        (other / "lib/lean/Init.olean").write_bytes(b"other")
        self.refuse(self.install(TARGET, other), "changed: lib/lean/Init.olean")
        self.assertEqual((other / "lib/lean/Init.olean").read_bytes(), b"other")
        self.refuse(self.install(TARGET, self.tmp / "absent"), "is not a directory")
        self.assertFalse((self.tmp / "absent").exists())

    def test_run_stops_before_it_uses_a_bad_toolchain(self):
        for version, variable in ((BASE, "LEAN_BASE"), (TARGET, "LEAN_TARGET")):
            for named in (False, True):
                with self.subTest(version=version, named=named):
                    for v in (BASE, TARGET):
                        shutil.rmtree(self.tree(v), ignore_errors=True)
                        self.assertEqual(self.install(v).returncode, 0)
                    env = dict(os.environ)
                    bad = self.tree(version)
                    if named:
                        bad = self.tmp / f"named-{version}"
                        shutil.copytree(self.tree(version), bad, symlinks=True)
                        env[variable] = str(bad)
                    ran = self.tmp / "ran"
                    (bad / "bin" / "lean").write_text(f"#!/bin/sh\ntouch '{ran}'\necho 'Lean (version {version}, "
                                                      "commit 611c117bfaf7b7ae1cfcf246ce6fba31e8f509e9)'\n")
                    result = subprocess.run(["bash", self.compat / "run.sh"], capture_output=True, text=True, env=env)
                    self.refuse(result, "changed: bin/lean")
                    self.assertFalse(ran.exists())
                    self.assertFalse((self.compat / ".build").exists())


if __name__ == "__main__":
    unittest.main()

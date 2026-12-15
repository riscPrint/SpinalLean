"""Check that an installed Lean tree holds exactly the files of the pinned release archive.

Usage: verify_lean.py <archive.tar.zst> <sha256> <installed tree>
The archive digest is the only trusted input. The tree can be a cache or an elan toolchain. It is only read.
"""
import hashlib
import os
import posixpath
import shutil
import subprocess
import sys
import tarfile


def fail(message):
    sys.exit(f"Lean toolchain check failed: {message}")


def digest(stream):
    h = hashlib.sha256()
    while block := stream.read(1 << 20):
        h.update(block)
    return h.hexdigest()


def archive_entries(stream):
    """Map each path below the top directory to its digest and executable bit, or to its link target."""
    entries = {}
    zstd = shutil.which("zstd") or fail("zstd is not on the path")
    with subprocess.Popen([zstd, "-dc"], stdin=stream, stdout=subprocess.PIPE) as process:
        with tarfile.open(fileobj=process.stdout, mode="r|") as tar:
            for member in tar:
                path = posixpath.normpath(member.name).partition("/")[2]
                if member.isdir():
                    continue
                if member.isfile():
                    entries[path] = (digest(tar.extractfile(member)), bool(member.mode & 0o100))
                elif member.issym():
                    entries[path] = ("link", member.linkname)
                elif member.islnk():
                    entries[path] = entries[posixpath.normpath(member.linkname).partition("/")[2]]
                else:
                    fail(f"the archive has an unexpected entry {member.name}")
        process.stdout.read()
    if process.returncode or "bin/lean" not in entries:
        fail("the archive cannot be read")
    return entries


def installed_entries(root):
    entries = {}
    for folder, folders, files in os.walk(root, onerror=lambda e: fail(e)):
        for name in files + folders:
            path = os.path.join(folder, name)
            key = os.path.relpath(path, root)
            if os.path.islink(path):
                entries[key] = ("link", os.readlink(path))
            elif os.path.isfile(path):
                with open(path, "rb") as f:
                    entries[key] = (digest(f), os.access(path, os.X_OK))
            elif not os.path.isdir(path):
                entries[key] = ("special file",)
    return entries


def main():
    archive, want, root = sys.argv[1:]
    if not os.path.isdir(root):
        fail(f"{root} is not a directory")
    with open(archive, "rb") as f:
        got = digest(f)
        if got != want:
            fail(f"checksum mismatch for {archive}: {got}, expected {want}")
        os.lseek(f.fileno(), 0, os.SEEK_SET)
        expected = archive_entries(f)
    actual = installed_entries(root)
    bad = [f"{'missing' if p not in actual else 'extra' if p not in expected else 'changed'}: {p}"
           for p in sorted(expected.keys() | actual.keys()) if expected.get(p) != actual.get(p)]
    if bad:
        fail("\n  ".join([f"{root} differs from the pinned archive in {len(bad)} files", *bad[:10]]))
    print(f"PASS {root} equals the pinned archive, {len(expected)} files")


if __name__ == "__main__":
    main()

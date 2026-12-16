"""Optional audit of a local copy of the upstream release and source files."""
import argparse
import hashlib
from pathlib import Path
import re

from check import HERE, check, table


def verify(folder):
    print(check(HERE))
    hashes = (HERE / "sources.sha256").read_text().splitlines()
    for entry in hashes:
        digest, name = entry.split()
        if hashlib.sha256((folder / name).read_bytes()).hexdigest() != digest:
            raise ValueError(f"source hash mismatch: {name}")

    # Only the profile body contains the lists. Exclude the glossary.
    source = (folder / "rva23-profile.adoc").read_text(encoding="utf-8").splitlines()
    entries = list(table(HERE / "index.tsv", "id parent privilege level section lines includes status rule"))
    names = []
    for number, line in enumerate(source[:400], 1):
        match = re.match(r"^(?:-|\*\*) \*(\w+)\*", line)
        if match:
            name = match[1]
            hits = [row for row in entries if row["id"].endswith("." + name)
                    and row["lines"].split("-")[0] == str(number)]
            if len(hits) != 1:
                raise ValueError(f"expected one entry for {name} at line {number}")
            names.append(name)
    if len(names) != 81:
        raise ValueError("unexpected extension list")
    print(f"{len(hashes)} source hashes match, {len(names)} named bullets located")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    try:
        verify(parser.parse_args().folder)
    except (OSError, ValueError) as error:
        raise SystemExit(str(error))

"""Offline regression check for the P1 inventory. No configuration or proof input."""
import argparse
import hashlib
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
U = "RVA23U64."
S = "RVA23S64."

SNAPSHOT = {
    "index.tsv": "0f9ce2618065c79fa5f3a1264e44fb1e535855b643ae23c3da52d082b6eb7bdf",
    "dependencies.tsv": "cd741deac6662d17124e3b693009b3e3c10cfdf92ead53eb509b4c29af204dee",
    "sources.sha256": "e8f0f53a9da4906f8a270d435892b33031f349ccbde01e28b7e5dbf9d613c488",
}

# Separate checklist in ratified section order. A blank list is intentional.
BASE = "RV64I endian"
GROUPS = {
    U + "base": BASE + " ECALL",
    U + "mandatory": (
        "M A F D C B Zicsr Zicntr Zihpm Ziccif Ziccrse Ziccamoa Zicclsm Za64rs "
        "Zihintpause Zic64b Zicbom Zicbop Zicboz Zfhmin Zkt V Zvfhmin Zvbb Zvkt "
        "Zihintntl Zicond Zimop Zcmop Zcb Zfa Zawrs Supm"
    ),
    U + "localized": "Zvkng Zvksg",
    U + "development": "Zabha Zacas Ziccamoc Zvbc Zama16b",
    U + "expansion": "Zfh Zbc Zicfilp Zicfiss Zvfh Zfbfmin Zvfbfmin Zvfbfwma",
    U + "transitory": "",
    S + "base": BASE + " ECALL-U ECALL-S",
    S + "mandatory": "unprivileged privileged",
    S + "unprivileged": "Zifencei",
    S + "privileged": (
        "Ss1p13 Svbare Sv39 Svade Ssccptr Sstvecd Sstvala Sscounterenw Svpbmt "
        "Svinval Svnapot Sstc Sscofpmf Ssnpm Ssu64xl Sha"
    ),
    S + "Sha": "H Ssstateen Shcounterenw Shvstvala Shtvala Shvstvecd Shvsatpa Shgatpa",
    S + "localized": "",
    S + "development": "",
    S + "expansion": "Sv48 Sv57 Zkr Svadu Sdtrig Ssstrict Svvptc Sspm",
    S + "transitory": "",
}
SECTIONS = {
    "base": "1", "mandatory": "2", "optional": "3", "localized": "3.1",
    "development": "3.2", "expansion": "3.3", "transitory": "3.4", "recommendations": "4",
}
PRIVILEGES = {
    "ECALL-U": "U", "Ssnpm": "S/HS", "Sha": "HS", "H": "HS", "Ssstateen": "S/HS",
    "Shcounterenw": "HS", "Shvstvala": "VS", "Shtvala": "HS", "Shvstvecd": "VS",
    "Shvsatpa": "VS", "Shgatpa": "HS",
}


def table(path, header):
    fields = header.split()
    first, *rows = path.read_text(encoding="utf-8").splitlines()
    if first.split("\t") != fields:
        raise ValueError(f"{path.name}: unexpected columns")
    for number, line in enumerate(rows, 2):
        row = dict(zip(fields, line.split("\t"), strict=True))
        if not all(value.strip() for value in row.values()):
            raise ValueError(f"{path.name}:{number}: empty field")
        if row["status"] != "open":
            raise ValueError(f"{row[fields[0]]}: expected open, got {row['status']}")
        if not re.fullmatch(r"[1-9]\d*(-[1-9]\d*)?", row["lines"]):
            raise ValueError(f"{path.name}:{number}: invalid citation")
        yield row


def check(directory):
    parents = {}
    for prefix in (U, S):
        for group, section in SECTIONS.items():
            parents[prefix + group] = prefix + "optional" if section.startswith("3.") else "-"
    for group, names in GROUPS.items():
        for name in names.split():
            parents[group.split(".")[0] + "." + name] = group

    seen = set()
    for row in table(directory / "index.tsv", "id parent privilege level section lines includes status rule"):
        key = row["id"]
        if key in seen or key not in parents:
            raise ValueError(f"duplicate or unexpected ID: {key}")
        seen.add(key)
        profile, name = key.split(".")
        parent = parents[key]
        group = name if name in SECTIONS else parent.split(".")[1]
        section = SECTIONS.get(group, "2")  # nested mandatory groups, including Sha
        expected = {
            "parent": parent,
            "section": ("3.1.1." if profile == "RVA23U64" else "3.1.2.") + section,
            "privilege": PRIVILEGES.get(name, "U" if profile == "RVA23U64" else "S"),
            "level": {"3": "optional", "4": "advisory"}.get(section[0], "mandatory"),
            "includes": U + "mandatory" if key == S + "unprivileged" else "-",
        }
        for field, value in expected.items():
            if row[field] != value:
                raise ValueError(f"{key}: expected {field}={value}, got {row[field]}")
    missing = sorted(parents.keys() - seen)
    if missing:
        raise ValueError("missing IDs: " + ", ".join(missing))

    deps = list(table(directory / "dependencies.tsv", "subject relation targets chapter lines status"))
    for row in deps:
        if row["relation"] not in {"requires", "implies", "comprises", "adds", "uses"}:
            raise ValueError(f"unknown relation for {row['subject']}")
    # Detect changes to citations, free text and supporting tables after the
    # specific structural diagnostics. These are local regression checks only.
    for filename, digest in SNAPSHOT.items():
        content = (directory / filename).read_text(encoding="utf-8")
        if hashlib.sha256(content.encode()).hexdigest() != digest:
            raise ValueError(f"{filename}: changed P1 snapshot")
    return f"P1 inventory only: {len(seen)} entries, {len(deps)} dependency notes, all open"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, nargs="?", default=HERE)
    try:
        print(check(parser.parse_args().directory))
    except (OSError, ValueError) as error:
        raise SystemExit(f"rejected: {error}")

"""Offline P4 inventory check. The optional source audit reads a local directory."""
import argparse
import hashlib
from pathlib import Path
import re

HERE = Path(__file__).resolve().parent
PREFIX = "RV64I.v1."
SNAPSHOT = {
    "instructions.tsv": "6db1546f0f4417537df4c58ca9f0f05735932c53d0dff3e93ce83fa9642a8920",
    "rules.tsv": "98dedfaaffb695899405cc2416899622829ceb76888c462fe419610ea21951f9",
    "sources.sha256": "9696903caab63559f37236f71f52f4e148fe5862eeee6b7c0a992ce90a7d65af",
}
FAMILIES = {
    "upper": "LUI AUIPC",
    "jump": "JAL JALR",
    "branch": "BEQ BNE BLT BGE BLTU BGEU",
    "load": "LB LBU LH LHU LW LWU LD",
    "store": "SB SH SW SD",
    "immediate": "ADDI SLTI SLTIU ANDI ORI XORI",
    "shift-immediate": "SLLI SRLI SRAI",
    "register": "ADD SUB SLT SLTU AND OR XOR SLL SRL SRA",
    "word-immediate": "ADDIW SLLIW SRLIW SRAIW",
    "word-register": "ADDW SUBW SLLW SRLW SRAW",
    "ordering": "FENCE FENCE.TSO PAUSE",
    "system": "ECALL EBREAK",
}
RULES = {
    "base": "state length arithmetic nop hints fence-tso reserved-fence",
    "encoding": "reserved reserved-word-shift custom",
    "exception": ("illegal target-alignment fetch-access load-access store-access "
                  "load-alignment store-alignment ecall ebreak page-faults"),
    "environment": "start memory misalignment order delivery progress",
    "option": "extensions Ztso Zihintpause Zihintntl",
}


def table(path, header, groups):
    expected = {PREFIX + name: group for group, names in groups.items() for name in names.split()}
    fields = header.split()
    first, *lines = path.read_text(encoding="utf-8").splitlines()
    if first.split("\t") != fields:
        raise ValueError(f"{path.name}: unexpected columns")
    rows = {}
    for line in lines:
        row = dict(zip(fields, line.split("\t"), strict=True))
        key = row["id"]
        if key in rows or key not in expected:
            raise ValueError(f"duplicate or unexpected ID: {key}")
        if row[fields[1]] != expected[key]:
            raise ValueError(f"{key}: expected {expected[key]}")
        if row["status"] != "open":
            raise ValueError(f"{key}: expected open, got {row['status']}")
        rows[key] = row
    missing = expected.keys() - rows.keys()
    if missing:
        raise ValueError("missing IDs: " + ", ".join(sorted(missing)))
    return rows


def audit(directory, sources, instructions, rules):
    chapters = {}
    for line in (directory / "sources.sha256").read_text(encoding="utf-8").splitlines():
        digest, name = line.split()
        data = (sources / name).read_bytes()
        if hashlib.sha256(data).hexdigest() != digest:
            raise ValueError(f"source hash mismatch: {name}")
        chapters[Path(name).stem] = data.decode().splitlines()
    for row in rules.values():
        for ref in row["source"].split(","):
            chapter, span = ref.split(":")
            start, stop = map(int, span.split("-"))
            if not 1 <= start <= stop <= len(chapters[chapter]):
                raise ValueError(f"invalid citation: {ref}")

    # RV64 rows replace the three RV32 immediate shifts. Check all fixed
    # binary fields in the pinned listing, including the two FENCE subcases.
    listing = chapters["rv-32-64g"]
    for number in [*range(64, 88), *range(91, 106), *range(122, 137)]:
        fields, mnemonic = listing[number - 1].split("<|")
        row = instructions[PREFIX + mnemonic]
        mask = value = 0
        for bits, shift in fixed_fields(fields):
            mask |= ((1 << len(bits)) - 1) << shift
            value |= int(bits, 2) << shift
        if (row["line"], row["mask"], row["match"]) != (str(number), f"{mask:08x}", f"{value:08x}"):
            raise ValueError(f"listing mismatch at line {number}: {mnemonic}")
    print(f"{len(chapters)} source hashes, rule ranges and {len(instructions)} listing rows checked")


def fixed_fields(fields):
    # Read the opcode, funct3, and upper fixed fields at their architectural
    # offsets. In system and named FENCE rows every field is fixed.
    parts = [part.strip() for part in re.split(r"\s*\d+\+\^\|", fields)[1:]]
    if all(re.fullmatch("[01]+", part) for part in parts):
        yield "".join(parts), 0
        return
    yield parts[-1], 0
    if len(parts) > 3:
        yield parts[-3], 12
    if re.fullmatch("[01]+", parts[0]):
        yield parts[0], 32 - len(parts[0])


def check(directory=HERE, sources=None):
    instructions = table(directory / "instructions.tsv", "id family parent mask match line status", FAMILIES)
    rules = table(directory / "rules.tsv", "id kind policy source status rule", RULES)
    for key, row in instructions.items():
        parent = PREFIX + "FENCE" if key in (PREFIX + "FENCE.TSO", PREFIX + "PAUSE") else "-"
        if row["parent"] != parent:
            raise ValueError(f"{key}: expected parent={parent}")
    policies = {
        "reserved": "unspecified",
        "reserved-word-shift": "unspecified",
        "reserved-fence": "normal-fence",
        "illegal": "illegal-instruction",
        "custom": "separate",
    }
    for name, row in rules.items():
        default = {"option": "separate", "environment": "eei"}.get(row["kind"])
        policy = policies.get(name.removeprefix(PREFIX), default)
        if policy and row["policy"] != policy:
            raise ValueError(f"{name}: expected policy={policy}, got {row['policy']}")
    for filename, digest in SNAPSHOT.items():
        content = (directory / filename).read_text(encoding="utf-8")
        if hashlib.sha256(content.encode()).hexdigest() != digest:
            raise ValueError(f"{filename}: changed P4 snapshot")
    if sources is not None:
        audit(directory, sources, instructions, rules)
    children = sum(row["parent"] != "-" for row in instructions.values())
    return (f"P4 inventory only: {len(instructions) - children} primary patterns, "
            f"{children} subcases, {len(rules)} rules, all open")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, nargs="?", default=HERE)
    parser.add_argument("--sources", type=Path)
    args = parser.parse_args()
    try:
        print(check(args.directory, args.sources))
    except (OSError, ValueError) as error:
        raise SystemExit(f"rejected: {error}")

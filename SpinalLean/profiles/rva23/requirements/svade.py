"""P2 v1. Review an open Svade inventory and illustrate one leaf check offline."""
import argparse
from pathlib import Path

HERE = Path(__file__).resolve().parent
ID = "RVA23S64.Svade"
# (page fault, guest-page fault, checks D). Only accesses reaching this check.
ACCESS = {
    "fetch": (12, 20, False),
    "load": (13, 21, False),
    "store": (15, 23, True),
    "amo": (15, 23, True),
    "manage": (15, 23, False),
    "zero": (15, 23, True),
}


def leaf(stage, mode, access, *, svadu, m_adue, h_adue, a, d, implicit_read=False):
    """Use effective CSR readbacks. For a VS PTE read, access names the original request."""
    if stage not in ("S", "VS", "G") or access not in (*ACCESS, "prefetch"):
        raise ValueError("unknown stage or access")
    if any(type(bit) is not bool for bit in (svadu, m_adue, h_adue, a, d, implicit_read)):
        raise ValueError("expected explicit Boolean inputs")
    if (m_adue and not svadu) or (h_adue and not m_adue):
        raise ValueError("inconsistent effective ADUE")
    if implicit_read and (stage != "G" or access == "prefetch"):
        raise ValueError("expected G translation of a VS PTE read for a demand access")
    if mode == "Bare":
        return "bypass"
    suffix = "x4" if stage == "G" else ""
    if mode not in ("Sv39" + suffix, "Sv48" + suffix, "Sv57" + suffix):
        raise ValueError("unsupported translation mode")
    if access == "prefetch":
        return "bypass"
    page, guest, checks_d = ACCESS[access]
    if a and (d or not checks_d or implicit_read):
        return "continue"
    hardware_update = h_adue if stage == "VS" else m_adue
    if hardware_update:
        return "update required"
    return f"fault {guest if stage == 'G' else page}"


def check(path):
    """Reject any promotion. A link identifies review material only."""
    lines = path.read_text(encoding="utf-8").splitlines()
    if not lines or lines[0] != "requirement\tobligation\tevidence\tlink\tstatus":
        raise ValueError("unexpected P2 columns")
    remaining = {
        "event": "../../../rvfi/example.json",
        "controls": "README.md#configuration",
        "leaf": "README.md#leaf-decision",
        "trap": "README.md#observations",
        "effects": "README.md#observations",
        "platform": "README.md#platform-obligations",
        "reference": "README.md#sail-reference",
        "progress": "../../../contracts/processor.md",
    }
    for line in lines[1:]:
        key, part, evidence, link, status = line.split("\t")
        if key != ID or part not in remaining:
            raise ValueError(f"unexpected or duplicate obligation: {key}/{part}")
        expected = "STRUCTURE_ONLY" if part == "event" else "unobserved"
        if evidence != expected:
            raise ValueError(f"{part}: expected {expected}")
        if status != "open":
            raise ValueError(f"{part}: {evidence} cannot establish {status}, expected open")
        if link != remaining.pop(part) or not (HERE / link.split("#")[0]).is_file():
            raise ValueError(f"{part}: wrong or missing review link")
    if remaining:
        raise ValueError("missing obligations: " + ", ".join(sorted(remaining)))
    return f"{ID}: inventory only, all open"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inventory", type=Path, nargs="?", default=HERE / "svade.tsv")
    try:
        print(check(parser.parse_args().inventory))
    except (OSError, ValueError) as error:
        raise SystemExit(f"rejected: {error}")

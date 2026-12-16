"""Synthetic recipient results for one fixed request. No real proofs."""
from typing import NamedTuple

REQUEST = "p3-svade-v1"


class Receipt(NamedTuple):
    requirement: str
    obligation: str
    kind: str
    status: str


# Independent of the submitted manifest and the required set. Each key is
# local to REQUEST. Even a positive label must pass the kind check.
RECEIPTS = {
    "f01": Receipt("RVA23S64.Svbare", "support", "fixture-proof", "PROVED"),
    "f02": Receipt("RVA23S64.Sv39", "support", "fixture-proof", "PROVED"),
    "f03": Receipt("RVA23S64.Sv48", "support", "fixture-proof", "PROVED"),
    "f04": Receipt("RVA23S64.Sv57", "support", "fixture-proof", "PROVED"),
    "f05": Receipt("RVA23S64.Sha", "support", "fixture-proof", "PROVED"),
    "f06": Receipt("RVA23S64.H", "support", "fixture-proof", "PROVED"),
    "f07": Receipt("RVA23S64.Ssstateen", "support", "fixture-proof", "PROVED"),
    "f08": Receipt("RVA23S64.Shcounterenw", "support", "fixture-proof", "PROVED"),
    "f09": Receipt("RVA23S64.Shvstvala", "support", "fixture-proof", "PROVED"),
    "f10": Receipt("RVA23S64.Shtvala", "support", "fixture-proof", "PROVED"),
    "f11": Receipt("RVA23S64.Shvstvecd", "support", "fixture-proof", "PROVED"),
    "f12": Receipt("RVA23S64.Shvsatpa", "support", "fixture-proof", "PROVED"),
    "f13": Receipt("RVA23S64.Shgatpa", "support", "fixture-proof", "PROVED"),
    "f14": Receipt("RVA23S64.Svade", "event", "fixture-proof", "PROVED"),
    "f15": Receipt("RVA23S64.Svade", "controls", "fixture-proof", "PROVED"),
    "f16": Receipt("RVA23S64.Svade", "leaf", "fixture-proof", "PROVED"),
    "f17": Receipt("RVA23S64.Svade", "trap", "fixture-proof", "PROVED"),
    "f18": Receipt("RVA23S64.Svade", "effects", "fixture-proof", "PROVED"),
    "f19": Receipt("RVA23S64.Svade", "platform", "fixture-proof", "PROVED"),
    "f20": Receipt("RVA23S64.Svade", "reference", "fixture-proof", "PROVED"),
    "f21": Receipt("RVA23S64.Svade", "progress", "fixture-proof", "PROVED"),
    "test": Receipt("RVA23S64.Svade", "leaf", "TEST", "PROVED"),
    "structure": Receipt("RVA23S64.Svade", "event", "STRUCTURE_ONLY", "PROVED"),
    "claim": Receipt("RVA23S64.Svade", "leaf", "producer-claim", "PROVED"),
    "open": Receipt("RVA23S64.Sv39", "support", "fixture-proof", "UNKNOWN"),
}

"""Check completeness of the P3 miniature fixture offline. No proof replay."""
import argparse
import json
from pathlib import Path
import sys

from SpinalLean.rvfi.check import unique
from .receipts import RECEIPTS, REQUEST

EXAMPLE = Path(__file__).with_name("example.json")
SCHEMA = "spinallean.profile.fixture.v1"
PARAMETERS = {"xlen": 64, "endian": "little", "environment": "host",
              "m_adue": False, "h_adue": False}
CHOICES = {"Sv48": True, "Sv57": True, "Svadu": False}

# P1 subset, including the entire Sha bundle, and the eight P2 obligations.
MANDATORY = {"Svbare", "Sv39", "Sha", "Svade"}
SHA_MEMBERS = {"H", "Ssstateen", "Shcounterenw", "Shvstvala", "Shtvala",
               "Shvstvecd", "Shvsatpa", "Shgatpa"}
SVADE = ("event", "controls", "leaf", "trap", "effects", "platform", "reference", "progress")


def required():
    """Expand only recipient choices. No submitted ID can change this set."""
    selected = {name for name, enabled in CHOICES.items() if enabled}
    names = MANDATORY | SHA_MEMBERS | selected
    return {"RVA23S64." + name: SVADE if name == "Svade" else ("support",)
            for name in sorted(names)}


def exact_keys(obj, expected, where):
    if not isinstance(obj, dict):
        raise ValueError(f"{where}: expected object")
    for key in expected:
        if key not in obj:
            raise ValueError(f"{where}: missing {key}")
    for key in obj:
        if key not in expected:
            raise ValueError(f"{where}: unexpected {key}")


def configuration(parameters, choices):
    exact_keys(parameters, PARAMETERS, "parameters")
    exact_keys(choices, CHOICES, "choices")
    for supplied, fixed in ((parameters, PARAMETERS), (choices, CHOICES)):
        for key, value in fixed.items():
            if type(supplied[key]) is not type(value):
                raise ValueError(f"{key}: expected {type(value).__name__}")
    if choices["Sv57"] and not choices["Sv48"]:
        raise ValueError("Sv57 requires Sv48")
    if parameters["m_adue"] and not choices["Svadu"]:
        raise ValueError("menvcfg.ADUE requires Svadu")
    if parameters["h_adue"] and not parameters["m_adue"]:
        raise ValueError("henvcfg.ADUE requires menvcfg.ADUE")
    for supplied, fixed in ((parameters, PARAMETERS), (choices, CHOICES)):
        for key, value in fixed.items():
            if supplied[key] != value:
                raise ValueError(f"{key}: unsupported value for {REQUEST}")


def check(text):
    """Validate raw JSON so duplicate keys cannot disappear before checking."""
    manifest = json.loads(text, object_pairs_hook=unique)
    exact_keys(manifest, ("schema", "request", "parameters", "choices", "requirements"), "manifest")
    if manifest["schema"] != SCHEMA or manifest["request"] != REQUEST:
        raise ValueError(f"expected {SCHEMA} for {REQUEST}")
    configuration(manifest["parameters"], manifest["choices"])
    rows = manifest["requirements"]
    expected = required()
    exact_keys(rows, expected, "requirements")
    count = 0
    for name, parts in expected.items():
        exact_keys(rows[name], parts, name)
        for part in parts:
            key = rows[name][part]
            where = f"{name}/{part}"
            if not isinstance(key, str) or key not in RECEIPTS:
                raise ValueError(f"{where}: expected a known fixture receipt ID")
            receipt = RECEIPTS[key]
            if (receipt.requirement, receipt.obligation) != (name, part):
                raise ValueError(f"{where}: receipt belongs to another obligation")
            if receipt.kind != "fixture-proof" or receipt.status != "PROVED":
                raise ValueError(f"{where}: {receipt.kind} with status {receipt.status} "
                                 "cannot close this obligation")
            count += 1
    return f"P3 fixture only: {len(expected)} requirements, {count} receipts. No proof replayed."


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", nargs="?", default=str(EXAMPLE), help="JSON file or - for stdin")
    path = parser.parse_args().manifest
    try:
        raw = sys.stdin.buffer.read() if path == "-" else Path(path).read_bytes()
        print(check(raw.decode("utf-8")))
    except (OSError, ValueError, RecursionError) as error:
        raise SystemExit(f"rejected: {error}")

"""Check a supplied RV64 RVFI port map. This command cannot issue a proof."""
import argparse
import hashlib
import json
from pathlib import Path

WIDTHS = {
    "valid": 1, "order": 64, "insn": 32, "trap": 1, "halt": 1, "intr": 1,
    "mode": 2, "ixl": 2, "rs1_addr": 5, "rs2_addr": 5, "rd_addr": 5,
    "rs1_rdata": 64, "rs2_rdata": 64, "rd_wdata": 64,
    "pc_rdata": 64, "pc_wdata": 64, "mem_addr": 64,
    "mem_rmask": 8, "mem_wmask": 8, "mem_rdata": 64, "mem_wdata": 64,
}


def unique(pairs):
    obj = {}
    for k, v in pairs:
        if k in obj:
            raise ValueError(f"duplicate JSON key {k}")
        obj[k] = v
    return obj


def check(binding, manifest, top, lanes):
    if not isinstance(top, str) or not top or type(lanes) is not int or lanes < 1:
        raise ValueError("supply the reviewed top and positive retirement width")
    if (manifest.get("schema") != "spinallean.generated.sequential.v1"
            or manifest.get("status") != "GENERATED" or manifest.get("top") != top):
        raise ValueError("expected a generated sequential manifest for this top")
    if (set(binding) != {"schema", "top", "channels"} or binding["top"] != top
            or binding["schema"] != "spinallean.rvfi.rv64.v1"):
        raise ValueError("unexpected binding schema, keys or top")
    channels = binding["channels"]
    if not isinstance(channels, list) or len(channels) != lanes:
        raise ValueError("channel count differs from reviewed retirement width")
    ports = unique((p["rtl"], p) for p in manifest["ports"])
    seen = set()
    for i, channel in enumerate(channels):
        if not isinstance(channel, dict) or channel.keys() != WIDTHS.keys():
            raise ValueError(f"channel {i} must bind exactly the RV64 fields")
        for field, width in WIDTHS.items():
            name = channel[field]
            if not isinstance(name, str) or not name or name in seen or name not in ports:
                raise ValueError(f"channel {i} {field}: missing or reused port")
            port = ports[name]
            if (port["direction"] != "out" or type(port["width"]) is not int
                    or port["width"] != width):
                raise ValueError(f"channel {i} {field}: expected {width}-bit output")
            seen.add(name)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--top", required=True)
    parser.add_argument("--lanes", type=int, required=True)
    parser.add_argument("--binding", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    try:
        data = [p.read_bytes() for p in (args.binding, args.manifest)]
        check(*(json.loads(d, object_pairs_hook=unique) for d in data), args.top, args.lanes)
    except (AttributeError, KeyError, TypeError, ValueError, OSError) as exc:
        parser.error(str(exc))
    print(json.dumps({"status": "STRUCTURE_ONLY", "accepted": False,
                      "top": args.top, "lanes": args.lanes,
                      "bindingSha256": hashlib.sha256(data[0]).hexdigest(),
                      "manifestSha256": hashlib.sha256(data[1]).hexdigest()}))


if __name__ == "__main__":
    main()

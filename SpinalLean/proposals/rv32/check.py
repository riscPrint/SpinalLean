"""Check an explicit RV32 v1 binding against a sequential v1 port list."""
import argparse
import hashlib
import json
from pathlib import Path

from SpinalLean.rvfi.check import unique

SCHEMA = "spinallean.rvfi.rv32.v1"
WIDTHS = {
    "valid": 1, "order": 64, "insn": 32, "trap": 1, "halt": 1, "intr": 1,
    "mode": 2, "ixl": 2, "rs1_addr": 5, "rs2_addr": 5, "rd_addr": 5,
    "rs1_rdata": 32, "rs2_rdata": 32, "rd_wdata": 32,
    "pc_rdata": 32, "pc_wdata": 32, "mem_addr": 32,
    "mem_rmask": 4, "mem_wmask": 4, "mem_rdata": 32, "mem_wdata": 32,
}


def check(binding_bytes, manifest_bytes, *, top, lanes, xlen, binding_sha256):
    if not isinstance(top, str) or not top.strip() or type(lanes) is not int or lanes < 1:
        raise ValueError("supply the reviewed top and positive retirement width")
    if type(xlen) is not int or xlen != 32:
        raise ValueError("select XLEN 32 explicitly")
    binding = json.loads(binding_bytes, object_pairs_hook=unique)
    manifest = json.loads(manifest_bytes, object_pairs_hook=unique)
    if (not isinstance(binding, dict) or binding.get("schema") != SCHEMA
            or binding.get("top") != top or set(binding) != {"schema", "top", "xlen", "channels"}):
        raise ValueError("unexpected RV32 binding schema, keys or top")
    if type(binding["xlen"]) is not int or binding["xlen"] != xlen:
        raise ValueError("binding xlen must be the integer 32")
    channels = binding["channels"]
    if not isinstance(channels, list) or len(channels) != lanes:
        raise ValueError("channel count differs from reviewed retirement width")
    if (not isinstance(manifest, dict) or manifest.get("schema") != "spinallean.generated.sequential.v1"
            or manifest.get("status") != "GENERATED" or manifest.get("top") != top
            or not isinstance(manifest.get("ports"), list)):
        raise ValueError("expected a generated sequential v1 manifest for this top")

    ports = {}
    for port in manifest["ports"]:
        if not isinstance(port, dict) or not isinstance(port.get("rtl"), str) or not port["rtl"].strip():
            raise ValueError("invalid manifest port name")
        if port["rtl"] in ports:
            raise ValueError(f"duplicate manifest port {port['rtl']}")
        ports[port["rtl"]] = port

    seen = set()
    for i, channel in enumerate(channels):
        if not isinstance(channel, dict) or channel.keys() != WIDTHS.keys():
            raise ValueError(f"channel {i} must bind exactly the RV32 fields")
        for field, width in WIDTHS.items():
            name = channel[field]
            if not isinstance(name, str) or name not in ports or name in seen:
                raise ValueError(f"channel {i} {field}: missing or reused port")
            port = ports[name]
            if (port.get("direction") != "out" or type(port.get("width")) is not int
                    or port["width"] != width):
                raise ValueError(f"channel {i} {field}: expected {width}-bit output")
            seen.add(name)

    # Widths alone cannot identify a reviewed lane or distinguish equal-width fields.
    digest = hashlib.sha256(binding_bytes).hexdigest()
    if digest != binding_sha256:
        raise ValueError("binding differs from reviewed SHA-256")
    return {"status": "STRUCTURE_ONLY", "accepted": False, "schema": SCHEMA,
            "top": top, "lanes": lanes, "xlen": xlen, "bindingSha256": digest,
            "manifestSha256": hashlib.sha256(manifest_bytes).hexdigest()}


def main():
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--top", required=True)
    parser.add_argument("--lanes", type=int, required=True)
    parser.add_argument("--xlen", type=int, required=True)
    parser.add_argument("--binding-sha256", required=True)
    parser.add_argument("--binding", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    args = parser.parse_args()
    try:
        report = check(args.binding.read_bytes(), args.manifest.read_bytes(),
                       top=args.top, lanes=args.lanes, xlen=args.xlen,
                       binding_sha256=args.binding_sha256)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))
    print(json.dumps(report))


if __name__ == "__main__":
    main()

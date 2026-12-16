"""Run the RVFI CLI on the exact UTF-8 binding from RV1Spec and two omissions."""
import hashlib
import json
from pathlib import Path
import subprocess
import sys
import tempfile

RVFI = Path(__file__).resolve().parents[3] / "rvfi"
TOP = "SyntheticPair"


def fixture():
    # Only the test fixture duplicates the checked-in synthetic Demo examples.
    # Lane B comes first. Its valid name exercises JSON escaping, not RTL syntax.
    example = json.loads((RVFI / "example.json").read_bytes())
    manifest = json.loads((RVFI / "example.manifest.json").read_bytes())

    def name(lane, port):
        if lane == "B" and port == "io_valid":
            return 'commit"B\\ok\n'
        return f"{lane}_{port}"

    channels = [{key: name(lane, port) for key, port in example["channels"][0].items()}
                for lane in ("B", "A")]
    ports = [dict(port, rtl=name(lane, port["rtl"]))
             for lane in ("B", "A") for port in manifest["ports"]]
    return dict(example, top=TOP, channels=channels), dict(manifest, top=TOP, ports=ports)


def main():
    data = sys.stdin.buffer.read()
    expected, manifest = fixture()
    with tempfile.TemporaryDirectory() as directory:
        binding_path = Path(directory) / "binding.json"
        manifest_path = Path(directory) / "manifest.json"
        manifest_path.write_bytes(json.dumps(manifest, sort_keys=True).encode())
        command = [sys.executable, "-B", str(RVFI / "check.py"), "--top", TOP, "--lanes", "2",
                   "--binding", str(binding_path), "--manifest", str(manifest_path)]
        binding_path.write_bytes(data)
        report = json.loads(subprocess.check_output(command))
        print(report, flush=True)
        if (report["status"] != "STRUCTURE_ONLY" or report["accepted"] is not False
                or report["top"] != TOP or report["lanes"] != 2
                or report["bindingSha256"] != hashlib.sha256(data).hexdigest()
                or report["manifestSha256"] != hashlib.sha256(manifest_path.read_bytes()).hexdigest()):
            raise AssertionError(report)
        if json.loads(data) != expected:
            raise AssertionError("Scala changed a field, port name or lane order")

        def reject(binding, reason):
            binding_path.write_bytes(json.dumps(binding).encode())
            result = subprocess.run(command, capture_output=True, text=True)
            if result.returncode != 2 or not result.stderr.rstrip().endswith("error: " + reason):
                raise AssertionError(result)
            print("Rejected:", reason)

        missing = json.loads(data)
        del missing["channels"][1]["order"]
        reject(missing, "channel 1 must bind exactly the RV64 fields")
        short = json.loads(data)
        short["channels"].pop()
        reject(short, "channel count differs from reviewed retirement width")


if __name__ == "__main__":
    main()

"""Explicit integration test. Supply the pinned BOOM fixture evidence via ROCKET_EVIDENCE."""

import hashlib
import json
import os
from pathlib import Path

import pytest
import support
from test_lowering import alu_vectors, compile_proofs

HASHES = {
    "correct": "3e7ebffd687e767a9dca5b6debe801ba7effb47c6d5c9b1ab5ed86c0c1f4819b",
    "mutant": "c904ca80c578e1f34d0bdf5dd94e652041d70bec99ed80cbdc4b943954f04f71",
}


@pytest.mark.parametrize("case", HASHES)
def test_rocket(tmp_path, lean, case):
    evidence = Path(os.environ["ROCKET_EVIDENCE"])
    contract = json.loads(support.CONTRACT.read_bytes())
    provenance = json.loads((evidence / "provenance.json").read_bytes())
    assert provenance["hardwareRevision"] == contract["source"]["revision"]
    assert provenance["requestId"] == contract["id"]
    src = evidence / case
    rtl = (src / "RocketALU.v").read_bytes()
    metadata = json.loads((src / "elaboration.json").read_bytes())
    assert hashlib.sha256(rtl).hexdigest() == metadata["rtl"]["sha256"] == HASHES[case]
    binding = json.loads((support.FIXTURES.parents[1] / "rocket-v1.binding.json").read_bytes())
    design = support.prove(support.lower(tmp_path, rtl.decode("ascii"), binding, support.CONTRACT), lean)
    assert design.manifest["artifacts"]["rtl"] == HASHES[case]
    assert design.manifest["lowering"] == {"status": "LOWERED", "kernelChecked": True, "audited": True}
    assert design.manifest["obligations"]["rtl-correspondence"] == "UNKNOWN"
    if case == "correct":
        compile_proofs(design, lean)
        for name in ("add", "addw"):
            lean.axioms(tmp_path, "FixtureProofs", f"DUT.{name}")
    else:
        witness = tmp_path / "Witness.lean"
        witness.write_text("""import DUT
set_option maxRecDepth 100000
theorem wrong : DUT.out 0#5 0#1 0x7fffffff#64 1#64 = 0x80000000#64 := by decide +kernel
theorem refuted : ¬ ∀ a b : BitVec 64, DUT.out 0#5 0#1 a b = ((a + b).setWidth 32).signExtend 64 :=
  fun h => absurd (h 0x7fffffff#64 1#64) (by decide +kernel)
""")
        lean.compile(witness)
        for name in ("wrong", "refuted"):
            lean.axioms(tmp_path, "Witness", name)
    vectors = alu_vectors()
    support.assert_same_as_verilator(design, lean, vectors)
    print(case, design.manifest["cells"]["total"], "cells,", len(vectors), "vectors")

"""SL-A7 contract regressions for equal-width RVFI binding permutations.

Run from the fork root with Python 3.11 or later:
    python3 -B -m unittest discover -s SpinalLean/plan/results/SL-A7 -v
    python3 -B SpinalLean/plan/results/SL-A7/test_contract.py --report

The tests use the unchanged structural checker and the P0 example relation.
They emit no fixture, run no hardware and issue no proof verdict.
"""
import hashlib
import json
import subprocess
import sys
import tempfile
import unittest
from dataclasses import replace
from itertools import combinations
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from SpinalLean.rvfi.check import WIDTHS, check, unique  # noqa: E402
from SpinalLean.profiles.add import examples as ex  # noqa: E402
from SpinalLean.profiles.add.slice import (  # noqa: E402
    MOD, PROFILE, Epoch, Mismatch, Sample, State, expected, fair_silent_tail, replay)

RVFI = ROOT / "SpinalLean" / "rvfi"
CHECK = RVFI / "check.py"
BINDING = RVFI / "example.json"
MANIFEST = RVFI / "example.manifest.json"
NAMED = (("pc_rdata", "pc_wdata"), ("rs1_rdata", "rs2_rdata"), ("valid", "trap"))
PAIRS = tuple(combinations(WIDTHS, 2))
SAME = tuple(p for p in PAIRS if WIDTHS[p[0]] == WIDTHS[p[1]])


def load(path):
    return json.loads(path.read_bytes(), object_pairs_hook=unique)


def swapped(binding, a, b):
    """Exchange the ports bound to two fields. Nothing else changes."""
    out = json.loads(json.dumps(binding))
    lane = out["channels"][0]
    lane[a], lane[b] = lane[b], lane[a]
    return out


def encode(binding):
    # Same bytes as the checked-in example for the unswapped binding.
    return (json.dumps(binding, indent=2) + "\n").encode()


def cli(data):
    with tempfile.TemporaryDirectory(prefix="sl-a7-") as tmp:
        path = Path(tmp) / "binding.json"
        path.write_bytes(data)
        done = subprocess.run(
            [sys.executable, "-B", str(CHECK), "--top", "Demo", "--lanes", "1",
             "--binding", str(path), "--manifest", str(MANIFEST)],
            capture_output=True, text=True)
    return done.returncode, done.stdout, done.stderr


def observe(sample, original, bound):
    """Read the lane through another binding. The hardware wires stay the same.

    Each port carries the value the original binding names for it. The other
    binding reads the same ports under other field names.
    """
    wires = {original[f]: v for f, v in sample.lane.items()}
    return replace(sample, lane={f: wires[bound[f]] for f in WIDTHS})


def through(samples, a, b, only=None):
    """Apply the swap of a and b to every sample, or to the listed indices only."""
    lane = load(BINDING)["channels"][0]
    other = swapped({"channels": [lane]}, a, b)["channels"][0]
    return tuple(observe(s, lane, other) if only is None or k in only else s
                 for k, s in enumerate(samples))


def one(pc, registers, word, grants=(True,)):
    """A one-request epoch at pc and the correct one-event observation."""
    boot = State(pc, (0,) + registers)
    post, lane = expected(boot, word, 0)
    lane = dict(lane, mem_addr=5, mem_rdata=6, mem_wdata=7)
    epoch = Epoch(pc, registers, ((pc, word.to_bytes(4, "little")),), 1, 1, grants)
    reset = Sample(True, dict(lane, order=77, trap=1), boot)
    return epoch, (reset, Sample(True, lane, post))


def word(d, i, j):
    return (j << 20) | (i << 15) | (d << 7) | 0x33


def trap_low(samples):
    """Hold the hardware trap wire low on every active edge. Reset lanes keep junk."""
    return tuple(s if k < 2 else replace(s, lane=dict(s.lane, trap=0))
                 for k, s in enumerate(samples))


class Structure(unittest.TestCase):
    """Equal-width permutations pass the structural check with a new digest."""

    def setUp(self):
        self.binding, self.manifest = load(BINDING), load(MANIFEST)

    def test_serializer_reproduces_example_bytes(self):
        self.assertEqual(encode(self.binding), BINDING.read_bytes())

    def test_named_swaps_are_structure_only_with_new_digest(self):
        code, out, err = cli(BINDING.read_bytes())
        self.assertEqual((code, err), (0, ""))
        base = json.loads(out)
        digests = {base["bindingSha256"]}
        for a, b in NAMED:
            data = encode(swapped(self.binding, a, b))
            code, out, err = cli(data)
            with self.subTest(swap=(a, b)):
                self.assertEqual((code, err), (0, ""))
                result = json.loads(out)
                self.assertEqual(result, dict(base, bindingSha256=hashlib.sha256(data).hexdigest()))
                self.assertEqual((result["status"], result["accepted"]), ("STRUCTURE_ONLY", False))
                self.assertNotIn(result["bindingSha256"], digests)
                digests.add(result["bindingSha256"])
        self.assertEqual(len(digests), 4)

    def test_every_transposition_by_width(self):
        # 47 equal-width transpositions pass. The other 163 fail on the first moved field.
        self.assertEqual((len(PAIRS), len(SAME)), (210, 47))
        for a, b in PAIRS:
            candidate = swapped(self.binding, a, b)
            with self.subTest(swap=(a, b)):
                if (a, b) in SAME:
                    check(candidate, self.manifest, "Demo", 1)
                else:
                    with self.assertRaisesRegex(ValueError, f"^channel 0 {a}: expected {WIDTHS[a]}-bit output$"):
                        check(candidate, self.manifest, "Demo", 1)

    def test_width_mismatch_cli_refusal(self):
        for a, b in [("valid", "order"), ("rs1_addr", "rs1_rdata"), ("insn", "pc_rdata")]:
            code, out, err = cli(encode(swapped(self.binding, a, b)))
            with self.subTest(swap=(a, b)):
                self.assertEqual((code, out), (2, ""))
                self.assertIn(f"channel 0 {a}: expected {WIDTHS[a]}-bit output", err)


class Semantics(unittest.TestCase):
    """The P0 relation catches some equal-width swaps on some observations only."""

    def test_original_binding_replays_examples(self):
        self.assertEqual(replay(PROFILE, (ex.PLAN,), ex.TRACE), ([(1, 0), (1, 1)], 0, 0))
        self.assertEqual(through(ex.TRACE, "valid", "valid"), ex.TRACE)

    def test_pc_swap_at_wrap(self):
        # The first event reads 2^64-4 and writes 0. A swap reports them reversed.
        self.assertEqual((ex.WRITE.lane["pc_rdata"], ex.WRITE.lane["pc_wdata"]), (MOD - 4, 0))
        with self.assertRaisesRegex(Mismatch, "^pc_rdata$"):
            replay(PROFILE, (ex.PLAN,), through(ex.TRACE, "pc_rdata", "pc_wdata"))
        # A prefix with no event cannot see the swap.
        prefix = replace(ex.PLAN, grants=ex.PLAN.grants[:2])
        self.assertEqual(replay(PROFILE, (prefix,), through(ex.TRACE[:4], "pc_rdata", "pc_wdata")),
                         ([], 1, 2))
        # Each event exposes it, because PC + 4 differs from PC modulo 2^64.
        for pc in (0, 4, MOD - 8, MOD - 4, 0x80000000):
            epoch, trace = one(pc, tuple(range(1, 32)), word(1, 1, 2))
            with self.subTest(pc=hex(pc)), self.assertRaisesRegex(Mismatch, "^pc_rdata$"):
                replay(PROFILE, (epoch,), through(trace, "pc_rdata", "pc_wdata"))

    def test_source_swap_with_x1_7_x2_9(self):
        self.assertEqual((ex.WRITE.lane["rs1_rdata"], ex.WRITE.lane["rs2_rdata"]), (7, 9))
        for a, b, reason in [("rs1_rdata", "rs2_rdata", "rs1_rdata"),
                             ("rs1_addr", "rs2_addr", "rs1_addr")]:
            with self.subTest(swap=(a, b)), self.assertRaisesRegex(Mismatch, f"^{reason}$"):
                replay(PROFILE, (ex.PLAN,), through(ex.TRACE, a, b))

    def test_equal_source_cases_are_blind(self):
        regs = tuple(range(1, 32))
        same = (5,) + (5,) + regs[2:]  # x1 = x2 = 5
        for name, registers, w, data_blind, addr_blind in [
            ("add x1,x1,x1", regs, word(1, 1, 1), True, True),
            ("add x3,x1,x2 with x1 = x2", same, word(3, 1, 2), True, False),
            ("add x5,x0,x0", regs, word(5, 0, 0), True, True),
            ("add x0,x0,x0", regs, word(0, 0, 0), True, True),
            ("add x3,x1,x2", regs, word(3, 1, 2), False, False),
        ]:
            epoch, trace = one(MOD - 4, registers, w)
            self.assertEqual(replay(PROFILE, (epoch,), trace), ([(1, 0)], 0, 0))
            for (a, b), blind in [(("rs1_rdata", "rs2_rdata"), data_blind),
                                  (("rs1_addr", "rs2_addr"), addr_blind)]:
                with self.subTest(case=name, swap=(a, b)):
                    if blind:
                        self.assertEqual(replay(PROFILE, (epoch,), through(trace, a, b)), ([(1, 0)], 0, 0))
                    else:
                        with self.assertRaisesRegex(Mismatch, f"^{a}$"):
                            replay(PROFILE, (epoch,), through(trace, a, b))

    def test_x0_destination(self):
        # The second P0 event, add x0,x1,x2, reports rd = x0 and zero write data.
        # The relation checks fields in WIDTHS order, so the earlier field fails.
        self.assertEqual((ex.DROP.lane["rd_addr"], ex.DROP.lane["rd_wdata"]), (0, 0))
        for a, b in [("rs1_addr", "rd_addr"), ("rs2_rdata", "rd_wdata")]:
            trace = through(ex.TRACE, a, b, only={5})
            with self.subTest(swap=(a, b)), self.assertRaisesRegex(Mismatch, f"^{a}$"):
                replay(PROFILE, (ex.PLAN,), trace)

    def test_four_ntl_words(self):
        # add x0,x0,xj for j = 2..5. The adapter reports the encoded reads.
        for j in range(2, 6):
            w = word(0, 0, j)
            for registers, data_blind in [(tuple(range(1, 32)), False), ((0,) * 31, True)]:
                epoch, trace = one(MOD - 4, registers, w)
                self.assertEqual(replay(PROFILE, (epoch,), trace), ([(1, 0)], 0, 0))
                with self.subTest(j=j, xj=registers[j - 1], swap="addr"), \
                        self.assertRaisesRegex(Mismatch, "^rs1_addr$"):
                    replay(PROFILE, (epoch,), through(trace, "rs1_addr", "rs2_addr"))
                with self.subTest(j=j, xj=registers[j - 1], swap="data"):
                    swapped_trace = through(trace, "rs1_rdata", "rs2_rdata")
                    if data_blind:
                        self.assertEqual(replay(PROFILE, (epoch,), swapped_trace), ([(1, 0)], 0, 0))
                    else:
                        with self.assertRaisesRegex(Mismatch, "^rs1_rdata$"):
                            replay(PROFILE, (epoch,), swapped_trace)

    def test_reset_ignores_every_equal_width_swap(self):
        for a, b in SAME:
            with self.subTest(swap=(a, b)):
                trace = through(ex.TRACE, a, b, only={0, 1})
                self.assertEqual(replay(PROFILE, (ex.PLAN,), trace), ([(1, 0), (1, 1)], 0, 0))

    def test_stutter_depends_on_the_junk_moved_into_valid(self):
        # Edges 2 and 3 have valid low and junk trap high. halt and intr are low.
        self.assertEqual({ex.ACCEPT.lane["trap"], ex.WAIT.lane["trap"]}, {1})
        for a, b in SAME:
            trace = through(ex.TRACE, a, b, only={2, 3})
            with self.subTest(swap=(a, b)):
                if "valid" in (a, b) and "trap" in (a, b):
                    with self.assertRaisesRegex(Mismatch, "^order$"):
                        replay(PROFILE, (ex.PLAN,), trace)
                else:
                    self.assertEqual(replay(PROFILE, (ex.PLAN,), trace), ([(1, 0), (1, 1)], 0, 0))


class ValidTrap(unittest.TestCase):
    """The valid and trap swap on a trap-low observation stream."""

    def test_junk_trap_becomes_an_event(self):
        # The unchanged P0 trace drives junk trap high on stutters.
        with self.assertRaisesRegex(Mismatch, "^order$"):
            replay(PROFILE, (ex.PLAN,), through(ex.TRACE, "valid", "trap"))

    def test_trap_low_prefix_passes_and_tail_fails(self):
        low = through(trap_low(ex.TRACE), "valid", "trap")
        self.assertTrue(all(s.lane["valid"] == 0 for s in low[2:]))
        prefix = replace(ex.PLAN, grants=ex.PLAN.grants[:2])
        result = replay(PROFILE, (prefix,), low[:4])
        self.assertEqual(result, replay(PROFILE, (prefix,), ex.TRACE[:4]))
        self.assertEqual(result, ([], 1, 2))
        with self.assertRaisesRegex(Mismatch, "^lost pending request$"):
            fair_silent_tail(result)

    def test_independent_projection_fails_at_the_real_retirement(self):
        # The projection is fixed before search. It shows x1 = 16 after edge 4.
        low = through(trap_low(ex.TRACE), "valid", "trap")
        with self.assertRaisesRegex(Mismatch, "^architectural state$"):
            replay(PROFILE, (ex.PLAN,), low)

    def test_held_projection_without_handshake_passes_every_checked_prefix(self):
        # The post-state never moves. This equals a lost request or a projection
        # read from reported events. Only the fair infinite tail refutes it.
        low = through(trap_low(ex.TRACE), "valid", "trap")
        held = replace(low[3], ready=False, post=ex.BOOT)
        for extra in (0, 1, 10, 100):
            plan = replace(ex.PLAN, grants=(False, True) + (True,) * extra)
            result = replay(PROFILE, (plan,), low[:4] + (held,) * extra)
            with self.subTest(extra=extra):
                self.assertEqual(result, ([], 1, 2))
                with self.assertRaisesRegex(Mismatch, "^lost pending request$"):
                    fair_silent_tail(result)

    def test_held_projection_with_another_handshake_fails(self):
        low = through(trap_low(ex.TRACE), "valid", "trap")
        again = replace(low[3], ready=True, post=ex.BOOT)
        with self.assertRaisesRegex(Mismatch, "^second acceptance$"):
            replay(PROFILE, (ex.PLAN,), low[:4] + (again,) * 2)


class Timing(unittest.TestCase):
    """Permitted delay passes. Duplicate, dropped and unserviced reports fail."""

    def test_permitted_delay(self):
        wait = replace(ex.WAIT, post=ex.BOOT)
        plan = replace(ex.PLAN, grants=(False, True, False, False, False, True))
        trace = ex.TRACE[:4] + (wait, wait) + ex.TRACE[4:]
        self.assertEqual(replay(PROFILE, (plan,), trace), ([(1, 0), (1, 1)], 0, 0))

    def test_duplicate_report(self):
        dup = replace(ex.WRITE, post=ex.FIRST)
        with self.assertRaisesRegex(Mismatch, "^order$"):
            replay(PROFILE, (ex.PLAN,), ex.TRACE[:5] + (dup,))

    def test_dropped_report(self):
        silent = replace(ex.WRITE, lane=dict(ex.ADD, valid=0))
        with self.assertRaisesRegex(Mismatch, "^architectural state$"):
            replay(PROFILE, (ex.PLAN,), ex.TRACE[:4] + (silent,) + ex.TRACE[5:])
        held = replace(silent, post=ex.BOOT)
        plan = replace(ex.PLAN, grants=ex.PLAN.grants[:3])
        result = replay(PROFILE, (plan,), ex.TRACE[:4] + (held,))
        self.assertEqual(result, ([], 1, 2))
        with self.assertRaisesRegex(Mismatch, "^lost pending request$"):
            fair_silent_tail(result)

    def test_unserviced_report(self):
        plan = replace(ex.PLAN, grants=(False,) * 4)
        with self.assertRaisesRegex(Mismatch, "^unserviced event$"):
            replay(PROFILE, (plan,), ex.TRACE)


def report():
    """Print the CLI result for the original and each named swap."""
    binding = load(BINDING)
    for label, data in [("original", BINDING.read_bytes())] + [
            ("/".join(p), encode(swapped(binding, *p))) for p in NAMED]:
        code, out, err = cli(data)
        print(label, code, out.strip() or err.strip().splitlines()[-1])
    for p in [("valid", "order")]:
        code, out, err = cli(encode(swapped(binding, *p)))
        print("/".join(p), code, err.strip().splitlines()[-1])


if __name__ == "__main__":
    if sys.argv[1:] == ["--report"]:
        report()
    else:
        unittest.main(verbosity=2)

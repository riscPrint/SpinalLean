"""Run from the fork root with python3 -B -m SpinalLean.profiles.add.examples."""
import unittest
from dataclasses import replace
from itertools import product

from .slice import (MOD, PROFILE, Epoch, IllegalInput, Mismatch, Sample, State,
                    expected, fair_silent_tail, legal, replay)

# add x1,x1,x2 at the last aligned address, then add x0,x1,x2 at zero.
BOOT = State(MOD - 4, (0, 7, 9) + (0,) * 28 + (MOD - 1,))
FIRST = State(0, (0, 16, 9) + (0,) * 28 + (MOD - 1,))
SECOND = State(4, FIRST.x)
PLAN = Epoch(BOOT.pc, BOOT.x[1:], ((BOOT.pc, bytes.fromhex("b3 80 20 00")),
                                   (0, bytes.fromhex("33 80 20 00"))),
             count=2, reset_edges=2, grants=(False, True, False, True))
ADD = dict(valid=1, order=0, insn=0x002080b3, trap=0, halt=0, intr=0, mode=3, ixl=2,
           rs1_addr=1, rs2_addr=2, rd_addr=1, rs1_rdata=7, rs2_rdata=9, rd_wdata=16,
           pc_rdata=MOD - 4, pc_wdata=0, mem_addr=123, mem_rmask=0, mem_wmask=0,
           mem_rdata=42, mem_wdata=101)
DISCARD = dict(ADD, order=1, insn=0x00208033, rd_addr=0, rs1_rdata=16,
               rd_wdata=0, pc_rdata=0, pc_wdata=4)
RESET = Sample(True, dict(ADD, order=77, trap=1), BOOT)
WAIT = Sample(False, dict(RESET.lane, valid=0), BOOT)
ACCEPT = replace(WAIT, ready=True)
WRITE = Sample(False, ADD, FIRST)
DROP = Sample(True, DISCARD, SECOND)
TRACE = (RESET, RESET, ACCEPT, WAIT, WRITE, DROP)


class Examples(unittest.TestCase):
    def test_held_reset_pending_service_dependency_and_pc_wrap(self):
        result = replay(PROFILE, (PLAN,), TRACE)
        self.assertEqual(result, ([(1, 0), (1, 1)], 0, 0))
        fair_silent_tail(result)

    def test_one_request_hint_and_suppressed_valid(self):
        # add x0,x0,x2 overlaps NTL.P1. The adapter still reports x2 = 9.
        e = replace(PLAN, image=((BOOT.pc, bytes.fromhex("33 00 20 00")),),
                    count=1, reset_edges=1, grants=(True,))
        lane = dict(ADD, insn=0x00200033, rs1_addr=0, rs1_rdata=0, rd_addr=0, rd_wdata=0)
        event = Sample(True, lane, State(0, BOOT.x))
        self.assertEqual(replay(PROFILE, (e,), (RESET, event)), ([(1, 0)], 0, 0))
        for key in ("rs1_rdata", "rd_wdata"):
            bad = replace(event, lane={**lane, key: 9})
            with self.subTest(key=key), self.assertRaisesRegex(Mismatch, key):
                replay(PROFILE, (e,), (RESET, bad))
        silent = Sample(True, dict(lane, valid=0), BOOT)
        prefix = replay(PROFILE, (e,), (RESET, silent))
        self.assertEqual(prefix, ([], 1, 1))
        with self.assertRaisesRegex(Mismatch, "lost pending request"):
            fair_silent_tail(prefix)

    def test_all_four_hint_reports(self):
        # The four hints leave the GPRs unchanged. The adapter reports the encoded reads.
        registers = tuple(range(32))
        boot = State(BOOT.pc, registers)
        reset = replace(RESET, post=boot)
        for j in range(2, 6):
            word = (j << 20) | 0x33
            epoch = Epoch(boot.pc, registers[1:], ((boot.pc, word.to_bytes(4, "little")),),
                          1, 1, (True,))
            lane = dict(ADD, insn=word, rs1_addr=0, rs2_addr=j, rs1_rdata=0,
                        rs2_rdata=j, rd_addr=0, rd_wdata=0)
            event = Sample(True, lane, State(0, registers))
            self.assertEqual(replay(PROFILE, (epoch,), (reset, event)), ([(1, 0)], 0, 0))
            for key in ("rs2_addr", "rs2_rdata", "rd_wdata"):
                bad = replace(event, lane={**lane, key: lane[key] ^ 1})
                with self.subTest(j=j, key=key), self.assertRaisesRegex(Mismatch, key):
                    replay(PROFILE, (epoch,), (reset, bad))
            wrong = State(0, (j,) + registers[1:])
            with self.subTest(j=j), self.assertRaisesRegex(Mismatch, "architectural state"):
                replay(PROFILE, (epoch,), (reset, replace(event, post=wrong)))

    def test_all_index_triples_including_aliases_and_hints(self):
        # Exercise every index choice with one fixed, distinct-value register file.
        old = State(64, tuple(range(32)))
        for d, i, j in product(range(32), repeat=3):
            word = (j << 20) | (i << 15) | (d << 7) | 0x33
            e = Epoch(64, old.x[1:], ((64, word.to_bytes(4, "little")),), 1, 1, (True,))
            legal(PROFILE, (e,))
            post, fields = expected(old, word, 0)
            self.assertEqual((fields["rs1_rdata"], fields["rs2_rdata"]), (i, j))
            self.assertEqual(fields["rd_wdata"], i + j if d else 0)
            self.assertEqual(post.x, tuple(i + j if k == d and d else k for k in range(32)))

    def test_zero_sources_high_register_and_overflow(self):
        # add x31,x31,x2 wraps to 8. add x31,x0,x0 clears it.
        e = replace(PLAN, image=((BOOT.pc, bytes.fromhex("b3 8f 2f 00")),
                                 (0, bytes.fromhex("b3 0f 00 00"))), grants=(True, True))
        a = dict(ADD, insn=0x002f8fb3, rs1_addr=31, rd_addr=31, rs1_rdata=MOD - 1, rd_wdata=8)
        b = dict(DISCARD, insn=0x00000fb3, rs1_addr=0, rs2_addr=0, rd_addr=31,
                 rs1_rdata=0, rs2_rdata=0)
        samples = (RESET, RESET, Sample(True, a, State(0, BOOT.x[:-1] + (8,))),
                   Sample(True, b, State(4, BOOT.x[:-1] + (0,))))
        self.assertEqual(replay(PROFILE, (e,), samples)[2], 0)

    def test_reset_cancels_pending_and_preserves_history(self):
        cut = replace(PLAN, grants=(True, False))
        prefix = (RESET, RESET, replace(WRITE, ready=True), replace(ACCEPT, post=FIRST))
        self.assertEqual(replay(PROFILE, (cut, PLAN), prefix + TRACE)[0],
                         [(1, 0), (2, 0), (2, 1)])
        stale = replace(DROP, lane=dict(DISCARD, order=0))
        with self.assertRaisesRegex(Mismatch, "unserviced event"):
            replay(PROFILE, (cut, PLAN), prefix + TRACE[:2] + (stale,) + TRACE[3:])

    def test_each_constrained_report_field(self):
        for key in sorted(ADD.keys() - {"valid", "mem_addr", "mem_rdata", "mem_wdata"}):
            with self.subTest(key=key), self.assertRaisesRegex(Mismatch, "^" + key + "$"):
                bad = replace(WRITE, lane={**ADD, key: ADD[key] ^ 1})
                replay(PROFILE, (PLAN,), TRACE[:4] + (bad, DROP))

    def test_no_self_oracle_or_missing_x0_check(self):
        for reason, bad in [
            ("rd_wdata", replace(WRITE, lane=dict(ADD, rd_wdata=15),
                                 post=State(0, (0, 15) + FIRST.x[2:]))),
            ("rs1_rdata", replace(WRITE, lane=dict(ADD, rs1_rdata=8, rd_wdata=17))),
            ("insn", replace(WRITE, lane=dict(ADD, insn=0x001100b3, rs1_addr=2,
                                              rs2_addr=1, rs1_rdata=9, rs2_rdata=7))),
            ("architectural state", replace(WRITE, post=State(0, FIRST.x[:-1] + (5,)))),
        ]:
            with self.subTest(reason=reason), self.assertRaisesRegex(Mismatch, reason):
                replay(PROFILE, (PLAN,), TRACE[:4] + (bad, DROP))
        with self.assertRaisesRegex(Mismatch, "rd_wdata"):
            replay(PROFILE, (PLAN,), TRACE[:-1] + (replace(DROP, lane=dict(DISCARD, rd_wdata=25)),))
        with self.assertRaisesRegex(Mismatch, "architectural state"):
            replay(PROFILE, (PLAN,), TRACE[:-1] + (replace(DROP, post=State(4, (25,) + FIRST.x[1:])),))

    def test_protocol_faults(self):
        for reason, index, sample in [
            ("unserviced event", 2, replace(WRITE, ready=True)),
            ("second acceptance", 3, ACCEPT),
            ("architectural state", 3, replace(WAIT, post=FIRST)),
            ("order", 5, replace(DROP, lane=dict(DISCARD, order=0))),
            ("sample shape", 4, replace(WRITE, lane={k: v for k, v in ADD.items() if k != "mem_addr"})),
        ]:
            with self.subTest(reason=reason), self.assertRaisesRegex(Mismatch, reason):
                replay(PROFILE, (PLAN,), TRACE[:index] + (sample,) + TRACE[index + 1:])
        with self.assertRaisesRegex(Mismatch, "unserviced event"):
            replay(PROFILE, (replace(PLAN, grants=PLAN.grants + (True,)),),
                   TRACE + (replace(DROP, lane=dict(DISCARD, order=2)),))

    def test_permanent_stall_before_and_after_first_retirement(self):
        # Only the explicit infinite suffix fails. All four finite prefixes are legal.
        for prefix in (TRACE[:2], TRACE[:5]):
            for ready, fault in [(False, "never ready"), (True, "lost pending request")]:
                e = replace(PLAN, grants=PLAN.grants[:len(prefix) - 2] + (True,))
                wait = replace(WAIT, ready=ready, post=prefix[-1].post)
                result = replay(PROFILE, (e,), prefix + (wait,))
                with self.subTest(edges=len(prefix), fault=fault), self.assertRaisesRegex(Mismatch, fault):
                    fair_silent_tail(result)

    def test_rejected_inputs(self):
        with self.assertRaisesRegex(IllegalInput, "profile"):
            legal("rv64g", (PLAN,))
        for reason, changes in [
            ("boot PC", dict(pc=2)),
            ("boot GPRs", dict(registers=BOOT.x)),
            ("boot GPRs", dict(registers=(MOD,) + BOOT.x[2:])),
            ("demand", dict(count=MOD + 1)),
            ("reset", dict(reset_edges=0)),
            ("active schedule", dict(grants=(2,))),
            ("image address", dict(image=PLAN.image * 2)),
            ("image bytes", dict(image=((0, b"\x33"),))),
            ("ADD encoding", dict(image=((0, bytes.fromhex("33 80 20 40")),))),  # SUB
            ("ADD encoding", dict(image=((0, bytes.fromhex("3b 80 20 00")),))),  # ADDW
        ]:
            with self.subTest(reason=reason), self.assertRaisesRegex(IllegalInput, reason):
                legal(PROFILE, (replace(PLAN, **changes),))


if __name__ == "__main__":
    unittest.main(verbosity=2)

"""Finite examples of spinallean.rv64.add.v1. No hardware or Sail proof."""
from dataclasses import dataclass

from SpinalLean.rvfi.check import WIDTHS

PROFILE = "spinallean.rv64.add.v1"
MOD = 1 << 64
DEFAULT = bytes.fromhex("33 00 00 00")


@dataclass(frozen=True)
class Epoch:
    pc: int
    registers: tuple[int, ...]  # x1 to x31
    image: tuple[tuple[int, bytes], ...]
    count: int
    reset_edges: int
    grants: tuple[bool, ...]  # one per active edge


@dataclass(frozen=True)
class State:
    pc: int
    x: tuple[int, ...]  # includes logical x0


@dataclass(frozen=True)
class Sample:
    ready: bool
    lane: dict[str, int]
    post: State  # mock architectural projection, separate from lane


class IllegalInput(ValueError):
    pass


class Mismatch(ValueError):
    pass


def uint(value, bits):
    return type(value) is int and 0 <= value < (1 << bits)


def legal(profile, schedule):
    """Check the complete driving plan without consulting any sample."""
    if profile != PROFILE or not schedule:
        raise IllegalInput("profile or empty schedule")
    for e in schedule:
        if not uint(e.pc, 64) or e.pc % 4:
            raise IllegalInput("boot PC")
        if len(e.registers) != 31 or not all(uint(x, 64) for x in e.registers):
            raise IllegalInput("boot GPRs")
        if type(e.count) is not int or not 1 <= e.count <= MOD:
            raise IllegalInput("demand")
        if type(e.reset_edges) is not int or e.reset_edges < 1:
            raise IllegalInput("reset")
        if not e.grants or not all(type(g) is bool for g in e.grants):
            raise IllegalInput("active schedule")
        seen = set()
        for addr, data in e.image:
            if not uint(addr, 64) or addr % 4 or addr in seen:
                raise IllegalInput("image address")
            seen.add(addr)
            if type(data) is not bytes or len(data) != 4:
                raise IllegalInput("image bytes")
            if int.from_bytes(data, "little") & 0xfe00707f != 0x33:
                raise IllegalInput("ADD encoding")


def fetch(image, pc):
    return int.from_bytes(image.get(pc, DEFAULT), "little")


def expected(state, word, order):
    """Compute from the old reference state only, including when rd aliases a source."""
    i, j, d = (word >> shift & 31 for shift in (15, 20, 7))
    u, v = state.x[i], state.x[j]
    x = list(state.x)
    if d:
        x[d] = (u + v) % MOD
    after = State((state.pc + 4) % MOD, tuple(x))
    return after, dict(valid=1, order=order, insn=word, trap=0, halt=0, intr=0,
                       mode=3, ixl=2, rs1_addr=i, rs2_addr=j, rd_addr=d,
                       rs1_rdata=u, rs2_rdata=v, rd_wdata=x[d],
                       pc_rdata=state.pc, pc_wdata=after.pc, mem_rmask=0, mem_wmask=0)


def replay(profile, schedule, samples):
    """Return the event indices and remaining work. A finite wait is inconclusive."""
    legal(profile, schedule)
    if len(samples) != sum(e.reset_edges + len(e.grants) for e in schedule):
        raise Mismatch("sample count")
    stream = iter(samples)
    events = []
    for epoch, e in enumerate(schedule, 1):
        image = dict(e.image)
        state = State(e.pc, (0,) + e.registers)
        accepted = retired = 0
        pending = None
        serviced = False
        for grant in (None,) * e.reset_edges + e.grants:
            sample = next(stream)
            lane = sample.lane
            if (type(sample.ready) is not bool or lane.keys() != WIDTHS.keys()
                    or any(not uint(lane[k], width) for k, width in WIDTHS.items())):
                raise Mismatch("sample shape")
            if grant is not None:
                if accepted < e.count and sample.ready:
                    if pending is not None:
                        raise Mismatch("second acceptance")
                    addr = (e.pc + 4 * accepted) % MOD
                    pending = (epoch, addr, fetch(image, addr))
                    accepted += 1
                if grant and pending is not None:
                    serviced = True
                if lane["valid"]:
                    if lane["order"] != retired:
                        raise Mismatch("order")
                    events.append((epoch, retired))
                    if not serviced:
                        raise Mismatch("unserviced event")
                    word = fetch(image, state.pc)
                    if pending != (epoch, state.pc, word):
                        raise Mismatch("pending fetch")
                    state, fields = expected(state, word, retired)
                    for key, value in fields.items():
                        if lane[key] != value:
                            raise Mismatch(key)
                    retired += 1
                    pending = None
                    serviced = False
            if sample.post != state:
                raise Mismatch("architectural state")
    return events, accepted - retired, e.count - retired


def fair_silent_tail(result):
    """Extend forever with no reset, grant high, ready and valid low, state held."""
    _, pending, remaining = result
    # No handshake or event is possible anywhere in this specific suffix.
    # The first grant services any pending request. Counts stay fixed.
    if pending:
        raise Mismatch("lost pending request")
    if remaining:
        raise Mismatch("never ready")

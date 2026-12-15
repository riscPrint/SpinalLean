package spinallean

import spinal.core._
import spinal.core.internals.RangedAssignmentFixed

/** Test designs with registers. Use them with a synchronous default reset. */
object SequentialDesigns {
  /** Counts from 0 to 9. `last` depends on the state and on an input of the same cycle. */
  class Counter extends Component {
    val up = in Bool()
    val count = out(Reg(UInt(4 bits)) init 0)
    val last = out Bool()
    last := up && count === limit
    when(up) { count := count + 1; when(count === limit) { count := 0 } }
    def limit: UInt = U(9, 4 bits)
  }

  /** Two registers that exchange values. One of them has no reset value. */
  class Exchange extends Component {
    val load = in Bool()
    val a = in Bits (5 bits)
    val x = out(Reg(Bits(5 bits)) init 3)
    val y = out(Reg(Bits(5 bits)))
    x := y; y := x
    when(load) { x := a }
  }

  /** No inputs except the clock, and no reset. The starting value stays visible forever. */
  class FreeRunning extends Component {
    val q = out UInt (3 bits)
    val r = Reg(UInt(3 bits))
    r := r + 1
    q := r
  }

  class RegisterShapes extends Component {
    val op = in Bits (2 bits)
    val a = in Bits (4 bits)
    val i = in UInt (2 bits)
    val q = out Bits (24 bits)
    val partialInit = Reg(Bits(4 bits)); partialInit := a ^ partialInit
    partialInit.initFrom(B(2, 2 bits), RangedAssignmentFixed(partialInit, 2, 1)) // a reset holds the other bits
    val partialWrite = Reg(Bits(4 bits)) init 5
    when(op(0)) { partialWrite(3 downto 2) := a(1 downto 0); partialWrite(0) := partialWrite(3) }
    val indexed = Reg(Bits(4 bits)) init 0; indexed(i) := a(0); when(op(1)) { indexed(i) := indexed(0) }
    val signed = Reg(SInt(4 bits)) init -3; signed := signed |>> 1; when(op === 1) { signed := a.asSInt }
    val held = Reg(UInt(3 bits)) init 1
    switch(op) { is(0) { held := a(2 downto 0).asUInt }; is(1) { held := held + 1 }; is(2) { held(0) := !held(0) } }
    val fromInput = Reg(Bool()) init a(3); fromInput := fromInput ^ op(1) // the reset loads a signal
    val scoped = Bool()
    scoped := False
    when(op(1)) { val inner = RegNext(a(0)); scoped := inner } // the register itself updates always
    val last = Reg(Bool()).allowOverride(); last := True; last := a(1) // the later assignment wins
    q := partialInit ## partialWrite ## indexed ## signed ## held ## fromInput ## scoped ## last ## B(0, 2 bits)
  }

  class WideState extends Component {
    val a = in Bits (33 bits)
    val shift = out(Reg(Bits(130 bits)) init (BigInt(1) << 129 | 5))
    val word = out(Reg(UInt(64 bits)))
    shift := shift(96 downto 0) ## a
    word := word + shift(127 downto 64).asUInt
  }

  /** Both controls of one domain, with either polarity, and a register that has no reset value. */
  class Controlled(reset: Polarity, enable: Polarity) extends Component {
    val clk, rst, en = in Bool()
    val a = in UInt (3 bits)
    val q, plain = out UInt (3 bits)
    val area = new ClockingArea(ClockDomain(clk, rst, clockEnable = en,
      config = ClockDomainConfig(resetKind = SYNC, resetActiveLevel = reset, clockEnableActiveLevel = enable))) {
      val r = Reg(UInt(3 bits)) init 5
      r := r + a
      val n = RegNext(a)
    }
    q := area.r; plain := area.n
  }

  /** Registers on one clock with different resets and enables. Other registers drive those controls. */
  class Domains extends Component {
    val go = in Bool()
    val a = in UInt (3 bits)
    val q = out UInt (9 bits)
    val phase = RegInit(False); phase := !phase
    val slow = new ClockEnableArea(phase) { val r = Reg(UInt(3 bits)) init 1; r := r + a }
    val local = new ResetArea(go && phase, cumulative = true) { val r = Reg(UInt(3 bits)) init 6; r := r - 1 }
    val only = new ResetArea(phase, cumulative = false) { val r = Reg(UInt(3 bits)) init 2; r := a }
    q := slow.r @@ local.r @@ only.r
  }

  class Delay(w: Int) extends Component {
    val io = new Bundle { val x = in Bits (w bits); val y, through = out Bits (w bits) }
    io.y := RegNext(io.x) init 1
    io.through := io.x ^ io.y
  }

  /** Holds no register itself. */
  class TwoDelays(w: Int) extends Component {
    val io = new Bundle { val x = in Bits (w bits); val y = out Bits (w bits) }
    val first, second = new Delay(w)
    first.io.x := io.x; second.io.x := first.io.through; io.y := second.io.y
  }

  class StatefulHierarchy extends Component {
    val io = new Bundle { val x = in UInt (3 bits); val y = out UInt (3 bits); val z = out Bool() }
    val pair = new TwoDelays(3)
    val plain = new Designs.Leaf(3, true)
    val count = Reg(UInt(3 bits)) init 0
    pair.io.x := (io.x ^ count).asBits
    plain.io.x := pair.io.y.asUInt
    count := plain.io.y
    io.y := count; io.z := plain.io.zero
  }

  /** Names that the sequential text defines itself. */
  class StateNames extends Component {
    val i = in Bits (2 bits)
    val q = out Bits (2 bits)
    val r1 = Reg(Bits(2 bits)).setName("State")
    val r2 = Reg(Bits(2 bits)).setName("step")
    val r3 = Reg(Bits(2 bits)).setName("s")
    val w = Bits(2 bits).setName("stateAt")
    r1 := i; r2 := r1; w := r2 ^ r3; r3 := w
    q := w
  }
}

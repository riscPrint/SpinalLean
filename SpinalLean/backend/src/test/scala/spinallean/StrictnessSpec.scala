package spinallean

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals._
import spinallean.SpinalLean._

class ExternalAdder extends BlackBox {
  val a = in UInt (4 bits)
  val q = out UInt (4 bits)
}

class TwoWires extends Component {
  val a, b = in Bool()
  val x, y = out Bool()
  x := !a; y := !b
}

object Colour extends SpinalEnum { val red, green, blue = newElement() }

/** Every construct without an exact meaning must stop generation and name its source line. */
class StrictnessSpec extends AnyFunSuite {
  private def line(implicit l: sourcecode.Line): Int = l.value

  private def refuses(name: String, construct: String, at: Int, config: SpinalConfig => SpinalConfig = identity)(gen: => Component): Unit =
    test(s"refuses $name") {
      val c = config(TestRun.config("refuse-" + name.replace(' ', '-')))
      var elaborations = 0
      val e = intercept[UnsupportedDesignException](c.generateLeanWithVerilog { elaborations += 1; gen })
      assert(elaborations == 1)
      val p = e.problems.find(_.construct == construct)
      assert(p.nonEmpty, e.getMessage)
      assert(p.get.source.exists(f => f.file == "StrictnessSpec.scala" && f.line == at), s"${p.get} is not at line $at")
      // Only the diagnostic file exists.
      val files = new java.io.File(c.targetDirectory).list().toSeq
      assert(files.size == 1 && files.head.endsWith(".spinallean.json"), files)
      val json = ujson.read(TestRun.text(new java.io.File(c.targetDirectory, files.head)))
      assert(json("status").str == "UNSUPPORTED" && json("unsupported").arr.nonEmpty)
    }

  /** One register `r` in the given clock configuration. */
  private def clocked(c: ClockDomainConfig): SpinalConfig => SpinalConfig = _.copy(defaultConfigForClockDomains = c)
  private val sync = clocked(ClockDomainConfig(resetKind = SYNC))

  refuses("asynchronous resets", "asynchronous reset", line + 1)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)
    val r = RegNext(a) init 0
    q := r })

  refuses("boot resets", "boot reset", line + 2, clocked(ClockDomainConfig(resetKind = BOOT)))(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val r = RegNext(a) init 0
    q := r })

  refuses("falling edges", "falling clock edge", line + 2, clocked(ClockDomainConfig(resetKind = SYNC, clockEdge = FALLING)))(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val r = RegNext(a) init 0
    q := r })

  refuses("soft resets", "soft reset", line + 3, sync)(new Component { val a = in UInt (4 bits); val clk, rst, soft = in Bool(); val q = out UInt (4 bits)

    val area = new ClockingArea(ClockDomain(clk, rst, softReset = soft)) {
      val r = RegNext(a) init 0 }
    q := area.r })

  refuses("a second clock", "second clock", line + 4, sync)(new Component { val a = in UInt (4 bits); val clkA, clkB = in Bool(); val p, q = out UInt (4 bits)

    val first = new ClockingArea(ClockDomain(clkA)) { val r = RegNext(a) }
    val second = new ClockingArea(ClockDomain(clkB)) {
      val r = RegNext(p).addTag(crossClockDomain) }
    p := first.r; q := second.r })

  refuses("gated clocks", "derived clock", line + 4, sync)(new Component { val a = in UInt (4 bits); val clk, en = in Bool(); val q = out UInt (4 bits)

    val gated = clk && en
    val area = new ClockingArea(ClockDomain(gated)) {
      val r = RegNext(a) }
    q := area.r })

  refuses("divided clocks", "derived clock", line + 4, sync)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val half = RegInit(False); half := !half
    val area = new ClockingArea(ClockDomain(half)) {
      val r = RegNext(a).addTag(crossClockDomain) }
    q := area.r })

  refuses("a clock that logic reads", "clock used as data", line + 4, sync)(new Component { val a = in UInt (4 bits); val clk = in Bool(); val q = out UInt (4 bits)

    val area = new ClockingArea(ClockDomain(clk)) { val r = RegNext(a) }
    q := area.r
    when(clk) { q := 0 } })

  refuses("initial assignments", "InitialAssignmentStatement", line + 3, sync)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val r = RegNext(a)
    r.initialFrom(U(3, 4 bits))
    q := r })

  refuses("simulation-only initial values", "power-on value", line + 2, sync)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val r = RegNext(a).simInit(U(3, 4 bits))
    q := r })

  refuses("random initial values", "power-on value", line + 2, sync)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val r = RegNext(a).randBoot()
    q := r })

  // No combinational path exists. The model orders whole instances.
  refuses("feedback through a stateful instance", "combinational feedback", line + 3, sync)(new Component { val a = in Bits (4 bits); val q = out Bits (4 bits)

    val delay = new SequentialDesigns.Delay(4)
    delay.io.x := delay.io.y ^ a
    q := delay.io.y })

  refuses("memories", "spinal.core.Mem", line + 2)(new Component { val a = in UInt (2 bits); val q = out Bits (4 bits)

    val m = Mem(Bits(4 bits), 4)
    q := m.readAsync(a); m.write(a, B"0000") })

  refuses("division", "Operator.UInt.Div", line + 2)(new Component { val a, b = in UInt (4 bits); val q = out UInt (4 bits)

    val quotient = a / b
    q := quotient + 1 })

  refuses("remainder", "Operator.SInt.Mod", line + 2)(new Component { val a, b = in SInt (4 bits); val q = out SInt (4 bits)

    q := a % b })

  refuses("assertions", "AssertStatement", line + 2)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    spinal.core.assert(a =/= 3)
    q := a })

  refuses("poison literals", "poison literal", line + 3)(new Component { val a = in Bool(); val q = out Bits (4 bits)

    val p = Bits(4 bits)
    p.assignDontCare()
    q := p
    when(a) { q := 0 } })

  refuses("four state compare", "Operator.UInt.EqualSim", line + 2)(new Component { val a, b = in UInt (4 bits); val q = out Bool()

    q := a === b | (a =::= b) })

  refuses("a shift that SpinalHDL prints as illegal Verilog", "illegal Verilog", line + 2)(new Component { val i = in UInt (3 bits); val q = out SInt (15 bits)

    q := S(-5, 8 bits) << i })

  refuses("enumerations", "spinal.core.SpinalEnumCraft", line + 2)(new Component { val a = in Bool(); val q = out Bool()

    val c = Colour()
    c := Colour.red; when(a) { c := Colour.blue }
    q := c === Colour.blue })

  refuses("an index past the end", "out-of-range index", line + 3)(new Component { val a = in Bits (5 bits); val i = in UInt (3 bits)
    val q = out Bool()

    q := a(i) })

  refuses("a window past the end", "out-of-range index", line + 3)(new Component { val a = in Bits (8 bits); val i = in UInt (3 bits)
    val q = out Bits (2 bits)

    q := a(i, 2 bits) })

  refuses("an indexed write past the end", "out-of-range index", line + 4)(new Component { val i = in UInt (3 bits)
    val q = out Bits (5 bits)
    q := 0

    q(i) := True })

  refuses("latches", "incomplete assignment", line + 2)(new Component { val a = in Bool(); val b = in Bits (2 bits)

    val q = out(Bits(2 bits)).addTag(noLatchCheck)
    when(a) { q := b } })

  // For op = 110 the emitted `casez` assigns `b`, because it has no label for the first key.
  refuses("a switch whose Verilog omits an overlapping label", "overlapping switch keys", line + 3)(new Component { val op = in Bits (3 bits); val a, b = in Bits (2 bits); val q, other = out Bits (2 bits)

    q := a; other := 0
    switch(op) { is(M"1--") { other := 1 }; is(M"-1-") { q := b } } })

  refuses("a register switch whose Verilog omits an overlapping label", "overlapping switch keys", line + 3, sync)(new Component { val op = in Bits (3 bits); val b = in Bits (2 bits); val q, other = out(Reg(Bits (2 bits)))

    other := 0
    switch(op) { is(M"1--") { other := 1 }; is(M"-1-") { q := b } } })

  // Legal bit by bit. The model orders whole signals and whole instances.
  refuses("feedback through an instance", "combinational feedback", line + 3)(new Component { val a = in Bool(); val q = out Bool()

    val two = new TwoWires
    two.a := a; two.b := two.x
    q := two.y })

  refuses("black boxes", "BlackBox", line + 2)(new Component { val a = in UInt (4 bits); val q = out UInt (4 bits)

    val x = new ExternalAdder
    x.a := a; q := x.q })

  refuses("tri-state ports", "inout", line + 2)(new Component { val a = in Bool()

    val p = inout(Analog(Bool()))
    when(a) { p := True } })

  test("refuses an operator subclass that Verilog emission would accept") {
    class Odd extends Operator.UInt.Add
    val e = intercept[UnsupportedDesignException](TestRun.config("refuse-subclass").generateLeanWithVerilog(new Component {
      val a, b = in UInt (4 bits); val q = out UInt (4 bits)
      val odd = new Odd; odd.left = a; odd.right = b
      q.assignFrom(odd)
    }))
    assert(e.problems.exists(_.construct.contains("Odd")), e.getMessage)
  }

  test("a refused design removes artifacts of an earlier run") {
    val c = TestRun.config("stale").copy(netlistFileName = "Same.v")
    class Same(bad: Boolean) extends Component {
      setDefinitionName("Same")
      val a, b = in UInt (4 bits); val q = out UInt (4 bits)
      q := (if (bad) a / b else a + b)
    }
    val good = c.generateLeanWithVerilog(new Same(false))
    assert(good.lean.exists && good.rtl.exists)
    intercept[UnsupportedDesignException](c.generateLeanWithVerilog(new Same(true)))
    assert(!good.lean.exists && !good.rtl.exists)
  }

  test("a Spinal width error invalidates an earlier successful generation") {
    val c = TestRun.config("bad-width")
    class WidthCheck(bad: Boolean) extends Component {
      val a = in UInt (4 bits)
      val q = out UInt (4 bits)
      q := (if (bad) a.resize(5) else a)
    }
    val good = c.generateLeanWithVerilog(new WidthCheck(false))
    intercept[SpinalExit](c.generateLeanWithVerilog(new WidthCheck(true)))
    assert(!good.manifest.exists && !good.lean.exists && !good.rtl.exists)
  }

  test("refuses configurations whose RTL it cannot bind") {
    val c = TestRun.config("config")
    intercept[IllegalArgumentException](SpinalLean.attach(c.copy(oneFilePerComponent = true)))
    intercept[IllegalArgumentException](SpinalLean.attach(c.copy(mode = VHDL)))
    intercept[IllegalArgumentException](SpinalLean.attach(c.copy(emitFullComponentBindings = false)))
    intercept[IllegalArgumentException](SpinalLean.attach(c.copy(mergeAsyncProcess = true)))
    val once = SpinalLean.attach(c)
    once.config.generateVerilog(new Designs.BoolOps)
    intercept[IllegalArgumentException](once.config.generateVerilog(new Designs.BoolOps))
  }
}

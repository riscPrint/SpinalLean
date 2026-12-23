package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.MemoryEquivalence._

import scala.util.Random

private object QA2Fixtures {
  /** An asynchronous read port and one synchronous write port, on a clock with no reset. */
  class Fixture(depth: Int, width: Int) extends Component {
    val clk = in Bool()
    val readAddress = in UInt (log2Up(depth) bits)
    val q = out Bits (width bits)
    val writeEnable = in Bool()
    val writeAddress = in UInt (log2Up(depth) bits)
    val writeData = in Bits (width bits)
    val words = Mem(Bits(width bits), depth)
    q := words.readAsync(readAddress)
    new ClockingArea(ClockDomain(clk)) { words.write(writeAddress, writeData, writeEnable) }
  }

  def ports(depth: Int, width: Int): Seq[Pin] = {
    val address = log2Up(depth)
    Seq(Pin("readAddress", address), Pin("writeEnable", 1), Pin("writeAddress", address), Pin("writeData", width))
  }

  /** Reads before the edge, then commits an enabled write. Inputs are in the order of `ports`.
    *
    * It defines only addresses below the depth. It refuses a read of another address, and an enabled
    * write to one. A disabled write never uses its address. QA2 fixes no policy for other addresses.
    */
  def model(words: Seq[BigInt], inputs: Seq[Seq[BigInt]]): Run = {
    var state = words.toVector
    def index(kind: String, a: BigInt): Int = {
      require(a >= 0 && a < state.size, s"$kind address $a is outside depth ${state.size}")
      a.toInt
    }
    Run(words, inputs.map { row =>
      val Seq(read, enable, address, data) = row
      val q = state(index("read", read))
      if (enable == 1) state = state.updated(index("write", address), data)
      Cycle(Seq(q), state)
    })
  }

  def build(name: String, depth: Int, width: Int, memory: Memory): (Simulation, String) =
    buildWith(name, depth, width, ports(depth, width), Seq(Pin("q", width)), memory)

  def buildWith(name: String, depth: Int, width: Int, inputs: Seq[Pin], outputs: Seq[Pin], memory: Memory): (Simulation, String) = {
    val config = TestRun.config(name)
    val report = config.generateVerilog(new Fixture(depth, width))
    val rtl = new File(config.targetDirectory, s"${report.toplevelName}.v")
    (compile(rtl, report.toplevelName, "clk", inputs, outputs, memory), TestRun.text(rtl))
  }

  /** A hand-written module, for the shapes that SpinalHDL never emits. */
  def handWritten(name: String, top: String, verilog: String, memory: Memory, outputs: Seq[Pin]): Simulation = {
    val rtl = new File(TestRun.config(name).targetDirectory, s"$top.v")
    Equivalence.write(rtl, verilog)
    compile(rtl, top, "clk", Seq(Pin("readAddress", 2)), outputs, memory)
  }
}

class QA2Spec extends AnyFunSuite {
  import QA2Fixtures._

  private def b(vs: Int*): Seq[BigInt] = vs.map(BigInt(_))
  private def hex(vs: String): Seq[BigInt] = vs.split(" ").toSeq.map(BigInt(_, 16))

  // The known trace. Inputs are readAddress, writeEnable, writeAddress and writeData.
  private val initial = hex("0a 1b 2c 3d")
  private val stimulus = Seq(
    b(0, 0, 0, 0x00), // read word 0
    b(3, 1, 1, 0xf0), // read word 3, write word 1
    b(1, 0, 2, 0x77), // read the new word 1; the disabled write changes nothing
    b(2, 1, 2, 0x55), // read word 2 while it is written: the old value before the edge
    b(2, 1, 0, 0xff), // read the new word 2, write word 0
    b(0, 0, 3, 0x99)) // read the new word 0; the disabled write changes nothing
  // Derived by hand from the stimulus: q before each edge, then all four words after it.
  private val table = Run(initial, Seq(
    Cycle(hex("0a"), hex("0a 1b 2c 3d")),
    Cycle(hex("3d"), hex("0a f0 2c 3d")),
    Cycle(hex("f0"), hex("0a f0 2c 3d")),
    Cycle(hex("2c"), hex("0a f0 55 3d")),
    Cycle(hex("55"), hex("ff f0 55 3d")),
    Cycle(hex("ff"), hex("ff f0 55 3d"))))

  private lazy val known = build("QA2-known", 4, 8, Memory("words", 4, 8))
  private lazy val small = build("QA2-small", 4, 2, Memory("words", 4, 2))

  // Every contents of four 2-bit words. Read each address, then overwrite word 3 while reading it.
  private val smallTraces = for (n <- 0 until 256) yield {
    val words = (0 until 4).map(a => BigInt((n >> (2 * a)) & 3))
    Trace(words, (0 until 4).map(a => b(a, 0, a, 3 - a)) :+ Seq(BigInt(3), BigInt(1), BigInt(3), words.head ^ 3))
  }

  test("a known trace matches the hand-derived table") {
    val (sim, rtl) = known
    assert("""reg\s+\[7:0\]\s+words\s+\[0:3\];""".r.findFirstIn(rtl).isDefined, rtl)
    assert(model(initial, stimulus) == table) // the reference model of the other tests agrees with the table
    val observed = sim.run(Seq(Trace(initial, stimulus)))
    assert(firstDifference(Seq("q"), Seq(table), observed).isEmpty, observed)
    assert(observed == Seq(table))
  }

  test("every contents of a 4 by 2-bit memory loads, reads back and reads through the port") {
    val (sim, rtl) = small
    assert("""reg\s+\[1:0\]\s+words\s+\[0:3\];""".r.findFirstIn(rtl).isDefined, rtl)
    assert(smallTraces.map(_.words).distinct.size == 256)
    val observed = sim.run(smallTraces)
    assert(observed.map(_.loaded) == smallTraces.map(_.words))
    assert(firstDifference(Seq("q"), smallTraces.map(t => model(t.words, t.inputs)), observed).isEmpty)
  }

  test("seeded contents of a 5 by 65-bit memory load, read back and read through the port") {
    val (depth, width) = (5, 65)
    val (sim, rtl) = build("QA2-wide", depth, width, Memory("words", depth, width))
    assert("""reg\s+\[64:0\]\s+words\s+\[0:4\];""".r.findFirstIn(rtl).isDefined, rtl)
    val all = (BigInt(1) << width) - 1
    val rnd = new Random(0x0a2)
    val states = Seq(Seq.fill(depth)(BigInt(0)), Seq.fill(depth)(all), (0 until depth).map(a => BigInt(1) << (64 - a)),
      (0 until depth).map(a => if (a % 2 == 0) all else BigInt(0))) ++
      Seq.fill(28)(Seq.fill(depth)(Equivalence.value(rnd, width)))
    val traces = states.zipWithIndex.map { case (words, n) =>
      val write = Equivalence.value(rnd, width)
      Trace(words, (0 until depth).map(a => b(a, 0, a, 0)) ++
        Seq(Seq(BigInt(n % depth), BigInt(1), BigInt(n % depth), write), b(n % depth, 0, 0, 0)))
    }
    assert(traces.size == 32 && states.distinct.size == 32)
    val observed = sim.run(traces)
    assert(observed.map(_.loaded) == states)
    assert(firstDifference(Seq("q"), traces.map(t => model(t.words, t.inputs)), observed).isEmpty)
  }

  test("a state shifted by one address reads back but fails the table at the first port read") {
    val (sim, _) = known
    val shifted = sim.runShifted(Seq(Trace(initial, stimulus)), 1)
    // Load and observation shift together, so the round trip alone cannot see the fault.
    assert(shifted.map(_.loaded) == Seq(initial))
    // The RTL holds 3d 0a 1b 2c, so reading address 0 returns the word meant for address 3.
    assert(firstDifference(Seq("q"), Seq(table), shifted) == Some(Difference(0, Some(0), "q", 0x0a, 0x3d)))

    // Loading the shifted words without the fault fails at the first loaded word instead.
    val rotated = sim.run(Seq(Trace(initial.last +: initial.init, stimulus)))
    assert(firstDifference(Seq("q"), Seq(table), rotated) == Some(Difference(0, None, "word 0", 0x0a, 0x3d)))
  }

  test("over all 4 by 2-bit states the shift is rejected, by a port read or by the word that a write moved") {
    val (sim, _) = small
    val shifted = sim.runShifted(smallTraces, 1)
    assert(shifted.map(_.loaded) == smallTraces.map(_.words))
    val found = smallTraces.zip(shifted).map { case (t, o) => firstDifference(Seq("q"), Seq(model(t.words, t.inputs)), Seq(o)) }
    assert(found.forall(_.isDefined))
    val (constant, varied) = smallTraces.zip(found.flatten).partition(_._1.words.distinct.size == 1)
    // A rotation keeps a constant state, so only the port write in cycle 4 can show the fault.
    // It lands at address 3, and the shifted observation reports it at address 2.
    assert(constant.map(_._2) == (0 until 4).map(v => Difference(0, Some(4), "word 2", v, v ^ 3)))
    assert(varied.size == 252 && varied.forall { case (_, d) => d.signal == "q" && d.cycle.exists(_ < 4) })
  }

  test("a memory of another depth, word width or address order is refused") {
    // The driver checks the shape when it loads the first state, before any cycle.
    def refused(sim: Simulation, depth: Int, message: String): Unit = {
      val error = intercept[IllegalArgumentException](sim.run(Seq(Trace(Seq.fill(depth)(BigInt(0)), Nil))))
      assert(error.getMessage.contains(message), error.getMessage)
    }
    val (deeper, _) = build("QA2-depth", 4, 8, Memory("words", 5, 8))
    refused(deeper, 5, "memory words has 4 words, expected 5")
    val (wider, _) = build("QA2-width", 4, 8, Memory("words", 4, 9))
    refused(wider, 4, "memory words has 8-bit words, expected 9")
    val reversed = handWritten("QA2-reversed", "Reversed",
      """module Reversed(input clk, input [1:0] readAddress, output [7:0] q);
        |  reg [7:0] words [3:0];
        |  assign q = words[readAddress];
        |endmodule
        |""".stripMargin, Memory("words", 4, 8), Seq(Pin("q", 8)))
    refused(reversed, 4, "memory words has left bound 3, expected 0")
  }

  test("an initial block runs before the load, so the loaded words replace its values") {
    val sim = handWritten("QA2-initial", "Initial",
      """module Initial(input clk, input [1:0] readAddress, output [7:0] q);
        |  reg [7:0] words [0:3];
        |  initial begin words[0] = 8'h99; words[1] = 8'h99; words[2] = 8'h99; words[3] = 8'h99; end
        |  assign q = words[readAddress];
        |endmodule
        |""".stripMargin, Memory("words", 4, 8), Seq(Pin("q", 8)))
    val observed = sim.run(Seq(Trace(initial, (0 until 4).map(a => b(a)))))
    assert(observed == Seq(Run(initial, initial.map(q => Cycle(Seq(q), initial)))))
  }

  test("a pin whose width or direction differs from the RTL port is refused") {
    // Fixture(4, 2) has 2-bit addresses, 2-bit writeData and a 2-bit q.
    def refused(sim: Simulation, message: String, row: Seq[BigInt] = b(0, 0, 0, 0)): Unit = {
      val error = intercept[IllegalArgumentException](sim.run(Seq(Trace(Seq.fill(4)(BigInt(0)), Seq(row)))))
      assert(error.getMessage.contains(message), error.getMessage)
    }
    // Before the fix this build ran and gave q = ff (255) for a 1-bit q and a word of 3.
    val (wide, _) = buildWith("QA2-pin-wide", 4, 2,
      Seq(Pin("readAddress", 8), Pin("writeEnable", 1), Pin("writeAddress", 8), Pin("writeData", 8)), Seq(Pin("q", 1)), Memory("words", 4, 2))
    refused(wide, "port readAddress has 2 bits, expected 8")
    val (narrow, _) = buildWith("QA2-pin-q", 4, 2, ports(4, 2), Seq(Pin("q", 1)), Memory("words", 4, 2))
    refused(narrow, "port q has 2 bits, expected 1")
    // The input writeData listed as an output, so the driver never sets it.
    val (backwards, _) = buildWith("QA2-pin-direction", 4, 2, ports(4, 2).init, Seq(Pin("writeData", 2)), Memory("words", 4, 2))
    refused(backwards, "port writeData is not an output (VPI direction 1)", b(0, 0, 0))
    // A pin that needs other C++ storage than the port stops the build.
    val error = intercept[IllegalArgumentException](buildWith("QA2-pin-storage", 4, 2,
      ports(4, 2).init :+ Pin("writeData", 65), Seq(Pin("q", 2)), Memory("words", 4, 2)))
    assert(error.getMessage.contains("port writeData: storage does not match 65 bits"), error.getMessage)
  }

  test("an output or word that does not fit its width is a harness error") {
    val (sim, _) = small
    val trace = Seq(Trace(b(0, 1, 2, 3), Seq(b(0, 0, 0, 0))))
    // Positive control: values that fit decode.
    assert(sim.decode(trace, "L 0 1 2 3\nC 3 0 1 2 3\n") == Seq(Run(b(0, 1, 2, 3), Seq(Cycle(b(3), b(0, 1, 2, 3))))))
    def refused(text: String, message: String): Unit = {
      val error = intercept[IllegalArgumentException](sim.decode(trace, text))
      assert(error.getMessage.contains(message), error.getMessage)
    }
    refused("L 0 1 2 3\nC ff 0 1 2 3\n", "trace 0 cycle 0 output q does not fit in 2 bits: 255")
    refused("L 0 1 2 3\nC 3 0 1 4 3\n", "trace 0 cycle 0 word 2 does not fit in 2 bits: 4")
    refused("L 0 7 2 3\nC 3 0 1 2 3\n", "trace 0 loaded word 1 does not fit in 2 bits: 7")
  }

  test("a packed vector or a two-dimensional array is refused, and a 1-bit memory is accepted") {
    def refused(sim: Simulation, depth: Int, message: String): Unit = {
      val error = intercept[IllegalArgumentException](sim.run(Seq(Trace(Seq.fill(depth)(BigInt(0)), Nil))))
      assert(error.getMessage.contains(message), error.getMessage)
    }
    // reg [0:3] has 4 elements, range [0:3] and 1-bit selects, but it is not a memory.
    val packed = handWritten("QA2-packed", "Packed",
      """module Packed(input clk, input [1:0] readAddress, output q);
        |  reg [0:3] words;
        |  assign q = words[readAddress];
        |endmodule
        |""".stripMargin, Memory("words", 4, 1), Seq(Pin("q", 1)))
    refused(packed, 4, "memory words has VPI type 48, expected an unpacked array (vpiRegArray 116)")
    // Verilator gives vpiSize 8 for [0:3][0:1], so the depth check refuses it. [0:3][0:0] has
    // vpiSize 4 and range [0:3]; its word at index 0 is itself an unpacked array.
    def twoD(name: String, top: String, inner: String): Simulation = handWritten(name, top,
      s"""module $top(input clk, input [1:0] readAddress, output [7:0] q);
         |  reg [7:0] words [0:3][$inner];
         |  assign q = words[readAddress][0];
         |endmodule
         |""".stripMargin, Memory("words", 4, 8), Seq(Pin("q", 8)))
    refused(twoD("QA2-two-d", "TwoD", "0:1"), 4, "memory words has 8 words, expected 4")
    refused(twoD("QA2-two-d-one", "TwoDOne", "0:0"), 4, "memory words has a word of VPI type 116 at index 0, expected vpiReg or vpiBitVar")
    // Positive control: an unpacked memory of 1-bit words.
    val bits = handWritten("QA2-bits", "Bits",
      """module Bits(input clk, input [1:0] readAddress, output q);
        |  reg words [0:3];
        |  assign q = words[readAddress];
        |endmodule
        |""".stripMargin, Memory("words", 4, 1), Seq(Pin("q", 1)))
    val words = b(1, 0, 1, 1)
    assert(bits.run(Seq(Trace(words, (0 until 4).map(a => b(a))))) == Seq(Run(words, words.map(q => Cycle(Seq(q), words)))))
  }

  test("depth 5: addresses 5 to 7 give what Verilator does, and the reference model refuses them") {
    val (sim, rtl) = build("QA2-range", 5, 8, Memory("words", 5, 8))
    assert("""reg\s+\[7:0\]\s+words\s+\[0:4\];""".r.findFirstIn(rtl).isDefined, rtl)
    val words = hex("11 22 33 44 55")
    val stimulus = Seq(
      b(5, 1, 5, 0xa5), // read and write address 5
      b(6, 1, 6, 0xa6), // read and write address 6
      b(7, 1, 7, 0xa7), // read and write address 7
      b(1, 1, 7, 0xee), // in-range read, write address 7
      b(7, 1, 4, 0xa4)) ++ // read address 7, in-range write: the positive control
      (0 until 5).map(a => b(a, 0, 0, 0)) // read every word through the port
    // Observed on Verilator only (see review.md): a read of address 5 to 7 gives 0 and a write there
    // changes no word. This is not a hardware, SpinalHDL or Verilog policy. IEEE 1364 gives x for such
    // a read of a 4-state reg, and synthesized hardware may alias or do anything else.
    val verilatorObserved = Run(words, Seq(
      Cycle(hex("00"), hex("11 22 33 44 55")),
      Cycle(hex("00"), hex("11 22 33 44 55")),
      Cycle(hex("00"), hex("11 22 33 44 55")),
      Cycle(hex("22"), hex("11 22 33 44 55")),
      Cycle(hex("00"), hex("11 22 33 44 a4"))) ++
      hex("11 22 33 44 a4").map(q => Cycle(Seq(q), hex("11 22 33 44 a4"))))
    assert(sim.run(Seq(Trace(words, stimulus))) == Seq(verilatorObserved))

    // The reference model defines only addresses 0 to 4.
    def refused(row: Seq[BigInt], message: String): Unit = {
      val error = intercept[IllegalArgumentException](model(words, Seq(row)))
      assert(error.getMessage.contains(message), error.getMessage)
    }
    refused(b(5, 0, 0, 0), "read address 5 is outside depth 5")
    refused(b(7, 0, 0, 0), "read address 7 is outside depth 5")
    refused(b(1, 1, 6, 0xee), "write address 6 is outside depth 5")
    assert(model(words, Seq(b(1, 0, 7, 0xee))) == Run(words, Seq(Cycle(hex("22"), words)))) // a disabled write
    assert(model(words, Seq(b(4, 1, 4, 0xa4))) == Run(words, Seq(Cycle(hex("55"), hex("11 22 33 44 a4")))))
  }
}

package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinallean.EventEquivalence._

class QA3Spec extends AnyFunSuite {
  test("settle data before sampling, then evaluate simultaneous edges together") {
    val rtl = new File(TestRun.config("QA3").targetDirectory, "Exchange.v")
    Equivalence.write(rtl,
      """module Exchange(input clkA, clkB, load, input [3:0] data,
        |                output reg [3:0] a, b, output [3:0] nextA, output reg [63:0] lastA);
        |  initial begin a = 1; b = 2; lastA = 0; end
        |  assign nextA = load ? data : b;
        |  always @(posedge clkA) begin a <= nextA; lastA <= $time; end
        |  always @(posedge clkB) b <= a;
        |endmodule
        |""".stripMargin)

    val events = Seq(
      Event(0, Map("load" -> 1, "data" -> 7)),
      Event(5, Map("load" -> 0), Map("clkA" -> true, "clkB" -> true)),
      Event(8, clocks = Map("clkA" -> false, "clkB" -> false)),
      Event(10, Map("load" -> 1, "data" -> 9)),
      Event(11),
      Event(14, Map("data" -> 6), Map("clkA" -> true)),
      Event(17, Map("load" -> 0), Map("clkB" -> true))
    )
    val sim = EventEquivalence.compile(rtl, "Exchange", Map("load" -> 1, "data" -> 4), Seq("clkA", "clkB"),
      Seq("a", "b", "nextA", "lastA"), events)

    // Each tuple gives a, b, the combinational input to a, and the tick of the last A rise.
    val expected = Seq(
      Sample(0,  Seq(1, 2, 7, 0),  Seq(1, 2, 7, 0)),
      Sample(5,  Seq(1, 2, 2, 0),  Seq(2, 1, 1, 5)),
      Sample(8,  Seq(2, 1, 1, 5),  Seq(2, 1, 1, 5)),
      Sample(10, Seq(2, 1, 9, 5),  Seq(2, 1, 9, 5)),
      Sample(11, Seq(2, 1, 9, 5),  Seq(2, 1, 9, 5)),
      Sample(14, Seq(2, 1, 6, 5),  Seq(6, 1, 6, 14)),
      Sample(17, Seq(6, 1, 1, 14), Seq(6, 6, 6, 14))
    )
    assert(sim.run() == expected)

    val serial = sim.run(serializeEdges = true)
    assert(serial.head == expected.head)
    assert(serial(1).before == expected(1).before)
    assert(serial(1).after == Seq(2, 2, 2, 5))
    assert(serial(1).after != expected(1).after)

    val error = intercept[IllegalArgumentException] {
      EventEquivalence.compile(rtl, "Exchange", Map("load" -> 1, "data" -> 4), Seq("clkA", "clkB"),
        Seq("a", "b", "nextA", "lastA"), events.updated(0, Event(0, Map("load" -> 1, "data" -> 3))))
    }
    assert(error.getMessage.contains("fresh event fixture directory"))
  }
}

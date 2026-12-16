package spinallean

import java.io.File

/** Small, delay-free Verilator fixtures. Times are absolute simulation ticks.
  * Unchanged inputs and clocks hold their levels. A clock value is its new level.
  * List all edge-sensitive pins, including asynchronous resets, in clocks.
  * A tick that drives data and clocks models two ordered instants. The driver
  * settles data before it applies the full set of clock changes. It does not
  * validate K1 schedules or the initial level of an active-low reset.
  */
object EventEquivalence {
  final case class Event(time: Long, inputs: Map[String, BigInt] = Map.empty, clocks: Map[String, Boolean] = Map.empty)
  final case class Sample(time: Long, before: Seq[BigInt], after: Seq[BigInt])

  /** Build in the fixture's own directory. Use plain port names and unsigned values up to 64 bits.
    * Clocks start low. Supply every data input at time zero. Use one event per tick.
    */
  def compile(rtl: File, top: String, inputs: Map[String, Int], clocks: Seq[String],
              outputs: Seq[String], events: Seq[Event]): Simulation = {
    val ports = inputs.keys.toSeq ++ clocks ++ outputs
    require(ports.distinct.size == ports.size && outputs.nonEmpty, "expected distinct ports and at least one output")
    require((top +: ports).forall(_.matches("[a-zA-Z_][a-zA-Z0-9_]*")), "expected plain identifiers")
    require(inputs.values.forall(w => w > 0 && w <= 64), "input width outside 1 to 64 bits")
    require(events.headOption.exists(e => e.time == 0 && e.inputs.keySet == inputs.keySet && e.clocks.isEmpty),
      "initialize every data input and no edges at tick zero")
    require(events.zip(events.drop(1)).forall { case (a, b) => a.time < b.time }, "use increasing ticks and group simultaneous edges")

    def step(e: Event): String = {
      val data = e.inputs.map { case (name, value) =>
        require(value >= 0 && inputs.get(name).exists(value.bitLength <= _), s"invalid input $name=$value at tick ${e.time}")
        s"dut.$name = ${value}ULL;"
      }
      require(e.clocks.keys.forall(clocks.contains), s"unknown clock at tick ${e.time}")
      val edges = clocks.filter(e.clocks.contains).map(name => s"dut.$name = ${if (e.clocks(name)) 1 else 0};")
      // The negative control inserts an evaluation between clock writes at the same time.
      s"""context.time(${e.time}ULL);
         |${data.mkString(" ")}
         |dut.eval();
         |std::cout << context.time();
         |observe();
         |${edges.mkString(" if (serialize) dut.eval(); ")}
         |dut.eval();
         |observe();
         |std::cout << std::endl;
         |""".stripMargin
    }

    val dir = rtl.getAbsoluteFile.getParentFile
    require(!new File(dir, "obj-events").exists, "use a fresh event fixture directory")
    Equivalence.write(new File(dir, "events.cpp"),
      s"""#include "V$top.h"
         |#include <iostream>
         |int main(int argc, char** argv) {
         |  const bool serialize = argc > 1;
         |  VerilatedContext context;
         |  V$top dut{&context};
         |  ${clocks.map(name => s"dut.$name = 0;").mkString(" ")}
         |  auto observe = [&]() {
         |    ${outputs.map(name => s"std::cout << ' ' << uint64_t(dut.$name);").mkString("\n    ")}
         |  };
         |  ${events.map(step).mkString("\n  ")}
         |  dut.final();
         |}
         |""".stripMargin)
    Equivalence.run(Seq("verilator", "--cc", "--exe", "--build", "-j", "2", "--Mdir", "obj-events",
      "--top-module", top, rtl.getName, "events.cpp"), dir)
    new Simulation(new File(dir, s"obj-events/V$top"), events.map(_.time), outputs.size)
  }

  final class Simulation private[EventEquivalence] (exe: File, times: Seq[Long], width: Int) {
    def run(serializeEdges: Boolean = false): Seq[Sample] = {
      val args = if (serializeEdges) Seq("--serialize") else Nil
      val rows = Equivalence.parse(Equivalence.run(exe.getPath +: args, exe.getParentFile), 10)
      require(rows.size == times.size, s"expected ${times.size} samples, got ${rows.size}")
      rows.zip(times).map { case (row, time) =>
        require(row.size == 1 + 2 * width && row.head == time, s"bad sample at tick $time: $row")
        val (before, after) = row.tail.splitAt(width)
        Sample(time, before, after)
      }
    }
  }
}

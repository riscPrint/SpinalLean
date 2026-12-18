package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

class PrioritySpec extends AnyFunSuite {
  /** Full and partial writes under nested conditions. In every scope the last write wins. */
  private class NestedWrites extends Component {
    val a, b, c = in Bool()
    val x = in Bits(8 bits)
    val full = out Bits(8 bits)
    val part = out Bits(8 bits)

    full := B"8'h10"
    when(a) {
      full := B"8'h20"
      when(b) {
        full := x
        when(c) { full := B"8'h30" }
      }
    } otherwise {
      when(c) { full := B"8'h40" }
    }

    part := x
    when(a) {
      part := B"8'h00"
      when(b) {
        part(7 downto 2) := B"6'h2a"
        part(5 downto 0) := B"6'h15" // overlaps bits 5 to 2 of the previous write
        when(c) { part(3) := True }
      }
    } otherwise {
      when(b) { part(7 downto 4) := B"4'h6" }
      when(c) { part := B"8'hc3" } // full write after a partial write
    }
    when(c) { part(1 downto 0) := B"2'b00" } // partial write after a full write
  }

  // Hand-checked raw outputs in hex, keyed by (a, b, c, x). Independent of the generated expressions.
  private val table: Seq[((Int, Int, Int, Int), (String, String))] = Seq(
    (0, 0, 0, 0xa5) -> ("10", "a5"), (0, 1, 0, 0xa5) -> ("10", "65"),
    (0, 0, 1, 0xa5) -> ("40", "c0"), (0, 1, 1, 0xa5) -> ("40", "c0"),
    (1, 0, 0, 0xa5) -> ("20", "0"), (1, 1, 0, 0xa5) -> ("a5", "95"),
    (1, 0, 1, 0xa5) -> ("20", "0"), (1, 1, 1, 0xa5) -> ("30", "9c"),
    (0, 0, 0, 0x3c) -> ("10", "3c"), (0, 1, 0, 0x3c) -> ("10", "6c"),
    (0, 0, 1, 0x3c) -> ("40", "c0"), (0, 1, 1, 0x3c) -> ("40", "c0"),
    (1, 0, 0, 0x3c) -> ("20", "0"), (1, 1, 0, 0x3c) -> ("3c", "95"),
    (1, 0, 1, 0x3c) -> ("20", "0"), (1, 1, 1, 0x3c) -> ("30", "9c"))

  test("last assignment wins for full and partial writes under nested conditions; swapped slice writes fail") {
    val report = SpinalLean.generate(TestRun.config("ir7-priority"))(new NestedWrites)
    val m = report.design.top.module
    assert(m.inputs.map(p => p.rtl -> p.tpe.width) == Seq("a" -> 1, "b" -> 1, "c" -> 1, "x" -> 8))
    assert(m.outputs.map(p => p.rtl -> p.tpe.width) == Seq("full" -> 8, "part" -> 8))

    val vectors = table.map { case ((a, b, c, x), _) => Seq(a, b, c, x).map(BigInt(_)) }
    val oracle = table.map { case (_, (f, p)) => Map("full" -> f, "part" -> p) }
    def results(rows: Seq[Seq[BigInt]]) = {
      assert(rows.size == vectors.size)
      rows.map { values =>
        assert(values.size == m.outputs.size)
        m.outputs.map(_.rtl).zip(values.map(_.toString(16))).toMap
      }
    }
    val lean = results(Equivalence.runLean(report, vectors))
    val rtl = results(Equivalence.runVerilator(report, vectors))
    assert(lean == oracle)
    assert(rtl == oracle)

    // Fault: exchange the two overlapping slice writes in a separate Lean model.
    val text = TestRun.text(report.lean)
    val lines = text.split("\n", -1).toIndexedSeq
    def only(needle: String): Int = {
      val hits = lines.indices.filter(lines(_).contains(needle))
      assert(hits.size == 1, s"$needle occurs on lines $hits of\n$text")
      hits.head
    }
    val high = only("0x2a#6")
    val low = only("0x15#6")
    assert(low == high + 1, s"the overlapping writes are not adjacent in\n$text")
    assert(Seq(high, low).forall(n => lines(n).trim.startsWith("let v'")), s"unexpected statement shape in\n$text")
    val swapped = lines.updated(high, lines(low)).updated(low, lines(high)).mkString("\n")
    val mutant = new File(report.lean.getParentFile, "SwappedSlices.lean")
    Equivalence.write(mutant, swapped)
    val faulty = results(Equivalence.runLean(report.copy(lean = mutant), vectors))

    // Only the rows that reach both writes change: bits 5 to 2 now come from the first write.
    val changed = table.indices.filter(k => faulty(k) != oracle(k))
    assert(changed == table.indices.filter { k => val ((a, b, _, _), _) = table(k); a == 1 && b == 1 })
    for (k <- changed) {
      val ((_, _, c, _), _) = table(k)
      assert(faulty(k) == oracle(k).updated("part", if (c == 1) "a8" else "a9"))
      assert(faulty(k)("part") != rtl(k)("part"))
    }
    info(s"part with a=1 b=1 c=0: Lean and RTL 0x${rtl(5)("part")}, mutant 0x${faulty(5)("part")}")
    info(s"part with a=1 b=1 c=1: Lean and RTL 0x${rtl(7)("part")}, mutant 0x${faulty(7)("part")}")
  }
}

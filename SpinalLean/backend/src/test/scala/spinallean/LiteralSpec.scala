package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

class LiteralSpec extends AnyFunSuite {
  private class LiteralWidths extends Component {
    val negative = in Bool()
    for ((w, wide) <- Seq(1 -> 31, 31 -> 32, 32 -> 64, 64 -> 65, 65 -> 66)) {
      val sign = BigInt(1) << (w - 1)
      val low = if (w == 1) 0 else 1
      out(SInt(wide bits)).setName(s"signed$w") := Mux(negative,
        S(-sign + low, w bits).resize(wide), S(sign - 1, w bits).resize(wide))
      out(UInt(wide bits)).setName(s"unsigned$w") := U(sign + low, w bits).resize(wide)

      val pattern = BigInt("b89abcdefc1234567", 16)
      out(Bits(w bits)).setName(s"bitsLow$w") := B(pattern, 68 bits).resize(w)
      out(UInt(w bits)).setName(s"uintLow$w") := U(pattern, 68 bits).resize(w)
      out(SInt(w bits)).setName(s"sintLow$w") := S(-BigInt("5123456789abcdef0", 16), 68 bits).resize(w)
    }
  }

  // Raw output bits in hex. Keep the oracle independent of the generator's arithmetic.
  private def expected(negative: Boolean) = {
    def row(w: Int, wide: Int, neg: String, pos: String, unsigned: String, low: String, signedLow: String) =
      Map(s"signed$w" -> (wide, if (negative) neg else pos), s"unsigned$w" -> (wide, unsigned),
        s"bitsLow$w" -> (w, low), s"uintLow$w" -> (w, low), s"sintLow$w" -> (w, signedLow))

    row(1, 31, "7fffffff", "0", "1", "1", "0") ++
    row(31, 32, "c0000001", "3fffffff", "40000001", "41234567", "65432110") ++
    row(32, 64, "ffffffff80000001", "7fffffff", "80000001", "c1234567", "65432110") ++
    row(64, 65, "18000000000000001", "7fffffffffffffff", "8000000000000001", "89abcdefc1234567", "edcba98765432110") ++
    row(65, 66, "30000000000000001", "ffffffffffffffff", "10000000000000001", "189abcdefc1234567", "edcba98765432110")
  }

  test("literal truncation and extension match the table and expose a zero-extended negative SInt") {
    val report = SpinalLean.generate(TestRun.config("ir6-literals"))(new LiteralWidths)
    val m = report.design.top.module
    assert(m.inputs.map(p => p.rtl -> p.tpe.width) == Seq("negative" -> 1))
    val vectors = Seq(Seq(BigInt(0)), Seq(BigInt(1)))
    val table = Seq(expected(false), expected(true))
    assert(m.outputs.size == table.head.size)
    assert(m.outputs.map(p => p.rtl -> p.tpe.width).toMap == table.head.map { case (k, (w, _)) => k -> w })

    def results(rows: Seq[Seq[BigInt]]) = {
      assert(rows.size == vectors.size)
      rows.map { values =>
        assert(values.size == m.outputs.size)
        m.outputs.map(_.rtl).zip(values.map(_.toString(16))).toMap
      }
    }
    val oracle = table.map(_.map { case (k, (_, bits)) => k -> bits })
    val lean = results(Equivalence.runLean(report, vectors))
    val rtl = results(Equivalence.runVerilator(report, vectors))
    assert(lean == oracle)
    assert(rtl == oracle)

    // Compile a separate model. Leave the paired artifacts and the original manifest intact.
    val text = TestRun.text(report.lean)
    val signed = "(0x80000001#32).signExtend 64"
    assert(text.contains(signed) && text.indexOf(signed) == text.lastIndexOf(signed))
    val mutant = new File(report.lean.getParentFile, "ZeroExtended.lean")
    Equivalence.write(mutant, text.replace(signed, "(0x80000001#32).setWidth 64"))
    val faulty = results(Equivalence.runLean(report.copy(lean = mutant), vectors))
    assert(faulty == Seq(oracle.head, oracle.last.updated("signed32", "80000001")))
    assert(faulty.last("signed32") != rtl.last("signed32"))
    info(s"signed32 with negative=1: Lean and RTL 0x${rtl.last("signed32")}, mutant 0x${faulty.last("signed32")}")
  }
}

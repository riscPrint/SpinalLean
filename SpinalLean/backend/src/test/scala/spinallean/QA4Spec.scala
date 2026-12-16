package spinallean

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._
import spinallean.ChoiceEquivalence._

private object TwoEdgeChoices {
  class Cell extends Component {
    val wr = in Bool()
    val d = in Bool()
    val q = out(Reg(Bool()))
    when(wr) { q := d }
  }

  class Top extends Component {
    val wr, dl, dr = in Bool()
    val ql, qr, qAlias, freshL, freshR, dAlias = out Bool()
    val clk = in Bool()
    val domain = ClockDomain(clk)
    val left = domain { new Cell }
    val right = domain { new Cell }
    left.wr := wr
    right.wr := wr
    left.d := dl
    right.d := dr
    ql := left.q
    qr := right.q
    qAlias := left.q
    freshL := dl
    freshR := dr
    dAlias := dl
  }

  // The X1 table orders each pair left to right, and each control by edge.
  val pairs: Seq[Row] = for (a <- Seq(0, 1); b <- Seq(0, 1)) yield Seq(BigInt(a), BigInt(b))
  case class Witness(initial: Row, d0: Row, d1: Row) {
    def drive(write: Row): SequentialEquivalence.Trace =
      SequentialEquivalence.Trace(initial, Seq(write.head +: d0, write.last +: d1))

    def table(write: Row): Trace = {
      val (middle, last) = (write.head.toInt, write.last.toInt) match {
        case (0, 0) => (initial, initial)
        case (0, 1) => (initial, d1)
        case (1, 0) => (d0, d0)
        case (1, 1) => (d0, d1)
      }
      def row(q: Row, d: Row, next: Row): Row = (q :+ q.head) ++ (d :+ d.head) ++ next
      Seq(row(initial, d0, middle), row(middle, d1, last))
    }
  }
  val witnesses: Seq[Witness] = for (s <- pairs; a <- pairs; b <- pairs) yield Witness(s, a, b)
}

class QA4Spec extends AnyFunSuite {
  import TwoEdgeChoices._

  test("all initial states and fresh bits match the complete two-edge table") {
    val report = TestRun.sync("QA4").generateLeanWithVerilog(new Top)
    val module = report.design.top.module
    assert(module.inputs.map(_.rtl) == Seq("wr", "dl", "dr"))
    assert(module.outputs.map(_.rtl) == Seq("ql", "qr", "qAlias", "freshL", "freshR", "dAlias"))
    assert(SequentialEquivalence.registers(module).map(_.rtl) == Seq("left.q", "right.q"))
    val drives = for (write <- pairs; witness <- witnesses) yield witness.drive(write)
    assert(drives.distinct.size == 256)

    def compare(rows: Seq[Row]): Unit = {
      assert(rows.size == 512 && rows.forall(_.size == 8))
      val perSchedule = rows.grouped(2).grouped(64).toList
      assert(perSchedule.size == pairs.size)
      for ((write, observed) <- pairs.zip(perSchedule)) {
        val expected = witnesses.map(_.table(write))
        assert(expected.distinct.size == 64)
        check(expected, observed)
      }
    }
    compare(SequentialEquivalence.runLean(report, drives))
    compare(SequentialEquivalence.runVerilator(report, drives))
  }

  private val write: Row = Seq(0, 1)
  private val expected = witnesses.map(_.table(write))

  test("two individually possible rows cannot resample a held register") {
    val good: Trace = Seq(Seq(0, 1, 0, 1, 0, 1, 0, 1), Seq(0, 1, 0, 1, 1, 1, 1, 1))
    val reselected: Trace = Seq(good.head, Seq(1, 1, 1, 1, 1, 1, 1, 1))
    assert(permitted(expected, good))
    assert(reselected.indices.forall(i => expected.exists(_(i) == reselected(i))))
    assert(!permitted(expected, reselected))
    assert(!permitted(Nil, good))
    val extra = intercept[IllegalArgumentException](check(expected, expected :+ reselected))
    assert(extra.getMessage.contains("impossible trace"))
  }

  test("reject an empty domain, correlated choices, missing runs and swapped witnesses") {
    def reject(reference: Seq[Trace], result: Seq[Trace], reason: String): Unit = {
      val error = intercept[IllegalArgumentException](check(reference, result))
      assert(error.getMessage.contains(reason), error.getMessage)
    }
    reject(Nil, Nil, "empty witness domain")
    reject(expected, Nil, "empty observed relation")
    val shared = witnesses.map(w => w.copy(d1 = w.d0).table(write))
    assert(shared.distinct.size == 16)
    reject(expected, shared, "missing trace")
    reject(expected, expected :+ expected.head, "wrong witness count")
    reject(expected, expected.reverse, "wrong trace for witness")
  }
}

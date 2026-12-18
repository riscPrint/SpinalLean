package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

import scala.sys.process._

/** IR8: `SInt literal << UInt`.
  *
  * The SpinalHDL Verilog printer sign-extends the left operand with a bit select of that operand.
  * For a literal, this prints a bit select of a literal, which Verilog does not allow. These tests
  * keep three facts apart:
  *  1. what SpinalHDL prints when no Lean backend runs,
  *  2. what three independent Verilog front ends say about those bytes,
  *  3. that the Lean backend refuses the design before it writes Lean or RTL. */
class ShiftSpec extends AnyFunSuite {
  import ShiftSpec.Verdict

  private def line(implicit l: sourcecode.Line): Int = l.value

  /** The design from the refusal row. The result is 8 + 7 = 15 bits wide. */
  private class LiteralShift extends Component {
    val i = in UInt (3 bits); val q = out SInt (15 bits)
    q := S(-5, 8 bits) << i; val at = line
  }

  /** Left operands that are expressions but not literals. Each one must reach the RTL as valid Verilog. */
  private class ExpressionShifts extends Component {
    val a, b = in SInt (4 bits); val i = in UInt (2 bits)
    val sum, negated = out SInt (7 bits); val widened = out SInt (8 bits) // 4 + 3 and 5 + 3 bits
    sum := (a + b) << i; negated := (-a) << i; widened := (a.resize(5) ^ S(-3, 5 bits)) << i
  }

  /** The documented workaround: the same literal through a named signal. */
  private class HeldShift extends Component {
    val i = in UInt (3 bits); val q = out SInt (15 bits)
    val held = SInt(8 bits); held := S(-5, 8 bits)
    q := held << i
  }

  /** Raw bits of -5 at 15 bits (0x7ffb) shifted left by i, truncated to 15 bits. Hand calculated. */
  private val table = Seq("7ffb", "7ff6", "7fec", "7fd8", "7fb0", "7f60", "7ec0", "7d80")

  /** A bit select or part select applied directly to a sized Verilog literal, for example `8'hfb[7]`. */
  private val literalSelect = """\d+'[sS]?[bBoOdDhH][0-9a-fA-F_xXzZ?]+\[""".r

  /** Independent front ends. None of them shares code with SpinalHDL or with the Lean backend. */
  private def frontEnds(rtl: File, top: String): Seq[Verdict] = {
    val dir = rtl.getAbsoluteFile.getParentFile
    def run(tool: String, cmd: String*): Verdict = {
      val out = new StringBuilder
      val code = Process(cmd, dir).!(ProcessLogger(l => out ++= l + "\n", l => out ++= l + "\n"))
      Verdict(tool, code, out.result())
    }
    Seq(
      run("verilator", "verilator", "--lint-only", "-Wno-fatal", "--top-module", top, rtl.getName),
      run("iverilog", "iverilog", "-g2005", "-s", top, "-o", "/dev/null", rtl.getName),
      run("yosys", "yosys", "-q", "-p", s"read_verilog ${rtl.getName}"))
  }

  /** The 1-based lines of `text` that apply a select to a literal. */
  private def selectLines(text: String): Seq[Int] =
    text.linesIterator.zipWithIndex.collect { case (l, n) if literalSelect.findFirstIn(l).nonEmpty => n + 1 }.toList

  /** Accepts RTL only if every front end exits with status zero. */
  private def accepted(vs: Seq[Verdict]): Boolean = vs.forall(_.code == 0)

  private def verilogOnly(name: String)(gen: => Component): File = {
    val report = TestRun.config(name).generateVerilog(gen)
    val files = report.generatedSourcesPaths.toSeq.map(new File(_))
    assert(files.size == 1 && files.head.getName == report.toplevelName + ".v", files)
    files.head
  }

  test("SpinalHDL prints a bit select of a literal and three front ends reject the file at that line") {
    // Compiler behavior: plain SpinalHDL, no Lean backend involved.
    val rtl = verilogOnly("ir8-literal-verilog")(new LiteralShift)
    val text = TestRun.text(rtl)
    val expression = "({{7{8'hfb[7]}},8'hfb} <<< i)"
    assert(text.contains(expression), text)
    val bad = selectLines(text)
    assert(bad.size == 1, text)
    info(s"SpinalHDL wrote ${rtl.getName} without an error. Line ${bad.head}: ${text.linesIterator.drop(bad.head - 1).next().trim}")

    // Tool diagnostics: each front end must fail, and only at the line with the literal select.
    val vs = frontEnds(rtl, rtl.getName.stripSuffix(".v"))
    assert(vs.size == 3)
    for (v <- vs) {
      assert(v.code != 0, s"${v.tool} accepted malformed RTL\n${v.log}")
      assert(v.lines(rtl) == Set(bad.head), s"${v.tool} reported other lines\n${v.log}")
      assert(v.log.toLowerCase.contains("syntax error"), s"${v.tool} failed for another reason\n${v.log}")
      info(s"${v.tool} exit ${v.code}: ${v.log.linesIterator.find(_.contains(rtl.getName)).getOrElse("").trim}")
    }
    assert(!accepted(vs))
  }

  test("the backend refuses the literal shift and writes only the diagnostic manifest") {
    val c = TestRun.config("ir8-literal-refused")
    var elaborations = 0
    var at = -1
    val e = intercept[UnsupportedDesignException](c.generateLeanWithVerilog {
      elaborations += 1; val d = new LiteralShift; at = d.at; d })
    assert(elaborations == 1)
    assert(at > 0)
    assert(e.problems.size == 1, e.getMessage)
    val p = e.problems.head
    assert(p.construct == "illegal Verilog", e.getMessage)
    assert(p.detail.contains("SInt literal << UInt"), p.detail)
    assert(p.source.exists(f => f.file == "ShiftSpec.scala" && f.line == at), s"$p is not at line $at")

    val files = new File(c.targetDirectory).list().toSeq
    assert(files.size == 1 && files.head.endsWith(".spinallean.json"), files)
    val json = ujson.read(TestRun.text(new File(c.targetDirectory, files.head)))
    assert(json("status").str == "UNSUPPORTED")
    assert(json("unsupported").arr.map(_("construct").str) == Seq("illegal Verilog"))
    info(s"refused at ShiftSpec.scala:$at: ${p.detail}")
  }

  test("a held literal gives valid RTL, and Lean and Verilator match the hand table") {
    val plain = verilogOnly("ir8-held-verilog")(new HeldShift)
    val plainText = TestRun.text(plain)
    assert(selectLines(plainText).isEmpty, plainText)
    assert(plainText.contains("held[7]"), plainText)
    val vs = frontEnds(plain, plain.getName.stripSuffix(".v"))
    assert(accepted(vs), vs.map(v => s"${v.tool}: ${v.log}").mkString("\n"))

    val report = TestRun.config("ir8-held").generateLeanWithVerilog(new HeldShift)
    assert(TestRun.text(report.rtl) == plainText) // the paired run prints the same bytes
    val m = report.design.top.module
    assert(m.inputs.map(p => p.rtl -> p.tpe.width) == Seq("i" -> 3))
    assert(m.outputs.map(p => p.rtl -> p.tpe.width) == Seq("q" -> 15))
    val vectors = (0 until 8).map(n => Seq(BigInt(n)))
    def hex(rows: Seq[Seq[BigInt]]) = { assert(rows.forall(_.size == 1)); rows.map(_.head.toString(16)) }
    assert(hex(Equivalence.runLean(report, vectors)) == table)
    assert(hex(Equivalence.runVerilator(report, vectors)) == table)
  }

  test("expression left operands give valid RTL, and Lean matches Verilator") {
    val plain = verilogOnly("ir8-expressions-verilog")(new ExpressionShifts)
    val plainText = TestRun.text(plain)
    assert(selectLines(plainText).isEmpty, plainText)
    val vs = frontEnds(plain, plain.getName.stripSuffix(".v"))
    assert(accepted(vs), vs.map(v => s"${v.tool}: ${v.log}").mkString("\n"))

    val report = TestRun.config("ir8-expressions").generateLeanWithVerilog(new ExpressionShifts)
    assert(TestRun.text(report.rtl) == plainText)
    assert(report.design.top.module.inputs.map(_.tpe.width).sum == 10) // exhaustive: 1024 vectors
    assert(Equivalence.check(report, seed = 8).isEmpty)
    info(plainText.linesIterator.filter(_.contains("<<<")).map(_.trim).mkString(" | "))
  }

  test("fault: the validity check rejects the held RTL after the literal is put back into the select") {
    // The fault "accept malformed RTL". Start from bytes that all three tools accept and reintroduce
    // only the literal select that SpinalHDL prints for the refused design.
    val good = verilogOnly("ir8-fault")(new HeldShift)
    val text = TestRun.text(good)
    val held = "({{7{held[7]}},held} <<< i)"
    assert(text.contains(held) && text.indexOf(held) == text.lastIndexOf(held), text)
    val top = good.getName.stripSuffix(".v")
    assert(accepted(frontEnds(good, top)))

    val mutant = new File(good.getParentFile, "Mutant.v")
    Equivalence.write(mutant, text.replace(held, "({{7{8'hfb[7]}},8'hfb} <<< i)"))
    val mutantText = TestRun.text(mutant)
    val bad = selectLines(mutantText)
    assert(bad.size == 1)
    val vs = frontEnds(mutant, top)
    assert(!accepted(vs))
    for (v <- vs) {
      assert(v.code != 0 && v.lines(mutant) == Set(bad.head), s"${v.tool}\n${v.log}")
      assert(v.log.toLowerCase.contains("syntax error"), s"${v.tool} failed for another reason\n${v.log}")
    }
    // A check that trusts a successful SpinalHDL run would accept these bytes. The front ends do not.
    info(s"mutant line ${bad.head} rejected by ${vs.map(v => s"${v.tool} (${v.code})").mkString(", ")}")
  }
}

object ShiftSpec {
  final case class Verdict(tool: String, code: Int, log: String) {
    /** Line numbers that the tool reported for this file. */
    def lines(file: File): Set[Int] =
      ("""\Q""" + file.getName + """\E:(\d+)""").r.findAllMatchIn(log).map(_.group(1).toInt).toSet
  }
}

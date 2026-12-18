package spinallean

import java.io.File

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

/** IR9. A SpinalHDL `switch` takes the first arm whose key matches. Masked keys can overlap, and SpinalHDL
  * does not check that. Without a default, its Verilog printer drops the label of an arm that does not
  * assign the signal of that process. The oracles below are hand tables, independent of both printers. */
class SwitchSpec extends AnyFunSuite {
  private def line(implicit l: sourcecode.Line): Int = l.value

  // Arm 0 does not assign q. For op = 11x the source keeps q = a. A casez without the 1?? label assigns b.
  private var omittedAt = 0
  private class OmittedLabel extends Component {
    val op = in Bits (3 bits)
    val a, b = in Bits (2 bits)
    val q, other = out Bits (2 bits)
    q := a; other := 0
    omittedAt = line; switch(op) { is(M"1--") { other := 1 }; is(M"-1-") { q := b } }
  }

  // The same arms plus a signal key. SpinalHDL then prints an if chain that keeps every arm.
  private var signalAt = 0
  private class SignalKey extends Component {
    val op, k = in Bits (3 bits)
    val a, b = in Bits (2 bits)
    val q, other = out Bits (2 bits)
    q := a; other := 0
    signalAt = line; switch(op) { is(M"1--") { other := 1 }; is(M"-1-") { q := b }; is(k) { other := 2 } }
  }

  // A literal key repeated in a later arm. SpinalHDL itself rejects this design.
  private class RepeatedKey extends Component {
    val op = in Bits (3 bits)
    val q = out Bits (2 bits)
    q := 0
    switch(op) { is(B"110") { q := 1 }; is(B"110") { q := 2 } }
  }

  private class Ordered extends Component {
    val op, sel = in Bits (3 bits)
    val first, r, t = out Bits (2 bits)
    // Overlapping keys and no default. Every arm assigns `first`, so the casez keeps all labels in order.
    first := 0
    switch(op) { is(M"1--") { first := 1 }; is(M"-1-") { first := 2 }; is(M"--1") { first := 3 } }
    // Disjoint keys and no default. `r` skips arm 1 and `t` skips arm 0, so each casez omits one label.
    r := 0; t := 0
    switch(sel) { is(M"1--") { r := 1 }; is(M"01-") { t := 2 }; is(B"001") { r := 3; t := 3 } }
  }

  /** Hand tables, indexed by the 3-bit key. */
  private val firstTable = Seq(0, 3, 2, 2, 1, 1, 1, 1)
  private val rTable = Seq(0, 3, 0, 0, 1, 1, 1, 1)
  private val tTable = Seq(0, 3, 2, 2, 0, 0, 0, 0)
  /** For OmittedLabel and SignalKey: q by the first matching arm in the source, with a = 1 and b = 2. */
  private val qSource = Seq(1, 1, 2, 2, 1, 1, 1, 1)
  private val bigs = (0 until 8).map(BigInt(_))

  /** The `always` block that assigns `signal`, from plain SpinalHDL Verilog. */
  private def process(rtl: String, signal: String): String = {
    val blocks = rtl.split("\n  always ").toSeq.tail.map(_.split("\n  end\n").head)
    val found = blocks.filter(_.contains(s"\n    $signal = ")).filter(!_.contains("posedge"))
    assert(found.size == 1, s"no single process assigns $signal in\n$rtl")
    found.head
  }
  private def labels(block: String): Seq[String] = "3'b[01?]{3}".r.findAllIn(block).toList

  /** Runs plain SpinalHDL Verilog in Verilator. All ports are at most 64 bits. */
  private def verilate(rtl: File, top: String, inputs: Seq[String], outputs: Seq[String], vs: Seq[Seq[BigInt]]): Seq[Map[String, BigInt]] = {
    val dir = rtl.getAbsoluteFile.getParentFile
    Equivalence.write(new File(dir, "main.cpp"),
      s"""#include "V$top.h"
         |#include <cstdio>
         |#include <fstream>
         |int main(int, char** argv) {
         |  V$top t; std::ifstream f(argv[1]); unsigned long long v;
         |  while (f >> v) {
         |    ${inputs.map(p => s"t.$p = v;").mkString(" f >> v; ")}
         |    t.eval();
         |    ${outputs.map(p => s"""printf("%llx ", (unsigned long long)t.$p);""").mkString(" ")}
         |    printf("\\n");
         |  }
         |}
         |""".stripMargin)
    Equivalence.write(new File(dir, "vectors.txt"), vs.map(_.mkString(" ")).mkString("", "\n", "\n"))
    Equivalence.run(Seq("verilator", "--cc", "--exe", "--build", "-j", "2", "-Wno-fatal", "-Wno-lint", "-Wno-style", "-O0",
      "--Mdir", "obj", "--top-module", top, rtl.getName, "main.cpp"), dir)
    val rows = Equivalence.parse(Equivalence.run(Seq(s"${dir.getPath}/obj/V$top", "vectors.txt"), dir), 16)
    assert(rows.size == vs.size && rows.forall(_.size == outputs.size))
    rows.map(r => outputs.zip(r).toMap)
  }

  /** Plain SpinalHDL Verilog, without the Lean phases, in its own directory. */
  private def plainVerilog(name: String)(gen: => Component): (File, String, String) = {
    val spinal = SpinalConfig(targetDirectory = TestRun.config(name).targetDirectory).generateVerilog(gen)
    val rtl = new File(spinal.globalData.config.targetDirectory, spinal.toplevelName + ".v")
    assert(rtl.isFile, rtl)
    (rtl, spinal.toplevelName, TestRun.text(rtl))
  }

  /** The emitter must stop at the switch, write only a refusal manifest and elaborate once. */
  private def refuses(name: String, at: => Int)(gen: => Component): Unsupported = {
    val c = TestRun.config(name)
    var elaborations = 0
    val e = intercept[UnsupportedDesignException](c.generateLeanWithVerilog { elaborations += 1; gen })
    assert(elaborations == 1)
    assert(e.problems.map(_.construct) == Seq("overlapping switch keys"), e.getMessage)
    val p = e.problems.head
    assert(p.source.exists(f => f.file == "SwitchSpec.scala" && f.line == at), s"$p is not at line $at")
    val files = new File(c.targetDirectory).list().toSeq
    assert(files.size == 1 && files.head.endsWith(".spinallean.json"), files)
    val json = ujson.read(TestRun.text(new File(c.targetDirectory, files.head)))
    assert(json("status").str == "UNSUPPORTED")
    assert(json("unsupported").arr.map(_("construct").str).toSeq == Seq("overlapping switch keys"))
    p
  }

  test("masked overlap without default: the casez loses the first matching arm and the emitter refuses") {
    val (rtl, top, text) = plainVerilog("ir9-omitted-rtl")(new OmittedLabel)
    assert(labels(process(text, "q")) == Seq("3'b?1?"))
    assert(labels(process(text, "other")) == Seq("3'b1??"))
    val vs = bigs.map(op => Seq(op, BigInt(1), BigInt(2)))
    val got = verilate(rtl, top, Seq("op", "a", "b"), Seq("q", "other"), vs)
    assert(got.map(_("other")) == Seq(0, 0, 0, 0, 1, 1, 1, 1).map(BigInt(_)))
    val diverges = bigs.filter(op => got(op.toInt)("q") != qSource(op.toInt))
    assert(diverges == Seq(BigInt(6), BigInt(7)))
    assert(diverges.forall(op => got(op.toInt)("q") == 2))
    info(s"RTL q for op = ${bigs.map(op => got(op.toInt)("q")).mkString(",")}; source q = ${qSource.mkString(",")}")
    val p = refuses("ir9-omitted-lean", omittedAt)(new OmittedLabel)
    info(s"refusal: $p")
  }

  test("masked overlap without default in an if chain: the RTL keeps the first arm, the emitter still refuses") {
    val (rtl, top, text) = plainVerilog("ir9-signal-rtl")(new SignalKey)
    assert(!text.contains("casez"))
    // The first arm stays in the chain for q, with an empty body.
    assert(process(text, "q").contains("if((((op & 3'b100) == 3'b100))) begin\n    end else if((((op & 3'b010) == 3'b010))) begin"))
    val vs = for (op <- bigs; k <- bigs) yield Seq(op, k, BigInt(1), BigInt(2))
    val got = verilate(rtl, top, Seq("op", "k", "a", "b"), Seq("q", "other"), vs)
    for ((v, o) <- vs.zip(got)) {
      val op = v(0).toInt
      assert(o("q") == qSource(op), v)
      assert(o("other") == (if (op >= 4) 1 else if ((op & 2) != 0) 0 else if (v(1) == v(0)) 2 else 0), v)
    }
    val p = refuses("ir9-signal-lean", signalAt)(new SignalKey)
    info(s"refusal although the RTL matches the source: $p")
  }

  test("a repeated literal key is invalid SpinalHDL and stops before the Lean phases") {
    val c = TestRun.config("ir9-repeated")
    val e = intercept[Throwable](c.generateLeanWithVerilog(new RepeatedKey))
    val files = Option(new File(c.targetDirectory).list()).toSeq.flatten
    // Not a refusal: SpinalHDL stops in its own checks, so the directory stays empty.
    assert(files.isEmpty, files)
    val lines = e.getMessage.linesIterator.map(_.trim).toList
    val at = lines.indexWhere(_.startsWith("UNREACHABLE IS STATEMENT"))
    assert(e.isInstanceOf[SpinalExit] && at >= 0, e.getMessage)
    // SpinalHDL 1.15.0 prints `???` here: the element carries no Scala location.
    info(s"${e.getClass.getName}: ${lines.drop(at).filter(_.nonEmpty).take(2).mkString(" ")}")
  }

  test("first matching arm wins for overlapping keys, disjoint keys tolerate omitted labels, and a dropped first arm fails") {
    val report = SpinalLean.generate(TestRun.config("ir9-ordered"))(new Ordered)
    val m = report.design.top.module
    assert(m.inputs.map(p => p.rtl -> p.tpe.width) == Seq("op" -> 3, "sel" -> 3))
    assert(m.outputs.map(p => p.rtl -> p.tpe.width) == Seq("first" -> 2, "r" -> 2, "t" -> 2))

    // The emitted Verilog keeps the overlapping labels in source order and omits one disjoint label per signal.
    val rtlText = TestRun.text(report.rtl)
    assert(labels(process(rtlText, "first")) == Seq("3'b1??", "3'b?1?", "3'b??1"))
    assert(labels(process(rtlText, "r")) == Seq("3'b1??", "3'b001"))
    assert(labels(process(rtlText, "t")) == Seq("3'b01?", "3'b001"))

    // The emitted Lean tests the arms of `first` in source order.
    val lean = TestRun.text(report.lean)
    val arms = Seq(4, 2, 1).map(k => s"if ((op &&& 0x$k#3) == 0x$k#3) then")
    assert(arms.forall(a => lean.indexOf(a) >= 0 && lean.indexOf(a) == lean.lastIndexOf(a)), lean)
    assert(arms.map(lean.indexOf(_)) == arms.map(lean.indexOf(_)).sorted)

    val vs = for (op <- bigs; sel <- bigs) yield Seq(op, sel)
    val oracle = vs.map { case Seq(op, sel) =>
      Map("first" -> firstTable(op.toInt), "r" -> rTable(sel.toInt), "t" -> tTable(sel.toInt)).map { case (k, v) => k -> BigInt(v) }
    }
    def results(rows: Seq[Seq[BigInt]]) = {
      assert(rows.size == vs.size && rows.forall(_.size == m.outputs.size))
      rows.map(r => m.outputs.map(_.rtl).zip(r).toMap)
    }
    val leanOut = results(Equivalence.runLean(report, vs))
    val rtlOut = results(Equivalence.runVerilator(report, vs))
    assert(leanOut == oracle)
    assert(rtlOut == oracle)

    // Fault: drop the first matching arm of `first`. A separate model, so the paired artifacts stay intact.
    val mutant = new File(report.lean.getParentFile, "DropFirstArm.lean")
    Equivalence.write(mutant, lean.replace(arms.head, "if false then"))
    val faulty = results(Equivalence.runLean(report.copy(lean = mutant), vs))
    val lost = Map(4 -> 0, 5 -> 3, 6 -> 2, 7 -> 2)
    val expected = vs.zip(oracle).map { case (Seq(op, _), o) =>
      lost.get(op.toInt).fold(o)(v => o.updated("first", BigInt(v)))
    }
    assert(faulty == expected)
    val changed = vs.indices.filter(n => faulty(n) != rtlOut(n))
    assert(changed.size == 32 && changed.forall(n => vs(n).head >= 4 && faulty(n).filter(kv => rtlOut(n)(kv._1) != kv._2).keySet == Set("first")))
    info(s"first for op = 4..7: Lean and RTL ${(4 to 7).map(firstTable).mkString(",")}, mutant ${(4 to 7).map(lost).mkString(",")}")
  }
}

package spinallean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Files

import spinal.core._

import scala.concurrent.{Await, ExecutionContext, Future}
import scala.concurrent.duration.Duration
import scala.util.Random

/** Runs the generated Lean model and the emitted Verilog over several clock edges.
  *
  * Both sides start in the same arbitrary state. Each cycle compares the outputs just before the
  * edge and every register just after it. */
object SequentialEquivalence {
  /** `lean` and `rtl` are paths from the state and from the top module. */
  final case class Reg(lean: String, rtl: String, tpe: HwType)
  final case class Trace(state: Seq[BigInt], inputs: Seq[Seq[BigInt]])
  final case class Mismatch(trace: Trace, cycle: Int, signal: String, lean: BigInt, rtl: BigInt)

  def registers(m: LeanModule, lean: String = "", rtl: String = ""): Seq[Reg] =
    m.registers.map(r => Reg(lean + r.lean, rtl + r.rtl, r.tpe)) ++
      m.stateful.flatMap(i => registers(i.module, s"$lean${i.lean}.", s"$rtl${i.rtl}."))

  /** Every state and input once if they need at most `exhaustiveBits` bits, and seeded traces. */
  def traces(m: LeanModule, seed: Long, count: Int = 100, length: Int = 20, exhaustiveBits: Int = 12): Seq[Trace] = {
    val (state, inputs) = (registers(m).map(_.tpe.width), m.inputs.map(_.tpe.width))
    val all = state ++ inputs
    val single = if (all.sum > exhaustiveBits) Nil else (0 until (1 << all.sum)).map { n =>
      val vs = all.scanLeft(0)(_ + _).zip(all).map { case (at, w) => BigInt((n >> at) & ((1 << w) - 1)) }
      Trace(vs.take(state.size), Seq(vs.drop(state.size)))
    }
    val rnd = new Random(seed)
    def values(ws: Seq[Int]) = ws.map(Equivalence.value(rnd, _))
    single ++ Seq.fill(count)(Trace(values(state), Seq.fill(length)(values(inputs))))
  }

  private def file(ts: Seq[Trace], radix: Int): String = {
    def line(kind: String, vs: Seq[BigInt]) = (kind +: vs.map(_.toString(radix))).mkString("", " ", "\n")
    ts.map(t => line("S", t.state) + t.inputs.map(line("I", _)).mkString).mkString
  }

  def runLean(report: LeanReport[_ <: Component], ts: Seq[Trace]): Seq[Seq[BigInt]] = {
    val dir = report.lean.getAbsoluteFile.getParentFile
    val m = report.design.top.module
    import Equivalence.read
    val totalCycles = ts.map(_.inputs.size).sum
    val stateWidths = registers(m).map(_.tpe.width).mkString("[", ", ", "]")
    val inputWidths = m.inputs.map(_.tpe.width).mkString("[", ", ", "]")
    val position = registers(m).map(_.lean).zipWithIndex.toMap
    def state(m: LeanModule, at: String): String =
      (m.registers.map(r => s"${r.lean} := ${read(r.tpe, position(at + r.lean))}") ++
        m.stateful.map(i => s"${i.lean} := ${state(i.module, s"$at${i.lean}.")}")).mkString("{ ", ", ", " }")
    val shown = m.outputs.map(p => s"r.out.${p.lean}") ++ registers(m).map(r => s"r.next.${r.lean}")
    val outFile = new File(dir, "lean-trace-out.txt")
    Files.deleteIfExists(outFile.toPath)
    val traceFile = Equivalence.driver(report, "Trace",
      s"""section TraceRunner
         |open ${m.namespace}
         |private def traceState (a : Vector Nat ${position.size}) : State := ${state(m, "")}
         |private def traceInputs (${if (m.inputs.isEmpty) "_a" else "a"} : Vector Nat ${m.inputs.size}) : Inputs := ${m.inputs.zipWithIndex.map { case (p, n) => s"${p.lean} := ${read(p.tpe, n)}" }.mkString("{ ", ", ", " }")}
         |def main (args : List String) : IO Unit := do
         |  let [src, dest] := args | throw (IO.userError "expected two paths")
         |  let mut current : Option State := none
         |  let mut states := 0
         |  let mut out := #[]
         |  for line in (← IO.FS.lines src) do
         |    match line.splitOn " " with
         |    | "S" :: words =>
         |      states := states + 1
         |      current := some (traceState (← readRow ${position.size} $stateWidths words))
         |    | "I" :: words =>
         |      let some s := current | throw (IO.userError "input before initial state")
         |      let a ← readRow ${m.inputs.size} $inputWidths words
         |      let r := ${m.namespace}.step s (traceInputs a)
         |      current := some r.next
         |      out := out.push (" ".intercalate [${shown.map(x => s"toString $x.toNat").mkString(", ")}])
         |    | _ => throw (IO.userError "invalid trace tag")
         |  if states != ${ts.size} then throw (IO.userError "wrong initial state count")
         |  if out.size != $totalCycles then throw (IO.userError "wrong cycle count")
         |  IO.FS.writeFile dest ("\\n".intercalate out.toList ++ "\\n")
         |end TraceRunner
         |""".stripMargin)
    val tracesFile = new File(dir, "traces.txt")
    Equivalence.write(tracesFile, file(ts, 10))
    LeanWorkerPool.run(traceFile, tracesFile, outFile, totalCycles, Some(report.lean))
    Equivalence.parse(new String(Files.readAllBytes(outFile.toPath), UTF_8), 10)
  }

  def runVerilator(report: LeanReport[_ <: Component], ts: Seq[Trace]): Seq[Seq[BigInt]] = {
    val dir = report.rtl.getAbsoluteFile.getParentFile
    val m = report.design.top.module
    val top = report.spinal.toplevelName
    val clock = s"t->${m.clock.get}"
    def set(target: String, t: HwType) =
      if (t.width <= 64) s"f >> w; $target = strtoull(w.c_str(), 0, 16);"
      else s"f >> w; for (int i = 0; i < ${(t.width + 31) / 32}; i++) $target[i] = word(w, i);"
    def get(source: String, t: HwType) =
      if (t.width <= 64) s"""printf("%llx ", (unsigned long long)$source);"""
      else s"""for (int i = ${(t.width + 31) / 32 - 1}; i >= 0; i--) printf("%08x", $source[i]); printf(" ");"""
    val regs = registers(m).map(r => s"""at("TOP.$top.${r.rtl}")""")
    Equivalence.write(new File(dir, "trace.cpp"),
      s"""#include "V$top.h"
         |#include "verilated_vpi.h"
         |#include <fstream>
         |#include <memory>
         |#include <string>
         |#include <cstdio>
         |static unsigned word(const std::string& s, int i) {
         |  int hi = (int)s.size() - 8 * i; if (hi <= 0) return 0;
         |  int lo = hi > 8 ? hi - 8 : 0; return strtoul(s.substr(lo, hi - lo).c_str(), 0, 16);
         |}
         |static vpiHandle at(const char* name) {
         |  vpiHandle h = vpi_handle_by_name(const_cast<PLI_BYTE8*>(name), nullptr);
         |  if (!h) { fprintf(stderr, "no register %s\\n", name); exit(2); }
         |  return h;
         |}
         |static void put(vpiHandle h, std::string w) {
         |  s_vpi_value v; v.format = vpiHexStrVal; v.value.str = &w[0];
         |  vpi_put_value(h, &v, nullptr, vpiNoDelay); vpi_release_handle(h);
         |}
         |static void show(vpiHandle h) {
         |  s_vpi_value v; v.format = vpiHexStrVal; vpi_get_value(h, &v); printf("%s ", v.value.str); vpi_release_handle(h);
         |}
         |int main(int, char** argv) {
         |  std::unique_ptr<V$top> t; std::ifstream f(argv[1]); std::string kind, w;
         |  while (f >> kind) {
         |    if (kind == "S") { // a new model, so its first evaluation settles the logic for this state
         |      t.reset(); t.reset(new V$top); $clock = 0;
         |      ${regs.map(h => s"f >> w; put($h, w);").mkString("\n      ")}
         |      continue;
         |    }
         |    ${m.inputs.map(p => set(s"t->${p.rtl}", p.tpe)).mkString("\n    ")}
         |    t->eval();
         |    ${m.outputs.map(p => get(s"t->${p.rtl}", p.tpe)).mkString("\n    ")}
         |    $clock = 1; t->eval();
         |    ${regs.map(h => s"show($h);").mkString("\n    ")}
         |    $clock = 0; t->eval();
         |    printf("\\n");
         |  }
         |}
         |""".stripMargin)
    Equivalence.write(new File(dir, "traces.hex"), file(ts, 16))
    Equivalence.buildVerilator("obj-trace", top, Seq("--vpi", "--public-flat-rw"), report.rtl.getName, "trace.cpp", dir)
    Equivalence.parse(Equivalence.run(Seq(s"${dir.getPath}/obj-trace/V$top", "traces.hex"), dir), 16)
  }

  def check(report: LeanReport[_ <: Component], seed: Long): Seq[Mismatch] = {
    val m = report.design.top.module
    val ts = traces(m, seed)
    implicit val ec: ExecutionContext = ExecutionContext.global
    val leanF = Future(runLean(report, ts))
    val rtlF = Future(runVerilator(report, ts))
    val (lean, rtl) = (Await.result(leanF, Duration.Inf), Await.result(rtlF, Duration.Inf))
    val cycles = for (t <- ts; n <- t.inputs.indices) yield (t, n)
    val names = m.outputs.map(_.rtl) ++ registers(m).map("next " + _.rtl)
    require(lean.size == cycles.size && rtl.size == cycles.size, s"expected ${cycles.size} cycles, got Lean ${lean.size} and RTL ${rtl.size}")
    require((lean ++ rtl).forall(_.size == names.size), "a cycle has missing values")
    for ((((t, n), l), r) <- cycles.zip(lean).zip(rtl); ((name, x), y) <- names.zip(l).zip(r) if x != y) yield Mismatch(t, n, name, x, y)
  }
}

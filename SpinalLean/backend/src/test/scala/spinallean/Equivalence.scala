package spinallean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.{Files, StandardCopyOption}

import spinal.core._

import scala.concurrent.{Await, ExecutionContext, Future}
import scala.concurrent.duration.Duration
import scala.sys.process._
import scala.util.Random

/** Runs the generated Lean model and the emitted Verilog on the same input vectors.
  *
  * Both sides come from the files of one [[LeanReport]]. Nothing is elaborated again. */
object Equivalence {
  final case class Mismatch(inputs: Map[String, BigInt], output: String, lean: BigInt, rtl: BigInt)

  /** All input values when they need at most `exhaustiveBits` bits, otherwise corner and seeded random values. */
  def vectors(ports: Seq[Port], seed: Long, random: Int = 400, exhaustiveBits: Int = 14): Seq[Seq[BigInt]] = {
    val widths = ports.map(_.tpe.width)
    if (widths.sum <= exhaustiveBits) {
      (0 until (1 << widths.sum)).map { n =>
        widths.foldLeft((n, Seq[BigInt]())) { case ((rest, acc), w) => (rest >> w, acc :+ BigInt(rest & ((1 << w) - 1))) }._2
      }
    } else {
      val rnd = new Random(seed)
      Seq.fill(random)(widths.map(value(rnd, _)))
    }
  }

  /** A corner value or a random value. */
  private[spinallean] def value(rnd: Random, w: Int): BigInt = {
    val all = (BigInt(1) << w) - 1
    rnd.nextInt(6) match {
      case 0 => BigInt(rnd.nextInt(4)) & all
      case 1 => all - (BigInt(rnd.nextInt(4)) & all)
      case 2 => (BigInt(1) << rnd.nextInt(w)) & all
      case 3 => ((BigInt(1) << rnd.nextInt(w)) - 1) & all
      case _ => BigInt(w, rnd)
    }
  }

  private[spinallean] lazy val verilatorJobs: Int =
    sys.env.get("SPINALLEAN_VERILATOR_JOBS").flatMap(s => scala.util.Try(s.toInt).toOption).filter(_ > 0)
      .getOrElse(math.max(2, math.min(Runtime.getRuntime.availableProcessors(), 4)))

  // Retain the package-private entry point for explicit cache requests and independent probes.
  // No dependency scan can prove closure for arbitrary drivers (e.g. assembler .incbin).
  private[spinallean] final case class VerilatorCache(runtime: File, bins: Option[File])

  private[spinallean] def buildVerilator(mdir: String, top: String, extra: Seq[String], rtlName: String, driverCpp: String, dir: File): Unit = {
    buildVerilatorCached(mdir, top, extra, rtlName, driverCpp, dir, None)
  }

  private[spinallean] def buildVerilatorCached(mdir: String, top: String, extra: Seq[String], rtlName: String,
      driverCpp: String, dir: File, cache: Option[VerilatorCache]): String = {
    // Compile and link in a new tree even on explicit requests. Never read or publish a shared
    // runtime, precompiled header, object or executable. This also isolates interrupted builds.
    val work = Files.createTempDirectory(dir.toPath, ".verilator-").toFile
    def remove(f: File): Unit = {
      if (!Files.isSymbolicLink(f.toPath)) Option(f.listFiles()).toSeq.flatten.foreach(remove)
      Files.delete(f.toPath)
    }
    try {
      val driver = new File(dir, driverCpp).getAbsoluteFile
      val inputs = Seq(new File(dir, rtlName), driver).map(f => f -> Files.readAllBytes(f.toPath))
      val command = Seq("verilator", "--cc", "--exe", "--build", "-j", verilatorJobs.toString) ++ extra ++
        Seq("-Wno-fatal", "-Wno-lint", "-Wno-style", "-O0", "-MAKEFLAGS", "OBJCACHE=",
          "--Mdir", s"${work.getName}/$mdir", "--top-module", top, rtlName, driver.getPath)
      runWithEnv(command, dir, "CCACHE_DISABLE" -> "1")
      inputs.foreach { case (file, before) =>
        require(java.util.Arrays.equals(before, Files.readAllBytes(file.toPath)), s"input changed during Verilator build: $file")
      }
      val exe = new File(work, s"$mdir/V$top")
      require(Files.isRegularFile(exe.toPath, java.nio.file.LinkOption.NOFOLLOW_LINKS) && exe.canExecute && exe.length() > 0,
        s"missing or invalid Verilator executable: $exe")
      Files.createDirectories(new File(dir, mdir).toPath)
      Files.move(exe.toPath, new File(dir, s"$mdir/V$top").toPath,
        StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
      val status = if (cache.isDefined) "bypass" else "cold"
      println(s"Verilator binary $status $top in $dir")
      status
    } finally remove(work)
  }

  private[spinallean] def run(cmd: Seq[String], cwd: File): String = runWithEnv(cmd, cwd)

  private def runWithEnv(cmd: Seq[String], cwd: File, env: (String, String)*): String = {
    // The logger reads stdout and stderr on two threads. StringBuffer appends each complete line atomically.
    val out = new StringBuffer
    val code = Process(cmd, cwd, env: _*).!(ProcessLogger(l => out.append(l + "\n")))
    require(code == 0, s"${cmd.mkString(" ")} failed ($code) in $cwd\n$out")
    out.toString
  }

  private[spinallean] def write(f: File, s: String): Unit = { f.getParentFile.mkdirs(); Files.write(f.toPath, s.getBytes("UTF-8")) }

  /** Compiles the generated Lean file unchanged. */
  def compileLean(report: LeanReport[_ <: Component]): File = {
    val dir = report.lean.getAbsoluteFile.getParentFile
    val olean = new File(dir, report.lean.getName.stripSuffix(".lean") + ".olean")
    LeanWorkerPool.compile(report.lean, olean)
    dir
  }

  /** Compile the unmodified model first. Every simulation driver must import its own model. */
  private[spinallean] def driver(report: LeanReport[_ <: Component], name: String, body: String): File = {
    val dir = compileLean(report)
    val module = report.lean.getName.stripSuffix(".lean")
    val driver = new File(dir, (if (module.equalsIgnoreCase(name)) name + "Driver" else name) + ".lean")
    write(driver,
      s"""import «$module»
         |
         |private def readRow (n : Nat) (widths : List Nat) (words : List String) : IO (Vector Nat n) := do
         |  if words.length != n then throw (IO.userError "wrong column count")
         |  let mut values := #[]
         |  for word in words, width in widths do
         |    let some value := word.toNat? | throw (IO.userError "invalid decimal input")
         |    if value >= 2 ^ width then throw (IO.userError "input exceeds port width")
         |    values := values.push value
         |  if h : values.size = n then return ⟨values, h⟩
         |  throw (IO.userError "wrong width count")
         |
         |""".stripMargin + body)
    driver
  }

  private[spinallean] def read(t: HwType, n: Int): String =
    if (t.spinal == "Bool") s"a[$n] != 0" else s"BitVec.ofNat ${t.width} a[$n]"

  def runLean(report: LeanReport[_ <: Component], vs: Seq[Seq[BigInt]]): Seq[Seq[BigInt]] = {
    val dir = report.lean.getAbsoluteFile.getParentFile
    val m = report.design.top.module
    def show(p: Port) = s"toString o.${p.lean}.toNat"
    val widths = m.inputs.map(_.tpe.width).mkString("[", ", ", "]")
    val outFile = new File(dir, "lean-out.txt")
    Files.deleteIfExists(outFile.toPath)
    val runFile = driver(report, "Run",
      s"""def main (args : List String) : IO Unit := do
         |  let [src, dest] := args | throw (IO.userError "expected two paths")
         |  let mut out := #[]
         |  for line in (← IO.FS.lines src) do
         |    let ${if (m.inputs.isEmpty) "_a" else "a"} ← readRow ${m.inputs.size} $widths (if line.isEmpty then [] else line.splitOn " ")
         |    let o := ${m.namespace}.eval { ${m.inputs.zipWithIndex.map { case (p, n) => s"${p.lean} := ${read(p.tpe, n)}" }.mkString(", ")} }
         |    out := out.push (" ".intercalate [${m.outputs.map(show).mkString(", ")}])
         |  if out.size != ${vs.size} then throw (IO.userError "wrong vector count")
         |  IO.FS.writeFile dest ("\\n".intercalate out.toList ++ "\\n")
         |""".stripMargin)
    val vecFile = new File(dir, "vectors.txt")
    write(vecFile, vs.map(_.mkString(" ")).mkString("", "\n", "\n"))
    LeanWorkerPool.run(runFile, vecFile, outFile, vs.size, Some(report.lean))
    parse(new String(Files.readAllBytes(outFile.toPath), UTF_8), 10)
  }

  def runVerilator(report: LeanReport[_ <: Component], vs: Seq[Seq[BigInt]]): Seq[Seq[BigInt]] = {
    val dir = report.rtl.getAbsoluteFile.getParentFile
    val m = report.design.top.module
    val top = report.spinal.toplevelName
    def set(p: Port) =
      if (p.tpe.width <= 64) s"f >> s; t.${p.rtl} = strtoull(s.c_str(), 0, 16);"
      else s"f >> s; for (int i = 0; i < ${(p.tpe.width + 31) / 32}; i++) t.${p.rtl}[i] = word(s, i);"
    def get(p: Port) =
      if (p.tpe.width <= 64) s"""printf("%llx ", (unsigned long long)t.${p.rtl});"""
      else s"""for (int i = ${(p.tpe.width + 31) / 32 - 1}; i >= 0; i--) printf("%08x", t.${p.rtl}[i]); printf(" ");"""
    write(new File(dir, "main.cpp"),
      s"""#include "V$top.h"
         |#include <fstream>
         |#include <string>
         |#include <cstdio>
         |static unsigned word(const std::string& s, int i) {
         |  int hi = (int)s.size() - 8 * i; if (hi <= 0) return 0;
         |  int lo = hi > 8 ? hi - 8 : 0; return strtoul(s.substr(lo, hi - lo).c_str(), 0, 16);
         |}
         |int main(int, char** argv) {
         |  V$top t; std::ifstream f(argv[1]); std::string s; long n; f >> n;
         |  while (n--) {
         |    ${m.inputs.map(set).mkString("\n    ")}
         |    t.eval();
         |    ${m.outputs.map(get).mkString("\n    ")}
         |    printf("\\n");
         |  }
         |}
         |""".stripMargin)
    write(new File(dir, "vectors.hex"), s"${vs.size}\n" + vs.map(_.map(_.toString(16)).mkString(" ")).mkString("", "\n", "\n"))
    buildVerilator("obj", top, Nil, report.rtl.getName, "main.cpp", dir)
    parse(run(Seq(s"${dir.getPath}/obj/V$top", "vectors.hex"), dir), 16)
  }

  private[spinallean] def parse(out: String, radix: Int): Seq[Seq[BigInt]] =
    out.linesIterator.map(_.trim).filter(_.nonEmpty).map(_.split(" +").map(BigInt(_, radix)).toSeq).toList

  // zip truncates unequal rows, so check the result shape before comparing values.
  private[spinallean] def checkColumns(expected: Int, lean: Seq[Seq[BigInt]], rtl: Seq[Seq[BigInt]]): Unit =
    require((lean.iterator ++ rtl.iterator).forall(_.size == expected), "a vector has missing or extra output values")

  def check(report: LeanReport[_ <: Component], seed: Long): Seq[Mismatch] = {
    val m = report.design.top.module
    val vs = vectors(m.inputs, seed)
    implicit val ec: ExecutionContext = ExecutionContext.global
    val leanF = Future(runLean(report, vs))
    val rtlF = Future(runVerilator(report, vs))
    val (lean, rtl) = (Await.result(leanF, Duration.Inf), Await.result(rtlF, Duration.Inf))
    require(lean.size == vs.size && rtl.size == vs.size, s"expected ${vs.size} results, got Lean ${lean.size} and RTL ${rtl.size}")
    checkColumns(m.outputs.size, lean, rtl)
    for (((v, l), r) <- vs.zip(lean).zip(rtl); ((p, x), y) <- m.outputs.zip(l).zip(r) if x != y)
      yield Mismatch(m.inputs.map(_.rtl).zip(v).toMap, p.rtl, x, y)
  }
}

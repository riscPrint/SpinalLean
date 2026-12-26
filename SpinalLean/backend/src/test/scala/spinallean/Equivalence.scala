package spinallean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.{Files, StandardCopyOption}
import java.security.MessageDigest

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

  private[spinallean] lazy val ccacheMakeFlags: Seq[String] = {
    val disabled = sys.env.get("SPINALLEAN_CCACHE").exists(v => v == "0" || v.equalsIgnoreCase("false"))
    if (disabled) Nil
    else {
      val ok = scala.util.Try(Process(Seq("ccache", "--version")).!(ProcessLogger(_ => ())) == 0).getOrElse(false)
      if (ok) Seq("-MAKEFLAGS", "OBJCACHE=ccache") else Nil
    }
  }

  private[spinallean] def verilatorBuildArgs(mdir: String, top: String, extra: Seq[String], files: Seq[String]): Seq[String] =
    Seq("verilator", "--cc", "--exe", "--build", "-j", verilatorJobs.toString) ++
      extra ++
      Seq("-Wno-fatal", "-Wno-lint", "-Wno-style", "-O0") ++
      ccacheMakeFlags ++
      Seq("--Mdir", mdir, "--top-module", top) ++
      files

  private[spinallean] lazy val fastVerilatorEnabled: Boolean =
    !sys.env.get("SPINALLEAN_FAST_VERILATOR").exists(v => v == "0" || v.equalsIgnoreCase("false"))

  private[spinallean] final case class VerilatorRuntime(
      runtimeKey: String,
      cxx: String,
      isClang: Boolean,
      verilatorRoot: String,
      flags: Seq[String],
      ldFlags: Seq[String],
      libPath: File,
      pchHeader: File,
      pchBinary: File)

  private val runtimeLock = new AnyRef
  @volatile private var cachedRuntime: Option[VerilatorRuntime] = None

  private def sha256Hex(s: String): String =
    MessageDigest.getInstance("SHA-256").digest(s.getBytes(UTF_8)).map("%02x".format(_)).mkString

  private def defaultSharedCacheDir(sub: String): File = {
    val base = sys.env.get("XDG_CACHE_HOME").filter(_.nonEmpty)
      .map(new File(_))
      .getOrElse(new File(System.getProperty("user.home", "."), ".cache"))
    new File(new File(base, "spinallean"), sub)
  }

  private lazy val verilatorBinCacheDir: Option[File] = {
    sys.env.get("SPINALLEAN_VERILATOR_BIN_CACHE").map(_.trim) match {
      case Some(v) if v == "0" || v.equalsIgnoreCase("false") || v.equalsIgnoreCase("off") => None
      case Some(v) if v.nonEmpty => Some(new File(v).getAbsoluteFile)
      case _ => Some(defaultSharedCacheDir("verilator-bins").getAbsoluteFile)
    }
  }

  private lazy val copyCachedBinaries: Boolean =
    sys.env.get("SPINALLEAN_VERILATOR_BIN_COPY").exists(v => v == "1" || v.equalsIgnoreCase("true"))

  private def verilatorBinKey(rt: VerilatorRuntime, top: String, extra: Seq[String], rtlFile: File, driverFile: File): String = {
    val md = MessageDigest.getInstance("SHA-256")
    def feed(s: String): Unit = {
      val b = s.getBytes(UTF_8)
      md.update(b)
      md.update(0.toByte)
    }
    feed("vbin-v1")
    feed(rt.runtimeKey)
    feed(s"${System.getProperty("os.name", "")}-${System.getProperty("os.arch", "")}")
    feed(rt.ldFlags.mkString(" "))
    feed(top)
    feed(extra.mkString("\u0001"))
    md.update(Files.readAllBytes(rtlFile.toPath))
    md.update(0.toByte)
    md.update(Files.readAllBytes(driverFile.toPath))
    md.digest().map("%02x".format(_)).mkString.take(32)
  }

  private def materializeCachedBinary(cachedBin: File, exe: File): Boolean = {
    if (!cachedBin.isFile || cachedBin.length() <= 0) return false
    exe.getParentFile.mkdirs()
    Files.deleteIfExists(exe.toPath)
    if (!copyCachedBinaries && cachedBin.canExecute) {
      try {
        Files.createSymbolicLink(exe.toPath, cachedBin.toPath.toAbsolutePath)
        return true
      } catch {
        case _: Throwable => // Fall back to copy below (e.g. symlink unsupported).
      }
    }
    try {
      Files.copy(cachedBin.toPath, exe.toPath, StandardCopyOption.REPLACE_EXISTING)
      exe.setExecutable(true)
      true
    } catch {
      case _: Throwable =>
        Files.deleteIfExists(exe.toPath)
        false
    }
  }

  private def storeCachedBinary(exe: File, cachedBin: File): Unit = {
    try {
      val shard = cachedBin.getParentFile
      shard.mkdirs()
      val tmp = Files.createTempFile(shard.toPath, s".tmp-${cachedBin.getName}-", ".bin")
      try {
        Files.copy(exe.toPath, tmp, StandardCopyOption.REPLACE_EXISTING)
        tmp.toFile.setReadable(true, false)
        tmp.toFile.setExecutable(true, false)
        try {
          Files.move(tmp, cachedBin.toPath, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
        } catch {
          case _: Throwable =>
            Files.move(tmp, cachedBin.toPath, StandardCopyOption.REPLACE_EXISTING)
        }
      } finally {
        Files.deleteIfExists(tmp)
      }
    } catch {
      case _: Throwable => () // Cache write failure is non-fatal; exe is already built locally.
    }
  }

  private def ensureVerilatorRuntime(cwd: File): VerilatorRuntime = {
    cachedRuntime.foreach(return _)
    runtimeLock.synchronized {
      cachedRuntime.foreach(return _)
      val vroot = run(Seq("verilator", "-getenv", "VERILATOR_ROOT"), cwd).trim
      val vver = run(Seq("verilator", "--version"), cwd).trim
      val isMac = System.getProperty("os.name", "").toLowerCase.contains("mac")
      val cxx = sys.env.get("CXX").filter(_.nonEmpty).getOrElse(if (isMac) "c++" else "g++")
      val cxxVer = run(Seq(cxx, "--version"), cwd).linesIterator.take(2).mkString("\n")
      val isClang = cxxVer.toLowerCase.contains("clang")
      val ldFlags: Seq[String] =
        if (isMac) Seq("-Wl,-U,__Z15vl_time_stamp64v,-U,__Z13sc_time_stampv,-U,_vlog_startup_routines")
        else {
          val ok = scala.util.Try(Process(Seq("ld.lld", "--version")).!(ProcessLogger(_ => ())) == 0).getOrElse(false)
          if (ok) Seq("-fuse-ld=lld") else Nil
        }
      val flags = Seq("-O0", "-pipe", "-std=gnu++17", "-faligned-new", "-Wno-attributes", "-Wno-deprecated-declarations")
      val key = sha256Hex(s"$vver\n$cxxVer\n$vroot\n${flags.mkString(" ")}\nfast-v1").take(16)
      val baseCache = sys.env.get("SPINALLEAN_VERILATOR_CACHE").filter(_.nonEmpty)
        .map(new File(_))
        .getOrElse(defaultSharedCacheDir("verilator-fast"))
      val dir = new File(baseCache, key).getAbsoluteFile
      dir.mkdirs()

      val lib = new File(dir, "libverilated_vpi.a")
      val pchHeader = new File(dir, "vpch.hpp")
      val pchBinary = new File(dir, if (isClang) "vpch.hpp.pch" else "vpch.hpp.gch")
      val inc = Seq(s"-I$vroot/include", s"-I$vroot/include/vltstd")

      if (!lib.isFile || !pchHeader.isFile || !pchBinary.isFile) {
        val buildDir = Files.createTempDirectory(dir.toPath, ".build-").toFile
        try {
          val rtSrcs = Seq("verilated.cpp", "verilated_threads.cpp", "verilated_vpi.cpp")
          val objs = rtSrcs.map { name =>
            val src = new File(s"$vroot/include/$name")
            val obj = new File(buildDir, s"$name.o")
            run(Seq(cxx, "-c") ++ flags ++ inc ++ Seq(src.getPath, "-o", obj.getPath), buildDir)
            obj
          }
          val tmpLib = new File(buildDir, "libverilated_vpi.a")
          run(Seq("ar", "rcs", tmpLib.getPath) ++ objs.map(_.getPath), buildDir)
          val pchContent =
            """#include "verilated.h"
              |#include "verilated_syms.h"
              |#include "verilated_vpi.h"
              |#include <cstdio>
              |#include <cstdlib>
              |#include <fstream>
              |#include <memory>
              |#include <string>
              |#include <utility>
              |""".stripMargin
          val tmpHeader = new File(buildDir, "vpch.hpp")
          write(tmpHeader, pchContent)
          // For GCC, compile against the final header path so timestamps/path match if needed;
          // copy header into place first, then build PCH into temp and atomically rename.
          if (!pchHeader.isFile) {
            Files.move(tmpHeader.toPath, pchHeader.toPath, StandardCopyOption.REPLACE_EXISTING)
          }
          val tmpPch = new File(buildDir, pchBinary.getName)
          run(Seq(cxx, "-x", "c++-header") ++ flags ++ inc ++ Seq(pchHeader.getPath, "-o", tmpPch.getPath), buildDir)
          Files.move(tmpLib.toPath, lib.toPath, StandardCopyOption.REPLACE_EXISTING)
          Files.move(tmpPch.toPath, pchBinary.toPath, StandardCopyOption.REPLACE_EXISTING)
        } finally {
          def rm(f: File): Unit = { Option(f.listFiles).toSeq.flatten.foreach(rm); f.delete() }
          rm(buildDir)
        }
      }
      val rt = VerilatorRuntime(key, cxx, isClang, vroot, flags, ldFlags, lib, pchHeader, pchBinary)
      cachedRuntime = Some(rt)
      rt
    }
  }

  private[spinallean] def buildVerilator(mdir: String, top: String, extra: Seq[String], rtlName: String, driverCpp: String, dir: File): Unit = {
    if (!fastVerilatorEnabled) {
      run(verilatorBuildArgs(mdir, top, extra, Seq(rtlName, driverCpp)), dir)
      return
    }
    val rt = ensureVerilatorRuntime(dir)
    val objDir = new File(dir, mdir)
    val exe = new File(objDir, s"V$top")
    val cachedBinOpt: Option[File] = verilatorBinCacheDir.map { base =>
      val key = verilatorBinKey(rt, top, extra, new File(dir, rtlName), new File(dir, driverCpp))
      new File(new File(base, key.take(2)), key)
    }
    if (cachedBinOpt.exists(materializeCachedBinary(_, exe))) return

    run(Seq("verilator", "--cc") ++ extra ++ Seq("-Wno-fatal", "-Wno-lint", "-Wno-style", "-O0", "--Mdir", mdir, "--top-module", top, rtlName), dir)
    val cpps = Option(objDir.listFiles).toSeq.flatten
      .map(_.getName)
      .filter(n => n.endsWith(".cpp") && n != "unity.cpp")
      .sorted
    require(cpps.nonEmpty, s"verilator --cc produced no .cpp files in $objDir")
    val unity = new File(objDir, "unity.cpp")
    write(unity, cpps.map(c => s"""#include "$c"""").mkString("", "\n", "\n"))
    val pchArgs = if (rt.isClang) Seq("-include-pch", rt.pchBinary.getPath) else Seq("-include", rt.pchHeader.getPath)
    val inc = Seq(s"-I$mdir", s"-I${rt.verilatorRoot}/include", s"-I${rt.verilatorRoot}/include/vltstd")
    run(
      Seq(rt.cxx) ++ rt.flags ++ rt.ldFlags ++ pchArgs ++ inc ++
        Seq(s"$mdir/unity.cpp", driverCpp, rt.libPath.getPath, "-lpthread", "-o", s"$mdir/V$top"),
      dir
    )
    cachedBinOpt.foreach(storeCachedBinary(exe, _))
  }

  private[spinallean] def run(cmd: Seq[String], cwd: File): String = {
    // The logger reads stdout and stderr on two threads. StringBuffer appends each complete line atomically.
    val out = new StringBuffer
    val code = Process(cmd, cwd).!(ProcessLogger(l => out.append(l + "\n")))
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

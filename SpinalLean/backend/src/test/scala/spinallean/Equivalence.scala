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

  private[spinallean] final case class VerilatorCache(runtime: File, bins: Option[File])

  private def defaultSharedCacheDir(sub: String): File = {
    val base = sys.env.get("XDG_CACHE_HOME").filter(_.nonEmpty)
      .map(new File(_))
      .getOrElse(new File(System.getProperty("user.home", "."), ".cache"))
    new File(new File(base, "spinallean"), sub)
  }

  private lazy val verilatorCache: Option[VerilatorCache] = if (!fastVerilatorEnabled) None else {
    val runtime = sys.env.get("SPINALLEAN_VERILATOR_CACHE").filter(_.nonEmpty)
      .map(new File(_)).getOrElse(defaultSharedCacheDir("verilator-fast"))
    val bins = sys.env.get("SPINALLEAN_VERILATOR_BIN_CACHE").map(_.trim) match {
      case Some(v) if v == "0" || v.equalsIgnoreCase("false") || v.equalsIgnoreCase("off") => None
      case Some(v) if v.nonEmpty => Some(new File(v).getAbsoluteFile)
      case _ => Some(defaultSharedCacheDir("verilator-bins").getAbsoluteFile)
    }
    Some(VerilatorCache(runtime.getAbsoluteFile, bins))
  }

  private val pchContent =
    """#include <verilated.h>
      |#include <verilated_syms.h>
      |#include <verilated_vpi.h>
      |#include <cstdio>
      |#include <cstdlib>
      |#include <fstream>
      |#include <memory>
      |#include <string>
      |#include <utility>
      |""".stripMargin

  private def digest(md: MessageDigest): String = java.util.HexFormat.of().formatHex(md.digest())

  private def fileDigest(file: File): String = {
    val md = MessageDigest.getInstance("SHA-256")
    val in = Files.newInputStream(file.toPath)
    try {
      val buffer = new Array[Byte](math.min(file.length() + 1, 65536L).toInt)
      var n = in.read(buffer)
      while (n > 0) { md.update(buffer, 0, n); n = in.read(buffer) }
    } finally in.close()
    digest(md)
  }

  // Frame each argument independently. Never reuse a previous JVM's or invocation's view of a file.
  private def key(parts: Seq[String]): String = {
    val md = MessageDigest.getInstance("SHA-256")
    parts.foreach { s =>
      val bytes = s.getBytes(UTF_8)
      md.update(java.nio.ByteBuffer.allocate(4).putInt(bytes.length).array())
      md.update(bytes)
    }
    digest(md)
  }

  private def read(file: File): String = new String(Files.readAllBytes(file.toPath), UTF_8)

  private def resolve(cwd: File, name: String): File = cwd.toPath.resolve(name).toFile

  private def inputs(cwd: File, names: Seq[String]): String =
    key(names.distinct.sorted.flatMap { name =>
      val f = resolve(cwd, name)
      require(f.isFile, s"unresolved build dependency $name")
      Seq(name, fileDigest(f))
    })

  private def tool(name: String): String = {
    val path = if (name.contains("/")) new File(name) else
      sys.env("PATH").split(File.pathSeparator).iterator.map(new File(_, name)).find(f => f.isFile && f.canExecute).get
    require(path.isAbsolute && path.canExecute, s"unresolved tool $name")
    path.getAbsolutePath
  }

  // Only accept a single unescaped make rule. Spaces, substitutions or extra rules are a cache bypass.
  private def dependencies(file: File): Seq[String] = {
    val rule = read(file).replace("\\\n", " ").trim.split(":", -1)
    require(rule.length == 2 && !rule(1).exists("\\$#\r\n".contains(_)), s"unsupported dependencies in $file")
    val files = rule(1).trim.split("\\s+").toList
    require(files.head.nonEmpty, s"empty dependencies in $file")
    files
  }

  // Ask the compiler on every lookup. Include system headers and preprocessed bytes (conditional
  // includes and builtins). Scan the PCH source, never a cached PCH that could hide a stale header.
  private def compilerInputs(cwd: File, command: Seq[String], sources: Seq[String]): String = {
    val deps = new File(cwd, "inputs.d")
    val pp = new File(cwd, "inputs.ii")
    val (streams, paths) = sources.map { src =>
      Files.deleteIfExists(deps.toPath)
      Files.deleteIfExists(pp.toPath)
      run(command ++ Seq("-E", "-MD", "-MF", deps.getName, "-MT", "inputs", src, "-o", pp.getName), cwd)
      val names = dependencies(deps)
      require(names.contains(src) && names.size > 1 && pp.length() > 0, s"incomplete compiler dependencies for $src")
      (fileDigest(pp), names)
    }.unzip
    key(streams :+ inputs(cwd, paths.flatten))
  }

  // Serialize both JVM threads and separate sbt processes. A missing or invalid seal is a miss,
  // including after interruption between writing two artifacts. Never execute through a cache link.
  private val entryLocks = Array.fill(64)(new AnyRef)
  private def locked[A](entry: File)(body: => A): A = {
    Files.createDirectories(entry.toPath)
    entryLocks(entry.getCanonicalPath.hashCode & 63).synchronized {
      val channel = java.nio.channels.FileChannel.open(new File(entry, "lock").toPath,
        java.nio.file.StandardOpenOption.CREATE, java.nio.file.StandardOpenOption.WRITE)
      try {
        val lock = channel.lock()
        try body finally lock.release()
      } finally channel.close()
    }
  }

  private def seal(entry: File, files: Seq[File]): String = key(entry.getName +: files.flatMap { f =>
    require(Files.isRegularFile(f.toPath, java.nio.file.LinkOption.NOFOLLOW_LINKS) && f.length() > 0, s"invalid artifact $f")
    Seq(f.getName, fileDigest(f))
  })

  private def valid(entry: File, files: Seq[File]): Boolean = {
    val marker = new File(entry, "sha256")
    Files.isRegularFile(marker.toPath, java.nio.file.LinkOption.NOFOLLOW_LINKS) && marker.length() == 64 &&
      scala.util.Try(read(marker) == seal(entry, files)).getOrElse(false)
  }

  private def optional[A](what: String)(body: => A): Option[A] =
    try Some(body) catch {
      case scala.util.control.NonFatal(e) =>
        println(s"Verilator $what bypass: ${e.getMessage}")
        None
    }

  private final case class VerilatorRuntime(id: String, root: String, compiler: Seq[String], includes: Seq[String],
                                            pch: Seq[String], library: File, link: Seq[String])

  private def ensureVerilatorRuntime(work: File, base: File, verilatorBin: String): VerilatorRuntime = {
    val root = run(Seq("verilator", "-getenv", "VERILATOR_ROOT"), work).trim
    val mac = System.getProperty("os.name", "").toLowerCase.contains("mac")
    val cxx = tool(sys.env.get("CXX").filter(_.nonEmpty).getOrElse(if (mac) "c++" else "g++"))
    val version = run(Seq(cxx, "--version"), work)
    val clang = version.toLowerCase.contains("clang")
    val lld = !mac && scala.util.Try(run(Seq("ld.lld", "--version"), work)).isSuccess
    val link = if (mac) Seq("-Wl,-U,__Z15vl_time_stamp64v,-U,__Z13sc_time_stampv,-U,_vlog_startup_routines")
               else if (lld) Seq("-fuse-ld=lld") else Nil
    val compiler = Seq(cxx, "-O0", "-pipe", "-std=gnu++17", "-faligned-new", "-Wno-attributes", "-Wno-deprecated-declarations")
    val includes = Seq(s"-I$root/include", s"-I$root/include/vltstd")
    val sources = Seq("verilated.cpp", "verilated_threads.cpp", "verilated_vpi.cpp").map(n => s"$root/include/$n")
    val objects = sources.map(s => new File(s).getName + ".o")
    val compile = sources.zip(objects).map { case (s, o) => compiler ++ includes ++ Seq("-c", s, "-o", o) }
    val library = "libverilated_vpi.a"
    val archive = Seq(tool("ar"), "rcs", library) ++ objects
    val header = "vpch.hpp"
    val binary = header + (if (clang) ".pch" else ".gch")
    val precompile = compiler ++ includes ++ Seq("-x", "c++-header", header, "-o", binary)
    write(new File(work, header), pchContent)

    def program(name: String) = tool(run(Seq(cxx, "-print-prog-name=" + name), work).trim)
    // A packaged g++ can be a shell wrapper. Bind the driver it dispatches as well.
    val frontend = if (clang) Seq(program("clang")) else {
      val driver = run(Seq(cxx, "-v"), work).linesIterator.find(_.startsWith("COLLECT_GCC="))
        .getOrElse(sys.error("cannot resolve GCC driver")).stripPrefix("COLLECT_GCC=")
      Seq(tool(driver), program("cc1plus"), program("as"), program("collect2"))
    }
    val tools = Seq(tool("verilator"), tool(sys.env.getOrElse("VERILATOR_BIN", "verilator_bin")),
      verilatorBin, cxx, archive.head, program(if (lld) "ld.lld" else "ld")) ++
      frontend ++
      (if (mac) Seq(run(Seq("xcrun", "-f", "ar"), work).trim) else Nil)
    val variables = Set("PATH", "CPATH", "CPLUS_INCLUDE_PATH", "LIBRARY_PATH", "COMPILER_PATH", "GCC_EXEC_PREFIX",
      "DEVELOPER_DIR", "SDKROOT", "MACOSX_DEPLOYMENT_TARGET", "ARCHFLAGS", "SOURCE_DATE_EPOCH", "CCC_OVERRIDE_OPTIONS")
    val env = sys.env.toSeq.filter { case (k, _) =>
      variables(k) || k.startsWith("VERILATOR") || k.startsWith("DYLD_") || k.startsWith("LD_")
    }.sorted.flatMap { case (k, v) => Seq(k, v) }
    val id = key(Seq("runtime-v2", root, run(Seq("verilator", "--version"), work), version,
      System.getProperty("os.name"), System.getProperty("os.arch"), System.getProperty("os.version"),
      inputs(work, tools), key(env), key(link), key(compile.map(key)), key(archive), key(precompile), pchContent,
      compilerInputs(work, compiler ++ includes, sources :+ header)))
    val entry = new File(base, id)
    val lib = new File(entry, library)
    val h = new File(entry, header)
    val p = new File(entry, binary)
    val artifacts = Seq(lib, h, p)
    locked(entry) {
      val marker = new File(entry, "sha256")
      val hit = valid(entry, artifacts) && read(h) == pchContent
      if (!hit) {
        (marker +: artifacts).foreach(f => Files.deleteIfExists(f.toPath))
        write(h, pchContent)
        try {
          compile.foreach(cmd => run(cmd, entry))
          run(archive, entry)
          run(precompile, entry)
          write(marker, seal(entry, artifacts))
        } finally objects.foreach(n => Files.deleteIfExists(new File(entry, n).toPath))
      }
      println(s"Verilator runtime ${if (hit) "hit" else "miss"} $id")
      val pch = if (clang) Seq("-include-pch", p.getPath) else Seq("-include", h.getPath)
      VerilatorRuntime(key(Seq(id, read(marker))), root, compiler, includes, pch, lib, link)
    }
  }

  // Probe the current library search path before lookup. Only publish if the real link reports
  // the same external files. Unknown trace formats disable reuse.
  private def linkInputs(work: File, trace: String, local: Seq[String]): Seq[String] = {
    val skip = local.map(name => resolve(work, name).getCanonicalPath).toSet
    val files = trace.linesIterator.map { line =>
      val path = line.trim.replaceFirst("\\.a\\([^()]*\\)$", ".a")
      val file = resolve(work, path)
      require(file.isFile, s"unknown linker trace $line")
      file.getCanonicalPath
    }.filterNot(skip).toList.distinct.sorted
    require(files.nonEmpty, "missing linker dependencies")
    files
  }

  private def fastBuild(work: File, mdir: String, top: String, driver: String, rt: VerilatorRuntime,
                        lookup: Option[(File, String)]): String = {
    val obj = new File(work, mdir)
    val cpps = obj.list().filter(_.endsWith(".cpp")).sorted
    require(cpps.nonEmpty, s"verilator --cc produced no .cpp files in $obj")
    write(new File(obj, "unity.cpp"), cpps.map(c => s"""#include "$c"""").mkString("", "\n", "\n"))
    val sources = Seq(s"$mdir/unity.cpp", "../" + driver)
    val objects = Seq("unity.o", "driver.o")
    val inc = Seq(s"-I$mdir") ++ rt.includes
    val compile = sources.zip(objects).map { case (src, out) =>
      rt.compiler ++ rt.pch ++ inc ++ Seq("-c", src, "-o", out)
    }
    val exe = new File(obj, s"V$top")
    val link = rt.compiler ++ rt.link
    val local = objects :+ rt.library.getPath
    val linkCommand = link ++ local ++ Seq("-lpthread", "-o", s"$mdir/V$top")
    val tracedLink = linkCommand :+ "-Wl,-t"
    val candidate = lookup.flatMap { case (base, identity) => optional("binary dependencies") {
      val cpp = compilerInputs(work, rt.compiler ++ inc ++ Seq("-include", "vpch.hpp"), sources)
      write(new File(work, "probe.cpp"), "int main() { return 0; }\n")
      run(rt.compiler ++ Seq("-c", "probe.cpp", "-o", "probe.o"), work)
      val trace = run(link ++ Seq("-Wl,-t", "probe.o", "-lpthread", "-o", "probe"), work)
      val libs = linkInputs(work, trace, Seq("probe.o"))
      val id = key(Seq("binary-v2", identity, rt.id, cpp, key(compile.map(key)), key(tracedLink), inputs(work, libs)))
      (new File(base, id), libs)
    }}

    def build(trace: Boolean): String = {
      compile.foreach(cmd => run(cmd, work))
      run(if (trace) tracedLink else linkCommand, work)
    }
    candidate match {
      case None => build(false); "bypass"
      case Some((entry, libs)) =>
        def cached(): String = locked(entry) {
          val bin = new File(entry, "sim")
          val marker = new File(entry, "sha256")
          val hit = valid(entry, Seq(bin)) && scala.util.Try {
            Files.copy(bin.toPath, exe.toPath, StandardCopyOption.REPLACE_EXISTING)
            require(exe.setExecutable(true))
            read(marker) == key(Seq(entry.getName, bin.getName, fileDigest(exe)))
          }.getOrElse(false)
          if (hit) "hit"
          else {
            Files.deleteIfExists(exe.toPath)
            val trace = build(true)
            optional("binary publication") {
              require(linkInputs(work, trace, local) == libs, "link dependencies differ from probe")
              Files.deleteIfExists(marker.toPath)
              Files.copy(exe.toPath, bin.toPath, StandardCopyOption.REPLACE_EXISTING)
              require(fileDigest(bin) == fileDigest(exe))
              write(marker, seal(entry, Seq(bin)))
            }.fold("bypass")(_ => "miss")
          }
        }
        try cached() catch {
          case e: java.io.IOException =>
            println(s"Verilator binary cache bypass: ${e.getMessage}")
            Files.deleteIfExists(exe.toPath)
            build(false)
            "bypass"
        }
    }
  }

  private[spinallean] def buildVerilator(mdir: String, top: String, extra: Seq[String], rtlName: String, driverCpp: String, dir: File): Unit = {
    buildVerilatorCached(mdir, top, extra, rtlName, driverCpp, dir, verilatorCache)
  }

  private[spinallean] def buildVerilatorCached(mdir: String, top: String, extra: Seq[String], rtlName: String,
      driverCpp: String, dir: File, cache: Option[VerilatorCache]): String = {
    // A fresh output tree prevents --skip-identical, make, old generated sources and previous
    // cache symlinks from participating in either a cold build or an input scan.
    val work = Files.createTempDirectory(dir.toPath, ".verilator-").toFile
    val output = s"${work.getName}/$mdir"
    def remove(f: File): Unit = {
      if (!Files.isSymbolicLink(f.toPath)) Option(f.listFiles()).toSeq.flatten.foreach(remove)
      Files.delete(f.toPath)
    }
    def cold(): String = {
      run(verilatorBuildArgs(output, top, extra, Seq(rtlName, new File(dir, driverCpp).getAbsolutePath)), dir)
      "cold"
    }
    try {
      val status = cache match {
        case None => cold()
        case Some(c) =>
          def command(out: String) = Seq("verilator", "--cc") ++ extra ++
            Seq("-Wno-fatal", "-Wno-lint", "-Wno-style", "-O0", "--Mdir", out, "--top-module", top, rtlName)
          run(command(output), dir)
          val runtime = optional("runtime dependencies") {
            val deps = dependencies(new File(work, s"$mdir/V${top}__ver.d"))
            val toolPath = deps.find(n => new File(n).getName == "verilator_bin").get
            (ensureVerilatorRuntime(work, c.runtime, toolPath), toolPath, deps)
          }
          runtime match {
            case None => cold()
            case Some((rt, toolPath, deps)) =>
              val rtl = read(new File(dir, rtlName))
              // Restrict reuse to self-contained RTL. Includes, file tasks, extra design files
              // and unfamiliar options can introduce inputs outside the top-level file.
              val known = Set(rtlName, toolPath, s"${rt.root}/include/verilated_std.sv",
                s"${rt.root}/include/verilated_std_waiver.vlt")
              val simple = !rtl.replace("`timescale", "").contains("`") && !rtl.contains("$") &&
                extra.forall(Set("--vpi", "--public-flat-rw")) && deps.contains(rtlName) && deps.forall(known)
              val lookup = c.bins.filter(_ => simple).flatMap { base => optional("RTL dependencies") {
                (base, key(Seq(key(command(mdir)), inputs(dir, deps :+ driverCpp))))
              }}
              fastBuild(work, mdir, top, driverCpp, rt, lookup)
          }
      }
      Files.createDirectories(new File(dir, mdir).toPath)
      Files.move(new File(work, s"$mdir/V$top").toPath, new File(dir, s"$mdir/V$top").toPath,
        StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING)
      println(s"Verilator binary $status $top in $dir")
      status
    } finally remove(work)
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

  def runLean(report: LeanReport[_ <: Component], vs: Seq[Seq[BigInt]]): Seq[Seq[BigInt]] = {
    val dir = report.lean.getAbsoluteFile.getParentFile
    val m = report.design.top.module
    val generated = new String(Files.readAllBytes(report.lean.toPath), UTF_8)
    def read(p: Port, n: Int) = if (p.tpe.spinal == "Bool") s"a[$n]! != 0" else s"BitVec.ofNat ${p.tpe.width} a[$n]!"
    def show(p: Port) = if (p.tpe.spinal == "Bool") s"toString o.${p.lean}.toNat" else s"toString o.${p.lean}.toNat"
    val runFile = new File(dir, "Run.lean")
    write(runFile,
      generated + "\n" +
      s"""def main (args : List String) : IO Unit := do
         |  let mut out := #[]
         |  for line in (← IO.FS.lines args.head!) do
         |    let a := ((line.splitOn " ").map String.toNat!).toArray
         |    let o := ${m.namespace}.eval { ${m.inputs.zipWithIndex.map { case (p, n) => s"${p.lean} := ${read(p, n)}" }.mkString(", ")} }
         |    out := out.push (" ".intercalate [${m.outputs.map(show).mkString(", ")}])
         |  IO.FS.writeFile args[1]! ("\\n".intercalate out.toList ++ "\\n")
         |""".stripMargin)
    val vecFile = new File(dir, "vectors.txt")
    write(vecFile, vs.map(_.mkString(" ")).mkString("", "\n", "\n"))
    val outFile = new File(dir, "lean-out.txt")
    LeanWorkerPool.run(runFile, vecFile, outFile, vs.size)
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

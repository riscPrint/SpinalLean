package spinallean

import java.io.{BufferedInputStream, ByteArrayOutputStream, EOFException, File, IOException, OutputStream}
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.{Files, StandardCopyOption}
import java.security.MessageDigest
import java.util.concurrent.{ConcurrentLinkedQueue, Semaphore}

import scala.collection.mutable.ArrayBuffer

/** Pool of persistent Lean 4 worker processes that import `Init` once and reuse the
  * elaborated environment across fixture checks and evaluations.
  *
  * Each request elaborates against the immutable `Init` base environment, so no state
  * leaks between fixtures. Any Lean warning or error message fails the request, matching
  * `Equivalence.compileLean` and `Equivalence.runLean`.
  *
  * For very large vector sets (controlled by `SPINALLEAN_LEAN_NATIVE_THRESHOLD` or
  * `SPINALLEAN_LEAN_NATIVE=1`), [[runNative]] compiles the Lean file to C via `lean -c`
  * and links a native executable with `leanc`.
  */
private[spinallean] object LeanWorkerPool {
  lazy val enabled: Boolean =
    !sys.env.get("SPINALLEAN_LEAN_WORKER").exists(v => v == "0" || v.equalsIgnoreCase("false"))

  lazy val forceNative: Boolean =
    sys.env.get("SPINALLEAN_LEAN_NATIVE").exists(v => v == "1" || v.equalsIgnoreCase("true"))

  lazy val nativeThreshold: Int =
    sys.env.get("SPINALLEAN_LEAN_NATIVE_THRESHOLD")
      .flatMap(s => scala.util.Try(s.toInt).toOption)
      .filter(_ > 0)
      .getOrElse(50000)

  private lazy val maxWorkers: Int =
    sys.env.get("SPINALLEAN_LEAN_WORKERS")
      .flatMap(s => scala.util.Try(s.toInt).toOption)
      .filter(_ > 0)
      .getOrElse(math.max(2, math.min(Runtime.getRuntime.availableProcessors(), 8)))

  private val WorkerSource: String =
    """import Lean
      |
      |open Lean Elab
      |
      |private def stripNL (s : String) : String :=
      |  if s.endsWith "\r\n" then (s.dropEnd 2).toString
      |  else if s.endsWith "\n" then (s.dropEnd 1).toString
      |  else s
      |
      |private def sendErr (msg : String) : IO Unit := do
      |  let bytes := msg.toUTF8
      |  IO.println s!"ERR {bytes.size}"
      |  (← IO.getStdout).write bytes
      |  (← IO.getStdout).flush
      |
      |private def runOne (baseEnv : Environment) (mode modNameStr filePath vecPath outPath : String) : IO Unit := do
      |  let input ← IO.FS.readFile filePath
      |  let opts : Options := {}
      |  let env0 := baseEnv.setMainModule (Name.mkSimple modNameStr)
      |  let (env, msgs) ← process input env0 opts (some filePath)
      |  let mut msgText := ""
      |  for m in msgs.toList do
      |    msgText := msgText ++ (← m.toString) ++ "\n"
      |  if !msgText.isEmpty then
      |    sendErr msgText
      |    return
      |  if mode == "compile" then
      |    Lean.writeModule env outPath
      |  else if mode == "run" then
      |    match unsafe env.evalConst (List String → IO Unit) opts `main with
      |    | .ok fn =>
      |      fn [vecPath, outPath]
      |    | .error err =>
      |      sendErr err
      |      return
      |  IO.println "OK"
      |  (← IO.getStdout).flush
      |
      |def main (args : List String) : IO Unit := do
      |  let sysroot ← match args with
      |    | s :: _ => pure (System.FilePath.mk s)
      |    | [] => findSysroot
      |  initSearchPath sysroot
      |  unsafe enableInitializersExecution
      |  let baseEnv ← importModules #[{ module := `Init }] {} (loadExts := true)
      |  IO.println "READY"
      |  (← IO.getStdout).flush
      |  let stdin ← IO.getStdin
      |  while true do
      |    let line ← stdin.getLine
      |    if line.isEmpty then break
      |    let parts := (stripNL line).splitOn "\t"
      |    match parts with
      |    | ["QUIT"] => break
      |    | [mode, modNameStr, filePath, vecPath, outPath] =>
      |      try
      |        runOne baseEnv mode modNameStr filePath vecPath outPath
      |      catch e =>
      |        sendErr (toString e)
      |    | _ =>
      |      sendErr s!"bad request: {stripNL line}"
      |""".stripMargin

  private final case class WorkerBinary(binary: File, sysroot: String, leanc: String, libdir: String)

  private val buildLock = new AnyRef
  @volatile private var cachedBinary: Option[WorkerBinary] = None
  @volatile private var workerUnavailable: Boolean = false

  private val slots = new Semaphore(maxWorkers)
  private val idle = new ConcurrentLinkedQueue[WorkerProc]()
  private val allLock = new AnyRef
  private val allWorkers = ArrayBuffer.empty[WorkerProc]
  @volatile private var shutdownRegistered = false

  private def sha256Hex(s: String): String =
    MessageDigest.getInstance("SHA-256").digest(s.getBytes(UTF_8)).map("%02x".format(_)).mkString

  private def resolveLeanc(sysroot: String): String = {
    val bundled = new File(new File(sysroot, "bin"), "leanc")
    if (bundled.isFile && bundled.canExecute) bundled.getAbsolutePath else "leanc"
  }

  private def ensureBinary(cwd: File): Option[WorkerBinary] = {
    if (!enabled || workerUnavailable) return None
    cachedBinary.foreach(b => return Some(b))
    buildLock.synchronized {
      if (workerUnavailable) return None
      cachedBinary.foreach(b => return Some(b))
      try {
        val leanVer = Equivalence.run(Seq("lean", "--version"), cwd).trim
        val sysroot = Equivalence.run(Seq("lean", "--print-prefix"), cwd).trim
        val leanc = resolveLeanc(sysroot)
        val libdir = new File(new File(sysroot, "lib"), "lean").getAbsolutePath
        val osArch = s"${System.getProperty("os.name", "")}-${System.getProperty("os.arch", "")}"
        val key = sha256Hex(s"$leanVer\n$sysroot\n$osArch\n$WorkerSource\nv1").take(16)
        val defaultCache = new File(
          new File(sys.env.get("XDG_CACHE_HOME").filter(_.nonEmpty).map(new File(_))
            .getOrElse(new File(System.getProperty("user.home", "."), ".cache")), "spinallean"),
          "lean-worker"
        )
        val baseCache = sys.env.get("SPINALLEAN_LEAN_WORKER_CACHE").filter(_.nonEmpty)
          .map(new File(_))
          .getOrElse(defaultCache)
        val dir = new File(baseCache, key).getAbsoluteFile
        dir.mkdirs()
        val bin = new File(dir, "spinallean-worker")
        if (!bin.isFile || !bin.canExecute) {
          val buildDir = Files.createTempDirectory(dir.toPath, ".build-").toFile
          try {
            val src = new File(buildDir, "Worker.lean")
            val cFile = new File(buildDir, "Worker.c")
            val tmpBin = new File(buildDir, "spinallean-worker")
            Equivalence.write(src, WorkerSource)
            Equivalence.run(Seq("lean", "-R", buildDir.getAbsolutePath, "-c", cFile.getAbsolutePath, src.getAbsolutePath), buildDir)
            Equivalence.run(
              Seq(leanc, "-O2", cFile.getAbsolutePath, "-o", tmpBin.getAbsolutePath,
                s"-L$libdir", "-lleanshared", s"-Wl,-rpath,$libdir"),
              buildDir
            )
            Files.move(tmpBin.toPath, bin.toPath, StandardCopyOption.REPLACE_EXISTING)
            bin.setExecutable(true)
          } finally {
            def rm(f: File): Unit = { Option(f.listFiles).toSeq.flatten.foreach(rm); f.delete() }
            rm(buildDir)
          }
        }
        val wb = WorkerBinary(bin, sysroot, leanc, libdir)
        cachedBinary = Some(wb)
        Some(wb)
      } catch {
        case _: Throwable =>
          // If the environment cannot build/execute the cached worker (for example noexec cache dir),
          // degrade gracefully to standard `lean` CLI invocations.
          workerUnavailable = true
          None
      }
    }
  }

  private def readLineAscii(in: BufferedInputStream): String = {
    val buf = new ByteArrayOutputStream(64)
    var b = in.read()
    if (b == -1) throw new EOFException("Lean worker closed stdout")
    while (b != -1 && b != '\n') {
      if (b != '\r') buf.write(b)
      b = in.read()
    }
    buf.toString(UTF_8.name())
  }

  private def readExact(in: BufferedInputStream, n: Int): String = {
    val bytes = new Array[Byte](n)
    var off = 0
    while (off < n) {
      val r = in.read(bytes, off, n - off)
      if (r < 0) throw new EOFException(s"Lean worker truncated error payload ($off/$n bytes)")
      off += r
    }
    new String(bytes, UTF_8)
  }

  private final class WorkerProc(wb: WorkerBinary) {
    private val proc: Process = {
      val pb = new ProcessBuilder(wb.binary.getAbsolutePath, wb.sysroot)
      pb.redirectError(ProcessBuilder.Redirect.DISCARD)
      pb.start()
    }
    private val out: OutputStream = proc.getOutputStream
    private val in: BufferedInputStream = new BufferedInputStream(proc.getInputStream, 8192)

    {
      val ready = try readLineAscii(in) catch { case t: Throwable => close(); throw t }
      if (ready != "READY") {
        close()
        throw new IOException(s"Lean worker failed to start: expected READY, got '$ready'")
      }
    }

    def isAlive: Boolean = proc.isAlive

    def request(mode: String, modName: String, file: File, vec: String, outPath: String): Either[String, Unit] = {
      val line = s"$mode\t$modName\t${file.getAbsolutePath}\t$vec\t$outPath\n"
      out.write(line.getBytes(UTF_8))
      out.flush()
      val header = readLineAscii(in)
      if (header == "OK") Right(())
      else if (header.startsWith("ERR ")) {
        val len = header.stripPrefix("ERR ").trim.toInt
        val msg = readExact(in, len)
        Left(msg)
      } else {
        throw new IOException(s"Unexpected response from Lean worker: '$header'")
      }
    }

    def close(): Unit = {
      try {
        out.write("QUIT\n".getBytes(UTF_8))
        out.flush()
        out.close()
      } catch { case _: Throwable => () }
      try in.close() catch { case _: Throwable => () }
      try proc.destroyForcibly() catch { case _: Throwable => () }
    }
  }

  private def registerShutdown(): Unit = {
    if (!shutdownRegistered) {
      allLock.synchronized {
        if (!shutdownRegistered) {
          shutdownRegistered = true
          Runtime.getRuntime.addShutdownHook(new Thread(() => {
            allLock.synchronized {
              allWorkers.foreach(_.close())
              allWorkers.clear()
            }
          }, "spinallean-lean-worker-shutdown"))
        }
      }
    }
  }

  private def withWorker[A](cwd: File)(fn: WorkerProc => A): Option[A] = {
    val wb = ensureBinary(cwd).getOrElse(return None)
    registerShutdown()
    slots.acquire()
    var w: WorkerProc = null
    var broken = false
    try {
      w = idle.poll()
      while (w != null && !w.isAlive) {
        w.close()
        w = idle.poll()
      }
      if (w == null) {
        w = new WorkerProc(wb)
        allLock.synchronized { allWorkers += w }
      }
      Some(fn(w))
    } catch {
      case _: IOException =>
        broken = true
        if (w != null) {
          w.close()
          allLock.synchronized { allWorkers -= w }
        }
        None
    } finally {
      if (w != null && !broken && w.isAlive) {
        idle.offer(w)
      } else if (w != null) {
        w.close()
        allLock.synchronized { allWorkers -= w }
      }
      slots.release()
    }
  }

  /** Compiles `leanFile` to `oleanFile` using a persistent worker if available, else `lean -o`. */
  def compile(leanFile: File, oleanFile: File): Unit = {
    val dir = leanFile.getAbsoluteFile.getParentFile
    val modName = leanFile.getName.stripSuffix(".lean")
    withWorker(dir) { w =>
      w.request("compile", modName, leanFile, "-", oleanFile.getAbsolutePath)
    } match {
      case Some(Right(())) => ()
      case Some(Left(err)) =>
        throw new IllegalArgumentException(s"Lean reported messages for $leanFile\n$err")
      case None =>
        val log = Equivalence.run(Seq("lean", "-o", oleanFile.getName, leanFile.getName), dir)
        require(log.isEmpty, s"Lean reported messages for $leanFile\n$log")
    }
  }

  /** Evaluates `leanFile` (`main [vecFile, outFile]`) using:
    *   - native C compilation (`lean -c` + `leanc`) when `forceNative` is set or `rowCount >= nativeThreshold`,
    *   - persistent Lean worker pool otherwise,
    *   - plain `lean --run` fallback if the worker cannot run.
    */
  def run(leanFile: File, vecFile: File, outFile: File, rowCount: Int): Unit = {
    if (forceNative || rowCount >= nativeThreshold) {
      runNative(leanFile, vecFile, outFile)
      return
    }
    val dir = leanFile.getAbsoluteFile.getParentFile
    val modName = leanFile.getName.stripSuffix(".lean")
    withWorker(dir) { w =>
      w.request("run", modName, leanFile, vecFile.getAbsolutePath, outFile.getAbsolutePath)
    } match {
      case Some(Right(())) => ()
      case Some(Left(err)) =>
        throw new IllegalArgumentException(s"Lean reported messages for $leanFile\n$err")
      case None =>
        val log = Equivalence.run(Seq("lean", "--run", leanFile.getName, vecFile.getName, outFile.getName), dir)
        require(log.isEmpty, s"Lean reported messages for $leanFile\n$log")
    }
  }

  /** Compiles `leanFile` to C via `lean -c`, links a native binary with `leanc`, and executes it. */
  def runNative(leanFile: File, vecFile: File, outFile: File): Unit = {
    val dir = leanFile.getAbsoluteFile.getParentFile
    val stem = leanFile.getName.stripSuffix(".lean")
    val cFile = new File(dir, s"$stem.c")
    val binFile = new File(dir, s"$stem.native")
    val log = Equivalence.run(Seq("lean", "-R", dir.getAbsolutePath, "-c", cFile.getAbsolutePath, leanFile.getAbsolutePath), dir)
    require(log.isEmpty, s"Lean reported messages for $leanFile\n$log")
    val sysroot = Equivalence.run(Seq("lean", "--print-prefix"), dir).trim
    val leanc = resolveLeanc(sysroot)
    Equivalence.run(Seq(leanc, "-O1", cFile.getAbsolutePath, "-o", binFile.getAbsolutePath), dir)
    Equivalence.run(Seq(binFile.getAbsolutePath, vecFile.getAbsolutePath, outFile.getAbsolutePath), dir)
  }
}

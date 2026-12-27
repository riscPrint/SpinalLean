package spinallean

import java.io.{BufferedReader, File, InputStreamReader}
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.{Files, LinkOption, Path}
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.{ConcurrentLinkedQueue, Semaphore}

import scala.collection.mutable.ArrayBuffer
import scala.util.control.NonFatal

/** Each request uses the toolchain selected in its fixture directory. A failed worker
  * request is never retried with a different runner. */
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
      .getOrElse(1)

  private def sha256(bytes: Array[Byte]): String =
    MessageDigest.getInstance("SHA-256").digest(bytes).map("%02x".format(_)).mkString

  private lazy val source = {
    val in = getClass.getResourceAsStream("/spinallean/Worker.lean")
    require(in != null, "missing Lean worker source")
    try in.readAllBytes() finally in.close()
  }

  private def digest(path: Path, executable: Boolean = true): String = {
    require(Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS) && (!executable || Files.isExecutable(path)),
      s"missing or invalid Lean file $path")
    val hash = MessageDigest.getInstance("SHA-256")
    val in = Files.newInputStream(path)
    try {
      val buf = new Array[Byte](128 * 1024)
      var n = in.read(buf)
      while (n >= 0) {
        hash.update(buf, 0, n)
        n = in.read(buf)
      }
    } finally in.close()
    hash.digest().map("%02x".format(_)).mkString
  }

  private[spinallean] case class Toolchain(root: File, lean: Path, hash: String, leanc: Path,
                                           leancHash: String, initHash: String, sharedHash: String) {
    override def toString: String = s"lean=$lean sha256=$hash leanc=$leanc leancSha256=$leancHash " +
      s"Init.oleanSha256=$initHash libleansharedSha256=$sharedHash"

    def check(selected: Toolchain): Unit =
      require(this == selected, s"Lean worker identity changed from $this to $selected")
  }

  private[spinallean] def toolchain(root: File): Toolchain = {
    val lean = new File(root, "bin/lean").toPath.toRealPath()
    val leanc = new File(root, "bin/leanc").toPath.toRealPath()
    val lib = root.toPath.resolve("lib/lean")
    val shared = System.mapLibraryName("leanshared")
    Toolchain(root, lean, digest(lean), leanc, digest(leanc),
      digest(lib.resolve("Init.olean").toRealPath(), executable = false),
      digest(lib.resolve(shared).toRealPath(), executable = false))
  }

  private[spinallean] def resolve(dir: File): Toolchain = {
    val prefix = Equivalence.run(Seq("lean", "--print-prefix"), dir).trim
    require(new File(prefix).isAbsolute, s"invalid Lean prefix: $prefix")
    toolchain(new File(prefix).getCanonicalFile)
  }

  private def quiet(cmd: Seq[String], cwd: File): Unit = {
    val log = Equivalence.run(cmd, cwd)
    require(log.isEmpty, s"unexpected output from ${cmd.head} in $cwd\n$log")
  }

  private[spinallean] def checkReply(id: String, line: String, err: String): Unit = {
    require(line != null, s"Lean worker closed its control stream\n$err")
    val response = ujson.read(line).arr
    require(response.size == 2 && response.head.str == id, s"unexpected Lean worker reply $line\n$err")
    val msg = response(1).str
    require(msg.isEmpty && err.isEmpty, s"Lean worker diagnostics\n$msg\n$err")
  }

  private val slots = new Semaphore(maxWorkers)
  private val idle = new ConcurrentLinkedQueue[WorkerProc]()
  private val all = ArrayBuffer.empty[WorkerProc]
  private lazy val shutdownHook = Runtime.getRuntime.addShutdownHook(new Thread(() => {
    all.synchronized { all.foreach(_.close()) }
  }, "spinallean-lean-worker-shutdown"))

  // No shared executable or digest sidecar. Run a private copy of this build's
  // source with the resolved Lean binary. Recheck the identity before reuse.
  private final class WorkerProc(val tool: Toolchain) {
    private val dir = sys.env.get("SPINALLEAN_LEAN_WORKER_CACHE").filter(_.nonEmpty) match {
      case Some(path) => Files.createTempDirectory(Files.createDirectories(new File(path).toPath), "worker-")
      case None       => Files.createTempDirectory("spinallean-worker-")
    }
    private val script = dir.resolve("Worker.lean")
    private val stderr = dir.resolve("stderr")
    private var proc: Process = _
    private var control: BufferedReader = _

    private def diagnostics: String =
      if (Files.exists(stderr)) new String(Files.readAllBytes(stderr), UTF_8) else ""

    def start(): Unit = {
      Files.write(script, source)
      val pb = new ProcessBuilder(tool.lean.toString, "--run", script.toAbsolutePath.toString, tool.root.getPath)
      pb.environment().remove("LEAN_PATH")
      proc = pb.redirectError(stderr.toFile).start()
      control = new BufferedReader(new InputStreamReader(proc.getInputStream, UTF_8))
      val ready = control.readLine()
      require(ready == "READY" && diagnostics.isEmpty, s"Lean worker failed to start: $ready\n$diagnostics")
    }

    def request(id: String, mode: String, file: File, vec: String, dest: File): Unit = {
      val fields = Seq(id, mode, file.getName.stripSuffix(".lean"), file.getAbsolutePath, vec, dest.getAbsolutePath)
      require(!fields.exists(_.exists(c => c == '\t' || c == '\r' || c == '\n')), "invalid Lean request field")
      val out = proc.getOutputStream
      out.write(fields.mkString("", "\t", "\n").getBytes(UTF_8))
      out.flush()
      val line = control.readLine()
      // The Lean runtime can write directly to fd 2, outside withIsolatedStreams.
      val err = diagnostics
      checkReply(id, line, err)
      require(proc.isAlive, "Lean worker exited during request")
    }

    def close(): Unit = {
      if (proc != null) {
        proc.destroyForcibly().waitFor()
        proc.getOutputStream.close()
        control.close()
      }
      Files.deleteIfExists(stderr)
      Files.deleteIfExists(script)
      Files.deleteIfExists(dir)
    }
  }

  private def worker(tool: Toolchain, id: String, mode: String, file: File, vec: String, dest: File): Unit = {
    shutdownHook
    slots.acquire()
    var w: WorkerProc = null
    try {
      w = idle.poll()
      if (w != null && w.tool.root != tool.root) {
        val previous = w
        w = null
        all.synchronized { all -= previous; previous.close() }
      }
      val fresh = w == null
      if (fresh) {
        w = new WorkerProc(tool)
        all.synchronized { all += w }
        w.start()
      }
      w.tool.check(tool)
      w.request(id, mode, file, vec, dest)
      // A driver can retain its imported model. Reuse a fresh compiler only
      // once, even if the next request is another compile. Reap before release.
      if (mode == "compile" && fresh) {
        idle.offer(w)
        w = null
      }
    } finally {
      try {
        if (w != null) all.synchronized { all -= w; w.close() }
      } finally slots.release()
    }
  }

  private def execute(mode: String, file: File, vec: Option[File], dest: File, native: Boolean, model: Option[File]): Unit = {
    val id = UUID.randomUUID().toString
    val dir = file.getAbsoluteFile.getParentFile
    val runner = if (native) "native" else if (enabled) "worker" else "cli"
    val context = s"Lean request=$id runner=$runner mode=$mode file=$file"
    val path = dest.toPath
    Files.deleteIfExists(path)
    var ok = false
    try {
      val tool = resolve(dir)
      val details = if (runner == "worker") s" source=${sha256(source)}" else ""
      println(s"$context $tool$details")
      val input = vec.map(_.getAbsolutePath).getOrElse("-")
      val output = dest.getAbsolutePath
      val lean = Seq("env", "LEAN_PATH=.", tool.lean.toString)
      if (native) {
        val leanc = tool.leanc
        val bin = new File(dir, file.getName + ".native")
        val sources = (model.toList :+ file).map { f =>
          val c = new File(dir, f.getName + ".c")
          Files.deleteIfExists(c.toPath)
          quiet(lean ++ Seq("-c", c.getName, f.getName), dir)
          c.getName
        }
        Files.deleteIfExists(bin.toPath)
        quiet(Seq(leanc.toString, "-O1") ++ sources ++ Seq("-o", bin.getName), dir)
        println(s"Lean request=$id leanc=$leanc executable=$bin sha256=${digest(bin.toPath)}")
        quiet(Seq(bin.getAbsolutePath, input, output), dir)
      } else if (enabled) worker(tool, id, mode, file, input, dest)
      else if (mode == "compile") quiet(lean ++ Seq("-o", output, file.getName), dir)
      else quiet(lean ++ Seq("--run", file.getName, input, output), dir)
      require(Files.isRegularFile(path, LinkOption.NOFOLLOW_LINKS) && Files.size(path) > 0,
        s"missing or empty Lean result $dest")
      ok = true
    } catch {
      case NonFatal(e) => throw new IllegalArgumentException(s"$context failed\n${e.getMessage}", e)
    } finally {
      if (!ok) Files.deleteIfExists(path)
    }
  }

  def compile(leanFile: File, oleanFile: File): Unit =
    execute("compile", leanFile, None, oleanFile, native = false, model = None)

  def run(leanFile: File, vecFile: File, outFile: File, rowCount: Int, model: Option[File] = None): Unit =
    execute("run", leanFile, Some(vecFile), outFile, forceNative || rowCount >= nativeThreshold, model)
}

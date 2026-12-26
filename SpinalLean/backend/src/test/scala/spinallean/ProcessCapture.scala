package spinallean

import java.io.File
import java.nio.file.Files

import scala.sys.process._

/** Return the exit code even on failure. For proofs, keep stderr separate and parse Lean JSON.
  * The command overload combines stdout and stderr for ShiftSpec and MEM1Spec.
  *
  * The logger reads each stream on its own thread. `StringBuffer.append` is synchronized, and each line
  * and its newline go in one call, so each complete line reaches the log atomically. The order of lines
  * from different streams depends on scheduling. `Process.!` joins both reader threads before it returns. */
object ProcessCapture {
  case class Proof(code: Int, source: Vector[String], messages: Vector[ujson.Value]) {
    val reports = messages.filter(_("severity").str == "information").map(_("data").str)
    val errors = messages.filter(_("severity").str == "error")
    def success: Boolean = code == 0 && errors.isEmpty

    def failsAt(prefix: String)(matches: String => Boolean): Boolean = {
      val lines = source.indices.filter(i => source(i).startsWith(prefix))
      code == 1 && errors.size == 1 && lines.size == 1 &&
        errors.head("pos")("line").num == lines.head + 1 && matches(errors.head("data").str)
    }
  }

  def apply(dir: File): Proof = {
    Files.deleteIfExists(dir.toPath.resolve("Proof.olean"))
    val tool = LeanWorkerPool.resolve(dir)
    println(s"Lean proof in $dir $tool")
    val out, err = new StringBuffer
    val cmd = Seq("env", "LEAN_PATH=.", tool.lean.toString, "--json", "Proof.lean")
    val code = Process(cmd, dir).!(ProcessLogger(l => out.append(l + "\n"), l => err.append(l + "\n")))
    require(err.length == 0, s"unexpected Lean stderr in $dir\n$err")
    val messages = out.toString.linesIterator.map { line =>
      val m = ujson.read(line)
      require(m("fileName").str == "Proof.lean" && Set("information", "error")(m("severity").str), line)
      m
    }.toVector
    Proof(code, TestRun.text(new File(dir, "Proof.lean")).linesIterator.toVector, messages)
  }

  def apply(cmd: Seq[String], dir: File): (Int, String) = {
    val log = new StringBuffer
    def line(l: String): Unit = log.append(l + "\n")
    val code = Process(cmd, dir).!(ProcessLogger(line, line))
    (code, log.toString)
  }
}

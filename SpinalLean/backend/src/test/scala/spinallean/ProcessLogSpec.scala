package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite

/** Checks that [[Equivalence.run]] keeps every complete line when a process writes to stdout and stderr at once.
  *
  * The process logger reads each stream on its own thread. The log must hold every line exactly once, unchanged and
  * in the order of its own stream. The interleaving of the two streams is not checked, because it depends on scheduling. */
class ProcessLogSpec extends AnyFunSuite {
  import ProcessLogSpec._

  private def withDir[T](body: File => T): T = {
    val dir = Files.createTempDirectory("process-log").toFile
    try {
      Equivalence.write(new File(dir, "emit.sh"), emitter)
      body(dir)
    } finally {
      Option(dir.listFiles).getOrElse(Array.empty[File]).foreach(_.delete())
      dir.delete()
    }
  }

  private def emit(n: Int, mode: String, code: Int = 0): Seq[String] = Seq("sh", "emit.sh", n.toString, mode, code.toString)

  test("the line checker accepts any interleaving and rejects each named fault") {
    val out = (0 until 3).map(line("out", _))
    val err = (0 until 3).map(line("err", _))
    def log(ls: Seq[String]) = ls.map(_ + "\n").mkString
    val both = Seq("out", "err")
    // Hand-checked table: log, expected streams, whether the checker must accept it.
    val table = Seq(
      ("out then err", log(out ++ err), both, true),
      ("err then out", log(err ++ out), both, true),
      ("alternating", log(out.zip(err).flatMap { case (a, b) => Seq(a, b) }), both, true),
      ("stdout only", log(out), Seq("out"), true),
      ("empty", "", Seq.empty[String], true),
      ("missing line", log(out ++ err.take(2)), both, false),
      ("duplicate line", log(out ++ err :+ err.head), both, false),
      ("reordered stream", log(Seq(out(1), out(0), out(2)) ++ err), both, false),
      ("merged lines", log(out ++ Seq(err(0) + err(1), err(2))), both, false),
      ("split line", log(out ++ Seq(err(0).take(5), err(0).drop(5)) ++ err.tail), both, false),
      ("changed character", log(out ++ Seq(err(0).replace('a', 'b')) ++ err.tail), both, false),
      ("unexpected stream", log(out ++ err), Seq("out"), false),
      ("no final newline", log(out ++ err).dropRight(1), both, false))
    for ((name, text, streams, ok) <- table)
      assert(violations(text, 3, streams).isEmpty == ok, s"$name: ${violations(text, 3, streams)}")
  }

  test("a positive control returns the exact log, including empty output and stderr alone") {
    withDir { dir =>
      assert(Equivalence.run(Seq("sh", "-c", "printf 'a\\nb\\n'"), dir) == "a\nb\n")
      assert(Equivalence.run(Seq("true"), dir) == "")
      // compileLean treats any message as a failure, so stderr must still reach the log.
      assert(Equivalence.run(Seq("sh", "-c", "echo message >&2"), dir) == "message\n")
      val small = Equivalence.run(emit(5, "both"), dir)
      assert(violations(small, 5, Seq("out", "err")).isEmpty, small)
    }
  }

  test(s"stdout and stderr written at once keep every line ($reps runs of 2 x $lines lines)") {
    withDir { dir =>
      val bad = (1 to reps).map(r => r -> violations(Equivalence.run(emit(lines, "both"), dir), lines, Seq("out", "err")))
        .filter(_._2.nonEmpty)
      val detail = bad.flatMap { case (r, vs) => vs.map(v => s"run $r: $v") }
      if (bad.nonEmpty) fail(s"${bad.size} of $reps runs lost or changed lines\n" + detail.take(20).mkString("\n"))
    }
  }

  test(s"stdout alone and stderr alone keep every line ($lines lines)") {
    withDir { dir =>
      for (mode <- Seq("out", "err"); r <- 1 to 3) {
        val v = violations(Equivalence.run(emit(lines, mode), dir), lines, Seq(mode))
        if (v.nonEmpty) fail(s"$mode run $r: ${v.size} problems\n${v.take(20).mkString("\n")}")
      }
    }
  }

  test("a failing process still raises the exit code with the complete log") {
    withDir { dir =>
      val cmd = emit(lines, "both", 3)
      val e = intercept[IllegalArgumentException](Equivalence.run(cmd, dir))
      val head = s"requirement failed: ${cmd.mkString(" ")} failed (3) in $dir\n"
      val unchangedHead = e.getMessage.startsWith(head)
      assert(unchangedHead, e.getMessage.take(200))
      val v = violations(e.getMessage.stripPrefix(head), lines, Seq("out", "err"))
      if (v.nonEmpty) fail(s"${v.size} problems in the failure log\n${v.take(20).mkString("\n")}")
      val quiet = intercept[IllegalArgumentException](Equivalence.run(Seq("sh", "-c", "exit 7"), dir))
      assert(quiet.getMessage == s"requirement failed: sh -c exit 7 failed (7) in $dir\n")
    }
  }
}

object ProcessLogSpec {
  private def setting(name: String, default: Int) = sys.env.get(name).map(_.toInt).getOrElse(default)
  val lines: Int = setting("PROCESS_LOG_LINES", 20000)
  val reps: Int = setting("PROCESS_LOG_REPS", 40)

  /** A fixed payload makes a lost, merged or split character visible. */
  val payload = "abcdefghijklmnopqrstuvwxyz0123456789"
  def line(stream: String, n: Int) = s"$stream $n $payload"

  /** Arguments: line count, `both`, `out` or `err`, exit code. In `both` two processes write the streams concurrently. */
  val emitter: String =
    s"""n=$$1
       |lines() { awk -v n="$$n" -v tag="$$1" 'BEGIN { for (i = 0; i < n; i++) printf "%s %d $payload\\n", tag, i }'; }
       |case $$2 in
       |  both) lines out & lines err >&2 & wait ;;
       |  out) lines out ;;
       |  err) lines err >&2 ;;
       |esac
       |exit "$$3"
       |""".stripMargin

  private val Line = s"(out|err) (0|[1-9][0-9]*) $payload".r

  /** Everything wrong with `log` for `n` lines per stream in `streams`. Empty means each stream is complete and in order. */
  def violations(log: String, n: Int, streams: Seq[String]): Seq[String] = {
    val problems = Seq.newBuilder[String]
    if (log.nonEmpty && !log.endsWith("\n")) problems += "the log does not end with a newline"
    val rows = if (log.isEmpty) Array.empty[String] else log.stripSuffix("\n").split("\n", -1)
    val seen = scala.collection.mutable.LinkedHashMap[String, Vector[Int]]()
    for (row <- rows) row match {
      case Line(s, i) if streams.contains(s) => seen(s) = seen.getOrElse(s, Vector.empty) :+ i.toInt
      case _ => problems += s"bad line: ${row.take(120).map(c => if (c < ' ' || c > '~') '?' else c)}"
    }
    for (s <- streams) {
      val got = seen.getOrElse(s, Vector.empty)
      if (got != (0 until n).toVector) {
        val first = got.indices.find(k => k >= n || got(k) != k).getOrElse(got.size)
        problems += s"$s: ${got.size} lines, ${got.size - got.distinct.size} duplicates, first difference at line $first"
      }
    }
    problems.result()
  }
}

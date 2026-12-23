package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite

/** SL-A5 siblings: the shared log of `ProcessCapture` keeps each line whole when a tool writes to stdout
  * and stderr at once, and the four specs that run tools directly use it. */
class ProcessCaptureSpec extends AnyFunSuite {
  import ProcessCaptureSpec._

  private def withDir[T](body: File => T): T = {
    val dir = Files.createTempDirectory("process-capture").toFile
    def delete(f: File): Unit = { Option(f.listFiles).toSeq.flatten.foreach(delete); f.delete() }
    try {
      Files.write(new File(dir, "emit.sh").toPath, script.getBytes("UTF-8"))
      body(dir)
    } finally delete(dir)
  }

  /** `sh emit.sh N MODE CODE`: N numbered lines on stdout, stderr or both at once, then exit CODE. */
  private def emit(dir: File, n: Int, mode: String, code: Int = 0): (Int, String) =
    ProcessCapture(Seq("sh", "emit.sh", n.toString, mode, code.toString), dir)

  test("line checker: hand-checked logs") {
    def log(ls: String*) = ls.map(_ + "\n").mkString
    val o0 = line("out", 0); val o1 = line("out", 1); val e0 = line("err", 0); val e1 = line("err", 1)
    val both = Seq("out", "err")
    // Accepted: any interleaving of complete lines, each stream complete and in order.
    for (l <- Seq(log(o0, o1, e0, e1), log(e0, e1, o0, o1), log(o0, e0, o1, e1)))
      assert(violations(l, 2, both).isEmpty, l)
    assert(violations(log(o0, o1), 2, Seq("out")).isEmpty)
    assert(violations("", 0, both).isEmpty)
    // Rejected: each one is a fault seen with the shared StringBuilder, or a near miss.
    val bad = Seq(
      "missing line" -> log(o0, e0, e1),
      "duplicate" -> log(o0, o1, o1, e0, e1),
      "reordered" -> log(o1, o0, e0, e1),
      "merged" -> (o0 + e0 + "\n" + log(o1, e1)),
      "split" -> log(o0.take(5), o0.drop(5), o1, e0, e1),
      "changed character" -> log(o0, o1.replace("xyz", "xxz"), e0, e1),
      "NUL byte" -> log("\u0000" + o0, o1, e0, e1),
      "other stream" -> log(o0, e0),
      "no final newline" -> log(o0, o1, e0, e1).dropRight(1))
    for ((what, l) <- bad) {
      val streams = if (what == "other stream") Seq("out") else both
      val n = if (what == "other stream") 1 else 2
      assert(violations(l, n, streams).nonEmpty, what)
    }
  }

  test("positive control: exact text, empty output, stderr alone and a failing exit") {
    withDir { dir =>
      assert(ProcessCapture(Seq("printf", "a\\nb\\n"), dir) == (0 -> "a\nb\n"))
      assert(ProcessCapture(Seq("true"), dir) == (0 -> ""))
      // The proof specs need the code and the log of a failing tool, so a failure is returned.
      assert(ProcessCapture(Seq("sh", "-c", "echo refused >&2; exit 4"), dir) == (4 -> "refused\n"))
      val (code, log) = emit(dir, 5, "both")
      assert(code == 0 && violations(log, 5, Seq("out", "err")).isEmpty, log)
    }
  }

  test(s"concurrent stdout and stderr: $reps runs of 2 x $lines lines keep every line whole") {
    withDir { dir =>
      val failed = (1 to reps).flatMap { r =>
        val (code, log) = emit(dir, lines, "both")
        val v = (if (code == 0) Nil else Seq(s"exit $code")) ++ violations(log, lines, Seq("out", "err"))
        if (v.isEmpty) None else Some(s"run $r: ${v.size} problems, first ${v.take(3).mkString("; ")}")
      }
      assert(failed.isEmpty, s"${failed.size} of $reps runs corrupted the log\n${failed.take(5).mkString("\n")}")
    }
  }

  test("one stream alone and a failing exit after concurrent output") {
    withDir { dir =>
      for (s <- Seq("out", "err")) {
        val (code, log) = emit(dir, lines, s)
        assert(code == 0 && violations(log, lines, Seq(s)).isEmpty, s)
      }
      val (code, log) = emit(dir, lines, "both", 3)
      assert(code == 3)
      val v = violations(log, lines, Seq("out", "err"))
      assert(v.isEmpty, v.take(5).mkString("\n"))
    }
  }

  test("ShiftSpec, ProofSpec, SequentialProofSpec and MEM1Spec run tools only through ProcessCapture") {
    for (name <- Seq("ShiftSpec", "ProofSpec", "SequentialProofSpec", "MEM1Spec")) {
      val text = TestRun.text(new File(s"src/test/scala/spinallean/$name.scala"))
      assert(text.contains("ProcessCapture("), name)
      for (raw <- Seq("sys.process", "ProcessLogger", "Process(", ".!("))
        assert(!text.contains(raw), s"$name uses $raw directly")
    }
  }
}

object ProcessCaptureSpec {
  private def setting(name: String, default: Int) = sys.env.get(name).map(_.toInt).getOrElse(default)
  val reps: Int = setting("PROCESS_LOG_REPS", 40)
  val lines: Int = setting("PROCESS_LOG_LINES", 20000)

  /** A fixed payload, so a lost or repeated character is visible. */
  val payload = "abcdefghijklmnopqrstuvwxyz0123456789"
  def line(stream: String, n: Int) = s"$stream $n $payload"

  val script: String =
    """n=$1; mode=$2; code=$3
      |gen() { awk -v n="$n" -v s="$1" -v p="PAYLOAD" 'BEGIN { for (i = 0; i < n; i++) print s " " i " " p }'; }
      |case $mode in
      |  out) gen out ;;
      |  err) gen err >&2 ;;
      |  both) gen out & gen err >&2 & wait ;;
      |esac
      |exit "$code"
      |""".stripMargin.replace("PAYLOAD", payload)

  private val shape = ("""(out|err) (\d+) \Q""" + payload + """\E""").r

  /** Every problem in `log`, which must hold lines 0 to n-1 of each stream once and in order, each line
    * whole and ended by a newline. The interleaving of the streams is free. */
  def violations(log: String, n: Int, streams: Seq[String]): Seq[String] = {
    val problems = Seq.newBuilder[String]
    if (log.nonEmpty && !log.endsWith("\n")) problems += "no final newline"
    val seen = streams.map(_ -> Seq.newBuilder[Int]).toMap
    for (l <- log.split("\n", -1).dropRight(1)) l match {
      case shape(s, k) if seen.contains(s) => seen(s) += k.toInt
      case _                               => problems += s"bad line ${l.take(80).replace("\u0000", "\\0")}"
    }
    for ((s, b) <- seen) {
      val got = b.result()
      if (got != (0 until n)) {
        val bad = got.zipWithIndex.find { case (k, i) => k != i }
        problems += s"$s has ${got.size} of $n lines${bad.fold("")(x => s", first wrong at position ${x._2}: ${x._1}")}"
      }
    }
    problems.result()
  }
}

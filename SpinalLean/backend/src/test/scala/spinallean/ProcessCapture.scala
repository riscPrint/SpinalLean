package spinallean

import java.io.File

import scala.sys.process._

/** Runs a tool and keeps its exit code and one log of stdout and stderr, for ShiftSpec, ProofSpec,
  * SequentialProofSpec and MEM1Spec. Unlike `Equivalence.run`, a failing exit is returned, not raised.
  *
  * The logger reads each stream on its own thread. `StringBuffer.append` is synchronized, and each line
  * and its newline go in one call, so each complete line reaches the log atomically. The order of lines
  * from different streams depends on scheduling. `Process.!` joins both reader threads before it returns. */
object ProcessCapture {
  def apply(cmd: Seq[String], dir: File): (Int, String) = {
    val log = new StringBuffer
    def line(l: String): Unit = log.append(l + "\n")
    val code = Process(cmd, dir).!(ProcessLogger(line, line))
    (code, log.toString)
  }
}

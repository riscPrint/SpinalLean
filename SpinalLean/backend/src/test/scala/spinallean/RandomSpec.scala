package spinallean

import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

/** `SPINALLEAN_SEEDS=<first>:<count>` selects the seeds. `SPINALLEAN_SIZE` sets the node count. */
class RandomSpec extends AnyFunSuite {
  private val Array(first, count) = sys.env.getOrElse("SPINALLEAN_SEEDS", "1:8").split(":").map(_.toInt)
  private val size = sys.env.getOrElse("SPINALLEAN_SIZE", "40").toInt

  final case class Reduced(size: Int, node: Int, mismatch: Equivalence.Mismatch, report: LeanReport[RandomDesign])

  /** Runs one seed. On failure keeps only the logic of the first wrong node and runs it again. */
  private def run(name: String, seed: Int, tamper: LeanReport[_ <: Component] => Unit = _ => ()): Option[Reduced] = {
    def once(dir: String, size: Int, keep: Int => Boolean) = {
      val report = TestRun.config(dir).generateLeanWithVerilog(new RandomDesign(seed, size, keep))
      tamper(report)
      (report, Equivalence.check(report, seed))
    }
    val (_, bad) = once(name, size, _ => true)
    if (bad.isEmpty) None else {
      val node = bad.map(_.output.drop(1).toInt).min
      val (report, again) = once(name + "-reduced", node + 1, _ == node)
      assert(again.nonEmpty, s"seed $seed node $node fails only in the full design")
      Some(Reduced(node + 1, node, again.head, report))
    }
  }

  for (seed <- first until first + count) test(s"random design, seed $seed, $size nodes") {
    val failure = run(s"random-$seed", seed)
    assert(failure.isEmpty, failure.map(f => s"reduced to node ${f.node}: ${f.mismatch}, files in ${f.report.lean.getParent}"))
  }

  for (seed <- first until first + count) test(s"random sequential design, seed $seed, $size nodes") {
    val report = TestRun.sync(s"random-sequential-$seed").generateLeanWithVerilog(new RandomDesign(seed, size, registers = 8))
    val bad = SequentialEquivalence.check(report, seed)
    assert(bad.isEmpty, s"${bad.size} mismatches, first ${bad.headOption}, files in ${report.lean.getParent}")
  }

  test("a wrong Lean model is detected and reduced") {
    val failure = run("tampered", 3, { report =>
      val text = TestRun.text(report.lean)
      assert(text.contains("^^^"))
      Files.write(report.lean.toPath, text.replace("^^^", "|||").getBytes("UTF-8"))
    })
    assert(failure.nonEmpty)
    val kept = failure.get.report.design.top.signals.size
    info(s"reduced to node ${failure.get.node} with $kept of $size signals: ${failure.get.mismatch}")
    assert(kept < size)
  }
}

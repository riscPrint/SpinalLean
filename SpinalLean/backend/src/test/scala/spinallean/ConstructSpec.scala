package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

import scala.collection.mutable

object TestRun {
  /** One fresh directory per design, below `target/`, so elan finds the pinned `lean-toolchain`. */
  def config(name: String): SpinalConfig = {
    val dir = new File(s"target/lean-tests/$name")
    def delete(f: File): Unit = { Option(f.listFiles).toSeq.flatten.foreach(delete); f.delete() }
    delete(dir); dir.mkdirs()
    SpinalConfig(targetDirectory = dir.getPath)
  }
  /** SpinalHDL resets asynchronously by default. The sequential slice needs a synchronous reset. */
  def sync(name: String): SpinalConfig = config(name).copy(defaultConfigForClockDomains = ClockDomainConfig(resetKind = SYNC))
  def text(f: File): String = new String(Files.readAllBytes(f.toPath), "UTF-8")
}

class ConstructSpec extends AnyFunSuite {
  import Designs._
  private val covered = mutable.TreeMap[String, Int]()

  private def same(name: String)(gen: => Component): Unit = test(s"Lean matches Verilator: $name") {
    val report = TestRun.config(name).generateLean(gen)
    val bad = Equivalence.check(report, seed = name.hashCode)
    assert(bad.isEmpty, s"${bad.size} mismatches, first ${bad.headOption}")
    for ((k, n) <- report.design.coverage) covered(k) = covered.getOrElse(k, 0) + n
  }

  same("BoolOps")(new BoolOps)
  for (w <- Seq(2, 4, 33, 64, 65, 130)) same(s"UIntOps$w")(new UIntOps(w))
  for (w <- Seq(4, 33, 64, 65, 130)) same(s"SIntOps$w")(new SIntOps(w))
  for (w <- Seq(4, 64, 100)) same(s"BitsOps$w")(new BitsOps(w))
  same("Slices")(new Slices)
  same("Literals")(new Literals)
  same("Muxes")(new Muxes)
  same("Conditional")(new Conditional)
  same("Hierarchy")(new Hierarchy)
  same("Names")(new Names)
  same("Sharing")(new Sharing)
  same("AluShapes")(new AluShapes)

  import SequentialDesigns._
  private def traces(name: String)(gen: => Component): Unit = test(s"Lean matches Verilator over time: $name") {
    val report = TestRun.sync(name).generateLean(gen)
    val bad = SequentialEquivalence.check(report, seed = name.hashCode)
    assert(bad.isEmpty, s"${bad.size} mismatches, first ${bad.headOption}")
    for ((k, n) <- report.design.coverage) covered(k) = covered.getOrElse(k, 0) + n
  }

  traces("Counter")(new Counter)
  traces("Exchange")(new Exchange)
  traces("FreeRunning")(new FreeRunning)
  traces("RegisterShapes")(new RegisterShapes)
  traces("WideState")(new WideState)
  for (reset <- Seq(HIGH, LOW); enable <- Seq(HIGH, LOW)) traces(s"Controlled${reset}_$enable".replace("$", ""))(new Controlled(reset, enable))
  traces("Domains")(new Domains)
  traces("StatefulHierarchy")(new StatefulHierarchy)
  traces("StateNames")(new StateNames)

  test("every supported construct was compared with the RTL") {
    info(covered.map { case (k, n) => s"$k=$n" }.mkString(" "))
    assert((Support.constructs -- covered.keySet).toSeq.sorted == Nil)
  }
}

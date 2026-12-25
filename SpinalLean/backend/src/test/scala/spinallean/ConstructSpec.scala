package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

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

import scala.collection.mutable
import scala.concurrent.{Await, ExecutionContext, Future}
import scala.concurrent.duration.Duration

class ConstructSpec extends AnyFunSuite {
  import Designs._

  // Each suite instance must verify the complete registry before reporting any counts.
  private val coverage = new Coverage(ConstructSpec.fixtures)
  private val parallel = !sys.env.get("SBT_TEST_PARALLEL").exists(v => v == "0" || v.equalsIgnoreCase("false"))
  private val tasks = mutable.ListBuffer.empty[(String, () => Unit)]
  private lazy val runs: Map[String, Future[Unit]] = {
    implicit val ec: ExecutionContext = ExecutionContext.global
    tasks.toList.map { case (name, body) => name -> Future(body()) }.toMap
  }

  private def runFixture(name: String, label: String)(body: => Unit): Unit = {
    tasks += name -> (() => body)
    test(label) {
      if (parallel) Await.result(runs(name), Duration.Inf)
      else body
    }
  }

  private def same(name: String)(gen: => Component): Unit = runFixture(name, s"Lean matches Verilator: $name") {
    val report = TestRun.config(name).generateLeanWithVerilog(gen)
    coverage.compare(name, report.design.coverage) {
      Equivalence.check(report, seed = name.hashCode)
    }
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
  private def traces(name: String)(gen: => Component): Unit = runFixture(name, s"Lean matches Verilator over time: $name") {
    val report = TestRun.sync(name).generateLeanWithVerilog(gen)
    coverage.compare(name, report.design.coverage) {
      SequentialEquivalence.check(report, seed = name.hashCode)
    }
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
    val covered = coverage.totals
    info(covered.map { case (k, n) => s"$k=$n" }.mkString(" "))
    assert((Support.constructs -- covered.keySet).toSeq.sorted == Nil)
  }
}

object ConstructSpec {
  // Register names independently of the tests so a deleted comparison cannot go unnoticed.
  private val fixtures = Seq(
    "BoolOps", "UIntOps2", "UIntOps4", "UIntOps33", "UIntOps64", "UIntOps65", "UIntOps130",
    "SIntOps4", "SIntOps33", "SIntOps64", "SIntOps65", "SIntOps130", "BitsOps4", "BitsOps64", "BitsOps100",
    "Slices", "Literals", "Muxes", "Conditional", "Hierarchy", "Names", "Sharing", "AluShapes",
    "Counter", "Exchange", "FreeRunning", "RegisterShapes", "WideState",
    "ControlledHIGH_HIGH", "ControlledHIGH_LOW", "ControlledLOW_HIGH", "ControlledLOW_LOW",
    "Domains", "StatefulHierarchy", "StateNames")
}

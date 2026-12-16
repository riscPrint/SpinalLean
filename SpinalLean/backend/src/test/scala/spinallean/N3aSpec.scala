package spinallean

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

class N3aSpec extends AnyFunSuite {
  private class Gate(invert: Boolean) extends Component {
    val a = in Bool()
    val q = out Bool()
    q := (if (invert) !a else a)
  }

  test("a v1 report must come from the translated top even when both runs have the same names") {
    val first = SpinalLean.attach(TestRun.config("n3a-first"))
    val original = first.config.generateVerilog(new Gate(false))
    val second = SpinalLean.generate(TestRun.config("n3a-second"))(new Gate(true))
    val own = first.report(original)
    assert((own.spinal eq original) && (own.design.top.component eq original.toplevel))
    assert(!(original.toplevel eq second.spinal.toplevel))
    assert(original.toplevelName == second.spinal.toplevelName)
    assert(own.lean.getName == second.lean.getName && own.rtl.getName == second.rtl.getName)
    assert(TestRun.text(own.lean) != TestRun.text(second.lean))
    assert(Equivalence.check(own, 3L).isEmpty && Equivalence.check(second, 3L).isEmpty)

    def reject(report: SpinalReport[Gate]): Unit = {
      val error = intercept[IllegalArgumentException](first.report(report))
      assert(error.getMessage.contains("SpinalLean: report does not match the translated top"))
    }
    reject(second.spinal)
    reject(new SpinalReport[Gate]())
    reject(null)
    assert(first.report(original) == own)
  }

  // A caller can copy or override the configuration returned by attach.
  private def rejectRun(label: String, reason: String)(run: SpinalConfig => Unit): Unit =
    test(s"a v1 attachment refuses $label after invalidating the previous success") {
      val config = TestRun.config("n3a-" + label)
      val prior = SpinalLean.generate(config)(new Gate(false))
      val oldRtl = TestRun.text(prior.rtl)
      assert(prior.lean.isFile && prior.manifest.isFile)

      val attached = SpinalLean.attach(config)
      val error = intercept[IllegalArgumentException](run(attached.config))
      assert(error.getMessage.contains("SpinalLean: " + reason), error.toString)
      assert(!prior.manifest.exists && !prior.lean.exists, "old success survived naming")
      // A change to the RTL target can leave the old .v file unclaimed.
      val remaining = new java.io.File(config.targetDirectory).listFiles()
      assert(remaining.forall(f => f == prior.rtl && TestRun.text(f) == oldRtl))
      val refused = intercept[IllegalArgumentException](attached.report(new SpinalReport[Gate]()))
      assert(refused.getMessage.contains("SpinalLean: no design was generated"))
    }

  rejectRun("system-verilog", "only the Verilog back end is supported") { config =>
    config.generateSystemVerilog(new Gate(false))
  }
  rejectRun("multiple-files", "oneFilePerComponent is not supported") { config =>
    config.copy(oneFilePerComponent = true).generateVerilog(new Gate(false))
  }
  rejectRun("merged-process", "mergeAsyncProcess must be false") { config =>
    config.copy(mergeAsyncProcess = true).generateVerilog(new Gate(false))
  }
  rejectRun("missing-bindings", "emitFullComponentBindings must be true") { config =>
    config.copy(emitFullComponentBindings = false).generateVerilog(new Gate(false))
  }
  rejectRun("manifest-conflict", "netlistFileName must name an RTL file") { config =>
    config.copy(netlistFileName = "Gate.spinallean.json").generateVerilog(new Gate(false))
  }
  rejectRun("lean-conflict", "netlistFileName must name an RTL file") { config =>
    config.copy(netlistFileName = "Gate.lean").generateVerilog(new Gate(false))
  }

  test("reserved file names include case variants and trailing separators") {
    for (name <- List("./Gate.SpinalLean.JSON/", "Gate.LEAN")) {
      val config = TestRun.config("n3a-reserved").copy(netlistFileName = name)
      val error = intercept[IllegalArgumentException](SpinalLean.attach(config))
      assert(error.getMessage.contains("SpinalLean: netlistFileName must name an RTL file"))
    }
  }
}

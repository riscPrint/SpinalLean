package spinallean

import java.io.File
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

/** Exercise the legacy entry points explicitly, including after native members appear. */
class OptionsSpec extends AnyFunSuite {
  private class Gate extends Component {
    val a, b = in Bool()
    val q = out Bool()
    q := a && !b
  }

  private def reject(label: String, reason: String)(change: SpinalConfig => SpinalConfig): Unit =
    test(s"v1 rejects $label before elaboration") {
      val cfg = change(TestRun.config("ir3-" + label))
      val dir = new File(cfg.targetDirectory)
      assert(dir.list().isEmpty)
      var calls = 0
      val error = intercept[IllegalArgumentException] {
        SpinalLean.generate(cfg) { calls += 1; new Gate }
      }
      assert(error.getMessage.contains("SpinalLean: " + reason), error.toString)
      assert(calls == 0)
      assert(dir.list().isEmpty)
    }

  reject("VHDL", "only the Verilog back end is supported")(_.copy(mode = VHDL))
  reject("SystemVerilog", "only the Verilog back end is supported")(_.copy(mode = SystemVerilog))
  reject("partial", "emitFullComponentBindings must be true")(_.copy(emitFullComponentBindings = false))
  reject("merged", "mergeAsyncProcess must be false")(_.copy(mergeAsyncProcess = true))
  reject("split", "oneFilePerComponent is not supported")(_.copy(oneFilePerComponent = true))
  reject("filename", "netlistFileName must name an RTL file")(_.copy(netlistFileName = "Gate.lean"))

  test("default generation compares all four inputs and returns a complete pair") {
    val cfg = TestRun.config("ir3-default")
    var calls = 0
    val result = SpinalLean.generate(cfg) { calls += 1; new Gate }
    assert(calls == 1 && (result.spinal.toplevel eq result.design.top.component))
    assert(result.runId.isEmpty && result.lean.isFile && result.rtl.isFile)
    val doc = ujson.read(TestRun.text(result.manifest))
    assert(doc("schema").str == "spinallean.generated.v1" && doc("status").str == "GENERATED")
    assert(doc("lean")("file").str == "Gate.lean" && doc("rtl")("file").str == "Gate.v")
    assert(result.lean.getName == "Gate.lean" && result.rtl.getName == "Gate.v")
    assert(Equivalence.vectors(result.design.top.module.inputs, 3L).size == 4)
    assert(Equivalence.check(result, 3L).isEmpty)
  }

  test("a fresh attachment cannot use prior success if the generator fails before naming") {
    val cfg = TestRun.config("ir3-stale").copy(mode = Verilog, netlistFileName = "custom.v")
    val prior = SpinalLean.generate(cfg)(new Gate)
    assert(prior.rtl.getName == "custom.v")
    val files = List(prior.lean, prior.rtl, prior.manifest)
    val before = files.map(f => Files.readAllBytes(f.toPath))
    val current = SpinalLean.attach(cfg)
    val fault = new IllegalStateException("IR3 before naming")
    var calls = 0
    def broken(): Gate = { calls += 1; throw fault }
    val failure = intercept[Exception](current.config.generateVerilog(broken()))
    assert(Iterator.iterate(failure: Throwable)(_.getCause).takeWhile(_ != null).exists(_ eq fault))
    assert(calls == 1)
    // Old bytes can still look successful. They say nothing about this attempt.
    assert(files.zip(before).forall { case (f, bytes) => Files.readAllBytes(f.toPath).sameElements(bytes) })
    assert(ujson.read(TestRun.text(prior.manifest))("status").str == "GENERATED")
    val refused = intercept[IllegalArgumentException](current.report(prior.spinal))
    assert(refused.getMessage.contains("SpinalLean: no design was generated"))
  }
}

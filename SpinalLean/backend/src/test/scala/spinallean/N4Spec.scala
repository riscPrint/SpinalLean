package spinallean

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals.lean

import scala.jdk.CollectionConverters._

class N4Spec extends AnyFunSuite {
  test("exactly one emitter is loaded from the selected build") {
    val source = sys.env.get("RVW_SPINAL_SOURCE").exists(_.nonEmpty)
    val owner: Class[_] = if (source) classOf[Component] else SpinalLean.getClass
    val loader = getClass.getClassLoader
    for (name <- Seq("Translator", "LeanPhases", "LeanDesign", "ManifestWriter$", "LeanPrinter$")) {
      val cls = Class.forName(s"spinal.core.internals.lean.$name", false, loader)
      val path = cls.getName.replace('.', '/') + ".class"
      val copies = loader.getResources(path).asScala.toList
      assert(copies.size == 1, s"Expected one $path, found $copies")
      assert(cls.getProtectionDomain.getCodeSource.getLocation == owner.getProtectionDomain.getCodeSource.getLocation)
      assert(loader.getResource(s"spinallean/$name.class") == null, s"Stale spinallean.$name")
    }
  }

  private class PassThrough extends Component {
    val a = in Bool(); val declared = implicitly[sourcecode.Line].value
    val q = out Bool()
    q := a
  }

  test("v1 aliases share core types, preserve port origins and attach once") {
    val options: lean.LeanOptions = LeanOptions("Demo")
    val attached: LeanAttachment = SpinalLean.attach(TestRun.config("n4"), options)
    val report: lean.LeanReport[PassThrough] = attached.report(attached.config.generateVerilog(new PassThrough))
    val LeanReport(spinal, design, model, rtl, manifest, runId) = report
    val top: LeanModule = design.top.module
    assert(top.namespace == "Demo.PassThrough" && (spinal.toplevel eq design.top.component))
    assert(model.isFile && rtl.isFile && manifest.isFile)
    val port: Port = top.inputs.head
    assert(port.source.head.file == "N4Spec.scala" && port.source.head.line == spinal.toplevel.declared)
    val ports = ujson.read(TestRun.text(manifest))("ports").arr
    val frames = ports.head("source").arr
    assert(frames.head("line").num == spinal.toplevel.declared)
    assert(frames.map(_("class").str).toList == port.source.map(_.className).toList)
    assert(!port.source.exists(f => f.className.startsWith("spinal.core.internals.lean.") ||
      f.className.startsWith("spinallean.SpinalLean")))
    val generated = SpinalLean.generate(TestRun.config("n4-generate"), options) {
      val dut = new PassThrough
      lean.LeanTestAccess.prependFrame(dut.a, new StackTraceElement(
        SpinalLean.getClass.getName, "generate", "SpinalLean.scala", 1))
      dut
    }
    assert(runId.isEmpty && generated.runId.isEmpty)
    val fromFacade = generated.design.top.module.inputs.head.source
    assert(!fromFacade.exists(_.className.startsWith("spinallean.SpinalLean")), "facade frame leaked")
    assert(fromFacade.nonEmpty && fromFacade.head.line == generated.spinal.toplevel.declared)
    val retry = intercept[IllegalArgumentException](attached.config.generateVerilog(new PassThrough))
    assert(retry.getMessage.contains("elaborated twice"))
  }
}

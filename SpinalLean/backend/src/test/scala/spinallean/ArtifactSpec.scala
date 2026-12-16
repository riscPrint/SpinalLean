package spinallean

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinallean.SpinalLean._

/** Binding between the Lean model, the RTL, the manifest and the Scala source. */
class ArtifactSpec extends AnyFunSuite {
  private def graphName(r: LeanReport[_ <: Component]) = if (r.runId.isDefined) "name" else "rtl"

  test("one elaboration gives both artifacts and the RTL that SpinalHDL gives alone") {
    var elaborations = 0
    val r = TestRun.config("one").generateLeanWithVerilog { elaborations += 1; new Designs.Hierarchy }
    assert(elaborations == 1)
    val plain = TestRun.config("one-plain").generateVerilog(new Designs.Hierarchy)
    assert(TestRun.text(r.rtl) == plain.getRtlString())
  }

  test("output is deterministic") {
    val Seq(a, b) = Seq("same-a", "same-b").map(n => TestRun.config(n).generateLeanWithVerilog(new Designs.AluShapes))
    checkRepeated(a, b)
  }

  test("the manifest binds the files and the ports") {
    val r = TestRun.config("manifest").generateLeanWithVerilog(new Designs.AluShapes)
    val m = manifest(r)
    val ports = m("ports").arr.map { p =>
      if (r.runId.isDefined) assert(p("name").str == p("rtl").str)
      (p("rtl").str, p("direction").str, p("leanType").str)
    }.toSet
    assert(ports == Set(("fn", "in", "BitVec 5"), ("dw", "in", "BitVec 1"), ("in1", "in", "BitVec 64"), ("in2", "in", "BitVec 64"),
      ("o", "out", "BitVec 64"), ("less", "out", "Bool")))
    assert(!TestRun.text(r.manifest).contains(System.getProperty("user.home")))
  }

  test("a sequential manifest states the clock, the state and the controls") {
    val r = TestRun.sync("manifest-sequential").generateLeanWithVerilog(new SequentialDesigns.StatefulHierarchy)
    val m = manifest(r, sequential = true)
    assert(m("lean")("step").str.endsWith("StatefulHierarchy.step"))
    val s = m("sequential")
    assert(s("clock") == ujson.Obj(graphName(r) -> "clk", "edge" -> "rising") && s("initialState").str == "arbitrary")
    assert(m("ports").arr.map(_("rtl").str).toSet == Set("reset", "io_x", "io_y", "io_z")) // the clock is not a port of the model
    assert(s("components").arr.map(c => c("path").str -> c("registers").arr.map(_(graphName(r)).str).toList).toMap == Map(
      "StatefulHierarchy" -> List("count"), "StatefulHierarchy/pair" -> Nil,
      "StatefulHierarchy/pair/first" -> List("io_x_regNext"), "StatefulHierarchy/pair/second" -> List("io_x_regNext")))
    assert(s("components")(0)("registers")(0)("reset") == ujson.Obj(graphName(r) -> "reset", "active" -> "high"))
    val plain = TestRun.sync("manifest-sequential-plain").generateVerilog(new SequentialDesigns.StatefulHierarchy)
    assert(TestRun.text(r.rtl) == plain.getRtlString())
  }

  test("equal components share one Lean module and keep their own provenance") {
    val r = TestRun.config("share").generateLeanWithVerilog(new Designs.Hierarchy)
    val cs = manifest(r)("components").arr
    def of(path: String) = cs.find(_("path").str.endsWith(path)).get
    assert(of("middle_1/first")("namespace").str == of("middle_1/second")("namespace").str)
    assert(of("middle_1/first")("rtlModule").str == of("middle_1/second")("rtlModule").str)
    val childInputs = of("middle_1")("signals").arr.filter(_("kind").str == "childInput")
    assert(childInputs.map(p => (p("instance").str, p(graphName(r)).str)).toSet ==
      Set(("first", "io_x"), ("second", "io_x")))
    assert(of("other")("namespace").str != of("middle_1/first")("namespace").str)
    for (c <- cs) assert(TestRun.text(r.rtl).contains(s"module ${c("rtlModule").str} "))
  }

  test("signals, assignments and expressions lead back to Scala lines") {
    class Located extends Component {
      val a, b = in UInt (4 bits)
      val q = out UInt (4 bits); val declared = implicitly[sourcecode.Line].value
      val sum = a + b; val added = implicitly[sourcecode.Line].value
      q := sum ^ 3; val assigned = implicitly[sourcecode.Line].value
      when(a === 0) {
        q := b; val inWhen = implicitly[sourcecode.Line].value; q.addTag(new CommentTag(s"$inWhen"))
      }
    }
    val r = TestRun.config("located").generateLeanWithVerilog(new Located)
    val top = r.spinal.toplevel
    val signals = r.design.top.signals.map(s => s.rtl -> s).toMap
    assert(signals("q").source.head == SourceFrame(signals("q").source.head.className, signals("q").source.head.method, "ArtifactSpec.scala", top.declared))
    assert(signals("q").assignments.map(_.head.line) == Seq(top.assigned, top.assigned + 2))
    assert(signals("sum").expressions.map(_.line) == Seq(top.added))
    assert(r.design.top.module.inputs.forall(_.source.nonEmpty))
    assert(TestRun.text(r.lean).contains(s"ArtifactSpec.scala:${top.declared}"))
  }

  test("explicit v1 generation keeps the entire manifest deterministic") {
    val Seq(a, b) = Seq("v1-a", "v1-b").map(n => SpinalLean.generate(TestRun.config(n))(new Designs.AluShapes))
    assert(a.runId.isEmpty && b.runId.isEmpty)
    checkRepeated(a, b)
  }

  private def manifest(r: LeanReport[_ <: Component], sequential: Boolean = false): ujson.Value = {
    val m = ujson.read(TestRun.text(r.manifest))
    assert(m("status").str == "GENERATED" && m("top").str == r.spinal.toplevel.definitionName)
    r.runId match {
      case None =>
        assert(m("schema").str == (if (sequential) SpinalLean.sequentialSchema else SpinalLean.schema))
        assert(!m.obj.contains("runId"))
      case Some(id) =>
        val schema = if (sequential) "spinallean.generated.sequential.v2" else "spinallean.generated.v2"
        assert(m("schema").str == schema && m("mode").str == "lean+verilog")
        assert(id.version() == 4 && id.variant() == 2 && m("runId").str == id.toString)
    }
    for ((key, file) <- Seq("lean" -> r.lean, "rtl" -> r.rtl)) {
      assert(m(key)("file").str == file.getName)
      val sha = sys.process.Process(Seq("shasum", "-a", "256", file.getPath)).!!.take(64)
      assert(m(key)("sha256").str == sha)
    }
    m
  }

  private def checkRepeated(a: LeanReport[_ <: Component], b: LeanReport[_ <: Component]): Unit = {
    assert(TestRun.text(a.lean) == TestRun.text(b.lean))
    assert(TestRun.text(a.rtl) == TestRun.text(b.rtl))
    manifest(a)
    manifest(b)
    val first = TestRun.text(a.manifest)
    val second = TestRun.text(b.manifest)
    (a.runId, b.runId) match {
      case (None, None) => assert(first == second)
      case (Some(x), Some(y)) =>
        assert(x != y)
        // Replace only the checked runId value. Keep field order, whitespace and all other bytes.
        val field = """("runId"\s*:\s*")""" + x + "\""
        assert(first.replaceFirst(field, "$1" + y + "\"") == second)
      case _ => fail("paired runs returned different manifest versions")
    }
  }
}

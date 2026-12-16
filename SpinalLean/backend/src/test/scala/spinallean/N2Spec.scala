package spinallean

import java.io.File
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Files

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

class N2Spec extends AnyFunSuite {
  private val escaped = "out-\"\\\t\n-λ-😀.v"

  private def bytes(file: File) = Files.readAllBytes(file.toPath)
  private def render(m: ujson.Value) = (ujson.write(m, indent = 1) + "\n").getBytes(UTF_8)

  // Run these same public calls with the parent emitter to compare entire files.
  test("v1 bytes for ordered ports and an escaped RTL filename") {
    val c = TestRun.config("n2-ports").copy(netlistFileName = escaped)
    val r = SpinalLean.generate(c)(new Designs.AluShapes)
    val raw = bytes(r.manifest)
    val m = ujson.read(TestRun.text(r.manifest))
    assert(raw.sameElements(render(m)))
    assert(m("rtl")("file").str == escaped)
    val ports = m("ports").arr
    assert(ports.map(_("rtl").str).toList == List("fn", "dw", "in1", "in2", "o", "less"))
    val first = ports(0)
    ports(0) = ports(1)
    ports(1) = first
    assert(!raw.sameElements(render(m)))
    // An equivalent Unicode escape still breaks the byte contract.
    val alternate = TestRun.text(r.manifest).replace("λ", "\\u03bb")
    assert(ujson.read(alternate)("rtl")("file").str == escaped)
    assert(!raw.sameElements(alternate.getBytes(UTF_8)))
  }

  test("v1 bytes for a sequential hierarchy") {
    val r = SpinalLean.generate(TestRun.sync("n2-state"))(new SequentialDesigns.StatefulHierarchy)
    val m = ujson.read(TestRun.text(r.manifest))
    assert(m("schema").str == SpinalLean.sequentialSchema)
    assert(bytes(r.manifest).sameElements(render(m)))
  }

  test("v1 bytes for an unsupported design") {
    val c = TestRun.config("n2-refusal")
    class Divide extends Component {
      val a, b = in UInt (4 bits)
      val q = out UInt (4 bits)
      q := a / b
    }
    val e = intercept[UnsupportedDesignException](SpinalLean.generate(c)(new Divide))
    assert(e.problems.exists(_.construct == "Operator.UInt.Div"))
    val Seq(file) = new File(c.targetDirectory).listFiles().toList
    val m = ujson.read(TestRun.text(file))
    assert(m("status").str == "UNSUPPORTED")
    assert(bytes(file).sameElements(render(m)))
  }

  // Stop after InvalidatePrevious, before Translate clears all three output paths.
  private class Width(bad: Boolean) extends Component {
    setDefinitionName("Width")
    val a = in UInt (4 bits)
    val q = out UInt (4 bits)
    q := (if (bad) a.resize(5) else a)
  }

  test("v1 invalidation checks identity, basename and content independently") {
    val c = TestRun.config("n2-old").copy(netlistFileName = escaped)
    val r = SpinalLean.generate(c)(new Width(false))
    val old = TestRun.text(r.manifest)
    def retry(json: String, manifest: Boolean, lean: Boolean, rtl: Boolean): Unit = {
      Files.write(r.manifest.toPath, json.getBytes(UTF_8))
      intercept[SpinalExit](SpinalLean.generate(c)(new Width(true)))
      assert((r.manifest.exists, r.lean.exists, r.rtl.exists) == ((manifest, lean, rtl)))
    }
    for ((key, value) <- Seq("schema" -> "other", "top" -> "Other", "status" -> "UNSUPPORTED")) {
      val m = ujson.read(old)
      m(key) = value
      retry(ujson.write(m), true, true, true)
    }
    val changed = ujson.read(old)
    changed("lean")("file") = "../Width.lean"
    changed("rtl")("sha256") = "0" * 64
    retry(ujson.write(changed), false, true, true)
    Files.write(r.lean.toPath, "changed".getBytes(UTF_8))
    val seq = ujson.read(old)
    seq("schema") = SpinalLean.sequentialSchema
    retry(ujson.write(seq, escapeUnicode = true), false, true, false)
  }

  test("v1 corrupt input fails before deletion, metadata is checked only when used") {
    val c = TestRun.config("n2-corrupt")
    val r = SpinalLean.generate(c)(new Width(false))
    val old = TestRun.text(r.manifest)
    def fail(json: String): Unit = {
      Files.write(r.manifest.toPath, json.getBytes(UTF_8))
      val error = intercept[Exception](SpinalLean.generate(c)(new Width(true)))
      assert(!error.isInstanceOf[SpinalExit], "reached the width check")
    }
    val prefix = old.trim.dropRight(1) + ",\"extra\":"
    for (bad <- Seq("[1,]", "[1e+]", "01", "true false", "{\"x\":1,}", "\"\\q\"", "\"a\tb\"", "\"\\u12\"")) {
      val input = prefix + bad + "}"
      intercept[Exception](ujson.read(input))
      fail(input)
      assert(TestRun.text(r.manifest) == input && r.rtl.exists && r.lean.exists)
    }
    for (bad <- Seq(old + "x", "\r\n" + old, old.trim.dropRight(1), "{}", "[]", """{"schema":false}""")) {
      fail(bad)
      assert(TestRun.text(r.manifest) == bad && r.rtl.exists && r.lean.exists)
    }
    val m = ujson.read(old)
    m("rtl")("sha256") = ujson.Null
    fail(ujson.write(m))
    assert(!r.manifest.exists && !r.lean.exists && r.rtl.exists)
    m("lean") = ujson.Null
    m("rtl")("file") = "other.v"
    Files.write(r.manifest.toPath, render(m))
    intercept[SpinalExit](SpinalLean.generate(c)(new Width(true)))
    assert(!r.manifest.exists && !r.lean.exists && r.rtl.exists)
  }

  test("v1 reads escaped keys, ignores nested lookalikes and takes the last duplicate") {
    val c = TestRun.config("n2-duplicates")
    val r = SpinalLean.generate(c)(new Width(false))
    val suffix = ""","extra":[false,true,null,-1.25e+3,{"schema":"bad","top":"other"}]}"""
    val json = """{"top":"other",""" + TestRun.text(r.manifest).trim.drop(1).dropRight(1)
      .replace("\"top\"", "\"t\\u006fp\"") + suffix
    assert(ujson.read(json)("top").str == "Width")
    Files.write(r.manifest.toPath, json.getBytes(UTF_8))
    intercept[SpinalExit](SpinalLean.generate(c)(new Width(true)))
    assert(!r.manifest.exists && !r.lean.exists && !r.rtl.exists)
  }

  test("malformed v1 ownership fields cannot delete existing artifacts") {
    val c = TestRun.config("n2-legacy")
    val r = SpinalLean.generate(c)(new Width(false))
    val old = TestRun.text(r.manifest)
    val lean = bytes(r.lean)
    val rtl = bytes(r.rtl)
    val badEscape = old.replace("\"Width\"", "\"\\u0p57idth\"")
    // The old library gives an unrelated character here. Treat all invalid escapes as errors.
    assert(ujson.read(badEscape)("top").str != "Width")
    for (json <- Seq(badEscape, old.replace("\"Width\"", "\"\\uZZ57idth\""), " r\t" + old)) {
      Files.write(r.manifest.toPath, json.getBytes(UTF_8))
      val error = intercept[Exception](SpinalLean.generate(c)(new Width(true)))
      assert(TestRun.text(r.manifest) == json)
      assert(lean.sameElements(bytes(r.lean)) && rtl.sameElements(bytes(r.rtl)))
      assert(error.isInstanceOf[IllegalArgumentException] && error.getMessage.startsWith("Invalid manifest JSON"))
    }
  }

  test("diagnostics match the JSON oracle for every control character and Unicode") {
    val tricky = (0 to 31).map(_.toChar).mkString + "\"\\/λ😀\u007f\u2028\u2029"
    val problem = Unsupported(tricky, "path", tricky, Seq(SourceFrame("C", tricky, "T.scala", 7)))
    val expected = ujson.Obj("schema" -> SpinalLean.schema, "status" -> "UNSUPPORTED", "top" -> tricky,
      "tool" -> ujson.Obj("backend" -> SpinalLean.version, "spinalhdl" -> spinal.core.Info.version,
        "spinalhdlRevision" -> spinal.core.Info.gitHash),
      "unsupported" -> ujson.Arr(ujson.Obj("construct" -> tricky, "where" -> "path", "detail" -> tricky,
        "source" -> ujson.Arr(ujson.Obj("file" -> "T.scala", "line" -> 7, "class" -> "C", "method" -> tricky)))))
    assert(spinal.core.internals.lean.LeanTestAccess.unsupported(tricky, Seq(problem)).getBytes(UTF_8).sameElements(render(expected)))
  }
}

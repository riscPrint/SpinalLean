package spinallean
import org.scalatest.funsuite.AnyFunSuite
import spinal.core._

class ByteSurvey extends AnyFunSuite {
  private val unusual = Seq(
    "tab\tname.v", "back\\slash.v", "snow-雪.v", "quote\"name.v",
    "rocket-🚀.v", "ctrl-" + 5.toChar + ".v", "line\nname.v", "del-" + 127.toChar + ".v"
  )
  for (id <- 0 until 40) test(s"v1 corpus $id") {
    val name = "v1case" + id
    val c = TestRun.sync(name).copy(
      netlistFileName = unusual(id % unusual.size),
      headerWithRepoHash = false, headerWithDate = false,
      dontCareGenAsZero = (id & 2) == 2,
      allowOutOfRangeLiterals = (id & 4) == 4
    )
    val options = LeanOptions(namespace = "Demo.Model", provenanceDepth = id % 9)
    val r = SpinalLean.generate(c, options) {
      if (id % 5 == 0) new Designs.Hierarchy
      else if (id % 5 == 1) new SequentialDesigns.StatefulHierarchy
      else new RandomDesign(30300 + id, 36, registers = id % 3)
    }
    val initial = TestRun.text(r.manifest)
    val parsed = ujson.read(initial)
    assert(parsed("rtl")("file").str == r.rtl.getName)
    assert(parsed("top").str.nonEmpty)
    assert(parsed("ports").arr.size == r.design.top.module.inputs.size + r.design.top.module.outputs.size)
    assert(r.rtl.isFile && r.lean.isFile)
  }
}

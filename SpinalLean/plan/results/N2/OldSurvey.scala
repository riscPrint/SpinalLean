package spinallean
import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import java.io.File
import java.nio.file.{Files, StandardOpenOption}

class OldSurvey extends AnyFunSuite {
  class WidthMismatch(top: String) extends Component {
    setDefinitionName(top)
    val a = in UInt (4 bits)
    val q = out UInt (4 bits)
    q := a.resize(5)
  }

  for (id <- 0 until 40) test(s"invalidate legacy manifest $id") {
    val dir = new File("target/from-v1/v1case" + id)
    val f = dir.listFiles.find(_.getName.endsWith(".spinallean.json")).get
    val old = ujson.read(TestRun.text(f))
    val top = old("top").str
    val lean = new File(dir, old("lean")("file").str)
    val rtl = new File(dir, old("rtl")("file").str)
    val keepLean = id % 4 == 1
    val keepRtl = id % 4 == 3
    if (keepLean) Files.write(lean.toPath, Array[Byte](7), StandardOpenOption.APPEND)
    if (keepRtl) Files.write(rtl.toPath, Array[Byte](8), StandardOpenOption.APPEND)
    val fLean = Files.readAllBytes(lean.toPath)
    val fRtl = Files.readAllBytes(rtl.toPath)
    val cfg = SpinalConfig(targetDirectory = dir.getPath, netlistFileName = rtl.getName)
    intercept[SpinalExit](SpinalLean.generate(cfg)(new WidthMismatch(top)))
    assert(!f.exists)
    assert(lean.isFile == keepLean)
    if (keepLean) assert(fLean.sameElements(Files.readAllBytes(lean.toPath)))
    assert(rtl.isFile == keepRtl)
    if (keepRtl) assert(fRtl.sameElements(Files.readAllBytes(rtl.toPath)))
  }
}

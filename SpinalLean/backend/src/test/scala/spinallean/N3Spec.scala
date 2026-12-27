package spinallean

import java.io.{ByteArrayOutputStream, File, IOException}
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.{Files, FileSystemException}

import org.scalatest.funsuite.AnyFunSuite
import spinal.core._
import spinal.core.internals._

class N3Spec extends AnyFunSuite {
  private class Sum extends Component {
    val a = in UInt (5 bits)
    val b = in UInt (3 bits)
    val q = out UInt (5 bits)
    q := a + b
  }

  test("a checked graph writes the paired Lean bytes to memory without an RTL file") {
    val options = LeanOptions("Demo", provenanceDepth = 1)
    val translation = new lean.LeanTestAccess.Translation(options)
    val config = TestRun.config("n3-memory")
    val out = new ByteArrayOutputStream
    var design: LeanDesign = null
    var elaborations = 0
    config.phasesInserters += { phases =>
      translation.installProvenance(phases)
      // Use the real checks. Replace the boot sequence's printer before it can run.
      val checked = phases.indexWhere(_.isInstanceOf[PhaseGetInfoRTL])
      val print = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
      assert(checked >= 0 && print > checked)
      phases(print) = new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          design = translation(pc.topLevel)
          lean.LeanTestAccess.write(design)(bytes => out.write(bytes))
        }
      }
    }
    val report = config.generateVerilog { elaborations += 1; new Sum }
    assert(elaborations == 1 && (design.top.component eq report.toplevel))
    assert(design.coverage.contains("ResizeUInt"))
    assert(report.generatedSourcesPaths.isEmpty && new File(config.targetDirectory).list().isEmpty)
    val text = new String(out.toByteArray, UTF_8)
    assert(text.contains("namespace Demo.Sum") && text.contains("def eval") && text.contains("N3Spec.scala:"))
    val paired = SpinalLean.generate(TestRun.config("n3-paired"), options)(new Sum)
    assert(out.toByteArray.sameElements(Files.readAllBytes(paired.lean.toPath)))

    val fault = new IOException("sink failed")
    val error = intercept[IOException](lean.LeanTestAccess.write(design)(_ => throw fault))
    assert(error eq fault)
  }

  for (retry <- Seq(false, true)) test(s"a failed Lean file sink leaves no success, prior success = $retry") {
    val config = TestRun.config(s"n3-failure-$retry")
    val manifest = new File(config.targetDirectory, "Sum.spinallean.json")
    val lean = new File(config.targetDirectory, "Sum.lean")
    if (retry) {
      // Like the Rocket adapter, use only the attached config. Sealing must be automatic.
      SpinalLean.attach(config).config.generateVerilog(new Sum)
      assert(ujson.read(TestRun.text(manifest))("status").str == "GENERATED" && lean.isFile)
    }

    val attached = SpinalLean.attach(config)
    attached.config.phasesInserters += { phases =>
      val print = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
      // Fail the real sink after Prepare, without separating it from the printer.
      phases.insert(print + 2, new PhaseMisc {
        override def impl(pc: PhaseContext): Unit = {
          assert(!manifest.exists && !lean.exists)
          Files.createDirectory(lean.toPath) // Force the actual file write to fail, even as root.
        }
      })
    }
    val error = intercept[FileSystemException](attached.config.generateVerilog(new Sum))
    assert(error.getFile == lean.getPath)
    assert(!manifest.exists)
    intercept[IllegalArgumentException](attached.report(new SpinalReport[Sum]))
  }
}

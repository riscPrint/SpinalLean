package spinal.lib.misc.lean.riscv

import java.io.ByteArrayInputStream
import java.nio.charset.StandardCharsets.UTF_8
import java.nio.file.Paths
import scala.sys.process._
import spinal.lib.misc.lean.riscv.binding.Rv64Binding

object RV1Spec {
  private val top = "SyntheticPair"
  private val first = Map(
    "valid" -> "commit\"B\\ok\n", "order" -> "B_io_order", "insn" -> "B_io_insn",
    "trap" -> "B_io_trap", "halt" -> "B_io_halt", "intr" -> "B_io_intr",
    "mode" -> "B_io_mode", "ixl" -> "B_io_ixl",
    "rs1_addr" -> "B_io_rs1_addr", "rs2_addr" -> "B_io_rs2_addr", "rd_addr" -> "B_io_rd_addr",
    "rs1_rdata" -> "B_io_rs1_rdata", "rs2_rdata" -> "B_io_rs2_rdata", "rd_wdata" -> "B_io_rd_wdata",
    "pc_rdata" -> "B_io_pc_rdata", "pc_wdata" -> "B_io_pc_wdata", "mem_addr" -> "B_io_mem_addr",
    "mem_rmask" -> "B_io_mem_rmask", "mem_wmask" -> "B_io_mem_wmask",
    "mem_rdata" -> "B_io_mem_rdata", "mem_wdata" -> "B_io_mem_wdata"
  )
  private val second = Map(
    "valid" -> "A_io_valid", "order" -> "A_io_order", "insn" -> "A_io_insn",
    "trap" -> "A_io_trap", "halt" -> "A_io_halt", "intr" -> "A_io_intr",
    "mode" -> "A_io_mode", "ixl" -> "A_io_ixl",
    "rs1_addr" -> "A_io_rs1_addr", "rs2_addr" -> "A_io_rs2_addr", "rd_addr" -> "A_io_rd_addr",
    "rs1_rdata" -> "A_io_rs1_rdata", "rs2_rdata" -> "A_io_rs2_rdata", "rd_wdata" -> "A_io_rd_wdata",
    "pc_rdata" -> "A_io_pc_rdata", "pc_wdata" -> "A_io_pc_wdata", "mem_addr" -> "A_io_mem_addr",
    "mem_rmask" -> "A_io_mem_rmask", "mem_wmask" -> "A_io_mem_wmask",
    "mem_rdata" -> "A_io_mem_rdata", "mem_wdata" -> "A_io_mem_wdata"
  )

  private def reject(reason: String)(call: => String): Unit = {
    try {
      call
      sys.error("expected rejection: " + reason)
    } catch {
      case e: IllegalArgumentException => require(e.getMessage.contains(reason), e.getMessage)
    }
  }

  def main(args: Array[String]): Unit = {
    val channels = Vector(first, second)
    val binding = Rv64Binding.toJson(top, 2, channels)
    val missing = (second - "order").withDefaultValue("A_io_order")
    reject("channel 1 must bind exactly the RV64 fields") {
      Rv64Binding.toJson(top, 2, Vector(first, missing))
    }
    reject("channel count differs from reviewed retirement width") {
      Rv64Binding.toJson(top, 2, Vector(first))
    }
    reject("channel 1 must bind exactly the RV64 fields") {
      Rv64Binding.toJson(top, 2, Vector(first, second + ("extra" -> "unused")))
    }
    reject("channel 1 order: missing or reused port") {
      Rv64Binding.toJson(top, 2, Vector(first, second.updated("order", first("order"))))
    }
    reject("channel 1 order: missing or reused port") {
      Rv64Binding.toJson(top, 2, Vector(first, second.updated("order", "")))
    }
    reject("supply the reviewed top") { Rv64Binding.toJson("", 2, channels) }
    reject("channel count differs") { Rv64Binding.toJson(top, 0, Vector.empty) }

    // sbt forks in lib/. Also support running the test from the repository root.
    val script = Paths.get("SpinalLean/plan/results/RV1/roundtrip.py")
    val path = if (script.toFile.isFile) script else Paths.get("..").resolve(script)
    val check = Process(Seq("python3", "-B", path.toString))
    val status = (check #< new ByteArrayInputStream(binding.getBytes(UTF_8))).!
    require(status == 0, "RV1 round trip failed")
  }
}

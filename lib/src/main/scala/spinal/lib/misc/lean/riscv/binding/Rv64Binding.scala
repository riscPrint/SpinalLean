package spinal.lib.misc.lean.riscv.binding

/** Explicit spinallean.rvfi.rv64.v1 port names. The RVFI checker validates
  * directions and widths against a separate sequential manifest.
  */
object Rv64Binding {
  private val fields = Vector(
    "valid", "order", "insn", "trap", "halt", "intr", "mode", "ixl",
    "rs1_addr", "rs2_addr", "rd_addr", "rs1_rdata", "rs2_rdata", "rd_wdata",
    "pc_rdata", "pc_wdata", "mem_addr", "mem_rmask", "mem_wmask", "mem_rdata", "mem_wdata"
  )

  private def quote(value: String): String = {
    val out = new StringBuilder("\"")
    value.foreach {
      case '"'  => out.append("\\\"")
      case '\\' => out.append("\\\\")
      case c if c < ' ' || Character.isSurrogate(c) => out.append(f"\\u${c.toInt}%04x")
      case c => out.append(c)
    }
    out.append('"').toString
  }

  /** Supply the reviewed top and retirement width separately. Each channel
    * maps RVFI field names to distinct RTL output names, in retirement lane order.
    */
  def toJson(top: String, lanes: Int, channels: Seq[Map[String, String]]): String = {
    require(top != null && top.nonEmpty, "supply the reviewed top")
    require(lanes > 0 && channels != null && channels.size == lanes,
      "channel count differs from reviewed retirement width")

    val seen = scala.collection.mutable.Set.empty[String]
    val encoded = channels.zipWithIndex.map { case (channel, i) =>
      require(channel != null && channel.keysIterator.toSet == fields.toSet,
        s"channel $i must bind exactly the RV64 fields")
      fields.map { field =>
        val port = channel(field)
        require(port != null && port.nonEmpty && seen.add(port),
          s"channel $i $field: missing or reused port")
        quote(field) + ":" + quote(port)
      }.mkString("{", ",", "}")
    }.mkString("[", ",", "]")
    s"""{"schema":"spinallean.rvfi.rv64.v1","top":${quote(top)},"channels":$encoded}"""
  }
}

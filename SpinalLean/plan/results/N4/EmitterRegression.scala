package printerregression
import spinal.core._

class Stage(width: Int) extends Component {
  val a = in UInt(width bits)
  val b = in UInt(3 bits)
  val q = out UInt(width bits)
  val load = in Bool()
  val state = Reg(UInt(width bits)) init 3
  when(load) { state := a + b }
  q := state ^ a
}

class DetailedTop extends Component {
  val lanes = in Vec(UInt(10 bits), 4)
  val address = in UInt(2 bits)
  val offset = in UInt(3 bits)
  val load = in Bool()
  val result = out Bits(20 bits)
  val x = new Stage(10)
  val y = new Stage(10)
  x.a := lanes(address)
  y.a := lanes(~address)
  for (child <- Seq(x,y)) {
    child.b := offset
    child.load := load
  }
  result := y.q ## x.q
}

object GeneratePrinters extends App {
  for (sync <- Seq(false, true); lang <- Seq("v","sv","vhd")) {
    var called = 0
    def fresh() = { called += 1; new DetailedTop }
    val dir = args.head + "/" + (if(sync) "sync" else "default") + "/" + lang
    val cfg = SpinalConfig(targetDirectory=dir, headerWithRepoHash=false, headerWithDate=false,
        defaultConfigForClockDomains = if(sync) ClockDomainConfig(resetKind = SYNC) else ClockDomainConfig())
    val report = lang match {
      case "v" => cfg.generateVerilog(fresh())
      case "sv" => cfg.generateSystemVerilog(fresh())
      case "vhd" => cfg.generateVhdl(fresh())
    }
    assert(called == 1 && report.toplevelName == "DetailedTop")
    assert(report.generatedSourcesPaths.nonEmpty)
  }
}

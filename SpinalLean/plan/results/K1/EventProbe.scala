package spinallean

import spinal.core._

class EventProbe extends Component {
  val clk, resetN, sync, softRst, enableN, d = in Bool()
  val a, b, c = out Bool()
  val falling = new ClockingArea(ClockDomain(clk, resetN, softReset = softRst, clockEnable = enableN,
    config = ClockDomainConfig(clockEdge = FALLING, resetKind = ASYNC, resetActiveLevel = LOW,
      clockEnableActiveLevel = LOW))) {
    a := RegNext(d) init False
    c := RegNext(a)
  }
  val rising = new ClockingArea(ClockDomain(clk, sync, softReset = softRst, clockEnable = enableN,
    config = ClockDomainConfig(resetKind = SYNC, clockEnableActiveLevel = LOW))) {
    b := RegNext(d) init True
  }
}

object EmitEventProbe extends App {
  SpinalConfig(targetDirectory = "target/probe").generateVerilog(new EventProbe)
}

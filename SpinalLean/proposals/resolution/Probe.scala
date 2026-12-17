// IO1 fixtures. Each design is generated once as Verilog and once as VHDL.
import spinal.core._

object Kind extends SpinalEnum { val a, b, c = newElement() }

object Probe extends App {
  def gen(name: String)(design: => Component): Unit =
    for ((mode, ext) <- Seq(Verilog -> "v", VHDL -> "vhd")) {
      val status =
        try {
          SpinalConfig(mode = mode, netlistFileName = s"$name.$ext").generate(design.setDefinitionName(name))
          "ok"
        } catch { case e: Throwable => "refused " + e.getMessage.split('\n').map(_.trim).filter(_.nonEmpty).mkString(" ") }
      println(s"RESULT $name $ext $status")
    }

  // One conditional driver per type. The read goes through the resolved net.
  def single[T <: BaseType](name: String, t: HardType[T]): Unit = gen(name)(new Component {
    val en = in Bool()
    val d = in(t())
    val p = inout(Analog(t()))
    val r = out(t())
    when(en) { p.assignFrom(d) }
    r.assignFrom(p)
  })
  single("OneBool", Bool())
  single("OneBits", Bits(2 bits))
  single("OneUInt", UInt(2 bits))
  single("OneSInt", SInt(2 bits))
  single("OneEnum", Kind())
  single("InferredEnum", Kind(inferred))

  gen("EnumWire")(new Component {
    val p = inout(Analog(Kind()))
    val r = out(Kind())
    r := p
  })

  // Analog assignments never override each other.
  class Two extends Component { val en, a, b = in Bool(); val p = inout(Analog(Bool())) }
  gen("Override")(new Two { p := a; when(en) { p := b } })
  gen("SameScope")(new Two { p := a; p := b })
  gen("Exclusive")(new Two { when(en) { p := a } otherwise { p := b } })

  gen("Overlap")(new Component {
    val v = in Bits(2 bits)
    val p = inout(Analog(Bits(3 bits)))
    p(1 downto 0) := v
    p(2 downto 1) := v
  })

  gen("SelfLink")(new Component {
    val p = inout(Analog(Bits(2 bits)))
    p(0) := p(1)
  })

  gen("Slices")(new Component {
    val en = in Bool()
    val a = in Bits(3 bits)
    val p = inout(Analog(Bits(3 bits)))
    p(0) := a(0)
    when(en) { p(0) := a(1); p(2) := a(2) }
  })

  // Hierarchy. The drivers sit in two children.
  class Pad extends Component {
    val en, d = in Bool()
    val q = inout(Analog(Bool()))
    val o = out Bool()
    when(en) { q := d }
    o := q
  }
  class Pair extends Component {
    val en, a, fn, b = in Bool()
    val x, y = new Pad
    x.en := en; x.d := a; y.en := fn; y.d := b
  }
  gen("Children")(new Pair { val p = inout(Analog(Bool())); x.q := p; y.q := p })
  gen("Closed")(new Pair { val r = out Bool(); x.q := y.q; r := x.o })

  gen("Internal")(new Component {
    val en, a, fn, b = in Bool()
    val r = out Bool()
    val t = Analog(Bool())
    when(en) { t := a }
    when(fn) { t := b }
    r := t
  })

  // PhaseAnalog loses the condition on a connection between analog signals.
  gen("CondChild")(new Component {
    val en = in Bool()
    val p = inout(Analog(Bool()))
    val s = new Component { val q = inout(Analog(Bool())); q := True }
    when(en) { p := s.q }
  })
  gen("CondAlias")(new Component {
    val en, a = in Bool()
    val p = inout(Analog(Bool()))
    val t = Analog(Bool())
    t := a
    when(en) { p := t }
  })
  gen("CondLost")(new Component {
    val en = in Bool()
    val p = inout(Analog(Bool()))
    val r = out Bool()
    val t = Analog(Bool())
    when(en) { p := t }
    r := t
  })

  gen("Feedback")(new Component {
    val en = in Bool()
    val p = inout(Analog(Bool()))
    when(en) { p := !p }
  })

  // Directions other than inout.
  gen("OutPort")(new Component { val en, a = in Bool(); val p = out(Analog(Bool())); when(en) { p := a } })
  gen("InPort")(new Component { val p = in(Analog(Bool())); val r = out Bool(); r := p })
  gen("PlainInout")(new Component { val p = inout(Bool()) })
  gen("TwoPorts")(new Component { val p, q = inout(Analog(Bool())); p := q })
  gen("DynamicBit")(new Component {
    val a = in Bool()
    val i = in UInt(1 bits)
    val p = inout(Analog(Bits(2 bits)))
    p(i) := a
  })
}

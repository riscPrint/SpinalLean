package spinallean

import java.io.{ByteArrayOutputStream, File}
import java.nio.file.Files
import java.security.MessageDigest

import spinal.core._
import spinal.core.internals._
import spinallean.SpinalLean._

import scala.collection.mutable
import scala.util.{Failure, Success, Try}

/** Read the facts that the IP1 contract relies on from real black boxes. */
object BlackBoxProbe {
  val sync = ClockDomainConfig(resetKind = SYNC)

  class ExtDiv(width: Int, inline: String = null) extends BlackBox {
    val generic = new Generic { val WIDTH = width }
    val a, b = in UInt (width bits)
    val y = out UInt (width bits)
    addRTLPath("../proposals/blackbox/example/ExtDiv.v")
    if (inline != null) setInlineVerilog(inline)
  }

  class ExtSlot(mapReset: Boolean = true) extends BlackBox {
    val clk, rst, push, pop = in Bool ()
    val d = in Bits (4 bits)
    val full = out Bool ()
    val q = out Bits (4 bits)
    mapCurrentClockDomain(clk, if (mapReset) rst else null)
    addRTLPath("../proposals/blackbox/example/ExtSlot.v")
  }

  class Pass(name: String, noMerge: Boolean = false, inner: Boolean = false) extends Component {
    setDefinitionName(name, noMerge)
    val a = in UInt (4 bits)
    val y = out UInt (4 bits)
    val child = if (inner) new Pass("Inner") else null
    if (inner) { child.a := a; y := child.y } else y := a
  }

  /** The caller in example/sites.json. A fault changes one part that v1 must refuse. */
  class Top(fault: String = "") extends Component {
    val a, b = in UInt (4 bits)
    val req, take = in Bool ()
    val full = out Bool ()
    val q = out Bits (4 bits)
    val twin = if (fault == "component") new Pass("ExtDiv", noMerge = true) else null
    if (twin != null) twin.a := a
    val div = new ExtDiv(4, if (fault == "inline") text("../proposals/blackbox/example/name_only/ExtDiv.v") else null)
    val domain = if (Set("", "inline", "component")(fault)) ClockDomain.current else {
      val ck, rst, aux = in Bool ()
      val derived = Bool ()
      derived := (if (fault == "boxclock") div.y(0) else ck && aux)
      fault match {
        case "boot"                 => ClockDomain(ck, config = ClockDomainConfig(resetKind = BOOT))
        case "soft"                 => ClockDomain(ck, rst, softReset = aux, config = sync)
        case "async"                => ClockDomain(ck, rst, config = ClockDomainConfig(resetKind = ASYNC))
        case "gated" | "boxclock"   => ClockDomain(derived, rst, config = sync)
      }
    }
    val slot = domain(new ExtSlot(fault != "boot"))
    if (fault == "boot") slot.rst := False
    div.a := a
    div.b := b | 1
    slot.push := req && !slot.full
    slot.pop := take
    slot.d := div.y.asBits
    full := slot.full
    q := slot.q
  }

  // ---- extraction of sites v1 ----

  private def text(path: String) = new String(Files.readAllBytes(new File(path).toPath))
  private def quote(s: String) = "\"" + s + "\""
  private def obj(fs: (String, String)*) = fs.map { case (k, v) => quote(k) + ": " + v }.mkString("{", ", ", "}")
  private def arr(xs: Iterable[String]) = xs.mkString("[", ", ", "]")
  private def sha(f: File) =
    MessageDigest.getInstance("SHA-256").digest(Files.readAllBytes(f.toPath)).map(b => f"${b & 0xff}%02x").mkString
  private def pathOf(c: Component): String = if (c.parent == null) c.definitionName else pathOf(c.parent) + "/" + c.getName()
  private def level(high: Boolean) = quote(if (high) "high" else "low")

  /** The modules that the printer emits for components. It prints nothing below a black box. */
  def modules(c: Component): Set[String] = c match {
    case b: BlackBox if b.isBlackBox => Set()
    case _                           => c.children.flatMap(modules).toSet + c.definitionName
  }
  private def definitions(rtl: String) = "(?m)^module\\s+(\\w+)".r.findAllMatchIn(rtl).map(_.group(1)).toSet

  def sites(top: Component): String = {
    val boxes = mutable.ArrayBuffer[BlackBox]()
    def find(c: Component): Unit = { c match { case b: BlackBox => boxes += b; case _ => }; c.children.foreach(find) }
    find(top)

    /** The top-level input that reaches a clock pin through ports only. */
    def root(pin: BaseType): Option[BaseType] =
      if (!pin.isInput) None
      else if (pin.component eq top) Some(pin)
      else if (!pin.hasOnlyOneStatement) None
      else pin.head match {
        case s: DataAssignmentStatement if (s.target eq pin) && (s.parentScope eq pin.rootScopeStatement) =>
          s.source match { case up: BaseType => root(up); case _ => None }
        case _ => None
      }

    /** The pin level that is active after the polarity adapter of mapClockDomain. */
    def active(pin: Data, domainHigh: Boolean): Boolean = {
      def flip(e: Expression): Boolean = e match {
        case n: Operator.Bool.Not => !flip(n.source)
        case b: BaseType if !b.isInput && b.isComb && b.hasOnlyOneStatement => flip(b.head.source)
        case _ => false
      }
      flip(pin.asInstanceOf[Bool].head.source) ^ domainHigh
    }

    def clocking(b: BlackBox): (String, String) = {
      val cd = b.clockDomain
      // Spinal stores pins by domain signal. It does not store the mapped domain.
      b.pulledDataCache.get(cd.clock) match {
        case None => ("null", "null")
        case Some(clk) =>
          val edge = quote(if (cd.config.clockEdge == RISING) "rising" else "falling")
          val kind = quote(cd.config.resetKind match { case SYNC => "sync"; case ASYNC => "async"; case _ => "boot" })
          val reset = Option(cd.reset).flatMap(b.pulledDataCache.get).fold("null")(p =>
            obj("port" -> quote(p.getName()), "kind" -> kind, "active" -> level(active(p, cd.config.resetActiveLevel == HIGH))))
          val enable = Option(cd.clockEnable).flatMap(b.pulledDataCache.get).fold("null")(p =>
            obj("port" -> quote(p.getName()), "active" -> level(active(p, cd.config.clockEnableActiveLevel == HIGH))))
          (obj("clock" -> quote(clk.getName()), "edge" -> edge, "reset" -> reset, "enable" -> enable),
            obj("clock" -> root(clk.asInstanceOf[Bool]).fold("null")(p => quote(p.getName())), "edge" -> edge,
              "reset" -> cd.hasResetSignal.toString, "resetKind" -> kind, "softReset" -> cd.hasSoftResetSignal.toString,
              "enable" -> cd.hasClockEnableSignal.toString))
      }
    }

    def pin(bt: BaseType) = arr(Seq(quote(pathOf(bt.component)), quote(bt.getName())))
    /** Black box outputs that reach a box input without a register. */
    def sources(to: BaseType): Seq[BaseType] = {
      val seen = mutable.LinkedHashSet[BaseType]()
      def read(e: Expression): Unit = e match {
        case bt: BaseType => visit(bt)
        case _            => e.foreachDrivingExpression((x: Expression) => read(x))
      }
      def visit(bt: BaseType): Unit = if (seen.add(bt) && !bt.isReg && !(bt.isOutput && bt.component.isInstanceOf[BlackBox]))
        bt.foreachStatements { s =>
          s.foreachDrivingExpression(read(_))
          s.walkParentTreeStatementsUntilRootScope(_.foreachDrivingExpression(read(_)))
        }
      visit(to)
      seen.filter(bt => bt.isOutput && bt.component.isInstanceOf[BlackBox]).toSeq
    }

    val instances = boxes.map { b =>
      val parameters = b.genericElements.map {
        case (n, v: Int)     => n -> obj("type" -> quote("int"), "value" -> v.toString)
        case (n, v: Boolean) => n -> obj("type" -> quote("bool"), "value" -> v.toString)
        case (n, v: String)  => n -> obj("type" -> quote("string"), "value" -> quote(v))
        case (n, v)          => sys.error(s"no v1 meaning for parameter $n: ${v.getClass}")
      }
      val ports = b.getOrdredNodeIo.map { p =>
        val tpe = p match { case _: Bool => "Bool"; case _: UInt => "UInt"; case _: SInt => "SInt"; case _: Bits => "Bits" }
        obj("name" -> quote(p.getName()), "direction" -> quote(if (p.isInOut) "inout" else if (p.isInput) "in" else "out"),
          "type" -> quote(tpe), "width" -> p.getBitsWidth.toString)
      }
      val (pins, domain) = clocking(b)
      obj("path" -> quote(pathOf(b)), "module" -> quote(b.definitionName), "blackBox" -> b.isBlackBox.toString,
        "inline" -> (b.impl != null).toString,
        "parameters" -> obj(parameters.toSeq: _*), "sources" -> arr(b.listRTLPath.map(p => quote(sha(new File(p))))),
        "ports" -> arr(ports), "clocking" -> pins, "domain" -> domain)
    }
    val paths = for (b <- boxes; to <- b.getOrdredNodeIo if to.isInput; from <- sources(to)) yield obj("from" -> pin(from), "to" -> pin(to))
    obj("schema" -> quote("spinallean.blackbox.sites.v1"), "top" -> quote(top.definitionName),
      "modules" -> arr(modules(top).toSeq.sorted.map(quote)),
      "instances" -> arr(instances), "paths" -> arr(paths))
  }

  // ---- behavior of the compiler ----

  class Wire(width: Int, name: String, setup: BlackBox => Unit = _ => ()) extends BlackBox {
    val a = in UInt (width bits)
    val y = out UInt (width bits)
    setBlackBoxName(name)
    setup(this)
  }

  class SameName extends Component {
    val a = in UInt (4 bits); val w = in UInt (8 bits)
    val y = out UInt (4 bits); val z = out UInt (8 bits)
    val one = new Wire(4, "Ext", _.setInlineVerilog("module Ext(input [3:0] a, output [3:0] y); assign y = a; endmodule"))
    val two = new Wire(8, "Ext", _.setInlineVerilog("module Ext(input [7:0] a, output [7:0] y); assign y = ~a; endmodule"))
    one.a := a; two.a := w; y := one.y; z := two.y
  }
  class One(setup: BlackBox => Unit, width: Int = 4) extends Component {
    val a = in UInt (width bits); val y = out UInt (width bits)
    val box = new Wire(width, "Ext", setup)
    box.a := a; y := box.y
  }
  /** A component and a black box with one name, in either order. */
  class Twin(boxFirst: Boolean, noMerge: Boolean) extends Component {
    val a = in UInt (4 bits); val y, z = out UInt (4 bits)
    def addBox() = { val box = new Wire(4, "Ext"); box.a := a; y := box.y }
    if (boxFirst) addBox()
    val twin = new Pass("Ext", noMerge)
    twin.a := a; z := twin.y
    if (!boxFirst) addBox()
  }
  /** Two equal components, each with a child. */
  class Nested extends Component {
    val a = in UInt (4 bits); val y, z = out UInt (4 bits)
    val one, two = new Pass("Outer", inner = true)
    one.a := a; two.a := a; y := one.y; z := two.y
  }
  class BoxLoop extends Component {
    val y = out UInt (4 bits)
    val box = new Wire(4, "Ext")
    box.a := box.y + 1; y := box.y
  }
  class LogicLoop extends Component {
    val y = out UInt (4 bits)
    val inner = new Component { val a = in UInt (4 bits); val y = out UInt (4 bits); y := a }
    inner.a := inner.y + 1; y := inner.y
  }
  class BodyBox extends BlackBox {
    val a = in UInt (4 bits); val y = out UInt (4 bits)
    y := a + 3
  }
  class WithBody(white: Boolean) extends Component {
    val a = in UInt (4 bits); val y = out UInt (4 bits)
    val box = new BodyBox
    if (white) box.clearBlackBox()
    box.a := a; y := box.y
  }
  class Clocked(map: Clocked => Unit) extends BlackBox {
    val clk, rst = in Bool ()
    val y = out UInt (4 bits)
    map(this)
  }
  class OnClock(config: ClockDomainConfig, enable: Boolean, map: Clocked => Unit, wire: Clocked => Unit = _ => ()) extends Component {
    val clk, rst, en = in Bool ()
    val y = out UInt (4 bits)
    val area = new ClockingArea(ClockDomain(clk, rst, clockEnable = if (enable) en else null, config = config)) {
      val box = new Clocked(map)
      wire(box)
      y := RegNext(box.y)
    }
  }
  class Renamed extends Component {
    val board = in Bool ()
    val y = out UInt (4 bits)
    val inner = new Component {
      val ck = in Bool ()
      val y = out UInt (4 bits)
      val box = ClockDomain(ck, config = sync)(new Clocked(b => b.mapCurrentClockDomain(b.clk)))
      box.rst := False
      y := box.y
    }
    inner.ck := board; y := inner.y
  }
  class Crossing(tagged: Boolean) extends Component {
    val c1, c2 = in Bool ()
    val y = out UInt (4 bits)
    val d1 = ClockDomain(c1, config = sync); val d2 = ClockDomain(c2, config = sync)
    val one = new ClockingArea(d1) {
      val box = new Clocked(b => { b.mapCurrentClockDomain(b.clk); if (tagged) b.setIoCd() })
      box.rst := False
    }
    val two = new ClockingArea(d2) { y := RegNext(one.box.y) }
  }

  private def config(name: String) = {
    val dir = new File("target/ip1/" + name); dir.mkdirs()
    SpinalConfig(targetDirectory = dir.getPath, defaultConfigForClockDomains = sync)
  }
  private def rtl(name: String)(gen: => Component): Either[String, String] = {
    val log = new ByteArrayOutputStream
    Try(Console.withOut(log)(config(name).generateVerilog(gen))) match {
      case Success(r) => Right(new String(Files.readAllBytes(new File(r.generatedSourcesPaths.head).toPath)))
      case Failure(e) => Left(log.toString + e.getMessage)
    }
  }
  private def yes(b: Boolean) = if (b) "yes" else "no"
  private def count(s: String, p: String) = p.r.findAllIn(s).size

  def main(args: Array[String]): Unit = {
    val out = mutable.ArrayBuffer[String]()
    def fact(name: String, value: String): Unit = out += s"$name: $value"
    def accepted(r: Either[String, String]) = yes(r.isRight)

    val same = rtl("same")(new SameName)
    fact("two layouts with one module name", s"accepted=${accepted(same)} definitions=${count(same.toOption.get, "(?m)^module Ext\\b")}")
    val bare = rtl("bare")(new One(_ => ()))
    fact("no implementation", s"accepted=${accepted(bare)} definitions=${count(bare.toOption.get, "module Ext\\b")}")
    fact("missing source path", s"accepted=${accepted(rtl("missing")(new One(_.addRTLPath("no/such/Ext.v"))))}")
    fact("inline ports with another width", s"accepted=${accepted(rtl("width")(new One(_.setInlineVerilog("module Ext(input a, output y); endmodule"))))}")
    val body = rtl("body")(new WithBody(false)); val white = rtl("white")(new WithBody(true))
    fact("body of a black box", s"printed=${yes(body.toOption.get.contains("module BodyBox"))}")
    fact("body after clearBlackBox", s"printed=${yes(white.toOption.get.contains("module BodyBox"))}")

    val loop = rtl("loop")(new BoxLoop); val plain = rtl("plainloop")(new LogicLoop)
    fact("loop through a black box", s"accepted=${accepted(loop)}")
    fact("loop through a component", s"accepted=${accepted(plain)} diagnostic=${yes(plain.left.toOption.exists(_.contains("COMBINATORIAL LOOP")))}")

    def pins(r: Either[String, String]) = r.toOption.get.split("\n").filter(l => l.contains(".rst")).map(_.trim.replaceAll("\\s+", "")).mkString
    val full = (b: Clocked) => b.mapCurrentClockDomain(b.clk, b.rst)
    val a = rtl("sync")(new OnClock(sync, false, full)); val b = rtl("async")(new OnClock(ClockDomainConfig(resetKind = ASYNC), false, full))
    fact("sync and async domains", s"same reset pin wiring=${yes(pins(a) == pins(b))}")
    val f = rtl("falling")(new OnClock(ClockDomainConfig(clockEdge = FALLING, resetKind = SYNC), false, full))
    fact("falling edge domain", s"accepted=${accepted(f)}")
    val low = rtl("low")(new OnClock(sync, false, b => b.mapCurrentClockDomain(b.clk, b.rst, resetActiveLevel = LOW)))
    fact("active-low pin on an active-high domain", s"inverted=${yes(low.toOption.get.contains("(! rst)"))}")
    val noReset = rtl("noreset")(new OnClock(sync, false, b => b.mapCurrentClockDomain(b.clk), _.rst := False))
    fact("domain reset without a mapping", s"accepted=${accepted(noReset)}")
    val noEnable = rtl("noenable")(new OnClock(sync, true, full))
    fact("domain enable without a mapping", s"accepted=${accepted(noEnable)} diagnostic=${yes(noEnable.left.toOption.exists(_.contains("has clock enable")))}")
    val manual = rtl("manual")(new OnClock(sync, true, _ => (), b => { b.clk := ClockDomain.current.readClockWire; b.rst := False }))
    fact("domain enable with a manual clock wire", s"accepted=${accepted(manual)}")
    fact("crossing from an untagged output", s"accepted=${accepted(rtl("crossing")(new Crossing(false)))}")
    val tagged = rtl("tagged")(new Crossing(true))
    fact("crossing after setIoCd", s"accepted=${accepted(tagged)} diagnostic=${yes(tagged.left.toOption.exists(_.contains("CLOCK CROSSING VIOLATION")))}")

    val generics = rtl("generics")(new One(b => b.addGenerics("I" -> 5, "B" -> true, "S" -> "x", "R" -> VerilogValues("WIDTH+1"))))
    fact("parameters", "\\.\\w\\s*\\(([^)]*)\\)".r.findAllMatchIn(generics.toOption.get.split("Ext #")(1).split("box")(0)).map(_.group(1).trim).mkString(" "))

    for ((name, gen) <- Seq[(String, () => Component)]("box" -> (() => new One(_ => ())), "cleared box" -> (() => new WithBody(true)))) {
      val r = Try(Console.withOut(new ByteArrayOutputStream)(config("lean-" + name.replace(' ', '-')).generateLeanWithVerilog(gen())))
      fact(s"Lean emission with a $name", r match {
        case Failure(e: UnsupportedDesignException) => "refused=" + e.problems.map(_.construct).distinct.mkString(",")
        case other                                  => other.toString
      })
    }
    val both = rtl("both")(new Top("inline"))
    fact("source path and inline text", s"accepted=${accepted(both)} inline printed=${yes(both.toOption.get.contains("module ExtDiv"))}")
    fact("soft reset domain", s"accepted=${accepted(rtl("soft")(new Top("soft")))}")
    val renamed = ujson.read(sites(config("renamed").generateVerilog(new Renamed).toplevel))
    fact("clock through a child port", s"top input=${renamed("instances")(0)("domain")("clock").str}")
    for ((name, first, noMerge) <- Seq(("component before a black box", false, false), ("component after a black box", true, false),
        ("component with the default setDefinitionName", true, true))) {
      val r = rtl("twin")(new Twin(first, noMerge))
      fact(s"equal name, $name", s"accepted=${accepted(r)} component prints module Ext=${yes(definitions(r.toOption.get)("Ext"))}")
    }
    val nested = config("nested").generateVerilog(new Nested)
    val printed = definitions(text(nested.generatedSourcesPaths.head))
    fact("modules of equal and nested components", s"graph and RTL agree=${yes(modules(nested.toplevel) == printed)} printed=${printed.toSeq.sorted.mkString(",")}")
    Files.write(new File("target/ip1/facts.txt").toPath, (out.mkString("\n") + "\n").getBytes)

    for (fault <- Seq("", "inline", "boot", "soft", "async", "gated", "boxclock", "component")) {
      val report = config("top" + fault).generateVerilog(new Top(fault))
      val printed = definitions(text(report.generatedSourcesPaths.head))
      require(modules(report.toplevel) == (if (fault == "inline") printed - "ExtDiv" else printed), s"$fault: $printed")
      Files.write(new File(s"target/ip1/sites$fault.json").toPath, (sites(report.toplevel) + "\n").getBytes)
    }
  }
}

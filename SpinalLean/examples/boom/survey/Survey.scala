package bo1

import java.nio.file.{Files, Paths}
import java.util.{Collections, IdentityHashMap}

import spinal.core._
import spinal.core.internals._
import spinal.core.internals.lean.{Support, UnsupportedDesignException}

import boom.common.{BoomTileParams, SpinalBoomConfig}
import boom.system.{BoomFormalTop, GenFormal}

import scala.collection.mutable

/** Elaborates the pinned top once. Records the checked netlist, then lets the v1 emitter read the same netlist. */
object Survey {
  def main(args: Array[String]): Unit = {
    val out = args(0)
    implicit val p: rocketchip.config.Parameters = GenFormal.params()
    val tile = p.tile.asInstanceOf[BoomTileParams]
    // GenFormal drops the clock crossing check. This run keeps it.
    val config = SpinalBoomConfig(out)
    val recorder = new Recorder
    config.phasesInserters += { phases =>
      val printer = phases.indexWhere(_.isInstanceOf[PhaseVerilog])
      require(printer >= 0, "PhaseVerilog not found")
      phases.insert(printer, recorder)
    }
    // attach() inserts its translation directly before PhaseVerilog, hence directly after the recorder.
    val attached = spinallean.SpinalLean.attach(config)
    def causes(e: Throwable): List[Throwable] = if (e == null) Nil else e :: causes(e.getCause)
    val (result, count) =
      try { attached.report(attached.config.generateVerilog(new BoomFormalTop(GenFormal.resetVector))); ("GENERATED", 0) }
      catch {
        case e: Throwable => causes(e).collectFirst { case u: UnsupportedDesignException => u } match {
          case Some(u) => ("UNSUPPORTED", u.problems.size)
          case None    => throw e
        }
      }
    require(recorder.record != null, "the netlist was not recorded")
    val record = Seq("result" -> result, "problems" -> count, "elaborations" -> recorder.runs,
      "parameters" -> Seq("core" -> scalars(tile.core),
        "tile" -> scalars(tile).filterNot(_._1 == "core"), "system" -> Seq("paddrBits" -> p.system.paddrBits,
        "memoryMap" -> p.system.memoryMap.map(_.toString)), "resetVector" -> ("0x" + GenFormal.resetVector.toString(16)))) ++
      recorder.record
    Files.write(Paths.get(out, "survey.json"), (Json(record) + "\n").getBytes("UTF-8"))
    println(s"BO1 $result with $count problems")
  }

  /** Constructor parameters with a stable text form. Functions have none. */
  private def scalars(x: Product): Seq[(String, Any)] =
    x.productElementNames.zip(x.productIterator).collect {
      case (n, v: Boolean) => n -> v
      case (n, v: Int)     => n -> v
      case (n, v) if !v.isInstanceOf[Function2[_, _, _]] => n -> v.toString
    }.toSeq
}

/** Reads the netlist after all configured checks and immediately before translation. */
final class Recorder extends PhaseMisc {
  var runs = 0
  var record: Seq[(String, Any)] = null

  private def path(c: Component): String = if (c.parent == null) c.definitionName else path(c.parent) + "/" + c.getName()

  /** Follows an input to the top through single full port connections. */
  private def root(pin: BaseType): String =
    if (!pin.isInput) s"internal:${path(pin.component)}/${pin.getName()}"
    else if (pin.component.parent == null) pin.getName()
    else if (!pin.hasOnlyOneStatement) s"unresolved:${path(pin.component)}/${pin.getName()}"
    else pin.head match {
      case s: DataAssignmentStatement if s.source.isInstanceOf[BaseType] && (s.target eq pin) &&
        (s.parentScope eq pin.rootScopeStatement) => root(s.source.asInstanceOf[BaseType])
      case _ => s"unresolved:${path(pin.component)}/${pin.getName()}"
    }

  private def pin(c: Component, signal: BaseType): String =
    if (signal == null) null
    else c.pulledDataCache.get(signal).collect { case b: BaseType => root(b) }.getOrElse(s"unresolved:${path(c)}")

  private def domain(c: Component, cd: ClockDomain): Seq[(String, Any)] = Seq(
    "clock" -> pin(c, cd.clock), "edge" -> (if (cd.config.clockEdge == RISING) "rising" else "falling"),
    "reset" -> pin(c, cd.reset), "resetKind" -> (cd.config.resetKind match { case SYNC => "sync"; case ASYNC => "async"; case _ => "boot" }), "resetActive" -> (if (cd.config.resetActiveLevel == HIGH) "high" else "low"),
    "enable" -> pin(c, cd.clockEnable), "softReset" -> pin(c, cd.softReset))

  /** Clock nets, components with clocked statements but no register at or below them, and reads other than port connections. */
  private def clockUse(top: Component): Seq[(String, Any)] = {
    val nets = Collections.newSetFromMap(new IdentityHashMap[Expression, java.lang.Boolean]())
    val withoutRegisters = mutable.ArrayBuffer[Seq[(String, Any)]]()
    val reads = mutable.ArrayBuffer[String]()
    var clocks = Set[String]()
    def all(c: Component)(f: Component => Unit): Unit = { f(c); c.children.foreach(all(_)(f)) }
    all(top)(c => c.dslBody.walkStatements(_.foreachClockDomain(cd => clocks += pin(c, cd.clock))))
    all(top)(c => c.getAllIo.foreach(b => if (b.isInput && clocks(root(b))) nets.add(b)))
    def hasRegister(c: Component): Boolean = {
      var found = c.children.map(hasRegister).exists(x => x)
      val users = mutable.TreeMap[String, Int]()
      c.dslBody.walkStatements { s =>
        s match { case b: BaseType if b.isReg => found = true; case _ => }
        s.foreachClockDomain { _ => val id = Support.idOf(s.getClass); users(id) = users.getOrElse(id, 0) + 1 }
        s match {
          case a: DataAssignmentStatement if nets.contains(a.target) && nets.contains(a.source) => // a port connection
          case _ => s.walkExpression(e => if (nets.contains(e)) reads += s"${path(c)}: ${Support.idOf(s.getClass)}")
        }
      }
      if (!found && users.nonEmpty)
        withoutRegisters += Seq("component" -> path(c), "class" -> c.getClass.getName, "users" -> users.toSeq)
      found
    }
    hasRegister(top)
    Seq("clocks" -> clocks.toSeq.sorted, "ports" -> nets.size, "readsAsData" -> reads.toSeq, "clockedWithoutRegister" -> withoutRegisters.toSeq)
  }

  override def impl(pc: PhaseContext): Unit = {
    runs += 1
    val top = pc.topLevel.asInstanceOf[BoomFormalTop]
    val classes, statements, expressions = mutable.TreeMap[String, Int]().withDefaultValue(0)
    val clocked = mutable.LinkedHashMap[Seq[(String, Any)], mutable.SortedMap[String, Int]]()
    val memories = mutable.ArrayBuffer[Seq[(String, Any)]]()
    val blackBoxes = mutable.ArrayBuffer[String]()
    val seen = Collections.newSetFromMap(new IdentityHashMap[Expression, java.lang.Boolean]())
    var registers, registerBits, registersWithReset, powerOnValues = 0

    def walk(c: Component): Unit = {
      classes(c.getClass.getName) += 1
      if (c.isInstanceOf[BlackBox]) blackBoxes += path(c)
      c.dslBody.walkStatements { s =>
        s match {
          case b: BaseType => if (b.isReg) {
            registers += 1; registerBits += b.getBitsWidth
            if (b.hasInit) registersWithReset += 1
            if (b.hasTag(randomBoot) || b.getTag(classOf[SimInitTag]).nonEmpty) powerOnValues += 1
          }
          case _ => statements(Support.idOf(s.getClass)) += 1
        }
        s.foreachClockDomain { cd =>
          val kind = s match { case _: BaseType => "Register"; case _ => Support.idOf(s.getClass) }
          clocked.getOrElseUpdate(domain(c, cd), mutable.TreeMap[String, Int]().withDefaultValue(0))(kind) += 1
        }
        s.walkExpression {
          case _: Statement => // counted as a statement
          case e            => if (seen.add(e)) expressions(Support.idOf(e.getClass)) += 1
        }
        s match { case m: Mem[_] => memories += memory(c, m); case _ => }
      }
      c.children.foreach(walk)
    }
    walk(top)

    val ports = top.getOrdredNodeIo.map(b =>
      Seq("rtl" -> b.getName(), "direction" -> (if (b.isInput) "in" else if (b.isOutput) "out" else "inout"), "width" -> b.getBitsWidth))
    // The owner names the bundle here. No port name is searched.
    val retirement = top.io.rvfi.toSeq.map(_.elements.toSeq.map { case (field, d) =>
      val b = d.asInstanceOf[BaseType]
      Seq("field" -> field, "rtl" -> b.getName(), "direction" -> (if (b.isOutput) "out" else "in"), "width" -> b.getBitsWidth)
    })
    record = Seq("top" -> top.definitionName, "ports" -> ports.toSeq, "retirement" -> retirement,
      "clockDomains" -> clocked.toSeq.map { case (d, n) => d :+ ("users" -> n.toSeq) },
      "clockUse" -> clockUse(top),
      "registers" -> Seq("count" -> registers, "bits" -> registerBits, "withReset" -> registersWithReset, "powerOnValue" -> powerOnValues),
      "memories" -> memories.toSeq, "blackBoxes" -> blackBoxes.toSeq, "componentClasses" -> classes.toSeq,
      "statements" -> statements.toSeq, "expressions" -> expressions.toSeq)
  }

  private def memory(c: Component, m: Mem[_]): Seq[(String, Any)] = {
    val ports = mutable.ArrayBuffer[Seq[(String, Any)]]()
    def clock(cd: ClockDomain) = pin(c, cd.clock)
    m.foreachStatements {
      case r: MemReadAsync => ports += Seq("kind" -> "readAsync", "width" -> r.getWidth, "readUnderWrite" -> r.readUnderWrite.readUnderWriteString)
      case r: MemReadSync  => ports += Seq("kind" -> "readSync", "width" -> r.getWidth, "readUnderWrite" -> r.readUnderWrite.readUnderWriteString, "clock" -> clock(r.clockDomain))
      case w: MemWrite     => ports += Seq("kind" -> "write", "width" -> w.getWidth, "maskBits" -> (if (w.mask == null) 0 else w.mask.getWidth), "clock" -> clock(w.clockDomain))
      case x               => ports += Seq("kind" -> Support.idOf(x.getClass))
    }
    Seq("component" -> path(c), "name" -> m.getName(), "width" -> m.getWidth, "words" -> m.wordCount,
      "initialized" -> (m.initialContent != null), "randomBoot" -> m.hasTag(randomBoot), "ports" -> ports.toSeq)
  }
}

private object Json {
  def apply(x: Any): String = x match {
    case null                              => "null"
    case s: String                         => "\"" + s.flatMap { case '"' => "\\\""; case '\\' => "\\\\"; case c if c < ' ' => sys.error("control character"); case c => c.toString } + "\""
    case b: Boolean                        => b.toString
    case n: Int                            => n.toString
    case (xs: Seq[_]) if xs.nonEmpty && xs.forall(_.isInstanceOf[(_, _)]) =>
      xs.map { case (k, v) => s"${apply(k.toString)}: ${apply(v)}" }.mkString("{", ", ", "}")
    case xs: Seq[_]                        => xs.map(apply).mkString("[", ", ", "]")
  }
}

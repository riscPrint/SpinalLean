package spinal.core.internals.lean

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable
import scala.collection.mutable.ArrayBuffer

/** Finds the registers and checks that one rising top-level clock drives all of them.
  *
  * The model has no clock value. A clock that logic drives or reads therefore has no meaning. */
private[lean] final class Clocking(top: Component, provenance: Provenance, naming: Naming = Naming.Final) {
  private val found = ArrayBuffer[Unsupported]()
  private val nets = mutable.HashSet[BaseType]()
  private val stateful = mutable.HashSet[Component]()
  private val pins = mutable.HashMap[Component, BaseType]()
  private var root: BaseType = null

  def problems: Seq[Unsupported] = found.toList
  /** True for a port that carries the clock. */
  def isClock(net: BaseType): Boolean = nets(net)
  /** True if the component or one of its children holds a register. */
  def isStateful(c: Component): Boolean = stateful(c)
  def clockOf(c: Component): Option[BaseType] = pins.get(c)

  private def visit(c: Component): Unit = {
    c.children.foreach(visit)
    c.dslBody.walkStatements {
      case bt: BaseType if bt.isReg => register(c, bt)
      case _                        =>
    }
    if (c.children.exists(stateful)) stateful += c
  }

  private def register(c: Component, bt: BaseType): Unit = {
    stateful += c
    val cd = bt.clockDomain
    def reject(construct: String, detail: String): Unit =
      found += Unsupported(construct, Clocking.pathOf(c, naming), s"register ${naming(bt)}: $detail", provenance.of(bt))

    if (bt.isInput) reject("registered input", "an input cannot hold state")
    if (cd.config.clockEdge != RISING) reject("falling clock edge", "only the rising edge is supported")
    cd.config.resetKind match {
      case SYNC                        =>
      case ASYNC if !cd.hasResetSignal => // the RTL has no reset
      case ASYNC                       => reject("asynchronous reset", "state can change without a clock edge")
      case _                           => reject("boot reset", "it sets a power-on value")
    }
    if (cd.hasSoftResetSignal) reject("soft reset", "only the main synchronous reset is supported")
    if (bt.hasInit && !cd.hasResetSignal) reject("initial value without reset", "nothing loads it")
    if (bt.hasTag(randomBoot) || bt.getTag(classOf[SimInitTag]).nonEmpty)
      reject("power-on value", "the RTL sets it in simulation only")

    c.pulledDataCache.get(cd.clock).collect { case pin: BaseType => pin }.flatMap(path) match {
      case None => reject("derived clock", "the clock must be a top-level input that reaches the register through ports only")
      case Some(ports) =>
        if (root == null) root = ports.last
        if (root ne ports.last) reject("second clock", s"${naming(ports.last)} differs from ${naming(root)}")
        else for (p <- ports) { nets += p; pins(p.component) = p }
    }
  }

  /** The input ports from a register's clock pin up to the top level. */
  private def path(net: BaseType): Option[List[BaseType]] =
    if (!net.isInput) None
    else if (net.component.parent == null) Some(List(net))
    else if (!net.hasOnlyOneStatement) None
    else net.head match {
      case s: DataAssignmentStatement if (s.target eq net) && (s.parentScope eq net.rootScopeStatement) =>
        s.source match { case up: BaseType => path(up).map(net :: _); case _ => None }
      case _ => None
    }

  visit(top)
}

private[lean] object Clocking {
  def pathOf(c: Component, naming: Naming = Naming.Final): String =
    if (c.parent == null) naming.definition(c) else pathOf(c.parent, naming) + "/" + naming(c)
}

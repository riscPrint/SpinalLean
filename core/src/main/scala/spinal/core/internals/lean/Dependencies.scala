package spinal.core.internals.lean

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable

/** Whole-signal reads in the checked graph immediately before translation.
  * The result is structural. A read in either branch counts, even if the branch
  * is unreachable. The caller still needs the translator's value and driver checks.
  */
private[lean] object Dependencies {
  /** Each output maps to the local inputs it can read before the edge.
    * Keep port identities so a parent can connect the result to its own drivers.
    */
  def perOutput(c: Component, clocking: Clocking, provenance: Provenance): Map[BaseType, Set[BaseType]] = {
    if (clocking.problems.nonEmpty) throw new UnsupportedDesignException(clocking.problems)

    val memo = mutable.Map.empty[BaseType, Set[BaseType]]
    val active = mutable.Set.empty[BaseType]

    def reject(kind: String, detail: String, at: ContextUser): Nothing =
      throw new UnsupportedDesignException(List(Unsupported(kind, Clocking.pathOf(c), detail, provenance.of(at))))

    def inputs(bt: BaseType): Set[BaseType] = memo.getOrElseUpdate(bt, {
      val name = bt.getName()
      if (bt.component ne c) reject("hierarchy violation", s"no local driver for $name", bt)
      if (bt.isAnalog || bt.isInOut) reject("inout", name, bt)
      if (clocking.isClock(bt)) reject("clock used as data", name, bt)
      bt.getTypeObject match {
        case TypeBool | TypeBits | TypeUInt | TypeSInt =>
        case _ => reject(Support.idOf(bt.getClass), s"unsupported signal $name", bt)
      }

      if (bt.isInput) Set(bt)
      else if (bt.isReg) Set.empty[BaseType]
      else {
        if (!active.add(bt)) reject("combinational feedback", s"cycle through $name", bt)
        if (bt.dlcIsEmpty) reject("undriven signal", name, bt)
        if (bt.hasTag(noLatchCheck)) reject("noLatchCheck", s"cannot rule out stored state on $name", bt)
        val reads = Set.newBuilder[BaseType]
        def read(e: Expression, at: Statement): Unit = e match {
          case signal: BaseType => reads ++= inputs(signal)
          case lit: Literal if lit.hasPoison() => reject("poison literal", name, at)
          case _ =>
            val id = Support.idOf(e.getClass)
            if (!Support.expressions(id) && id != "SwitchStatementKeyBool")
              reject(id, s"unknown expression dependencies for $name", at)
            e.foreachDrivingExpression((child: Expression) => read(child, at))
        }

        bt.foreachStatements { a =>
          if (a.getClass != classOf[DataAssignmentStatement])
            reject(Support.idOf(a.getClass), s"unknown driver for $name", a)
          a.target match {
            case _: BaseType =>
            case t if !Support.statements(Support.idOf(t.getClass)) =>
              reject(Support.idOf(t.getClass), s"unknown write target for $name", a)
            case _ =>
          }
          // Includes floating write indices, but never the destination itself.
          a.foreachDrivingExpression(read(_, a))
          a.walkParentTreeStatementsUntilRootScope { tree =>
            val id = Support.idOf(tree.getClass)
            if (!Support.statements(id)) reject(id, s"unknown control for $name", tree)
            tree.foreachDrivingExpression(read(_, tree))
          }
        }
        active -= bt
        reads.result()
      }
    })

    if (c.isInstanceOf[BlackBox]) reject("BlackBox", c.definitionName, c)
    c.getOrdredNodeIo.filterNot(_.isInput).map(bt => bt -> inputs(bt)).toMap
  }
}

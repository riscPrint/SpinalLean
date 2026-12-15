package spinallean

import java.util.IdentityHashMap

import spinal.core._
import spinal.core.internals._

import scala.collection.mutable

/** One Scala call-stack frame. `file` is the bare file name, as the JVM records it. */
final case class SourceFrame(className: String, method: String, file: String, line: Int) {
  override def toString: String = s"$file:$line"
}

/** Compiler state that also records where each signal and statement was created.
  *
  * SpinalHDL keeps stack traces only for component classes listed before elaboration, which needs a
  * second elaboration to discover them. Every [[ContextUser]] takes an instance number when it is
  * created, so recording the trace there covers all of them in one elaboration. */
private[spinallean] class LocatedGlobalData(config: SpinalConfig) extends GlobalData(config) {
  private val traces = mutable.HashMap[Int, Throwable]()

  override def getInstanceCounter: Int = {
    val id = super.getInstanceCounter
    if (traces != null) traces(id) = new Throwable // null while the superclass constructor runs
    id
  }

  def traceOf(id: Int): Option[Throwable] = traces.get(id)
}

private[spinallean] final class Provenance(depth: Int) {
  private var data: LocatedGlobalData = null
  /** Expression -> instance number of the statement it was first assigned in. SpinalHDL later moves
    * the same expression objects into the statements that use them. */
  private val origins = new IdentityHashMap[Expression, Integer]()

  /** Runs first. Replaces the fresh compiler state before any component exists. */
  object Install extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = {
      require(pc.topLevel == null, "SpinalLean: provenance must be installed before elaboration")
      data = new LocatedGlobalData(pc.config)
      pc.config.applyToGlobalData(data)
      data.phaseContext = pc
      data.anonymSignalPrefix = pc.globalData.anonymSignalPrefix
      pc.globalData = data
      GlobalData.set(data)
    }
  }

  /** Runs directly after elaboration. */
  object RecordExpressions extends PhaseMisc {
    override def impl(pc: PhaseContext): Unit = pc.walkStatements { s =>
      val id = Integer.valueOf(s.getInstanceCounter)
      s.walkExpression {
        case _: BaseType => // has its own instance number
        case e           => if (!origins.containsKey(e)) origins.put(e, id)
      }
    }
  }

  private def frames(id: Int): Seq[SourceFrame] =
    data.traceOf(id).toSeq.flatMap { t =>
      ScalaLocated.filterStackTrace(t.getStackTrace).iterator
        .filter(f => f.getFileName != null && f.getLineNumber > 0 && !Provenance.hidden.exists(p => f.getClassName.startsWith(p)))
        .map(f => SourceFrame(f.getClassName, f.getMethodName, f.getFileName, f.getLineNumber))
        .take(depth).toList
    }

  def of(user: ContextUser): Seq[SourceFrame] = frames(user.getInstanceCounter)

  def of(e: Expression, enclosing: ContextUser): Seq[SourceFrame] = e match {
    case bt: BaseType => of(bt: ContextUser)
    case _ =>
      Option(origins.get(e)).map(id => frames(id.intValue)).filter(_.nonEmpty).getOrElse(of(enclosing))
  }
}

private object Provenance {
  val hidden = Seq("java.", "jdk.", "sun.", "spinal.idslplugin.", "spinallean.SpinalLean", "spinallean.Provenance", "spinallean.LocatedGlobalData", "org.scalatest.")
}

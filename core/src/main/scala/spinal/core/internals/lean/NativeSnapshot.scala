package spinal.core.internals.lean

import spinal.core.{BaseType, Component}

/** One checked translation. Components are in children-first order, including every use of shared code. */
private[lean] final class NativeSnapshot(val design: LeanDesign, val components: List[NativeSnapshot.Entry]) {
  def top: NativeSnapshot.Entry = components.last
}

private[lean] object NativeSnapshot {
  // Keep live references only for identity joins with the paired printer. Read names from the snapshot.
  final case class Pin(node: BaseType, port: Port)
  final case class Clock(node: BaseType, name: String, source: Seq[SourceFrame])

  /** Ports follow allocation order, excluding the clock. The shared module supplies code and a
    * namespace. Its port origins belong to its first instance. Use this entry for all local data.
    * A stateful child's slot is its binding's Lean field under this particular parent path. */
  final case class Entry(elaborated: Elaborated, path: String, definition: String, className: String,
                         source: Seq[SourceFrame], ports: List[Pin], clock: Option[Clock],
                         registers: List[Register], stateful: List[Instance]) {
    def component: Component = elaborated.component
    def module: LeanModule = elaborated.module
    def signals: Seq[Signal] = elaborated.signals
    def instances: Seq[Instance] = elaborated.instances
    def inputs: List[Pin] = ports.filter(_.port.isInput)
    def outputs: List[Pin] = ports.filterNot(_.port.isInput)
  }
}

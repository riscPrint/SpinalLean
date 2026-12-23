package spinal.core.internals.lean

import java.util.IdentityHashMap

import spinal.core.{Component, Nameable}

/** The names that the translation reads. Only [[Naming.Final]] reaches a published artifact. */
private[lean] trait Naming {
  /** The name of a signal or of a component instance. */
  def apply(node: Nameable): String
  def definition(c: Component): String
}

private[lean] object Naming {
  /** The SpinalHDL names at the time of the translation. */
  object Final extends Naming {
    def apply(node: Nameable): String = node.getName()
    def definition(c: Component): String = c.definitionName
  }
}

/** A fixed label for each object, shared by all translations that use this instance. Names then
  * cannot make two translations differ. They differ only where they read different objects or values. */
private[lean] final class IdentityNaming extends Naming {
  private val ids = new IdentityHashMap[AnyRef, Integer]()

  def id(node: AnyRef): Int = {
    val known = ids.get(node)
    if (known != null) known.intValue
    else { val next = ids.size; ids.put(node, Integer.valueOf(next)); next }
  }

  def apply(node: Nameable): String = "n" + id(node)
  def definition(c: Component): String = "d" + id(c)
}

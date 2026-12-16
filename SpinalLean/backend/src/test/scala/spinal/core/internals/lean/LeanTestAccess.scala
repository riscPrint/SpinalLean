package spinal.core.internals.lean

import spinal.core.Component
import spinal.core.internals.Phase

import scala.collection.mutable.ArrayBuffer

/** Keep phase and writer access in test scope. */
object LeanTestAccess {
  def translateClass: Class[_] = new LeanPhases(LeanOptions()).Translate.getClass

  def unsupported(top: String, problems: Seq[Unsupported]): String = ManifestWriter.unsupported(top, problems)

  final class Translation(options: LeanOptions) {
    private val translation = new LeanTranslation(options)
    def installProvenance(phases: ArrayBuffer[Phase]): Unit = translation.installProvenance(phases)
    def apply(top: Component): LeanDesign = translation(top)
  }

  def write(design: LeanDesign)(sink: Array[Byte] => Unit): Unit = LeanPrinter.write(design)(sink)
}

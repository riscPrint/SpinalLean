package spinallean

import spinal.core._
import spinal.core.internals.lean

/** Compatibility API for the paired v1 emitter. */
object SpinalLean {
  val version = lean.SpinalLean.version
  val schema = lean.SpinalLean.schema
  val sequentialSchema = lean.SpinalLean.sequentialSchema

  /** Adds `config.generateLean(new Top)`. */
  implicit final class SpinalLeanConfig(private val config: SpinalConfig) extends AnyVal {
    def generateLean[T <: Component](gen: => T): LeanReport[T] = SpinalLean.generate(config)(gen)
    def generateLean[T <: Component](options: LeanOptions)(gen: => T): LeanReport[T] = SpinalLean.generate(config, options)(gen)
  }

  /** Elaborates `gen` once and writes `<Top>.lean`, `<Top>.v` and `<Top>.spinallean.json`.
    * @throws UnsupportedDesignException before any RTL or Lean is written */
  def generate[T <: Component](config: SpinalConfig, options: LeanOptions = LeanOptions())(gen: => T): LeanReport[T] = {
    val attached = attach(config, options)
    attached.report(attached.config.generateVerilog(gen))
  }

  /** Installs the phases in a copy of `config`. Add other phase inserters before this call. */
  def attach(config: SpinalConfig, options: LeanOptions = LeanOptions()): LeanAttachment =
    lean.SpinalLean.attach(config, options)
}

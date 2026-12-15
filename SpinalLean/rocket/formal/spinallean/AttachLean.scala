package boom.spinallean

import spinal.core.SpinalConfig

/** Compiled separately so normal BOOM builds have no backend dependency. */
final class AttachLean extends (SpinalConfig => SpinalConfig) {
  override def apply(config: SpinalConfig): SpinalConfig = spinallean.SpinalLean.attach(config).config
}

import spinal.core.Component
import spinal.core.internals.lean

/** Source-compatible names for the model types and diagnostics defined in core. */
package object spinallean {
  type LeanOptions = lean.LeanOptions
  val LeanOptions = lean.LeanOptions
  type LeanReport[T <: Component] = lean.LeanReport[T]
  val LeanReport = lean.LeanReport
  type LeanAttachment = lean.LeanAttachment
  type LeanDesign = lean.LeanDesign
  val LeanDesign = lean.LeanDesign
  type LeanModule = lean.LeanModule
  type Elaborated = lean.Elaborated
  val Elaborated = lean.Elaborated
  type Instance = lean.Instance
  val Instance = lean.Instance
  type Register = lean.Register
  val Register = lean.Register
  type Control = lean.Control
  val Control = lean.Control
  type Signal = lean.Signal
  val Signal = lean.Signal
  type Port = lean.Port
  val Port = lean.Port
  type HwType = lean.HwType
  val HwType = lean.HwType
  type SourceFrame = lean.SourceFrame
  val SourceFrame = lean.SourceFrame
  type Unsupported = lean.Unsupported
  val Unsupported = lean.Unsupported
  type UnsupportedDesignException = lean.UnsupportedDesignException
  val Support = lean.Support
}

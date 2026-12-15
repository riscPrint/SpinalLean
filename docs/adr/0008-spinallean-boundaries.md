# Keep SpinalLean generation independent of proof search

Target native Lean generation in SpinalHDL. Keep search, certificate checking and RISC-V semantics in separate packages so ordinary hardware generation requires neither a Lean installation nor the workstation. A recipient must be able to check a certificate offline without Scala, the original generator or proof search.

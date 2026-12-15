-- expect: REJECTED bad: unapproved dependencies [assumed]
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

axiom assumed (a b : BitVec 64) : zeroExtendedAddw a b = sailAddw a b
theorem bad (a b : BitVec 64) : zeroExtendedAddw a b = sailAddw a b := assumed a b
#audit_extern bad

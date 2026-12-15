-- expect: REJECTED bad: unapproved dependencies [assumed]
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

axiom assumed (a b : BitVec 64) : swappedSub a b = sailSub a b
theorem bad (a b : BitVec 64) : swappedSub a b = sailSub a b := assumed a b
#audit_extern bad

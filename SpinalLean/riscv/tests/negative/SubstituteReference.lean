-- expect: REJECTED handWritten: it does not depend on LeanRV64D.Functions.execute_RTYPE
import SpinalLeanRiscv
import SpinalLeanRiscv.Audit
open SpinalLean

def handWritten (a b : BitVec 64) : BitVec 64 := a + b
#audit_uses handWritten => LeanRV64D.Functions.execute_RTYPE

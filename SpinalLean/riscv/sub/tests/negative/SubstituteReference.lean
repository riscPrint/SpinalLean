-- expect: REJECTED handWritten: it does not depend on LeanRV64D.Functions.execute_RTYPEW
import SpinalLeanRiscvSub
import SpinalLeanRiscv.Audit
open SpinalLean

def handWritten (a b : BitVec 64) : BitVec 64 := (a.setWidth 32 - b.setWidth 32).signExtend 64
#audit_uses handWritten => LeanRV64D.Functions.execute_RTYPEW

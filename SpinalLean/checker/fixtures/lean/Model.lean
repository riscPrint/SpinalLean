/-! Fixture hardware model. The SpinalHDL backend did not generate it. -/
namespace SpinalLean.Fixture

def aluOut (fn : BitVec 5) (dw : BitVec 1) (a b : BitVec 64) : BitVec 64 :=
  let sum := a + b
  if fn = 0#5 then (if dw = 1#1 then sum else (sum.setWidth 32).signExtend 64) else a

end SpinalLean.Fixture

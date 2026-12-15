/-! Fixture stand-ins. `specAdd` and `specAddw` are not generated Sail definitions. -/
namespace SpinalLean.Fixture

def specAdd (a b : BitVec 64) : BitVec 64 := BitVec.ofNat 64 (a.toNat + b.toNat)
def specAddw (a b : BitVec 64) : BitVec 64 :=
  (BitVec.extractLsb' 0 32 (a + b)).signExtend 64

def refAdd (a b : BitVec 64) : BitVec 64 := a + b
def refAddw (a b : BitVec 64) : BitVec 64 := (a.setWidth 32 + b.setWidth 32).signExtend 64

end SpinalLean.Fixture

import Std

/- Toolchain smoke test. No hardware or reference is bound here. -/
namespace WorkExample

def next (enable : Bool) (s : BitVec 4) : BitVec 4 :=
  if enable then s + 1 else s

theorem hold (s : BitVec 4) : next false s = s := rfl
theorem update (s : BitVec 4) : next true s = s + 1 := rfl
theorem wrongEnable : next true 0 ≠ (0 : BitVec 4) := by decide

#print axioms hold
#print axioms update
#print axioms wrongEnable

end WorkExample

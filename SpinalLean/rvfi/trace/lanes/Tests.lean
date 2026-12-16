import RvfiLanes

namespace SpinalLean.RVFI.Lanes.Tests

-- Synthetic register operations. Compute writes from the preceding register
-- file, without reading a result from the report.
structure AddImm where
  src : BitVec 5
  dst : BitVec 5
  imm : BitVec 64

def producer : Report AddImm := ⟨0, false, ⟨1, 5, 2⟩⟩
def consumer : Report AddImm := ⟨1, false, ⟨5, 6, 1⟩⟩

abbrev Registers := BitVec 5 → BitVec 64

def start : Registers := fun i => if i = 1 then 40 else if i = 5 then 7 else 0

def execute (regs : Registers) (event : Event AddImm) : Registers :=
  let op := event.report.payload
  fun i =>
    if i = op.dst ∧ i ≠ 0 ∧ event.report.trap = false then regs op.src + op.imm else regs i

def readX6 (events : List (Event AddImm)) := events.foldl execute start 6

def lane0 : Lane AddImm := ⟨true, consumer⟩
def lane1 : Lane AddImm := ⟨true, producer⟩
def merged := merge initial false lane0 lane1
def expected : State AddImm := ⟨0, false, 2, [⟨0, producer⟩, ⟨0, consumer⟩]⟩

example : merged = .ok expected := rfl
example : merge initial false lane1 lane0 = .ok expected := rfl
example : merged.map (fun s => readX6 s.events) = .ok 43 := rfl

-- Sorting by index reads the old x5. Keeping RV2 checks in lane order
-- instead rejects the legal cycle before the producer can retire.
def byIndex : List (Event AddImm) := [⟨0, lane0.report⟩, ⟨0, lane1.report⟩]
example : readX6 byIndex = 8 := rfl

#eval merged.toOption.map (fun s => (readX6 s.events).toNat)
#eval (readX6 byIndex).toNat

theorem refute_lane_index :
    merged.map (fun s => readX6 s.events) ≠ .ok (readX6 byIndex) := by
  intro same
  have bad : 43 = 8 := congrArg BitVec.toNat (Except.ok.inj same)
  exact (by decide : 43 ≠ 8) bad

example :
    (do let mid ← step initial ⟨false, true, consumer⟩
        step mid ⟨false, true, producer⟩) = .error ⟨0, 1⟩ := rfl

-- Two different payloads report the same expected order. Neither lane
-- alone would fail. Also check that a gap has a distinct diagnostic.
def duplicate := { consumer with order := 0 }
example : merge initial false ⟨true, duplicate⟩ ⟨true, producer⟩ =
    .error (.duplicate 0) := rfl
example : merge initial false ⟨true, duplicate⟩ ⟨false, producer⟩ =
    .ok ⟨0, false, 1, [⟨0, duplicate⟩]⟩ := rfl
example : merge initial false ⟨false, duplicate⟩ ⟨true, producer⟩ =
    .ok ⟨0, false, 1, [⟨0, producer⟩]⟩ := rfl
example : merge initial false ⟨true, { consumer with order := 2 }⟩ ⟨true, producer⟩ =
    .error (.order ⟨1, 2⟩) := rfl
example : merge expected false ⟨true, producer⟩ ⟨true, consumer⟩ =
    .error (.order ⟨2, 0⟩) := rfl

def trap := { consumer with trap := true }
example : merge initial false ⟨true, trap⟩ ⟨true, producer⟩ =
    .ok ⟨0, false, 2, [⟨0, producer⟩, ⟨0, trap⟩]⟩ := rfl
example : merge initial false ⟨false, trap⟩ ⟨false, producer⟩ = .ok initial := rfl

-- Held reset masks even duplicate orders. Preserve the prefix, then
-- append a fresh pair in the new epoch.
example :
    (do let s ← merge expected true ⟨true, producer⟩ ⟨true, duplicate⟩
        let t ← merge s true ⟨true, trap⟩ ⟨true, producer⟩
        merge t false ⟨true, consumer⟩ ⟨true, producer⟩) =
      .ok ⟨1, false, 2, expected.events ++ [⟨1, producer⟩, ⟨1, consumer⟩]⟩ := rfl

#print axioms reset_cycle
#print axioms idle
#print axioms low_exact
#print axioms high_exact
#print axioms both_exact
#print axioms reject_duplicate
#print axioms refute_lane_index

end SpinalLean.RVFI.Lanes.Tests

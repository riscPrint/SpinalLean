import AddInterface

/-! SL-A7. Equal-width binding swaps against the unchanged V0 contract.
    Run in SpinalLean/rvfi/refinement/interface with
    `lake env lean -DwarningAsError=true ../../../plan/results/SL-A7/Permutation.lean`.
    These theorems check the contract only. No fixture or hardware is involved. -/
namespace SpinalLean.RVFI.Add.SLA7

def swapPc (r : Report Payload) : Report Payload :=
  { r with payload := { r.payload with pc_rdata := r.payload.pc_wdata,
                                       pc_wdata := r.payload.pc_rdata } }

def swapSrc (r : Report Payload) : Report Payload :=
  { r with payload := { r.payload with rs1_rdata := r.payload.rs2_rdata,
                                       rs2_rdata := r.payload.rs1_rdata } }

/-- Read the hardware trap wire as valid and the hardware valid wire as trap. -/
def swapValidTrap (o : Output) : Output :=
  { o with valid := o.report.trap, report := { o.report with trap := o.valid } }

/-- Every event exposes a PC swap, because PC + 4 differs from PC. -/
theorem pc_swap_detected {old new : Arch} {w : Insn} {r : Report Payload}
    (h : Effect old new w r) : ¬ Effect old new w (swapPc r) := by
  intro g
  obtain ⟨-, -, -, -, -, -, -, -, -, -, -, -, -, hpc, hr, hw, -⟩ := h
  obtain ⟨-, -, -, -, -, -, -, -, -, -, -, -, -, -, gr, -⟩ := g
  simp only [swapPc] at gr
  rw [hw, hpc] at gr
  bv_omega

/-- A source data swap is invisible when both encoded sources hold equal values. -/
theorem src_swap_blind {old new : Arch} {w : Insn} {r : Report Payload}
    (same : old.x (w.extractLsb' 15 5) = old.x (w.extractLsb' 20 5)) :
    Effect old new w (swapSrc r) ↔ Effect old new w r := by
  simp only [Effect, swapSrc, same]
  constructor <;> rintro ⟨a1, a2, a3, a4, a5, a6, a7, a8, a9, a10, a11, rest⟩ <;>
    exact ⟨a1, a2, a3, a4, a5, a6, a7, a8, a9, a11, a10, rest⟩

/-- With distinct source values, a correct report becomes wrong after the swap. -/
theorem src_swap_detected {old new : Arch} {w : Insn} {r : Report Payload}
    (h : Effect old new w r)
    (diff : old.x (w.extractLsb' 15 5) ≠ old.x (w.extractLsb' 20 5)) :
    ¬ Effect old new w (swapSrc r) := by
  intro g
  obtain ⟨-, -, -, -, -, -, -, -, -, -, h2, -⟩ := h
  obtain ⟨-, -, -, -, -, -, -, -, -, g1, -⟩ := g
  simp only [swapSrc] at g1
  exact diff (g1.symm.trans h2)

/-- P0 example registers. -/
def regs : Reg → Word := fun k => if k = 1 then 7 else if k = 2 then 9 else BitVec.ofNat 64 k.toNat
def wrap : Arch := ⟨0xfffffffffffffffc, regs⟩

/-- add x1,x1,x2 with x1 = 7 and x2 = 9 at PC 2^64 - 4. -/
theorem x1_x2_detected {new : Arch} {r : Report Payload}
    (h : Effect wrap new 0x002080b3 r) : ¬ Effect wrap new 0x002080b3 (swapSrc r) :=
  src_swap_detected h (by decide)

theorem wrap_pc_detected {new : Arch} {r : Report Payload}
    (h : Effect wrap new 0x002080b3 r) : ¬ Effect wrap new 0x002080b3 (swapPc r) :=
  pc_swap_detected h

/-- add x0,x0,xj for j = 2..5 with x2 = 9 and xj = j otherwise, all nonzero. -/
theorem ntl_detected {new : Arch} {r : Report Payload} (j : Fin 4)
    (h : Effect wrap new (0x33 ||| ((BitVec.ofNat 32 (j.val + 2)) <<< 20)) r) :
    ¬ Effect wrap new (0x33 ||| ((BitVec.ofNat 32 (j.val + 2)) <<< 20)) (swapSrc r) := by
  apply src_swap_detected h
  clear h
  revert j
  decide

/-- Equal values: add x1,x1,x1 and add x0,x0,x0 are blind. -/
theorem alias_blind {new : Arch} {r : Report Payload} :
    (Effect wrap new 0x001080b3 (swapSrc r) ↔ Effect wrap new 0x001080b3 r) ∧
    (Effect wrap new 0x00000033 (swapSrc r) ↔ Effect wrap new 0x00000033 r) :=
  ⟨src_swap_blind (by decide), src_swap_blind (by decide)⟩

/-- A trap-low wire makes every swapped active edge a stutter. -/
theorem trap_low_stutters (e : Edge) (o : Output) (low : o.report.trap = false)
    (active : e.reset = false) : observe e (swapValidTrap o) = .stutter := by
  simp [observe, swapValidTrap, low, active]

/-- Junk trap high on a stutter becomes an event after the swap. -/
theorem junk_trap_is_event (e : Edge) (o : Output) (junk : o.report.trap = true)
    (active : e.reset = false) :
    observe e (swapValidTrap o) = .event { o.report with trap := o.valid } := by
  simp [observe, swapValidTrap, junk, active]

/-- Reset ignores every lane, swapped or not. -/
theorem reset_ignores (e : Edge) (o o' : Output) (rst : e.reset = true) :
    observe e o = observe e o' := by
  simp [observe, rst]

end SpinalLean.RVFI.Add.SLA7

open SpinalLean.RVFI.Add.SLA7 in
#print axioms pc_swap_detected
open SpinalLean.RVFI.Add.SLA7 in
#print axioms src_swap_blind
open SpinalLean.RVFI.Add.SLA7 in
#print axioms src_swap_detected
open SpinalLean.RVFI.Add.SLA7 in
#print axioms x1_x2_detected
open SpinalLean.RVFI.Add.SLA7 in
#print axioms wrap_pc_detected
open SpinalLean.RVFI.Add.SLA7 in
#print axioms ntl_detected
open SpinalLean.RVFI.Add.SLA7 in
#print axioms alias_blind
open SpinalLean.RVFI.Add.SLA7 in
#print axioms trap_low_stutters
open SpinalLean.RVFI.Add.SLA7 in
#print axioms junk_trap_is_event
open SpinalLean.RVFI.Add.SLA7 in
#print axioms reset_ignores

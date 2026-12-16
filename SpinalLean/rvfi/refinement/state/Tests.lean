import AddStart.Witness

namespace SpinalLean.RVFI.Add.Start.Tests
open Witness

-- add x1,x1,x2 at the final aligned address. All other words default.
def top : Word := 0xfffffffffffffffc

def image : Image where
  lookup p := if p = top then some 0x002080b3 else none
  legal := by
    intro p w h
    split at h
    · subst p
      cases h
      exact ⟨rfl, rfl, rfl, rfl⟩
    · cases h

def boot : Arch :=
  ⟨top, fun i => if i = 1 then 7 else if i = 2 then 9 else if i = 31 then -1 else 0⟩

def config : Epoch := ⟨boot, rfl, rfl, image, 2^64, by decide⟩
def other : Epoch := ⟨⟨0, fun _ => 0⟩, rfl, rfl, image, 1, by decide⟩
def power : Latch := ⟨13, fun _ => 99, some ⟨8, 0⟩, true⟩

-- A plausible write result on a masked reset edge is not a boot register.
def noise (value : Word) : Output := ⟨true, true, ⟨0, false, {
  insn := 0x002080b3, halt := false, intr := false, mode := 3, ixl := 2
  rs1_addr := 1, rs2_addr := 2, rd_addr := 1
  rs1_rdata := 7, rs2_rdata := 9, rd_wdata := value
  pc_rdata := top, pc_wdata := 0, mem_addr := 0
  mem_rmask := 0, mem_wmask := 0, mem_rdata := 0, mem_wdata := 0 }⟩⟩

def schedule := plan config 1 (fun _ => false)
def run (v : Word) := simulate schedule power (fun _ => noise v)

def seedFromReport (b : Boundary) (o : Output) : Boundary :=
  let p := o.report.payload
  { b with arch.x := fun i => if i = p.rd_addr then p.rd_wdata else b.arch.x i }

def before := initial schedule
def after := reload config before

-- The positive and negative cases share the run, schedule and projection.
-- Only the candidate reference changes. The contradiction is 7 = 16 at x1.
theorem reject_seed :
    Initial machine schedule power before ∧
    Advance (schedule.edge 0) 0 before ((run 16).output 0) after ∧
    Related machine ((run 16).state 1) 0 after ∧
    ¬ Initial machine schedule power (seedFromReport before ((run 16).output 0)) ∧
    ¬ Advance (schedule.edge 0) 0 before ((run 16).output 0)
      (seedFromReport after ((run 16).output 0)) ∧
    ¬ Related machine ((run 16).state 1) 0 (seedFromReport after ((run 16).output 0)) := by
  have good := reset_edge (run 16) 0 rfl before
  have wrong : (7 : Word) ≠ 16 := by decide
  refine ⟨initial_run (run 16), good.1, good.2, ?_, ?_, ?_⟩
  · intro h
    exact wrong (congrArg (fun b => b.arch.x 1) h.2.symm)
  · intro h
    exact wrong (congrArg (fun a : Arch => a.x 1) h.2.2.2.2.1.symm)
  · intro h
    exact wrong (congrArg (fun a : Arch => a.x 1) h.1)

-- Reset after accepting a serviced request. Change the boot and start again.
def restart : Schedule where
  edge t := if t < 2 then ⟨config, decide (t = 0), true⟩
            else ⟨other, decide (t = 2), false⟩
  starts := rfl
  stable := by
    intro t h
    match t with
    | 0 => rfl
    | 1 => rcases h with h|h <;> cases h
    | n+2 => rfl

def again := simulate restart power (fun _ => noise 16)
def pending := taken after true
def restarted := reload other pending

theorem second_reset :
    (again.state 2).request = some ⟨top, 0x002080b3⟩ ∧
    (again.state 2).serviced = true ∧
    Advance (restart.edge 2) 1 pending (again.output 2) restarted ∧
    Related machine (again.state 3) 0 restarted ∧
    restarted.trace.epoch = 2 ∧ (again.state 3).request = none ∧
    (again.state 3).serviced = false ∧
    (again.state 4).request = some ⟨0, 0x33⟩ := by
  have good := reset_edge again 2 rfl pending
  exact ⟨rfl, rfl, good.1, good.2, rfl, rfl, rfl, rfl⟩

theorem hints : IsAdd 0x00200033 ∧ IsAdd 0x00300033 ∧ IsAdd 0x00400033 ∧ IsAdd 0x00500033 := by
  repeat' first | constructor | rfl

#print axioms initial_run
#print axioms reset_advance
#print axioms first_request
#print axioms fetch_add
#print axioms reset_related_iff
#print axioms reset_exact
#print axioms count_reset
#print axioms release_drive
#print axioms reset_state
#print axioms reset_edge
#print axioms start_values
#print axioms release
#print axioms simulate
#print axioms reachable
#print axioms reject_seed
#print axioms second_reset
#print axioms hints

end SpinalLean.RVFI.Add.Start.Tests

open SpinalLean.RVFI.Add.Start.Tests

def main : IO Unit := do
  let r := run 16
  let h := r.state 2
  unless h.pc == top && h.regs 0 == 0 && h.regs 1 == 7 && h.regs 2 == 9 &&
      h.regs 31 == -1 && ((run 15).state 2).regs 1 == 7 do
    throw (IO.userError "boot mismatch")
  unless (r.output 2).ready && !(r.state 3).serviced &&
      (r.state 3).request.any (fun q => q.address == top && q.word == 0x002080b3) do
    throw (IO.userError "first request mismatch")
  IO.println "PASS held reset and first ADD acceptance without service"
  unless (again.state 2).serviced && (again.state 3).request.isNone &&
      (again.state 4).request.any (fun q => q.address == 0 && q.word == 0x33) do
    throw (IO.userError "restart mismatch")
  IO.println "PASS reset cancels service and reloads PC for default fetch"
  let bad := seedFromReport after (r.output 0)
  unless bad.arch.x 1 == 16 && bad.arch.x 1 != h.regs 1 do
    throw (IO.userError "seed fault escaped")
  IO.println s!"REJECT report seed at x1: boot {h.regs 1 |>.toNat}, seeded {bad.arch.x 1 |>.toNat}"

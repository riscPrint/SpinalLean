import AddRecurrent.Witness

namespace SpinalLean.RVFI.Add.Recurrent.Tests
open Progress Recurrent.Witness

-- Two dependent ADDs. The second must read the first one's result.
def image : Image where
  lookup p := if p = 0 ∨ p = 4 then some 0x002080b3 else none
  legal := by
    intro p w h
    split at h
    · next addr =>
      cases h
      rcases addr with rfl | rfl <;> exact ⟨rfl, rfl, rfl, rfl⟩
    · cases h

def boot : Arch := ⟨0, fun i => if i = 1 then 7 else if i = 2 then 9 else 0⟩
def first : Arch := ⟨4, fun i => if i = 1 then 16 else boot.x i⟩
def second : Arch := ⟨8, fun i => if i = 1 then 25 else first.x i⟩
def config : Epoch := ⟨boot, rfl, rfl, image, 2, by decide⟩
def q0 : Ticket := ⟨1, 0, ⟨0, 0x002080b3⟩⟩
def q1 : Ticket := ⟨1, 1, ⟨4, 0x002080b3⟩⟩

def report (order pc src result : Word) : Report Payload := ⟨order, false, {
  insn := 0x002080b3, halt := false, intr := false, mode := 3, ixl := 2
  rs1_addr := 1, rs2_addr := 2, rd_addr := 1
  rs1_rdata := src, rs2_rdata := 9, rd_wdata := result
  pc_rdata := pc, pc_wdata := pc + 4, mem_addr := 0
  mem_rmask := 0, mem_wmask := 0, mem_rdata := 0, mem_wdata := 0 }⟩

def grants : Nat → Bool
  | 3 => false
  | 0 | 1 | 2 | _+4 => true

def plan := Start.Witness.plan config 0 grants

theorem fair (t : Nat) (pos : 1 ≤ t) : plan.FairFrom t :=
  ⟨fun _ lo => decide_eq_false (Nat.not_le_of_gt (Nat.le_trans pos lo)),
   fun i _ => ⟨i+4, Nat.le_add_right i 4, rfl⟩⟩

def state (stuck : Bool) : Nat → Core
  | 0 => ⟨Progress.Witness.power, 9⟩
  | 1 => ⟨⟨boot, .empty⟩, 0⟩
  | 2 => ⟨⟨first, .done⟩, 1⟩
  | n+3 =>
    if stuck then ⟨⟨first, .done⟩, 1⟩
    else match n with
      | 0 => ⟨⟨first, .empty⟩, 1⟩
      | 1 => ⟨⟨first, .waiting q1.request⟩, 1⟩
      | 2 => ⟨⟨first, .delay q1.request⟩, 1⟩
      | 3 => ⟨⟨first, .send q1.request⟩, 1⟩
      | 4 => ⟨⟨second, .done⟩, 2⟩
      | _+5 => ⟨⟨second, .empty⟩, 2⟩

def index (stuck : Bool) : Nat → Nat
  | 0 | 1 => 0
  | 2 | 3 => 1
  | _+4 => if stuck then 1 else 2

def output (stuck : Bool) (t : Nat) :=
  (tick stuck (state stuck t) ((plan.edge t).drive (index stuck t))).output

theorem counts (stuck : Bool) (t : Nat) :
    accepted plan (fun i => (output stuck i).ready) t = index stuck t := by
  induction t with
  | zero => rfl
  | succ t ih =>
    rw [accepted, ih]
    match t with
    | 0 | 1 | 2 | 3 | n+4 => cases stuck <;> rfl

def run (stuck : Bool) : Run (Recurrent.Witness.machine stuck) plan where
  state := state stuck
  output := output stuck
  start := trivial
  steps := by
    intro t
    rw [driveAt, counts]
    match t with
    | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | n+8 => cases stuck <;> rfl

def one (pending : Option Pending) : Boundary :=
  ⟨config, first, ⟨1, false, 1, [⟨1, report 0 0 7 16⟩]⟩, pending⟩

def two : Boundary :=
  ⟨config, second, ⟨1, false, 2, [⟨1, report 0 0 7 16⟩, ⟨1, report 1 4 16 25⟩]⟩, none⟩

def reference (stuck : Bool) : Nat → Boundary
  | 0 => Start.initial plan
  | 1 => Start.reload config (Start.initial plan)
  | 2 | 3 => one none
  | n+4 =>
    if stuck then one none
    else match n with
      | 0 => one (some (q1.pending false))
      | 1 | 2 => one (some (q1.pending true))
      | _+3 => two

theorem safe (stuck : Bool) : Matches (run stuck) (reference stuck) := by
  refine ⟨Start.initial_run _, ?_⟩
  intro t
  change Advance _ (accepted _ (fun i => (output stuck i).ready) t) _ _ _ ∧
    Related _ _ (accepted _ (fun i => (output stuck i).ready) (t+1)) _
  rw [counts, counts]
  match t with
  | 0 =>
    exact ⟨Start.reset_advance _ rfl _ _ _, (Start.reset_related_iff _ _ _ _).mpr rfl⟩
  | 1 | 2 | 3 | 4 | 5 | 6 | 7 | n+8 =>
    cases stuck <;>
      repeat' first | rfl | exact Nat.le_refl _ | exact Nat.zero_le _ | exact Nat.le_succ _
                    | apply And.intro | exact fun _ => rfl | exact fun h => nomatch h

theorem first_event (stuck : Bool) :
    Handshake (run stuck) 1 ∧ EventAt (run stuck) (reference stuck) 1 q0 := by
  cases stuck <;> repeat' first | rfl | constructor

theorem positive :
    Ready (run false) (reference false) ∧ Retire (run false) (reference false) ∧
    Repeat (run false) (reference false) :=
  recurrent readiness (retirement false) (safe false)

theorem later_order :
    Idle (run false) (reference false) 2 ∧ ((run false).output 2).ready = false ∧
    Handshake (run false) 3 ∧ PendingAt (reference false) 4 q1 false ∧
    PendingAt (reference false) 5 q1 true ∧ EventAt (run false) (reference false) 6 q1 ∧
    Complete (run false) (reference false) 2 ∧ Complete (run false) (reference false) 4 := by
  refine ⟨⟨rfl, Nat.lt_succ_self 1⟩, rfl, rfl, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩, ?_,
    (positive.2.2 2 (fair 2 (by decide)) (Nat.lt_succ_self 1)).2,
    (positive.2.2 4 (fair 4 (by decide)) (Nat.lt_succ_self 1)).2⟩
  repeat' first | rfl | constructor

theorem stalled (i : Nat) (lo : 2 ≤ i) :
    (plan.edge i).offer (count (run true) i) = true ∧
    ((run true).output i).ready = false ∧ ((run true).output i).valid = false := by
  change (plan.edge i).offer (accepted _ (fun j => (output true j).ready) i) = true ∧ _
  rw [counts]
  match i with
  | 0 | 1 => contradiction
  | 2 | 3 | n+4 => exact ⟨rfl, rfl, rfl⟩

theorem reject_stall :
    plan.FairFrom 1 ∧ Matches (run true) (reference true) ∧
    EventAt (run true) (reference true) 1 q0 ∧ Retire (run true) (reference true) ∧
    Idle (run true) (reference true) 2 ∧ ¬ Ready (run true) (reference true) ∧
    ¬ Repeat (run true) (reference true) ∧ ¬ Nonempty (ReadyRank (Recurrent.Witness.machine true)) := by
  have idle : Idle (run true) (reference true) 2 := ⟨rfl, Nat.lt_succ_self 1⟩
  have no : ¬ Ready (run true) (reference true) := by
    intro ok
    obtain ⟨i, lo, take, _⟩ := ok 2 (fair 2 (by decide)) idle
    rw [Handshake, (stalled i lo).2.1, Bool.and_false] at take
    cases take
  refine ⟨fair 1 (by decide), safe true, (first_event true).2, retire (retirement true) (safe true),
    idle, no, ?_, ?_⟩
  · intro ok
    obtain ⟨i, lo, event, _⟩ := (ok 2 (fair 2 (by decide)) idle.2).1
    exact nomatch (stalled i lo).2.2.symm.trans event.2.1
  · rintro ⟨L⟩
    exact no (ready L (safe true))

#print axioms ready
#print axioms nextEvent
#print axioms complete
#print axioms repeat_of_progress
#print axioms recurrent
#print axioms readiness
#print axioms retirement
#print axioms fair
#print axioms counts
#print axioms run
#print axioms safe
#print axioms first_event
#print axioms positive
#print axioms later_order
#print axioms stalled
#print axioms reject_stall

end SpinalLean.RVFI.Add.Recurrent.Tests
open SpinalLean.RVFI.Add.Recurrent.Tests

def main : IO Unit := do
  for stuck in [false, true] do
    let a := (run stuck).output 1
    unless a.ready && a.valid && a.report.order == 0 && a.report.payload.rd_wdata == 16 do
      throw (IO.userError "order 0 mismatch")
  IO.println "PASS both machines retire order 0 on edge 1 with x1 = 16"
  let good := run false
  let b := good.output 6
  unless !(good.output 2).ready && (good.output 3).ready && !(grants 3) &&
      grants 4 && b.valid && b.report.order == 1 && b.report.payload.rs1_rdata == 16 &&
      b.report.payload.rd_wdata == 25 && (reference false 7).trace.nextOrder == 2 do
    throw (IO.userError "order 1 mismatch")
  IO.println "PASS wait on 2, accept on 3, grant on 4 and retire order 1 on 6 with x1 = 25"
  for i in [2:16] do
    let o := (run true).output i
    if o.ready || o.valid then throw (IO.userError "stall prefix mismatch")
  IO.println "REJECT permanent refusal after order 0 by stalled and reject_stall"

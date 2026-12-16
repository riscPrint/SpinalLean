import AddProgress.Witness

namespace SpinalLean.RVFI.Add.Progress.Tests
open Witness

-- ADD x1,x1,x2. The image and boot registers are independent of the lane.
def image : Image where
  lookup p := if p = 0 then some 0x002080b3 else none
  legal := by
    intro p w h
    split at h
    · subst p
      cases h
      exact ⟨rfl, rfl, rfl, rfl⟩
    · cases h

def boot : Arch := ⟨0, fun i => if i = 1 then 7 else if i = 2 then 9 else 0⟩
def config : Epoch := ⟨boot, rfl, rfl, image, 1, by decide⟩
def req : Request := ⟨0, 0x002080b3⟩
def ticket : Ticket := ⟨1, 0, req⟩
def result : Arch := ⟨4, fun i => if i = 1 then 16 else boot.x i⟩
def report : Report Payload := ⟨0, false, {
  insn := 0x002080b3, halt := false, intr := false, mode := 3, ixl := 2
  rs1_addr := 1, rs2_addr := 2, rd_addr := 1
  rs1_rdata := 7, rs2_rdata := 9, rd_wdata := 16
  pc_rdata := 0, pc_wdata := 4, mem_addr := 0
  mem_rmask := 0, mem_wmask := 0, mem_rdata := 0, mem_wdata := 0 }⟩

def grants (fast : Bool) : Nat → Bool
  | 1 => fast
  | 3 => true
  | _+6 => true
  | 0 | 2 | 4 | 5 => false

def plan (fast : Bool) := Start.Witness.plan config 0 (grants fast)

theorem fair (fast : Bool) (t : Nat) (pos : 1 ≤ t) : (plan fast).FairFrom t := by
  constructor
  · intro i lo
    exact decide_eq_false (Nat.not_le_of_gt (Nat.le_trans pos lo))
  · exact fun i _ => ⟨i+6, Nat.le_add_right i 6, rfl⟩

-- A closed form for the complete infinite run, including permanent silence
-- after the fault. Check every edge against the same deterministic tick.
def state (fast lose : Bool) : Nat → Slot
  | 0 => power
  | 1 => ⟨boot, .empty⟩
  | n+2 =>
    if fast then ⟨result, .done⟩
    else if lose then ⟨boot, .done⟩
    else match n with
      | 0 | 1 => ⟨boot, .waiting req⟩
      | 2 => ⟨boot, .delay req⟩
      | 3 => ⟨boot, .send req⟩
      | _+4 => ⟨result, .done⟩

def index : Nat → Nat
  | 0 | 1 => 0
  | _+2 => 1

def output (fast lose : Bool) (t : Nat) :=
  (tick lose (state fast lose t) (((plan fast).edge t).drive (index t))).output

theorem counts (fast lose : Bool) (t : Nat) :
    accepted (plan fast) (fun i => (output fast lose i).ready) t = index t := by
  induction t with
  | zero => rfl
  | succ t ih =>
    rw [accepted, ih]
    match t with
    | 0 => rfl
    | 1 => cases fast <;> rfl
    | n+2 => rfl

def run (fast lose : Bool) : Run (machine lose) (plan fast) where
  state := state fast lose
  output := output fast lose
  start := trivial
  steps := by
    intro t
    rw [driveAt, counts]
    match t with
    | 0 => rfl
    | 1 | 2 | 3 | 4 | 5 | n+6 => cases fast <;> cases lose <;> rfl

def waiting (b : Bool) : Boundary :=
  ⟨config, boot, ⟨1, false, 0, []⟩, some (ticket.pending b)⟩

def done : Boundary := ⟨config, result, ⟨1, false, 1, [⟨1, report⟩]⟩, none⟩

def reference (fast lose : Bool) : Nat → Boundary
  | 0 => Start.initial (plan fast)
  | 1 => Start.reload config (Start.initial (plan fast))
  | n+2 =>
    if fast then done
    else match n with
      | 0 | 1 => waiting false
      | 2 | 3 => waiting true
      | _+4 => if lose then waiting true else done

theorem safe (fast lose : Bool) : Matches (run fast lose) (reference fast lose) := by
  refine ⟨Start.initial_run _, ?_⟩
  intro t
  change Advance _ (accepted _ (fun i => (output fast lose i).ready) t) _ _ _ ∧
    Related _ _ (accepted _ (fun i => (output fast lose i).ready) (t+1)) _
  rw [counts, counts]
  match t with
  | 0 =>
    exact ⟨Start.reset_advance _ rfl _ _ _, (Start.reset_related_iff _ _ _ _).mpr rfl⟩
  | 1 | 2 | 3 | 4 | 5 | n+6 =>
    cases fast <;> cases lose <;>
      repeat' first | rfl | exact Nat.le_refl _ | exact Nat.zero_le _ | apply And.intro
                    | exact fun _ => rfl | exact fun h => nomatch h

theorem admissible (fast : Bool) :
    (plan fast).FairFrom 1 ∧ Matches (run fast false) (reference fast false) ∧
    Handshake (run fast false) 1 ∧
    ticketAt (run fast false) (reference fast false) 1 = ticket ∧
    Retires (run fast false) (reference fast false) 1 ticket := by
  have take : Handshake (run fast false) 1 := by cases fast <;> rfl
  have legal := fair fast 1 (Nat.le_refl _)
  exact ⟨legal, safe fast false, take, rfl, handshake certificate (safe fast false) legal take⟩

theorem immediate : EventAt (run true false) (reference true false) 1 ticket := by
  repeat' first | rfl | constructor

theorem delayed :
    PendingAt (reference false false) 2 ticket false ∧
    PendingAt (reference false false) 4 ticket true ∧
    ((plan false).edge 4).grant = false ∧
    ((run false false).output 4).valid = false ∧
    ((plan false).edge 5).grant = false ∧
    EventAt (run false false) (reference false false) 5 ticket ∧
    Retires (run false false) (reference false false) 4 ticket := by
  have held : PendingAt (reference false false) 4 ticket true := ⟨rfl, rfl⟩
  refine ⟨⟨rfl, rfl⟩, held, rfl, rfl, rfl, ?_, pending certificate (safe false false)
    (fair false 4 (by decide)) held⟩
  repeat' first | rfl | constructor

abbrev lost := run false true
abbrev history := reference false true

theorem silent_forever (i : Nat) (lo : 1 ≤ i) : (lost.output i).valid = false := by
  match i with
  | 0 => cases lo
  | 1 | n+2 => rfl

/-- The fault passes V0 forever. No finite timeout or failed build is used. -/
theorem reject_lost :
    (plan false).FairFrom 1 ∧ Matches lost history ∧ Handshake lost 1 ∧
    PendingAt history 4 ticket true ∧
    ¬ Retires lost history 1 ticket ∧ ¬ Retires lost history 4 ticket ∧
    ¬ Retire lost history ∧ ¬ Nonempty (Local (machine true)) := by
  have no : ¬ Retires lost history 1 ticket := by
    rintro ⟨i, lo, event, _⟩
    exact nomatch (silent_forever i lo).symm.trans event.2.1
  refine ⟨fair false 1 (by decide), safe false true, rfl, ⟨rfl, rfl⟩, no, ?_, ?_, ?_⟩
  · rintro ⟨i, lo, event, _⟩
    exact nomatch (silent_forever i (Nat.le_trans (by decide : 1 ≤ 4) lo)).symm.trans event.2.1
  · intro progress
    exact no ((progress 1 (fair false 1 (by decide))).1 rfl)
  · rintro ⟨L⟩
    exact no (handshake L (safe false true) (fair false 1 (by decide)) rfl)

#print axioms tracked
#print axioms serviced
#print axioms pending
#print axioms handshake
#print axioms retire
#print axioms certificate
#print axioms fair
#print axioms run
#print axioms safe
#print axioms admissible
#print axioms immediate
#print axioms delayed
#print axioms silent_forever
#print axioms reject_lost

end SpinalLean.RVFI.Add.Progress.Tests
open SpinalLean.RVFI.Add.Progress.Tests

def main : IO Unit := do
  let quick := (run true false).output 1
  unless quick.ready && quick.valid && quick.report.payload.rd_wdata == 16 do
    throw (IO.userError "immediate ADD mismatch")
  IO.println "PASS accept, grant and retire on edge 1 with x1 = 16"
  let slow := run false false
  unless (slow.output 1).ready && !(slow.output 1).valid &&
      (grants false 3) && !(grants false 4) && !(grants false 5) &&
      !(slow.output 4).valid && (slow.output 5).valid &&
      (slow.output 5).report.payload.rd_wdata == 16 do
    throw (IO.userError "delayed ADD mismatch")
  IO.println "PASS accept on 1, grant on 3, stall on 4 and retire on 5 with x1 = 16"
  unless (lost.output 1).ready && !(lost.output 5).valid &&
      (history 6).pending.any (fun p => p.serviced) && (grants false 6) do
    throw (IO.userError "lost request prefix mismatch")
  IO.println "REJECT lost request by reject_lost (silent_forever covers the infinite suffix)"

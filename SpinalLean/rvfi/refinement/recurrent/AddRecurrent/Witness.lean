import AddRecurrent
import AddProgress.Witness

/-! Reuse the V3 datapath and service delay. After sending, the good
    machine spends one cycle in done. The fault stays in done until reset. -/
namespace SpinalLean.RVFI.Add.Recurrent.Witness
open Progress Progress.Witness

structure Core where
  slot : Slot
  order : Word

def tick (stuck : Bool) (h : Core) (d : Drive) : Result Core :=
  let y := Progress.Witness.tick false h.slot d
  let o := { y.output with report.order := h.order }
  match d with
  | .reset _ => ⟨o, ⟨y.next, 0⟩⟩
  | .active .. =>
    let slot := match h.slot.phase with
      | .done => if stuck then y.next else { y.next with phase := .empty }
      | .empty | .waiting _ | .delay _ | .send _ => y.next
    ⟨o, ⟨slot, if o.valid then h.order + 1 else h.order⟩⟩

def machine (stuck : Bool) : Machine Core where
  powerOn _ := True
  feasible := ⟨⟨power, 0⟩, trivial⟩
  project h := h.slot.arch
  step h d y := y = tick stuck h d
  total _ _ := ⟨_, rfl⟩

def rank (h : Core) : Nat :=
  match h.slot.phase with
  | .waiting _ => 4
  | .delay _ => 3
  | .send _ => 2
  | .done => 1
  | .empty => 0

def readiness : ReadyRank (machine false) where
  rank := rank
  decline := by
    rintro ⟨⟨a, phase⟩, order⟩ pc w g y rfl low
    cases phase with
    | empty => cases g <;> cases low
    | waiting =>
      cases g
      · exact ⟨Nat.le_refl _, fun h => nomatch h⟩
      · exact ⟨Nat.le_succ _, fun _ => Nat.lt_succ_self _⟩
    | _ => exact ⟨Nat.le_succ _, fun _ => Nat.lt_succ_self _⟩

/-- Both versions satisfy the same V3 obligations. Only readiness differs. -/
def retirement (stuck : Bool) : Local (machine stuck) where
  tracks h := certificate.tracks h.slot
  rank h := certificate.rank h.slot
  capture := by
    rintro ⟨⟨a, phase⟩, order⟩ offer pc w g y rfl take quiet
    have cap := certificate.capture ⟨a, phase⟩ offer pc w g _ rfl take quiet
    cases phase with
    | done => cases offer <;> cases take
    | _ => exact cap
  retain := by
    rintro ⟨⟨a, phase⟩, order⟩ offer pc w g y b rfl held quiet
    have keep := certificate.retain ⟨a, phase⟩ offer pc w g _ b rfl held quiet
    cases phase with
    | done => cases held
    | _ => exact keep

end SpinalLean.RVFI.Add.Recurrent.Witness

import AddProgress
import AddStart.Witness

/-! A fixed one-slot example. One acceptance per reset is enough to test RETIRE.
    With no grant on acceptance it stores the offered request. After service
    it waits one more cycle and then emits, independent of the next grant. -/
namespace SpinalLean.RVFI.Add.Progress.Witness

inductive Phase where
  | empty
  | waiting (q : Request)
  | delay (q : Request)
  | send (q : Request)
  | done

structure Slot where
  arch : Arch
  phase : Phase

def finish (a : Arch) (q : Request) (ready : Bool) : Result Slot :=
  let i := q.word.extractLsb' 15 5
  let j := q.word.extractLsb' 20 5
  let d := q.word.extractLsb' 7 5
  let x := if d = 0 then a.x else fun k => if k = d then a.x i + a.x j else a.x k
  let data : Payload := {
    insn := q.word, halt := false, intr := false, mode := 3, ixl := 2
    rs1_addr := i, rs2_addr := j, rd_addr := d
    rs1_rdata := a.x i, rs2_rdata := a.x j, rd_wdata := x d
    pc_rdata := q.address, pc_wdata := q.address + 4
    mem_addr := 0, mem_rmask := 0, mem_wmask := 0, mem_rdata := 0, mem_wdata := 0 }
  ⟨⟨ready, true, ⟨0, false, data⟩⟩, ⟨⟨q.address + 4, x⟩, .done⟩⟩

def silent (ready : Bool) (h : Slot) : Result Slot :=
  ⟨⟨ready, false, ⟨0, false, ⟨0, false, false, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0⟩⟩⟩, h⟩

/-- The mutant discards the unserviced handshake. It cannot accept again. -/
def tick (lose : Bool) (h : Slot) : Drive → Result Slot
  | .reset boot => silent false ⟨boot, .empty⟩
  | .active offer pc w grant =>
    match h.phase with
    | .empty =>
      if !offer then silent true h
      else if grant then finish h.arch ⟨pc, w⟩ true
      else silent true ⟨h.arch, if lose then .done else .waiting ⟨pc, w⟩⟩
    | .waiting q => silent false ⟨h.arch, if grant then .delay q else .waiting q⟩
    | .delay q => silent false ⟨h.arch, .send q⟩
    | .send q => finish h.arch q false
    | .done => silent false h

def power : Slot := ⟨⟨13, fun _ => 99⟩, .done⟩

def machine (lose : Bool) : Machine Slot where
  powerOn _ := True
  feasible := ⟨power, trivial⟩
  project := Slot.arch
  step h d y := y = tick lose h d
  total _ _ := ⟨_, rfl⟩

def tracks (h : Slot) (b : Bool) : Prop :=
  match h.phase with
  | .waiting _ => b = false
  | .delay _ | .send _ => b = true
  | .empty | .done => False

def rank (h : Slot) : Nat :=
  match h.phase with
  | .delay _ => 1
  | .empty | .waiting _ | .send _ | .done => 0

/-- All states, drives and successors. No reachability or fairness premise. -/
def certificate : Local (machine false) where
  tracks := tracks
  rank := rank
  capture := by
    rintro ⟨a, phase⟩ offer pc w g y rfl take quiet
    cases offer with
    | false => cases take
    | true =>
      cases phase with
      | empty => cases g with
        | false => rfl
        | true => cases quiet
      | _ => cases take
  retain := by
    rintro ⟨a, phase⟩ offer pc w g y b rfl held quiet
    cases phase with
    | empty | done => cases held
    | send => cases quiet
    | waiting =>
      change b = false at held
      subst b
      cases g <;> exact ⟨rfl, fun h => nomatch h⟩
    | delay =>
      change b = true at held
      subst b
      exact ⟨rfl, fun _ => Nat.zero_lt_succ 0⟩

end SpinalLean.RVFI.Add.Progress.Witness

import AddInterface

namespace SpinalLean.RVFI.Add.Tests

-- add x1,x1,x2 at address 0. Then add x0,x1,x1 must discard 32.
def image : Image where
  lookup p := if p = 0 then some 0x002080b3 else if p = 4 then some 0x00108033 else none
  legal := by
    intro p w h
    split at h
    · subst p
      cases h
      exact ⟨rfl, rfl, rfl, rfl⟩
    · split at h
      · subst p
        cases h
        exact ⟨rfl, rfl, rfl, rfl⟩
      · cases h

example : image.fetch 8 = 0x33 := rfl

def boot : Arch := ⟨0, fun i => if i = 1 then 7 else if i = 2 then 9 else 0⟩
def config : Epoch := ⟨boot, rfl, rfl, image, 2, by decide⟩

def plan : Schedule where
  edge t := ⟨config, decide (t < 2), decide (t = 3 ∨ 5 ≤ t)⟩
  starts := rfl
  stable := fun _ _ => rfl

def first : Report Payload := ⟨0, false, {
  insn := 0x002080b3, halt := false, intr := false, mode := 3, ixl := 2
  rs1_addr := 1, rs2_addr := 2, rd_addr := 1
  rs1_rdata := 7, rs2_rdata := 9, rd_wdata := 16
  pc_rdata := 0, pc_wdata := 4, mem_addr := 37
  mem_rmask := 0, mem_wmask := 0, mem_rdata := 55, mem_wdata := 89 }⟩

def second : Report Payload := ⟨1, false, {
  insn := 0x00108033, halt := false, intr := false, mode := 3, ixl := 2
  rs1_addr := 1, rs2_addr := 1, rd_addr := 0
  rs1_rdata := 16, rs2_rdata := 16, rd_wdata := 0
  pc_rdata := 4, pc_wdata := 8, mem_addr := 0
  mem_rmask := 0, mem_wmask := 0, mem_rdata := 0, mem_wdata := 0 }⟩

def noise : Report Payload := { first with order := 77, trap := true }
def idle : Output := ⟨false, false, noise⟩

-- Scripted fixture for this prefix only. A grant is remembered for one edge.
inductive Phase where
  | empty | waiting | served | again | done

structure Mock where
  arch : Arch
  phase : Phase

def power : Mock := ⟨⟨44, fun _ => 0⟩, .done⟩
def loaded : Mock := ⟨boot, .empty⟩
def waiting : Mock := ⟨boot, .waiting⟩
def served : Mock := ⟨boot, .served⟩
def again : Mock := ⟨⟨4, fun k => if k = 1 then 16 else boot.x k⟩, .again⟩
def done : Mock := ⟨⟨8, again.arch.x⟩, .done⟩

def mockStep (h : Mock) (d : Drive) : Result Mock :=
  match d with
  | .reset seed => ⟨⟨true, true, noise⟩, ⟨seed, .empty⟩⟩
  | .active offer _ _ grant =>
    match h.phase with
    | .empty => ⟨{ idle with ready := true }, if offer then waiting else h⟩
    | .waiting => ⟨idle, if grant then served else h⟩
    | .served => ⟨⟨false, true, first⟩, again⟩
    | .again => if offer && grant then ⟨⟨true, true, second⟩, done⟩ else ⟨idle, h⟩
    | .done => ⟨idle, h⟩

def machine : Machine Mock where
  powerOn h := h = power
  feasible := ⟨power, rfl⟩
  project := Mock.arch
  step h d y := y = mockStep h d
  total h d := ⟨mockStep h d, rfl⟩

def before : Boundary := ⟨config, boot, RVFI.initial, none⟩
def start : Boundary := ⟨config, boot, ⟨1, true, 0, []⟩, none⟩
def pending (service : Bool) : Boundary :=
  ⟨config, boot, ⟨1, false, 0, []⟩, some ⟨1, ⟨0, 0x002080b3⟩, service⟩⟩
def one : Boundary := ⟨config, again.arch, ⟨1, false, 1, [⟨1, first⟩]⟩, none⟩
def two : Boundary := ⟨config, done.arch, ⟨1, false, 2, [⟨1, first⟩, ⟨1, second⟩]⟩, none⟩

def ready (t : Nat) : Bool := decide (t ≤ 2 ∨ t = 5)

def CheckEdge (t : Nat) (h h' : Mock) (b b' : Boundary) : Prop :=
  let d := driveAt plan ready t
  let o := (mockStep h d).output
  o.ready = ready t ∧ machine.step h d ⟨o, h'⟩ ∧
  Advance (plan.edge t) (accepted plan ready t) b o b' ∧
  Related machine h' (accepted plan ready (t+1)) b'

theorem mockPrefix :
    Initial machine plan power before ∧
    CheckEdge 0 power loaded before start ∧
    CheckEdge 1 loaded loaded start start ∧
    CheckEdge 2 loaded waiting start (pending false) ∧
    CheckEdge 3 waiting served (pending false) (pending true) ∧
    CheckEdge 4 served again (pending true) one ∧
    CheckEdge 5 again done one two ∧
    CheckEdge 6 done done two two := by
  unfold Initial CheckEdge
  repeat' first | apply And.intro | rfl | (intro h; first | rfl | cases h) | decide

example : driveAt plan ready 3 = .active true 4 0x00108033 true := rfl
example : driveAt plan ready 4 = .active true 4 0x00108033 false := rfl
example : driveAt plan ready 6 = .active false 0 0 true := rfl

-- Taking a second request at the edge of retirement is illegal.
example : ¬ Advance (plan.edge 4) 1 (pending true) ⟨true, true, first⟩ one := by
  intro h
  exact nomatch h.2.2.1 rfl

-- A valid trap remains an event. Reset discards pending work and masks valid.
example : observe (plan.edge 2) ⟨false, true, noise⟩ = .event noise := rfl
example : Advance (plan.edge 0) 1 (pending true) ⟨true, true, noise⟩
    { start with trace := ⟨2, true, 0, []⟩ } := by
  repeat' first | apply And.intro | rfl | (intro h; first | rfl | cases h)

-- Fault: consult the next lane before deciding ready on this edge.
def lookAhead (h : Mock) (d : Drive) (future : Output) (y : Result Mock) : Prop :=
  let good := mockStep h d
  y = { good with output.ready := future.valid }

/--
error: Type mismatch
  lookAhead
has type
  Mock → Drive → Output → Result Mock → Prop
but is expected to have type
  Transition Mock
-/
#guard_msgs in
example : Transition Mock := lookAhead

theorem reject_future :
    ¬ ∃ step : Transition Mock, ∀ h d future y, step h d y ↔ lookAhead h d future y := by
  rintro ⟨step, same⟩
  let d := driveAt plan ready 2
  let y := mockStep loaded d
  have allowed : step loaded d y := (same loaded d { idle with valid := true } y).mpr rfl
  have bad := (same loaded d idle y).mp allowed
  exact nomatch congrArg (fun z => z.output.ready) bad

#print axioms accepted_causal
#print axioms drive_causal
#print axioms mockPrefix
#print axioms reject_future

end SpinalLean.RVFI.Add.Tests

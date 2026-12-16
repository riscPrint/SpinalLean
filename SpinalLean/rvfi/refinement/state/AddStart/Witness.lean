import AddStart

/-! A capture register witnesses START and ACCEPT only. It cannot retire. -/
namespace SpinalLean.RVFI.Add.Start.Witness

structure Latch where
  pc : Word
  regs : Reg → Word
  request : Option Request
  serviced : Bool

def load (boot : Arch) : Latch := ⟨boot.pc, boot.x, none, false⟩

/-- All outputs are arbitrary in reset. On active edges the unused lane
    payload is arbitrary. There is no epoch, image or demand in the latch. -/
def capture (noise : Output) (h : Latch) : Drive → Result Latch
  | .reset boot => ⟨noise, load boot⟩
  | .active offer p w grant =>
    let ready := h.request.isNone
    let req := if ready && offer then some (Request.mk p w) else h.request
    ⟨⟨ready, false, noise.report⟩,
     { h with request := req, serviced := req.isSome && (h.serviced || grant) }⟩

def machine : Machine Latch where
  powerOn _ := True
  feasible := ⟨⟨0, fun _ => 0, none, false⟩, trivial⟩
  project h := ⟨h.pc, h.regs⟩
  step h d y := ∃ noise, y = capture noise h d
  total h d := by
    let noise : Output := ⟨false, false, ⟨0, false, ⟨0, false, false, 0, 0, 0, 0, 0, 0,
      0, 0, 0, 0, 0, 0, 0, 0, 0⟩⟩⟩
    exact ⟨capture noise h d, noise, rfl⟩

variable {s : Schedule}

abbrev count (r : Run machine s) := accepted s fun i => (r.output i).ready

theorem reset_state (r : Run machine s) (t : Nat) (rst : (s.edge t).reset = true) :
    r.state (t+1) = load (s.edge t).epoch.boot := by
  obtain ⟨_, edge⟩ := r.steps t
  rw [driveAt, Edge.drive, rst] at edge
  exact congrArg Result.next edge

theorem reset_edge (r : Run machine s) (t : Nat) (rst : (s.edge t).reset = true)
    (b : Boundary) :
    Advance (s.edge t) (count r t) b (r.output t) (reload (s.edge t).epoch b) ∧
    Related machine (r.state (t+1)) (count r (t+1)) (reload (s.edge t).epoch b) := by
  refine ⟨reset_advance _ rst _ _ _, ?_⟩
  rw [count, count_reset s _ t rst, reset_state r t rst]
  exact (reset_related_iff _ _ _ _).mpr rfl

/-- Compare the projected state with every external boot register and the
    actual first offer. The independent image is indexed by the boot PC. -/
theorem start_values (r : Run machine s) (t : Nat) (rst : (s.edge t).reset = true)
    (active : (s.edge (t+1)).reset = false) :
    let e := (s.edge t).epoch
    let a := machine.project (r.state (t+1))
    a.pc = e.boot.pc ∧ a.pc.toNat % 4 = 0 ∧
    (∀ i, a.x i = e.boot.x i) ∧ a.x 0 = 0 ∧
    driveAt s (fun i => (r.output i).ready) (t+1) =
      .active true a.pc (e.image.fetch e.boot.pc) (s.edge (t+1)).grant ∧
    IsAdd (e.image.fetch e.boot.pc) := by
  rw [reset_state r t rst]
  exact ⟨rfl, (s.edge t).epoch.aligned, fun _ => rfl, (s.edge t).epoch.zero,
    release_drive s _ t rst active, fetch_add _ _⟩

/-- The first active edge has a handshake and no retirement. Only RV2
    supplies the epoch of the pending request. -/
def taken (b : Boundary) (grant : Bool) : Boundary :=
  { b with trace.inReset := false,
           pending := some ⟨b.trace.epoch, b.config.request 0, grant⟩ }

theorem release (r : Run machine s) (t : Nat) (rst : (s.edge t).reset = true)
    (active : (s.edge (t+1)).reset = false) (prior : Boundary) :
    let e := (s.edge t).epoch
    let edge := s.edge (t+1)
    let b := reload e prior
    let next := taken b edge.grant
    (r.output (t+1)).ready = true ∧ count r (t+2) = 1 ∧
    (r.state (t+2)).request = some ⟨e.boot.pc, e.image.fetch e.boot.pc⟩ ∧
    (r.state (t+2)).serviced = edge.grant ∧
    Advance edge (count r (t+1)) b (r.output (t+1)) next ∧
    Related machine (r.state (t+2)) (count r (t+2)) next := by
  obtain ⟨_, step⟩ := r.steps (t+1)
  rw [reset_state r t rst, release_drive s _ t rst active] at step
  have ready : (r.output (t+1)).ready = true := congrArg (fun y => y.output.ready) step
  have invalid : (r.output (t+1)).valid = false := congrArg (fun y => y.output.valid) step
  have state := congrArg Result.next step
  have stable := s.stable t (.inl active)
  have pos : 0 < (s.edge t).epoch.demand := (s.edge t).epoch.bound.1
  have zero : count r (t+1) = 0 := count_reset s _ t rst
  have offer : (s.edge (t+1)).offer 0 = true := by
    rw [Edge.offer, active, stable, decide_eq_true pos]
    rfl
  have one : count r (t+2) = 1 := by
    change (s.edge (t+1)).nextCount (count r (t+1)) (r.output (t+1)).ready = 1
    rw [zero, Edge.nextCount, active, offer, ready]
    rfl
  dsimp only
  change r.state (t+2) = _ at state
  rw [zero, one, state]
  refine ⟨ready, rfl, rfl, rfl, ?_, ?_⟩
  · unfold Advance observe
    rw [active, invalid, ready, offer, stable]
    exact ⟨rfl, rfl, fun _ => rfl, fun _ => rfl, rfl, rfl⟩
  · exact ⟨rfl, (s.edge t).epoch.zero, congrArg Request.address (first_request _).symm,
           pos, rfl, rfl, rfl⟩

private def tick (s : Schedule) (noise : Nat → Output) (t : Nat) (x : Latch × Nat) :=
  capture (noise t) x.1 ((s.edge t).drive x.2)

private def cycleState (s : Schedule) (power : Latch) (noise : Nat → Output) : Nat → Latch × Nat
  | 0 => (power, 0)
  | i+1 =>
    let x := cycleState s power noise i
    let y := tick s noise i x
    (y.next, (s.edge i).nextCount x.2 y.output.ready)

/-- Run the fixed latch from any power-on state, on any schedule. The
    extra input picks arbitrary ignored outputs, never the boot state. -/
def simulate (s : Schedule) (power : Latch) (noise : Nat → Output) : Run machine s :=
  let before := cycleState s power noise
  let output := fun t => (tick s noise t (before t)).output
  { state := fun t => (before t).1
    output := output
    start := trivial
    steps := by
      intro t
      have counts : accepted s (fun i => (output i).ready) t = (before t).2 := by
        induction t with
        | zero => rfl
        | succ i ih =>
          rw [accepted, ih]
          rfl
      unfold driveAt
      rw [counts]
      exact ⟨noise t, rfl⟩ }

/-- One or more reset edges, then release with arbitrary external grants. -/
def plan (e : Epoch) (held : Nat) (grant : Nat → Bool) : Schedule where
  edge t := ⟨e, decide (t ≤ held), grant t⟩
  starts := decide_eq_true (Nat.zero_le _)
  stable := fun _ _ => rfl

def beforeRelease (e : Epoch) : Nat → Boundary
  | 0 => ⟨e, e.boot, RVFI.initial, none⟩
  | n+1 => reload e (beforeRelease e n)

/-- A single execution from power-on through every reset and the first
    acceptance. The same reference boundary connects adjacent edges. -/
theorem reachable (e : Epoch) (held : Nat) (grant : Nat → Bool) (power : Latch)
    (noise : Nat → Output) :
    let s := plan e held grant
    let r := simulate s power noise
    let b := beforeRelease e
    let next := taken (b (held+1)) (grant (held+1))
    r.state 0 = power ∧ Initial machine s (r.state 0) (b 0) ∧
    (∀ t, t ≤ held → Advance (s.edge t) (count r t) (b t) (r.output t) (b (t+1)) ∧
      Related machine (r.state (t+1)) (count r (t+1)) (b (t+1))) ∧
    machine.project (r.state (held+1)) = e.boot ∧
    (r.output (held+1)).ready = true ∧ count r (held+2) = 1 ∧
    (r.state (held+2)).request = some ⟨e.boot.pc, e.image.fetch e.boot.pc⟩ ∧
    (r.state (held+2)).serviced = grant (held+1) ∧
    Advance (s.edge (held+1)) (count r (held+1)) (b (held+1)) (r.output (held+1)) next ∧
    Related machine (r.state (held+2)) (count r (held+2)) next := by
  let s := plan e held grant
  let r := simulate s power noise
  have rst : ∀ t, t ≤ held → (s.edge t).reset = true := fun _ h => decide_eq_true h
  have active : (s.edge (held+1)).reset = false := decide_eq_false (Nat.not_succ_le_self held)
  have last := rst held (Nat.le_refl held)
  refine ⟨rfl, initial_run r, fun t h => reset_edge r t (rst t h) (beforeRelease e t),
    ?_, release r held last active (beforeRelease e held)⟩
  change machine.project (r.state (held+1)) = e.boot
  rw [reset_state r held last]
  rfl

end SpinalLean.RVFI.Add.Start.Witness

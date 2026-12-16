import AddInterface

/-! START and the first FETCH of spinallean.rv64.add.v1. -/
namespace SpinalLean.RVFI.Add.Start

variable {H : Type} {m : Machine H} {s : Schedule}

def initial (s : Schedule) : Boundary :=
  ⟨(s.edge 0).epoch, (s.edge 0).epoch.boot, RVFI.initial, none⟩

theorem initial_run (r : Run m s) : Initial m s (r.state 0) (initial s) :=
  ⟨r.start, rfl⟩

/-- The reference depends only on the external epoch and prior trace.
    RV2 retains history and increments the epoch only on entry. -/
def reload (e : Epoch) (b : Boundary) : Boundary :=
  ⟨e, e.boot, ⟨if b.trace.inReset then b.trace.epoch else b.trace.epoch + 1,
                true, 0, b.trace.events⟩, none⟩

theorem reset_advance (e : Edge) (rst : e.reset = true) (a : Nat) (b : Boundary)
    (o : Output) : Advance e a b o (reload e.epoch b) := by
  cases e with
  | mk epoch reset grant =>
    change reset = true at rst
    subst reset
    exact ⟨rfl, rfl, (fun h => nomatch h), (fun h => nomatch h), rfl, rfl⟩

theorem first_request (e : Epoch) :
    e.request 0 = ⟨e.boot.pc, e.image.fetch e.boot.pc⟩ := by
  -- Reduce the modular addition directly to keep this proof axiom-free.
  have pc : e.boot.pc + 0 = e.boot.pc := by
    apply BitVec.eq_of_toNat_eq
    change e.boot.pc.toNat % 2^64 = e.boot.pc.toNat
    have bound := e.boot.pc.isLt
    generalize e.boot.pc.toNat = n at bound ⊢
    cases n with
    | zero => rfl
    | succ n => exact ite_eq_right (Nat.not_le_of_gt bound)
  exact congrArg (fun p => Request.mk p (e.image.fetch p)) pc

theorem fetch_add (i : Image) (p : Word) : IsAdd (i.fetch p) := by
  unfold Image.fetch
  cases h : i.lookup p with
  | none => exact ⟨rfl, rfl, rfl⟩
  | some w => exact (i.legal p w h).2

/-- V0 alone does not imply that a machine loads the boot inputs. This is
    the exact remaining reset obligation, including every register. -/
theorem reset_related_iff (m : Machine H) (h : H) (e : Epoch) (b : Boundary) :
    Related m h 0 (reload e b) ↔ m.project h = e.boot := by
  constructor
  · exact fun rel => rel.1
  · intro loaded
    exact ⟨loaded, e.zero, congrArg Request.address (first_request e).symm, Nat.zero_le _, rfl⟩

/-- Even a candidate chosen after seeing the report must equal the
    independent reset boundary. No output value is a premise. -/
theorem reset_exact (m : Machine H) (h : H) (e : Edge) (rst : e.reset = true)
    (a : Nat) (b : Boundary) (o : Output) (next : Boundary) :
    Advance e a b o next ∧ Related m h (e.nextCount a o.ready) next ↔
      next = reload e.epoch b ∧ m.project h = e.epoch.boot := by
  cases e with
  | mk epoch reset grant =>
    change reset = true at rst
    subst reset
    constructor
    · rintro ⟨adv, rel⟩
      have trace := Except.ok.inj adv.1
      have arch : next.arch = epoch.boot := adv.2.2.2.2.1
      have pending : next.pending = none := adv.2.2.2.2.2
      refine ⟨?_, rel.1.trans arch⟩
      change Boundary.mk next.config next.arch next.trace next.pending = _
      rw [adv.2.1, arch, ← trace, pending]
      rfl
    · rintro ⟨rfl, loaded⟩
      exact ⟨reset_advance _ rfl _ _ _, (reset_related_iff _ _ _ _).mpr loaded⟩

theorem count_reset (s : Schedule) (ready : Nat → Bool) (t : Nat)
    (rst : (s.edge t).reset = true) : accepted s ready (t+1) = 0 := by
  rw [accepted, Edge.nextCount, rst]
  rfl

/-- On release the first offer is independent even of the ready history. -/
theorem release_drive (s : Schedule) (ready : Nat → Bool) (t : Nat)
    (rst : (s.edge t).reset = true) (active : (s.edge (t+1)).reset = false) :
    let e := (s.edge t).epoch
    driveAt s ready (t+1) =
      .active true e.boot.pc (e.image.fetch e.boot.pc) (s.edge (t+1)).grant := by
  have pos : 0 < (s.edge t).epoch.demand := (s.edge t).epoch.bound.1
  dsimp only
  rw [driveAt, count_reset s ready t rst, Edge.drive, active, Edge.offer, active,
    s.stable t (.inl active), decide_eq_true pos, first_request]
  rfl

end SpinalLean.RVFI.Add.Start

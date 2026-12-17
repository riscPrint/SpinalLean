import AddInterface

/-! The spinallean.rv64.csr-trap.v1 slice. One CSR instruction runs below its
    required privilege and must trap to M mode. See README.md for the rules.
    The reference never reads a report. Matches is an obligation on a run. -/
namespace SpinalLean.RVFI.Trap

open _root_.SpinalLean.RVFI.Add (Word Reg Insn Request Pending Payload)

/-- The seven CSRs that a legal instruction can name. All are observed. -/
structure Csrs where
  mstatus : Word
  medeleg : Word
  mtvec : Word
  mscratch : Word
  mepc : Word
  mcause : Word
  mtval : Word
deriving DecidableEq

/-- Privilege is 0 for U, 1 for S and 3 for M. -/
structure Arch where
  pc : Word
  x : Reg → Word
  mode : BitVec 2
  csr : Csrs

/-! ## Independent reference -/

def csrAddr (w : Insn) : BitVec 12 := w.extractLsb' 20 12

/-- The lowest privilege that can access the CSR is in csr[9:8]. -/
def level (w : Insn) : BitVec 2 := (csrAddr w).extractLsb' 8 2

/-- CSRRW, CSRRS, CSRRC and the immediate forms, with any rd and rs1. -/
def IsCsr (w : Insn) : Prop :=
  w.extractLsb' 0 7 = 0x73 ∧ w.extractLsb' 12 2 ≠ 0 ∧
  (csrAddr w = 0x300 ∨ csrAddr w = 0x302 ∨ csrAddr w = 0x305 ∨ csrAddr w = 0x340 ∨
   csrAddr w = 0x341 ∨ csrAddr w = 0x342 ∨ csrAddr w = 0x343)

def Denied (mode : BitVec 2) (w : Insn) : Prop := IsCsr w ∧ mode.toNat < (level w).toNat

theorem level_three {w : Insn} (h : IsCsr w) : level w = 3 := by
  unfold level
  rcases h.2.2 with h|h|h|h|h|h|h <;> rw [h] <;> rfl

/-- M mode is never denied, so a trap there is outside the event relation. -/
theorem machine_allowed (w : Insn) : ¬ Denied 3 w := by
  intro h
  have low := h.2
  rw [level_three h.1] at low
  exact Nat.lt_irrefl _ low

/-- MPP gets the origin, MPIE gets MIE and MIE gets zero. Keep other fields. -/
def entered (s : Word) (origin : BitVec 2) : Word :=
  s.extractLsb' 13 51 ++ origin ++ s.extractLsb' 8 3 ++ s.extractLsb' 3 1 ++
  s.extractLsb' 4 3 ++ 0#1 ++ s.extractLsb' 0 3

/-- BASE with two zero bits. A synchronous trap ignores MODE. -/
def vector (mtvec : Word) : Word := mtvec.extractLsb' 2 62 ++ 0#2

/-- Take the illegal-instruction exception in M mode. GPRs are unchanged. -/
def deliver (a : Arch) (w : Insn) : Arch :=
  { a with
    pc := vector a.csr.mtvec
    mode := 3
    csr := { a.csr with
      mstatus := entered a.csr.mstatus a.mode
      mepc := a.pc
      mcause := 2
      mtval := w.setWidth 64 } }

/-! ## Legal register values in this slice -/

/-- mstatus in U or S mode with SXLEN = UXLEN = 64. MPP is not the reserved
    mode. MPRV is zero because each return below M mode clears it. SD is the
    summary of FS, VS and XS. The other fields are reserved or belong to an
    extension that the slice excludes. -/
def LegalStatus (s : Word) : Prop :=
  s.extractLsb' 32 2 = 2 ∧ s.extractLsb' 34 2 = 2 ∧ s.extractLsb' 11 2 ≠ 2 ∧
  s.extractLsb' 17 1 = 0 ∧
  (s.extractLsb' 63 1 = 1 ↔
    s.extractLsb' 13 2 = 3 ∨ s.extractLsb' 9 2 = 3 ∨ s.extractLsb' 15 2 = 3) ∧
  s.extractLsb' 0 1 = 0 ∧ s.extractLsb' 2 1 = 0 ∧ s.extractLsb' 4 1 = 0 ∧
  s.extractLsb' 23 9 = 0 ∧ s.extractLsb' 38 25 = 0

/-- Standard synchronous causes without the hypervisor and double traps. -/
def exceptions : List Word := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 11, 12, 13, 15, 18, 19]

/-- Standard interrupt causes. Cause 13 is the counter overflow. -/
def interrupts : List Word := [1, 3, 5, 7, 9, 11, 13]

/-- mcause is a WLRL field. WLRL guarantees a supported code only after a
    legal write. The ISA does not rule out other patterns after an illegal write
    or a reset. This slice excludes them by choice. -/
def LegalCause (c : Word) : Prop :=
  c ∈ exceptions ∨ c ^^^ 0x8000000000000000 ∈ interrupts

/-- Bits outside this mask are reserved, custom or read-only zero. Bit 11 is
    ECALL from M mode and bit 16 is the double trap. -/
def delegable : Word := 0xcb3ff

/-- CSR values that the ISA permits together in U or S mode. A CSR that is not
    named can hold any value. A hart can support fewer values. See Held. -/
def Legal (c : Csrs) : Prop :=
  LegalStatus c.mstatus ∧ c.medeleg &&& ~~~delegable = 0 ∧
  c.mtvec.extractLsb' 1 1 = 0 ∧ c.mepc.extractLsb' 0 1 = 0 ∧ LegalCause c.mcause

instance (c : Csrs) : Decidable (Legal c) := by
  unfold Legal LegalStatus LegalCause
  infer_instance

/-! ## Observation extension -/

/-- One RVFI CSR channel. The masks select the valid bits. -/
structure Port where
  rmask : Word
  wmask : Word
  rdata : Word
  wdata : Word

def Port.Written (p : Port) (old new : Word) : Prop :=
  p.rmask = -1 ∧ p.wmask = -1 ∧ p.rdata = old ∧ p.wdata = new

def Port.Kept (p : Port) (old : Word) : Prop :=
  p.rmask = -1 ∧ p.wmask = 0 ∧ p.rdata = old

/-- The V0 lane, the privilege after the event and seven CSR channels. -/
structure Observed where
  base : Payload
  nextMode : BitVec 2
  mstatus : Port
  medeleg : Port
  mtvec : Port
  mscratch : Port
  mepc : Port
  mcause : Port
  mtval : Port

/-- Every checked field of the trap report. Sources follow the RVFI rule for
    an instruction that reads no register. A trap reports no destination. -/
def Event (old : Arch) (w : Insn) (r : Report Observed) : Prop :=
  let new := deliver old w
  let p := r.payload.base
  let o := r.payload
  r.trap = true ∧ p.insn = w ∧ p.halt = false ∧ p.intr = false ∧
  p.mode = old.mode ∧ o.nextMode = new.mode ∧ p.ixl = 2 ∧
  p.rs1_rdata = old.x p.rs1_addr ∧ p.rs2_rdata = old.x p.rs2_addr ∧
  p.rd_addr = 0 ∧ p.rd_wdata = 0 ∧ p.pc_rdata = old.pc ∧ p.pc_wdata = new.pc ∧
  p.mem_rmask = 0 ∧ p.mem_wmask = 0 ∧
  o.mstatus.Written old.csr.mstatus new.csr.mstatus ∧
  o.medeleg.Kept old.csr.medeleg ∧ o.mtvec.Kept old.csr.mtvec ∧
  o.mscratch.Kept old.csr.mscratch ∧
  o.mepc.Written old.csr.mepc new.csr.mepc ∧
  o.mcause.Written old.csr.mcause new.csr.mcause ∧
  o.mtval.Written old.csr.mtval new.csr.mtval

instance (old : Arch) (w : Insn) (r : Report Observed) : Decidable (Event old w r) := by
  unfold Event Port.Written Port.Kept
  infer_instance

/-! ## Environment -/

/-- Legal boot inputs. None depends on the hardware. Illegal instructions are
    not delegated. -/
structure Epoch where
  boot : Arch
  aligned : boot.pc.toNat % 4 = 0
  zero : boot.x 0 = 0
  origin : boot.mode = 0 ∨ boot.mode = 1
  csrs : Legal boot.csr
  direct : boot.csr.medeleg.extractLsb' 2 1 = 0
  word : Insn
  legal : IsCsr word

def Epoch.request (e : Epoch) : Request := ⟨e.boot.pc, e.word⟩

/-- The only reference state after the trap. -/
def Epoch.final (e : Epoch) : Arch := deliver e.boot e.word

theorem Epoch.denied (e : Epoch) : Denied e.boot.mode e.word := by
  refine ⟨e.legal, ?_⟩
  rw [level_three e.legal]
  rcases e.origin with h|h <;> rw [h] <;> decide

/-- The ixl value in Event is the effective XLEN of the origin. -/
theorem Epoch.xlen (e : Epoch) :
    e.boot.csr.mstatus.extractLsb' (32 + 2 * e.boot.mode.toNat) 2 = 2 := by
  rcases e.origin with h|h <;> rw [h]
  · exact e.csrs.1.1
  · exact e.csrs.1.2.1

structure Edge where
  epoch : Epoch
  reset : Bool
  grant : Bool

structure Schedule where
  edge : Nat → Edge
  starts : (edge 0).reset = true
  stable : ∀ t, (edge (t+1)).reset = false ∨ (edge t).reset = true →
    (edge (t+1)).epoch = (edge t).epoch

def Schedule.FairFrom (s : Schedule) (start : Nat) : Prop :=
  (∀ t, start ≤ t → (s.edge t).reset = false) ∧
  ∀ t, start ≤ t → ∃ u, t ≤ u ∧ (s.edge u).grant = true

inductive Drive where
  | reset (boot : Arch)
  | active (offer : Bool) (address : Word) (word : Insn) (grant : Bool)

/-- Offer one request per epoch and hold it until the handshake. -/
def Edge.offer (e : Edge) (a : Nat) : Bool := !e.reset && decide (a = 0)

def Edge.drive (e : Edge) (a : Nat) : Drive :=
  if e.reset then .reset e.epoch.boot
  else if e.offer a then .active true e.epoch.request.address e.epoch.request.word e.grant
  else .active false 0 0 e.grant

def Edge.nextCount (e : Edge) (a : Nat) (ready : Bool) : Nat :=
  if e.reset then 0 else if e.offer a && ready then a+1 else a

def accepted (s : Schedule) (ready : Nat → Bool) : Nat → Nat
  | 0 => 0
  | t+1 => (s.edge t).nextCount (accepted s ready t) (ready t)

def driveAt (s : Schedule) (ready : Nat → Bool) (t : Nat) : Drive :=
  (s.edge t).drive (accepted s ready t)

/-! ## Hardware boundary -/

structure Output where
  ready : Bool
  valid : Bool
  report : Report Observed

structure Result (H : Type) where
  output : Output
  next : H

/-- Fix the projection before any run. It includes privilege and the CSRs. -/
structure Machine (H : Type) where
  powerOn : H → Prop
  feasible : ∃ h, powerOn h
  project : H → Arch
  step : H → Drive → Result H → Prop
  total : ∀ h d, ∃ y, step h d y

variable {H : Type}

structure Run (m : Machine H) (s : Schedule) where
  state : Nat → H
  output : Nat → Output
  start : m.powerOn (state 0)
  steps : ∀ t, m.step (state t) (driveAt s (fun i => (output i).ready) t)
    ⟨output t, state (t+1)⟩

abbrev Run.count {m : Machine H} {s : Schedule} (r : Run m s) : Nat → Nat :=
  accepted s fun i => (r.output i).ready

/-! ## Required relation -/

structure Boundary where
  config : Epoch
  arch : Arch
  trace : State Observed
  pending : Option Pending

def Initial (m : Machine H) (s : Schedule) (h : H) (b : Boundary) : Prop :=
  m.powerOn h ∧ b = ⟨(s.edge 0).epoch, (s.edge 0).epoch.boot, RVFI.initial, none⟩

/-- Required after each edge. No trap has occurred, or exactly one has. -/
def Related (m : Machine H) (h : H) (a : Nat) (b : Boundary) : Prop :=
  m.project h = b.arch ∧ a ≤ 1 ∧
  b.arch = (if b.trace.nextOrder = 0 then b.config.boot else b.config.final) ∧
  match b.pending with
  | none => a = b.trace.nextOrder
  | some p => a = b.trace.nextOrder + 1 ∧ p.epoch = b.trace.epoch ∧ p.request = b.config.request

/-- The V0 request after acceptance and service on this edge. -/
def served (e : Edge) (a : Nat) (b : Boundary) (o : Output) : Option Pending :=
  (if e.offer a && o.ready then some ⟨b.trace.epoch, e.epoch.request, false⟩
   else b.pending).map fun p => { p with serviced := p.serviced || e.grant }

/-- The only permitted event is the trap. Normal retirement has no rule. -/
def Advance (e : Edge) (a : Nat) (b : Boundary) (o : Output) (next : Boundary) : Prop :=
  RVFI.step b.trace ⟨e.reset, o.valid, o.report⟩ = .ok next.trace ∧
  next.config = e.epoch ∧
  ((e.offer a && o.ready) = true → b.pending = none) ∧
  (e.reset = false → b.config = e.epoch) ∧
  if e.reset then next.arch = e.epoch.boot ∧ next.pending = none
  else if o.valid then
    served e a b o = some ⟨b.trace.epoch, b.config.request, true⟩ ∧ next.pending = none ∧
    Denied b.arch.mode b.config.word ∧ Event b.arch b.config.word o.report ∧
    next.arch = deliver b.arch b.config.word
  else next.arch = b.arch ∧ next.pending = served e a b o

def Matches {m : Machine H} {s : Schedule} (r : Run m s) (ref : Nat → Boundary) : Prop :=
  Initial m s (r.state 0) (ref 0) ∧
  ∀ t, Advance (s.edge t) (r.count t) (ref t) (r.output t) (ref (t+1)) ∧
       Related m (r.state (t+1)) (r.count (t+1)) (ref (t+1))

/-! ## Target obligation -/

/-- The PC and CSR values that one target can hold. A reviewer fixes it before
    the proof. It cannot restrict the privilege, GPRs or instruction. At least
    one legal start must remain. -/
structure Held where
  pc : Word → Prop
  csr : Csrs → Prop
  start : ∃ p c, p.toNat % 4 = 0 ∧ Legal c ∧ c.medeleg.extractLsb' 2 1 = 0 ∧ pc p ∧ csr c

def Held.Covers (k : Held) (s : Schedule) : Prop :=
  ∀ t, k.pc (s.edge t).epoch.boot.pc ∧ k.csr (s.edge t).epoch.boot.csr

/-- The whole claim for one target. The target has no duty on a start that its
    registers cannot hold. -/
structure Supports (m : Machine H) (k : Held) : Prop where
  safe : ∀ (s : Schedule) (r : Run m s), k.Covers s → ∃ ref, Matches r ref
  progress : ∀ (s : Schedule) (r : Run m s), k.Covers s → ∀ t,
    (s.edge t).reset = true → s.FairFrom (t+1) → ∃ v, t+1 ≤ v ∧ (r.output v).valid = true

/-- Both origins, all GPR values and all instructions stay in each claim. -/
theorem Held.every (k : Held) {mode : BitVec 2} (origin : mode = 0 ∨ mode = 1)
    {x : Reg → Word} (zero : x 0 = 0) {w : Insn} (legal : IsCsr w) :
    ∃ e : Epoch, k.pc e.boot.pc ∧ k.csr e.boot.csr ∧
      e.boot.mode = mode ∧ e.boot.x = x ∧ e.word = w := by
  obtain ⟨p, c, aligned, csrs, direct, hp, hc⟩ := k.start
  exact ⟨⟨⟨p, x, mode, c⟩, aligned, zero, origin, csrs, direct, w, legal⟩, hp, hc, rfl, rfl, rfl⟩

/-- A target that holds more values has the stronger claim. -/
theorem Supports.mono {m : Machine H} {k less : Held} (ok : Supports m k)
    (pc : ∀ p, less.pc p → k.pc p) (csr : ∀ c, less.csr c → k.csr c) : Supports m less :=
  have wide : ∀ s, less.Covers s → k.Covers s := fun _ h t => ⟨pc _ (h t).1, csr _ (h t).2⟩
  ⟨fun s r h => ok.safe s r (wide s h), fun s r h => ok.progress s r (wide s h)⟩

/-! ## Consequences -/

/-- A per-bit statement of the mstatus update, separate from its layout. -/
theorem entered_bits (s : Word) (p : BitVec 2) (i : Nat) (h : i < 64) :
    (entered s p).getLsbD i =
      if i = 3 then false else if i = 7 then s.getLsbD 3
      else if i = 11 then p.getLsbD 0 else if i = 12 then p.getLsbD 1 else s.getLsbD i := by
  have split : i < 3 ∨ i = 3 ∨ i = 4 ∨ i = 5 ∨ i = 6 ∨ i = 7 ∨ i = 8 ∨ i = 9 ∨ i = 10 ∨
      i = 11 ∨ i = 12 ∨ 13 ≤ i := by omega
  unfold entered
  simp only [BitVec.getLsbD_append, BitVec.getLsbD_extractLsb']
  rcases split with h'|h'|h'|h'|h'|h'|h'|h'|h'|h'|h'|h'
  case inl =>
    have : i ≠ 3 ∧ i ≠ 7 ∧ i ≠ 11 ∧ i ≠ 12 := by omega
    simp [h', this]
  case inr.inr.inr.inr.inr.inr.inr.inr.inr.inr.inr =>
    have e : i = 13 + (i - 13) := by omega
    generalize i - 13 = k at e
    subst e
    have : k < 51 := by omega
    simp [show ¬ 13 + k < 3 by omega, show ¬ 13 + k - 3 < 1 by omega,
      show ¬ 13 + k - 3 - 1 < 3 by omega, show ¬ 13 + k - 3 - 1 - 3 < 1 by omega,
      show ¬ 13 + k - 3 - 1 - 3 - 1 < 3 by omega, show ¬ 13 + k - 3 - 1 - 3 - 1 - 3 < 2 by omega,
      this,
      show 13 + k ≠ 3 by omega, show 13 + k ≠ 7 by omega,
      show 13 + k ≠ 11 by omega, show 13 + k ≠ 12 by omega]
  all_goals
    subst h'
    simp

/-- The final privilege, CSRs, PC and GPRs on every legal start. -/
theorem final_state (e : Epoch) :
    let s := e.boot.csr.mstatus
    let n := e.final.csr.mstatus
    e.final.mode = 3 ∧ e.final.x = e.boot.x ∧ e.final.pc.toNat % 4 = 0 ∧
    n.extractLsb' 11 2 = e.boot.mode ∧ n.getLsbD 7 = s.getLsbD 3 ∧ n.getLsbD 3 = false ∧
    (∀ i, i < 64 → i ≠ 3 → i ≠ 7 → i ≠ 11 → i ≠ 12 → n.getLsbD i = s.getLsbD i) ∧
    e.final.csr.mepc = e.boot.pc ∧ e.final.csr.mcause = 2 ∧
    e.final.csr.mtval.toNat = e.word.toNat ∧
    e.final.csr.medeleg = e.boot.csr.medeleg ∧ e.final.csr.mtvec = e.boot.csr.mtvec ∧
    e.final.csr.mscratch = e.boot.csr.mscratch := by
  have bits := entered_bits e.boot.csr.mstatus e.boot.mode
  refine ⟨rfl, rfl, ?_, ?_, ?_, ?_, ?_, rfl, rfl, ?_, rfl, rfl, rfl⟩
  · change (e.boot.csr.mtvec.extractLsb' 2 62 ++ 0#2).toNat % 4 = 0
    simp [BitVec.toNat_append, Nat.shiftLeft_eq]
  · apply BitVec.eq_of_getLsbD_eq
    intro i h
    have : i = 0 ∨ i = 1 := by omega
    rw [BitVec.getLsbD_extractLsb']
    change (decide (i < 2) && (entered _ _).getLsbD (11 + i)) = _
    rw [bits (11 + i) (by omega)]
    rcases this with rfl|rfl <;> simp
  · exact (bits 7 (by decide)).trans rfl
  · exact (bits 3 (by decide)).trans rfl
  · intro i h a b c d
    refine (bits i h).trans ?_
    simp [a, b, c, d]
  · change (e.word.setWidth 64).toNat = _
    rw [BitVec.toNat_setWidth]
    exact Nat.mod_eq_of_lt (Nat.lt_trans e.word.isLt (by decide))

theorem entered_keeps (s : Word) (p : BitVec 2) (low n : Nat)
    (h : ∀ i, i < n → low + i < 64 ∧ low + i ≠ 3 ∧ low + i ≠ 7 ∧ low + i ≠ 11 ∧ low + i ≠ 12) :
    (entered s p).extractLsb' low n = s.extractLsb' low n := by
  apply BitVec.eq_of_getLsbD_eq
  intro i lt
  obtain ⟨bound, a, b, c, d⟩ := h i lt
  simp only [BitVec.getLsbD_extractLsb', entered_bits s p _ bound, a, b, c, d, ite_false]

/-- The trap never needs a CSR value that the domain excludes. -/
theorem final_legal (e : Epoch) : Legal e.final.csr := by
  obtain ⟨⟨uxl, sxl, -, mprv, sd, a, b, c, d, f⟩, deleg, vec, -, -⟩ := e.csrs
  have keep := entered_keeps e.boot.csr.mstatus e.boot.mode
  refine ⟨?_, deleg, vec, ?_, .inl (by change (2 : Word) ∈ exceptions; decide)⟩
  · change LegalStatus (entered _ _)
    unfold LegalStatus
    rw [keep 32 2 (by omega), keep 34 2 (by omega), keep 17 1 (by omega), keep 63 1 (by omega),
      keep 13 2 (by omega), keep 9 2 (by omega), keep 15 2 (by omega), keep 0 1 (by omega),
      keep 2 1 (by omega), keep 4 1 (by omega), keep 23 9 (by omega), keep 38 25 (by omega)]
    refine ⟨uxl, sxl, ?_, mprv, sd, a, b, c, d, f⟩
    have mpp := (final_state e).2.2.2.1
    change (entered _ _).extractLsb' 11 2 = _ at mpp
    rw [mpp]
    rcases e.origin with h|h <;> rw [h] <;> decide
  · change e.boot.pc.extractLsb' 0 1 = 0
    apply BitVec.eq_of_toNat_eq
    have := e.aligned
    rw [BitVec.extractLsb'_toNat, Nat.shiftRight_zero]
    change e.boot.pc.toNat % 2 = 0
    omega

/-- One reference step as a function. It reads ready and valid, never the
    payload, except for the RV2 order. -/
def follow (e : Edge) (a : Nat) (b : Boundary) (o : Output) : Boundary :=
  let trace := match RVFI.step b.trace ⟨e.reset, o.valid, o.report⟩ with
    | .ok t => t
    | .error _ => b.trace
  if e.reset then ⟨e.epoch, e.epoch.boot, trace, none⟩
  else if o.valid then ⟨e.epoch, deliver b.arch b.config.word, trace, none⟩
  else ⟨e.epoch, b.arch, trace, served e a b o⟩

/-- A proof cannot choose among several references for the same run. -/
theorem advance_unique {e : Edge} {a : Nat} {b next : Boundary} {o : Output}
    (h : Advance e a b o next) : next = follow e a b o := by
  obtain ⟨trace, config, -, -, rest⟩ := h
  obtain ⟨c, x, t, p⟩ := next
  unfold follow
  rw [trace]
  dsimp only at config rest ⊢
  subst config
  split at rest
  · rename_i rst
    rw [rst]
    obtain ⟨rfl, rfl⟩ := rest
    rfl
  · rename_i rst
    split at rest
    · rename_i valid
      obtain ⟨-, rfl, -, -, rfl⟩ := rest
      simp [rst, valid]
    · rename_i valid
      obtain ⟨rfl, rfl⟩ := rest
      simp [rst, valid]

/-- Every accepted report is the full trap, on any machine and any run. -/
theorem only_trap {m : Machine H} {s : Schedule} {r : Run m s} {ref : Nat → Boundary}
    (ok : Matches r ref) (t : Nat) (active : (s.edge t).reset = false)
    (valid : (r.output t).valid = true) :
    Event (ref t).arch (ref t).config.word (r.output t).report := by
  have h := (ok.2 t).1.2.2.2.2
  rw [active, valid] at h
  exact h.2.2.2.1

/-- A normal retirement or any GPR write refutes the slice. -/
theorem reject_write {m : Machine H} {s : Schedule} (r : Run m s) (t : Nat)
    (active : (s.edge t).reset = false) (valid : (r.output t).valid = true)
    (bad : (r.output t).report.trap = false ∨
      (r.output t).report.payload.base.rd_addr ≠ 0) :
    ¬ ∃ ref, Matches r ref := by
  rintro ⟨ref, ok⟩
  have event := only_trap ok t active valid
  rcases bad with h|h
  · exact nomatch h.symm.trans event.1
  · exact h event.2.2.2.2.2.2.2.2.2.1

theorem at_most_one {m : Machine H} {s : Schedule} {r : Run m s} {ref : Nat → Boundary}
    (ok : Matches r ref) (t : Nat) : (ref (t+1)).trace.nextOrder ≤ 1 := by
  obtain ⟨-, bound, -, pending⟩ := (ok.2 t).2
  split at pending
  · exact pending ▸ bound
  · have := pending.1
    omega

end SpinalLean.RVFI.Trap

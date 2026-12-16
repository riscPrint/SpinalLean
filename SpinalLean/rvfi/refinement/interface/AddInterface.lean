import RvfiTrace

/-! The spinallean.rv64.add.v1 boundary. A Run contains only hardware transitions.
    Matches is a separate obligation on a run, never a filter on its inputs. -/
namespace SpinalLean.RVFI.Add

abbrev Word := BitVec 64
abbrev Reg := BitVec 5
abbrev Insn := BitVec 32

structure Arch where
  pc : Word
  x : Reg → Word

/-- P0 mask 0xfe00707f, split into funct7, funct3 and opcode.
    The three register fields remain independent. -/
def IsAdd (w : Insn) : Prop :=
  w.extractLsb' 25 7 = 0 ∧ w.extractLsb' 12 3 = 0 ∧ w.extractLsb' 0 7 = 0x33

/-- An entry packs four bytes with the lowest address in the low eight bits. -/
structure Image where
  lookup : Word → Option Insn
  legal : ∀ p w, lookup p = some w →
    p.toNat % 4 = 0 ∧ IsAdd w

def Image.fetch (i : Image) (pc : Word) : Insn := (i.lookup pc).getD 0x33

structure Epoch where
  boot : Arch
  aligned : boot.pc.toNat % 4 = 0
  zero : boot.x 0 = 0
  image : Image
  demand : Nat
  bound : 1 ≤ demand ∧ demand ≤ 2^64

structure Edge where
  epoch : Epoch
  reset : Bool
  grant : Bool

/-- Grant is ignored in reset. Only entry into reset may change the epoch inputs. -/
structure Schedule where
  edge : Nat → Edge
  starts : (edge 0).reset = true
  stable : ∀ t, (edge (t+1)).reset = false ∨ (edge t).reset = true →
    (edge (t+1)).epoch = (edge t).epoch

def Schedule.FairFrom (s : Schedule) (start : Nat) : Prop :=
  (∀ t, start ≤ t → (s.edge t).reset = false) ∧
  ∀ t, start ≤ t → ∃ u, t ≤ u ∧ (s.edge u).grant = true

structure Request where
  address : Word
  word : Insn

def Epoch.request (e : Epoch) (a : Nat) : Request :=
  let p := e.boot.pc + BitVec.ofNat 64 (4 * a)
  ⟨p, e.image.fetch p⟩

inductive Drive where
  | reset (boot : Arch)
  | active (offer : Bool) (address : Word) (word : Insn) (grant : Bool)

def Edge.offer (e : Edge) (a : Nat) : Bool := !e.reset && decide (a < e.epoch.demand)

def Edge.drive (e : Edge) (a : Nat) : Drive :=
  if e.reset then .reset e.epoch.boot
  else if e.offer a then
    let req := e.epoch.request a
    .active true req.address req.word e.grant
  else .active false 0 0 e.grant

def Edge.nextCount (e : Edge) (a : Nat) (ready : Bool) : Nat :=
  if e.reset then 0 else if e.offer a && ready then a+1 else a

/-- Count handshakes before t, even on runs that violate the protocol. -/
def accepted (s : Schedule) (ready : Nat → Bool) : Nat → Nat
  | 0 => 0
  | t+1 => (s.edge t).nextCount (accepted s ready t) (ready t)

def driveAt (s : Schedule) (ready : Nat → Bool) (t : Nat) : Drive :=
  (s.edge t).drive (accepted s ready t)

theorem accepted_causal (s s' : Schedule) (r r' : Nat → Bool) (t : Nat)
    (inputs : ∀ i, i < t → s.edge i = s'.edge i)
    (past : ∀ i, i < t → r i = r' i) :
    accepted s r t = accepted s' r' t := by
  induction t with
  | zero => rfl
  | succ t ih =>
    have prev := ih (fun i h => inputs i (Nat.lt_succ_of_lt h))
                    (fun i h => past i (Nat.lt_succ_of_lt h))
    change (s.edge t).nextCount (accepted s r t) (r t) =
      (s'.edge t).nextCount (accepted s' r' t) (r' t)
    rw [prev, inputs t (Nat.lt_succ_self t), past t (Nat.lt_succ_self t)]

theorem drive_causal (s s' : Schedule) (r r' : Nat → Bool) (t : Nat)
    (inputs : ∀ i, i ≤ t → s.edge i = s'.edge i)
    (past : ∀ i, i < t → r i = r' i) :
    driveAt s r t = driveAt s' r' t := by
  unfold driveAt
  rw [inputs t (Nat.le_refl t), accepted_causal s s' r r' t
    (fun i h => inputs i (Nat.le_of_lt h)) past]

/-- Remaining mandatory RV64 lane fields. RV2 carries order and trap. -/
structure Payload where
  insn : Insn
  halt : Bool
  intr : Bool
  mode : BitVec 2
  ixl : BitVec 2
  rs1_addr : Reg
  rs2_addr : Reg
  rd_addr : Reg
  rs1_rdata : Word
  rs2_rdata : Word
  rd_wdata : Word
  pc_rdata : Word
  pc_wdata : Word
  mem_addr : Word
  mem_rmask : BitVec 8
  mem_wmask : BitVec 8
  mem_rdata : Word
  mem_wdata : Word

structure Output where
  ready : Bool
  valid : Bool
  report : Report Payload

structure Result (H : Type) where
  output : Output
  next : H

/-- The last argument is a candidate result. Quantify over all allowed results. -/
abbrev Transition (H : Type) := H → Drive → Result H → Prop

structure Machine (H : Type) where
  powerOn : H → Prop
  feasible : ∃ h, powerOn h
  project : H → Arch
  step : Transition H
  total : ∀ h d, ∃ y, step h d y

variable {H : Type}

structure Run (m : Machine H) (s : Schedule) where
  state : Nat → H
  output : Nat → Output
  start : m.powerOn (state 0)
  steps : ∀ t, m.step (state t) (driveAt s (fun i => (output i).ready) t)
    ⟨output t, state (t+1)⟩

inductive Observation where
  | reset
  | stutter
  | event (report : Report Payload)

def observe (e : Edge) (o : Output) : Observation :=
  if e.reset then .reset else if o.valid then .event o.report else .stutter

structure Pending where
  epoch : Nat
  request : Request
  serviced : Bool

structure Boundary where
  config : Epoch
  arch : Arch
  trace : State Payload
  pending : Option Pending

/-- Before the first reset, no agreement with the hardware projection is assumed. -/
def Initial (m : Machine H) (s : Schedule) (h : H) (b : Boundary) : Prop :=
  m.powerOn h ∧ b = ⟨(s.edge 0).epoch, (s.edge 0).epoch.boot, RVFI.initial, none⟩

/-- Required after each edge. A fixture can strengthen this with its buffer invariant. -/
def Related (m : Machine H) (h : H) (a : Nat) (b : Boundary) : Prop :=
  m.project h = b.arch ∧ b.arch.x 0 = 0 ∧
  b.arch.pc = (b.config.request b.trace.nextOrder).address ∧
  a ≤ b.config.demand ∧
  match b.pending with
  | none => a = b.trace.nextOrder
  | some p => a = b.trace.nextOrder + 1 ∧ p.epoch = b.trace.epoch ∧
              p.request = b.config.request b.trace.nextOrder

/-- P0's projected effect. Both sources use the old state, including aliases.
    The three memory buses are unconstrained when both masks are zero. -/
def Effect (old new : Arch) (w : Insn) (r : Report Payload) : Prop :=
  let i := w.extractLsb' 15 5
  let j := w.extractLsb' 20 5
  let d := w.extractLsb' 7 5
  let p := r.payload
  let sum := old.x i + old.x j
  r.trap = false ∧ p.insn = w ∧ p.halt = false ∧ p.intr = false ∧
  p.mode = 3 ∧ p.ixl = 2 ∧ p.rs1_addr = i ∧ p.rs2_addr = j ∧ p.rd_addr = d ∧
  p.rs1_rdata = old.x i ∧ p.rs2_rdata = old.x j ∧
  new.x = (if d = 0 then old.x else fun k => if k = d then sum else old.x k) ∧
  p.rd_wdata = new.x d ∧ new.pc = old.pc + 4 ∧
  p.pc_rdata = old.pc ∧ p.pc_wdata = new.pc ∧ p.mem_rmask = 0 ∧ p.mem_wmask = 0

/-- Apply RV2 and P0 on the same old-state sample. A second handshake fails
    even when the old request retires on this edge. -/
def Advance (e : Edge) (a : Nat) (b : Boundary) (o : Output) (next : Boundary) : Prop :=
  RVFI.step b.trace ⟨e.reset, o.valid, o.report⟩ = .ok next.trace ∧
  next.config = e.epoch ∧
  let take := e.offer a && o.ready
  let work := if take then some (Pending.mk b.trace.epoch (e.epoch.request a) false)
              else b.pending
  let served := work.map fun p => { p with serviced := p.serviced || e.grant }
  (take = true → b.pending = none) ∧
  (e.reset = false → b.config = e.epoch) ∧
  match observe e o with
  | .reset => next.arch = e.epoch.boot ∧ next.pending = none
  | .stutter => next.arch = b.arch ∧ next.pending = served
  | .event r =>
    let w := b.config.image.fetch b.arch.pc
    served = some ⟨b.trace.epoch, ⟨b.arch.pc, w⟩, true⟩ ∧
    next.pending = none ∧ Effect b.arch next.arch w r

/-- Safety target for one continuing reference execution. Progress is separate. -/
def Matches {m : Machine H} {s : Schedule} (run : Run m s) (ref : Nat → Boundary) : Prop :=
  Initial m s (run.state 0) (ref 0) ∧
  ∀ t, let a := accepted s (fun i => (run.output i).ready)
       Advance (s.edge t) (a t) (ref t) (run.output t) (ref (t+1)) ∧
       Related m (run.state (t+1)) (a (t+1)) (ref (t+1))

end SpinalLean.RVFI.Add

import AddInterface

/-! One aligned RV64I load, slice spinallean.rv64.load.v1.
    The epoch fixes memory as a function from addresses to bytes. A report
    is checked against those bytes. It never supplies them. -/
namespace SpinalLean.RVFI.Load
open _root_.SpinalLean.RVFI.Add (Word Reg Insn Arch Request Payload Output)

/-! ## Independent byte model -/

abbrev Byte := BitVec 8
abbrev Memory := Word → Byte

/-- Little-endian value of n bytes from p. The address sum wraps at 2^64. -/
def gather (m : Memory) (p : Word) : Nat → Nat
  | 0 => 0
  | n+1 => gather m p n + 2^(8*n) * (m (p + BitVec.ofNat 64 n)).toNat

def rd (w : Insn) : Reg := w.extractLsb' 7 5
def rs1 (w : Insn) : Reg := w.extractLsb' 15 5
def offset (w : Insn) : Word := (w.extractLsb' 20 12).signExtend 64
/-- 1, 2, 4 or 8 bytes. -/
def size (w : Insn) : Nat := 2^(w.extractLsb' 12 2).toNat
def unsigned (w : Insn) : Bool := w.getLsbD 14

/-- LB, LH, LW, LD, LBU, LHU and LWU. Major opcode 3 with funct3 7 is reserved. -/
def IsLoad (w : Insn) : Prop := w.extractLsb' 0 7 = 0x03 ∧ w.extractLsb' 12 3 ≠ 7

def address (a : Arch) (w : Insn) : Word := a.x (rs1 w) + offset w

def extend (zeros : Bool) (n v : Nat) : Word :=
  if zeros then BitVec.ofNat 64 v else (BitVec.ofNat (8*n) v).signExtend 64

def loaded (m : Memory) (a : Arch) (w : Insn) : Word :=
  extend (unsigned w) (size w) (gather m (address a w) (size w))

/-- The reference step has no report argument. Sources use the old state. -/
def execute (m : Memory) (a : Arch) (w : Insn) : Arch where
  pc := a.pc + 4
  x k := if k = 0 then 0 else if k = rd w then loaded m a w else a.x k

/-! ## Observation rule
RVFI aligned memory mode. mem_addr is the containing eight-byte word. -/

def base (p : Word) : Word := BitVec.ofNat 64 (p.toNat / 8 * 8)
def lane (p : Word) : Nat := p.toNat % 8
def byte (d : Word) (i : Nat) : Byte := d.extractLsb' (8*i) 8

/-- The mask selects exactly the n bytes from p. Selected lanes equal
    memory. Other lanes and mem_wdata are unconstrained. -/
structure Read (m : Memory) (p : Word) (n : Nat) (r : Payload) : Prop where
  addr : r.mem_addr = base p
  mask : ∀ i, i < 8 → (r.mem_rmask.getLsbD i = true ↔
    ∃ k, k < n ∧ base p + BitVec.ofNat 64 i = p + BitVec.ofNat 64 k)
  data : ∀ i, i < 8 → r.mem_rmask.getLsbD i = true →
    byte r.mem_rdata i = m (base p + BitVec.ofNat 64 i)
  write : r.mem_wmask = 0

/-- rs2 is unused. RVFI permits any reported index with its old value. -/
structure Effect (m : Memory) (old new : Arch) (w : Insn) (r : Report Payload) : Prop where
  state : new = execute m old w
  normal : r.trap = false ∧ r.payload.halt = false ∧ r.payload.intr = false ∧
    r.payload.mode = 3 ∧ r.payload.ixl = 2
  insn : r.payload.insn = w
  source : r.payload.rs1_addr = rs1 w ∧ r.payload.rs1_rdata = old.x (rs1 w)
  unused : r.payload.rs2_rdata = old.x r.payload.rs2_addr
  write : r.payload.rd_addr = rd w ∧ r.payload.rd_wdata = new.x (rd w)
  pc : r.payload.pc_rdata = old.pc ∧ r.payload.pc_wdata = new.pc
  read : Read m (address old w) (size w) r.payload

/-! ## Legal inputs and causal environment -/

/-- Fixed before any hardware step. The instruction and data sides are
    separate inputs, so coherent flat memory is a special case. -/
structure Epoch where
  boot : Arch
  aligned : boot.pc.toNat % 4 = 0
  zero : boot.x 0 = 0
  word : Insn
  load : IsLoad word
  mem : Memory
  natural : (address boot word).toNat % size word = 0

structure Edge where
  epoch : Epoch
  reset : Bool
  grant : Bool

/-- Only entry into reset may change the epoch. -/
structure Schedule where
  edge : Nat → Edge
  starts : (edge 0).reset = true
  stable : ∀ t, (edge (t+1)).reset = false ∨ (edge t).reset = true →
    (edge (t+1)).epoch = (edge t).epoch

/-- read is a request for the eight bytes around an address. -/
structure Signals extends Output where
  read : Option Word

/-- Data appears only as a response to an earlier request. -/
inductive Drive where
  | reset (boot : Arch)
  | active (fetch : Option Request) (data : Option Word)

structure Env where
  taken : Bool
  read : Option Word

def bus (m : Memory) (p : Word) : Word := BitVec.ofNat 64 (gather m (base p) 8)

def Edge.drive (e : Edge) (v : Env) : Drive :=
  if e.reset then .reset e.epoch.boot
  else .active (if v.taken then none else some ⟨e.epoch.boot.pc, e.epoch.word⟩)
    (if e.grant then v.read.map (bus e.epoch.mem) else none)

def Edge.nextEnv (e : Edge) (v : Env) (o : Signals) : Env :=
  if e.reset then ⟨false, none⟩
  else ⟨v.taken || o.ready, if o.read.isSome then o.read else if e.grant then none else v.read⟩

def envAt (s : Schedule) (o : Nat → Signals) : Nat → Env
  | 0 => ⟨false, none⟩
  | t+1 => (s.edge t).nextEnv (envAt s o t) (o t)

def driveAt (s : Schedule) (o : Nat → Signals) (t : Nat) : Drive :=
  (s.edge t).drive (envAt s o t)

/-- No drive depends on a current or future output. -/
theorem drive_causal (s s' : Schedule) (o o' : Nat → Signals) (t : Nat)
    (inputs : ∀ i, i ≤ t → s.edge i = s'.edge i) (past : ∀ i, i < t → o i = o' i) :
    driveAt s o t = driveAt s' o' t := by
  have env : envAt s o t = envAt s' o' t := by
    induction t with
    | zero => rfl
    | succ t ih =>
      rw [envAt, envAt, ih (fun i h => inputs i (Nat.le_succ_of_le h))
        (fun i h => past i (Nat.lt_succ_of_lt h)), inputs t (Nat.le_succ t),
        past t (Nat.lt_succ_self t)]
  rw [driveAt, driveAt, env, inputs t (Nat.le_refl t)]

/-! ## Executions and the continuing reference -/

structure Result (H : Type) where
  output : Signals
  next : H

structure Machine (H : Type) where
  powerOn : H → Prop
  feasible : ∃ h, powerOn h
  project : H → Arch
  step : H → Drive → Result H → Prop
  total : ∀ h d, ∃ y, step h d y

variable {H : Type}

structure Run (m : Machine H) (s : Schedule) where
  state : Nat → H
  output : Nat → Signals
  start : m.powerOn (state 0)
  steps : ∀ t, m.step (state t) (driveAt s output t) ⟨output t, state (t+1)⟩

/-- pending holds the epoch of the accepted load. -/
structure Boundary where
  config : Epoch
  arch : Arch
  trace : State Payload
  pending : Option Nat

def initial (s : Schedule) : Boundary :=
  ⟨(s.edge 0).epoch, (s.edge 0).epoch.boot, RVFI.initial, none⟩

def work (v : Env) (b : Boundary) (o : Signals) : Option Nat :=
  if !v.taken && o.ready then some b.trace.epoch else b.pending

/-- One edge. The event clause takes memory, registers and instruction
    from the epoch and the old reference state. -/
def Advance (e : Edge) (v : Env) (b : Boundary) (o : Signals) (next : Boundary) : Prop :=
  RVFI.step b.trace ⟨e.reset, o.valid, o.report⟩ = .ok next.trace ∧
  next.config = e.epoch ∧ (e.reset = false → b.config = e.epoch) ∧
  if e.reset then next.arch = e.epoch.boot ∧ next.pending = none
  else if o.valid then
    work v b o = some b.trace.epoch ∧ next.pending = none ∧
    Effect e.epoch.mem b.arch next.arch e.epoch.word o.report
  else next.arch = b.arch ∧ next.pending = work v b o

/-- Required after each edge. Exactly one load is available per epoch. -/
def Related (m : Machine H) (h : H) (v : Env) (b : Boundary) : Prop :=
  m.project h = b.arch ∧ b.arch.x 0 = 0 ∧
  match b.pending with
  | some n => n = b.trace.epoch ∧ v.taken = true ∧ b.trace.nextOrder = 0
  | none => b.trace.nextOrder = if v.taken then 1 else 0

/-- Safety of one run against one reference. Progress is separate. -/
def Matches {m : Machine H} {s : Schedule} (r : Run m s) (ref : Nat → Boundary) : Prop :=
  m.powerOn (r.state 0) ∧ ref 0 = initial s ∧
  ∀ t, Advance (s.edge t) (envAt s r.output t) (ref t) (r.output t) (ref (t+1)) ∧
       Related m (r.state (t+1)) (envAt s r.output (t+1)) (ref (t+1))

end SpinalLean.RVFI.Load

import LoadMemory

/-! Aligned RV64I stores against an external RAM, slice spinallean.rv64.store.v1.
    The RAM sits in the environment. Only granted write commands change it.
    The reference memory comes from the epoch and the program. It never
    reads a report, a command or the RAM. -/
namespace SpinalLean.RVFI.Store
open _root_.SpinalLean.RVFI.Add (Word Reg Insn Arch Request Payload Output)
export _root_.SpinalLean.RVFI.Load (Byte Memory size rs1 base lane byte)

/-! ## Independent store -/

def rs2 (w : Insn) : Reg := w.extractLsb' 20 5
/-- The S-type offset is split over two fields. -/
def offset (w : Insn) : Word := (w.extractLsb' 25 7 ++ w.extractLsb' 7 5).signExtend 64

/-- SB, SH, SW and SD. Major opcode 0x23 with funct3 0 to 3. -/
def IsStore (w : Insn) : Prop := w.extractLsb' 0 7 = 0x23 ∧ (w.extractLsb' 12 3).toNat < 4

def address (a : Arch) (w : Insn) : Word := a.x (rs1 w) + offset w

/-- Byte k of v goes to address p + k for each k < n. Other bytes stay.
    This uses addresses only. It has no lane and no mask. -/
def put (p : Word) (n : Nat) (v : Word) (m : Memory) : Memory := fun a =>
  if (a - p).toNat < n then byte v (a - p).toNat else m a

/-- The reference step. It has no report or command argument. -/
def execute (a : Arch) : Arch := ⟨a.pc + 4, a.x⟩
def stored (m : Memory) (a : Arch) (w : Insn) : Memory :=
  put (address a w) (size w) (a.x (rs2 w)) m

/-! ## External RAM -/

/-- One beat on the write port. The RAM ignores the low three address bits. -/
structure Command where
  addr : Word
  mask : BitVec 8
  data : Word

/-- The RAM writes lane i of the addressed word when mask bit i is set. -/
def Command.apply (c : Command) (m : Memory) : Memory := fun a =>
  if base a = base c.addr ∧ c.mask.getLsbD (lane a) = true then byte c.data (lane a) else m a

/-- The command has the effect of the store on every memory. A byte that
    happens to keep its value therefore still counts. -/
def Carries (a : Arch) (w : Insn) (c : Command) : Prop := ∀ m, c.apply m = stored m a w

/-! ## Observation rule
RVFI aligned memory mode. mem_addr is the containing eight-byte word. -/

/-- The mask selects exactly the n bytes from p. Selected lanes carry the
    bytes of v. Other lanes and mem_rdata are unconstrained. -/
structure Wrote (p : Word) (n : Nat) (v : Word) (r : Payload) : Prop where
  addr : r.mem_addr = base p
  mask : ∀ i, i < 8 → (r.mem_wmask.getLsbD i = true ↔
    ∃ k, k < n ∧ base p + BitVec.ofNat 64 i = p + BitVec.ofNat 64 k)
  data : ∀ i k, i < 8 → k < n → base p + BitVec.ofNat 64 i = p + BitVec.ofNat 64 k →
    byte r.mem_wdata i = byte v k
  read : r.mem_rmask = 0

structure Effect (old new : Arch) (w : Insn) (r : Report Payload) : Prop where
  state : new = execute old
  normal : r.trap = false ∧ r.payload.halt = false ∧ r.payload.intr = false ∧
    r.payload.mode = 3 ∧ r.payload.ixl = 2
  insn : r.payload.insn = w
  source : r.payload.rs1_addr = rs1 w ∧ r.payload.rs1_rdata = old.x (rs1 w)
  value : r.payload.rs2_addr = rs2 w ∧ r.payload.rs2_rdata = old.x (rs2 w)
  nowrite : r.payload.rd_addr = 0 ∧ r.payload.rd_wdata = 0
  pc : r.payload.pc_rdata = old.pc ∧ r.payload.pc_wdata = new.pc
  wrote : Wrote (address old w) (size w) (old.x (rs2 w)) r.payload

/-! ## Legal inputs and causal environment -/

/-- Fixed before any hardware step. A store leaves x unchanged, so boot
    alone decides every address. The program is separate from mem. -/
structure Epoch where
  boot : Arch
  aligned : boot.pc.toNat % 4 = 0
  zero : boot.x 0 = 0
  mem : Memory
  program : Nat → Insn
  demand : Nat
  bound : 1 ≤ demand ∧ demand ≤ 2^64
  store : ∀ k, k < demand → IsStore (program k)
  natural : ∀ k, k < demand → (address boot (program k)).toNat % size (program k) = 0

/-- The reference run. Both functions take epoch inputs only. -/
def Epoch.archAt (e : Epoch) (k : Nat) : Arch := ⟨e.boot.pc + BitVec.ofNat 64 (4*k), e.boot.x⟩
def Epoch.memAt (e : Epoch) : Nat → Memory
  | 0 => e.mem
  | k+1 => stored (e.memAt k) e.boot (e.program k)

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

/-- write is the only port to the RAM. It is observed next to RVFI and
    it is not part of the report. -/
structure Signals extends Output where
  write : Option Command

inductive Drive where
  | reset (boot : Arch)
  | active (fetch : Option Request) (grant : Bool)

structure Env where
  count : Nat
  ram : Memory

def Edge.offer (e : Edge) (v : Env) : Bool := !e.reset && decide (v.count < e.epoch.demand)

/-- A store is accepted when the core is ready for an offered word. -/
def Edge.take (e : Edge) (v : Env) (o : Signals) : Bool := o.ready && e.offer v

def Edge.drive (e : Edge) (v : Env) : Drive :=
  if e.reset then .reset e.epoch.boot
  else .active (if e.offer v then
    some ⟨(e.epoch.archAt v.count).pc, e.epoch.program v.count⟩ else none) e.grant

/-- A command takes effect on a granted edge outside reset. -/
def Edge.fired (e : Edge) (o : Signals) : Option Command :=
  if e.reset then none else if e.grant then o.write else none

/-- Reset loads the RAM with the bytes of the epoch. -/
def Edge.nextEnv (e : Edge) (v : Env) (o : Signals) : Env :=
  if e.reset then ⟨0, e.epoch.mem⟩
  else ⟨if e.take v o then v.count + 1 else v.count,
    match e.fired o with | some c => c.apply v.ram | none => v.ram⟩

def envAt (s : Schedule) (o : Nat → Signals) : Nat → Env
  | 0 => ⟨0, (s.edge 0).epoch.mem⟩
  | t+1 => (s.edge t).nextEnv (envAt s o t) (o t)

def driveAt (s : Schedule) (o : Nat → Signals) (t : Nat) : Drive :=
  (s.edge t).drive (envAt s o t)

/-- No drive depends on a current or future output. -/
theorem drive_causal (s s' : Schedule) (o o' : Nat → Signals) (t : Nat)
    (inputs : ∀ i, i ≤ t → s.edge i = s'.edge i) (past : ∀ i, i < t → o i = o' i) :
    driveAt s o t = driveAt s' o' t := by
  have env : envAt s o t = envAt s' o' t := by
    induction t with
    | zero => rw [envAt, envAt, inputs 0 (Nat.le_refl 0)]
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

/-- pending is none without an accepted store. Otherwise it tells if the
    write of that store has reached the RAM. The store has index
    trace.nextOrder in the program. -/
structure Boundary where
  config : Epoch
  arch : Arch
  mem : Memory
  trace : State Payload
  pending : Option Bool

def Boundary.word (b : Boundary) : Insn := b.config.program b.trace.nextOrder

def initial (s : Schedule) : Boundary :=
  ⟨(s.edge 0).epoch, (s.edge 0).epoch.boot, (s.edge 0).epoch.mem, RVFI.initial, none⟩

/-- A second store waits until the first one has retired. -/
inductive Accept : Bool → Option Bool → Option Bool → Prop
  | hold p : Accept false p p
  | take : Accept true none (some false)

/-- Each effect on the RAM uses up one accepted store that has not
    written. There is no rule for any other effect. -/
inductive Send (a : Arch) (w : Insn) : Option Command → Option Bool → Option Bool → Prop
  | quiet p : Send a w none p p
  | fire c : Carries a w c → Send a w (some c) (some false) (some true)

/-- One edge. Acceptance comes first, then the RAM effect, then the report.
    The store must have reached the RAM when it is reported. -/
def Advance (e : Edge) (v : Env) (b : Boundary) (o : Signals) (next : Boundary) : Prop :=
  RVFI.step b.trace ⟨e.reset, o.valid, o.report⟩ = .ok next.trace ∧
  next.config = e.epoch ∧ (e.reset = false → b.config = e.epoch) ∧
  if e.reset then next.arch = e.epoch.boot ∧ next.mem = e.epoch.mem ∧ next.pending = none
  else ∃ p q, Accept (e.take v o) b.pending p ∧ Send b.arch b.word (e.fired o) p q ∧
    if o.valid then
      q = some true ∧ next.pending = none ∧ next.mem = stored b.mem b.arch b.word ∧
      Effect b.arch next.arch b.word o.report
    else next.arch = b.arch ∧ next.mem = b.mem ∧ next.pending = q

/-- Safety of one run against one reference. Progress is separate. The RAM
    is absent here. Reference.lean derives its contents. -/
def Matches {m : Machine H} {s : Schedule} (r : Run m s) (ref : Nat → Boundary) : Prop :=
  m.powerOn (r.state 0) ∧ ref 0 = initial s ∧
  ∀ t, Advance (s.edge t) (envAt s r.output t) (ref t) (r.output t) (ref (t+1)) ∧
       m.project (r.state (t+1)) = (ref (t+1)).arch

end SpinalLean.RVFI.Store

import LoadMemory.Reference

/-! A single-load example machine. It sees memory only as bus responses. -/
namespace SpinalLean.RVFI.Load.Witness
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Request Payload Output)

/-! ## Data path, written with shifts and bit masks -/

def ones (w : Insn) : BitVec 8 := BitVec.ofNat 8 (2^size w - 1)

def narrow (w : Insn) (p d : Word) : Word :=
  let v := (d >>> (8 * (p.extractLsb' 0 3).toNat)).setWidth (8 * size w)
  if unsigned w then v.setWidth 64 else v.signExtend 64

def retire (a : Arch) (w : Insn) (d : Word) : Arch :=
  ⟨a.pc + 4, fun k => if k = 0 then 0 else if k = rd w then narrow w (address a w) d else a.x k⟩

/-- noise supplies the fields the rule leaves free. -/
def report (a : Arch) (w : Insn) (d : Word) (noise : Payload) : Report Payload :=
  let p := address a w
  let a' := retire a w d
  ⟨0, false, {
    insn := w, halt := false, intr := false, mode := 3, ixl := 2
    rs1_addr := rs1 w, rs2_addr := noise.rs2_addr, rd_addr := rd w
    rs1_rdata := a.x (rs1 w), rs2_rdata := a.x noise.rs2_addr, rd_wdata := a'.x (rd w)
    pc_rdata := a.pc, pc_wdata := a'.pc
    mem_addr := (p >>> 3) <<< 3, mem_rmask := ones w <<< (p.extractLsb' 0 3).toNat
    mem_wmask := 0, mem_rdata := d, mem_wdata := noise.mem_wdata }⟩

theorem narrow_bus (m : Memory) (a : Arch) (w : Insn)
    (al : (address a w).toNat % size w = 0) :
    narrow w (address a w) (bus m (address a w)) = loaded m a w := by
  have fit := fits (size_cases w) al
  have low : ((address a w).extractLsb' 0 3).toNat = lane (address a w) := by
    rw [BitVec.extractLsb'_toNat, Nat.shiftRight_zero]; rfl
  have value := gather_lanes (m := m) (p := address a w) (d := bus m (address a w))
    (o := lane (address a w)) (n := size w)
    (fun k hk => by rw [byte_bus _ _ _ (by omega), lane_add _ _ (by omega)])
  have v : ((bus m (address a w)) >>> (8 * lane (address a w))).setWidth (8 * size w) =
      BitVec.ofNat (8 * size w) (gather m (address a w) (size w)) := by
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_setWidth, BitVec.toNat_ushiftRight, Nat.shiftRight_eq_div_pow, value,
      BitVec.toNat_ofNat, Nat.mod_eq_of_lt (gather_lt _ _ _)]
  unfold narrow loaded extend
  rw [low]
  dsimp only
  rw [v]
  split
  · apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_setWidth, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.mod_eq_of_lt (gather_lt _ _ _)]
  · rfl

/-- The data path meets the rule for every legal load and every memory. -/
theorem report_effect (m : Memory) (a : Arch) (w : Insn) (noise : Payload)
    (al : (address a w).toNat % size w = 0) :
    let d := bus m (address a w)
    retire a w d = execute m a w ∧
    Effect m a (execute m a w) w (report a w d noise) := by
  have fit := fits (size_cases w) al
  have st : retire a w (bus m (address a w)) = execute m a w := by
    unfold retire execute
    rw [narrow_bus m a w al]
  have low : ((address a w).extractLsb' 0 3).toNat = lane (address a w) := by
    rw [BitVec.extractLsb'_toNat, Nat.shiftRight_zero]; rfl
  refine ⟨st, rfl, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, ⟨rfl, rfl⟩, rfl,
    ⟨rfl, congrArg (fun b => b.x (rd w)) st⟩, ⟨rfl, rfl⟩, ?_, ?_, ?_, rfl⟩
  · apply BitVec.eq_of_toNat_eq
    show (((address a w) >>> 3) <<< 3).toNat = _
    have := (address a w).isLt
    rw [BitVec.toNat_shiftLeft, BitVec.toNat_ushiftRight, base_toNat,
      Nat.shiftRight_eq_div_pow, Nat.shiftLeft_eq]
    omega
  · rw [mask_exact fit]
    show ones w <<< ((address a w).extractLsb' 0 3).toNat = _
    rw [low, ones]
    apply BitVec.eq_of_toNat_eq
    rw [BitVec.toNat_shiftLeft, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
      Nat.shiftLeft_eq, Nat.shiftLeft_eq, Nat.mod_mul_mod]
  · exact fun i hi _ => byte_bus m _ i hi

/-! ## Machine -/

inductive Phase where
  | idle
  | ask (w : Insn)
  | wait (w : Insn)
  | done

structure Core where
  arch : Arch
  phase : Phase

/-- Reset loads only the boot registers. tamper is the identity on the
    good machine. A fault can change the response before it is used. -/
def tick (tamper : Word → Word) (noise : Signals) (h : Core) : Drive → Result Core
  | .reset boot => ⟨noise, ⟨boot, .idle⟩⟩
  | .active fetch data =>
    let quiet (ready : Bool) (read : Option Word) : Signals := ⟨⟨ready, false, noise.report⟩, read⟩
    match h.phase with
    | .idle => ⟨quiet true none, ⟨h.arch, match fetch with | some q => .ask q.word | none => .idle⟩⟩
    | .ask w => ⟨quiet false (some (address h.arch w)), ⟨h.arch, .wait w⟩⟩
    | .wait w =>
      match data with
      | none => ⟨quiet false none, h⟩
      | some d => ⟨⟨⟨false, true, report h.arch w (tamper d) noise.report.payload⟩, none⟩,
                   ⟨retire h.arch w (tamper d), .done⟩⟩
    | .done => ⟨quiet false none, h⟩

def silent : Signals := ⟨⟨false, false, ⟨0, false, ⟨0, false, false, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0⟩⟩⟩, none⟩

def machine (tamper : Word → Word) : Machine Core where
  powerOn _ := True
  feasible := ⟨⟨⟨0, fun _ => 0⟩, .done⟩, trivial⟩
  project h := h.arch
  step h d y := ∃ noise, y = tick tamper noise h d
  total _ _ := ⟨_, silent, rfl⟩

abbrev good := machine id

/-! ## Safety on every schedule -/

/-- Ties the core, the environment and the reference after an edge. -/
def Inv (e : Epoch) (h : Core) (v : Env) (b : Boundary) : Prop :=
  b.config = e ∧ h.arch = b.arch ∧ b.arch.x 0 = 0 ∧
  match h.phase with
  | .idle => b.arch = e.boot ∧ v.taken = false ∧ b.pending = none ∧ b.trace.nextOrder = 0
  | .ask w => b.arch = e.boot ∧ w = e.word ∧ v.taken = true ∧
      b.pending = some b.trace.epoch ∧ b.trace.nextOrder = 0
  | .wait w => b.arch = e.boot ∧ w = e.word ∧ v.taken = true ∧
      b.pending = some b.trace.epoch ∧ b.trace.nextOrder = 0 ∧
      (v.read = some (address e.boot w))
  | .done => v.taken = true ∧ b.pending = none ∧ b.trace.nextOrder = 1

theorem Inv.related {e : Epoch} {h : Core} {v : Env} {b : Boundary} (i : Inv e h v b) :
    Related good h v b := by
  obtain ⟨_, proj, zero, i⟩ := i
  refine ⟨proj, zero, ?_⟩
  split at i
  · rw [i.2.2.1, i.2.1]; exact i.2.2.2
  · rw [i.2.2.2.1]; exact ⟨rfl, i.2.2.1, i.2.2.2.2⟩
  · rw [i.2.2.2.1]; exact ⟨rfl, i.2.2.1, i.2.2.2.2.1⟩
  · rw [i.2.1, i.1]; exact i.2.2

theorem edge_reset (e : Edge) (rst : e.reset = true) (v : Env) (b : Boundary) (o : Signals)
    (noise : Signals) (h : Core) :
    Advance e v b o (follow e v b o) ∧
    Inv e.epoch (tick id noise h (e.drive v)).next (e.nextEnv v o) (follow e v b o) := by
  obtain ⟨epoch, reset, grant⟩ := e
  cases rst
  exact ⟨⟨rfl, rfl, (fun h => nomatch h), rfl, rfl⟩, rfl, rfl, epoch.zero, rfl, rfl, rfl, rfl⟩

theorem edge_active (e : Edge) (act : e.reset = false) (v : Env) (b : Boundary) (h : Core)
    (i : Inv e.epoch h v b) (noise : Signals) :
    let y := tick id noise h (e.drive v)
    Advance e v b y.output (follow e v b y.output) ∧
    Inv e.epoch y.next (e.nextEnv v y.output) (follow e v b y.output) := by
  obtain ⟨epoch, reset, grant⟩ := e
  obtain ⟨config, arch, ⟨tep, rstd, ord, evs⟩, pending⟩ := b
  obtain ⟨harch, phase⟩ := h
  obtain ⟨taken, read⟩ := v
  obtain ⟨cfg, proj, zero, i⟩ := i
  dsimp only at act cfg proj zero i
  subst act cfg proj
  cases phase with
  | idle =>
    obtain ⟨boot, rfl, rfl, rfl⟩ := i
    exact ⟨⟨rfl, rfl, fun _ => rfl, rfl, rfl⟩, rfl, rfl, zero, boot, rfl, rfl, rfl, rfl⟩
  | ask w =>
    obtain ⟨boot, rfl, rfl, rfl, rfl⟩ := i
    refine ⟨⟨rfl, rfl, fun _ => rfl, rfl, rfl⟩, rfl, rfl, zero, boot, rfl, rfl, rfl, rfl, ?_⟩
    show some _ = some _
    rw [boot]
  | wait w =>
    obtain ⟨boot, rfl, rfl, rfl, rfl, rfl⟩ := i
    cases grant
    · exact ⟨⟨rfl, rfl, fun _ => rfl, rfl, rfl⟩, rfl, rfl, zero, boot, rfl, rfl, rfl, rfl, rfl⟩
    · subst boot
      have eff := report_effect config.mem config.boot config.word noise.report.payload
        config.natural
      exact ⟨⟨rfl, rfl, fun _ => rfl, rfl, rfl, eff.2⟩, rfl, eff.1, rfl, rfl, rfl, rfl⟩
  | done =>
    obtain ⟨rfl, rfl, rfl⟩ := i
    exact ⟨⟨rfl, rfl, fun _ => rfl, rfl, rfl⟩, rfl, rfl, zero, rfl, rfl, rfl⟩

/-- The unique reference of any run. -/
def reference (s : Schedule) (o : Nat → Signals) : Nat → Boundary
  | 0 => initial s
  | t+1 => follow (s.edge t) (envAt s o t) (reference s o t) (o t)

variable {s : Schedule}

theorem invariant (r : Run good s) (t : Nat) :
    Advance (s.edge t) (envAt s r.output t) (reference s r.output t) (r.output t)
      (reference s r.output (t+1)) ∧
    Inv (s.edge t).epoch (r.state (t+1)) (envAt s r.output (t+1)) (reference s r.output (t+1)) := by
  induction t with
  | zero =>
    obtain ⟨noise, st⟩ := r.steps 0
    have nx : r.state 1 = _ := congrArg Result.next st
    rw [nx]
    exact edge_reset _ s.starts _ _ _ noise _
  | succ t ih =>
    obtain ⟨noise, st⟩ := r.steps (t+1)
    have nx : r.state (t+2) = _ := congrArg Result.next st
    have out : r.output (t+1) = _ := congrArg Result.output st
    rw [nx]
    cases rst : (s.edge (t+1)).reset
    · have i := ih.2
      rw [← s.stable t (.inl rst)] at i
      have e := edge_active _ rst _ _ _ i noise
      dsimp only at e
      unfold driveAt at out
      rw [← out] at e
      exact e
    · exact edge_reset _ rst _ _ _ noise _

/-- Every run on every legal schedule matches, including later resets. -/
theorem safe (r : Run good s) : Matches r (reference s r.output) :=
  ⟨r.start, rfl, fun t => ⟨(invariant r t).1, (invariant r t).2.related⟩⟩

/-! ## The load retires -/

/-- From one reset edge, count active edges until the first grant that can
    answer the data request. -/
theorem retires (r : Run good s) (t n : Nat) (rst : (s.edge t).reset = true)
    (act : ∀ i, i ≤ n → (s.edge (t+3+i)).reset = false)
    (a1 : (s.edge (t+1)).reset = false) (a2 : (s.edge (t+2)).reset = false)
    (low : ∀ i, i < n → (s.edge (t+3+i)).grant = false)
    (high : (s.edge (t+3+n)).grant = true) :
    (r.output (t+3+n)).valid = true ∧
    (r.output (t+3+n)).report.payload.mem_rdata =
      bus (s.edge t).epoch.mem (address (s.edge t).epoch.boot (s.edge t).epoch.word) := by
  have ph1 : (r.state (t+1)).phase = .idle := by
    obtain ⟨noise, st⟩ := r.steps t
    have nx := congrArg Result.next st
    rw [driveAt, Edge.drive, rst] at nx
    exact congrArg Core.phase nx
  have tk1 : (envAt s r.output (t+1)).taken = false := by
    rw [envAt, Edge.nextEnv, rst]; rfl
  have ph2 : (r.state (t+2)).phase = .ask (s.edge (t+1)).epoch.word := by
    obtain ⟨noise, st⟩ := r.steps (t+1)
    have nx := congrArg Result.next st
    rw [driveAt, Edge.drive, a1, tk1] at nx
    unfold tick at nx
    rw [ph1] at nx
    exact congrArg Core.phase nx
  have ph3 : (r.state (t+3)).phase = .wait (s.edge (t+1)).epoch.word := by
    obtain ⟨noise, st⟩ := r.steps (t+2)
    have nx := congrArg Result.next st
    rw [driveAt, Edge.drive, a2] at nx
    unfold tick at nx
    rw [ph2] at nx
    exact congrArg Core.phase nx
  have ep : ∀ i, i ≤ n → (s.edge (t+3+i)).epoch = (s.edge t).epoch := by
    intro i
    induction i with
    | zero =>
      intro h
      exact (s.stable (t+2) (.inl (act 0 h))).trans
        ((s.stable (t+1) (.inl a2)).trans (s.stable t (.inl a1)))
    | succ i ih => exact fun h => (s.stable (t+3+i) (.inl (act (i+1) h))).trans (ih (by omega))
  have phase : ∀ i, i ≤ n → (r.state (t+3+i)).phase = .wait (s.edge (t+1)).epoch.word := by
    intro i
    induction i with
    | zero => exact fun _ => ph3
    | succ i ih =>
      intro h
      obtain ⟨noise, st⟩ := r.steps (t+3+i)
      have nx := congrArg Result.next st
      rw [driveAt, Edge.drive, act i (by omega), low i (by omega)] at nx
      unfold tick at nx
      rw [ih (by omega)] at nx
      exact (congrArg Core.phase nx).trans (ih (by omega))
  have inv := (invariant r (t+2+n)).2
  rw [show t+2+n+1 = t+3+n by omega] at inv
  have e2 : (s.edge (t+2+n)).epoch = (s.edge t).epoch := by
    cases n with
    | zero => exact (s.stable (t+1) (.inl a2)).trans (s.stable t (.inl a1))
    | succ n => rw [show t+2+(n+1) = t+3+n by omega]; exact ep n (by omega)
  rw [e2] at inv
  obtain ⟨_, proj, _, inv⟩ := inv
  rw [phase n (Nat.le_refl n)] at inv
  obtain ⟨boot, word, _, _, _, read⟩ := inv
  obtain ⟨noise, st⟩ := r.steps (t+3+n)
  have out := congrArg Result.output st
  rw [driveAt, Edge.drive, act n (Nat.le_refl n), high] at out
  unfold tick at out
  rw [phase n (Nat.le_refl n), read, ep n (Nat.le_refl n), word] at out
  have out : r.output (t+3+n) = _ := out
  rw [out]
  exact ⟨rfl, rfl⟩

/-! ## Every legal epoch has a complete execution -/

def states (m : Word → Word) (s : Schedule) (power : Core) (noise : Nat → Signals) :
    Nat → Core × Env
  | 0 => (power, ⟨false, none⟩)
  | t+1 =>
    let x := states m s power noise t
    let y := tick m (noise t) x.1 ((s.edge t).drive x.2)
    (y.next, (s.edge t).nextEnv x.2 y.output)

theorem states_env (m : Word → Word) (s : Schedule) (power : Core) (noise : Nat → Signals)
    (t : Nat) :
    envAt s (fun t => (tick m (noise t) (states m s power noise t).1
      ((s.edge t).drive (states m s power noise t).2)).output) t = (states m s power noise t).2 := by
  induction t with
  | zero => rfl
  | succ t ih => rw [envAt, ih]; rfl

/-- Run either machine from any power-on state with any free outputs. -/
def simulate (m : Word → Word) (s : Schedule) (power : Core) (noise : Nat → Signals) :
    Run (machine m) s :=
  let x := states m s power noise
  let output := fun t => (tick m (noise t) (x t).1 ((s.edge t).drive (x t).2)).output
  { state := fun t => (x t).1
    output := output
    start := trivial
    steps := by
      intro t
      unfold driveAt
      rw [states_env]
      exact ⟨noise t, rfl⟩ }

/-- held extra reset edges, then n waiting edges before the first grant
    that counts. Other grants are free. -/
def plan (e : Epoch) (held n : Nat) (other : Nat → Bool) : Schedule where
  edge t := ⟨e, decide (t ≤ held),
    if t < held + 3 then other t else if t < held + 3 + n then false
    else if t = held + 3 + n then true else other t⟩
  starts := decide_eq_true (Nat.zero_le _)
  stable := fun _ _ => rfl

/-- The slice is not vacuous. For every legal epoch, reset length, response
    delay, power-on state and free output there is a matching run whose
    load retires with the bytes of that epoch. -/
theorem reachable (e : Epoch) (held n : Nat) (other : Nat → Bool) (power : Core)
    (noise : Nat → Signals) :
    let s := plan e held n other
    let r := simulate id s power noise
    let o := r.output (held+3+n)
    r.state 0 = power ∧ Matches r (reference s r.output) ∧ o.valid = true ∧
    o.report.payload.mem_rdata = bus e.mem (address e.boot e.word) ∧
    Effect e.mem e.boot (execute e.mem e.boot e.word) e.word o.report := by
  dsimp only
  have act : ∀ t, held < t → ((plan e held n other).edge t).reset = false :=
    fun t h => decide_eq_false (by omega)
  have ret := retires (simulate id (plan e held n other) power noise) held n
    (decide_eq_true (Nat.le_refl held)) (fun i _ => act _ (by omega)) (act _ (by omega))
    (act _ (by omega))
    (fun i h => by
      show (if _ then _ else _) = false
      rw [ite_eq_right (by omega), ite_eq_left (by omega)])
    (by
      show (if _ then _ else _) = true
      rw [ite_eq_right (by omega), ite_eq_right (by omega), ite_eq_left rfl])
  exact ⟨rfl, safe _, ret.1, ret.2,
    ((safe _).event _ (act _ (by omega)) ret.1).2⟩

end SpinalLean.RVFI.Load.Witness

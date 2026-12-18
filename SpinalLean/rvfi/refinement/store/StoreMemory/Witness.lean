import StoreMemory.Reference

/-! An example store machine. Its write port is the only path to the RAM.
    The parameter adds a hidden write before each real one. none is the
    correct machine. The fault file uses some f. -/
namespace SpinalLean.RVFI.Store.Witness
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Request Payload Output)
open Load (fits size_cases base_toNat base_add lane_add mask_exact)

/-! ## Data path, written with shifts and bit masks -/

def ones (w : Insn) : BitVec 8 := BitVec.ofNat 8 (2^size w - 1)

/-- The write command for a store from the registers in a. -/
def command (a : Arch) (w : Insn) : Command :=
  let p := address a w
  let sh := (p.extractLsb' 0 3).toNat
  ⟨(p >>> 3) <<< 3, ones w <<< sh, a.x (rs2 w) <<< (8 * sh)⟩

/-- noise supplies the fields the rule leaves free. -/
def report (n : Nat) (a : Arch) (w : Insn) (noise : Payload) : Report Payload :=
  let c := command a w
  ⟨BitVec.ofNat 64 n, false, {
    insn := w, halt := false, intr := false, mode := 3, ixl := 2
    rs1_addr := rs1 w, rs2_addr := rs2 w, rd_addr := 0
    rs1_rdata := a.x (rs1 w), rs2_rdata := a.x (rs2 w), rd_wdata := 0
    pc_rdata := a.pc, pc_wdata := a.pc + 4
    mem_addr := c.addr, mem_rmask := 0, mem_wmask := c.mask
    mem_rdata := noise.mem_rdata, mem_wdata := c.data }⟩

theorem low (p : Word) : (p.extractLsb' 0 3).toNat = lane p := by
  rw [BitVec.extractLsb'_toNat, Nat.shiftRight_zero]; rfl

theorem align (p : Word) : (p >>> 3) <<< 3 = base p := by
  apply BitVec.eq_of_toNat_eq
  have := p.isLt
  rw [BitVec.toNat_shiftLeft, BitVec.toNat_ushiftRight, base_toNat,
    Nat.shiftRight_eq_div_pow, Nat.shiftLeft_eq]
  omega

theorem ones_mask (w : Insn) (p : Word) :
    ones w <<< (p.extractLsb' 0 3).toNat = BitVec.ofNat 8 ((2^size w - 1) <<< lane p) := by
  rw [low, ones]
  apply BitVec.eq_of_toNat_eq
  rw [BitVec.toNat_shiftLeft, BitVec.toNat_ofNat, BitVec.toNat_ofNat,
    Nat.shiftLeft_eq, Nat.shiftLeft_eq, Nat.mod_mul_mod]

/-- Shifting by l lanes moves byte k to lane l + k. -/
theorem byte_shift (v : Word) (l k : Nat) (h : l + k < 8) :
    byte (v <<< (8 * l)) (l + k) = byte v k := by
  apply BitVec.eq_of_getLsbD_eq
  intro i hi
  simp only [Load.byte, BitVec.getLsbD_extractLsb', BitVec.getLsbD_shiftLeft]
  rw [show 8 * (l + k) + i - 8 * l = 8 * k + i by omega]
  simp only [hi, decide_true, Bool.true_and, show 8 * (l + k) + i < 64 by omega,
    show ¬ 8 * (l + k) + i < 8 * l by omega, decide_false, Bool.not_false]

/-- The command has the effect of the store on every memory. -/
theorem command_carries (a : Arch) (w : Insn) (al : (address a w).toNat % size w = 0) :
    Carries a w (command a w) := by
  have fit := fits (size_cases w) al
  refine (carries_exact al _).mpr ⟨?_, ?_, ?_⟩
  · show base ((address a w >>> 3) <<< 3) = _
    rw [align]
    apply BitVec.eq_of_toNat_eq
    rw [base_toNat, base_toNat]
    omega
  · exact ones_mask w _
  · intro k hk
    show byte (a.x (rs2 w) <<< (8 * ((address a w).extractLsb' 0 3).toNat)) _ = _
    rw [low]
    exact byte_shift _ _ _ (by omega)

/-- The data path meets the rule for every legal store. -/
theorem report_effect (n : Nat) (a : Arch) (w : Insn) (noise : Payload)
    (al : (address a w).toNat % size w = 0) :
    Effect a (execute a) w (report n a w noise) := by
  have fit := fits (size_cases w) al
  refine ⟨rfl, ⟨rfl, rfl, rfl, rfl, rfl⟩, rfl, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩, ⟨rfl, rfl⟩,
    ⟨align _, ?_, ?_, rfl⟩⟩
  · show ∀ i, i < 8 → ((ones w <<< ((address a w).extractLsb' 0 3).toNat).getLsbD i = true ↔ _)
    rw [ones_mask]
    exact (mask_exact fit _).mpr rfl
  · intro i k hi hk e
    rw [← lane_add _ k (by omega)] at e
    have e := congrArg BitVec.toNat e
    rw [base_add _ i hi, base_add _ _ (by omega)] at e
    show byte (a.x (rs2 w) <<< (8 * ((address a w).extractLsb' 0 3).toNat)) i = _
    rw [low, show i = lane (address a w) + k by omega]
    exact byte_shift _ _ _ (by omega)

/-! ## Machine -/

inductive Phase where
  | idle
  | decoy (f : Word) (w : Insn)
  | hold (w : Insn)
  | sent (w : Insn)

structure Core where
  arch : Arch
  order : Nat
  phase : Phase

/-- The hidden write uses the address and mask of c with its data changed. -/
def spoil (f : Word) (c : Command) : Command := { c with data := c.data ^^^ f }

/-- Reset loads the boot registers. A write command is offered on every
    edge of hold, and the edge grant decides if it takes effect. -/
def tick (d : Option Word) (noise : Signals) (h : Core) : Drive → Result Core
  | .reset boot => ⟨noise, ⟨boot, 0, .idle⟩⟩
  | .active fetch grant =>
    let quiet (ready : Bool) (write : Option Command) : Signals :=
      ⟨⟨ready, false, noise.report⟩, write⟩
    match h.phase with
    | .idle => ⟨quiet true none, { h with phase := match fetch with
        | some q => (match d with | some f => .decoy f q.word | none => .hold q.word)
        | none => .idle }⟩
    | .decoy f w => ⟨quiet false (some (spoil f (command h.arch w))),
        if grant then { h with phase := .hold w } else h⟩
    | .hold w => ⟨quiet false (some (command h.arch w)),
        if grant then { h with phase := .sent w } else h⟩
    | .sent w => ⟨⟨⟨false, true, report h.order h.arch w noise.report.payload⟩, none⟩,
        ⟨execute h.arch, h.order + 1, .idle⟩⟩

def silent : Signals := ⟨⟨false, false, ⟨0, false, ⟨0, false, false, 0, 0, 0, 0, 0, 0,
  0, 0, 0, 0, 0, 0, 0, 0, 0⟩⟩⟩, none⟩

def machine (d : Option Word) : Machine Core where
  powerOn _ := True
  feasible := ⟨⟨⟨0, fun _ => 0⟩, 0, .idle⟩, trivial⟩
  project h := h.arch
  step h dr y := ∃ noise, y = tick d noise h dr
  total _ _ := ⟨_, silent, rfl⟩

abbrev good := machine none

/-! ## The machine against the environment -/

/-- RAM contents after a hidden write, if there is one. -/
def early (d : Option Word) (c : Command) (m : Memory) : Memory :=
  match d with
  | some f => (spoil f c).apply m
  | none => m

/-- Ties the core and the environment after an edge of epoch e. It does
    not mention the reference. -/
def Ok (d : Option Word) (e : Epoch) (h : Core) (v : Env) : Prop :=
  h.arch = e.archAt h.order ∧
  match h.phase with
  | .idle => h.order ≤ e.demand ∧ v.count = h.order ∧ v.ram = e.memAt h.order
  | .decoy f w => d = some f ∧ w = e.program h.order ∧ h.order < e.demand ∧
      v.count = h.order + 1 ∧ v.ram = e.memAt h.order
  | .hold w => w = e.program h.order ∧ h.order < e.demand ∧ v.count = h.order + 1 ∧
      v.ram = early d (command h.arch w) (e.memAt h.order)
  | .sent w => w = e.program h.order ∧ h.order < e.demand ∧ v.count = h.order + 1 ∧
      v.ram = e.memAt (h.order + 1)

theorem natural_at (e : Epoch) (k : Nat) (hk : k < e.demand) :
    (address (e.archAt k) (e.program k)).toNat % size (e.program k) = 0 :=
  e.natural k hk

/-- A later write to the same lanes hides an earlier one. -/
theorem apply_over (c c' : Command) (ad : c'.addr = c.addr) (mk : c'.mask = c.mask) (m : Memory) :
    c.apply (c'.apply m) = c.apply m := by
  funext a
  unfold Command.apply
  by_cases l : base a = base c.addr ∧ c.mask.getLsbD (lane a) = true
  · rw [ite_eq_left l, ite_eq_left l]
  · rw [ite_eq_right l, ite_eq_right l, ite_eq_right]
    rwa [ad, mk]

theorem write_step (d : Option Word) (e : Epoch) (k : Nat) (hk : k < e.demand) :
    (command (e.archAt k) (e.program k)).apply (early d (command (e.archAt k) (e.program k))
      (e.memAt k)) = e.memAt (k+1) := by
  have c := command_carries _ _ (natural_at e k hk)
  rw [Epoch.memAt_succ, ← c]
  cases d with
  | none => rfl
  | some f => exact apply_over (command _ _) (spoil f (command _ _)) rfl rfl _

theorem ok_reset (d : Option Word) (e : Epoch) (grant : Bool) (h : Core) (v : Env)
    (noise : Signals) :
    let x : Edge := ⟨e, true, grant⟩
    let y := tick d noise h (x.drive v)
    Ok d e y.next (x.nextEnv v y.output) :=
  ⟨(Epoch.archAt_zero e).symm, Nat.zero_le _, rfl, rfl⟩

theorem ok_active (d : Option Word) (e : Epoch) (grant : Bool) (h : Core) (v : Env)
    (noise : Signals) (i : Ok d e h v) :
    let x : Edge := ⟨e, false, grant⟩
    let y := tick d noise h (x.drive v)
    Ok d e y.next (x.nextEnv v y.output) := by
  obtain ⟨arch, order, phase⟩ := h
  obtain ⟨count, ram⟩ := v
  obtain ⟨ha, i⟩ := i
  dsimp only at ha i
  subst ha
  dsimp only [Edge.drive, Edge.offer, Edge.take, Edge.nextEnv, Edge.fired]
  cases phase with
  | idle =>
    obtain ⟨le, rfl, rfl⟩ := i
    by_cases lt : count < e.demand
    · simp only [decide_eq_true lt]
      cases grant <;> cases d <;>
        first
        | exact ⟨rfl, rfl, lt, rfl, rfl⟩
        | exact ⟨rfl, rfl, rfl, lt, rfl, rfl⟩
    · simp only [decide_eq_false lt]
      cases grant <;> exact ⟨rfl, le, rfl, rfl⟩
  | decoy f w =>
    obtain ⟨rfl, rfl, lt, rfl, rfl⟩ := i
    cases grant <;>
      first
      | exact ⟨rfl, rfl, rfl, lt, rfl, rfl⟩
      | exact ⟨rfl, rfl, lt, rfl, rfl⟩
  | hold w =>
    obtain ⟨rfl, lt, rfl, rfl⟩ := i
    cases grant <;>
      first
      | exact ⟨rfl, rfl, lt, rfl, rfl⟩
      | exact ⟨rfl, rfl, lt, rfl, write_step d e order lt⟩
  | sent w =>
    obtain ⟨rfl, lt, rfl, rfl⟩ := i
    cases grant <;>
      exact ⟨Epoch.archAt_succ e order, lt, rfl, rfl⟩

variable {d : Option Word} {s : Schedule} {e : Epoch} {held : Nat}

/-- The environment invariant on every run of either machine. -/
theorem ok_run (r : Run (machine d) s) (t : Nat) :
    Ok d (s.edge t).epoch (r.state (t+1)) (envAt s r.output (t+1)) := by
  induction t with
  | zero =>
    obtain ⟨noise, st⟩ := r.steps 0
    have nx : r.state 1 = _ := congrArg Result.next st
    have out : r.output 0 = _ := congrArg Result.output st
    show Ok d _ _ ((s.edge 0).nextEnv _ _)
    rw [nx, out]
    have e : s.edge 0 = ⟨(s.edge 0).epoch, true, (s.edge 0).grant⟩ := by rw [← s.starts]
    unfold driveAt
    rw [e]
    exact ok_reset d _ _ _ _ noise
  | succ t ih =>
    obtain ⟨noise, st⟩ := r.steps (t+1)
    have nx : r.state (t+2) = _ := congrArg Result.next st
    have out : r.output (t+1) = _ := congrArg Result.output st
    show Ok d _ _ ((s.edge (t+1)).nextEnv _ _)
    rw [nx, out]
    unfold driveAt
    cases rst : (s.edge (t+1)).reset
    · have i := ih
      rw [← s.stable t (.inl rst)] at i
      have e : s.edge (t+1) = ⟨(s.edge (t+1)).epoch, false, (s.edge (t+1)).grant⟩ := by
        rw [← rst]
      rw [e]
      exact ok_active d _ _ _ _ noise i
    · have e : s.edge (t+1) = ⟨(s.edge (t+1)).epoch, true, (s.edge (t+1)).grant⟩ := by
        rw [← rst]
      rw [e]
      exact ok_reset d _ _ _ _ noise

/-! ## The correct machine against the reference -/

def pend : Phase → Option Bool
  | .hold _ => some false
  | .sent _ => some true
  | _ => none

/-- Ties the core and the reference after an edge of epoch e. -/
def Tied (e : Epoch) (h : Core) (b : Boundary) : Prop :=
  b.config = e ∧ b.arch = h.arch ∧ b.trace.nextOrder = h.order ∧ b.pending = pend h.phase

/-- The unique reference of any run. -/
def reference (s : Schedule) (o : Nat → Signals) : Nat → Boundary
  | 0 => initial s
  | t+1 => follow (s.edge t) (envAt s o t) (reference s o t) (o t)

theorem tied_reset (e : Epoch) (grant : Bool) (h : Core) (v : Env) (b : Boundary)
    (noise : Signals) :
    let x : Edge := ⟨e, true, grant⟩
    let y := tick none noise h (x.drive v)
    Advance x v b y.output (follow x v b y.output) ∧ Tied e y.next (follow x v b y.output) :=
  ⟨⟨rfl, rfl, (fun h => nomatch h), rfl, rfl, rfl⟩, rfl, rfl, rfl, rfl⟩

theorem order_toNat (e : Epoch) (k : Nat) (hk : k < e.demand) : (BitVec.ofNat 64 k).toNat = k := by
  rw [BitVec.toNat_ofNat]
  exact Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le hk e.bound.2)

/-- A quiet active edge advances to follow when acceptance and the RAM
    effect are allowed. -/
theorem quiet_follow {e : Edge} {v : Env} {b : Boundary} {o : Signals} {p q : Option Bool}
    (act : e.reset = false) (cfg : b.config = e.epoch) (val : o.valid = false)
    (acc : Accept (e.take v o) b.pending p) (snd : Send b.arch b.word (e.fired o) p q) :
    Advance e v b o (follow e v b o) := by
  obtain ⟨epoch, reset, grant⟩ := e
  dsimp only at act
  subst act
  refine ⟨?_, by unfold follow; cases o.valid <;> rfl, fun _ => cfg, p, q, acc, snd, ?_⟩
  · show RVFI.step _ ⟨false, o.valid, _⟩ = _
    rw [val]
    unfold follow
    rw [val]
    rfl
  · show if o.valid = true then _ else _
    rw [val]
    unfold follow
    rw [val]
    refine ⟨rfl, rfl, ?_⟩
    show (if _ then _ else _) = q
    rw [snd.eq, acc.eq]

theorem tied_active (e : Epoch) (grant : Bool) (h : Core) (v : Env) (b : Boundary)
    (noise : Signals) (i : Ok none e h v) (t : Tied e h b) :
    let x : Edge := ⟨e, false, grant⟩
    let y := tick none noise h (x.drive v)
    Advance x v b y.output (follow x v b y.output) ∧ Tied e y.next (follow x v b y.output) := by
  obtain ⟨arch, order, phase⟩ := h
  obtain ⟨count, ram⟩ := v
  obtain ⟨config, barch, mem, ⟨tep, rstd, ord, evs⟩, pending⟩ := b
  obtain ⟨ha, i⟩ := i
  obtain ⟨cfg, rfl, tord, tp⟩ := t
  dsimp only at ha i cfg tord tp
  subst ha cfg tord tp
  cases phase with
  | idle =>
    obtain ⟨le, rfl, rfl⟩ := i
    by_cases lt : count < config.demand
    · have tk : decide (count < config.demand) = true := decide_eq_true lt
      cases grant
      all_goals
      refine ⟨quiet_follow rfl rfl rfl (p := some false) ?_ (.quiet _), rfl, rfl, rfl, ?_⟩
      · show Accept (decide (count < config.demand)) none (some false)
        rw [tk]; exact .take
      · dsimp only [follow, tick, Edge.drive, Edge.offer, Edge.take, Edge.fired]
        simp only [tk]
        rfl
    · have tk : decide (count < config.demand) = false := decide_eq_false lt
      cases grant
      all_goals
      refine ⟨quiet_follow rfl rfl rfl (p := none) ?_ (.quiet _), rfl, rfl, rfl, ?_⟩
      · show Accept (decide (count < config.demand)) none none
        rw [tk]; exact .hold _
      · dsimp only [follow, tick, Edge.drive, Edge.offer, Edge.take, Edge.fired]
        simp only [tk]
        rfl
  | decoy f w => exact absurd i.1 (fun h => nomatch h)
  | hold w =>
    obtain ⟨rfl, lt, rfl, _⟩ := i
    have c := command_carries _ _ (natural_at config ord lt)
    cases grant with
    | false =>
      exact ⟨⟨rfl, rfl, fun _ => rfl, some false, some false, .hold _, .quiet _, rfl, rfl, rfl⟩,
        rfl, rfl, rfl, rfl⟩
    | true =>
      exact ⟨⟨rfl, rfl, fun _ => rfl, some false, some true, .hold _, .fire _ c, rfl, rfl, rfl⟩,
        rfl, rfl, rfl, rfl⟩
  | sent w =>
    obtain ⟨rfl, lt, rfl, _⟩ := i
    have eff := report_effect ord (config.archAt ord) (config.program ord) noise.report.payload
      (natural_at config ord lt)
    cases grant
    all_goals
    refine ⟨⟨?_, rfl, fun _ => rfl, some true, some true, .hold _, .quiet _,
      rfl, rfl, rfl, eff⟩, rfl, rfl, rfl, rfl⟩
    exact (valid_exact _ _ _).mpr ⟨order_toNat config ord lt, rfl⟩

/-- Every run of the correct machine is tied to its reference. -/
theorem invariant (r : Run good s) (t : Nat) :
    Advance (s.edge t) (envAt s r.output t) (reference s r.output t) (r.output t)
      (reference s r.output (t+1)) ∧
    Tied (s.edge t).epoch (r.state (t+1)) (reference s r.output (t+1)) := by
  induction t with
  | zero =>
    obtain ⟨noise, st⟩ := r.steps 0
    have nx : r.state 1 = _ := congrArg Result.next st
    have out : r.output 0 = _ := congrArg Result.output st
    show Advance _ _ _ _ (follow _ _ _ _) ∧ Tied _ _ (follow _ _ _ _)
    rw [nx, out]
    unfold driveAt
    have e : s.edge 0 = ⟨(s.edge 0).epoch, true, (s.edge 0).grant⟩ := by rw [← s.starts]
    rw [e]
    exact tied_reset _ _ _ _ _ noise
  | succ t ih =>
    obtain ⟨noise, st⟩ := r.steps (t+1)
    have nx : r.state (t+2) = _ := congrArg Result.next st
    have out : r.output (t+1) = _ := congrArg Result.output st
    show Advance _ _ _ _ (follow _ _ _ _) ∧ Tied _ _ (follow _ _ _ _)
    rw [nx, out]
    unfold driveAt
    cases rst : (s.edge (t+1)).reset
    · have i := ok_run r t
      have tt := ih.2
      rw [← s.stable t (.inl rst)] at i tt
      have e : s.edge (t+1) = ⟨(s.edge (t+1)).epoch, false, (s.edge (t+1)).grant⟩ := by
        rw [← rst]
      rw [e]
      exact tied_active _ _ _ _ _ noise i tt
    · have e : s.edge (t+1) = ⟨(s.edge (t+1)).epoch, true, (s.edge (t+1)).grant⟩ := by
        rw [← rst]
      rw [e]
      exact tied_reset _ _ _ _ _ noise

/-- Every run on every legal schedule matches, including later resets,
    withheld grants, any power-on state and any free outputs. -/
theorem safe (r : Run good s) : Matches r (reference s r.output) :=
  ⟨r.start, rfl, fun t => ⟨(invariant r t).1, (invariant r t).2.2.1.symm⟩⟩

/-- Either machine passes the final state rule on every schedule. -/
theorem final (r : Run (machine d) s) : FinalOnly r := by
  intro t act val
  obtain ⟨noise, st⟩ := r.steps t
  have out : r.output t = _ := congrArg Result.output st
  cases t with
  | zero => rw [s.starts] at act; cases act
  | succ t =>
    have i := ok_run r t
    rw [← s.stable t (.inl act)] at i
    have nx := ok_run r (t+1)
    have nxs : r.state (t+2) = _ := congrArg Result.next st
    rw [driveAt] at out nxs
    generalize r.state (t+1) = h at i out nxs
    obtain ⟨arch, order, phase⟩ := h
    obtain ⟨ha, i⟩ := i
    dsimp only at ha i
    subst ha
    have e : s.edge (t+1) = ⟨(s.edge (t+1)).epoch, false, (s.edge (t+1)).grant⟩ := by rw [← act]
    rw [e] at out nxs
    cases phase with
    | idle => rw [out] at val; cases val
    | decoy f w => rw [out] at val; cases val
    | hold w => rw [out] at val; cases (s.edge (t+1)).grant <;> cases val
    | sent w =>
      obtain ⟨rfl, lt, _, _⟩ := i
      have o' : r.output (t+1) = ⟨⟨false, true, report order ((s.edge (t+1)).epoch.archAt order)
          ((s.edge (t+1)).epoch.program order) noise.report.payload⟩, none⟩ := out
      have k : (report order ((s.edge (t+1)).epoch.archAt order) ((s.edge (t+1)).epoch.program order)
          noise.report.payload).order.toNat = order := order_toNat _ _ lt
      rw [o']
      dsimp only
      rw [k]
      refine ⟨lt, report_effect _ _ _ _ (natural_at _ _ lt), ?_⟩
      rw [nxs] at nx
      exact nx.2.2.2

/-! ## Every store of every legal program retires -/

/-- held extra reset edges, then a grant on every edge. -/
def plan (e : Epoch) (held : Nat) : Schedule where
  edge t := ⟨e, decide (t ≤ held), true⟩
  starts := decide_eq_true (Nat.zero_le _)
  stable := fun _ _ => rfl

theorem plan_active (e : Epoch) (held t : Nat) (h : held < t) :
    (plan e held).edge t = ⟨e, false, true⟩ := by
  show (⟨e, decide (t ≤ held), true⟩ : Edge) = _
  rw [decide_eq_false (by omega)]

/-- One edge of a run is one tick for some free outputs. -/
theorem tick_of (r : Run (machine d) s) (t : Nat) : ∃ noise,
    r.output t = (tick d noise (r.state t) (driveAt s r.output t)).output ∧
    r.state (t+1) = (tick d noise (r.state t) (driveAt s r.output t)).next := by
  obtain ⟨noise, st⟩ := r.steps t
  exact ⟨noise, congrArg Result.output st, congrArg Result.next st⟩

theorem drive_offer (e : Epoch) (g : Bool) (k : Nat) (ram : Memory) (hk : k < e.demand) :
    Edge.drive ⟨e, false, g⟩ ⟨k, ram⟩ = .active (some ⟨(e.archAt k).pc, e.program k⟩) g := by
  simp [Edge.drive, Edge.offer, hk]

theorem after_reset (r : Run (machine d) (plan e held)) :
    r.state (held+1) = ⟨e.boot, 0, .idle⟩ := by
  obtain ⟨_, _, st⟩ := tick_of r held
  rw [st, driveAt]
  have pe : (plan e held).edge held = ⟨e, true, true⟩ := by
    show (⟨e, decide (held ≤ held), true⟩ : Edge) = _
    rw [decide_eq_true (Nat.le_refl held)]
  rw [pe]
  rfl

/-- From an idle edge with order k, the correct machine reports store k
    on the third edge and is idle again with order k + 1. -/
theorem cycle (r : Run good (plan e held)) (t k : Nat) (ht : held < t) (hk : k < e.demand)
    (h0 : r.state t = ⟨e.archAt k, k, .idle⟩)
    (cnt : (envAt (plan e held) r.output t).count = k) :
    (r.output t).valid = false ∧ (r.output (t+1)).valid = false ∧
    (r.output (t+2)).valid = true ∧ (r.output (t+2)).report.order = BitVec.ofNat 64 k ∧
    r.state (t+3) = ⟨e.archAt (k+1), k+1, .idle⟩ := by
  obtain ⟨n0, o0, s0⟩ := tick_of r t
  rw [driveAt, plan_active e held t ht, h0] at o0 s0
  have v : envAt (plan e held) r.output t = ⟨k, (envAt (plan e held) r.output t).ram⟩ := by
    rw [← cnt]
  rw [v, drive_offer e true k _ hk] at o0 s0
  obtain ⟨n1, o1, s1⟩ := tick_of r (t+1)
  rw [driveAt, plan_active e held (t+1) (by omega), s0] at o1 s1
  obtain ⟨n2, o2, s2⟩ := tick_of r (t+2)
  rw [driveAt, plan_active e held (t+2) (by omega), s1] at o2 s2
  rw [o0, o1, o2, s2]
  exact ⟨rfl, rfl, rfl, rfl,
    show (⟨execute (e.archAt k), k+1, .idle⟩ : Core) = _ by rw [Epoch.archAt_succ]⟩

/-- Store k is reported on edge held + 3 + 3k for every k in the program. -/
theorem retires (r : Run good (plan e held)) (k : Nat) (hk : k ≤ e.demand) :
    r.state (held+1+3*k) = ⟨e.archAt k, k, .idle⟩ ∧
    ∀ j, j < k → (r.output (held+3+3*j)).valid = true ∧
      (r.output (held+3+3*j)).report.order = BitVec.ofNat 64 j := by
  induction k with
  | zero =>
    refine ⟨?_, fun _ h => absurd h (Nat.not_lt_zero _)⟩
    rw [after_reset r, Epoch.archAt_zero]
  | succ k ih =>
    obtain ⟨h0, past⟩ := ih (by omega)
    have i : Ok none e (r.state (held+1+3*k)) (envAt (plan e held) r.output (held+1+3*k)) := by
      have := ok_run r (held+3*k)
      rwa [show held+3*k+1 = held+1+3*k by omega] at this
    rw [h0] at i
    have c := cycle r (held+1+3*k) k (by omega) (by omega) h0 i.2.2.1
    refine ⟨?_, fun j hj => ?_⟩
    · rw [show held+1+3*(k+1) = held+1+3*k+3 by omega]
      exact c.2.2.2.2
    · by_cases e : j = k
      · subst e
        rw [show held+3+3*j = held+1+3*j+2 by omega]
        exact ⟨c.2.2.1, c.2.2.2.1⟩
      · exact past j (by omega)

/-! ## Every legal epoch has a complete execution -/

def states (d : Option Word) (s : Schedule) (power : Core) (noise : Nat → Signals) :
    Nat → Core × Env
  | 0 => (power, ⟨0, (s.edge 0).epoch.mem⟩)
  | t+1 =>
    let x := states d s power noise t
    let y := tick d (noise t) x.1 ((s.edge t).drive x.2)
    (y.next, (s.edge t).nextEnv x.2 y.output)

theorem states_env (d : Option Word) (s : Schedule) (power : Core) (noise : Nat → Signals)
    (t : Nat) :
    envAt s (fun t => (tick d (noise t) (states d s power noise t).1
      ((s.edge t).drive (states d s power noise t).2)).output) t = (states d s power noise t).2 := by
  induction t with
  | zero => rfl
  | succ t ih => rw [envAt, ih]; rfl

/-- Run either machine from any power-on state with any free outputs. -/
def simulate (d : Option Word) (s : Schedule) (power : Core) (noise : Nat → Signals) :
    Run (machine d) s :=
  let x := states d s power noise
  { state := fun t => (x t).1
    output := fun t => (tick d (noise t) (x t).1 ((s.edge t).drive (x t).2)).output
    start := trivial
    steps := by
      intro t
      unfold driveAt
      rw [states_env]
      exact ⟨noise t, rfl⟩ }

/-- The slice is not vacuous. For every legal epoch, reset length, power-on
    state and free output there is a matching run. It reports every store
    of the program in order, and the RAM after report k holds the reference
    memory after k + 1 stores. -/
theorem reachable (e : Epoch) (held : Nat) (power : Core) (noise : Nat → Signals) :
    let s := plan e held
    let r := simulate none s power noise
    r.state 0 = power ∧ Matches r (reference s r.output) ∧
    ∀ k, k < e.demand → (r.output (held+3+3*k)).valid = true ∧
      (r.output (held+3+3*k)).report.order.toNat = k ∧
      (envAt s r.output (held+3+3*k+1)).ram = e.memAt (k+1) := by
  intro s r
  refine ⟨rfl, safe r, fun k hk => ?_⟩
  obtain ⟨val, ord⟩ := (retires r e.demand (Nat.le_refl _)).2 k hk
  have f := final r (held+3+3*k) (by rw [plan_active e held _ (by omega)]) val
  rw [plan_active e held _ (by omega), ord, order_toNat e k hk] at f
  rw [ord, order_toNat e k hk]
  exact ⟨val, rfl, f.2.2⟩

end SpinalLean.RVFI.Store.Witness

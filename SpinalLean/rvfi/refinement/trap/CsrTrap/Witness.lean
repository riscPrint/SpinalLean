import CsrTrap

/-! A CSR datapath with a privilege check that can be removed. With the check
    it meets the slice on every run. Without it, every fair run fails. -/
namespace SpinalLean.RVFI.Trap.Witness

open _root_.SpinalLean.RVFI.Add (Word Reg Insn Request)

structure Core where
  arch : Arch
  slot : Option Request
  serviced : Bool
  order : Word

def load (boot : Arch) : Core := ⟨boot, none, false, 0⟩

/-! ## Datapath. Masks and shifts replace the reference field layout. -/

def field (w : Insn) (low : Nat) : Reg := (w >>> low).setWidth 5
def address (w : Insn) : BitVec 12 := (w >>> 20).setWidth 12

def Csrs.read (c : Csrs) (a : BitVec 12) : Word :=
  if a = 0x300 then c.mstatus else if a = 0x302 then c.medeleg
  else if a = 0x305 then c.mtvec else if a = 0x340 then c.mscratch
  else if a = 0x341 then c.mepc else if a = 0x342 then c.mcause else c.mtval

/-- Store raw bits. The slice makes no claim about a permitted CSR write. -/
def Csrs.write (c : Csrs) (a : BitVec 12) (v : Word) : Csrs :=
  if a = 0x300 then { c with mstatus := v } else if a = 0x302 then { c with medeleg := v }
  else if a = 0x305 then { c with mtvec := v } else if a = 0x340 then { c with mscratch := v }
  else if a = 0x341 then { c with mepc := v } else if a = 0x342 then { c with mcause := v }
  else { c with mtval := v }

def trapStatus (s : Word) (mode : BitVec 2) : Word :=
  (s &&& ~~~(0x1888 : Word)) ||| (mode.setWidth 64 <<< 11) ||| ((s &&& 8) <<< 4)

def trapNext (a : Arch) (q : Request) : Arch :=
  ⟨a.csr.mtvec &&& ~~~(3 : Word), a.x, 3,
   { a.csr with mstatus := trapStatus a.csr.mstatus a.mode, mepc := q.address, mcause := 2,
                mtval := q.word.setWidth 64 }⟩

/-- The normal result, including the old CSR value for rd. -/
def writeNext (a : Arch) (q : Request) : Arch :=
  let w := q.word
  let old := Csrs.read a.csr (address w)
  let src := if w.getLsbD 14 then (field w 15).setWidth 64 else a.x (field w 15)
  let value := if w.getLsbD 13 then if w.getLsbD 12 then old &&& ~~~src else old ||| src else src
  let rd := field w 7
  ⟨q.address + 4, if rd = 0 then a.x else fun i => if i = rd then old else a.x i, a.mode,
   Csrs.write a.csr (address w) value⟩

def port (written : Bool) (old new : Word) : Port :=
  ⟨-1, if written then -1 else 0, old, new⟩

/-- Reports come from the old state, the next state and the selected path. -/
def report (trap : Bool) (a next : Arch) (q : Request) (order : Word) : Report Observed :=
  let rd := if trap then 0 else field q.word 7
  let wrote := fun c => if trap then decide (c = 0x300 ∨ c = 0x341 ∨ c = 0x342 ∨ c = 0x343)
                        else decide (c = address q.word)
  ⟨order, trap,
   { base := {
       insn := q.word, halt := false, intr := false, mode := a.mode, ixl := 2
       rs1_addr := field q.word 15, rs2_addr := 0, rd_addr := rd
       rs1_rdata := a.x (field q.word 15), rs2_rdata := a.x 0
       rd_wdata := if rd = 0 then 0 else next.x rd
       pc_rdata := q.address, pc_wdata := next.pc, mem_addr := 0
       mem_rmask := 0, mem_wmask := 0, mem_rdata := 0, mem_wdata := 0 }
     nextMode := next.mode
     mstatus := port (wrote 0x300) a.csr.mstatus next.csr.mstatus
     medeleg := port (wrote 0x302) a.csr.medeleg next.csr.medeleg
     mtvec := port (wrote 0x305) a.csr.mtvec next.csr.mtvec
     mscratch := port (wrote 0x340) a.csr.mscratch next.csr.mscratch
     mepc := port (wrote 0x341) a.csr.mepc next.csr.mepc
     mcause := port (wrote 0x342) a.csr.mcause next.csr.mcause
     mtval := port (wrote 0x343) a.csr.mtval next.csr.mtval }⟩

/-- The whole fault is check = false. It ignores csr[9:8] > mode. -/
def faults (check : Bool) (a : Arch) (w : Insn) : Bool :=
  check && decide (a.mode.toNat < ((w >>> 28).setWidth 2).toNat)

/-- Capture, wait for service and then report. Outputs are arbitrary in reset.
    The payload is arbitrary while valid is low. -/
def cycle (check : Bool) (noise : Output) (h : Core) : Drive → Result Core
  | .reset boot => ⟨noise, load boot⟩
  | .active offer p w grant =>
    match h.slot, h.serviced with
    | some q, true =>
      let trap := faults check h.arch q.word
      let next := if trap then trapNext h.arch q else writeNext h.arch q
      ⟨⟨false, true, report trap h.arch next q h.order⟩, ⟨next, none, false, h.order + 1⟩⟩
    | some _, false => ⟨⟨false, false, noise.report⟩, { h with serviced := grant }⟩
    | none, _ =>
      ⟨⟨true, false, noise.report⟩,
       { h with slot := if offer then some ⟨p, w⟩ else none, serviced := offer && grant }⟩

def silent : Output :=
  let z : Port := ⟨0, 0, 0, 0⟩
  ⟨false, false, ⟨0, false, ⟨⟨0, false, false, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0⟩,
    0, z, z, z, z, z, z, z⟩⟩⟩

def machine (check : Bool) : Machine Core where
  powerOn _ := True
  feasible := ⟨load ⟨0, fun _ => 0, 0, ⟨0, 0, 0, 0, 0, 0, 0⟩⟩, trivial⟩
  project := Core.arch
  step h d y := ∃ noise, y = cycle check noise h d
  total h d := ⟨cycle check silent h d, silent, rfl⟩

/-! ## The datapath meets the reference -/

theorem status_exact (s : Word) (p : BitVec 2) : trapStatus s p = entered s p := by
  have mask : ∀ i : Fin 64, (~~~(0x1888 : Word)).getLsbD i.val =
      decide (i.val ≠ 3 ∧ i.val ≠ 7 ∧ i.val ≠ 11 ∧ i.val ≠ 12) := by decide
  have eight : ∀ i : Fin 64, (8 : Word).getLsbD i.val = decide (i.val = 3) := by decide
  apply BitVec.eq_of_getLsbD_eq
  intro i h
  have mask := mask ⟨i, h⟩
  have eight := eight ⟨i - 4, by omega⟩
  dsimp only at mask eight
  rw [entered_bits s p i h]
  unfold trapStatus
  simp only [BitVec.getLsbD_or, BitVec.getLsbD_and, BitVec.getLsbD_shiftLeft,
    BitVec.getLsbD_setWidth, mask, eight]
  have split : i = 3 ∨ i = 7 ∨ i = 11 ∨ i = 12 ∨ (i ≠ 3 ∧ i ≠ 7 ∧ i ≠ 11 ∧ i ≠ 12) := by omega
  rcases split with rfl|rfl|rfl|rfl|⟨a, b, c, d⟩
  · simp
  · simp
  · simp
  · simp
  · have low : i - 4 ≠ 3 := by omega
    have high : i < 11 ∨ p.getLsbD (i - 11) = false := by
      by_cases k : i < 11
      · exact .inl k
      · exact .inr (BitVec.getLsbD_of_ge _ _ (by omega))
    rcases high with k|k <;> simp [a, b, c, d, low, k]

theorem vector_exact (v : Word) : v &&& ~~~(3 : Word) = vector v := by
  have mask : ∀ i : Fin 64, (~~~(3 : Word)).getLsbD i.val = decide (2 ≤ i.val) := by decide
  apply BitVec.eq_of_getLsbD_eq
  intro i h
  have mask := mask ⟨i, h⟩
  dsimp only at mask
  unfold vector
  rw [BitVec.getLsbD_and, mask, BitVec.getLsbD_append, BitVec.getLsbD_extractLsb']
  by_cases k : i < 2
  · have : ¬ 2 ≤ i := by omega
    simp [k, this]
  · have e : 2 + (i - 2) = i := by omega
    have : 2 ≤ i := by omega
    have : i - 2 < 62 := by omega
    simp [*]

theorem level_exact (w : Insn) : (w >>> 28).setWidth 2 = level w := by
  unfold level csrAddr
  apply BitVec.eq_of_getLsbD_eq
  intro i h
  have : i = 0 ∨ i = 1 := by omega
  rcases this with rfl|rfl <;> simp

theorem trap_taken (e : Epoch) : faults true e.boot e.word = true := by
  unfold faults
  rw [level_exact]
  exact decide_eq_true e.denied.2

theorem next_exact (e : Epoch) : trapNext e.boot e.request = e.final := by
  unfold trapNext Epoch.final deliver
  rw [status_exact, vector_exact]
  rfl

theorem event_exact (e : Epoch) :
    Event e.boot e.word (report true e.boot e.final e.request 0) := by
  unfold Event Port.Written Port.Kept
  refine ⟨rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl, ?_⟩
  exact ⟨⟨rfl, rfl, rfl, rfl⟩, ⟨rfl, rfl, rfl⟩, ⟨rfl, rfl, rfl⟩, ⟨rfl, rfl, rfl⟩,
    ⟨rfl, rfl, rfl, rfl⟩, ⟨rfl, rfl, rfl, rfl⟩, ⟨rfl, rfl, rfl, rfl⟩⟩

/-! ## Safety on every run -/

/-- Every state reachable after a reset, with its handshake count and
    reference. The second state waits for service. The third follows the trap. -/
inductive At (e : Epoch) : Core → Nat → Boundary → Prop where
  | idle (n rst ev) : At e (load e.boot) 0 ⟨e, e.boot, ⟨n, rst, 0, ev⟩, none⟩
  | busy (n rst ev g) : At e ⟨e.boot, some e.request, g, 0⟩ 1
      ⟨e, e.boot, ⟨n, rst, 0, ev⟩, some ⟨n, e.request, g⟩⟩
  | done (n rst ev) : At e ⟨e.final, none, false, 1⟩ 1 ⟨e, e.final, ⟨n, rst, 1, ev⟩, none⟩

theorem At.related {e : Epoch} {h : Core} {a : Nat} {b : Boundary} (x : At e h a b) :
    Related (machine true) h a b := by
  cases x
  · exact ⟨rfl, by decide, rfl, rfl⟩
  · exact ⟨rfl, by decide, rfl, rfl, rfl, rfl⟩
  · exact ⟨rfl, by decide, rfl, rfl⟩

theorem reset_step (check : Bool) (e : Edge) (rst : e.reset = true) (h : Core) (a : Nat)
    (b : Boundary) (noise : Output) :
    let y := cycle check noise h (e.drive a)
    Advance e a b y.output (follow e a b y.output) ∧
    At e.epoch y.next (e.nextCount a y.output.ready) (follow e a b y.output) := by
  obtain ⟨epoch, reset, grant⟩ := e
  change reset = true at rst
  subst reset
  exact ⟨⟨rfl, rfl, (fun h => nomatch h), (fun h => nomatch h), rfl, rfl⟩, .idle _ _ _⟩

theorem active_step (e : Edge) (active : e.reset = false) {h : Core} {a : Nat}
    {b : Boundary} (x : At e.epoch h a b) (noise : Output) :
    let y := cycle true noise h (e.drive a)
    Advance e a b y.output (follow e a b y.output) ∧
    At e.epoch y.next (e.nextCount a y.output.ready) (follow e a b y.output) := by
  obtain ⟨epoch, reset, grant⟩ := e
  change reset = false at active
  subst reset
  change At epoch h a b at x
  cases x with
  | idle n rst ev =>
    refine ⟨⟨rfl, rfl, fun _ => rfl, fun _ => rfl, rfl, rfl⟩, ?_⟩
    cases grant
    · exact .busy _ _ _ false
    · exact .busy _ _ _ true
  | busy n rst ev g =>
    cases g
    · refine ⟨⟨rfl, rfl, (fun h => nomatch h), fun _ => rfl, rfl, rfl⟩, ?_⟩
      cases grant
      · exact .busy _ _ _ false
      · exact .busy _ _ _ true
    · have out : cycle true noise ⟨epoch.boot, some epoch.request, true, 0⟩
          (Edge.drive ⟨epoch, false, grant⟩ 1) =
          ⟨⟨false, true, report true epoch.boot epoch.final epoch.request 0⟩,
           ⟨epoch.final, none, false, 1⟩⟩ := by
        change Result.mk ⟨false, true, report (faults true epoch.boot epoch.word) epoch.boot
            (if faults true epoch.boot epoch.word then trapNext epoch.boot epoch.request
             else writeNext epoch.boot epoch.request) epoch.request 0⟩
          (Core.mk (if faults true epoch.boot epoch.word then trapNext epoch.boot epoch.request
            else writeNext epoch.boot epoch.request) none false (0 + 1)) = _
        rw [trap_taken, ite_eq_left rfl, next_exact]
        rfl
      dsimp only
      rw [out]
      have event := event_exact epoch
      refine ⟨⟨rfl, rfl, (fun h => nomatch h), fun _ => rfl, ?_⟩, .done _ _ _⟩
      exact ⟨rfl, rfl, epoch.denied, event, rfl⟩
  | done n rst ev =>
    exact ⟨⟨rfl, rfl, fun _ => rfl, fun _ => rfl, rfl, rfl⟩, .done _ _ _⟩

variable {s : Schedule} {check : Bool}

/-- Computed from the schedule, the handshake history and the trap rule. -/
def reference (r : Run (machine check) s) : Nat → Boundary
  | 0 => ⟨(s.edge 0).epoch, (s.edge 0).epoch.boot, RVFI.initial, none⟩
  | t+1 => follow (s.edge t) (r.count t) (reference r t) (r.output t)

theorem tracked (r : Run (machine true) s) (t : Nat) :
    Advance (s.edge t) (r.count t) (reference r t) (r.output t) (reference r (t+1)) ∧
    At (s.edge t).epoch (r.state (t+1)) (r.count (t+1)) (reference r (t+1)) := by
  induction t with
  | zero =>
    obtain ⟨noise, step⟩ := r.steps 0
    have h := reset_step true (s.edge 0) s.starts (r.state 0) (r.count 0) (reference r 0) noise
    change Result.mk _ _ = cycle true noise (r.state 0) ((s.edge 0).drive (r.count 0)) at step
    rw [← step] at h
    exact h
  | succ t ih =>
    obtain ⟨noise, step⟩ := r.steps (t+1)
    change Result.mk _ _ = cycle true noise (r.state (t+1))
      ((s.edge (t+1)).drive (r.count (t+1))) at step
    cases rst : (s.edge (t+1)).reset with
    | true =>
      have h := reset_step true (s.edge (t+1)) rst (r.state (t+1)) (r.count (t+1))
        (reference r (t+1)) noise
      rw [← step] at h
      exact h
    | false =>
      have x := ih.2
      rw [← s.stable t (.inl rst)] at x
      have h := active_step (s.edge (t+1)) rst x noise
      rw [← step] at h
      exact h

/-- Main safety result. It covers every legal start, word, schedule, reset
    pattern, power-on state and unused payload. -/
theorem safe (r : Run (machine true) s) : Matches r (reference r) :=
  ⟨⟨r.start, rfl⟩, fun t => ⟨(tracked r t).1, (tracked r t).2.related⟩⟩

/-! ## Progress, and the fault -/

theorem reset_state (r : Run (machine check) s) (t : Nat) (rst : (s.edge t).reset = true) :
    r.state (t+1) = load (s.edge t).epoch.boot := by
  obtain ⟨_, step⟩ := r.steps t
  unfold driveAt Edge.drive at step
  rw [rst] at step
  exact congrArg Result.next step

/-- The first active edge accepts the boot request and never reports. -/
theorem release (r : Run (machine check) s) (t : Nat) (rst : (s.edge t).reset = true)
    (active : (s.edge (t+1)).reset = false) :
    (r.output (t+1)).ready = true ∧ (r.output (t+1)).valid = false ∧
    r.state (t+2) = ⟨(s.edge t).epoch.boot, some (s.edge t).epoch.request,
      (s.edge (t+1)).grant, 0⟩ := by
  obtain ⟨_, step⟩ := r.steps (t+1)
  have zero : r.count (t+1) = 0 := by
    change (s.edge t).nextCount _ _ = 0
    unfold Edge.nextCount
    rw [rst]
    rfl
  unfold driveAt at step
  change Result.mk _ _ = cycle _ _ _ ((s.edge (t+1)).drive (r.count (t+1))) at step
  rw [zero, reset_state r t rst] at step
  unfold Edge.drive Edge.offer at step
  rw [active, s.stable t (.inl active)] at step
  exact ⟨congrArg (fun y => y.output.ready) step, congrArg (fun y => y.output.valid) step,
    congrArg Result.next step⟩

/-- A serviced request reports at once. The path depends on the check. -/
theorem fire (r : Run (machine check) s) (t : Nat) (active : (s.edge t).reset = false)
    {a : Arch} {q : Request} {n : Word} (held : r.state t = ⟨a, some q, true, n⟩) :
    (r.output t).valid = true ∧ (r.output t).report.trap = faults check a q.word := by
  obtain ⟨_, step⟩ := r.steps t
  rw [held] at step
  unfold driveAt Edge.drive at step
  rw [active] at step
  cases offer : (s.edge t).offer (accepted s (fun i => (r.output i).ready) t) <;>
    rw [offer] at step <;>
    exact ⟨congrArg (fun y => y.output.valid) step, congrArg (fun y => y.output.report.trap) step⟩

/-- Without service the request stays in place. -/
theorem hold (r : Run (machine check) s) (t : Nat) (active : (s.edge t).reset = false)
    {a : Arch} {q : Request} {n : Word} (held : r.state t = ⟨a, some q, false, n⟩) :
    r.state (t+1) = ⟨a, some q, (s.edge t).grant, n⟩ := by
  obtain ⟨_, step⟩ := r.steps t
  rw [held] at step
  unfold driveAt Edge.drive at step
  rw [active] at step
  cases offer : (s.edge t).offer (accepted s (fun i => (r.output i).ready) t) <;>
    rw [offer] at step <;> exact congrArg Result.next step

theorem wait (r : Run (machine check) s) (k u : Nat) {a : Arch} {q : Request} {g : Bool}
    {n : Word} (held : r.state u = ⟨a, some q, g, n⟩)
    (active : ∀ t, u ≤ t → (s.edge t).reset = false) (grant : (s.edge (u+k)).grant = true) :
    ∃ v, u ≤ v ∧ (r.output v).valid = true ∧
      (r.output v).report.trap = faults check a q.word := by
  induction k generalizing u g with
  | zero =>
    cases g with
    | true => exact ⟨u, Nat.le_refl u, fire r u (active u (Nat.le_refl u)) held⟩
    | false =>
      have next := hold r u (active u (Nat.le_refl u)) held
      change (s.edge u).grant = true at grant
      rw [grant] at next
      exact ⟨u+1, Nat.le_succ u, fire r (u+1) (active _ (Nat.le_succ u)) next⟩
  | succ k ih =>
    cases g with
    | true => exact ⟨u, Nat.le_refl u, fire r u (active u (Nat.le_refl u)) held⟩
    | false =>
      have next := hold r u (active u (Nat.le_refl u)) held
      have shift : u + (k+1) = u+1 + k := by omega
      rw [shift] at grant
      obtain ⟨v, le, rest⟩ := ih (u+1) next (fun t h => active t (Nat.le_of_succ_le h)) grant
      exact ⟨v, Nat.le_of_succ_le le, rest⟩

/-- After a reset, external service alone leads to a report on every run. -/
theorem reports (r : Run (machine check) s) (t : Nat) (rst : (s.edge t).reset = true)
    (fair : s.FairFrom (t+1)) :
    ∃ v, t+1 ≤ v ∧ (r.output v).valid = true ∧ (r.output v).report.trap = check := by
  have held := (release r t rst (fair.1 (t+1) (Nat.le_refl _))).2.2
  obtain ⟨u, le, grant⟩ := fair.2 (t+2) (Nat.le_succ _)
  obtain ⟨k, rfl⟩ := Nat.exists_eq_add_of_le le
  obtain ⟨v, after, valid, trap⟩ := wait r k (t+2) held
    (fun i h => fair.1 i (Nat.le_of_succ_le h)) grant
  refine ⟨v, Nat.le_of_succ_le after, valid, trap.trans ?_⟩
  cases check
  · rfl
  · exact trap_taken (s.edge t).epoch

/-- The checked machine reaches the trap state. This makes safe nonvacuous on
    every fair run. The projected privilege, CSRs, PC and GPRs are exact. -/
theorem traps (r : Run (machine true) s) (t : Nat) (rst : (s.edge t).reset = true)
    (fair : s.FairFrom (t+1)) :
    ∃ v, t+1 ≤ v ∧ (r.output v).valid = true ∧ (r.output v).report.trap = true ∧
      (reference r (v+1)).trace.nextOrder = 1 ∧
      (r.state (v+1)).arch = (s.edge v).epoch.final := by
  obtain ⟨v, le, valid, trap⟩ := reports r t rst fair
  refine ⟨v, le, valid, trap, ?_⟩
  have edge := (tracked r v).1
  have order : (reference r (v+1)).trace.nextOrder = (reference r v).trace.nextOrder + 1 := by
    have step := edge.1
    rw [fair.1 v le, valid] at step
    have := ((valid_exact _ _ _).mp step).2
    rw [this]
  have most := at_most_one (safe r) v
  have one : (reference r (v+1)).trace.nextOrder = 1 := by omega
  have rel := (tracked r v).2.related
  have config := edge.2.1
  refine ⟨one, rel.1.trans ?_⟩
  rw [rel.2.2.1, one, config]
  rfl

/-- Remove the privilege check. Every fair run then retires the instruction
    as a normal CSR access. No reference run can explain it. -/
theorem fault_rejected (r : Run (machine false) s) (t : Nat) (rst : (s.edge t).reset = true)
    (fair : s.FairFrom (t+1)) : ¬ ∃ ref, Matches r ref := by
  obtain ⟨v, le, valid, trap⟩ := reports r t rst fair
  exact reject_write r v (fair.1 v le) valid (.inl trap)

/-- The checked machine holds every legal start, so it supports each target set. -/
theorem supports (k : Held) : Supports (machine true) k :=
  ⟨fun _ r _ => ⟨reference r, safe r⟩, fun _ r _ t rst fair =>
    have ⟨v, le, valid, _⟩ := reports r t rst fair
    ⟨v, le, valid⟩⟩

/-! ## Runs exist for every schedule -/

private def before (check : Bool) (s : Schedule) (power : Core) (noise : Nat → Output) :
    Nat → Core × Nat
  | 0 => (power, 0)
  | t+1 =>
    let x := before check s power noise t
    let y := cycle check (noise t) x.1 ((s.edge t).drive x.2)
    (y.next, (s.edge t).nextCount x.2 y.output.ready)

def simulate (check : Bool) (s : Schedule) (power : Core) (noise : Nat → Output) :
    Run (machine check) s :=
  let x := before check s power noise
  let output := fun t => (cycle check (noise t) (x t).1 ((s.edge t).drive (x t).2)).output
  { state := fun t => (x t).1
    output := output
    start := trivial
    steps := by
      intro t
      have counts : accepted s (fun i => (output i).ready) t = (x t).2 := by
        induction t with
        | zero => rfl
        | succ i ih =>
          rw [accepted, ih]
          rfl
      unfold driveAt
      rw [counts]
      exact ⟨noise t, rfl⟩ }

/-- No choice of supported values hides the fault. The same holds if only one
    of the two origins is run. -/
theorem fault_unsupported (k : Held) {mode : BitVec 2} (origin : mode = 0 ∨ mode = 1) :
    ∃ s, k.Covers s ∧ (∀ t, (s.edge t).epoch.boot.mode = mode) ∧
      ∀ r : Run (machine false) s, ¬ ∃ ref, Matches r ref := by
  obtain ⟨e, pc, csr, m, -, -⟩ :=
    k.every origin (x := fun _ => 0) rfl (w := 0x340312f3) (by unfold IsCsr; decide)
  let s : Schedule := ⟨fun t => ⟨e, decide (t = 0), true⟩, rfl, fun _ _ => rfl⟩
  exact ⟨s, fun _ => ⟨pc, csr⟩, fun _ => m, fun r => fault_rejected r 0 rfl
    ⟨fun t h => decide_eq_false (by omega), fun t _ => ⟨t, Nat.le_refl t, rfl⟩⟩⟩

theorem not_supports (k : Held) : ¬ Supports (machine false) k := by
  intro ok
  obtain ⟨s, covers, -, bad⟩ := fault_unsupported k (.inl rfl)
  let r := simulate false s (load ⟨0, fun _ => 0, 0, ⟨0, 0, 0, 0, 0, 0, 0⟩⟩) fun _ => silent
  exact bad r (ok.safe s r covers)

end SpinalLean.RVFI.Trap.Witness

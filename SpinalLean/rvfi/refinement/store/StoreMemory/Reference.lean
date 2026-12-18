import StoreMemory.Bytes

/-! The reference run is fixed by the epoch. The RAM follows it on every
    edge, including the edges between two reports. -/
namespace SpinalLean.RVFI.Store
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Payload)
open Load (fits size_cases)

theorem Accept.eq {take : Bool} {p q : Option Bool} (h : Accept take p q) :
    q = (if take then some false else p) := by cases h <;> rfl

theorem Send.eq {a : Arch} {w : Insn} {c : Option Command} {p q : Option Bool}
    (h : Send a w c p q) : q = (if c.isSome then some true else p) := by cases h <;> rfl

def reload (e : Epoch) (b : Boundary) : Boundary :=
  ⟨e, e.boot, e.mem, ⟨if b.trace.inReset then b.trace.epoch else b.trace.epoch + 1,
    true, 0, b.trace.events⟩, none⟩

/-- The report enters the event history only. The command only marks the
    pending store as written. -/
def follow (e : Edge) (v : Env) (b : Boundary) (o : Signals) : Boundary :=
  if e.reset then reload e.epoch b
  else if o.valid then
    ⟨e.epoch, execute b.arch, stored b.mem b.arch b.word,
      ⟨b.trace.epoch, false, b.trace.nextOrder + 1, b.trace.events ++ [⟨b.trace.epoch, o.report⟩]⟩,
      none⟩
  else ⟨e.epoch, b.arch, b.mem, { b.trace with inReset := false },
    if (e.fired o).isSome then some true
    else if e.take v o then some false else b.pending⟩

/-- There is at most one next boundary. No later choice can repair it. -/
theorem Advance.unique {e : Edge} {v : Env} {b : Boundary} {o : Signals} {next : Boundary}
    (h : Advance e v b o next) : next = follow e v b o := by
  obtain ⟨epoch, reset, grant⟩ := e
  obtain ⟨⟨ready, valid, report⟩, write⟩ := o
  obtain ⟨config, arch, mem, trace, pending⟩ := next
  obtain ⟨tr, cfg, _, rest⟩ := h
  dsimp only at tr cfg rest
  subst cfg
  cases reset
  · obtain ⟨p, q, acc, snd, rest⟩ := rest
    cases valid
    · cases Except.ok.inj tr
      obtain ⟨rfl, rfl, rfl⟩ := rest
      rw [snd.eq, acc.eq]
      rfl
    · obtain ⟨_, rfl⟩ := (valid_exact _ _ _).mp tr
      obtain ⟨_, rfl, rfl, eff⟩ := rest
      obtain rfl := eff.state
      rfl
  · cases Except.ok.inj tr
    obtain ⟨rfl, rfl, rfl⟩ := rest
    rfl

variable {H : Type} {m : Machine H} {s : Schedule} {r : Run m s} {ref : Nat → Boundary}

/-- Every run has at most one matching reference. -/
theorem Matches.unique {ref' : Nat → Boundary} (h : Matches r ref) (h' : Matches r ref')
    (t : Nat) : ref t = ref' t := by
  induction t with
  | zero => exact h.2.1.trans h'.2.1.symm
  | succ t ih => rw [(h.2.2 t).1.unique, (h'.2.2 t).1.unique, ih]

/-! ## The state comes from the epoch -/

theorem stored_congr (m : Memory) {a a' : Arch} (h : a.x = a'.x) (w : Insn) :
    stored m a w = stored m a' w := by
  unfold stored address
  rw [h]

theorem Epoch.archAt_zero (e : Epoch) : e.archAt 0 = e.boot := by
  unfold Epoch.archAt
  rw [show e.boot.pc + BitVec.ofNat 64 (4*0) = e.boot.pc from BitVec.add_zero _]

theorem Epoch.archAt_succ (e : Epoch) (k : Nat) : execute (e.archAt k) = e.archAt (k+1) := by
  unfold execute Epoch.archAt
  congr 1
  show _ + _ + (4 : Word) = _
  rw [BitVec.add_assoc, show (4 : Word) = BitVec.ofNat 64 4 from rfl, ← BitVec.ofNat_add]
  rfl

theorem Epoch.memAt_succ (e : Epoch) (k : Nat) :
    e.memAt (k+1) = stored (e.memAt k) (e.archAt k) (e.program k) :=
  stored_congr _ rfl _

/-- Registers and memory of the reference depend on the epoch and on the
    number of reports. No report, command or RAM value enters. -/
theorem Matches.arch_mem (h : Matches r ref) (t : Nat) :
    (ref t).arch = (ref t).config.archAt (ref t).trace.nextOrder ∧
    (ref t).mem = (ref t).config.memAt (ref t).trace.nextOrder := by
  induction t with
  | zero => rw [h.2.1]; exact ⟨(Epoch.archAt_zero _).symm, rfl⟩
  | succ t ih =>
    have adv := (h.2.2 t).1
    have cfg := adv.2.2.1
    rw [adv.unique]
    unfold follow
    cases rst : (s.edge t).reset
    · rw [← cfg rst]
      cases (r.output t).valid
      · exact ih
      · refine ⟨?_, ?_⟩
        · show execute (ref t).arch = _
          rw [ih.1]
          exact Epoch.archAt_succ _ _
        · show stored (ref t).mem (ref t).arch _ = stored _ _ _
          rw [ih.2]
          exact stored_congr _ (by rw [ih.1]; rfl) _
    · exact ⟨(Epoch.archAt_zero _).symm, rfl⟩

/-! ## Accepted stores -/

/-- The environment counts accepted stores. That count is the number of
    reports, plus one while a store is pending. It never passes demand. -/
theorem Matches.accepted (h : Matches r ref) (t : Nat) :
    (envAt s r.output t).count =
      (ref t).trace.nextOrder + (if (ref t).pending = none then 0 else 1) ∧
    (envAt s r.output t).count ≤ (ref t).config.demand := by
  induction t with
  | zero => rw [h.2.1]; exact ⟨rfl, Nat.zero_le _⟩
  | succ t ih =>
    have adv := (h.2.2 t).1
    have cfg := adv.2.2.1
    have rest := adv.2.2.2
    have nxc : (ref (t+1)).config = (s.edge t).epoch := adv.2.1
    rw [nxc]
    rw [adv.unique]
    show ((s.edge t).nextEnv (envAt s r.output t) (r.output t)).count = _ ∧
      ((s.edge t).nextEnv (envAt s r.output t) (r.output t)).count ≤ _
    unfold Edge.nextEnv follow
    cases rst : (s.edge t).reset
    · rw [rst] at rest
      rw [← cfg rst] at ⊢
      have cf := cfg rst
      obtain ⟨p, q, acc, snd, rest⟩ := rest
      have off : (s.edge t).take (envAt s r.output t) (r.output t) = true →
          (envAt s r.output t).count < (ref t).config.demand := by
        intro e
        unfold Edge.take Edge.offer at e
        rw [rst] at e
        rw [cf]
        simp only [Bool.not_false, Bool.true_and, Bool.and_eq_true, decide_eq_true_eq] at e
        exact e.2
      generalize (s.edge t).take (envAt s r.output t) (r.output t) = take at acc off ⊢
      generalize (s.edge t).fired (r.output t) = f at snd ⊢
      obtain ⟨c1, c2⟩ := ih
      generalize (ref t).pending = bp at acc c1 ⊢
      cases val : (r.output t).valid
      · rw [val] at rest
        obtain ⟨_, _, pend⟩ := rest
        simp only [Bool.false_eq_true, ite_false]
        cases acc with
        | hold p =>
          simp only [Bool.false_eq_true, ite_false]
          refine ⟨?_, c2⟩
          rw [c1]
          cases snd <;> rfl
        | take =>
          simp only [ite_true]
          have lt := off rfl
          rw [ite_eq_left rfl, Nat.add_zero] at c1
          refine ⟨?_, by omega⟩
          rw [c1]
          cases snd <;> simp
      · rw [val] at rest
        obtain ⟨qt, _, _, _⟩ := rest
        simp only [Bool.false_eq_true, ite_false, ite_true]
        cases acc with
        | hold p =>
          simp only [Bool.false_eq_true, ite_false]
          subst qt
          cases snd with
          | quiet => refine ⟨?_, c2⟩; rw [c1]; simp
          | fire c _ => refine ⟨?_, c2⟩; rw [c1]; simp
        | take =>
          simp only [ite_true]
          have lt := off rfl
          rw [ite_eq_left rfl, Nat.add_zero] at c1
          refine ⟨?_, by omega⟩
          rw [c1]
    · exact ⟨rfl, Nat.zero_le _⟩

/-! ## The external RAM on every edge -/

/-- Memory after the pending store if its write is done, else before it. -/
def visible (b : Boundary) : Memory :=
  if b.pending = some true then stored b.mem b.arch b.word else b.mem

theorem Advance.ram {e : Edge} {v : Env} {b next : Boundary} {o : Signals}
    (h : Advance e v b o next) (old : e.reset = false → v.ram = visible b) :
    (e.nextEnv v o).ram = visible next := by
  obtain ⟨_, cfg, same, rest⟩ := h
  have uniq := Advance.unique (b := b) ⟨‹_›, cfg, same, rest⟩
  unfold Edge.nextEnv
  cases rst : e.reset
  · rw [rst] at rest
    obtain ⟨p, q, acc, snd, rest⟩ := rest
    have old := old rst
    have same := same rst
    have pre : v.ram = if p = some true then stored b.mem b.arch b.word else b.mem := by
      rw [old]
      unfold visible
      generalize ht : e.take v o = take at acc
      generalize hb : b.pending = bp at acc
      cases acc <;> rfl
    have post : (match e.fired o with | some c => c.apply v.ram | none => v.ram) =
        if q = some true then stored b.mem b.arch b.word else b.mem := by
      generalize e.fired o = f at snd
      cases snd with
      | quiet => exact pre
      | fire c hc => rw [pre]; exact hc _
    show (match e.fired o with | some c => c.apply v.ram | none => v.ram) = _
    rw [post]
    cases val : o.valid
    · rw [val] at rest
      obtain ⟨arch, mem, pend⟩ := rest
      have word : next.word = b.word := by
        rw [uniq, follow, rst, val, Boundary.word, Boundary.word, same]
        rfl
      unfold visible
      rw [arch, mem, pend, word]
    · rw [val] at rest
      obtain ⟨rfl, pend, mem, _⟩ := rest
      unfold visible
      rw [pend, mem]
      rfl
  · rw [rst] at rest
    obtain ⟨_, mem, pend⟩ := rest
    unfold visible
    rw [pend, mem]
    rfl

/-- The RAM equals the reference memory on every edge, with the pending
    store added from its write on. This holds between reports too. -/
theorem Matches.ram (h : Matches r ref) (t : Nat) :
    (envAt s r.output t).ram = visible (ref t) := by
  induction t with
  | zero => rw [h.2.1]; rfl
  | succ t ih => exact (h.2.2 t).1.ram fun _ => ih

/-- Between reports the RAM holds one of exactly two memories. -/
theorem Matches.ram_two (h : Matches r ref) (t : Nat) :
    let e := (ref t).config
    let k := (ref t).trace.nextOrder
    (envAt s r.output t).ram = e.memAt k ∨ (envAt s r.output t).ram = e.memAt (k+1) := by
  have st := h.arch_mem t
  rw [h.ram t]
  unfold visible
  split
  · refine .inr ?_
    rw [st.2]
    exact stored_congr _ (by rw [st.1]; rfl) _
  · exact .inl st.2

/-! ## One effect for each report -/

def writes (s : Schedule) (o : Nat → Signals) : Nat → Nat
  | 0 => 0
  | t+1 => if (s.edge t).reset then 0
    else writes s o t + if ((s.edge t).fired (o t)).isSome then 1 else 0

/-- RAM effects since reset equal reports plus the pending write. A write
    with no report of its own has no place in this count. -/
theorem Matches.count (h : Matches r ref) (t : Nat) :
    writes s r.output t = (ref t).trace.nextOrder + if (ref t).pending = some true then 1 else 0 := by
  induction t with
  | zero => rw [h.2.1]; rfl
  | succ t ih =>
    have adv := (h.2.2 t).1
    have uniq := adv.unique
    have rest := adv.2.2.2
    unfold writes
    rw [uniq]
    unfold follow
    cases rst : (s.edge t).reset
    · rw [rst] at rest
      obtain ⟨p, q, acc, snd, rest⟩ := rest
      rw [ih]
      generalize (s.edge t).take (envAt s r.output t) (r.output t) = take at acc
      generalize (s.edge t).fired (r.output t) = f at snd
      generalize (ref t).pending = bp at acc
      cases val : (r.output t).valid
      · cases acc <;> cases snd <;> first | rfl | (cases take <;> rfl)
      · rw [val] at rest
        have qt := rest.1
        cases acc <;> cases snd <;> first | rfl | (cases qt <;> rfl)
    · rfl

/-- Two effects need a report between them. This covers a second write to
    any byte, a write that is undone later and a repeated write. -/
theorem Matches.one_write (h : Matches r ref) (t n : Nat)
    (act : ∀ i, i ≤ n+1 → (s.edge (t+i)).reset = false)
    (first : ((s.edge t).fired (r.output t)).isSome = true)
    (second : ((s.edge (t+(n+1))).fired (r.output (t+(n+1)))).isSome = true) :
    ∃ i, i ≤ n ∧ (r.output (t+i)).valid = true := by
  refine Classical.byContradiction fun none => ?_
  have quiet : ∀ i, i ≤ n → (r.output (t+i)).valid = false := fun i hi =>
    Bool.eq_false_iff.mpr fun v => none ⟨i, hi, v⟩
  have wrote : ∀ i, i ≤ n → (ref (t+i+1)).pending = some true := by
    intro i
    induction i with
    | zero =>
      intro hi
      rw [(h.2.2 (t+0)).1.unique]
      unfold follow
      rw [act 0 (by omega), quiet 0 hi, show t + 0 = t from rfl, first]
      rfl
    | succ i ih =>
      intro hi
      have prev := ih (by omega)
      have rest := (h.2.2 (t+(i+1))).1.2.2.2
      rw [act (i+1) (by omega), quiet (i+1) hi] at rest
      obtain ⟨p, q, acc, snd, _, _, pend⟩ := rest
      have prev : (ref (t+(i+1))).pending = some true := prev
      rw [prev] at acc
      generalize Edge.take _ _ _ = take at acc
      cases acc
      rw [show t+(i+1)+1 = (t+(i+1))+1 from rfl, pend]
      generalize Edge.fired _ _ = f at snd
      cases snd
      rfl
  have rest := (h.2.2 (t+(n+1))).1.2.2.2
  rw [act (n+1) (Nat.le_refl _)] at rest
  obtain ⟨p, q, acc, snd, _⟩ := rest
  have prev : (ref (t+(n+1))).pending = some true := wrote n (Nat.le_refl _)
  rw [prev] at acc
  generalize Edge.take _ _ _ = take at acc
  cases acc
  obtain ⟨c, hc⟩ := Option.isSome_iff_exists.mp second
  rw [hc] at snd
  cases snd

/-! ## Frame condition -/

/-- The bytes of store k. Only epoch inputs define them. -/
def Epoch.Touches (e : Epoch) (k : Nat) (a : Word) : Prop :=
  ∃ i, i < size (e.program k) ∧ a = address e.boot (e.program k) + BitVec.ofNat 64 i

theorem memAt_frame (e : Epoch) (n : Nat) (a : Word) (out : ∀ k, k < n → ¬ e.Touches k a) :
    e.memAt n a = e.mem a := by
  induction n with
  | zero => rfl
  | succ n ih =>
    rw [Epoch.memAt, stored, put_frame _ _ _ _ (size_le _) fun i hi eq =>
      out n (Nat.lt_succ_self n) ⟨i, hi, eq⟩]
    exact ih fun k hk => out k (Nat.lt_succ_of_lt hk)

/-- FRAME. While store k is next or in progress, a byte outside stores 0
    to k holds its first value in the RAM. This holds on every edge. -/
theorem Matches.frame (h : Matches r ref) (t : Nat) (a : Word)
    (out : ∀ k, k ≤ (ref t).trace.nextOrder → ¬ (ref t).config.Touches k a) :
    (envAt s r.output t).ram a = (ref t).config.mem a := by
  rcases h.ram_two t with e|e
  · rw [e]; exact memAt_frame _ _ _ fun k hk => out k (Nat.le_of_lt hk)
  · rw [e]; exact memAt_frame _ _ _ fun k hk => out k (Nat.le_of_lt_succ hk)

/-- No report and no reset keep the reference index. -/
theorem Matches.quiet (h : Matches r ref) (t n : Nat)
    (act : ∀ i, i < n → (s.edge (t+i)).reset = false)
    (val : ∀ i, i < n → (r.output (t+i)).valid = false) :
    (ref (t+n)).config = (ref t).config ∧
    (ref (t+n)).trace.nextOrder = (ref t).trace.nextOrder := by
  induction n with
  | zero => exact ⟨rfl, rfl⟩
  | succ n ih =>
    have prev := ih (fun i hi => act i (by omega)) (fun i hi => val i (by omega))
    have adv := (h.2.2 (t+n)).1
    have cfg := adv.2.2.1 (act n (by omega))
    show (ref (t+n+1)).config = _ ∧ (ref (t+n+1)).trace.nextOrder = _
    rw [adv.unique]
    unfold follow
    rw [act n (by omega), val n (by omega)]
    exact ⟨cfg.symm.trans prev.1, prev.2⟩

/-- FRAME between reports. From one boundary to any later edge of the same
    interval, every byte outside the one pending store is unchanged. -/
theorem Matches.frame_interval (h : Matches r ref) (t n : Nat)
    (act : ∀ i, i < n → (s.edge (t+i)).reset = false)
    (val : ∀ i, i < n → (r.output (t+i)).valid = false) (a : Word)
    (out : ¬ (ref t).config.Touches (ref t).trace.nextOrder a) :
    (envAt s r.output (t+n)).ram a = (envAt s r.output t).ram a := by
  have q := h.quiet t n act val
  have step : (ref t).config.memAt ((ref t).trace.nextOrder + 1) a =
      (ref t).config.memAt (ref t).trace.nextOrder a :=
    put_frame _ _ _ _ (size_le _) fun i hi eq => out ⟨i, hi, eq⟩
  have u := h.ram_two (t+n)
  have v := h.ram_two t
  dsimp only at u v
  rw [q.1, q.2] at u
  rcases u with u|u <;> rcases v with v|v <;> rw [u, v] <;> first | rfl | exact step | exact step.symm

/-! ## What a report says about the RAM -/

/-- Every report has the next order number and describes the program store
    at that index. After that edge the RAM holds exactly the memory after
    that store. -/
theorem Matches.event (h : Matches r ref) (t : Nat)
    (act : (s.edge t).reset = false) (val : (r.output t).valid = true) :
    let e := (s.edge t).epoch
    let k := (r.output t).report.order.toNat
    k = (ref t).trace.nextOrder ∧
    Effect (e.archAt k) (execute (e.archAt k)) (e.program k) (r.output t).report ∧
    (envAt s r.output (t+1)).ram = e.memAt (k+1) ∧ writes s r.output (t+1) = k+1 := by
  have adv := (h.2.2 t).1
  have cfg := adv.2.2.1 act
  have uniq := adv.unique
  have ord : (r.output t).report.order.toNat = (ref t).trace.nextOrder := by
    have tr := adv.1
    rw [act, val] at tr
    exact ((valid_exact _ _ _).mp tr).1
  have rest := adv.2.2.2
  rw [act, val] at rest
  obtain ⟨_, _, _, _, _, pend, _, eff⟩ := rest
  have st := (h.arch_mem t).1
  have wd : (ref t).word = (s.edge t).epoch.program (ref t).trace.nextOrder := by
    rw [Boundary.word, cfg]
  have nx := eff.state
  rw [nx, st, cfg, wd] at eff
  have ord' : (ref (t+1)).trace.nextOrder = (ref t).trace.nextOrder + 1 := by
    rw [uniq, follow, act, val]; rfl
  have mem := (h.arch_mem (t+1)).2
  rw [adv.2.1, ord'] at mem
  dsimp only
  rw [ord]
  refine ⟨rfl, eff, ?_, ?_⟩
  · rw [h.ram (t+1), visible, pend]
    exact mem
  · rw [h.count (t+1), pend, ord']
    rfl

/-- A report never names a store past the program. -/
theorem Matches.bounded (h : Matches r ref) (t : Nat)
    (act : (s.edge t).reset = false) (val : (r.output t).valid = true) :
    (r.output t).report.order.toNat < (s.edge t).epoch.demand := by
  obtain ⟨k, _, _, _⟩ := h.event t act val
  have adv := (h.2.2 t).1
  have after := h.accepted (t+1)
  have rest := adv.2.2.2
  rw [act, val] at rest
  obtain ⟨_, _, _, _, _, pend, _, _⟩ := rest
  have ord : (ref (t+1)).trace.nextOrder = (ref t).trace.nextOrder + 1 := by
    rw [adv.unique, follow, act, val]; rfl
  rw [pend, ord, adv.2.1, ite_eq_left rfl, Nat.add_zero] at after
  omega

/-- The reported lanes are the bytes now in the RAM. -/
theorem Matches.reported (h : Matches r ref) (t : Nat)
    (act : (s.edge t).reset = false) (val : (r.output t).valid = true) :
    let e := (s.edge t).epoch
    let w := e.program (r.output t).report.order.toNat
    let p := address e.boot w
    ∀ i, i < size w → (envAt s r.output (t+1)).ram (p + BitVec.ofNat 64 i) =
      byte (r.output t).report.payload.mem_wdata (lane p + i) := by
  obtain ⟨_, eff, ram, _⟩ := h.event t act val
  intro e w p i hi
  have fit := fits (size_cases w) (e.natural _ (h.bounded t act val))
  rw [ram, Epoch.memAt, stored, put_hit _ _ _ (size_le _) hi]
  exact (eff.wrote.payload fit i hi).symm

/-! ## A weaker rule for comparison -/

/-- FINAL STATE ONLY. Each report is a correct store of the program, and the
    RAM after the report edge equals the reference memory. Nothing is
    checked between reports. The fault shows that this rule is too weak. -/
def FinalOnly (r : Run m s) : Prop :=
  ∀ t, (s.edge t).reset = false → (r.output t).valid = true →
    let e := (s.edge t).epoch
    let k := (r.output t).report.order.toNat
    k < e.demand ∧ Effect (e.archAt k) (execute (e.archAt k)) (e.program k) (r.output t).report ∧
    (envAt s r.output (t+1)).ram = e.memAt (k+1)

/-- The edge rule is at least as strong as the final state rule. -/
theorem Matches.final (h : Matches r ref) : FinalOnly r := fun t act val =>
  have ev := h.event t act val
  ⟨h.bounded t act val, ev.2.1, ev.2.2.1⟩

end SpinalLean.RVFI.Store

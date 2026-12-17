import LoadMemory.Bytes

/-! The reference run is fixed by the schedule and the observed handshakes. -/
namespace SpinalLean.RVFI.Load
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Payload)

def reload (e : Epoch) (b : Boundary) : Boundary :=
  ⟨e, e.boot, ⟨if b.trace.inReset then b.trace.epoch else b.trace.epoch + 1,
                true, 0, b.trace.events⟩, none⟩

/-- The architectural part uses memory from the epoch. The report enters
    the event history only. -/
def follow (e : Edge) (v : Env) (b : Boundary) (o : Signals) : Boundary :=
  if e.reset then reload e.epoch b
  else if o.valid then
    ⟨e.epoch, execute e.epoch.mem b.arch e.epoch.word,
      ⟨b.trace.epoch, false, b.trace.nextOrder + 1, b.trace.events ++ [⟨b.trace.epoch, o.report⟩]⟩,
      none⟩
  else ⟨e.epoch, b.arch, { b.trace with inReset := false }, work v b o⟩

/-- There is at most one next boundary. No later choice can repair it. -/
theorem Advance.unique {e : Edge} {v : Env} {b : Boundary} {o : Signals} {next : Boundary}
    (h : Advance e v b o next) : next = follow e v b o := by
  obtain ⟨epoch, reset, grant⟩ := e
  obtain ⟨⟨ready, valid, report⟩, read⟩ := o
  obtain ⟨config, arch, trace, pending⟩ := next
  obtain ⟨tr, cfg, _, rest⟩ := h
  dsimp only at tr cfg rest
  subst cfg
  cases reset
  · cases valid
    · cases Except.ok.inj tr
      obtain ⟨rfl, rfl⟩ := rest
      rfl
    · obtain ⟨_, rfl⟩ := (valid_exact _ _ _).mp tr
      obtain ⟨_, rfl, eff⟩ := rest
      obtain rfl := eff.state
      rfl
  · cases Except.ok.inj tr
    obtain ⟨rfl, rfl⟩ := rest
    rfl

variable {H : Type} {m : Machine H} {s : Schedule} {r : Run m s} {ref : Nat → Boundary}

/-- Every run has at most one matching reference. -/
theorem Matches.unique {ref' : Nat → Boundary} (h : Matches r ref) (h' : Matches r ref')
    (t : Nat) : ref t = ref' t := by
  induction t with
  | zero => exact h.2.1.trans h'.2.1.symm
  | succ t ih => rw [(h.2.2 t).1.unique, (h'.2.2 t).1.unique, ih]

/-- Before the load retires, the reference still holds the boot state. -/
theorem Matches.boot (h : Matches r ref) (t : Nat) :
    (ref t).trace.nextOrder = 0 → (ref t).arch = (ref t).config.boot := by
  induction t with
  | zero => rw [h.2.1]; exact fun _ => rfl
  | succ t ih =>
    have adv := (h.2.2 t).1
    have cfg := adv.2.2.1
    rw [adv.unique]
    unfold follow
    cases rst : (s.edge t).reset
    · rw [← cfg rst]
      cases (r.output t).valid
      · exact ih
      · exact fun z => nomatch z
    · exact fun _ => rfl

/-- Each report of a matching run is order 0 of its epoch. It is checked
    from the boot registers against the memory of the schedule. -/
theorem Matches.event (h : Matches r ref) (t : Nat)
    (act : (s.edge t).reset = false) (val : (r.output t).valid = true) :
    let e := (s.edge t).epoch
    (r.output t).report.order = 0 ∧
    Effect e.mem e.boot (execute e.mem e.boot e.word) e.word (r.output t).report := by
  have adv := (h.2.2 t).1
  have cfg := adv.2.2.1 act
  have ord : (r.output t).report.order.toNat = (ref t).trace.nextOrder := by
    have tr := adv.1
    rw [act, val] at tr
    exact ((valid_exact _ _ _).mp tr).1
  have rest := adv.2.2.2
  rw [act, val] at rest
  obtain ⟨acc, _, eff⟩ : work _ _ _ = _ ∧ _ ∧ Effect _ _ _ _ _ := rest
  have zero : (ref t).trace.nextOrder = 0 := by
    cases t with
    | zero => rw [h.2.1]; rfl
    | succ t =>
      have rel := (h.2.2 t).2.2.2
      unfold work at acc
      split at rel
      · exact rel.2.2
      · rename_i none
        rw [none] at acc
        cases tk : (envAt s r.output (t+1)).taken
        · rw [tk] at rel; exact rel
        · rw [tk] at acc; cases acc
  have arch := h.boot t zero
  rw [cfg] at arch
  have st := eff.state
  rw [arch] at eff st
  rw [st] at eff
  exact ⟨BitVec.eq_of_toNat_eq (ord.trans zero), eff⟩

end SpinalLean.RVFI.Load

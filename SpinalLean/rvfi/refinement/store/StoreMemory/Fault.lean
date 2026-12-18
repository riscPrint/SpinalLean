import StoreMemory.Witness

/-! The named fault hides a second write between retirements. Before each
    real write the faulty core writes the same lanes with data xor f. The
    real write then covers it, so every report and the RAM at every report
    are correct. The final state rule accepts the run. The edge rule rejects
    it for every f, including f = 0, where the hidden write repeats the real
    one and changes no byte at all. -/
namespace SpinalLean.RVFI.Store.Witness
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Payload)

/-- FAULT. The core with a hidden write before each store. -/
abbrev faulty (f : Word) := machine (some f)

variable {s : Schedule} {e : Epoch} {held : Nat} {f : Word}

/-- FAULT ESCAPES the final state rule on every schedule. -/
theorem escapes (r : Run (faulty f) s) : FinalOnly r := final r

/-- The first store of a faulty run with a grant on every edge. -/
theorem first (r : Run (faulty f) (plan e held)) :
    let w := e.program 0
    (r.output (held+2)).valid = false ∧
    ((plan e held).edge (held+2)).fired (r.output (held+2)) = some (spoil f (command e.boot w)) ∧
    ((plan e held).edge (held+3)).fired (r.output (held+3)) = some (command e.boot w) ∧
    r.state (held+3) = ⟨e.boot, 0, .hold w⟩ ∧ r.state (held+4) = ⟨e.boot, 0, .sent w⟩ := by
  have hk : 0 < e.demand := e.bound.1
  have h0 := after_reset r
  have cnt : (envAt (plan e held) r.output (held+1)).count = 0 := by
    have := (ok_run r held).2
    rw [h0] at this
    exact this.2.1
  obtain ⟨n0, _, s0⟩ := tick_of r (held+1)
  rw [driveAt, plan_active e held _ (by omega), h0] at s0
  have v : envAt (plan e held) r.output (held+1) =
      ⟨0, (envAt (plan e held) r.output (held+1)).ram⟩ := by rw [← cnt]
  rw [v, drive_offer e true 0 _ hk] at s0
  obtain ⟨n1, o1, s1⟩ := tick_of r (held+2)
  rw [driveAt, plan_active e held (held+2) (by omega), show held+1+1 = held+2 from rfl, s0] at o1 s1
  obtain ⟨n2, o2, s2⟩ := tick_of r (held+3)
  rw [driveAt, plan_active e held (held+3) (by omega), show held+2+1 = held+3 from rfl, s1] at o2 s2
  intro w
  rw [plan_active e held (held+2) (by omega), plan_active e held (held+3) (by omega)]
  exact ⟨by rw [o1]; rfl, by rw [o1]; rfl, by rw [o2]; rfl, by rw [s1]; rfl, by rw [s2]; rfl⟩

/-- FAULT CAUGHT. No reference matches any faulty run, whatever f is. The
    two RAM effects have no report between them. -/
theorem rejects (r : Run (faulty f) (plan e held)) (ref : Nat → Boundary) : ¬ Matches r ref := by
  intro h
  have fs := first r
  dsimp only at fs
  obtain ⟨i, hi, val⟩ := h.one_write (held+2) 0
    (fun i hi => by rw [plan_active e held _ (by omega)])
    (by rw [fs.2.1]; rfl) (by rw [fs.2.2.1]; rfl)
  have i0 : i = 0 := by omega
  subst i0
  rw [fs.1] at val
  cases val

/-- Between the two writes the RAM holds the hidden bytes. After the real
    write and after the report it holds the reference memory. -/
theorem between (r : Run (faulty f) (plan e held)) :
    let w := e.program 0
    (envAt (plan e held) r.output (held+3)).ram = (spoil f (command e.boot w)).apply e.mem ∧
    (envAt (plan e held) r.output (held+4)).ram = e.memAt 1 := by
  have fs := first r
  dsimp only at fs
  have i3 := (ok_run r (held+2)).2
  have i4 := (ok_run r (held+3)).2
  rw [fs.2.2.2.1] at i3
  rw [fs.2.2.2.2] at i4
  exact ⟨i3.2.2.2, i4.2.2.2⟩

theorem spoil_zero (c : Command) : spoil 0 c = c := by
  unfold spoil
  rw [show (0 : Word) = 0#64 from rfl, BitVec.xor_zero]

/-- With f = 0 the hidden write repeats the real one. The RAM never leaves
    the two memories that the edge rule allows on any edge. Only the count
    of effects tells the runs apart. -/
theorem repeated (r : Run (faulty 0) (plan e held)) :
    (envAt (plan e held) r.output (held+3)).ram = e.memAt 1 ∧
    (envAt (plan e held) r.output (held+4)).ram = e.memAt 1 ∧
    ∀ ref, ¬ Matches r ref := by
  have b := between r
  dsimp only at b
  rw [spoil_zero, command_carries _ _ (e.natural 0 e.bound.1)] at b
  exact ⟨b.1, b.2, rejects r⟩

end SpinalLean.RVFI.Store.Witness

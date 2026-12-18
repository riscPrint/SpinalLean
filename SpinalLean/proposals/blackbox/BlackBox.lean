/- IP1 v1. A contract for one external component on at most one rising clock.

   A module name selects no relation. Two boxes with equal names and ports can
   disagree, see `nameOnly`. A guarantee describes the external box. It stays
   an assumption in every result. An environment condition is an obligation of
   the caller. Its type cannot mention an output, see `assumedGuarantee`. -/
namespace SpinalLean.BlackBox.V1

/-- `S` is the contract state, `I` and `O` hold the data pins, `W` holds the
    explicit choices of one edge. All values are just before the edge. -/
structure Contract (S I O W : Type) where
  init  : S → Prop
  env   : S → I → Prop
  legal : S → I → W → Prop
  out   : S → I → W → O
  next  : S → I → W → S

variable {S I O W α : Type}

/-- The permitted observations and successors of one edge. -/
def Contract.Step (c : Contract S I O W) (s : S) (i : I) (o : O) (t : S) : Prop :=
  ∃ w, c.legal s i w ∧ c.out s i w = o ∧ c.next s i w = t

/-- The contract is not empty. A start exists. Each state admits a legal input.
    Each legal input has a permitted choice. -/
structure Total (c : Contract S I O W) : Prop where
  start : ∃ s, c.init s
  input : ∀ s, ∃ i, c.env s i
  step  : ∀ s i, c.env s i → ∃ w, c.legal s i w

/-- Latency 1 in the relation. Inputs related by `same` give the same value of
    `get` at this edge for one fixed choice `w`. A latency 0 entry makes no
    promise. The real box can still derive its choice from the input at the same
    edge. Only `Independent` excludes that, see `emptyBypass`. -/
def Late (c : Contract S I O W) (same : I → I → Prop) (get : O → α) : Prop :=
  ∀ s i j w, same i j →
    (c.legal s i w → c.legal s j w) ∧ get (c.out s i w) = get (c.out s j w)

/-- Every latency entry is 1. -/
def Moore (c : Contract S I O W) : Prop := Late c (fun _ _ => True) id

/-- What we assume about the pins of the real box. Let `n` be the first edge
    where the caller breaks `env`. A Moore box still owes its outputs just before
    edge `n`. Any other box owes nothing at `n`. No box owes an update at `n` or
    anything later. This rule prevents a circular argument. -/
structure Guarantee (c : Contract S I O W) (i : Nat → I) (o : Nat → O) where
  s : Nat → S
  w : Nat → W
  start  : c.init (s 0)
  output : ∀ n, (∀ k, k < n → c.env (s k) (i k)) → (Moore c ∨ c.env (s n) (i n)) →
    c.legal (s n) (i n) (w n) ∧ o n = c.out (s n) (i n) (w n)
  update : ∀ n, (∀ k, k ≤ n → c.env (s k) (i k)) → s (n + 1) = c.next (s n) (i n) (w n)

/-- Latency 1 at the pins, with every witness included. `box` is the real box with
    its power-on state and its other hidden choices fixed. It maps an input stream
    to the output stream. Change the input at edge `n` only within `same`. Then
    `get` must not change, also where the relation leaves the value open. This
    compares two runs, so no `Guarantee` implies it. It stays an assumption about
    the real box for each latency 1 entry. A box owes it where it owes outputs. -/
def Independent (c : Contract S I O W) (box : (Nat → I) → Nat → O)
    (run : ∀ i, Guarantee c i (box i)) (same : I → I → Prop) (get : O → α) : Prop :=
  ∀ i j n, (∀ k, k < n → i k = j k) → same (i n) (j n) →
    (∀ k, k < n → c.env ((run i).s k) (i k)) →
    (Moore c ∨ c.env ((run i).s n) (i n) ∧ c.env ((run j).s n) (j n)) →
    get (box i n) = get (box j n)

/-- A caller may read the same-edge outputs of a Moore box to meet `env`. -/
theorem discharge {c : Contract S I O W} {i : Nat → I} {o : Nat → O}
    (g : Guarantee c i o) (moore : Moore c)
    (caller : ∀ n, (∀ k, k < n → c.env (g.s k) (i k)) →
      o n = c.out (g.s n) (i n) (g.w n) → c.env (g.s n) (i n)) :
    ∀ n, c.env (g.s n) (i n) := by
  intro n
  induction n using Nat.strongRecOn with
  | ind n past => exact caller n past (g.output n past (.inl moore)).2

/-- The outputs of a Moore box are correct also at the first violating edge. -/
theorem firstViolation {c : Contract S I O W} {i : Nat → I} {o : Nat → O}
    (g : Guarantee c i o) (moore : Moore c) (n : Nat)
    (past : ∀ k, k < n → c.env (g.s k) (i k)) (_ : ¬ c.env (g.s n) (i n)) :
    o n = c.out (g.s n) (i n) (g.w n) :=
  (g.output n past (.inl moore)).2

/-! ## Combinational example. No state, no choice, one environment condition. -/

structure DivIn where
  a : BitVec 4
  b : BitVec 4
  deriving DecidableEq, Repr

structure DivOut where
  y : BitVec 4
  deriving DecidableEq, Repr

def divider : Contract Unit DivIn DivOut Unit where
  init _ := True
  env _ i := i.b ≠ 0
  legal _ _ _ := True
  out _ i _ := ⟨i.a / i.b⟩
  next _ _ _ := ()

theorem dividerTotal : Total divider :=
  ⟨⟨(), trivial⟩, fun _ => ⟨⟨0, 1⟩, by simp [divider]⟩, fun _ _ _ => ⟨(), trivial⟩⟩

/-- The caller ties bit 0 of `b` high. This discharges `env` for every input. -/
def divCaller (a b : BitVec 4) : DivIn := ⟨a, b ||| 1⟩

theorem divCallerEnv : ∀ a b, divider.env () (divCaller a b) := by
  simp only [divider, divCaller]
  decide

/-- Conditional on the guarantee, the quotient never exceeds the dividend. -/
theorem divCallerSafe (a b : Nat → BitVec 4) (o : Nat → DivOut)
    (g : Guarantee divider (fun n => divCaller (a n) (b n)) o) (n : Nat) :
    (o n).y ≤ a n := by
  have env := fun k => divCallerEnv (a k) (b k)
  rw [(g.output n (fun k _ => env k) (.inr (env n))).2]
  exact (by decide : ∀ a b : BitVec 4, a / (b ||| 1) ≤ a) (a n) (b n)

/-! ## One-cycle example. Reset, a choice and a state-dependent condition. -/

structure SlotIn where
  rst : Bool
  push : Bool
  pop : Bool
  d : BitVec 4
  deriving DecidableEq, Repr

structure SlotOut where
  full : Bool
  q : BitVec 4
  deriving DecidableEq, Repr

structure Slot where
  full : Bool
  data : BitVec 4
  deriving DecidableEq, Repr

/-- The witness supplies `q` while the slot is empty, afresh for each edge.
    Power-on state is arbitrary. Reset has priority over push and pop. -/
def slot : Contract Slot SlotIn SlotOut (BitVec 4) where
  init _ := True
  env s i := i.rst = true ∨ (i.push && s.full) = false
  legal _ _ _ := True
  out s _ w := ⟨s.full, if s.full then s.data else w⟩
  next s i _ :=
    if i.rst then ⟨false, s.data⟩
    else if i.push then ⟨true, i.d⟩
    else if i.pop then ⟨false, s.data⟩
    else s

theorem slotTotal : Total slot :=
  ⟨⟨⟨false, 0⟩, trivial⟩, fun _ => ⟨⟨true, false, false, 0⟩, .inl rfl⟩,
   fun _ _ _ => ⟨0, trivial⟩⟩

theorem slotLate : Moore slot := fun _ _ _ _ _ => ⟨id, rfl⟩

/-- `push` reads the box output `full` at the same edge. -/
def slotCaller (rst req take : Bool) (d : BitVec 4) (o : SlotOut) : SlotIn :=
  ⟨rst, req && !o.full, take, d⟩

structure Pins where
  rst : Nat → Bool
  req : Nat → Bool
  take : Nat → Bool
  d : Nat → BitVec 4

def Pins.drive (p : Pins) (o : Nat → SlotOut) (n : Nat) : SlotIn :=
  slotCaller (p.rst n) (p.req n) (p.take n) (p.d n) (o n)

theorem slotCallerEnv (p : Pins) (o : Nat → SlotOut) (g : Guarantee slot (p.drive o) o) :
    ∀ n, slot.env (g.s n) (p.drive o n) := by
  apply discharge g slotLate
  intro n _ h
  have full : (o n).full = (g.s n).full := by rw [h]; rfl
  right
  simp [Pins.drive, slotCaller, full]

/-- Conditional on the guarantee, an accepted word appears one edge later. -/
theorem slotCallerSafe (p : Pins) (o : Nat → SlotOut) (g : Guarantee slot (p.drive o) o)
    (n : Nat) (run : p.rst n = false) (push : (p.drive o n).push = true) :
    o (n + 1) = ⟨true, p.d n⟩ := by
  have env := slotCallerEnv p o g
  have up := g.update n (fun k _ => env k)
  have out := (g.output (n + 1) (fun k _ => env k) (.inl slotLate)).2
  have rst : (p.drive o n).rst = false := run
  have d : (p.drive o n).d = p.d n := rfl
  rw [out, up]
  simp [slot, rst, push, d]

/-- The states of one closed run from an empty slot, with witness 0. -/
def Pins.state (p : Pins) : Nat → Slot
  | 0 => ⟨false, 0⟩
  | n + 1 => slot.next (p.state n) (slotCaller (p.rst n) (p.req n) (p.take n) (p.d n)
      (slot.out (p.state n) ⟨false, false, false, 0⟩ 0)) 0

/-- The assumption above is satisfiable for every caller input stream. -/
theorem slotRuns (p : Pins) : ∃ o, Nonempty (Guarantee slot (p.drive o) o) :=
  ⟨fun n => slot.out (p.state n) ⟨false, false, false, 0⟩ 0,
   ⟨{ s := p.state, w := fun _ => 0, start := trivial
      output := fun _ _ _ => ⟨trivial, rfl⟩, update := fun _ _ => rfl }⟩⟩

/-- A push into a full slot ends the obligations. The outputs before that edge
    are fixed. The later ones can have any value, so a model must not use them. -/
theorem slotAfterViolation (d : BitVec 4) (later : Nat → SlotOut) :
    ∃ o, Nonempty (Guarantee slot (fun _ => ⟨false, true, false, 1⟩) o) ∧
      o 0 = ⟨true, d⟩ ∧ ∀ n, o (n + 1) = later n := by
  refine ⟨fun | 0 => ⟨true, d⟩ | n + 1 => later n, ⟨?_⟩, rfl, fun _ => rfl⟩
  have broken : ¬ slot.env ⟨true, d⟩ ⟨false, true, false, 1⟩ := by simp [slot]
  exact {
    s := fun _ => ⟨true, d⟩, w := fun _ => 0, start := trivial
    output := fun
      | 0, _, _ => ⟨trivial, rfl⟩
      | n + 1, past, _ => absurd (past 0 (Nat.succ_pos n)) broken
    update := fun n past => absurd (past 0 (Nat.zero_le n)) broken }

/-- The two registers of `ExtSlot` after `n` edges, from power-on state `p`. -/
def registers (p : Slot) (i : Nat → SlotIn) : Nat → Slot
  | 0 => p
  | n + 1 => slot.next (registers p i n) (i n) 0

theorem registers_past (p : Slot) {i j : Nat → SlotIn} {n : Nat}
    (h : ∀ k, k < n → i k = j k) : registers p i n = registers p j n := by
  induction n with
  | zero => rfl
  | succ n ih =>
    simp only [registers, ih fun k hk => h k (Nat.lt_succ_of_lt hk), h n (Nat.lt_succ_self n)]

/-- `ExtSlot` as a box. `q` always shows the register, also while it is empty. -/
def slotBox (p : Slot) (i : Nat → SlotIn) (n : Nat) : SlotOut :=
  ⟨(registers p i n).full, (registers p i n).data⟩

def slotBoxRun (p : Slot) (i : Nat → SlotIn) : Guarantee slot i (slotBox p i) where
  s := registers p i
  w n := (registers p i n).data
  start := trivial
  output _ _ _ := ⟨trivial, by simp [slotBox, slot]⟩
  update _ _ := rfl

/-- The choice of this box comes from its past. -/
theorem slotBoxIndependent (p : Slot) :
    Independent slot (slotBox p) (slotBoxRun p) (fun _ _ => True) id := by
  intro i j n past _ _ _
  simp only [slotBox, registers_past p past]

/-! ## Named faults. Each one must fail for the stated reason. -/

/-- Same name, ports and parameter as `divider`. Rounds up. -/
def decoy : Contract Unit DivIn DivOut Unit :=
  { divider with out := fun _ i _ => ⟨i.a / i.b + (if i.a % i.b = 0 then 0 else 1)⟩ }

/-- `nameOnly`. The correct box satisfies `y * b ≤ a`. The decoy breaks it. -/
theorem nameOnly :
    (∀ a b : BitVec 4, b ≠ 0 → (divider.out () ⟨a, b⟩ ()).y.toNat * b.toNat ≤ a.toNat) ∧
    ¬ ∀ a b : BitVec 4, b ≠ 0 → (decoy.out () ⟨a, b⟩ ()).y.toNat * b.toNat ≤ a.toNat := by
  constructor
  · simp only [divider]; decide
  · intro h
    exact absurd (h 1 2 (by decide)) (by decide)

/-- `assumedGuarantee`. A required result used as an environment condition. -/
def assumedGuarantee (_ : Slot) (i : SlotIn) (o : SlotOut) : Prop := o.q = i.d

/-- error: Type mismatch
  assumedGuarantee
has type
  Slot → SlotIn → SlotOut → Prop
but is expected to have type
  Slot → SlotIn → Prop -/
#guard_msgs in
example : Contract Slot SlotIn SlotOut (BitVec 4) := { slot with env := assumedGuarantee }

/-- `emptyRelation`. The same result forced through `legal`. The box then has no
    permitted behavior at an idle edge, so every claim about it would hold. -/
def emptyRelation : Contract Slot SlotIn SlotOut (BitVec 4) :=
  { slot with legal := fun s i w => (slot.out s i w).q = i.d }

theorem emptyRelation_fails : ¬ Total emptyRelation := by
  intro h
  obtain ⟨w, hw⟩ := h.step ⟨true, 1⟩ ⟨false, false, false, 0⟩ (.inr rfl)
  simp [emptyRelation, slot] at hw

/-- `closedEnvironment`. No input is legal, so the caller can never run. -/
theorem closedEnvironment_fails : ¬ Total { slot with env := fun _ _ => False } := by
  intro h
  exact (h.input ⟨false, 0⟩).elim fun _ => id

/-- `undischarged`. A caller that ignores `full` can break `env`. -/
theorem undischarged : ¬ ∀ s req d, slot.env s ⟨false, req, false, d⟩ := by
  intro h
  rcases h ⟨true, 0⟩ true 0 with h | h <;> cases h

/-- `sameCycle`. The pushed word bypasses the register. -/
def sameCycle : Contract Slot SlotIn SlotOut (BitVec 4) :=
  { slot with out := fun s i w => if i.push then ⟨true, i.d⟩ else slot.out s i w }

theorem sameCycle_fails : ¬ Moore sameCycle := by
  intro h
  have := (h ⟨false, 0⟩ ⟨false, true, false, 1⟩ ⟨false, false, false, 1⟩ 0 trivial).2
  simp [sameCycle, slot] at this

/-- `fullDrops`. `full` falls in the cycle where the caller pushes another word
    into a full slot. It differs from `slot` only where `env` is false. -/
def fullDrops : Contract Slot SlotIn SlotOut (BitVec 4) :=
  { slot with out := fun s i w =>
      { slot.out s i w with full := s.full && !(i.push && !i.rst && i.d != s.data) } }

theorem fullDrops_hidden (s : Slot) (i : SlotIn) (w : BitVec 4) (h : slot.env s i) :
    fullDrops.out s i w = slot.out s i w := by
  rcases h with h | h
  · simp [fullDrops, slot, h]
  · cases hp : i.push <;> cases hf : s.full <;> simp_all [fullDrops, slot]

theorem fullDrops_fails : ¬ Moore fullDrops := by
  intro h
  have := (h ⟨true, 0⟩ ⟨false, true, false, 1⟩ ⟨false, false, false, 1⟩ 0 trivial).2
  simp [fullDrops, slot] at this

/-- The safe caller then has a same-edge solution that overflows the slot. -/
theorem fullDrops_overflows : ∃ s i,
    i = slotCaller false true false 1 (fullDrops.out s i 0) ∧ ¬ slot.env s i :=
  ⟨⟨true, 0⟩, ⟨false, true, false, 1⟩, by decide, by simp [slot]⟩

/-- `emptyBypass`. `q` shows the inverted input `d` while the slot is empty. -/
def emptyBypass (p : Slot) (i : Nat → SlotIn) (n : Nat) : SlotOut :=
  ⟨(registers p i n).full, if (registers p i n).full then (registers p i n).data else ~~~(i n).d⟩

/-- Each single run obeys the unchanged relation of `slot`, which is `Moore`. The
    witness hides the same-edge path. -/
def emptyBypass_hidden (p : Slot) (i : Nat → SlotIn) : Guarantee slot i (emptyBypass p i) where
  s := registers p i
  w n := ~~~(i n).d
  start := trivial
  output _ _ _ := ⟨trivial, rfl⟩
  update _ _ := rfl

/-- Two values of `d` on an empty slot find it, whatever states explain the runs. -/
theorem emptyBypass_fails (run : ∀ i, Guarantee slot i (emptyBypass ⟨false, 0⟩ i)) :
    ¬ Independent slot (emptyBypass ⟨false, 0⟩) run (fun _ _ => True) id := by
  intro h
  have := h (fun _ => ⟨false, false, false, 0⟩) (fun _ => ⟨false, false, false, 1⟩) 0
    (fun k hk => absurd hk (Nat.not_lt_zero k)) trivial
    (fun k hk => absurd hk (Nat.not_lt_zero k)) (.inl slotLate)
  simp [emptyBypass, registers] at this

/-- A caller that connects `q` to `d` then has no solution at all. -/
theorem emptyBypass_loops :
    ¬ ∃ i : Nat → SlotIn, ∀ n, (i n).d = (emptyBypass ⟨false, 0⟩ i n).q := by
  rintro ⟨i, h⟩
  have := h 0
  simp only [emptyBypass, registers, Bool.false_eq_true, ↓reduceIte] at this
  exact (by decide : ∀ d : BitVec 4, d ≠ ~~~d) _ this

/-- `lateReset`. Push wins over reset. One edge separates it from `slot`. -/
def lateReset : Contract Slot SlotIn SlotOut (BitVec 4) :=
  { slot with next := fun s i w =>
      if i.push then ⟨true, i.d⟩ else slot.next s i w }

theorem lateReset_fails :
    ¬ ∀ s i o t, lateReset.Step s i o t → slot.Step s i o t := by
  intro h
  obtain ⟨_, _, _, bad⟩ := h ⟨false, 0⟩ ⟨true, true, false, 1⟩ _ _ ⟨0, trivial, rfl, rfl⟩
  simp [lateReset, slot] at bad

#print axioms discharge
#print axioms firstViolation
#print axioms dividerTotal
#print axioms divCallerSafe
#print axioms slotTotal
#print axioms slotLate
#print axioms slotCallerSafe
#print axioms slotRuns
#print axioms slotAfterViolation
#print axioms slotBoxRun
#print axioms slotBoxIndependent
#print axioms nameOnly
#print axioms emptyRelation_fails
#print axioms closedEnvironment_fails
#print axioms undischarged
#print axioms sameCycle_fails
#print axioms fullDrops_hidden
#print axioms fullDrops_fails
#print axioms fullDrops_overflows
#print axioms emptyBypass_hidden
#print axioms emptyBypass_fails
#print axioms emptyBypass_loops
#print axioms lateReset_fails

def bools : List Bool := [false, true]
def words : List (BitVec 4) := (List.range 16).map (BitVec.ofNat 4)

/-- Print a dash for a value that only the witness selects. -/
def view (s : Slot) : String :=
  if s.full then s!" 1 {s.data.toNat}" else " 0 -"

def rows : List String :=
  (words.flatMap fun a => words.filterMap fun b =>
    if b = 0 then none
    else some s!"div {a.toNat} {b.toNat} {(divider.out () ⟨a, b⟩ ()).y.toNat}") ++
  (bools.flatMap fun f => words.flatMap fun v => bools.flatMap fun rst =>
    bools.flatMap fun push => bools.flatMap fun pop => words.map fun d =>
      let s : Slot := ⟨f, v⟩
      let i : SlotIn := ⟨rst, push, pop, d⟩
      s!"slot {f.toNat} {v.toNat} {rst.toNat} {push.toNat} {pop.toNat} {d.toNat} :" ++ view s ++
        if rst || !(push && f) then view (slot.next s i 0) else "") ++
  (bools.flatMap fun f => words.map fun v => s!"late {f.toNat} {v.toNat} 0")

end SpinalLean.BlackBox.V1

/-- `lean --run BlackBox.lean` prints each legal divider row and all 4096 slot rows.
    A slot row gives the outputs before the edge. A legal row adds those after it.
    A late row gives the number of inputs that change an output pin in one state. -/
def main : IO Unit := SpinalLean.BlackBox.V1.rows.forM IO.println

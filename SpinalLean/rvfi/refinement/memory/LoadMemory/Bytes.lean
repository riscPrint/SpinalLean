import LoadMemory

/-! Byte lanes, masks and the reported bus against independent memory. -/
namespace SpinalLean.RVFI.Load
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Payload)

theorem size_cases (w : Insn) : size w = 1 ∨ size w = 2 ∨ size w = 4 ∨ size w = 8 := by
  have h := (w.extractLsb' 12 2).isLt
  unfold size
  generalize (w.extractLsb' 12 2).toNat = n at h
  have : n = 0 ∨ n = 1 ∨ n = 2 ∨ n = 3 := by omega
  rcases this with h|h|h|h <;> subst h <;> simp

/-- A naturally aligned access stays inside its eight-byte word. -/
theorem fits {p : Word} {n : Nat} (hn : n = 1 ∨ n = 2 ∨ n = 4 ∨ n = 8)
    (al : p.toNat % n = 0) : lane p + n ≤ 8 := by
  unfold lane
  rcases hn with h|h|h|h <;> subst h <;> omega

theorem base_toNat (p : Word) : (base p).toNat = p.toNat / 8 * 8 := by
  have := p.isLt
  rw [base, BitVec.toNat_ofNat]
  omega

theorem base_add (p : Word) (i : Nat) (hi : i < 8) :
    (base p + BitVec.ofNat 64 i).toNat = p.toNat / 8 * 8 + i := by
  have := p.isLt
  rw [BitVec.toNat_add, base_toNat, BitVec.toNat_ofNat]
  omega

/-- Byte k of the access is lane k plus the offset in the word. -/
theorem lane_add (p : Word) (k : Nat) (hk : lane p + k < 8) :
    base p + BitVec.ofNat 64 (lane p + k) = p + BitVec.ofNat 64 k := by
  have := p.isLt
  apply BitVec.eq_of_toNat_eq
  rw [base_add p _ hk, BitVec.toNat_add, BitVec.toNat_ofNat]
  unfold lane at *
  omega

theorem lane_iff {p : Word} {n i : Nat} (fit : lane p + n ≤ 8) (hi : i < 8) :
    (∃ k, k < n ∧ base p + BitVec.ofNat 64 i = p + BitVec.ofNat 64 k) ↔
      lane p ≤ i ∧ i < lane p + n := by
  constructor
  · rintro ⟨k, hk, h⟩
    rw [← lane_add p k (by omega)] at h
    have h := congrArg BitVec.toNat h
    rw [base_add p i hi, base_add p _ (by omega)] at h
    omega
  · intro h
    refine ⟨i - lane p, by omega, ?_⟩
    rw [← lane_add p _ (by omega)]
    congr 2
    omega

/-- The byte rule fixes the whole mask. It is a run of n ones at lane p. -/
theorem mask_exact {p : Word} {n : Nat} (fit : lane p + n ≤ 8) (m : BitVec 8) :
    (∀ i, i < 8 → (m.getLsbD i = true ↔
      ∃ k, k < n ∧ base p + BitVec.ofNat 64 i = p + BitVec.ofNat 64 k)) ↔
    m = BitVec.ofNat 8 ((2^n - 1) <<< lane p) := by
  have bit : ∀ i, i < 8 → ((BitVec.ofNat 8 ((2^n - 1) <<< lane p)).getLsbD i = true ↔
      lane p ≤ i ∧ i < lane p + n) := by
    intro i hi
    rw [BitVec.getLsbD_ofNat, Nat.testBit_shiftLeft, Nat.testBit_two_pow_sub_one]
    simp only [Bool.and_eq_true, decide_eq_true_eq]
    omega
  constructor
  · intro h
    apply BitVec.eq_of_getLsbD_eq
    intro i hi
    rw [Bool.eq_iff_iff, h i hi, lane_iff fit hi, bit i hi]
  · intro h i hi
    rw [h, bit i hi, lane_iff fit hi]

theorem gather_lt (m : Memory) (p : Word) (n : Nat) : gather m p n < 2^(8*n) := by
  induction n with
  | zero => exact Nat.one_pos
  | succ n ih =>
    have := (m (p + BitVec.ofNat 64 n)).isLt
    rw [gather, show 8*(n+1) = 8*n + 8 by omega, Nat.pow_add]
    have : 2^(8*n) * (m (p + BitVec.ofNat 64 n)).toNat ≤ 2^(8*n) * 255 :=
      Nat.mul_le_mul_left _ (by omega)
    omega

theorem byte_toNat (d : Word) (i : Nat) : (byte d i).toNat = d.toNat / 2^(8*i) % 2^8 := by
  rw [byte, BitVec.extractLsb'_toNat, Nat.shiftRight_eq_div_pow]

/-- Reading the selected lanes of a word gives the value of those bytes. -/
theorem gather_lanes {m : Memory} {p : Word} {d : Word} {o n : Nat}
    (h : ∀ k, k < n → byte d (o+k) = m (p + BitVec.ofNat 64 k)) :
    d.toNat / 2^(8*o) % 2^(8*n) = gather m p n := by
  induction n with
  | zero => exact Nat.mod_one _
  | succ n ih =>
    rw [gather, ← ih (fun k hk => h k (Nat.lt_succ_of_lt hk)), ← h n (Nat.lt_succ_self n),
      byte_toNat, show 8*(n+1) = 8*n + 8 by omega, Nat.pow_add, Nat.mod_mul,
      Nat.div_div_eq_div_mul, ← Nat.pow_add, show 8*o + 8*n = 8*(o+n) by omega]

/-- Each lane of the environment response is the addressed byte. -/
theorem byte_bus (m : Memory) (p : Word) (i : Nat) (hi : i < 8) :
    byte (bus m p) i = m (base p + BitVec.ofNat 64 i) := by
  have step : ∀ n, i < n → gather m (base p) n / 2^(8*i) % 2^8 =
      (m (base p + BitVec.ofNat 64 i)).toNat := by
    intro n
    induction n with
    | zero => intro h; omega
    | succ n ih =>
      intro h
      have lt := gather_lt m (base p) n
      rw [gather]
      by_cases e : i = n
      · subst e
        rw [Nat.add_mul_div_left _ _ (Nat.two_pow_pos _), Nat.div_eq_of_lt lt, Nat.zero_add]
        exact Nat.mod_eq_of_lt (m _).isLt
      · rw [← ih (by omega), show 8*n = 8*i + (8 + 8*(n-i-1)) by omega, Nat.pow_add, Nat.pow_add,
          Nat.mul_assoc, Nat.add_mul_div_left _ _ (Nat.two_pow_pos _), Nat.mul_assoc,
          Nat.add_mul_mod_self_left]
  apply BitVec.eq_of_toNat_eq
  have lt := gather_lt m (base p) 8
  rw [byte_toNat, bus, BitVec.toNat_ofNat, Nat.mod_eq_of_lt lt, step 8 hi]

/-! ## Consequences for an accepted report -/

variable {m : Memory} {p : Word} {n : Nat} {r : Payload}

/-- The selected lanes of mem_rdata carry the independent bytes. -/
theorem Read.payload (h : Read m p n r) (fit : lane p + n ≤ 8) (k : Nat) (hk : k < n) :
    byte r.mem_rdata (lane p + k) = m (p + BitVec.ofNat 64 k) := by
  rw [← lane_add p k (by omega)]
  exact h.data _ (by omega) ((h.mask _ (by omega)).mpr ⟨k, hk, lane_add p k (by omega)⟩)

/-- The written value also follows from the reported bus, address and mask.
    This is a consequence. The reference does not read the report. -/
theorem Effect.bus_agrees {old new : Arch} {w : Insn} {r : Report Payload}
    (h : Effect m old new w r) (al : (address old w).toNat % size w = 0) (hd : rd w ≠ 0) :
    r.payload.rd_wdata = extend (unsigned w) (size w)
      (r.payload.mem_rdata.toNat / 2^(8 * lane (address old w)) % 2^(8 * size w)) := by
  have fit := fits (size_cases w) al
  rw [gather_lanes (h.read.payload fit), h.write.2, h.state]
  show (if rd w = 0 then 0 else if rd w = rd w then _ else _) = _
  rw [ite_eq_right hd, ite_eq_left rfl]
  rfl

/-- One report cannot satisfy two memories that differ in a loaded byte. -/
theorem bytes_fixed {m' : Memory} {old new new' : Arch} {w : Insn} {r : Report Payload}
    (al : (address old w).toNat % size w = 0)
    (h : Effect m old new w r) (h' : Effect m' old new' w r) (k : Nat) (hk : k < size w) :
    m (address old w + BitVec.ofNat 64 k) = m' (address old w + BitVec.ofNat 64 k) := by
  have fit := fits (size_cases w) al
  rw [← h.read.payload fit k hk, h'.read.payload fit k hk]

/-- Changing any loaded byte rejects the report for every next state. -/
theorem detects {m' : Memory} {old new : Arch} {w : Insn} {r : Report Payload}
    (al : (address old w).toNat % size w = 0) (h : Effect m old new w r)
    (k : Nat) (hk : k < size w)
    (diff : m (address old w + BitVec.ofNat 64 k) ≠ m' (address old w + BitVec.ofNat 64 k))
    (new' : Arch) : ¬ Effect m' old new' w r :=
  fun h' => diff (bytes_fixed al h h' k hk)

theorem gather_congr {m' : Memory} (h : ∀ k, k < n → m (p + BitVec.ofNat 64 k) =
    m' (p + BitVec.ofNat 64 k)) : gather m p n = gather m' p n := by
  induction n with
  | zero => rfl
  | succ n ih => rw [gather, gather, ih (fun k hk => h k (by omega)), h n (by omega)]

/-- Bytes outside the access have no effect on the rule. -/
theorem frame {m' : Memory} {old new : Arch} {w : Insn} {r : Report Payload}
    (same : ∀ k, k < size w → m (address old w + BitVec.ofNat 64 k) =
      m' (address old w + BitVec.ofNat 64 k))
    (h : Effect m old new w r) : Effect m' old new w r := by
  have st : execute m old w = execute m' old w := by
    unfold execute loaded
    rw [gather_congr same]
  refine { h with state := h.state.trans st, read := { h.read with data := ?_ } }
  intro i hi sel
  obtain ⟨k, hk, e⟩ := (h.read.mask i hi).mp sel
  rw [h.read.data i hi sel, e, same k hk]

end SpinalLean.RVFI.Load

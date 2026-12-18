import StoreMemory
import LoadMemory.Bytes

/-! The store by address, the command by lane and the report agree. -/
namespace SpinalLean.RVFI.Store
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Payload)
open Load (fits size_cases base_toNat base_add lane_add mask_exact)

theorem size_le (w : Insn) : size w ≤ 8 := by
  rcases size_cases w with h|h|h|h <;> omega

/-- a lies in the access exactly when it is p + k for some k < n. -/
theorem within {p a : Word} {n : Nat} (hn : n ≤ 8) :
    (a - p).toNat < n ↔ ∃ k, k < n ∧ a = p + BitVec.ofNat 64 k := by
  have := p.isLt
  have := a.isLt
  constructor
  · intro h
    refine ⟨(a - p).toNat, h, ?_⟩
    rw [BitVec.ofNat_toNat, BitVec.setWidth_eq, BitVec.add_comm, BitVec.sub_add_cancel]
  · rintro ⟨k, hk, rfl⟩
    rw [BitVec.add_comm, BitVec.add_sub_cancel, BitVec.toNat_ofNat]
    omega

theorem put_hit (m : Memory) (p v : Word) {n k : Nat} (hn : n ≤ 8) (hk : k < n) :
    put p n v m (p + BitVec.ofNat 64 k) = byte v k := by
  have e : (p + BitVec.ofNat 64 k - p).toNat = k := by
    rw [BitVec.add_comm, BitVec.add_sub_cancel, BitVec.toNat_ofNat]
    omega
  unfold put
  rw [e, ite_eq_left hk]

/-- Frame condition of the reference store. -/
theorem put_frame (m : Memory) (p v a : Word) {n : Nat} (hn : n ≤ 8)
    (out : ∀ k, k < n → a ≠ p + BitVec.ofNat 64 k) : put p n v m a = m a := by
  unfold put
  refine ite_eq_right fun h => ?_
  obtain ⟨k, hk, e⟩ := (within hn).mp h
  exact out k hk e

theorem base_lane (a : Word) : base a + BitVec.ofNat 64 (lane a) = a := by
  apply BitVec.eq_of_toNat_eq
  rw [base_add a (lane a) (Nat.mod_lt _ (by decide))]
  unfold lane
  omega

theorem base_base (p : Word) (i : Nat) (hi : i < 8) : base (base p + BitVec.ofNat 64 i) = base p := by
  apply BitVec.eq_of_toNat_eq
  rw [base_toNat, base_add p i hi, base_toNat]
  omega

theorem lane_base (p : Word) (i : Nat) (hi : i < 8) : lane (base p + BitVec.ofNat 64 i) = i := by
  unfold lane
  rw [base_add p i hi]
  omega

/-- The semantic command rule fixes the address word, the whole mask and
    every selected lane. It leaves only the unselected lanes free. -/
theorem carries_exact {a : Arch} {w : Insn} (al : (address a w).toNat % size w = 0)
    (c : Command) :
    Carries a w c ↔ base c.addr = base (address a w) ∧
      c.mask = BitVec.ofNat 8 ((2^size w - 1) <<< lane (address a w)) ∧
      ∀ k, k < size w → byte c.data (lane (address a w) + k) = byte (a.x (rs2 w)) k := by
  have fit := fits (size_cases w) al
  have le := size_le w
  have pos : 0 < size w := by rcases size_cases w with h|h|h|h <;> omega
  generalize hp : address a w = p at *
  have eq : Carries a w c ↔ ∀ m : Memory, c.apply m = put p (size w) (a.x (rs2 w)) m := by
    unfold Carries stored
    rw [hp]
  rw [eq]
  constructor
  · intro h
    -- The value at a tells if a is written once memory can hold two bytes there.
    have sel : ∀ x, (base x = base c.addr ∧ c.mask.getLsbD (lane x) = true) ↔
        (x - p).toNat < size w := by
      intro x
      have zero_one : (0 : Byte) ≠ 1 := by decide
      have h0 := congrFun (h fun _ => 0) x
      have h1 := congrFun (h fun _ => 1) x
      unfold Command.apply put at h0 h1
      by_cases l : base x = base c.addr ∧ c.mask.getLsbD (lane x) = true <;>
        by_cases r : (x - p).toNat < size w
      · exact ⟨fun _ => r, fun _ => l⟩
      · rw [ite_eq_left l, ite_eq_right r] at h0 h1
        exact absurd (h0.symm.trans h1) zero_one
      · rw [ite_eq_right l, ite_eq_left r] at h0 h1
        exact absurd (h0.trans h1.symm) zero_one
      · exact ⟨fun h => absurd h l, fun h => absurd h r⟩
    have ad : base p = base c.addr := by
      refine ((sel p).mpr ?_).1
      rw [BitVec.sub_self]
      exact pos
    refine ⟨ad.symm, (mask_exact fit _).mp ?_, ?_⟩
    · intro i hi
      rw [← within le, ← sel, base_base p i hi, lane_base p i hi]
      exact ⟨fun m => ⟨ad, m⟩, fun m => m.2⟩
    · intro k hk
      have hl : lane p + k < 8 := by omega
      have hit := congrFun (h fun _ => 0) (p + BitVec.ofNat 64 k)
      have s := (sel (p + BitVec.ofNat 64 k)).mpr ((within le).mpr ⟨k, hk, rfl⟩)
      rw [put_hit _ _ _ le hk, Command.apply, ite_eq_left s, ← lane_add p k hl,
        lane_base p _ hl] at hit
      exact hit
  · rintro ⟨ad, mk, dat⟩ m
    have bits := (mask_exact fit _).mpr mk
    funext x
    unfold Command.apply put
    by_cases r : (x - p).toNat < size w
    · obtain ⟨k, hk, rfl⟩ := (within le).mp r
      have hl : lane p + k < 8 := by omega
      have e : (p + BitVec.ofNat 64 k - p).toNat = k := by
        rw [BitVec.add_comm, BitVec.add_sub_cancel, BitVec.toNat_ofNat]
        omega
      rw [ite_eq_left r, e, ← lane_add p k hl, base_base p _ hl, lane_base p _ hl,
        ite_eq_left ⟨ad.symm, (bits _ hl).mpr ⟨k, hk, lane_add p k hl⟩⟩]
      exact dat k hk
    · rw [ite_eq_right r]
      refine ite_eq_right fun l => r ?_
      have hl : lane x < 8 := Nat.mod_lt _ (by decide)
      rw [within le]
      have b := (bits _ hl).mp l.2
      rw [← l.1.trans ad, base_lane] at b
      exact b

/-! ## Consequences for an accepted report -/

/-- Selected lanes of mem_wdata hold the source bytes. -/
theorem Wrote.payload {p v : Word} {n : Nat} {r : Payload} (h : Wrote p n v r)
    (fit : lane p + n ≤ 8) (k : Nat) (hk : k < n) :
    byte r.mem_wdata (lane p + k) = byte v k :=
  h.data _ _ (by omega) hk (lane_add p k (by omega))

/-- The write fields of an accepted report, read as a command, have the
    effect of the store. This is a result. The reference does not read it. -/
theorem Effect.carries {old new : Arch} {w : Insn} {r : Report Payload}
    (h : Effect old new w r) (al : (address old w).toNat % size w = 0) :
    Carries old w ⟨r.payload.mem_addr, r.payload.mem_wmask, r.payload.mem_wdata⟩ := by
  have fit := fits (size_cases w) al
  refine (carries_exact al _).mpr ⟨?_, (mask_exact fit _).mp h.wrote.mask, h.wrote.payload fit⟩
  show base r.payload.mem_addr = _
  rw [h.wrote.addr]
  apply BitVec.eq_of_toNat_eq
  rw [base_toNat, base_toNat]
  omega

end SpinalLean.RVFI.Store

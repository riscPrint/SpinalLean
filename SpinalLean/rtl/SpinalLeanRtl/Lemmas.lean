import SpinalLeanRtl.Semantics
import SpinalLeanRtl.Attr

/-! Proved support for generated files. Nothing here is trusted. -/
namespace SpinalLean.Rtl

/-! ### Valuations built from a list of values -/

def envOf (vals : List Val) : Env := fun id w =>
  match vals[id]? with
  | some v => if h : v.1 = w then h ▸ v.2 else 0#w
  | none => 0#w

theorem envOf_eq {vals : List Val} {id w : Nat} {v : BitVec w} (h : vals[id]? = some ⟨w, v⟩) :
    envOf vals id w = v := by simp [envOf, h]

theorem cons_inj {n : String} {w : Nat} {a b : BitVec w} {l m : List (String × Val)}
    (h : (n, (⟨w, a⟩ : Val)) :: l = (n, ⟨w, b⟩) :: m) : a = b ∧ l = m := by
  simpa using h

/-- Every cell in a list holds. Generated files build it one cell at a time. -/
def AllHold (env : Env) : List Cell → Prop
  | [] => True
  | c :: cs => c.Holds env ∧ AllHold env cs

theorem AllHold.mem {env : Env} : {cs : List Cell} → AllHold env cs → ∀ c ∈ cs, c.Holds env
  | _ :: _, h, _, .head _ => h.1
  | _ :: _, h, _, .tail _ m => AllHold.mem h.2 _ m

/-! ### `$pmux` selects from a `case` statement are one-hot -/

/-- `s` can be active only if the case subject `x` is one of `ks`. -/
def Keyed {k : Nat} (x : BitVec k) (s : BitVec 1) (ks : List (BitVec k)) : Prop := s = 1#1 → x ∈ ks

theorem Keyed.of_eq {k : Nat} {x : BitVec k} {s t : BitVec 1} {ks} (e : s = t) (h : Keyed x t ks) :
    Keyed x s ks := e ▸ h

theorem flag_one {b : Bool} : Op.flag 1 b = 1#1 → b = true := by cases b <;> simp [Op.flag]

theorem keyed_eq {k : Nat} (x c : BitVec k) : Keyed x (Op.eq false 1 x c) [c] := by
  intro h
  have h := flag_one h
  have e : ∀ m, m = k → (Op.ext false m x == Op.ext false m c) = true → x = c := by
    intro m hm; subst hm; simp [Op.ext]
  simpa using e _ (Nat.max_self k) h

theorem append_ne_zero {m n : Nat} {a : BitVec m} {b : BitVec n} (h : a ++ b ≠ 0#(m + n)) :
    a ≠ 0#m ∨ b ≠ 0#n := by
  by_cases ha : a = 0#m
  · right; intro hb; apply h; subst ha; subst hb; simp
  · exact .inl ha

/-- Used for a `case` item with several labels: Yosys joins the comparisons with `$reduce_or`. -/
def KeyedAny {k n : Nat} (x : BitVec k) (s : BitVec n) (ks : List (BitVec k)) : Prop :=
  s ≠ 0#n → x ∈ ks

theorem Keyed.any {k : Nat} {x : BitVec k} {s : BitVec 1} {ks} (h : Keyed x s ks) :
    KeyedAny x s ks := by
  have e : ∀ s : BitVec 1, s ≠ 0#1 → s = 1#1 := by decide
  exact fun hs => h (e s hs)

theorem KeyedAny.cat {k m n : Nat} {x : BitVec k} {s : BitVec m} {t : BitVec n} {ks ls}
    (h : KeyedAny x s ks) (g : KeyedAny x t ls) : KeyedAny x (s ++ t) (ks ++ ls) := by
  intro hs
  cases append_ne_zero hs with
  | inl a => exact List.mem_append_left _ (h a)
  | inr a => exact List.mem_append_right _ (g a)

theorem KeyedAny.reduceOr {k n : Nat} {x : BitVec k} {s : BitVec n} {ks} (h : KeyedAny x s ks) :
    Keyed x (Op.reduceOr false 1 s) ks := by
  intro hs; exact h (by simpa using flag_one hs)

inductive KeyedList {k : Nat} (x : BitVec k) : List (BitVec 1) → List (List (BitVec k)) → Prop
  | nil : KeyedList x [] []
  | cons {s ks ss kss} : Keyed x s ks → KeyedList x ss kss → KeyedList x (s :: ss) (ks :: kss)

/-- No label appears in two arms. -/
def disjoint {k : Nat} : List (List (BitVec k)) → Bool
  | [] => true
  | ks :: rest => rest.all (fun ls => ks.all fun a => !ls.contains a) && disjoint rest

theorem KeyedList.active {k : Nat} {x : BitVec k} {ss kss} (h : KeyedList x ss kss) :
    ∀ s ∈ ss, s = 1#1 → ∃ ks ∈ kss, x ∈ ks := by
  induction h with
  | nil => simp
  | cons hk _ ih =>
    intro s hs e
    cases hs with
    | head => exact ⟨_, .head _, hk e⟩
    | tail _ m => obtain ⟨ks, a, b⟩ := ih s m e; exact ⟨ks, .tail _ a, b⟩

theorem oneHot_of_keys {k : Nat} {x : BitVec k} {ss kss} (h : KeyedList x ss kss)
    (d : disjoint kss = true) : Op.OneHot0 ss := by
  induction h with
  | nil => exact .nil
  | cons hk hl ih =>
    simp only [disjoint, Bool.and_eq_true] at d
    refine .cons ?_ (ih d.2)
    intro t ht ⟨e1, e2⟩
    obtain ⟨ls, a, b⟩ := hl.active t ht e2
    have := List.all_eq_true.mp (List.all_eq_true.mp d.1 ls a) x (hk e1)
    simp [b] at this

/-! ### Plain `BitVec` forms for cells whose widths agree -/

section
variable {w n : Nat} (a b : BitVec w) (s : Bool) (c : BitVec n)

@[rtl_norm] theorem ext_self : Op.ext s w a = a := by cases s <;> simp [Op.ext]
@[rtl_norm] theorem ext_max : Op.ext s (max w w) a = a.cast (Nat.max_self w).symm := by
  have : ∀ m (h : w = m), Op.ext s m a = a.cast h := by intro m h; subst h; simp [ext_self]
  exact this _ _
@[rtl_norm] theorem flag_self (p : Bool) : Op.flag 1 p = BitVec.ofBool p := by simp [Op.flag]

@[rtl_norm] theorem pos_self : Op.pos s w a = a := ext_self a s
@[rtl_norm] theorem not_self : Op.not s w a = ~~~a := by simp [Op.not, ext_self]
@[rtl_norm] theorem neg_self : Op.neg s w a = -a := by simp [Op.neg, ext_self]
@[rtl_norm] theorem and_self : Op.and s w a b = a &&& b := by simp [Op.and, ext_self]
@[rtl_norm] theorem or_self : Op.or s w a b = a ||| b := by simp [Op.or, ext_self]
@[rtl_norm] theorem xor_self : Op.xor s w a b = a ^^^ b := by simp [Op.xor, ext_self]
@[rtl_norm] theorem xnor_self : Op.xnor s w a b = ~~~(a ^^^ b) := by simp [Op.xnor, ext_self]
@[rtl_norm] theorem add_self : Op.add s w a b = a + b := by simp [Op.add, ext_self]
@[rtl_norm] theorem sub_self : Op.sub s w a b = a - b := by simp [Op.sub, ext_self]
@[rtl_norm] theorem eq_self : Op.eq s 1 a b = BitVec.ofBool (a == b) := by
  have : ∀ m (_ : m = w), (Op.ext s m a == Op.ext s m b) = (a == b) := by
    intro m h; subst h; simp [ext_self]
  simp [Op.eq, flag_self, this _ (Nat.max_self w)]
@[rtl_norm] theorem ne_self : Op.ne s 1 a b = BitVec.ofBool (a != b) := by
  have : ∀ m (_ : m = w), (Op.ext s m a != Op.ext s m b) = (a != b) := by
    intro m h; subst h; simp [ext_self]
  simp only [Op.ne, flag_self, this _ (Nat.max_self w)]
theorem less_max : Op.less s (Op.ext s (max w w) a) (Op.ext s (max w w) b) = Op.less s a b := by
  have : ∀ m (_ : m = w), Op.less s (Op.ext s m a) (Op.ext s m b) = Op.less s a b := by
    intro m h; subst h; simp [ext_self]
  exact this _ (Nat.max_self w)
@[rtl_norm] theorem lt_self : Op.lt s 1 a b = BitVec.ofBool (Op.less s a b) := by
  simp [Op.lt, flag_self, less_max]
@[rtl_norm] theorem le_self : Op.le s 1 a b = BitVec.ofBool (!Op.less s b a) := by
  simp [Op.le, flag_self, less_max]
@[rtl_norm] theorem gt_self : Op.gt s 1 a b = BitVec.ofBool (Op.less s b a) := by
  simp [Op.gt, flag_self, less_max]
@[rtl_norm] theorem ge_self : Op.ge s 1 a b = BitVec.ofBool (!Op.less s a b) := by
  simp [Op.ge, flag_self, less_max]
@[rtl_norm] theorem shl_self : Op.shl s w a c = a <<< c := by simp [Op.shl, ext_self]
@[rtl_norm] theorem shr_self : Op.shr s w a c = a >>> c := by
  have : ∀ m (_ : m = w), (Op.ext s m a >>> c).setWidth w = a >>> c := by
    intro m h; subst h; simp [ext_self]
  exact this _ (Nat.max_self w)
@[rtl_norm] theorem sshr_unsigned : Op.sshr false w a c = a >>> c := shr_self a false c
@[rtl_norm] theorem sshr_signed : Op.sshr true w a c = a.sshiftRight' c := by
  have : ∀ m (_ : m = w), ((Op.ext true m a).sshiftRight' c).setWidth w = a.sshiftRight' c := by
    intro m h; subst h; simp [ext_self]
  exact this _ (Nat.max_self w)
@[rtl_norm] theorem mux_one : Op.mux a b 1#1 = b := by simp [Op.mux]
@[rtl_norm] theorem mux_zero : Op.mux a b 0#1 = a := by simp [Op.mux]
@[rtl_norm] theorem reduceOr_one : Op.reduceOr s 1 a = BitVec.ofBool (a != 0#w) := flag_self _
@[rtl_norm] theorem reduceAnd_one : Op.reduceAnd s 1 a = BitVec.ofBool (a == BitVec.allOnes w) :=
  flag_self _
@[rtl_norm] theorem logicNot_one : Op.logicNot s 1 a = BitVec.ofBool (a == 0#w) := flag_self _
@[rtl_norm] theorem logicAnd_one : Op.logicAnd s 1 a c = BitVec.ofBool (a != 0#w && c != 0#n) :=
  flag_self _
@[rtl_norm] theorem logicOr_one : Op.logicOr s 1 a c = BitVec.ofBool (a != 0#w || c != 0#n) :=
  flag_self _
@[rtl_norm] theorem pmux_nil : Op.pmux a [] = a := rfl
@[rtl_norm] theorem pmux_cons (t : BitVec 1) (l) :
    Op.pmux a ((t, b) :: l) = Op.mux (Op.pmux a l) b t := rfl

/-- Verilog `{{m{a[k]}}, a[k:0]}`. Use it with `exact`; its widths are not in simp normal form. -/
theorem sign_extend_low (k m : Nat) :
    (a.extractLsb' k 1).replicate m ++ a.extractLsb' 0 (k + 1)
      = (a.setWidth (k + 1)).signExtend (1 * m + (k + 1)) := by
  ext j hj
  simp only [BitVec.getElem_append, BitVec.getElem_signExtend, BitVec.getElem_replicate,
    BitVec.getElem_extractLsb', BitVec.getElem_setWidth, BitVec.msb_setWidth]
  split
  · simp
  · simp [Nat.mod_one]
end

end SpinalLean.Rtl

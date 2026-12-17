import LoadMemory.Witness

/-! The named fault lets the report define memory. It accepts every
    changed bus response. The independent bytes reject the same run. -/
namespace SpinalLean.RVFI.Load.Witness
open _root_.SpinalLean.RVFI.Add (Word Insn Arch Request Payload Output)

/-- FAULT. The reference memory is read back from mem_rdata. -/
def observed (r : Payload) : Memory := fun a => byte r.mem_rdata (lane a)
def seed (e : Epoch) (r : Payload) : Epoch := { e with mem := observed r }

theorem lane_base (p : Word) (i : Nat) (hi : i < 8) : lane (base p + BitVec.ofNat 64 i) = i := by
  unfold lane
  rw [base_add p i hi]
  omega

/-- Any bus word is correct for the memory read back from it. -/
theorem bus_lanes (d p : Word) : bus (fun a => byte d (lane a)) p = d := by
  have same := gather_lanes (m := fun a => byte d (lane a)) (p := base p) (d := d) (o := 0) (n := 8)
    (fun k hk => by rw [lane_base p k hk, Nat.zero_add])
  apply BitVec.eq_of_toNat_eq
  rw [bus, ← same, BitVec.toNat_ofNat]
  have := d.isLt
  simp only [Nat.mul_zero, Nat.pow_zero, Nat.div_one]
  omega

def forged (e : Epoch) (tamper : Word → Word) : Epoch :=
  { e with mem := fun a => byte (tamper (bus e.mem (address e.boot e.word))) (lane a) }

/-- On one edge, a tampered response equals an honest one from forged memory. -/
theorem same_tick (e : Epoch) (tamper : Word → Word) (reset grant : Bool) (noise : Signals)
    (h : Core) (v : Env) (inv : reset = false → ∃ b, Inv (forged e tamper) h v b) :
    tick tamper noise h (Edge.drive ⟨e, reset, grant⟩ v) =
      tick id noise h (Edge.drive ⟨forged e tamper, reset, grant⟩ v) := by
  cases reset with
  | true => rfl
  | false =>
    obtain ⟨b, inv⟩ := inv rfl
    obtain ⟨arch, phase⟩ := h
    obtain ⟨taken, read⟩ := v
    cases phase with
    | idle => rfl
    | ask w => rfl
    | done => rfl
    | wait w =>
      obtain ⟨_, _, _, _, word, _, _, _, rd⟩ := inv
      dsimp only at rd word
      subst word
      rw [rd]
      cases grant with
      | false => rfl
      | true =>
        have eq : bus (forged e tamper).mem (address e.boot e.word) =
            tamper (bus e.mem (address e.boot e.word)) := bus_lanes _ _
        show (⟨_, _⟩ : Result Core) = ⟨⟨_, _⟩, ⟨_, _⟩⟩
        dsimp only [id]
        change _ = (⟨⟨⟨false, true, report arch e.word (bus (forged e tamper).mem
          (address e.boot e.word)) noise.report.payload⟩, none⟩,
          ⟨retire arch e.word (bus (forged e tamper).mem (address e.boot e.word)), .done⟩⟩ :
          Result Core)
        rw [eq]
        rfl

variable (e : Epoch) (tamper : Word → Word) (held n : Nat) (other : Nat → Bool) (power : Core)
  (noise : Nat → Signals)

def faulty := simulate tamper (plan e held n other) power noise
def honest := simulate id (plan (forged e tamper) held n other) power noise

theorem honest_inv (t : Nat) (act : decide (t ≤ held) = false) :
    let x := states id (plan (forged e tamper) held n other) power noise t
    ∃ b, Inv (forged e tamper) x.1 x.2 b := by
  cases t with
  | zero => cases act
  | succ t =>
    have inv := (invariant (honest e tamper held n other power noise) t).2
    have env : envAt _ (honest e tamper held n other power noise).output (t+1) = _ :=
      states_env id (plan (forged e tamper) held n other) power noise (t+1)
    rw [env] at inv
    exact ⟨_, inv⟩

/-- The whole faulty run is an honest run on the forged memory. -/
theorem same_states (t : Nat) :
    states tamper (plan e held n other) power noise t =
      states id (plan (forged e tamper) held n other) power noise t := by
  induction t with
  | zero => rfl
  | succ t ih =>
    have tk := same_tick e tamper _ (((plan e held n other).edge t).grant) (noise t) _ _
      (honest_inv e tamper held n other power noise t)
    rw [states, ih]
    exact congrArg (fun y : Result Core => (y.next, Edge.nextEnv ((plan e held n other).edge t)
      (states id (plan (forged e tamper) held n other) power noise t).2 y.output)) tk

theorem same_run :
    (faulty e tamper held n other power noise).state =
      (honest e tamper held n other power noise).state ∧
    (faulty e tamper held n other power noise).output =
      (honest e tamper held n other power noise).output := by
  constructor
  · funext t
    exact congrArg Prod.fst (same_states e tamper held n other power noise t)
  · funext t
    have tk := same_tick e tamper _ (((plan e held n other).edge t).grant) (noise t) _ _
      (honest_inv e tamper held n other power noise t)
    show (tick tamper _ (states tamper _ power noise t).1 (Edge.drive _ _)).output = _
    rw [same_states e tamper held n other power noise t]
    exact congrArg Result.output tk

/-- The load on the faulty run reports the tampered response. -/
theorem faulty_event :
    let o := (faulty e tamper held n other power noise).output (held+3+n)
    o.valid = true ∧ o.report.payload.mem_rdata = tamper (bus e.mem (address e.boot e.word)) ∧
    seed e o.report.payload = forged e tamper := by
  have h := reachable (forged e tamper) held n other power noise
  have out := congrFun (same_run e tamper held n other power noise).2 (held+3+n)
  have data := h.2.2.2.1.trans (bus_lanes _ _)
  dsimp only
  rw [out]
  refine ⟨h.2.2.1, data, ?_⟩
  unfold seed forged observed
  change ((honest e tamper held n other power noise).output (held+3+n)).report.payload.mem_rdata = _
    at data
  rw [data]

/-- FAULT ESCAPES when the report seeds memory. Every edge of the faulty
    run matches, for any tampering of the response. -/
theorem seeded_accepts :
    let r := faulty e tamper held n other power noise
    let e' := seed e (r.output (held+3+n)).report.payload
    ∃ r' : Run good (plan e' held n other), r'.state = r.state ∧ r'.output = r.output ∧
      Matches r' (reference (plan e' held n other) r.output) := by
  dsimp only
  rw [(faulty_event e tamper held n other power noise).2.2]
  have same := same_run e tamper held n other power noise
  refine ⟨honest e tamper held n other power noise, same.1.symm, same.2.symm, ?_⟩
  rw [same.2]
  exact safe _

/-- FAULT CAUGHT with independent memory. If tampering changes a loaded
    byte then no reference matches the faulty run. -/
theorem memory_rejects (k : Nat) (hk : k < size e.word)
    (diff : byte (tamper (bus e.mem (address e.boot e.word))) (lane (address e.boot e.word) + k) ≠
      e.mem (address e.boot e.word + BitVec.ofNat 64 k)) (ref : Nat → Boundary) :
    ¬ Matches (faulty e tamper held n other power noise) ref := by
  intro h
  have ev := faulty_event e tamper held n other power noise
  have eff := (h.event (held+3+n) (decide_eq_false (by omega)) ev.1).2
  have b := eff.read.payload (fits (size_cases _) e.natural) k hk
  rw [ev.2.1] at b
  exact diff b

end SpinalLean.RVFI.Load.Witness

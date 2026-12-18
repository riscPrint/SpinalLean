import SpinalLeanRiscv.P5a

/-!
# P5tEnable: statements about the compiled state-enable helpers of one Lean version

This file runs unchanged on Lean 4.29.0 and on Lean 4.36.0, each with its own P5a project. Each run
proves statements about the members of the mutual block `check_stateen_bit._mutual` that this Lean
version compiled. The report must be the same on both versions, except the axiom and support lines.

* The mask of `check_stateen_bit` for every privilege, as a sequence of calls in the free monad.
* The register reads of `get_mstateen`, `get_hstateen` and `get_sstateen`, including the
  accessibility checks, and the legalized value of `mstateen0` from `read_mstateen0`.
* The result of the sequential interpreter for every privilege, every register index and every state.
  A missing register gives `Unreachable`. A read does not change the state.
* Kernel-checked inequalities that reject faulty variants. The listed fault omits the `hstateen` mask
  for `VirtualUser`. A control shows that the rejection comes from that mask.

`Enable.lean` relates the two compiled terms of the mutual block.
-/

open Lean Elab
open LeanRV64D LeanRV64D.Functions Sail.ArchSem SpinalLean.Riscv

set_option maxRecDepth 100000
set_option Elab.async false
set_option autoImplicit false

noncomputable section

namespace SpinalLean.Add.Enable

/-! ## The mask of `check_stateen_bit` in the free monad -/

/-- The selected bit of a mask, as `check_stateen_bit` tests it. -/
def stateenBit (mask : BitVec 64) (b : stateen_bit) : Bool :=
  Sail.BitVec.access mask (stateen_bit_index_forwards b) == 1#1

/-- The mask for each privilege. Machine uses all ones. The others combine `mstateen`, `hstateen` (only
the two virtual privileges) and `sstateen` (only the two user privileges), in this call order. -/
def stateenMask (p : Privilege) (r : Nat) : SailM (BitVec 64) := match p with
  | .Machine => pure (ones (n := 64))
  | .Supervisor => get_mstateen r
  | .User => get_mstateen r >>= fun m => get_sstateen r >>= fun s => pure (m &&& s)
  | .VirtualSupervisor => get_mstateen r >>= fun m => get_hstateen r >>= fun h => pure (m &&& h)
  | .VirtualUser =>
    get_mstateen r >>= fun m => get_hstateen r >>= fun h => get_sstateen r >>= fun s => pure (m &&& (h &&& s))

theorem check_stateen_bit_reads (p : Privilege) (b : stateen_bit) (r : Nat) :
    check_stateen_bit p b r = stateenMask p r >>= fun mask => pure (stateenBit mask b) := by
  rw [check_stateen_bit.eq_def]
  cases p <;> first | rfl | (simp only [bind_assoc, pure_bind]; rfl)

/-! ## The configuration constants that the helpers test -/

theorem hart_supports :
    hartSupports .Ext_Zicsr = true ∧ hartSupports .Ext_S = true ∧ hartSupports .Ext_H = true ∧
    hartSupports .Ext_Sv32 = false ∧ hartSupports .Ext_Sv39 = true ∧
    hartSupports .Ext_Smstateen = true ∧ hartSupports .Ext_Ssstateen = true := by
  refine ⟨?_, ?_, ?_, ?_, ?_, ?_, ?_⟩ <;> (unfold hartSupports; rfl)

/-! ## The register reads of the three getters -/

def mstateenRead : Nat → SailM (BitVec 64)
  | 0 => read_mstateen0 ()
  | 1 => readReg Register.mstateen1
  | 2 => readReg Register.mstateen2
  | _ => readReg Register.mstateen3

def hstateenRead : Nat → SailM (BitVec 64)
  | 0 => readReg Register.hstateen0
  | 1 => readReg Register.hstateen1
  | 2 => readReg Register.hstateen2
  | _ => readReg Register.hstateen3

def sstateenRead : Nat → SailM (BitVec 32)
  | 0 => readReg Register.sstateen0
  | 1 => readReg Register.sstateen1
  | 2 => readReg Register.sstateen2
  | _ => readReg Register.sstateen3

/-- `mstateen` is always accessible on this hart: `get_mstateen` reads the register directly. -/
theorem get_mstateen_reads (r : Nat) : get_mstateen r = mstateenRead r := by
  rw [get_mstateen.eq_def]
  unfold is_mstateen_accessible
  rw [hart_supports.2.2.2.2.2.1]
  rcases r with _ | _ | _ | r <;> rfl

theorem get_hstateen_reads (r : Nat) : get_hstateen r =
    is_hstateen_accessible () >>= fun a =>
      if a then hstateenRead r else pure (ones (n := 64)) := by
  rw [get_hstateen.eq_def]
  congr 1
  funext a
  cases a <;> rcases r with _ | _ | _ | r <;> rfl

theorem get_sstateen_reads (r : Nat) : get_sstateen r =
    is_sstateen_accessible () >>= fun a =>
      if a then sstateenRead r >>= fun v => pure (0xFFFFFFFF#32 +++ v)
      else pure (ones (n := 64)) := by
  rw [get_sstateen.eq_def]
  first
  | (rw [bind_assoc]; congr 1; funext a; cases a <;> rcases r with _ | _ | _ | r <;> rfl)
  | (congr 1; funext a; cases a <;> rcases r with _ | _ | _ | r <;> rfl)

/-! ## The sequential interpreter -/

theorem run_readReg (r : Register) (s : State) :
    Riscv.run (readReg r) s = match s.regs.get? r with
      | some v => .ok v s
      | none => .error .Unreachable s := by
  cases h : s.regs.get? r <;>
    simp only [Riscv.run, readReg, PreSail.readReg, interpretSailEffects, FreeM.liftM, interpretInstructionEffect,
      EStateM.run, bind, EStateM.bind, get, getThe, MonadStateOf.get, EStateM.get, h] <;> rfl

/-- The interpreter result of a read that gives `o`: a missing value gives `Unreachable`. -/
def ofOption {α : Type} (o : Option α) (s : State) : EStateM.Result (Sail.Error exception) State α :=
  match o with
  | some v => .ok v s
  | none => .error .Unreachable s

theorem run_bind_ofOption {α β : Type} {x : SailM α} {s : State} {o : Option α} (h : Riscv.run x s = ofOption o s)
    (f : α → SailM β) : Riscv.run (x >>= f) s = match (generalizing := false) o with
      | some v => Riscv.run (f v) s
      | none => .error .Unreachable s := by
  rw [run_bind, h]; cases o <;> rfl

theorem run_andM (x y : SailM Bool) (s : State) : Riscv.run (x <&&> y) s = match Riscv.run x s with
    | .ok true s' => Riscv.run y s'
    | .ok false s' => .ok false s'
    | .error e s' => .error e s' := by
  show Riscv.run (andM x y) s = _
  unfold andM
  rw [run_bind]
  cases Riscv.run x s with
  | ok b s' => cases b <;> rfl
  | error e s' => rfl

theorem run_orM (x y : SailM Bool) (s : State) : Riscv.run (x <||> y) s = match Riscv.run x s with
    | .ok true s' => .ok true s'
    | .ok false s' => Riscv.run y s'
    | .error e s' => .error e s' := by
  show Riscv.run (orM x y) s = _
  unfold orM
  rw [run_bind]
  cases Riscv.run x s with
  | ok b s' => cases b <;> rfl
  | error e s' => rfl

/-- The `misa` bits that enable the hypervisor and supervisor state-enable registers. -/
def misaHypervisor (m : BitVec 64) : Bool :=
  _get_Misa_H m == 1#1 && (_get_Misa_I m == 1#1 && _get_Misa_S m == 1#1)

def misaSupervisor (m : BitVec 64) : Bool := _get_Misa_S m == 1#1

theorem run_currentlyEnabled_Zicsr (s : State) : Riscv.run (currentlyEnabled .Ext_Zicsr) s = .ok true s := by
  rw [currentlyEnabled.eq_def]; try dsimp only; rw [hart_supports.1]; rfl

theorem ofOption_map_some {α β : Type} (f : α → β) (m : α) (s : State) :
    ofOption ((some m).map f) s = .ok (f m) s := rfl

theorem run_currentlyEnabled_S (s : State) :
    Riscv.run (currentlyEnabled .Ext_S) s = ofOption ((s.regs.get? Register.misa).map misaSupervisor) s := by
  rw [currentlyEnabled.eq_def]; try dsimp only
  rw [run_andM, hart_supports.2.1, run_pure]; try dsimp only
  rw [run_bind, run_readReg]
  cases s.regs.get? Register.misa with
  | none => rfl
  | some m =>
    rw [ofOption_map_some]; try dsimp only
    rw [run_andM, run_pure]; try dsimp only
    cases hS : _get_Misa_S m == 1#1
    · simp only [misaSupervisor, hS]
    · simp only [misaSupervisor, hS]; exact run_currentlyEnabled_Zicsr s

theorem run_currentlyEnabled_Smstateen (s : State) : Riscv.run (currentlyEnabled .Ext_Smstateen) s = .ok true s := by
  rw [currentlyEnabled.eq_def]; try dsimp only
  rw [run_andM, hart_supports.2.2.2.2.2.1, run_pure]; exact run_currentlyEnabled_Zicsr s

theorem run_currentlyEnabled_Sv32 (s : State) : Riscv.run (currentlyEnabled .Ext_Sv32) s = .ok false s := by
  rw [currentlyEnabled.eq_def]; try dsimp only
  rw [run_andM, hart_supports.2.2.2.1, run_pure]

theorem run_currentlyEnabled_Sv39 (s : State) :
    Riscv.run (currentlyEnabled .Ext_Sv39) s = Riscv.run (currentlyEnabled .Ext_S) s := by
  conv => lhs; rw [currentlyEnabled.eq_def]
  try dsimp only
  rw [run_andM, hart_supports.2.2.2.2.1, run_pure]

theorem run_currentlyEnabled_H (s : State) :
    Riscv.run (currentlyEnabled .Ext_H) s = ofOption ((s.regs.get? Register.misa).map misaHypervisor) s := by
  rw [currentlyEnabled.eq_def]; try dsimp only
  rw [run_andM, hart_supports.2.2.1, run_pure]; try dsimp only
  rw [run_bind, run_readReg]
  cases hm : s.regs.get? Register.misa with
  | none => rfl
  | some m =>
    rw [ofOption_map_some]; try dsimp only
    rw [run_andM, run_pure]; try dsimp only
    cases hH : _get_Misa_H m == 1#1
    · simp only [misaHypervisor, hH, Bool.false_and]
    · try dsimp only
      rw [run_bind, run_readReg, hm]; try dsimp only
      rw [run_andM, run_pure]; try dsimp only
      cases hI : _get_Misa_I m == 1#1
      · simp only [misaHypervisor, hH, hI, Bool.false_and, Bool.and_false]
      · try dsimp only
        rw [run_andM, run_currentlyEnabled_S, hm, ofOption_map_some]
        cases hS : misaSupervisor m
        · simp only [misaHypervisor, hH, hI, show (_get_Misa_S m == 1#1) = false from hS, Bool.and_false]
        · try dsimp only
          rw [run_orM, run_currentlyEnabled_Sv32]; try dsimp only
          rw [run_currentlyEnabled_Sv39, run_currentlyEnabled_S, hm, ofOption_map_some, hS]
          simp only [misaHypervisor, hH, hI, show (_get_Misa_S m == 1#1) = true from hS, Bool.and_self]

theorem run_is_hstateen_accessible (s : State) :
    Riscv.run (is_hstateen_accessible ()) s = ofOption ((s.regs.get? Register.misa).map misaHypervisor) s := by
  rw [is_hstateen_accessible.eq_def]; try dsimp only
  rw [run_andM, run_currentlyEnabled_H]
  cases s.regs.get? Register.misa with
  | none => rfl
  | some m =>
    rw [ofOption_map_some]; try dsimp only
    cases misaHypervisor m
    · rfl
    · try dsimp only
      rw [run_orM, run_currentlyEnabled_Smstateen]

theorem run_is_sstateen_accessible (s : State) :
    Riscv.run (is_sstateen_accessible ()) s = ofOption ((s.regs.get? Register.misa).map misaSupervisor) s := by
  rw [is_sstateen_accessible.eq_def]; try dsimp only
  rw [run_andM, run_currentlyEnabled_S]
  cases s.regs.get? Register.misa with
  | none => rfl
  | some m =>
    rw [ofOption_map_some]; try dsimp only
    cases misaSupervisor m
    · rfl
    · try dsimp only
      rw [run_orM, run_currentlyEnabled_Smstateen]

/-! ## The legalized value of `mstateen0` -/

theorem hart_supports_legalize :
    hartSupports .Ext_Sdtrig = true ∧ hartSupports .Ext_Ssqosid = true ∧ hartSupports .Ext_Zfinx = false ∧
    delegh_csrs_are_defined = true := by
  refine ⟨?_, ?_, ?_, ?_⟩ <;> first | decide | (unfold hartSupports; rfl)

theorem run_currentlyEnabled_Sdtrig (s : State) : Riscv.run (currentlyEnabled .Ext_Sdtrig) s = .ok true s := by
  rw [currentlyEnabled.eq_def]; try dsimp only
  rw [hart_supports_legalize.1]; rfl

theorem run_currentlyEnabled_Ssqosid (s : State) : Riscv.run (currentlyEnabled .Ext_Ssqosid) s = .ok true s := by
  rw [currentlyEnabled.eq_def]; try dsimp only
  rw [run_andM, hart_supports_legalize.2.1, run_pure]; exact run_currentlyEnabled_Zicsr s

/-- The value of `legalize_mstateen0 m v` for `misa = a`. S enables ENVCFG. H enables P1P13 only for
`xlen = 32`. Sdtrig and Ssqosid are always enabled. This hart does not support Zfinx. -/
def legalMstateen0 (a m v : BitVec 64) : BitVec 64 :=
  let v := Mk_Mstateen0 v
  _update_Mstateen0_C
    (_update_Mstateen0_FCSR
      (_update_Mstateen0_SRMCFG
        (_update_Mstateen0_P1P13
          (_update_Mstateen0_CONTEXT
            (_update_Mstateen0_ENVCFG
              (_update_Mstateen0_SE0 m (legalize_csr_bit mstateen0_se0 true (_get_Mstateen0_SE0 v)))
              (legalize_csr_bit mstateen0_envcfg (misaSupervisor a) (_get_Mstateen0_ENVCFG v)))
            (legalize_csr_bit mstateen0_context (true && (sdtrig_has_scontext || sdtrig_has_hcontext))
              (_get_Mstateen0_CONTEXT v)))
          (legalize_csr_bit mstateen0_p1p13 (delegh_csrs_are_defined && (misaHypervisor a && Functions.xlen == 32))
            (_get_Mstateen0_P1P13 v)))
        (legalize_csr_bit mstateen0_srmcfg true (_get_Mstateen0_SRMCFG v)))
      (legalize_csr_bit mstateen0_fcsr false (_get_Mstateen0_FCSR v)))
    (legalize_csr_bit mstateen0_c true (_get_Mstateen0_C v))

theorem run_legalize_mstateen0 (m v : BitVec 64) (s : State) :
    Riscv.run (legalize_mstateen0 m v) s = ofOption ((s.regs.get? Register.misa).map fun a => legalMstateen0 a m v) s := by
  rw [legalize_mstateen0.eq_def]
  cases hm : s.regs.get? Register.misa with
  | none =>
    simp only [run_bind, run_currentlyEnabled_S, hm]; rfl
  | some a =>
    simp only [run_bind, run_andM, run_pure, run_currentlyEnabled_S, run_currentlyEnabled_H, run_currentlyEnabled_Sdtrig,
      run_currentlyEnabled_Ssqosid, hm, ofOption_map_some, hart_supports_legalize]
    rfl

/-! ## Every privilege, every register index, every state -/

/-- The value of `get_mstateen` for each index. Index 0 reads `mstateen0` twice and legalizes it with `misa`. -/
def mstateenValue (s : State) : Nat → Option (BitVec 64)
  | 0 => (s.regs.get? Register.mstateen0).bind fun m => (s.regs.get? Register.misa).map fun a => legalMstateen0 a m m
  | 1 => s.regs.get? Register.mstateen1
  | 2 => s.regs.get? Register.mstateen2
  | _ => s.regs.get? Register.mstateen3

def hstateenValue (s : State) : Nat → Option (BitVec 64)
  | 0 => s.regs.get? Register.hstateen0
  | 1 => s.regs.get? Register.hstateen1
  | 2 => s.regs.get? Register.hstateen2
  | _ => s.regs.get? Register.hstateen3

def sstateenValue (s : State) : Nat → Option (BitVec 32)
  | 0 => s.regs.get? Register.sstateen0
  | 1 => s.regs.get? Register.sstateen1
  | 2 => s.regs.get? Register.sstateen2
  | _ => s.regs.get? Register.sstateen3

/-- The `hstateen` mask: all ones unless `misa` enables H, I and S. `none` is a missing register. -/
def hMask (s : State) (r : Nat) : Option (BitVec 64) :=
  (s.regs.get? Register.misa).bind fun m => if misaHypervisor m then hstateenValue s r else some (ones (n := 64))

/-- The `sstateen` mask: the upper half is ones, the lower half is `sstateenN` if `misa` enables S. -/
def sMask (s : State) (r : Nat) : Option (BitVec 64) :=
  (s.regs.get? Register.misa).bind fun m =>
    if misaSupervisor m then (sstateenValue s r).map (0xFFFFFFFF#32 +++ ·) else some (ones (n := 64))

/-- The mask of `check_stateen_bit` for an index from 1 to 3. `none` means that a register is missing. -/
def maskValue (s : State) (p : Privilege) (r : Nat) : Option (BitVec 64) := match p with
  | .Machine => some (ones (n := 64))
  | .Supervisor => mstateenValue s r
  | .User => (mstateenValue s r).bind fun m => (sMask s r).map fun v => m &&& v
  | .VirtualSupervisor => (mstateenValue s r).bind fun m => (hMask s r).map fun h => m &&& h
  | .VirtualUser =>
    (mstateenValue s r).bind fun m => (hMask s r).bind fun h => (sMask s r).map fun v => m &&& (h &&& v)

theorem run_readReg_ofOption (r : Register) (s : State) :
    Riscv.run (readReg r) s = ofOption (s.regs.get? r) s := by
  rw [run_readReg]; cases s.regs.get? r <;> rfl

theorem run_readReg_map {β : Type} (r : Register) (f : RegisterType r → β) (s : State) :
    Riscv.run (readReg r >>= fun v => pure (f v)) s = ofOption ((s.regs.get? r).map f) s := by
  rw [run_bind, run_readReg]; cases s.regs.get? r <;> rfl

theorem run_get_mstateen (s : State) (r : Nat) :
    Riscv.run (get_mstateen r) s = ofOption (mstateenValue s r) s := by
  rw [get_mstateen_reads]
  rcases r with _ | _ | _ | r
  · rw [mstateenRead, read_mstateen0.eq_def]; try dsimp only
    rw [run_bind, run_readReg]
    cases h0 : s.regs.get? Register.mstateen0 with
    | none => rw [mstateenValue, h0]; rfl
    | some m =>
      try dsimp only
      rw [run_bind, run_readReg, h0]; try dsimp only
      rw [run_legalize_mstateen0, mstateenValue, h0]; rfl
  all_goals exact run_readReg_ofOption _ _

theorem run_get_hstateen (s : State) (r : Nat) :
    Riscv.run (get_hstateen r) s = ofOption (hMask s r) s := by
  rw [get_hstateen_reads, run_bind, run_is_hstateen_accessible, hMask]
  cases s.regs.get? Register.misa with
  | none => rfl
  | some m =>
    rw [ofOption_map_some]; try dsimp only
    show _ = ofOption (if misaHypervisor m then hstateenValue s r else some (ones (n := 64))) s
    cases misaHypervisor m
    · rfl
    · show Riscv.run (hstateenRead r) s = ofOption (hstateenValue s r) s
      rcases r with _ | _ | _ | r <;> exact run_readReg_ofOption _ _

theorem run_get_sstateen (s : State) (r : Nat) :
    Riscv.run (get_sstateen r) s = ofOption (sMask s r) s := by
  rw [get_sstateen_reads, run_bind, run_is_sstateen_accessible, sMask]
  cases s.regs.get? Register.misa with
  | none => rfl
  | some m =>
    rw [ofOption_map_some]; try dsimp only
    show _ = ofOption (if misaSupervisor m then (sstateenValue s r).map (0xFFFFFFFF#32 +++ ·)
      else some (ones (n := 64))) s
    cases misaSupervisor m
    · rfl
    · show Riscv.run (sstateenRead r >>= fun v => pure (0xFFFFFFFF#32 +++ v)) s =
        ofOption ((sstateenValue s r).map (0xFFFFFFFF#32 +++ ·)) s
      rcases r with _ | _ | _ | r <;> exact run_readReg_map _ _ _

/-- For every privilege, register index and state: a missing register gives `Unreachable`, otherwise the
result is the selected bit of the mask. A read does not change the state. -/
theorem check_stateen_bit_run (p : Privilege) (b : stateen_bit) (r : Nat) (s : State) :
    Riscv.run (check_stateen_bit p b r) s = ofOption ((maskValue s p r).map fun m => stateenBit m b) s := by
  rw [check_stateen_bit_reads]
  cases p with
  | Machine => rfl
  | Supervisor =>
    rw [stateenMask, run_bind_ofOption (run_get_mstateen s r), maskValue]
    cases mstateenValue s r <;> rfl
  | User =>
    rw [stateenMask, bind_assoc, run_bind_ofOption (run_get_mstateen s r), maskValue]
    cases mstateenValue s r with
    | none => rfl
    | some m =>
      try dsimp only
      rw [bind_assoc, run_bind_ofOption (run_get_sstateen s r)]
      cases sMask s r <;> rfl
  | VirtualSupervisor =>
    rw [stateenMask, bind_assoc, run_bind_ofOption (run_get_mstateen s r), maskValue]
    cases mstateenValue s r with
    | none => rfl
    | some m =>
      try dsimp only
      rw [bind_assoc, run_bind_ofOption (run_get_hstateen s r)]
      cases hMask s r <;> rfl
  | VirtualUser =>
    rw [stateenMask, bind_assoc, run_bind_ofOption (run_get_mstateen s r), maskValue]
    cases mstateenValue s r with
    | none => rfl
    | some m =>
      try dsimp only
      rw [bind_assoc, run_bind_ofOption (run_get_hstateen s r)]
      cases hMask s r with
      | none => rfl
      | some h =>
        try dsimp only
        rw [bind_assoc, run_bind_ofOption (run_get_sstateen s r)]
        cases sMask s r <;> rfl

/-- Index 0: every privilege except Machine reads `mstateen0` first. A missing `mstateen0` gives `Unreachable`. -/
theorem check_stateen_bit_mstateen0_missing (p : Privilege) (b : stateen_bit) (s : State)
    (hp : p ≠ .Machine) (h : s.regs.get? Register.mstateen0 = none) :
    Riscv.run (check_stateen_bit p b 0) s = .error .Unreachable s := by
  have h0 : Riscv.run (get_mstateen 0) s = .error .Unreachable s := by
    rw [get_mstateen_reads, mstateenRead, read_mstateen0.eq_def]
    try dsimp only
    rw [run_bind, run_readReg, h]
  rw [check_stateen_bit_reads]
  cases p
  case Machine => exact absurd rfl hp
  all_goals (rw [stateenMask]; (try rw [bind_assoc]); rw [run_bind, h0])

/-! ## Faults

Each fault changes one part of `check_stateen_bit`. A kernel-checked inequality rejects it. Each state
below has every register that the computation reads, unless the state tests a missing register. -/

/-- The all-ones mask of 32 bits for an `sstateen` register. -/
def ones32 : BitVec 32 := ones (n := 32)

/-- `misa` with the H, I and S bits set: H is enabled. -/
def misaHIS : BitVec 64 := 0x40180#64

/-- `misa` with the I and S bits set and the H bit clear: H is disabled. -/
def misaIS : BitVec 64 := 0x40100#64

theorem misaHIS_values : misaHypervisor misaHIS = true ∧ misaSupervisor misaHIS = true := ⟨rfl, rfl⟩

theorem misaIS_values : misaHypervisor misaIS = false ∧ misaSupervisor misaIS = true := ⟨rfl, rfl⟩

/-- A register file with index 1 of each state-enable register. -/
def stateenState (misa mstateen hstateen : BitVec 64) (sstateen : BitVec 32) : State :=
  { regs := ((((∅ : Std.ExtDHashMap Register RegisterType).insert Register.misa misa).insert
      Register.mstateen1 mstateen).insert Register.hstateen1 hstateen).insert Register.sstateen1 sstateen
    mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] }

/-- The same register file without `hstateen1`. -/
def noHstateenState (misa mstateen : BitVec 64) (sstateen : BitVec 32) : State :=
  { regs := (((∅ : Std.ExtDHashMap Register RegisterType).insert Register.misa misa).insert
      Register.mstateen1 mstateen).insert Register.sstateen1 sstateen
    mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] }

/-- A register file with no register. -/
def emptyState : State :=
  { regs := ∅, mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] }

private theorem stateen_misa {a m h : BitVec 64} {v : BitVec 32} :
    (stateenState a m h v).regs.get? Register.misa = some a := by
  simp [stateenState, Std.ExtDHashMap.get?_insert]
private theorem stateen_mstateen1 {a m h : BitVec 64} {v : BitVec 32} :
    (stateenState a m h v).regs.get? Register.mstateen1 = some m := by
  simp [stateenState, Std.ExtDHashMap.get?_insert]
private theorem stateen_hstateen1 {a m h : BitVec 64} {v : BitVec 32} :
    (stateenState a m h v).regs.get? Register.hstateen1 = some h := by
  simp [stateenState, Std.ExtDHashMap.get?_insert]
private theorem stateen_sstateen1 {a m h : BitVec 64} {v : BitVec 32} :
    (stateenState a m h v).regs.get? Register.sstateen1 = some v := by
  simp [stateenState]
private theorem noH_misa {a m : BitVec 64} {v : BitVec 32} :
    (noHstateenState a m v).regs.get? Register.misa = some a := by
  simp [noHstateenState, Std.ExtDHashMap.get?_insert]
private theorem noH_mstateen1 {a m : BitVec 64} {v : BitVec 32} :
    (noHstateenState a m v).regs.get? Register.mstateen1 = some m := by
  simp [noHstateenState, Std.ExtDHashMap.get?_insert]
private theorem noH_hstateen1 {a m : BitVec 64} {v : BitVec 32} :
    (noHstateenState a m v).regs.get? Register.hstateen1 = none := by
  simp [noHstateenState, Std.ExtDHashMap.get?_insert]
private theorem noH_sstateen1 {a m : BitVec 64} {v : BitVec 32} :
    (noHstateenState a m v).regs.get? Register.sstateen1 = some v := by
  simp [noHstateenState]
private theorem empty_mstateen1 : emptyState.regs.get? Register.mstateen1 = none := by
  simp [emptyState]

/-- The model result for index 1 in a register file of `stateenState`. -/
theorem check_stateen_bit_stateenState (p : Privilege) (b : stateen_bit) (a m h : BitVec 64) (v : BitVec 32) :
    Riscv.run (check_stateen_bit p b 1) (stateenState a m h v) =
      ofOption ((maskValue (stateenState a m h v) p 1).map fun x => stateenBit x b) (stateenState a m h v) :=
  check_stateen_bit_run p b 1 _

/-- Fault (the listed fault): `VirtualUser` omits the `hstateen` mask and uses only `mstateen` and `sstateen`. -/
def faultGuestUserNoHMask (p : Privilege) (b : stateen_bit) (r : Nat) : SailM Bool := match p with
  | .VirtualUser => get_mstateen r >>= fun m => get_sstateen r >>= fun v => pure (stateenBit (m &&& v) b)
  | _ => check_stateen_bit p b r

/-- The fault for `VirtualUser`, for every register index from 1 to 3 and every state. The model has the
additional factor `hMask`, which `check_stateen_bit_run` shows. -/
theorem faultGuestUserNoHMask_run (b : stateen_bit) (r : Nat) (s : State) :
    Riscv.run (faultGuestUserNoHMask .VirtualUser b r) s =
      ofOption (((mstateenValue s r).bind fun m => (sMask s r).map fun v => m &&& v).map fun x => stateenBit x b) s := by
  show Riscv.run (get_mstateen r >>= _) s = _
  rw [run_bind_ofOption (run_get_mstateen s r)]
  cases mstateenValue s r with
  | none => rfl
  | some m =>
    try dsimp only
    rw [run_bind_ofOption (run_get_sstateen s r)]
    cases sMask s r <;> rfl

/-- H enabled, `hstateen1` with bit 63 (SE) clear, all other bits set: the model denies the access. -/
theorem guest_user_hstateen_clear :
    Riscv.run (check_stateen_bit .VirtualUser .STATEEN_SE 1) (stateenState misaHIS (ones (n := 64)) 0 ones32) =
      .ok false (stateenState misaHIS (ones (n := 64)) 0 ones32) := by
  rw [check_stateen_bit_stateenState]
  simp only [maskValue, mstateenValue, hMask, sMask, hstateenValue, sstateenValue, stateen_misa, stateen_mstateen1,
    stateen_hstateen1, stateen_sstateen1, misaHIS_values, Option.bind_some, Option.map_some, ↓reduceIte]
  rfl

/-- The fault allows the same access. -/
theorem guest_user_hstateen_clear_fault :
    Riscv.run (faultGuestUserNoHMask .VirtualUser .STATEEN_SE 1) (stateenState misaHIS (ones (n := 64)) 0 ones32) =
      .ok true (stateenState misaHIS (ones (n := 64)) 0 ones32) := by
  rw [faultGuestUserNoHMask_run _ _ _]
  simp only [mstateenValue, sMask, sstateenValue, stateen_misa, stateen_mstateen1, stateen_sstateen1, misaHIS_values,
    Option.bind_some, Option.map_some, ↓reduceIte]
  rfl

/-- Control: the same register file with bit 63 of `hstateen1` set. The model allows the access, as the fault does. -/
theorem guest_user_hstateen_set :
    Riscv.run (check_stateen_bit .VirtualUser .STATEEN_SE 1)
        (stateenState misaHIS (ones (n := 64)) 0x8000000000000000#64 ones32) =
      .ok true (stateenState misaHIS (ones (n := 64)) 0x8000000000000000#64 ones32) ∧
    Riscv.run (faultGuestUserNoHMask .VirtualUser .STATEEN_SE 1)
        (stateenState misaHIS (ones (n := 64)) 0x8000000000000000#64 ones32) =
      .ok true (stateenState misaHIS (ones (n := 64)) 0x8000000000000000#64 ones32) := by
  constructor
  · rw [check_stateen_bit_stateenState]
    simp only [maskValue, mstateenValue, hMask, sMask, hstateenValue, sstateenValue, stateen_misa, stateen_mstateen1,
      stateen_hstateen1, stateen_sstateen1, misaHIS_values, Option.bind_some, Option.map_some, ↓reduceIte]
    rfl
  · rw [faultGuestUserNoHMask_run _ _ _]
    simp only [mstateenValue, sMask, sstateenValue, stateen_misa, stateen_mstateen1, stateen_sstateen1,
      misaHIS_values, Option.bind_some, Option.map_some, ↓reduceIte]
    rfl

theorem faultGuestUserNoHMask_rejected : faultGuestUserNoHMask ≠ check_stateen_bit := by
  intro h
  have := congrArg (fun f => Riscv.run (f .VirtualUser .STATEEN_SE 1) (stateenState misaHIS (ones (n := 64)) 0 ones32)) h
  simp only [guest_user_hstateen_clear, guest_user_hstateen_clear_fault] at this
  cases this

/-- Fault: `VirtualSupervisor` also applies the `sstateen` mask. -/
def faultGuestSupervisorSMask (p : Privilege) (b : stateen_bit) (r : Nat) : SailM Bool := match p with
  | .VirtualSupervisor =>
    get_mstateen r >>= fun m => get_hstateen r >>= fun h => get_sstateen r >>= fun v =>
      pure (stateenBit (m &&& (h &&& v)) b)
  | _ => check_stateen_bit p b r

/-- `sstateen1` is zero, so its mask clears bit 1 (FCSR). `VirtualSupervisor` ignores it in the model. -/
theorem guest_supervisor_sstateen_clear :
    Riscv.run (check_stateen_bit .VirtualSupervisor .STATEEN_FCSR 1)
        (stateenState misaHIS (ones (n := 64)) (ones (n := 64)) 0) =
      .ok true (stateenState misaHIS (ones (n := 64)) (ones (n := 64)) 0) := by
  rw [check_stateen_bit_stateenState]
  simp only [maskValue, mstateenValue, hMask, hstateenValue, stateen_misa, stateen_mstateen1, stateen_hstateen1,
    misaHIS_values, Option.bind_some, Option.map_some, ↓reduceIte]
  rfl

theorem faultGuestSupervisorSMask_rejected : faultGuestSupervisorSMask ≠ check_stateen_bit := by
  intro h
  have := congrArg (fun f => Riscv.run (f .VirtualSupervisor .STATEEN_FCSR 1)
    (stateenState misaHIS (ones (n := 64)) (ones (n := 64)) 0)) h
  simp only [guest_supervisor_sstateen_clear, faultGuestSupervisorSMask] at this
  rw [run_bind_ofOption (run_get_mstateen _ 1), mstateenValue, stateen_mstateen1] at this
  try dsimp only at this
  rw [run_bind_ofOption (run_get_hstateen _ 1), hMask, stateen_misa] at this
  simp only [misaHIS_values, Option.bind_some, ↓reduceIte, hstateenValue, stateen_hstateen1] at this
  rw [run_bind_ofOption (run_get_sstateen _ 1), sMask, stateen_misa] at this
  simp only [misaHIS_values, Option.bind_some, ↓reduceIte, sstateenValue, stateen_sstateen1, Option.map_some] at this
  cases this

/-- Fault: `VirtualSupervisor` reads `hstateen` without the accessibility check. -/
def faultUncheckedHstateen (p : Privilege) (b : stateen_bit) (r : Nat) : SailM Bool := match p with
  | .VirtualSupervisor =>
    get_mstateen r >>= fun m => hstateenRead r >>= fun h => pure (stateenBit (m &&& h) b)
  | _ => check_stateen_bit p b r

/-- H disabled and no `hstateen1`: the `hstateen` mask is all ones, and the model reads no `hstateen` register. -/
theorem guest_supervisor_no_h :
    Riscv.run (check_stateen_bit .VirtualSupervisor .STATEEN_SE 1) (noHstateenState misaIS (ones (n := 64)) ones32) =
      .ok true (noHstateenState misaIS (ones (n := 64)) ones32) := by
  rw [check_stateen_bit_run _ _ _ _]
  simp only [maskValue, mstateenValue, hMask, noH_misa, noH_mstateen1, misaIS_values, Option.bind_some]
  rfl

/-- H enabled and no `hstateen1`: the model gives `Unreachable`. -/
theorem guest_supervisor_missing_hstateen :
    Riscv.run (check_stateen_bit .VirtualSupervisor .STATEEN_SE 1) (noHstateenState misaHIS (ones (n := 64)) ones32) =
      .error .Unreachable (noHstateenState misaHIS (ones (n := 64)) ones32) := by
  rw [check_stateen_bit_run]
  simp only [maskValue, mstateenValue, hMask, hstateenValue, noH_misa, noH_mstateen1, noH_hstateen1, misaHIS_values,
    Option.bind_some, ↓reduceIte]
  rfl

theorem faultUncheckedHstateen_rejected : faultUncheckedHstateen ≠ check_stateen_bit := by
  intro h
  have := congrArg (fun f => Riscv.run (f .VirtualSupervisor .STATEEN_SE 1)
    (noHstateenState misaIS (ones (n := 64)) ones32)) h
  simp only [guest_supervisor_no_h, faultUncheckedHstateen] at this
  rw [run_bind_ofOption (run_get_mstateen _ 1), mstateenValue, noH_mstateen1] at this
  try dsimp only at this
  rw [hstateenRead, run_bind, run_readReg, noH_hstateen1] at this
  cases this

/-- Fault: `Machine` also reads `mstateen`. -/
def faultMachineReadsMstateen (p : Privilege) (b : stateen_bit) (r : Nat) : SailM Bool := match p with
  | .Machine => get_mstateen r >>= fun m => pure (stateenBit m b)
  | _ => check_stateen_bit p b r

/-- `Machine` reads no register: it succeeds in an empty register file. -/
theorem machine_empty (b : stateen_bit) (r : Nat) :
    Riscv.run (check_stateen_bit .Machine b r) emptyState = .ok (stateenBit (ones (n := 64)) b) emptyState := by
  rw [check_stateen_bit_reads]; rfl

theorem faultMachineReadsMstateen_rejected : faultMachineReadsMstateen ≠ check_stateen_bit := by
  intro h
  have := congrArg (fun f => Riscv.run (f .Machine .STATEEN_SE 1) emptyState) h
  simp only [machine_empty, faultMachineReadsMstateen] at this
  rw [run_bind_ofOption (run_get_mstateen _ 1), mstateenValue, empty_mstateen1] at this
  cases this

/-! ## Report -/

/-- The proofs may use the Lean foundations. The model constants themselves also use the external operation
`sys_enable_experimental_extensions` through `hartSupports`. The report checks that it comes from the model. -/
def foundations : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- Constants inside `scope` that a proof uses. Follow definitions and proofs of this file and of `scope`. -/
partial def usedIn (env : Environment) (start : Name) (scope : Name → Bool) : Array Name := Id.run do
  let follow (n : Name) := n == start || scope n || (`SpinalLean.Add.Enable).isPrefixOf n
  let mut seen : NameSet := {}
  let mut todo := #[start]
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    if follow n then
      todo := todo ++ (env.find? n).elim #[] fun c => c.getUsedConstantsAsSet.toArray
  return seen.toArray.filter scope |>.qsort (·.toString < ·.toString)

/-- Check the kind and the axioms of each theorem, and print its role, axioms and support lemmas. Every
axiom must be a foundation or an axiom of the model constant `check_stateen_bit._mutual`. The report also
lists the axioms that the proof adds to those of the constants in the statement. -/
def audit (theorems : List (Name × String)) : CoreM Unit := do
  let env ← getEnv
  let model := (← collectAxioms ``check_stateen_bit._mutual).filter (!foundations.contains ·)
  for (n, role) in theorems do
    let some (.thmInfo info) := env.find? n | throwError "{n} is not a theorem"
    let axioms := (← collectAxioms n).qsort (·.toString < ·.toString)
    let bad := axioms.filter fun a => !foundations.contains a && !model.contains a
    unless bad.isEmpty do throwError "{n} uses the axioms {bad}"
    let mut statement : Array Name := #[]
    for c in info.type.getUsedConstants do
      statement := statement ++ (← collectAxioms c)
    let added := axioms.filter (!statement.contains ·)
    let support := usedIn env n fun m => (`SpinalLean.Riscv).isPrefixOf m
    IO.println s!"{role}"
    IO.println s!"  AXIOMS {n.componentsRev.head!}: {axioms.toList}, added by the proof: {added.toList}, support lemmas: {support.toList}"

run_cmd Command.liftCoreM do
  let model := ((← collectAxioms ``check_stateen_bit._mutual).filter (!foundations.contains ·)).qsort
    (·.toString < ·.toString)
  IO.println s!"MODEL check_stateen_bit._mutual: external operations {model.toList}"
  let theorems : List (Name × String) := [
    (``check_stateen_bit_reads, "READS check_stateen_bit: Machine all ones, Supervisor mstateen, User mstateen then sstateen, VirtualSupervisor mstateen then hstateen, VirtualUser mstateen, hstateen then sstateen"),
    (``hart_supports, "CONFIG hartSupports: Zicsr, S, H, Sv39, Smstateen and Ssstateen are supported, Sv32 is not"),
    (``hart_supports_legalize, "CONFIG hartSupports: Sdtrig and Ssqosid are supported, Zfinx is not, delegh_csrs_are_defined holds"),
    (``get_mstateen_reads, "READS get_mstateen: the accessibility check passes on this hart, read_mstateen0 for index 0"),
    (``get_hstateen_reads, "READS get_hstateen: is_hstateen_accessible, then hstateenN or all ones"),
    (``get_sstateen_reads, "READS get_sstateen: is_sstateen_accessible, then ones ++ sstateenN or all ones"),
    (``run_is_hstateen_accessible, "ACCESS hstateen: misa H, I and S, a missing misa gives Unreachable"),
    (``run_is_sstateen_accessible, "ACCESS sstateen: misa S, a missing misa gives Unreachable"),
    (``run_legalize_mstateen0, "LEGAL mstateen0: legalMstateen0 with misa, a missing misa gives Unreachable"),
    (``check_stateen_bit_run, "ERRORS check_stateen_bit: every privilege, index and state, each missing register gives Unreachable"),
    (``check_stateen_bit_mstateen0_missing, "ERRORS index 0: every privilege except Machine fails without mstateen0"),
    (``machine_empty, "STATE Machine reads no register: success in an empty register file"),
    (``guest_user_hstateen_clear, "STATE VirtualUser, H enabled, hstateen1 bit 63 clear: access denied"),
    (``guest_supervisor_no_h, "STATE VirtualSupervisor, H disabled, no hstateen1: access allowed"),
    (``guest_supervisor_missing_hstateen, "STATE VirtualSupervisor, H enabled, no hstateen1: Unreachable"),
    (``guest_supervisor_sstateen_clear, "STATE VirtualSupervisor, sstateen1 zero: FCSR access allowed"),
    (``faultGuestUserNoHMask_rejected, "REJECTED omit the hstateen mask for VirtualUser: H enabled, hstateen1 bit 63 clear, the model denies and the fault allows"),
    (``guest_user_hstateen_set, "CONTROL omit the hstateen mask for VirtualUser: with hstateen1 bit 63 set, both allow"),
    (``faultGuestUserNoHMask_run, "CONTROL omit the hstateen mask for VirtualUser: the fault result lacks only the hMask factor and its errors"),
    (``faultGuestSupervisorSMask_rejected, "REJECTED apply sstateen for VirtualSupervisor: sstateen1 zero, the model allows and the fault denies"),
    (``faultUncheckedHstateen_rejected, "REJECTED read hstateen without the accessibility check: H disabled, no hstateen1, the fault gives Unreachable"),
    (``faultMachineReadsMstateen_rejected, "REJECTED read mstateen for Machine: empty register file, the fault gives Unreachable")]
  audit theorems
  IO.println "NATIVE FINISHED"

end SpinalLean.Add.Enable

end

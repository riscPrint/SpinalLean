import SpinalLeanRiscv.P5a

/-!
# P5tConfig: statements about the compiled constants of one Lean version

This file runs unchanged on Lean 4.29.0 and on Lean 4.36.0, each with its own P5a project. Each run
proves the statements about the constants `architecture` and `read_senvcfg` that this Lean version
compiled. The report must be the same on both versions.

* The register reads of each definition for every privilege, in the free monad. The free monad keeps
  the sequence of the reads.
* The result of the sequential interpreter for each missing register.
* Kernel-checked inequalities that reject faulty variants: an unconditional read of a hypervisor
  register, a changed read sequence, a dropped hypervisor read and a wrong register for one privilege.
  Two control theorems show where each fault differs from the model.

The statements have the same text on both versions. Each version elaborates them with its own library.
`Config.lean` relates the two compiled terms of each definition.
-/

open Lean Elab
open LeanRV64D LeanRV64D.Functions Sail.ArchSem SpinalLean.Riscv

set_option maxRecDepth 100000
set_option Elab.async false
set_option autoImplicit false

namespace SpinalLean.Add.Config

/-! ## Register reads in the free monad, for every privilege -/

/-- The read and the decoded field of `architecture` for each privilege. -/
def architectureReads : Privilege → SailM Architecture
  | .Machine => readReg Register.misa >>= fun v => architecture_bits_backwards (_get_Misa_MXL v)
  | .Supervisor => readReg Register.mstatus >>= fun v => architecture_bits_backwards (_get_Mstatus_SXL v)
  | .User => readReg Register.mstatus >>= fun v => architecture_bits_backwards (_get_Mstatus_UXL v)
  | .VirtualSupervisor =>
    readReg Register.hstatus >>= fun v => architecture_bits_backwards (_get_Hstatus_VSXL v)
  | .VirtualUser => readReg Register.vsstatus >>= fun v => architecture_bits_backwards (_get_Mstatus_UXL v)

/-- The reads of `read_senvcfg` in their order: `senvcfg`, `menvcfg`, `senvcfg`, `cur_privilege`, and
`henvcfg` only for a virtual privilege. -/
def readSenvcfgReads : SailM (BitVec 64) :=
  readReg Register.senvcfg >>= fun s1 =>
  readReg Register.menvcfg >>= fun m =>
  readReg Register.senvcfg >>= fun s2 =>
  readReg Register.cur_privilege >>= fun p =>
  if privLevel_is_virtual p then
    readReg Register.henvcfg >>= fun h =>
    pure (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& _get_HEnvcfg_SSE h)))
  else
    pure (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& 1#1)))

theorem architecture_reads (p : Privilege) : architecture p = architectureReads p := by
  cases p <;> rfl

theorem read_senvcfg_reads : read_senvcfg () = readSenvcfgReads := by
  -- Lean 4.36.0 puts the continuation in both branches: `rfl`. Lean 4.29.0 binds after the `if`.
  first
  | rfl
  | (delta read_senvcfg inVirtualPrivilege
     simp only [bind_assoc, pure_bind]
     congr 1; funext s1; congr 1; funext m; congr 1; funext s2; congr 1; funext p
     cases privLevel_is_virtual p <;> rfl)

/-- Only the two virtual privileges read `henvcfg`. -/
theorem privLevel_is_virtual_values :
    privLevel_is_virtual .Machine = false ∧ privLevel_is_virtual .Supervisor = false ∧
    privLevel_is_virtual .User = false ∧ privLevel_is_virtual .VirtualSupervisor = true ∧
    privLevel_is_virtual .VirtualUser = true :=
  ⟨rfl, rfl, rfl, rfl, rfl⟩

/-! ## Missing registers in the sequential interpreter -/

theorem run_readReg (r : Register) (s : State) :
    Riscv.run (readReg r) s = match s.regs.get? r with
      | some v => .ok v s
      | none => .error .Unreachable s := by
  cases h : s.regs.get? r <;>
    simp only [Riscv.run, readReg, PreSail.readReg, interpretSailEffects, FreeM.liftM, interpretInstructionEffect,
      EStateM.run, bind, EStateM.bind, get, getThe, MonadStateOf.get, EStateM.get, h] <;> rfl

theorem run_readReg_some {r : Register} {s : State} {v} (h : s.regs.get? r = some v) :
    Riscv.run (readReg r) s = .ok v s := by
  rw [run_readReg, h]

theorem run_readReg_none {r : Register} {s : State} (h : s.regs.get? r = none) :
    Riscv.run (readReg r) s = .error .Unreachable s := by
  rw [run_readReg, h]

/-- For every privilege, `architecture` fails with `Unreachable` if its register is missing. Otherwise
it decodes the field. A read does not change the state. -/
theorem architecture_run (p : Privilege) (s : State) : Riscv.run (architecture p) s = match p with
    | .Machine => match s.regs.get? Register.misa with
      | none => .error .Unreachable s
      | some v => Riscv.run (architecture_bits_backwards (_get_Misa_MXL v)) s
    | .Supervisor => match s.regs.get? Register.mstatus with
      | none => .error .Unreachable s
      | some v => Riscv.run (architecture_bits_backwards (_get_Mstatus_SXL v)) s
    | .User => match s.regs.get? Register.mstatus with
      | none => .error .Unreachable s
      | some v => Riscv.run (architecture_bits_backwards (_get_Mstatus_UXL v)) s
    | .VirtualSupervisor => match s.regs.get? Register.hstatus with
      | none => .error .Unreachable s
      | some v => Riscv.run (architecture_bits_backwards (_get_Hstatus_VSXL v)) s
    | .VirtualUser => match s.regs.get? Register.vsstatus with
      | none => .error .Unreachable s
      | some v => Riscv.run (architecture_bits_backwards (_get_Mstatus_UXL v)) s := by
  rw [architecture_reads]
  cases p with
  | Machine => rw [architectureReads, run_bind, run_readReg]; cases s.regs.get? Register.misa <;> rfl
  | Supervisor => rw [architectureReads, run_bind, run_readReg]; cases s.regs.get? Register.mstatus <;> rfl
  | User => rw [architectureReads, run_bind, run_readReg]; cases s.regs.get? Register.mstatus <;> rfl
  | VirtualSupervisor => rw [architectureReads, run_bind, run_readReg]; cases s.regs.get? Register.hstatus <;> rfl
  | VirtualUser => rw [architectureReads, run_bind, run_readReg]; cases s.regs.get? Register.vsstatus <;> rfl

/-- `read_senvcfg` checks its registers in the order of the reads. Each missing register gives
`Unreachable`. A missing `henvcfg` fails only for a virtual privilege. -/
theorem read_senvcfg_run (s : State) : Riscv.run (read_senvcfg ()) s =
    match s.regs.get? Register.senvcfg with
    | none => .error .Unreachable s
    | some s1 => match s.regs.get? Register.menvcfg with
      | none => .error .Unreachable s
      | some m => match s.regs.get? Register.senvcfg with
        | none => .error .Unreachable s
        | some s2 => match s.regs.get? Register.cur_privilege with
          | none => .error .Unreachable s
          | some p => if privLevel_is_virtual p then
              match s.regs.get? Register.henvcfg with
              | none => .error .Unreachable s
              | some h => .ok (_update_SEnvcfg_SSE s1
                  (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& _get_HEnvcfg_SSE h))) s
            else .ok (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& 1#1))) s := by
  rw [read_senvcfg_reads, readSenvcfgReads]
  cases h1 : s.regs.get? Register.senvcfg with
  | none => rw [run_bind, run_readReg_none h1]
  | some s1 =>
  rw [run_bind, run_readReg_some h1]; dsimp only
  cases h2 : s.regs.get? Register.menvcfg with
  | none => rw [run_bind, run_readReg_none h2]
  | some m =>
  rw [run_bind, run_readReg_some h2]; dsimp only
  rw [run_bind, run_readReg_some h1]; dsimp only
  cases h3 : s.regs.get? Register.cur_privilege with
  | none => rw [run_bind, run_readReg_none h3]
  | some p =>
  rw [run_bind, run_readReg_some h3]; dsimp only
  cases privLevel_is_virtual p
  · rfl
  · show Riscv.run (Bind.bind (readReg Register.henvcfg) _) s = _
    cases h4 : s.regs.get? Register.henvcfg with
    | none => rw [run_bind, run_readReg_none h4]; rfl
    | some h => rw [run_bind, run_readReg_some h4]; rfl

/-! ## Faults

Each fault differs from the model in one way. A kernel-checked inequality rejects it. The state tests
use small register files. -/

/-- The first effect of a computation, if it is a register read. -/
def firstRead {α : Type} : SailM α → Option Register
  | .impure (.inl (.ok (.regRead r _))) _ => some r
  | _ => none

/-- Fault: read `henvcfg` for every privilege. The value is used only for a virtual privilege. -/
def faultUnconditionalHenvcfg : SailM (BitVec 64) :=
  readReg Register.senvcfg >>= fun s1 =>
  readReg Register.menvcfg >>= fun m =>
  readReg Register.senvcfg >>= fun s2 =>
  readReg Register.cur_privilege >>= fun p =>
  readReg Register.henvcfg >>= fun h =>
  pure (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&&
    if privLevel_is_virtual p then _get_HEnvcfg_SSE h else 1#1)))

/-- Fault: read `hstatus` for every privilege. The value is used only for `VirtualSupervisor`. -/
def faultUnconditionalHstatus (p : Privilege) : SailM Architecture :=
  readReg Register.hstatus >>= fun h => match p with
    | .VirtualSupervisor => architecture_bits_backwards (_get_Hstatus_VSXL h)
    | _ => architecture p

/-- Fault: read `menvcfg` before `senvcfg`. The result is the same for every register value. -/
def faultReadOrder : SailM (BitVec 64) :=
  readReg Register.menvcfg >>= fun m =>
  readReg Register.senvcfg >>= fun s1 =>
  readReg Register.senvcfg >>= fun s2 =>
  readReg Register.cur_privilege >>= fun p =>
  if privLevel_is_virtual p then
    readReg Register.henvcfg >>= fun h =>
    pure (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& _get_HEnvcfg_SSE h)))
  else
    pure (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& 1#1)))

/-- Fault: omit the `henvcfg` read for a virtual privilege, so a missing `henvcfg` gives no error. -/
def faultNoHenvcfg : SailM (BitVec 64) :=
  readReg Register.senvcfg >>= fun s1 =>
  readReg Register.menvcfg >>= fun m =>
  readReg Register.senvcfg >>= fun s2 =>
  readReg Register.cur_privilege >>= fun _ =>
  pure (_update_SEnvcfg_SSE s1 (_get_MEnvcfg_SSE m &&& (_get_SEnvcfg_SSE s2 &&& 1#1)))

/-- Fault: `VirtualUser` reads `mstatus` instead of `vsstatus`. -/
def faultVirtualUserRegister (p : Privilege) : SailM Architecture := match p with
  | .VirtualUser => readReg Register.mstatus >>= fun v => architecture_bits_backwards (_get_Mstatus_UXL v)
  | _ => architecture p

/-- A register file with machine privilege, `misa.MXL = 2`, `senvcfg` and `menvcfg`. It has no hypervisor registers. -/
def machineState : State :=
  { regs := ((((∅ : Std.ExtDHashMap Register RegisterType).insert Register.cur_privilege Privilege.Machine).insert
      Register.senvcfg 0).insert Register.menvcfg 0).insert Register.misa 0x8000000000000000#64
    mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] }

/-- The same register file with `VirtualSupervisor` privilege. -/
def virtualState : State :=
  { machineState with regs := machineState.regs.insert Register.cur_privilege Privilege.VirtualSupervisor }

private theorem machine_privilege : machineState.regs.get? Register.cur_privilege = some Privilege.Machine := by
  simp [machineState, Std.ExtDHashMap.get?_insert]
private theorem machine_senvcfg : machineState.regs.get? Register.senvcfg = some 0#64 := by
  simp [machineState, Std.ExtDHashMap.get?_insert]
private theorem machine_menvcfg : machineState.regs.get? Register.menvcfg = some 0#64 := by
  simp [machineState, Std.ExtDHashMap.get?_insert]
private theorem machine_misa : machineState.regs.get? Register.misa = some 0x8000000000000000#64 := by
  simp [machineState]
private theorem machine_henvcfg : machineState.regs.get? Register.henvcfg = none := by
  simp [machineState, Std.ExtDHashMap.get?_insert]
private theorem machine_hstatus : machineState.regs.get? Register.hstatus = none := by
  simp [machineState, Std.ExtDHashMap.get?_insert]
private theorem virtual_privilege :
    virtualState.regs.get? Register.cur_privilege = some Privilege.VirtualSupervisor := by
  simp [virtualState]
private theorem virtual_senvcfg : virtualState.regs.get? Register.senvcfg = some 0#64 := by
  simp [virtualState, machineState, Std.ExtDHashMap.get?_insert]
private theorem virtual_menvcfg : virtualState.regs.get? Register.menvcfg = some 0#64 := by
  simp [virtualState, machineState, Std.ExtDHashMap.get?_insert]
private theorem virtual_henvcfg : virtualState.regs.get? Register.henvcfg = none := by
  simp [virtualState, machineState, Std.ExtDHashMap.get?_insert]

/-- Machine privilege without `henvcfg`: the model succeeds. -/
theorem read_senvcfg_machine_ok : ∃ v, Riscv.run (read_senvcfg ()) machineState = .ok v machineState := by
  rw [read_senvcfg_run, machine_senvcfg, machine_menvcfg, machine_privilege]
  exact ⟨_, rfl⟩

/-- `VirtualSupervisor` privilege without `henvcfg`: the model fails with `Unreachable`. -/
theorem read_senvcfg_virtual_missing :
    Riscv.run (read_senvcfg ()) virtualState = .error .Unreachable virtualState := by
  rw [read_senvcfg_run, virtual_senvcfg, virtual_menvcfg, virtual_privilege, virtual_henvcfg]
  rfl

/-- Machine privilege without `hstatus`: the model returns `Architecture.RV64`. -/
theorem architecture_machine_ok : Riscv.run (architecture .Machine) machineState = .ok Architecture.RV64 machineState := by
  rw [architecture_run, machine_misa]
  rfl

/-- The reordered fault gives the same interpreter result in every state. Only the free monad shows the order. -/
theorem faultReadOrder_same_run (s : State) : Riscv.run faultReadOrder s = Riscv.run (read_senvcfg ()) s := by
  rw [read_senvcfg_run, faultReadOrder]
  cases h2 : s.regs.get? Register.menvcfg with
  | none =>
    rw [run_bind, run_readReg_none h2]
    cases s.regs.get? Register.senvcfg <;> rfl
  | some m =>
  rw [run_bind, run_readReg_some h2]; dsimp only
  cases h1 : s.regs.get? Register.senvcfg with
  | none => rw [run_bind, run_readReg_none h1]
  | some s1 =>
  rw [run_bind, run_readReg_some h1]; dsimp only
  rw [run_bind, run_readReg_some h1]; dsimp only
  cases h3 : s.regs.get? Register.cur_privilege with
  | none => rw [run_bind, run_readReg_none h3]
  | some p =>
  rw [run_bind, run_readReg_some h3]; dsimp only
  cases privLevel_is_virtual p
  · rfl
  · show Riscv.run (Bind.bind (readReg Register.henvcfg) _) s = _
    cases h4 : s.regs.get? Register.henvcfg with
    | none => rw [run_bind, run_readReg_none h4]; rfl
    | some h => rw [run_bind, run_readReg_some h4]; rfl

/-- The unconditional `henvcfg` read gives the model result whenever `henvcfg` exists. -/
theorem faultUnconditionalHenvcfg_same_run (s : State) {h : BitVec 64}
    (hh : s.regs.get? Register.henvcfg = some h) :
    Riscv.run faultUnconditionalHenvcfg s = Riscv.run (read_senvcfg ()) s := by
  rw [read_senvcfg_run, faultUnconditionalHenvcfg]
  cases h1 : s.regs.get? Register.senvcfg with
  | none => rw [run_bind, run_readReg_none h1]
  | some s1 =>
  rw [run_bind, run_readReg_some h1]; dsimp only
  cases h2 : s.regs.get? Register.menvcfg with
  | none => rw [run_bind, run_readReg_none h2]
  | some m =>
  rw [run_bind, run_readReg_some h2]; dsimp only
  rw [run_bind, run_readReg_some h1]; dsimp only
  cases h3 : s.regs.get? Register.cur_privilege with
  | none => rw [run_bind, run_readReg_none h3]
  | some p =>
  rw [run_bind, run_readReg_some h3]; dsimp only
  rw [run_bind, run_readReg_some hh, hh]; dsimp only
  cases privLevel_is_virtual p <;> rfl

theorem faultUnconditionalHenvcfg_rejected : faultUnconditionalHenvcfg ≠ read_senvcfg () := by
  intro h
  have := congrArg (Riscv.run · machineState) h
  obtain ⟨v, hv⟩ := read_senvcfg_machine_ok
  simp only [faultUnconditionalHenvcfg, hv, run_bind, run_readReg_some machine_senvcfg,
    run_readReg_some machine_menvcfg, run_readReg_some machine_privilege, run_readReg_none machine_henvcfg] at this
  cases this

theorem faultUnconditionalHstatus_rejected : faultUnconditionalHstatus ≠ architecture := by
  intro h
  have := congrArg (fun f => Riscv.run (f .Machine) machineState) h
  simp only [faultUnconditionalHstatus, architecture_machine_ok, run_bind,
    run_readReg_none machine_hstatus] at this
  cases this

theorem faultReadOrder_rejected : faultReadOrder ≠ read_senvcfg () := by
  intro h
  have := congrArg firstRead h
  cases this

theorem faultNoHenvcfg_rejected : faultNoHenvcfg ≠ read_senvcfg () := by
  intro h
  have := congrArg (Riscv.run · virtualState) h
  simp only [faultNoHenvcfg, read_senvcfg_virtual_missing, run_bind, run_readReg_some virtual_senvcfg,
    run_readReg_some virtual_menvcfg, run_readReg_some virtual_privilege] at this
  cases this

theorem faultVirtualUserRegister_rejected : faultVirtualUserRegister ≠ architecture := by
  intro h
  have := congrArg (fun f => firstRead (f .VirtualUser)) h
  cases this

/-! ## Report -/

/-- Constants inside `scope` that a proof uses. Follow definitions and proofs of this file and of `scope`. -/
partial def usedIn (env : Environment) (start : Name) (scope : Name → Bool) : Array Name := Id.run do
  let follow (n : Name) := n == start || scope n || (`SpinalLean.Add.Config).isPrefixOf n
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

/-- Check the kind and the axioms of each theorem, and print its role, axioms and support lemmas. -/
def audit (theorems : List (Name × String)) : CoreM Unit := do
  let env ← getEnv
  let allowed := [``propext, ``Classical.choice, ``Quot.sound]
  for (n, role) in theorems do
    let some (.thmInfo _) := env.find? n | throwError "{n} is not a theorem"
    let axioms := (← collectAxioms n).qsort (·.toString < ·.toString)
    let bad := axioms.filter (!allowed.contains ·)
    unless bad.isEmpty do throwError "{n} uses the axioms {bad}"
    let support := usedIn env n fun m => (`SpinalLean.Riscv).isPrefixOf m
    IO.println s!"{role}"
    IO.println s!"  AXIOMS {n.componentsRev.head!}: {axioms.toList}, support lemmas: {support.toList}"

run_cmd Command.liftCoreM do
  let theorems : List (Name × String) := [
    (``architecture_reads, "READS architecture: one register read per privilege, then architecture_bits_backwards"),
    (``read_senvcfg_reads, "READS read_senvcfg: senvcfg, menvcfg, senvcfg, cur_privilege, henvcfg only for a virtual privilege"),
    (``privLevel_is_virtual_values, "PRIVILEGE virtual exactly for VirtualSupervisor and VirtualUser"),
    (``architecture_run, "ERRORS architecture: a missing misa, mstatus, hstatus or vsstatus gives Unreachable for its privilege"),
    (``read_senvcfg_run, "ERRORS read_senvcfg: each missing register gives Unreachable in read order, henvcfg only for a virtual privilege"),
    (``read_senvcfg_machine_ok, "STATE machine privilege without henvcfg: read_senvcfg succeeds"),
    (``read_senvcfg_virtual_missing, "STATE VirtualSupervisor without henvcfg: read_senvcfg gives Unreachable"),
    (``architecture_machine_ok, "STATE machine privilege without hstatus: architecture returns RV64"),
    (``faultUnconditionalHenvcfg_rejected, "REJECTED read henvcfg for every privilege: machine privilege without henvcfg"),
    (``faultUnconditionalHenvcfg_same_run, "CONTROL read henvcfg for every privilege: the interpreter result is the same if henvcfg exists"),
    (``faultUnconditionalHstatus_rejected, "REJECTED read hstatus for every privilege: machine privilege without hstatus"),
    (``faultReadOrder_rejected, "REJECTED read menvcfg before senvcfg: the first read differs"),
    (``faultReadOrder_same_run, "CONTROL read menvcfg before senvcfg: the interpreter result is the same in every state"),
    (``faultNoHenvcfg_rejected, "REJECTED omit the henvcfg read: VirtualSupervisor without henvcfg"),
    (``faultVirtualUserRegister_rejected, "REJECTED read mstatus for VirtualUser: the first read differs")]
  audit theorems
  IO.println "NATIVE FINISHED"

end SpinalLean.Add.Config

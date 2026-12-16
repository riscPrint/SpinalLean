import Parameters

open Lean Lean.Meta LeanRV64D LeanRV64D.Functions
open SpinalLean.Parameterize

namespace CheckParameters

/-- A bad assignment must be well typed and still fail the same exact binding check.
An error in the checker does not demonstrate the mismatch. -/
def rejectSwap (root : Name) (ps : Array Name) (original : Std.HashMap Name Expr) : MetaM Unit := do
  let env ← getEnv
  let left := `riscv_f16Add
  let right := `riscv_f16Sub
  unless ps.contains left && ps.contains right do throwError "missing swap targets"
  let swap n := if n == left then right else if n == right then left else n
  let wrong := mkAppN (mkConst (openName root)) (ps.map fun n => original[swap n]!)
  let .ok ty := Kernel.check env {} wrong | throwError "ill-typed swap"
  let .ok true := Kernel.isDefEq env {} ty (← inferType (mkConst root)) | throwError "bad swap type"
  let .ok false := Kernel.isDefEq env {} original[left]! original[right]! | throwError "indistinct operations"
  if ← checkBinding root wrong then throwError "failed to reject swap"
  logInfo "REJECTED: swapped riscv_f16Add and riscv_f16Sub"

/-- The universal check uses arbitrary register indices and arbitrary implementations
of every external operation. The instruction is the generated RTYPE constructor. -/
def addCase (dispatch : instruction → SailM ExecutionResult) : Prop :=
  ∀ rs2 rs1 rd : regidx, dispatch (.RTYPE (rs2, rs1, rd, .ADD)) = execute_RTYPE rs2 rs1 rd .ADD

def check : MetaM Unit := do
  for name in rootNames do
    let some (.thmInfo th) := (← getEnv).find? (`SpinalLean.Add.Specialize ++ name)
      | throwError "missing specialization for {name}"
    let some (_, lhs, rhs) := th.type.eq? | throwError "expected equality"
    unless rhs == mkConst name && (← checkBinding name lhs) do
      throwError "wrong specialization statement for {name}"
  let root := ``execute
  let params := ((← collectAxioms root).filter (!SpinalLean.Audit.foundations.contains ·)).qsort
      fun a b => a.toString < b.toString
  let mut original : Std.HashMap Name Expr := {}
  for p in params do original := original.insert p (← argument (← getEnv) p)
  rejectSwap root params original
  let openRoot := mkConst (openName root)
  let goal ← Meta.forallBoundedTelescope (← Meta.inferType openRoot) (some params.size) fun xs _ =>
    Meta.mkForallFVars xs (mkApp (mkConst ``addCase) (mkAppN openRoot xs))
  let proof ← Meta.mkFreshExprMVar goal
  let script ← `(tactic| (delta addCase; intros; rfl))
  let (rest, _) ← Elab.runTactic proof.mvarId! script
  unless rest.isEmpty do throwError "open dispatch goals"
  emit (.thmDecl { name := `CheckParameters.add, levelParams := [], type := goal,
                   value := ← instantiateMVars proof })

set_option maxHeartbeats 20000000 in
run_cmd Lean.Elab.Command.liftTermElabM check

#print axioms CheckParameters.add
#print axioms SpinalLean.Add.Open.LeanRV64D.Functions.ext_decode
#print axioms SpinalLean.Add.Open.LeanRV64D.Functions.execute
#audit CheckParameters.add SpinalLean.Add.Open.LeanRV64D.Functions.ext_decode
  SpinalLean.Add.Open.LeanRV64D.Functions.execute
#audit_extern SpinalLean.Add.Specialize.LeanRV64D.Functions.ext_decode
  SpinalLean.Add.Specialize.LeanRV64D.Functions.execute

-- Reattach one real external. A proof about this decoder would need the axiom again.
noncomputable def leakyDecode :=
  SpinalLean.Add.Open.LeanRV64D.Functions.ext_decode sys_enable_experimental_extensions

/-- error: REJECTED CheckParameters.leakyDecode: unapproved dependencies [sys_enable_experimental_extensions] -/
#guard_msgs in
#audit leakyDecode

end CheckParameters

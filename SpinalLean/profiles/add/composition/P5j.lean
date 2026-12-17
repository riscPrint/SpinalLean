import P5d

/-! Interpret one independent P0 word through decode, nextPC setup and dispatch.
Leave the selected computation and its errors intact for V2. -/

namespace SpinalLean.P5j

open LeanRV64D LeanRV64D.Functions Riscv
noncomputable section

def selected (d i j : BitVec 5) : SailM ExecutionResult :=
  if d = 0 ∧ i = 0 ∧ j = 2 then pure (execute_NTL .NTL_P1)
  else if d = 0 ∧ i = 0 ∧ j = 3 then pure (execute_NTL .NTL_PALL)
  else if d = 0 ∧ i = 0 ∧ j = 4 then pure (execute_NTL .NTL_S1)
  else if d = 0 ∧ i = 0 ∧ j = 5 then pure (execute_NTL .NTL_ALL)
  else execute_RTYPE (.Regidx j) (.Regidx i) (.Regidx d) .ADD

/-- Retain the instruction identity as well as the interpreted result.
The four hint computations alone are definitionally equal. -/
def Composes (decode : BitVec 32 → SailM instruction)
    (dispatch : instruction → SailM ExecutionResult)
    (clause : BitVec 5 → BitVec 5 → BitVec 5 → SailM ExecutionResult) : Prop :=
  ∀ {s : State} {cfg : BitVec 64},
    s.regs.get? Register.cur_privilege = some Privilege.Machine →
    s.regs.get? Register.mseccfg = some cfg →
    ∀ w : BitVec 32, w &&& 0xfe00707f = 0x33 →
      let d := w.extractLsb 11 7
      let i := w.extractLsb 19 15
      let j := w.extractLsb 24 20
      run (decode w) s = .ok (P5b.addResult d i j) s ∧
      dispatch (P5b.addResult d i j) = clause d i j ∧
      run (decode w >>= fun inst => P5a.preparePC >>= fun _ => dispatch inst) s =
        run (P5a.preparePC >>= fun _ => clause d i j) s

theorem compose (experimental : Unit → Bool) (dispatch : instruction → SailM ExecutionResult)
    (add : ∀ j i d : regidx, dispatch (.RTYPE (j, i, d, .ADD)) = execute_RTYPE j i d .ADD)
    (ntl : ∀ h, dispatch (.NTL h) = pure (execute_NTL h)) :
    Composes (Add.Open.LeanRV64D.Functions.ext_decode experimental) dispatch selected := by
  have branch (d i j : BitVec 5) : dispatch (P5b.addResult d i j) = selected d i j := by
    unfold P5b.addResult selected
    split
    · exact ntl _
    split
    · exact ntl _
    split
    · exact ntl _
    split
    · exact ntl _
    exact add _ _ _
  intro s cfg hm hc w hw
  have hd := P5d.decode_word experimental hm hc w hw
  refine ⟨hd, branch _ _ _, ?_⟩
  rw [run_bind_ok hd]
  simp only [branch]

end

open Lean Meta Parameterize

/-- Bind all P5u inputs once. Use the dispatcher's experimental function
in the decoder too. The two dispatch equalities have no state premises. -/
def proveOpen (name : Name) (decoderInput : Expr → Expr) : MetaM Unit := do
  let dispatch := mkConst (openName ``execute)
  let decode := mkConst (openName ``ext_decode)
  let goal ← forallBoundedTelescope (← inferType dispatch) (some 73) fun xs _ => do
    let some flag ← xs.findM? fun x => return (← x.fvarId!.getUserName) == ``sys_enable_experimental_extensions
      | throwError "missing experimental input"
    mkForallFVars xs (mkApp3 (mkConst ``Composes) (mkApp decode (decoderInput flag))
      (mkAppN dispatch xs) (mkConst ``selected))
  let proof ← mkFreshExprMVar goal
  let script ← `(tactic| ((iterate 73 intro); refine compose _ _ ?_ ?_ <;> intros <;> rfl))
  let (rest, _) ← Elab.runTactic proof.mvarId! script
  unless rest.isEmpty do throwError "unproved composition: {name}"
  emit (.thmDecl {name, levelParams := [], type := goal, value := ← instantiateMVars proof})

set_option maxHeartbeats 20000000 in
run_cmd Elab.Command.liftTermElabM (proveOpen `SpinalLean.P5j.open_word id)

/-- This link retains all the external axioms of the original generated roots. -/
theorem original_word : Composes ext_decode execute selected := by
  rw [← Add.Specialize.LeanRV64D.Functions.ext_decode, ← Add.Specialize.LeanRV64D.Functions.execute]
  apply open_word

end SpinalLean.P5j

import P5j

/-!
# P5roots: the selected P0 computation on one Lean version

This file runs unchanged on Lean 4.29.0 and on Lean 4.36.0, each with its own P5a project and its own
P5u, P5b, P5d and P5j modules. Each run proves statements about the constants that its Lean version
compiled. The report must be the same on both versions, except the axiom lines.

* `p0 w` is the P0 instruction step on one word: the pinned `ext_decode`, the nextPC setup, the pinned
  `execute` and `tick_pc ()`. P0 runs `tick_pc ()` after normal success. Here it runs after every result,
  so the observable result contains at least what P0 observes. V2 must still require normal success.
* `obs d i j s` is the interpreter result of the selected computation. It contains the result value or
  the error, and the final state.
* `obsP0 w s` is the interpreter result of `p0 w`.
* `p0_sel`: on every P0 word and every state with machine privilege and a defined `mseccfg`, `obsP0 w s`
  is `obs` of the three register fields of `w`. The proof applies the P5j
  theorem `original_word`, which rewrites with the P5u specialization links.
* `p0_sel_open`: the same for every assignment of the 73 external operations, from `open_word`.
* Two classifiers that keep only the instructions of a sample. The kernel refutes each of them on a P0
  word outside its sample.

`Roots.lean` relates the selected computation of the two versions in the Lean 4.36.0 kernel.
-/

open Lean Elab
open LeanRV64D LeanRV64D.Functions Sail.ArchSem SpinalLean.Riscv

set_option maxRecDepth 100000
set_option Elab.async false
set_option autoImplicit false

namespace SpinalLean.P5roots

noncomputable section

/-- P0 runs `tick_pc ()` after normal success. This runs it after every result and keeps the result. -/
def retire (r : ExecutionResult) : SailM ExecutionResult :=
  tick_pc () >>= fun _ => pure r

/-- The P0 instruction step on one word from the independent image. -/
def p0 (w : BitVec 32) : SailM ExecutionResult :=
  (ext_decode w >>= fun x => P5a.preparePC >>= fun _ => execute x) >>= retire

/-- The observable result of the P0 step: value or error, and the final state. -/
def obsP0 (w : BitVec 32) (s : State) : EStateM.Result (Sail.Error exception) State ExecutionResult :=
  run (p0 w) s

/-- The selected computation of P5j, followed by the same `tick_pc ()`. -/
def sel (d i j : BitVec 5) : SailM ExecutionResult :=
  (P5a.preparePC >>= fun _ => P5j.selected d i j) >>= retire

/-- The observable result of the selected computation: value or error, and the final state. -/
def obs (d i j : BitVec 5) (s : State) : EStateM.Result (Sail.Error exception) State ExecutionResult :=
  run (sel d i j) s

/-- Equal interpreter results stay equal after the same continuation. -/
theorem run_bind_congr {α β : Type} {x y : SailM α} {s : State} (f : α → SailM β)
    (h : run x s = run y s) : run (x >>= f) s = run (y >>= f) s := by
  rw [run_bind, run_bind, h]

/-- Any decoder and dispatcher that compose to the selected computation give `obs`. -/
theorem compose_run {D : BitVec 32 → SailM instruction} {E : instruction → SailM ExecutionResult}
    (h : P5j.Composes D E P5j.selected) {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (w : BitVec 32) (hw : w &&& 0xfe00707f = 0x33) :
    run ((D w >>= fun x => P5a.preparePC >>= fun _ => E x) >>= retire) s =
      obs (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20) s :=
  run_bind_congr retire (h hm hc w hw).2.2

/-- The P0 step equals the selected computation on every P0 word and every allowed state. -/
theorem p0_sel {s : State} {cfg : BitVec 64}
    (hm : s.regs.get? Register.cur_privilege = some Privilege.Machine)
    (hc : s.regs.get? Register.mseccfg = some cfg) (w : BitVec 32) (hw : w &&& 0xfe00707f = 0x33) :
    obsP0 w s = obs (w.extractLsb 11 7) (w.extractLsb 19 15) (w.extractLsb 24 20) s :=
  compose_run P5j.original_word hm hc w hw

end

-- `p0_sel_open`: the open decoder and dispatcher of P5u with all 73 external operations as arguments,
-- in the order of `open_word`. The decoder gets the dispatcher's experimental input.
run_cmd Command.liftTermElabM do
  let some (.thmInfo info) := (← getEnv).find? ``P5j.open_word | throwError "missing open_word"
  let (type, value) ← Meta.forallBoundedTelescope info.type (some 73) fun xs body => do
    unless xs.size == 73 do throwError "open_word has {xs.size} arguments"
    let #[decode, dispatch, _] := body.getAppArgs | throwError "unexpected open_word"
    let stmt ← Meta.withLocalDeclD `s (mkConst ``SpinalLean.Riscv.State) fun s => do
      Meta.withLocalDeclD `cfg (mkApp (mkConst ``BitVec) (mkRawNatLit 64)) fun cfg => do
      let goal ← Meta.inferType (mkAppN (mkConst ``compose_run)
        #[decode, dispatch, mkAppN (mkConst ``P5j.open_word) xs, s, cfg])
      Meta.mkForallFVars #[s, cfg] goal
    let proof ← Meta.withLocalDeclD `s (mkConst ``SpinalLean.Riscv.State) fun s => do
      Meta.withLocalDeclD `cfg (mkApp (mkConst ``BitVec) (mkRawNatLit 64)) fun cfg => do
      Meta.mkLambdaFVars #[s, cfg] (mkAppN (mkConst ``compose_run)
        #[decode, dispatch, mkAppN (mkConst ``P5j.open_word) xs, s, cfg])
    return (← Meta.mkForallFVars xs stmt, ← Meta.mkLambdaFVars xs proof)
  Parameterize.emit (.thmDecl { name := `SpinalLean.P5roots.p0_sel_open, levelParams := [], type, value })

noncomputable section

/-! ## Samples

A sample of P0 words exercises some instructions only. A classifier that keeps only those instructions
as reachable drops the others from the selected computation. These are the two such computations. -/

/-- The README sample `add x1, x1, x2` (`0x002080b3`) uses no hint. This drops the four NTL branches. -/
def onlyAdd (d i j : BitVec 5) : SailM ExecutionResult :=
  execute_RTYPE (.Regidx j) (.Regidx i) (.Regidx d) .ADD

/-- The sample `ntl.p1` (`0x00200033`) uses no ordinary ADD. This drops the ADD clause. -/
def onlyHint (_d _i _j : BitVec 5) : SailM ExecutionResult :=
  pure (execute_NTL .NTL_P1)

/-- The observable result that a classifier with the `onlyAdd` sample would select. -/
def obsOnlyAdd (d i j : BitVec 5) (s : State) : EStateM.Result (Sail.Error exception) State ExecutionResult :=
  run ((P5a.preparePC >>= fun _ => onlyAdd d i j) >>= retire) s

/-- The observable result that a classifier with the `onlyHint` sample would select. -/
def obsOnlyHint (d i j : BitVec 5) (s : State) : EStateM.Result (Sail.Error exception) State ExecutionResult :=
  run ((P5a.preparePC >>= fun _ => onlyHint d i j) >>= retire) s

/-- Distinguish an immediate result from a computation with an effect. -/
def isPure {α : Type} (m : SailM α) : Bool :=
  match (m : FreeM _ α) with
  | .pure _ => true
  | .impure _ _ => false

/-- A register file with the two registers that P5j requires. No other register is present. -/
def machineState : State :=
  { regs := ((∅ : Std.ExtDHashMap Register RegisterType).insert Register.cur_privilege Privilege.Machine).insert
      Register.mseccfg 0#64
    mem := ∅, tags := (), cycleCount := 0, sailOutput := #[] }

theorem machine_privilege : machineState.regs.get? Register.cur_privilege = some Privilege.Machine := by
  simp [machineState, Std.ExtDHashMap.get?_insert]

theorem machine_mseccfg : machineState.regs.get? Register.mseccfg = some 0#64 := by
  simp [machineState]

/-- The dispatch of `ntl.p1` is an immediate result. The ADD clause reads a register first. -/
theorem hint_pure : isPure (execute (P5b.addResult 0 0 2)) = true := by decide
theorem add_x0_effect : isPure (onlyAdd 0 0 2) = false := by decide
theorem add_x1_effect : isPure (execute (P5b.addResult 1 1 2)) = false := by decide
theorem hint_x1_pure : isPure (onlyHint 1 1 2) = true := by decide

/-- The sample `add x1, x1, x2` does not describe P0: the word `ntl.p1` dispatches to a hint. -/
theorem sample_add_rejected : ¬ P5j.Composes ext_decode execute onlyAdd := by
  intro h
  have e : isPure (execute (P5b.addResult 0 0 2)) = isPure (onlyAdd 0 0 2) :=
    congrArg isPure (h machine_privilege machine_mseccfg 0x00200033 (by decide)).2.1
  rw [hint_pure, add_x0_effect] at e
  exact Bool.noConfusion e

/-- The sample `ntl.p1` does not describe P0: the word `add x1, x1, x2` dispatches to the ADD clause. -/
theorem sample_hint_rejected : ¬ P5j.Composes ext_decode execute onlyHint := by
  intro h
  have e : isPure (execute (P5b.addResult 1 1 2)) = isPure (onlyHint 1 1 2) :=
    congrArg isPure (h machine_privilege machine_mseccfg 0x002080b3 (by decide)).2.1
  rw [add_x1_effect, hint_x1_pure] at e
  exact Bool.noConfusion e

end

/-! ## Report -/

def foundations : List Name := [``propext, ``Classical.choice, ``Quot.sound]

/-- The specialization links of P5u that a proof uses, through the local theorems it uses. -/
partial def linksIn (env : Environment) (root : Name) : Array Name := Id.run do
  let mut seen : NameSet := {}
  let mut todo := #[root]
  let mut links := #[]
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if seen.contains n then continue
    seen := seen.insert n
    if (`SpinalLean.Add.Specialize).isPrefixOf n then links := links.push n; continue
    unless (`SpinalLean).isPrefixOf n do continue
    let some c := env.find? n | continue
    todo := todo ++ c.getUsedConstantsAsSet.toArray
  return links.qsort (·.toString < ·.toString)

run_cmd Command.liftTermElabM do
  let env ← getEnv
  let external := ((← collectAxioms ``execute).filter (!foundations.contains ·)).qsort (·.toString < ·.toString)
  unless external.size == 73 do throwError "execute has {external.size} external operations"
  IO.println s!"MODEL execute: {external.size} external operations"
  for (n, role, wantExternal) in [
      (``obs, "OBS obs: the selected computation, its axioms", false),
      (``compose_run, "COMPOSE compose_run: any composing decoder and dispatcher give obs", false),
      (``p0_sel_open, "PROVED p0_sel_open: every assignment of the 73 external operations, every P0 word", false),
      (``p0_sel, "PROVED p0_sel: the pinned ext_decode and execute, every P0 word", true),
      (``sample_add_rejected, "REJECTED sample add x1, x1, x2: the word ntl.p1 dispatches to a hint", true),
      (``sample_hint_rejected, "REJECTED sample ntl.p1: the word add x1, x1, x2 dispatches to the ADD clause", true)] do
    let axioms := ((← collectAxioms n).qsort (·.toString < ·.toString))
    let ext := axioms.filter (!foundations.contains ·)
    if wantExternal then
      unless ext == external do throwError "{n} has the external axioms {ext}, not those of execute"
    else
      unless ext.isEmpty do throwError "{n} uses the external axioms {ext}"
    IO.println role
    IO.println s!"  AXIOMS {n.componentsRev.head!}: {(axioms.filter foundations.contains).toList} and {ext.size} external operations"
  -- The specialization links that carry the original operations into p0_sel.
  for n in [``p0_sel_open, ``p0_sel] do
    IO.println s!"LINKS {n.componentsRev.head!}: {(linksIn env n).toList}"

end SpinalLean.P5roots

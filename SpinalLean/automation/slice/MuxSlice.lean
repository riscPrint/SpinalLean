import HardwareEq

/-! T2. Reduce a fixed selector. Never assume the value of a live selector.
The result states an equality with the original hardware function. Matching
the independent specification is still a separate obligation. -/
namespace SpinalLean.MuxSlice
open Lean Meta HardwareEq

/-- Expand only the specified generated module. Project fields of its
structures before testing whether a selector is closed. A record can hold
both a fixed control and symbolic operands. -/
private def expand (ns : Name) (e : Expr) : MetaM TransformStep := do
  if ns.isAnonymous then return .continue
  if let .proj s _ _ := e then
    if ns.isPrefixOf s then
      if let some field ← reduceProj? e then return .visit field
  if let .const n _ := e.getAppFn then
    if ns.isPrefixOf n then
      if let some body ← unfoldDefinition? e then
        return .visit (← zetaReduce body)
  return .continue

/-- Decide the same Boolean the conditional uses, including its original
decidability instance. Leave a symbolic or irreducible test intact. -/
private partial def select (ns : Name) (e : Expr) : MetaM TransformStep := do
  let (test, yes, no) ←
    if e.isAppOfArity ``ite 5 then
      let a := e.getAppArgs
      pure (mkApp2 (mkConst ``Decidable.decide) a[1]! a[2]!, a[3]!, a[4]!)
    else if e.isAppOfArity ``cond 4 then
      let a := e.getAppArgs
      pure (a[1]!, a[2]!, a[3]!)
    else return ← expand ns e
  -- A fixed inner selector can make the outer selector closed.
  let test ← Meta.transform test (pre := select ns)
  if test.hasFVar || test.hasMVar || test.hasLooseBVars then return .continue
  let b ← withTransparency .all (whnf test)
  if b.isConstOf ``Bool.true then return .visit yes
  if b.isConstOf ``Bool.false then return .visit no
  return .continue

/-- Check an unrestricted bridge to a candidate slice. The T0 binding fixes
the hardware and the operand order. The candidate cannot change the controls.
A failure to reduce the equality leaves the obligation open. -/
def certify (ports : Binding) (request : Request) (candidate claim : Name) : MetaM Unit := do
  let cut := { request with reference := candidate }
  let goal ← reconstruct ports cut
  let proof ← forallTelescope goal fun xs body => do
    let some (_, original, reduced) := body.eq? | throwError "expected hardware equality"
    unless ← withTransparency .all (isDefEq original reduced) do
      throwError "cannot certify mux slice {candidate} for {ports.model}"
    mkLambdaFVars xs (← mkEqRefl original)
  withOptions (Elab.async.set · false) do
    addDecl (.thmDecl { name := claim, type := goal, value := proof, levelParams := [] })
  HardwareEq.check ports cut claim

/-- Work on the hardware side of the recipient's goal only. Inline its outer
definition and local lets. Visit the chosen arm of a closed mux and both arms
of any mux whose selector remains live. The new definition and its proof
have fresh names. The original request still needs a proof. -/
def generate (ports : Binding) (request : Request) (candidate claim : Name)
    (generatedModule : Name := .anonymous) : MetaM Unit := do
  let goal ← reconstruct ports request
  let model ← getConstInfo ports.model
  let (ty, value) ← forallTelescope goal fun xs eq => do
    let some (out, original, _) := eq.eq? | throwError "expected hardware equality"
    let body ← zetaReduce (model.value!.beta original.getAppArgs)
    let removed ← IO.mkRef false
    let reduced ← Meta.transform body (pre := fun term => do
      let step ← select generatedModule term
      if let .visit _ := step then
        if term.isAppOfArity ``ite 5 || term.isAppOfArity ``cond 4 then removed.set true
      return step)
    unless ← removed.get do throwError "no fixed mux in {ports.model}"
    return (← mkForallFVars xs out, ← mkLambdaFVars xs reduced)
  withOptions (Elab.async.set · false) do
    addDecl (.defnDecl {
      name := candidate, type := ty, value, levelParams := []
      hints := .abbrev, safety := .safe })
  certify ports request candidate claim

end SpinalLean.MuxSlice

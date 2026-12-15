import Lean

/-!
The approved request, the recipient's binding and the package manifest.
Every object is closed: an unknown or missing key is an error.
-/

namespace SpinalLeanChecker
open Lean

/-- Return `keys` of a JSON object. Reject any other key set. -/
def closedObj (what : String) (keys : List String) (j : Json) : Except String (List Json) := do
  let obj ← j.getObj?
  let found := obj.toList.map (·.1)
  unless found.length == keys.length && keys.all found.contains do
    throw s!"{what}: expected exactly the keys {keys}, found {found}"
  keys.mapM j.getObjVal?

def optionalString (j : Json) : Except String (Option String) :=
  if j.isNull then return none else some <$> j.getStr?

structure Requirement where
  id : String
  fn : Nat
  dw : Nat
  reference : Name

structure Source where
  repository : String
  revision : String
  cls : String
  deriving BEq

structure Contract where
  id : String
  scope : String
  source : Source
  in1 : Nat
  in2 : Nat
  fn : Nat
  dw : Nat
  out : Nat
  requirements : Array Requirement
  evidence : Array String

def knownEvidence : List String :=
  ["sail-semantics", "model-result", "rtl-correspondence", "independent-replay"]

private def parseSource (j : Json) : Except String Source := do
  let [a, b, c] ← closedObj "source" ["repository", "revision", "class"] j | throw "source"
  return { repository := ← a.getStr?, revision := ← b.getStr?, cls := ← c.getStr? }

def parseContract (j : Json) : Except String Contract := do
  let [id, scope, source, ports, universal, restrictions, reqs, evidence] ← closedObj "contract"
    ["id", "scope", "source", "ports", "universal", "operandRestrictions", "requirements",
     "requiredEvidence"] j | throw "contract"
  let [in1, in2, fn, dw, out] ← closedObj "ports" ["in1", "in2", "fn", "dw", "out"] ports
    | throw "ports"
  let fnW ← fn.getNat?
  let dwW ← dw.getNat?
  unless (← universal.getArr?) == #[.str "in1", .str "in2"] do
    throw "universal must be exactly in1 and in2"
  unless (← restrictions.getArr?).isEmpty do throw "operand restrictions are not permitted"
  let requirements ← (← reqs.getArr?).mapM fun r => do
    let [id, fn, dw, result, reference] ← closedObj "requirement"
      ["id", "fn", "dw", "result", "reference"] r | throw "requirement"
    unless (← result.getStr?) == "out" do throw "the observed result must be the out port"
    let r : Requirement := { id := ← id.getStr?, fn := ← fn.getNat?, dw := ← dw.getNat?,
                             reference := (← reference.getStr?).toName }
    unless r.fn < 2 ^ fnW && r.dw < 2 ^ dwW do throw s!"{r.id}: a control value is too wide"
    return r
  let ids := requirements.toList.map (·.id)
  if ids.isEmpty || ids.eraseDups.length != ids.length then
    throw "requirements must be non-empty and unique"
  let evidence ← (← evidence.getArr?).mapM (·.getStr?)
  unless evidence.size == knownEvidence.length && knownEvidence.all evidence.contains do
    throw s!"requiredEvidence must be exactly {knownEvidence}"
  return { id := ← id.getStr?, scope := ← scope.getStr?, source := ← parseSource source
           in1 := ← in1.getNat?, in2 := ← in2.getNat?, fn := fnW, dw := dwW, out := ← out.getNat?
           requirements, evidence }

/-- The recipient's statement of what is checked. The package cannot supply it. -/
structure Binding where
  contractSha : String
  source : Source
  parameters : Json
  rtlSha : String
  top : String
  /-- Contract port name to RTL port name. -/
  ports : List (String × String)
  modelSha : String
  /-- `null` if the run has no reference. -/
  referenceSha : Option String
  leanVersion : String
  leanGithash : String

def parseBinding (j : Json) : Except String Binding := do
  let [schema, contractSha, source, parameters, rtl, modelSha, referenceSha, lean] ←
    closedObj "binding" ["schema", "contractSha256", "source", "parameters", "rtl", "modelSha256",
      "referenceSha256", "lean"] j | throw "binding"
  unless (← schema.getStr?) == "spinallean.binding.v1" do throw "unknown binding schema"
  let [rtlSha, top, ports] ← closedObj "rtl" ["sha256", "top", "ports"] rtl | throw "rtl"
  let portNames := ["in1", "in2", "fn", "dw", "out"]
  let ports ← closedObj "rtl.ports" portNames ports
  let [version, githash] ← closedObj "lean" ["version", "githash"] lean | throw "lean"
  return { contractSha := ← contractSha.getStr?, source := ← parseSource source, parameters
           rtlSha := ← rtlSha.getStr?, top := ← top.getStr?
           ports := portNames.zip (← ports.mapM (·.getStr?))
           modelSha := ← modelSha.getStr?, referenceSha := ← optionalString referenceSha
           leanVersion := ← version.getStr?, leanGithash := ← githash.getStr? }

/-- The identities that a package says it was built against. They can only cause a rejection. -/
structure Manifest where
  contractSha : String
  rtlSha : String
  modelSha : String
  referenceSha : Option String

def parseManifest (j : Json) : Except String Manifest := do
  let [schema, c, r, m, s] ← closedObj "manifest"
    ["schema", "contractSha256", "rtlSha256", "modelSha256", "referenceSha256"] j
    | throw "manifest"
  unless (← schema.getStr?) == "spinallean.package.v1" do throw "unknown manifest schema"
  return { contractSha := ← c.getStr?, rtlSha := ← r.getStr?, modelSha := ← m.getStr?
           referenceSha := ← optionalString s }

end SpinalLeanChecker

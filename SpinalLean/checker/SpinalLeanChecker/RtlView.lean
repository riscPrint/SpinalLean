import SpinalLeanRtl.Audit
import SpinalLeanChecker.Contract
import SpinalLeanChecker.Sha256
import SpinalLeanChecker.Rtl

/-!
The RTL view that the frontend in `SpinalLean/rtl` makes from the recipient's Verilog.

The view is an export of kernel terms. `netlist` holds the Yosys netlist as data, `out` is the
function of the observed port, and `correspondence` connects the two. This file reads the netlist
back from the checked kernel term, repeats the audit against the Yosys JSON, and builds the exact
statement that `correspondence` must have. It does not decide anything about a proof package.
-/

namespace SpinalLeanChecker.RtlView
open Lean SpinalLean.Rtl

/-! ## The frontend that this checker was built with -/

/-- The path and hash of the cell semantics at build time. -/
elab "built_semantics%" : term => do
  let path ← IO.FS.realPath (← findOLean `SpinalLeanRtl.Semantics)
  let hash := sha256 (← IO.FS.readBinFile path)
  return mkApp4 (mkConst ``Prod.mk [0, 0]) (mkConst ``String) (mkConst ``String)
    (mkStrLit path.toString) (mkStrLit hash)

def semantics : String × String := built_semantics%

/-- The library root, `<project>/.lake/build/lib/lean`. -/
def library : System.FilePath :=
  ((System.FilePath.mk semantics.1).parent.bind (·.parent)).getD "."

/-- The `SpinalLean/rtl` project. -/
def project : System.FilePath := library / ".." / ".." / ".." / ".."

/-! ## The approved physical port map -/

structure Port where
  /-- The Lean function or argument name. -/
  name : String
  port : String
  width : Nat

structure PortMap where
  top : String
  inputs : List Port
  outputs : List Port
  unobserved : List Port

def parsePortMap (j : Json) : Except String PortMap := do
  let [schema, top, ins, outs, hidden] ← closedObj "port map"
    ["schema", "top", "inputs", "outputs", "unobserved"] j | throw "port map"
  unless (← schema.getStr?) == "spinallean.rtl-binding.v1" do throw "unknown port map schema"
  let full (j : Json) : Except String Port := do
    let [n, p, w] ← closedObj "port" ["name", "port", "width"] j | throw "port"
    return { name := ← n.getStr?, port := ← p.getStr?, width := ← w.getNat? }
  let bare (j : Json) : Except String Port := do
    let [p, w] ← closedObj "port" ["port", "width"] j | throw "port"
    let p ← p.getStr?
    return { name := "unobserved_" ++ p, port := p, width := ← w.getNat? }
  return { top := ← top.getStr?, inputs := (← (← ins.getArr?).mapM full).toList
           outputs := (← (← outs.getArr?).mapM full).toList
           unobserved := (← (← hidden.getArr?).mapM bare).toList }

/-- The map must give exactly the contract ports, in the argument order of `Rtl.hardwareType`. It
must agree with the recipient's binding. -/
def PortMap.matches (m : PortMap) (c : Contract) (b : Binding) : Bool :=
  let key (p : Port) := (p.name, p.width)
  m.inputs.map key == [("fn", c.fn), ("dw", c.dw), ("in1", c.in1), ("in2", c.in2)] &&
  m.outputs.map key == [("out", c.out)] && m.top == b.top &&
  (m.inputs ++ m.outputs).all fun p => b.ports.lookup p.name == some p.port

/-! ## Netlist values from kernel terms -/

abbrev R := ReaderT Kernel.Environment (Except String)

/-- The constructor or function at the head. Unfold a definition that stands alone, such as `c7`. -/
partial def view (e : Expr) : R (Name × Array Expr) := do
  let e := e.consumeMData
  -- Lean writes long list literals with `let`.
  if let .letE _ _ v b _ := e then return ← view (b.instantiate1 v)
  let .const n _ := e.getAppFn | throw s!"unexpected term {e}"
  if e.isConst then
    if let some (.defnInfo d) := (← read).find? n then return ← view d.value
  return (n, e.getAppArgs)

def nat (e : Expr) : R Nat := do
  if let .lit (.natVal n) := e.consumeMData then return n
  let (``OfNat.ofNat, #[_, .lit (.natVal n), _]) ← view e | throw s!"not a numeral: {e}"
  return n

def string (e : Expr) : R String := do
  let .lit (.strVal s) := e.consumeMData | throw s!"not a string: {e}"
  return s

def bool (e : Expr) : R Bool := do
  match ← view e with
  | (``true, _) => return true
  | (``false, _) => return false
  | _ => throw s!"not a Boolean: {e}"

partial def list (item : Expr → R α) (e : Expr) : R (List α) := do
  match ← view e with
  | (``List.nil, _) => return []
  | (``List.cons, #[_, x, xs]) => return (← item x) :: (← list item xs)
  | _ => throw s!"not a list: {e}"

def pair (a : Expr → R α) (b : Expr → R β) (e : Expr) : R (α × β) := do
  let (``Prod.mk, #[_, _, x, y]) ← view e | throw s!"not a pair: {e}"
  return (← a x, ← b y)

partial def anySig (e : Expr) : R ((w : Nat) × Sig w) := do
  match ← view e with
  | (``Sig.const, #[w, v]) => let w ← nat w; return ⟨w, .const w (← nat v)⟩
  | (``Sig.net, #[id, w]) => let w ← nat w; return ⟨w, .net (← nat id) w⟩
  | (``Sig.slice, #[id, w, lo, len, _]) =>
    let w ← nat w
    let lo ← nat lo
    let len ← nat len
    if h : lo + len ≤ w then return ⟨len, .slice (← nat id) w lo len h⟩ else throw "slice out of range"
  | (``Sig.cat, #[_, _, hi, lo]) =>
    let ⟨_, hi⟩ ← anySig hi
    let ⟨_, lo⟩ ← anySig lo
    return ⟨_, .cat hi lo⟩
  | (``Sig.rep, #[_, n, s]) => let ⟨_, s⟩ ← anySig s; return ⟨_, .rep (← nat n) s⟩
  | _ => throw s!"not a connection: {e}"

def sig (w : Nat) (e : Expr) : R (Sig w) := do
  let ⟨w', s⟩ ← anySig e
  if h : w' = w then return h ▸ s else throw s!"a connection has width {w'}, expected {w}"

def unOps : List UnOp :=
  [.pos, .not, .neg, .reduceAnd, .reduceOr, .reduceXor, .reduceXnor, .logicNot]
def binOps : List BinOp :=
  [.and, .or, .xor, .xnor, .add, .sub, .logicAnd, .logicOr, .eq, .ne, .lt, .le, .gt, .ge,
   .shl, .shr, .sshr]

def opName [Repr α] (op : α) : Name := (reprStr op).toName

def operator [Repr α] (ops : List α) (e : Expr) : R α := do
  let (n, _) ← view e
  let some op := ops.find? (opName · == n) | throw s!"unknown operator {n}"
  return op

def cell (e : Expr) : R Cell := do
  match ← view e with
  | (``Cell.un, #[n, op, s, y, wy, wa, a]) =>
    return .un (← string n) (← operator unOps op) (← bool s) (← nat y) (← nat wy) (← sig (← nat wa) a)
  | (``Cell.bin, #[n, op, s, y, wy, wa, wb, a, b]) =>
    return .bin (← string n) (← operator binOps op) (← bool s) (← nat y) (← nat wy)
      (← sig (← nat wa) a) (← sig (← nat wb) b)
  | (``Cell.mux, #[n, y, w, a, b, s]) =>
    let w ← nat w
    return .mux (← string n) (← nat y) w (← sig w a) (← sig w b) (← sig 1 s)
  | (``Cell.pmux, #[n, y, w, a, arms]) =>
    let w ← nat w
    return .pmux (← string n) (← nat y) w (← sig w a) (← list (pair (sig 1) (sig w)) arms)
  | _ => throw s!"not a cell: {e}"

def outPort (e : Expr) : R SpinalLean.Rtl.Port := do
  let (``SpinalLean.Rtl.Port.mk, #[n, w, s]) ← view e | throw s!"not a port: {e}"
  let w ← nat w
  return { name := ← string n, width := w, sig := ← sig w s }

def netlist (e : Expr) : R Netlist := do
  let (``Netlist.mk, #[top, ins, cells, outs]) ← view e | throw "not a netlist"
  return { top := ← string top, inputs := ← list (pair string nat) ins, cells := ← list cell cells
           outputs := ← list outPort outs }

/-! ## Kernel terms from netlist values

The kernel compares the result with the term in the view, so a mistake in the reader above cannot
make the audit inspect another netlist. -/

def mkList (type : Expr) (items : List Expr) : Expr :=
  items.foldr (mkApp3 (mkConst ``List.cons [0]) type) (mkApp (mkConst ``List.nil [0]) type)

def tyPair (a b : Expr) : Expr := mkApp2 (mkConst ``Prod [0, 0]) a b
def mkPair (a b x y : Expr) : Expr := mkApp4 (mkConst ``Prod.mk [0, 0]) a b x y
def tyNat : Expr := mkConst ``Nat
def tyString : Expr := mkConst ``String
def tySig (w : Nat) : Expr := mkApp (mkConst ``Sig) (mkNatLit w)

def sigTerm : {w : Nat} → Sig w → Expr
  | _, .const w v => mkApp2 (mkConst ``Sig.const) (mkNatLit w) (mkNatLit v)
  | _, .net id w => mkApp2 (mkConst ``Sig.net) (mkNatLit id) (mkNatLit w)
  | _, .slice id w lo len _ => mkApp5 (mkConst ``Sig.slice) (mkNatLit id) (mkNatLit w) (mkNatLit lo)
      (mkNatLit len) (mkApp3 (mkConst ``Nat.le_of_ble_eq_true) (mkNatLit (lo + len)) (mkNatLit w)
        (mkApp2 (mkConst ``Eq.refl [1]) (mkConst ``Bool) (mkConst ``true)))
  | _, .cat (m := m) (n := n) hi lo =>
      mkApp4 (mkConst ``Sig.cat) (mkNatLit m) (mkNatLit n) (sigTerm hi) (sigTerm lo)
  | _, .rep (m := m) n s => mkApp3 (mkConst ``Sig.rep) (mkNatLit m) (mkNatLit n) (sigTerm s)

def cellTerm : Cell → Expr
  | .un n op s y wy (wa := wa) a => mkAppN (mkConst ``Cell.un)
      #[mkStrLit n, mkConst (opName op), toExpr s, mkNatLit y, mkNatLit wy, mkNatLit wa, sigTerm a]
  | .bin n op s y wy (wa := wa) (wb := wb) a b => mkAppN (mkConst ``Cell.bin)
      #[mkStrLit n, mkConst (opName op), toExpr s, mkNatLit y, mkNatLit wy, mkNatLit wa, mkNatLit wb,
        sigTerm a, sigTerm b]
  | .mux n y w a b s => mkAppN (mkConst ``Cell.mux)
      #[mkStrLit n, mkNatLit y, mkNatLit w, sigTerm a, sigTerm b, sigTerm s]
  | .pmux n y w a arms => mkAppN (mkConst ``Cell.pmux)
      #[mkStrLit n, mkNatLit y, mkNatLit w, sigTerm a, mkList (tyPair (tySig 1) (tySig w)) <|
        arms.map fun (s, b) => mkPair (tySig 1) (tySig w) (sigTerm s) (sigTerm b)]

def netlistTerm (nl : Netlist) : Expr :=
  mkApp4 (mkConst ``Netlist.mk) (mkStrLit nl.top)
    (mkList (tyPair tyString tyNat) <| nl.inputs.map fun (n, w) =>
      mkPair tyString tyNat (mkStrLit n) (mkNatLit w))
    (mkList (mkConst ``Cell) (nl.cells.map cellTerm))
    (mkList (mkConst ``SpinalLean.Rtl.Port) <| nl.outputs.map fun p =>
      mkApp3 (mkConst ``SpinalLean.Rtl.Port.mk) (mkStrLit p.name) (mkNatLit p.width) (sigTerm p.sig))

/-- `netlist = term`, checked by the kernel. -/
def netlistDecl (module name : Name) (nl : Netlist) : Declaration :=
  let term := netlistTerm nl
  .thmDecl {
    name, levelParams := []
    type := mkApp3 (mkConst ``Eq [1]) (mkConst ``Netlist) (mkConst (module ++ `netlist)) term
    value := mkApp2 (mkConst ``Eq.refl [1]) (mkConst ``Netlist) term }

/-! ## The required statement -/

/--
For all inputs and all observations `outs`, the netlist can show `outs` exactly when every output
port shows its named function. The names, widths and order of the ports come from the approved map.
-/
def statementDecl (module name : Name) (m : PortMap) (nl : Netlist) : Except String Declaration := do
  unless nl.top == m.top && nl.inputs == m.inputs.map (fun p => (p.port, p.width)) do
    throw "the view has another top module or other inputs than the approved port map"
  let known := m.outputs ++ m.unobserved
  unless nl.outputs.length == known.length do throw "the view has other outputs than the approved port map"
  let n := m.inputs.length
  let val := mkConst ``Val
  let width := Expr.lam `w tyNat (mkApp (mkConst ``BitVec) (.bvar 0)) .default
  let row (p : Port) (v : Expr) : Expr := mkPair tyString val (mkStrLit p.port)
    (mkApp4 (mkConst ``Sigma.mk [0, 0]) tyNat width (mkNatLit p.width) v)
  -- `outs` is bound variable 0. Input `k` is bound variable `n - k`.
  let args := (List.range n).map fun k => Expr.bvar (n - k)
  let ins := (m.inputs.zip args).map fun (p, x) => row p x
  let outs ← nl.outputs.mapM fun o => do
    let some p := known.find? fun p => p.port == o.name && p.width == o.width
      | throw s!"output {o.name} is not in the approved port map"
    return row p (mkAppN (mkConst (module ++ p.name.toName)) args.toArray)
  let rowType := tyPair tyString val
  let list := mkApp (mkConst ``List [0]) rowType
  let body := mkApp2 (mkConst ``Iff)
    (mkApp3 (mkConst ``Netlist.Runs) (mkConst (module ++ `netlist)) (mkList rowType ins) (.bvar 0))
    (mkApp3 (mkConst ``Eq [1]) list (.bvar 0) (mkList rowType outs))
  let type := m.inputs.foldr (fun p t => .forallE p.name.toName (Rtl.bv p.width) t .default)
    (.forallE `outs list body .default)
  return .thmDecl { name, levelParams := [], type, value := mkConst (module ++ `correspondence) }

/-! ## Run the frontend -/

/-- Run a tool in its own process group. `none` means that the deadline passed and the group got a
stop signal. -/
def runTool (deadline : Nat) (cmd : String) (args : Array String) (env : Array (String × Option String))
    (cwd : System.FilePath) : IO (Option (UInt32 × ByteArray × String)) := do
  let child ← IO.Process.spawn
    { cmd, args, env, cwd, stdin := .null, stdout := .piped, stderr := .piped, setsid := true }
  let out ← IO.asTask child.stdout.readBinToEnd .dedicated
  let err ← IO.asTask child.stderr.readBinToEnd .dedicated
  repeat
    if let some code ← child.tryWait then
      let text := String.fromUTF8? (← IO.ofExcept err.get)
      return some (code, ← IO.ofExcept out.get, text.getD "")
    if (← IO.monoMsNow) ≥ deadline then
      child.kill
      discard child.wait
      return none
    IO.sleep 20
  return none

/-- Remove settings that can redirect Lean to other libraries. -/
def cleanEnv : Array (String × Option String) :=
  #["LEAN_PATH", "LEAN_SRC_PATH", "LEAN_SYSROOT", "LAKE", "LAKE_HOME", "ELAN_TOOLCHAIN"].map (·, none)

/-- Reviewed source bytes. Never import cached bytecode from the installed frontend. -/
def frontendPins : List (String × String) := [
  ("__init__.py", "43f7b51a3fefd2aaf2a83b7e313b755f796f953ddea8c87e4913598493e6d162"),
  ("__main__.py", "79ee6f134c5c5193377cf9b189cbdcc3e2095e49ba9cec310114441c15a917c4"),
  ("binding.py", "84da59c6bba357cf06ffeb3724a9f0ede4212dbc770e37407bd66e97a8198abf"),
  ("cli.py", "3f11490a189b481f8b84b5e7575b30c419fe4272f10f165bfb86cf0987ecb667"),
  ("emit.py", "ae9a755974e306b24f748ecbd7b08ca07444c0fa0c89168d5771ba36f727587e"),
  ("errors.py", "27bc75d0b32dbb6810099bdbcc5a1ef8768af7145801aad1e595c84a8e10fc48"),
  ("lean.py", "5bf338d6529443f27fc3b1a72482f909918f8f084e2a0b478649aef1a4b322d7"),
  ("netlist.py", "4b21cd9ee52ece65c40eb1cd925628258a704d25181d7a14a52d73a3794ef8fb"),
  ("source.py", "8c4b2eb2bc5c019d63dfd7d4395299039c6b6b2122e8b8faa074fd3ba6936694")]

/-- Import only the verified snapshot. Lake still uses the recipient's RTL project. -/
def pythonEntry : String :=
  "import sys,pathlib; sys.path.insert(0, sys.argv.pop(1)); from spinallean_rtl import lean; " ++
  "lean.PROJECT = pathlib.Path(sys.argv.pop(1)); from spinallean_rtl.cli import main; sys.exit(main())"

end SpinalLeanChecker.RtlView

import Lean.Data.Json
import SpinalLeanRtl.Semantics

/-!
A second reader for the Yosys JSON netlist. It shares no code with the Python generator. It checks
that a Lean `Netlist` literal has exactly the ports, cells, parameters and bit connections of the
JSON file. A generator error in the literal therefore fails the audit.

The audit also applies the acceptance rules of `netlist.py` that the literal cannot show: unsigned
ports, widths from 1 to `maxWidth`, no parameters and only the attributes that Yosys adds itself.
`Lean.Json` rejects a duplicate key in any object before `check` sees the netlist.

`simulate` runs a netlist on concrete values. Only tests use it.
-/
namespace SpinalLean.Rtl
open Lean (Json)

/-- One wire: a constant or bit `off` of net `id`. -/
inductive Bit where
  | const (b : Bool)
  | net (id off : Nat)
  deriving BEq, Repr, Inhabited

/-- The bits of a connection, least significant bit first, as in the JSON file. -/
def Sig.bits : {w : Nat} → Sig w → Array Bit
  | _, .const w v => (Array.range w).map fun k => .const (v.testBit k)
  | _, .net id w => (Array.range w).map (.net id)
  | _, .slice id _ lo len _ => (Array.range len).map fun k => .net id (lo + k)
  | _, .cat hi lo => lo.bits ++ hi.bits
  | _, .rep n s => (Array.range n).foldl (fun bits _ => bits ++ s.bits) #[]

namespace Audit

abbrev M := Except String

def fields (j : Json) : M (List (String × Json)) := do
  return (← j.getObj?).toList

def ensure (b : Bool) (msg : String) : M Unit := unless b do throw msg

/-- Accepted port, operand and result widths. `netlist.py` has the same range. -/
def maxWidth : Nat := 128

def checkWidth (what : String) (w : Nat) : M Unit :=
  ensure (0 < w && w ≤ maxWidth) s!"{what} has width {w}; accepted: 1 to {maxWidth}"

/-- Yosys adds these attributes itself. The source scan rejects attributes written by the user.
The Yosys Verilog front end adds `dynports` to a module in which a `localparam` gives the range of
a port, a wire or a reg, with ANSI or non-ANSI ports. It tells `hierarchy` that port widths can depend on parameters. The source scan
rejects `parameter`, `defparam` and `#`, so nothing overrides the value, and the netlist is the same
as with a literal range. `checkModuleAttributes` accepts `dynports` only with the value 1. -/
def moduleAttributes : List String := ["top", "src", "dynports"]
def cellAttributes : List String := ["src", "full_case"]
def netAttributes : List String := ["src", "single_bit_vector", "hdlname", "unused_bits"]

def checkAttributes (what : String) (attrs : Json) (allowed : List String) : M Unit := do
  for (k, _) in ← fields attrs do
    ensure (allowed.contains k) s!"{what} has attribute {k}"

/-- The value that `write_json` writes for an attribute with the integer value 1. -/
def yosysOne : String := "00000000000000000000000000000001"

def checkModuleAttributes (attrs : Json) : M Unit := do
  checkAttributes "module" attrs moduleAttributes
  if let .ok v := attrs.getObjVal? "dynports" then
    ensure (v.getStr?.toOption == some yosysOne) s!"module attribute dynports is {v.compress}"

/-- A bound port is unsigned and has an accepted width. -/
def checkPort (ports : Json) (name : String) : M Unit := do
  let p ← ports.getObjVal? name
  if let .ok s := p.getObjVal? "signed" then
    ensure (s.getNat?.toOption == some 0) s!"port {name} is signed"
  checkWidth s!"port {name}" (← (← p.getObjVal? "bits").getArr?).size

/-- A Yosys parameter: a string of binary digits. -/
def param (ps : Json) (name : String) : M Nat := do
  let s ← (← ps.getObjVal? name).getStr?
  ensure (!s.isEmpty && s.all fun c => c == '0' || c == '1') s!"parameter {name} is not binary"
  return s.foldl (fun n c => 2 * n + (if c == '1' then 1 else 0)) 0

abbrev Drivers := Std.HashMap Nat Bit

def rawBits (j : Json) : M (Array Json) := j.getArr?

def drive (d : Drivers) (id : Nat) (bits : Array Json) : M Drivers := do
  let mut d := d
  for h : k in [0:bits.size] do
    let n ← bits[k].getNat?
    ensure (!d.contains n) s!"bit {n} has two drivers"
    d := d.insert n (.net id k)
  return d

def resolve (d : Drivers) (j : Json) : M (Array Bit) := do
  (← rawBits j).mapM fun b => match b with
    | .str "0" => pure (.const false)
    | .str "1" => pure (.const true)
    | .str s => throw s!"constant bit {s}"
    | _ => do
      let n ← b.getNat?
      match d[n]? with
      | some x => pure x
      | none => throw s!"bit {n} has no driver"

def UnOp.yosys : UnOp → List String
  | .pos => ["$pos"] | .not => ["$not"] | .neg => ["$neg"]
  | .reduceAnd => ["$reduce_and"] | .reduceOr => ["$reduce_or", "$reduce_bool"]
  | .reduceXor => ["$reduce_xor"] | .reduceXnor => ["$reduce_xnor"] | .logicNot => ["$logic_not"]

def BinOp.yosys : BinOp → String
  | .and => "$and" | .or => "$or" | .xor => "$xor" | .xnor => "$xnor"
  | .add => "$add" | .sub => "$sub" | .logicAnd => "$logic_and" | .logicOr => "$logic_or"
  | .eq => "$eq" | .ne => "$ne" | .lt => "$lt" | .le => "$le" | .gt => "$gt" | .ge => "$ge"
  | .shl => "$shl" | .shr => "$shr" | .sshr => "$sshr"

def checkNames (what : String) (j : Json) (names : List String) : M Unit := do
  let got := (← fields j).map (·.1)
  ensure (got.length == names.length && names.all got.contains && got.all names.contains) s!"{what} are {got}, not {names}"

def checkCell (d : Drivers) (c : Cell) (j : Json) : M Unit := do
  let type ← (← j.getObjVal? "type").getStr?
  let ps ← j.getObjVal? "parameters"
  let conns ← j.getObjVal? "connections"
  checkAttributes "the cell" (← j.getObjVal? "attributes") cellAttributes
  let expectPorts (want : List (String × Array Bit)) : M Unit := do
    checkNames "connections" conns ("Y" :: want.map (·.1))
    for (p, bits) in want do
      ensure ((← resolve d (← conns.getObjVal? p)) == bits) s!"port {p} differs"
    let y := c.out
    let got ← resolve d (← conns.getObjVal? "Y")
    ensure (got == (Array.range y.2).map (.net y.1)) "port Y differs"
  let expectParams (want : List (String × Nat)) : M Unit := do
    checkNames "parameters" ps (want.map (·.1))
    for (p, v) in want do
      ensure ((← param ps p) == v) s!"parameter {p} is not {v}"
  match c with
  | .un _ op s _ wy (wa := wa) a =>
    ensure ((UnOp.yosys op).contains type) s!"cell type is {type}"
    checkWidth "port A" wa
    checkWidth "port Y" wy
    expectParams [("A_SIGNED", s.toNat), ("A_WIDTH", wa), ("Y_WIDTH", wy)]
    expectPorts [("A", a.bits)]
  | .bin _ op s _ wy (wa := wa) (wb := wb) a b =>
    -- `$sshl` and `$shl` have the same meaning.
    ensure (BinOp.yosys op == type || (op == .shl && type == "$sshl")) s!"cell type is {type}"
    checkWidth "port A" wa
    checkWidth "port B" wb
    checkWidth "port Y" wy
    let shift := op matches .shl | .shr | .sshr
    expectParams [("A_SIGNED", s.toNat), ("A_WIDTH", wa),
      ("B_SIGNED", if shift then 0 else s.toNat), ("B_WIDTH", wb), ("Y_WIDTH", wy)]
    expectPorts [("A", a.bits), ("B", b.bits)]
  | .mux _ _ w a b s =>
    ensure (type == "$mux") s!"cell type is {type}"
    checkWidth "port Y" w
    expectParams [("WIDTH", w)]
    expectPorts [("A", a.bits), ("B", b.bits), ("S", s.bits)]
  | .pmux _ _ w a arms =>
    ensure (type == "$pmux") s!"cell type is {type}"
    checkWidth "port Y" w
    ensure (!arms.isEmpty) "port S has width 0"
    expectParams [("WIDTH", w), ("S_WIDTH", arms.length)]
    expectPorts [("A", a.bits), ("B", (arms.map (·.2.bits)).foldl (· ++ ·) #[]),
      ("S", (arms.map (·.1.bits)).foldl (· ++ ·) #[])]

def check (nl : Netlist) (design : Json) : M Unit := do
  ensure nl.wellFormed "the Lean netlist is not well formed"
  let mods ← design.getObjVal? "modules"
  checkNames "modules" mods [nl.top]
  let m ← mods.getObjVal? nl.top
  for (k, v) in ← fields m do
    if ["memories", "processes"].contains k then
      ensure ((← fields v).isEmpty) s!"module has {k}"
    else if k == "parameter_default_values" then
      -- The source scan rejects `parameter`. A top module with parameters is outside the subset.
      ensure ((← fields v).isEmpty) "module has parameters"
    else if k == "attributes" then
      checkModuleAttributes v
    else
      ensure (["attributes", "ports", "cells", "netnames", "parameter_default_values"].contains k)
        s!"unknown module section {k}"
  let ports ← m.getObjVal? "ports"
  let cells ← m.getObjVal? "cells"
  checkNames "ports" ports (nl.inputs.map (·.1) ++ nl.outputs.map (·.name))
  checkNames "cells" cells (nl.cells.map Cell.name)
  for name in nl.inputs.map (·.1) ++ nl.outputs.map (·.name) do
    checkPort ports name
  -- Collect the drivers: input ports first, then cell outputs.
  let mut d : Drivers := {}
  let mut id := 0
  for (name, w) in nl.inputs do
    let p ← ports.getObjVal? name
    ensure ((← (← p.getObjVal? "direction").getStr?) == "input") s!"port {name} is not an input"
    let bits ← rawBits (← p.getObjVal? "bits")
    ensure (bits.size == w) s!"port {name} has width {bits.size}"
    d ← drive d id bits
    id := id + 1
  for c in nl.cells do
    let y ← (← (← cells.getObjVal? c.name).getObjVal? "connections").getObjVal? "Y"
    d ← drive d c.out.1 (← rawBits y)
  for c in nl.cells do
    match checkCell d c (← cells.getObjVal? c.name) with
    | .ok _ => pure ()
    | .error e => throw s!"cell {c.name}: {e}"
  for p in nl.outputs do
    let j ← ports.getObjVal? p.name
    ensure ((← (← j.getObjVal? "direction").getStr?) == "output") s!"port {p.name} is not an output"
    ensure ((← resolve d (← j.getObjVal? "bits")) == p.sig.bits) s!"output {p.name} differs"
  for (name, n) in ← fields (← m.getObjVal? "netnames") do
    let net : M Unit := do
      checkAttributes "the net" (← n.getObjVal? "attributes") netAttributes
      discard <| resolve d (← n.getObjVal? "bits")
    match net with
    | .ok _ => pure ()
    | .error e => throw s!"net {name}: {e}"

/-- Entry point: `args` is the path of the JSON netlist. -/
def main (nl : Netlist) (args : List String) : IO UInt32 := do
  let [path] := args | do IO.eprintln "usage: <netlist.json>"; return 2
  match Json.parse (← IO.FS.readFile path) >>= check nl with
  | .ok _ => IO.println s!"audit ok: {nl.cells.length} cells"; return 0
  | .error e => IO.eprintln s!"audit failed: {e}"; return 1

end Audit

/-! ### Concrete runs for tests -/

def Cell.value (env : Env) (c : Cell) : Val :=
  match c with
  | .un _ op s _ wy a => ⟨wy, op.eval s wy (a.read env)⟩
  | .bin _ op s _ wy a b => ⟨wy, op.eval s wy (a.read env) (b.read env)⟩
  | .mux _ _ w a b s => ⟨w, Op.mux (a.read env) (b.read env) (s.read env)⟩
  | .pmux _ _ w a arms => ⟨w, Op.pmux (a.read env) (readArms env arms)⟩

def simulate (nl : Netlist) (ins : List Nat) : List Nat :=
  let envOf (vals : Array Val) : Env := fun id w =>
    match vals[id]? with
    | some v => v.2.setWidth w
    | none => 0#w
  let start := ((nl.inputs.zip ins).map fun ((_, w), v) => (⟨w, BitVec.ofNat w v⟩ : Val)).toArray
  let vals := nl.cells.foldl (fun vals c => vals.push (c.value (envOf vals))) start
  nl.outputs.map fun p => (p.sig.read (envOf vals)).toNat

/-- Reads one line of decimal inputs per vector and prints the outputs. -/
partial def simulateMain (nl : Netlist) : IO Unit := do
  let stdin ← IO.getStdin
  let rec loop : IO Unit := do
    let line ← stdin.getLine
    unless line.isEmpty do
      let ins := (line.trimAscii.toString.splitOn " ").map String.toNat!
      IO.println (" ".intercalate ((simulate nl ins).map toString))
      loop
  loop

end SpinalLean.Rtl

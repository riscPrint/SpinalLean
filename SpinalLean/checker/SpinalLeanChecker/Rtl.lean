import SpinalLeanChecker.Contract

/-!
A small RTL frontend **for fixtures only**. It lowers one flat combinational Verilog module to a
Lean definition. C2 replaces it with the independent Yosys route for the Rocket RTL.

Supported: ANSI ports, `wire`, `assign`, `+`, `==`, `?:`, concatenation, replication, constant
part selects, sized literals, parentheses and `//` comments. Both sides of every operator and
assignment must have equal widths, so Verilog width extension never applies. All other input is
an error.
-/

namespace SpinalLeanChecker.Rtl
open Lean

/-! ## Term builders. Literals use the form that the Lean elaborator produces. -/

def bv (w : Nat) : Expr := mkApp (mkConst ``BitVec) (mkNatLit w)
def bvLit (w v : Nat) : Expr := mkApp2 (mkConst ``BitVec.ofNat) (mkNatLit w) (mkNatLit v)

/-! ## Tokens -/

private def isIdStart (c : Char) : Bool := c.isAlpha || c == '_'
private def isIdChar (c : Char) : Bool := c.isAlphanum || c == '_' || c == '\''

/-- Split into identifiers, literals and single characters. `==` is one token. -/
private partial def tokens : List Char → Array String → Except String (Array String)
  | [], out => .ok out
  | '/' :: '/' :: cs, out => tokens (cs.dropWhile (· != '\n')) out
  | '=' :: '=' :: cs, out => tokens cs (out.push "==")
  | c :: cs, out =>
    if c.isWhitespace then tokens cs out
    else if isIdStart c || c.isDigit then
      tokens (cs.dropWhile isIdChar) (out.push (String.ofList (c :: cs.takeWhile isIdChar)))
    else if "()[]{}:;,?+=".contains c then tokens cs (out.push c.toString)
    else .error s!"unsupported character '{c}'"

/-! ## Parser -/

private inductive Ast where
  | id (name : String)
  | slice (name : String) (hi lo : Nat)
  | lit (width value : Nat)
  | add (a b : Ast)
  | eq (a b : Ast)
  | mux (c t e : Ast)
  | cat (parts : List Ast)
  | rep (n : Nat) (a : Ast)

private abbrev P := StateT (List String) (Except String)

private def peek : P String := return (← get).headD "end of file"
private def next : P String := do
  let t :: ts ← get | throw "unexpected end of file"
  set ts
  return t
private def expect (t : String) : P Unit := do
  let t' ← next
  unless t == t' do throw s!"expected '{t}', found '{t'}'"
private def accept (t : String) : P Bool := do
  if (← peek) == t then discard next; return true else return false

private def keywords := ["module", "endmodule", "input", "output", "inout", "wire", "reg", "logic",
  "assign", "always", "initial", "signed", "parameter", "localparam", "generate", "function"]

private def ident : P String := do
  let t ← next
  unless isIdStart t.front && !t.contains '\'' && !keywords.contains t do
    throw s!"expected an identifier, found '{t}'"
  return t

private def number (what : String) (t : String) : P Nat := do
  let some n := t.toNat? | throw s!"unsupported {what} '{t}'"
  return n

private def literal (t : String) : P Ast := do
  let [w, body] := (t.splitOn "'") | throw s!"unsized literal '{t}'"
  let w ← number "literal width" w
  let base ← match body.front with
    | 'd' => pure 10 | 'h' => pure 16 | 'b' => pure 2
    | _ => throw s!"unsupported literal '{t}'"
  let digits := (body.toList.drop 1)
  if digits.isEmpty then throw s!"unsupported literal '{t}'"
  let mut v := 0
  for c in digits do
    let d := if c.isDigit then c.toNat - '0'.toNat
      else if 'a' ≤ c && c ≤ 'f' then c.toNat - 'a'.toNat + 10
      else if 'A' ≤ c && c ≤ 'F' then c.toNat - 'A'.toNat + 10 else 16
    unless d < base do throw s!"unsupported literal '{t}'"
    v := v * base + d
  unless 0 < w && v < 2 ^ w do throw s!"literal '{t}' does not fit its width"
  return .lit w v

mutual
private partial def expr : P Ast := do
  let c ← equality
  unless ← accept "?" do return c
  let t ← expr
  expect ":"
  return .mux c t (← expr)

private partial def equality : P Ast := do
  let a ← sum
  unless ← accept "==" do return a
  return .eq a (← sum)

private partial def sum : P Ast := do
  let mut a ← primary
  while ← accept "+" do a := .add a (← primary)
  return a

private partial def primary : P Ast := do
  if ← accept "(" then
    let e ← expr
    expect ")"
    return e
  if ← accept "{" then
    if let t :: "{" :: rest := ← get then
      if let some n := t.toNat? then
        set rest
        let e ← expr
        expect "}"; expect "}"
        return .rep n e
    let mut parts := [← expr]
    while ← accept "," do parts := (← expr) :: parts
    expect "}"
    return .cat parts.reverse
  if (← peek).front.isDigit then return ← literal (← next)
  let name ← ident
  unless ← accept "[" do return .id name
  let hi ← number "index" (← next)
  let lo ← if ← accept ":" then number "index" (← next) else pure hi
  expect "]"
  return .slice name hi lo
end

private def range : P Nat := do
  unless ← accept "[" do return 1
  let hi ← number "range" (← next)
  expect ":"; expect "0"; expect "]"
  return hi + 1

private structure Module where
  inputs : List (String × Nat) := []
  outputs : List (String × Nat) := []
  wires : List (String × Nat) := []
  assigns : List (String × Ast) := []

private partial def portList (m : Module) : P Module := do
  let dir ← next
  unless dir == "input" || dir == "output" do throw s!"unsupported port '{dir}'"
  discard <| accept "wire"
  let w ← range
  let p := (← ident, w)
  let m := if dir == "input" then { m with inputs := p :: m.inputs }
    else { m with outputs := p :: m.outputs }
  if ← accept "," then portList m else do expect ")"; return m

private partial def items (m : Module) : P Module := do
  match ← next with
  | "endmodule" =>
    unless (← get).isEmpty do throw "text after endmodule is not supported"
    return m
  | "wire" =>
    let w ← range
    let n ← ident
    expect ";"
    items { m with wires := (n, w) :: m.wires }
  | "assign" =>
    let n ← ident
    expect "="
    let e ← expr
    expect ";"
    items { m with assigns := (n, e) :: m.assigns }
  | t => throw s!"unsupported module item '{t}'"

/-! ## Lowering -/

private structure Ctx where
  widths : List (String × Nat)
  assigns : List (String × Ast)
  /-- RTL input name to bound variable. -/
  inputs : List (String × Expr)

/-- Cache of lowered signals. `none` marks a signal that is being lowered. -/
private abbrev L := ReaderT Ctx <| StateT (Std.HashMap String (Option Expr)) (Except String)

mutual
private partial def signal (n : String) : L (Nat × Expr) := do
  let some w := (← read).widths.lookup n | throw s!"undeclared signal '{n}'"
  if let some e := (← read).inputs.lookup n then return (w, e)
  match (← get)[n]? with
  | some (some e) => return (w, e)
  | some none => throw s!"combinational loop through '{n}'"
  | none =>
    let some a := (← read).assigns.lookup n | throw s!"'{n}' has no driver"
    modify (·.insert n none)
    let (w', e) ← lower a
    unless w == w' do throw s!"'{n}' has width {w} but its driver has width {w'}"
    modify (·.insert n (some e))
    return (w, e)

private partial def same (a b : Ast) : L (Nat × Expr × Expr) := do
  let (w, a) ← lower a
  let (w', b) ← lower b
  unless w == w' do throw s!"operand widths {w} and {w'} differ"
  return (w, a, b)

private partial def lower : Ast → L (Nat × Expr)
  | .id n => signal n
  | .lit w v => return (w, bvLit w v)
  | .slice n hi lo => do
    let (w, e) ← signal n
    unless lo ≤ hi && hi < w do throw s!"'{n}[{hi}:{lo}]' is out of range"
    let len := hi - lo + 1
    return (len, mkApp4 (mkConst ``BitVec.extractLsb') (mkNatLit w) (mkNatLit lo) (mkNatLit len) e)
  | .add a b => do
    let (w, a, b) ← same a b
    return (w, mkApp3 (mkConst ``BitVec.add) (mkNatLit w) a b)
  | .eq a b => do
    let (w, a, b) ← same a b
    let prop := mkApp3 (mkConst ``Eq [1]) (bv w) a b
    let dec := mkApp3 (mkConst ``instDecidableEqBitVec) (mkNatLit w) a b
    return (1, mkApp (mkConst ``BitVec.ofBool) (mkApp2 (mkConst ``Decidable.decide) prop dec))
  | .mux c t e => do
    let (cw, c) ← lower c
    unless cw == 1 do throw "a condition must have width 1"
    let (w, t, e) ← same t e
    let bit := mkApp3 (mkConst ``BitVec.getLsbD) (mkNatLit 1) c (mkNatLit 0)
    return (w, mkApp4 (mkConst ``cond [1]) (bv w) bit t e)
  | .cat parts => do
    let p :: ps := parts | throw "empty concatenation"
    let mut (w, e) ← lower p
    for p in ps do
      let (w', e') ← lower p
      e := mkApp4 (mkConst ``BitVec.append) (mkNatLit w) (mkNatLit w') e e'
      w := w + w'
    return (w, e)
  | .rep n a => do
    let (w, e) ← lower a
    unless 0 < n do throw "empty replication"
    return (w * n, mkApp3 (mkConst ``BitVec.replicate) (mkNatLit w) (mkNatLit n) e)
end

/-- `(fn : BitVec _) → (dw : BitVec _) → (in1 in2 : BitVec _) → BitVec _` -/
def hardwareType (c : Contract) : Expr :=
  [(`fn, c.fn), (`dw, c.dw), (`a, c.in1), (`b, c.in2)].foldr
    (fun (n, w) t => .forallE n (bv w) t .default) (bv c.out)

/-- Lower the module text to a definition of `name` with type `hardwareType`. -/
def lowerRtl (c : Contract) (name : Name) (top : String) (ports : List (String × String))
    (text : String) : Except String Declaration := do
  let toks ← tokens text.toList #[]
  let (m, _) ← (do
    expect "module"
    let n ← ident
    unless n == top do throw s!"expected top module '{top}', found '{n}'"
    expect "("
    let m ← portList {}
    expect ";"
    items m : P Module).run toks.toList
  let widths := m.inputs ++ m.outputs ++ m.wires
  let names := widths.map (·.1)
  if names.eraseDups.length != names.length then throw "a signal is declared twice"
  let driven := m.assigns.map (·.1)
  if driven.eraseDups.length != driven.length then throw "a signal has several drivers"
  for n in driven do
    if (m.inputs.lookup n).isSome then throw s!"input '{n}' is driven"
    unless names.contains n do throw s!"undeclared signal '{n}'"
  let port (n : String) : Except String String :=
    match ports.lookup n with | some p => .ok p | none => .error s!"port '{n}' is not mapped"
  let ins := [("fn", c.fn, 3), ("dw", c.dw, 2), ("in1", c.in1, 1), ("in2", c.in2, 0)]
  let inputs ← ins.mapM fun (n, w, i) => do
    let p ← port n
    unless m.inputs.lookup p == some w do throw s!"'{p}' is not an input of width {w}"
    return (p, Expr.bvar i)
  for (n, _) in m.inputs do
    if (inputs.lookup n).isNone then throw s!"input '{n}' is not covered by the contract"
  if (inputs.map (·.1)).eraseDups.length != inputs.length then throw "two ports share one input"
  let out ← port "out"
  unless m.outputs.lookup out == some c.out do throw s!"'{out}' is not an output of width {c.out}"
  let (_, body) ← ((signal out).run { widths, assigns := m.assigns, inputs }).run' {}
  let value := [(`fn, c.fn), (`dw, c.dw), (`a, c.in1), (`b, c.in2)].foldr
    (fun (n, w) t => Expr.lam n (bv w) t .default) body
  return .defnDecl { name, levelParams := [], type := hardwareType c, value
                     hints := .abbrev, safety := .safe }

end SpinalLeanChecker.Rtl

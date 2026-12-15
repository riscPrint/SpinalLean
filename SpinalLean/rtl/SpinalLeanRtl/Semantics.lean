/-
Meaning of the accepted Yosys word-level cells. This file is trusted: a wrong definition here
gives a wrong meaning to the RTL. It uses core Lean only.

A netlist is a list of equations over a valuation `Env`. The netlist does not compute anything.
It says which valuations the hardware permits. Generated files prove that the permitted valuation
exists for every input and that every permitted valuation has the stated outputs.
-/
namespace SpinalLean.Rtl

/-- The value of net `id` when read at width `w`. -/
abbrev Env := (id : Nat) → (w : Nat) → BitVec w

/-- A connection of width `w`. `cat hi lo` follows Verilog order. The type rejects width errors. -/
inductive Sig : Nat → Type where
  | const (w v : Nat) : Sig w
  | net (id w : Nat) : Sig w
  | slice (id w lo len : Nat) (h : lo + len ≤ w := by decide) : Sig len
  | cat {m n : Nat} (hi : Sig m) (lo : Sig n) : Sig (m + n)
  | rep {m : Nat} (n : Nat) (s : Sig m) : Sig (m * n)

def Sig.read (env : Env) : {w : Nat} → Sig w → BitVec w
  | _, .const w v => BitVec.ofNat w v
  | _, .net id w => env id w
  | _, .slice id w lo len _ => (env id w).extractLsb' lo len
  | _, .cat hi lo => hi.read env ++ lo.read env
  | _, .rep n s => (s.read env).replicate n

namespace Op

/-- Verilog operand extension. -/
def ext (signed : Bool) (w : Nat) {n : Nat} (a : BitVec n) : BitVec w :=
  match signed with
  | true => a.signExtend w
  | false => a.setWidth w

/-- A one-bit result, zero-extended to `wy`. -/
def flag (wy : Nat) (b : Bool) : BitVec wy := (BitVec.ofBool b).setWidth wy

def parity : {n : Nat} → BitVec n → Bool
  | n, a => (List.range n).foldl (fun p k => p ^^ a.getLsbD k) false

variable {wa wb w : Nat}

def pos (s : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := ext s wy a
def not (s : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := ~~~(ext s wy a)
def neg (s : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := -(ext s wy a)
def reduceAnd (_ : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := flag wy (a == BitVec.allOnes wa)
def reduceOr (_ : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := flag wy (a != 0#wa)
def reduceXor (_ : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := flag wy (parity a)
def reduceXnor (_ : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := flag wy (!parity a)
def logicNot (_ : Bool) (wy : Nat) (a : BitVec wa) : BitVec wy := flag wy (a == 0#wa)

def and (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy := ext s wy a &&& ext s wy b
def or (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy := ext s wy a ||| ext s wy b
def xor (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy := ext s wy a ^^^ ext s wy b
def xnor (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  ~~~(ext s wy a ^^^ ext s wy b)
def add (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy := ext s wy a + ext s wy b
def sub (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy := ext s wy a - ext s wy b

def logicAnd (_ : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (a != 0#wa && b != 0#wb)
def logicOr (_ : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (a != 0#wa || b != 0#wb)

/-- Both operands are extended to the wider one before the comparison. -/
def eq (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (ext s (max wa wb) a == ext s (max wa wb) b)
def ne (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (ext s (max wa wb) a != ext s (max wa wb) b)
def less (s : Bool) (a b : BitVec w) : Bool :=
  match s with
  | true => a.slt b
  | false => a.ult b
def lt (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (less s (ext s (max wa wb) a) (ext s (max wa wb) b))
def le (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (!less s (ext s (max wa wb) b) (ext s (max wa wb) a))
def gt (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (less s (ext s (max wa wb) b) (ext s (max wa wb) a))
def ge (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  flag wy (!less s (ext s (max wa wb) a) (ext s (max wa wb) b))

/-- The shift amount is always unsigned. `s` is the signedness of `a`. -/
def shl (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy := ext s wy a <<< b
def shr (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  (ext s (max wa wy) a >>> b).setWidth wy
def sshr (s : Bool) (wy : Nat) (a : BitVec wa) (b : BitVec wb) : BitVec wy :=
  match s with
  | true => ((ext true (max wa wy) a).sshiftRight' b).setWidth wy
  | false => shr false wy a b

/-- `s` selects `b`. -/
def mux (a b : BitVec w) (s : BitVec 1) : BitVec w := if s = 1#1 then b else a

/-- The first active arm, or `a` if no arm is active. -/
def pmux (a : BitVec w) : List (BitVec 1 × BitVec w) → BitVec w
  | [] => a
  | (s, b) :: rest => mux (pmux a rest) b s

/-- At most one select bit is active. -/
def OneHot0 : List (BitVec 1) → Prop := List.Pairwise (fun s t => ¬(s = 1#1 ∧ t = 1#1))

end Op

inductive UnOp where
  | pos | not | neg | reduceAnd | reduceOr | reduceXor | reduceXnor | logicNot
  deriving DecidableEq, Repr

inductive BinOp where
  | and | or | xor | xnor | add | sub | logicAnd | logicOr
  | eq | ne | lt | le | gt | ge | shl | shr | sshr
  deriving DecidableEq, Repr

def UnOp.eval (op : UnOp) (s : Bool) (wy : Nat) {wa : Nat} (a : BitVec wa) : BitVec wy :=
  match op with
  | .pos => Op.pos s wy a
  | .not => Op.not s wy a
  | .neg => Op.neg s wy a
  | .reduceAnd => Op.reduceAnd s wy a
  | .reduceOr => Op.reduceOr s wy a
  | .reduceXor => Op.reduceXor s wy a
  | .reduceXnor => Op.reduceXnor s wy a
  | .logicNot => Op.logicNot s wy a

def BinOp.eval (op : BinOp) (s : Bool) (wy : Nat) {wa wb : Nat} (a : BitVec wa) (b : BitVec wb) :
    BitVec wy :=
  match op with
  | .and => Op.and s wy a b
  | .or => Op.or s wy a b
  | .xor => Op.xor s wy a b
  | .xnor => Op.xnor s wy a b
  | .add => Op.add s wy a b
  | .sub => Op.sub s wy a b
  | .logicAnd => Op.logicAnd s wy a b
  | .logicOr => Op.logicOr s wy a b
  | .eq => Op.eq s wy a b
  | .ne => Op.ne s wy a b
  | .lt => Op.lt s wy a b
  | .le => Op.le s wy a b
  | .gt => Op.gt s wy a b
  | .ge => Op.ge s wy a b
  | .shl => Op.shl s wy a b
  | .shr => Op.shr s wy a b
  | .sshr => Op.sshr s wy a b

/-- One cell. `y` is the net that it drives and `name` is the Yosys cell name. -/
inductive Cell where
  | un (name : String) (op : UnOp) (signed : Bool) (y wy : Nat) {wa : Nat} (a : Sig wa)
  | bin (name : String) (op : BinOp) (signed : Bool) (y wy : Nat) {wa wb : Nat} (a : Sig wa) (b : Sig wb)
  | mux (name : String) (y w : Nat) (a b : Sig w) (s : Sig 1)
  | pmux (name : String) (y w : Nat) (a : Sig w) (arms : List (Sig 1 × Sig w))

def readArms (env : Env) {w : Nat} (arms : List (Sig 1 × Sig w)) : List (BitVec 1 × BitVec w) :=
  arms.map fun p => (p.1.read env, p.2.read env)

/-- The equation of a cell. Yosys leaves `$pmux` undefined unless at most one select is active,
so in that case the cell permits any output. -/
def Cell.Holds (env : Env) : Cell → Prop
  | .un _ op s y wy a => env y wy = op.eval s wy (a.read env)
  | .bin _ op s y wy a b => env y wy = op.eval s wy (a.read env) (b.read env)
  | .mux _ y w a b s => env y w = Op.mux (a.read env) (b.read env) (s.read env)
  | .pmux _ y w a arms =>
      Op.OneHot0 (arms.map fun p => p.1.read env) → env y w = Op.pmux (a.read env) (readArms env arms)

structure Port where
  name : String
  width : Nat
  sig : Sig width

/-- Input `k` is net `k`. Cell `k` drives net `inputs.length + k`. `Audit` checks this numbering. -/
structure Netlist where
  top : String
  inputs : List (String × Nat)
  cells : List Cell
  outputs : List Port

/-- `env` is a valuation that the hardware permits. -/
def Netlist.Valid (nl : Netlist) (env : Env) : Prop := ∀ c ∈ nl.cells, c.Holds env

theorem Netlist.Valid.cell {nl : Netlist} {env : Env} (h : nl.Valid env) (k : Nat) {c : Cell}
    (hk : nl.cells[k]? = some c) : c.Holds env := h c (List.mem_of_getElem? hk)

/-- A value with its width. -/
abbrev Val := (w : Nat) × BitVec w

def Netlist.inputValues (nl : Netlist) (env : Env) : List (String × Val) :=
  nl.inputs.zipIdx.map fun ((name, w), id) => (name, ⟨w, env id w⟩)

def Netlist.outputValues (nl : Netlist) (env : Env) : List (String × Val) :=
  nl.outputs.map fun p => (p.name, ⟨p.width, p.sig.read env⟩)

/-- The hardware can show these output values for these input values. This is the meaning of the
RTL. Generated files prove that it holds for exactly one list of outputs. -/
def Netlist.Runs (nl : Netlist) (ins outs : List (String × Val)) : Prop :=
  ∃ env, nl.Valid env ∧ nl.inputValues env = ins ∧ nl.outputValues env = outs

/-! ### Well-formed netlists

`Env` gives unrelated values at different widths of the same net. `wellFormed` therefore checks that
every read uses the width of the driver. It also checks the net numbering and that each cell reads
only earlier nets, so a netlist has no combinational loop. -/

def Sig.readsOk (widths : List Nat) (limit : Nat) : {w : Nat} → Sig w → Bool
  | _, .const w v => decide (v < 2 ^ w)
  | _, .net id w => decide (id < limit) && widths[id]? == some w
  | _, .slice id w _ _ _ => decide (id < limit) && widths[id]? == some w
  | _, .cat hi lo => hi.readsOk widths limit && lo.readsOk widths limit
  | _, .rep _ s => s.readsOk widths limit

def Cell.name : Cell → String
  | .un n .. | .bin n .. | .mux n .. | .pmux n .. => n

def Cell.out : Cell → Nat × Nat
  | .un _ _ _ y w _ | .bin _ _ _ y w _ _ | .mux _ y w _ _ _ | .pmux _ y w _ _ => (y, w)

def Cell.readsOk (widths : List Nat) (limit : Nat) : Cell → Bool
  | .un _ _ _ _ _ a => a.readsOk widths limit
  | .bin _ _ _ _ _ a b => a.readsOk widths limit && b.readsOk widths limit
  | .mux _ _ _ a b s => a.readsOk widths limit && b.readsOk widths limit && s.readsOk widths limit
  | .pmux _ _ _ a arms => a.readsOk widths limit &&
      arms.all fun p => p.1.readsOk widths limit && p.2.readsOk widths limit

def Netlist.widths (nl : Netlist) : List Nat :=
  nl.inputs.map (·.2) ++ nl.cells.map (·.out.2)

def cellsOk (widths : List Nat) : Nat → List Cell → Bool
  | _, [] => true
  | k, c :: cs => c.out.1 == k && c.readsOk widths k && cellsOk widths (k + 1) cs

def Netlist.wellFormed (nl : Netlist) : Bool :=
  cellsOk nl.widths nl.inputs.length nl.cells &&
  nl.outputs.all fun p => p.sig.readsOk nl.widths nl.widths.length

end SpinalLean.Rtl

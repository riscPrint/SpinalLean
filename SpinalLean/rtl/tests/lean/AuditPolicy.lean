import SpinalLeanRtl.Audit

/-!
Acceptance rules of the audit that a generated literal cannot show (SL-A4). Each case gives a
hand-written netlist and the JSON text that matches it bit by bit. `netlist.py` rejects every
negative case before Lean runs, so only these hand-written pairs reach the audit. `#guard` fails
the compilation when the audit result is not the expected one.
-/
namespace SpinalLean.Rtl.AuditPolicy
open Lean SpinalLean.Rtl

def obj (kvs : List (String × String)) : String :=
  "{" ++ ", ".intercalate (kvs.map fun (k, v) => s!"\"{k}\": {v}") ++ "}"

def bin (n : Nat) : String := s!"\"{String.ofList (Nat.toDigits 2 n)}\""

def port (dir : String) (bits : List Nat) : String :=
  obj [("direction", s!"\"{dir}\""), ("bits", toString bits)]

def cell (type : String) (params : List (String × Nat)) (conns : List (String × List Nat)) : String :=
  obj [("hide_name", "1"), ("type", s!"\"{type}\""), ("parameters", obj (params.map fun (k, v) => (k, bin v))),
    ("attributes", obj [("src", "\"rtl.v:1.1-1.2\"")]),
    ("connections", obj (conns.map fun (k, v) => (k, toString v)))]

def design (ports cells : List (String × String)) (extra : List (String × String) := []) : String :=
  obj [("modules", obj [("T", obj ([("attributes", obj [("top", bin 1)]), ("ports", obj ports),
    ("cells", obj cells), ("netnames", "{}")] ++ extra))])]

def audit (nl : Netlist) (text : String) : Except String Unit := Json.parse text >>= Audit.check nl

/-- The audit fails with a message that contains `msg`. -/
def rejects (nl : Netlist) (text msg : String) : Bool :=
  match audit nl text with
  | .error e => (e.splitOn msg).length > 1
  | .ok _ => false

/-! Positive control: `y = ~a`. -/

def notNl : Netlist := ⟨"T", [("a", 1)], [.un "c" .not false 1 1 (.net 0 1)], [⟨"y", 1, .net 1 1⟩]⟩
def notJson (extra : List (String × String) := []) : String :=
  design [("a", port "input" [2]), ("y", port "output" [3])]
    [("c", cell "$not" [("A_SIGNED", 0), ("A_WIDTH", 1), ("Y_WIDTH", 1)] [("A", [2]), ("Y", [3])])] extra

#guard (audit notNl (notJson)).isOk
#guard (audit notNl (notJson [("parameter_default_values", "{}")])).isOk

/-! Zero widths. -/

-- An extra input `z` without bits.
def zeroInput : Netlist :=
  ⟨"T", [("a", 1), ("z", 0)], [.un "c" .not false 2 1 (.net 0 1)], [⟨"y", 1, .net 2 1⟩]⟩
#guard rejects zeroInput (design [("a", port "input" [2]), ("z", port "input" []), ("y", port "output" [3])]
  [("c", cell "$not" [("A_SIGNED", 0), ("A_WIDTH", 1), ("Y_WIDTH", 1)] [("A", [2]), ("Y", [3])])])
  "port z has width 0"

-- An output `z` without bits.
def zeroOutput : Netlist := ⟨"T", [("a", 1)], [.un "c" .not false 1 1 (.net 0 1)],
  [⟨"y", 1, .net 1 1⟩, ⟨"z", 0, .const 0 0⟩]⟩
#guard rejects zeroOutput (design [("a", port "input" [2]), ("y", port "output" [3]), ("z", port "output" [])]
  [("c", cell "$not" [("A_SIGNED", 0), ("A_WIDTH", 1), ("Y_WIDTH", 1)] [("A", [2]), ("Y", [3])])])
  "port z has width 0"

-- A reduction of an empty operand.
def zeroOperand : Netlist :=
  ⟨"T", [("a", 1)], [.un "c" .reduceOr false 1 1 (.const 0 0)], [⟨"y", 1, .net 1 1⟩]⟩
#guard rejects zeroOperand (design [("a", port "input" [2]), ("y", port "output" [3])]
  [("c", cell "$reduce_or" [("A_SIGNED", 0), ("A_WIDTH", 0), ("Y_WIDTH", 1)] [("A", []), ("Y", [3])])])
  "cell c: port A has width 0"

-- A binary cell with an empty second operand.
def zeroB : Netlist :=
  ⟨"T", [("a", 1)], [.bin "c" .add false 1 1 (.net 0 1) (.const 0 0)], [⟨"y", 1, .net 1 1⟩]⟩
#guard rejects zeroB (design [("a", port "input" [2]), ("y", port "output" [3])]
  [("c", cell "$add" [("A_SIGNED", 0), ("A_WIDTH", 1), ("B_SIGNED", 0), ("B_WIDTH", 0), ("Y_WIDTH", 1)]
    [("A", [2]), ("B", []), ("Y", [3])])])
  "cell c: port B has width 0"

-- An unused cell without output bits.
def zeroResult : Netlist := ⟨"T", [("a", 1)],
  [.un "c" .not false 1 1 (.net 0 1), .un "d" .reduceOr false 2 0 (.net 0 1)], [⟨"y", 1, .net 1 1⟩]⟩
#guard rejects zeroResult (design [("a", port "input" [2]), ("y", port "output" [3])]
  [("c", cell "$not" [("A_SIGNED", 0), ("A_WIDTH", 1), ("Y_WIDTH", 1)] [("A", [2]), ("Y", [3])]),
   ("d", cell "$reduce_or" [("A_SIGNED", 0), ("A_WIDTH", 1), ("Y_WIDTH", 0)] [("A", [2]), ("Y", [])])])
  "cell d: port Y has width 0"

-- A zero-width `$mux`.
def zeroMux : Netlist := ⟨"T", [("a", 1)],
  [.un "c" .not false 1 1 (.net 0 1), .mux "m" 2 0 (.const 0 0) (.const 0 0) (.net 0 1)], [⟨"y", 1, .net 1 1⟩]⟩
#guard rejects zeroMux (design [("a", port "input" [2]), ("y", port "output" [3])]
  [("c", cell "$not" [("A_SIGNED", 0), ("A_WIDTH", 1), ("Y_WIDTH", 1)] [("A", [2]), ("Y", [3])]),
   ("m", cell "$mux" [("WIDTH", 0)] [("A", []), ("B", []), ("S", [2]), ("Y", [])])])
  "cell m: port Y has width 0"

-- A `$pmux` without a select.
def emptyPmux : Netlist := ⟨"T", [("a", 1)], [.pmux "c" 1 1 (.net 0 1) []], [⟨"y", 1, .net 1 1⟩]⟩
#guard rejects emptyPmux (design [("a", port "input" [2]), ("y", port "output" [3])]
  [("c", cell "$pmux" [("WIDTH", 1), ("S_WIDTH", 0)] [("A", [2]), ("B", []), ("S", []), ("Y", [3])])])
  "cell c: port S has width 0"

/-! One bit above the range. -/

def wide : Netlist :=
  ⟨"T", [("a", 129)], [.un "c" .reduceOr false 1 1 (.net 0 129)], [⟨"y", 1, .net 1 1⟩]⟩
#guard rejects wide (design [("a", port "input" ((List.range 129).map (· + 2))), ("y", port "output" [131])]
  [("c", cell "$reduce_or" [("A_SIGNED", 0), ("A_WIDTH", 129), ("Y_WIDTH", 1)]
    [("A", (List.range 129).map (· + 2)), ("Y", [131])])])
  "port a has width 129"

/-! Rules on the JSON alone. -/

#guard rejects notNl (notJson [("parameter_default_values", obj [("K", bin 3)])]) "module has parameters"
#guard rejects notNl ((notJson).replace "\"direction\": \"input\"" "\"direction\": \"input\", \"signed\": 1")
  "port a is signed"
#guard (audit notNl ((notJson).replace "\"direction\": \"input\"" "\"direction\": \"input\", \"signed\": 0")).isOk
#guard rejects notNl ((notJson).replace "\"src\": \"rtl.v" "\"keep\": \"1\", \"src\": \"rtl.v") "cell c: the cell has attribute keep"
#guard rejects notNl ((notJson).replace "\"top\":" "\"blackbox\": \"1\", \"top\":") "module has attribute blackbox"
-- Yosys adds `dynports` when a `localparam` gives a range. Only its value 1, as `write_json` writes
-- it, is accepted.
def withDynports (v : String) : String := (notJson).replace "\"top\":" s!"\"dynports\": {v}, \"top\":"
#guard (audit notNl (withDynports "\"00000000000000000000000000000001\"")).isOk
#guard rejects notNl (withDynports "\"00000000000000000000000000000010\"") "module attribute dynports is"
#guard rejects notNl (withDynports "\"1\"") "module attribute dynports is"
#guard rejects notNl (withDynports "1") "module attribute dynports is 1"
#guard rejects notNl ((notJson).replace "\"netnames\": {}"
  "\"netnames\": {\"a\": {\"hide_name\": 0, \"bits\": [2], \"attributes\": {\"init\": \"0\"}}}")
  "net a: the net has attribute init"
#guard (audit notNl ((notJson).replace "\"netnames\": {}"
  "\"netnames\": {\"a\": {\"hide_name\": 0, \"bits\": [2], \"attributes\": {\"src\": \"x\"}}}")).isOk

-- `Lean.Json` rejects a duplicate key in a nested object. The value is the same in both copies.
#guard match Json.parse ((notJson).replace "\"A_SIGNED\": \"0\"" "\"A_SIGNED\": \"0\", \"A_SIGNED\": \"0\"") with
  | .error e => (e.splitOn "duplicate object key").length > 1
  | .ok _ => false

end SpinalLean.Rtl.AuditPolicy

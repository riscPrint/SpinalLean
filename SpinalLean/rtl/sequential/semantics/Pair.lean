-- Generated from Pair.v by fixture.py. Each step is one rising edge of clk.
import Dff

namespace SpinalLean.Rtl.Dff.Pair

inductive Cell where
  | «$procdff$2»
  | «$procdff$3»

abbrev Q := State Cell (fun _ => 3)

def pair : Bank Cell (fun _ => 3) (BitVec 2) (BitVec 3 × BitVec 3) where
  d c s i := match c with
    | .«$procdff$2» => ((s .«$procdff$3»).extractLsb' 0 1) ++ (i.extractLsb' 0 1) ++ (i.extractLsb' 1 1)
    | .«$procdff$3» => (s .«$procdff$2»)
  eval s _ := ((s .«$procdff$2»), (s .«$procdff$3»))

end SpinalLean.Rtl.Dff.Pair

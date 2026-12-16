import Events
open SpinalLean.Events

def pack (a b c : Bool) : Nat := 4 * a.toNat + 2 * b.toNat + c.toNat

def main : IO Unit := do
  for row in [:512] do
    let bit := Nat.testBit row
    let old := bit 0
    let d := bit 1
    let en := bit 2
    let sync := bit 3
    let soft := bit 4
    let clk := bit 5
    let next := bit 6
    let was := bit 7
    let rst := bit 8
    if was && !rst && clk != next then continue
    let fall := edge clk next false
    let rise := edge clk next true
    let a := old && !was
    let pre := pack a old old
    let post := pack (update fall was rst en false soft a false d)
                     (update rise false false en sync soft old true d)
                     (update fall false false en false false old false a)
    IO.println s!"{row} {pre} {post}"

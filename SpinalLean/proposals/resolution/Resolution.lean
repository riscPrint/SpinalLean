/- IO1 v1. One digital net bit after settling. Every driver is explicit,
   including the one outside the design. Two active drivers that disagree
   give `conflict`, which no policy can read as a Boolean. -/
namespace SpinalLean.Resolution.V1

inductive Net where
  | floating
  | level (b : Bool)
  | conflict
  deriving DecidableEq, Repr

abbrev Drive := Bool × Bool  -- enable, data

def drive (d : Drive) : Net := if d.1 then .level d.2 else .floating

def join : Net → Net → Net
  | .floating, n => n
  | n, .floating => n
  | .level a, .level b => if a = b then .level a else .conflict
  | _, _ => .conflict

def resolve (internal : List Drive) (external : Drive) : Net :=
  (external :: internal).foldr (fun d n => join (drive d) n) .floating

-- `choose b` carries the value of one X1 witness slot for this net bit.
inductive OnFloat where
  | reject
  | choose (b : Bool)

def read (policy : OnFloat) : Net → Option Bool
  | .level b => some b
  | .floating => match policy with
    | .reject => none
    | .choose b => some b
  | .conflict => none

-- An obligation on every reachable step. Never an assumption.
def legal (policy : OnFloat) (isRead : Bool) (n : Net) : Bool :=
  n ≠ .conflict && (!isRead || (read policy n).isSome)

theorem join_comm (a b : Net) : join a b = join b a := by
  rcases a with _ | (_ | _) | _ <;> rcases b with _ | (_ | _) | _ <;> rfl

theorem join_assoc (a b c : Net) : join (join a b) c = join a (join b c) := by
  rcases a with _ | (_ | _) | _ <;> rcases b with _ | (_ | _) | _ <;>
    rcases c with _ | (_ | _) | _ <;> rfl

/-- Elaboration order and the position of the external driver do not matter. -/
theorem order {a b : List Drive} {x y : Drive} (h : (x :: a).Perm (y :: b)) :
    resolve a x = resolve b y := by
  unfold resolve
  generalize x :: a = l at h ⊢
  generalize y :: b = r at h ⊢
  induction h with
  | nil => rfl
  | cons _ _ ih => simp [ih]
  | swap d e l =>
    simp only [List.foldr_cons]
    rw [← join_assoc, ← join_assoc, join_comm (drive e)]
  | trans _ _ p q => exact p.trans q

/-- Full meaning of `resolve`, stated as two questions about active drivers. -/
def spec (ds : List Drive) : Net :=
  match ds.contains (true, false), ds.contains (true, true) with
  | false, false => .floating
  | true, false => .level false
  | false, true => .level true
  | true, true => .conflict

theorem exact (ds : List Drive) (x : Drive) : resolve ds x = spec (x :: ds) := by
  unfold resolve
  generalize x :: ds = l
  induction l with
  | nil => rfl
  | cons d l ih =>
    rw [List.foldr_cons, ih]
    unfold spec
    rw [List.contains_cons, List.contains_cons]
    rcases d with ⟨_ | _, _ | _⟩ <;>
      cases l.contains (true, false) <;> cases l.contains (true, true) <;> rfl

/-- No external driver can repair an internal conflict. -/
theorem persists (ds : List Drive) (x : Drive)
    (h : resolve ds (false, false) = .conflict) : resolve ds x = .conflict := by
  have e (y : Drive) : resolve ds y = join (drive y) (resolve ds (false, false)) := by
    simp [resolve, drive, join]
  rw [e x, h]
  rcases x with ⟨_ | _, _ | _⟩ <;> rfl

/-- Any level can be lost outside. A model without the external driver hides this. -/
theorem external (ds : List Drive) (b : Bool)
    (h : resolve ds (false, false) = .level b) : resolve ds (true, !b) = .conflict := by
  have e (y : Drive) : resolve ds y = join (drive y) (resolve ds (false, false)) := by
    simp [resolve, drive, join]
  rw [e, h]
  cases b <;> rfl

theorem noBoolean (policy : OnFloat) : read policy .conflict = none := rfl

/-! Replay. One row is `1 n (e d)*n xe xd net` for one bit. The header is
    the version. `net` is 0, 1, 2 for z or 3 for x. The external pair is
    mandatory. Write `0 0` for a net with no path outside. -/
def bit : Nat → Option Bool
  | 0 => some false
  | 1 => some true
  | _ => none

def net : Nat → Option Net
  | 0 => some (.level false)
  | 1 => some (.level true)
  | 2 => some .floating
  | 3 => some .conflict
  | _ => none

def drives : Nat → List Nat → Option (List Drive × List Nat)
  | 0, rest => some ([], rest)
  | n + 1, e :: d :: rest => do
    let (ds, rest) ← drives n rest
    return ((← bit e, ← bit d) :: ds, rest)
  | _, _ => none

def decode : List Nat → Option (List Drive × Drive × Net)
  | 1 :: n :: rest => do
    let (ds, [e, d, o]) ← drives n rest | none
    return (ds, (← bit e, ← bit d), ← net o)
  | _ => none

def check (row : List Nat) : Bool :=
  (decode row).any fun (ds, x, n) => resolve ds x = n

-- Two drivers, all 16 settings with the external driver off.
#guard [false, true].all fun e => [false, true].all fun a =>
  [false, true].all fun f => [false, true].all fun b =>
    resolve [(e, a), (f, b)] (false, false) =
      match e, f with
      | false, false => .floating
      | true, false => .level a
      | false, true => .level b
      | true, true => if a = b then .level a else .conflict

#guard check [1, 1, 1,0, 0,1, 0]        -- one internal driver
#guard check [1, 1, 0,0, 1,1, 1]        -- external drive
#guard check [1, 1, 0,0, 0,0, 2]        -- float
#guard check [1, 2, 1,1, 1,1, 0,0, 1]   -- agreeing drivers
#guard check [1, 2, 1,0, 1,1, 0,0, 3]   -- conflict
#guard !check [1, 2, 1,0, 1,1, 0,0, 0]  -- the IO1 fault, resolved to 0
#guard !check [1, 2, 1,0, 1,1, 0,0, 1]  -- the IO1 fault, resolved to 1
#guard !check [1, 1, 0,0, 0,0, 0]       -- float read as 0
#guard !check [1, 1, 1,0, 0]            -- external driver left out
#guard !check [2, 1, 1,0, 0,1, 0]       -- unknown version
#guard !check [1, 1, 2,0, 0,1, 0]       -- enable is not a bit
#guard !check [1, 1, 1,0, 0,1, 0, 0]    -- extra data
#guard !check []

#guard read .reject .floating = none
#guard read (.choose true) .floating = some true
#guard legal .reject false .floating
#guard !legal .reject true .floating
#guard !legal (.choose true) false .conflict  -- an unread conflict still fails

-- A claim about read values alone holds on a conflict, even for `False`.
example : ∀ policy b, read policy .conflict = some b → False := by
  intro _ _ h; cases h

#print axioms order
#print axioms exact
#print axioms persists
#print axioms external
end SpinalLean.Resolution.V1

-- Print the rejected rows. Exit 2 on malformed numbers or no input.
def main : IO UInt32 := do
  let lines := ((← (← IO.getStdin).readToEnd).splitOn "\n").filter (· ≠ "")
  if lines.isEmpty then return 2
  for line in lines do
    let some row := (line.splitOn " ").mapM String.toNat? | return 2
    unless SpinalLean.Resolution.V1.check row do IO.println s!"reject {line}"
  return 0

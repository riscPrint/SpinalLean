/- The recipient's own copy of the v1 vocabulary. A supplied relation file has its
   own text of these definitions. Inspect.lean compares both after elaboration. -/

/- IP1 v1. A contract for one external component on at most one rising clock.

   A module name selects no relation. Two boxes with equal names and ports can
   disagree, see `nameOnly`. A guarantee describes the external box. It stays
   an assumption in every result. An environment condition is an obligation of
   the caller. Its type cannot mention an output, see `assumedGuarantee`. -/
namespace SpinalLean.BlackBox.V1

/-- `S` is the contract state, `I` and `O` hold the data pins, `W` holds the
    explicit choices of one edge. All values are just before the edge. -/
structure Contract (S I O W : Type) where
  init  : S → Prop
  env   : S → I → Prop
  legal : S → I → W → Prop
  out   : S → I → W → O
  next  : S → I → W → S

variable {S I O W α : Type}

/-- The permitted observations and successors of one edge. -/
def Contract.Step (c : Contract S I O W) (s : S) (i : I) (o : O) (t : S) : Prop :=
  ∃ w, c.legal s i w ∧ c.out s i w = o ∧ c.next s i w = t

/-- The contract is not empty. A start exists. Each state admits a legal input.
    Each legal input has a permitted choice. -/
structure Total (c : Contract S I O W) : Prop where
  start : ∃ s, c.init s
  input : ∀ s, ∃ i, c.env s i
  step  : ∀ s i, c.env s i → ∃ w, c.legal s i w

/-- Latency 1 in the relation. Inputs related by `same` give the same value of
    `get` at this edge for one fixed choice `w`. A latency 0 entry makes no
    promise. The real box can still derive its choice from the input at the same
    edge. Only `Independent` excludes that, see `emptyBypass`. -/
def Late (c : Contract S I O W) (same : I → I → Prop) (get : O → α) : Prop :=
  ∀ s i j w, same i j →
    (c.legal s i w → c.legal s j w) ∧ get (c.out s i w) = get (c.out s j w)

/-- Every latency entry is 1. -/
def Moore (c : Contract S I O W) : Prop := Late c (fun _ _ => True) id

/-- What we assume about the pins of the real box. Let `n` be the first edge
    where the caller breaks `env`. A Moore box still owes its outputs just before
    edge `n`. Any other box owes nothing at `n`. No box owes an update at `n` or
    anything later. This rule prevents a circular argument. -/
structure Guarantee (c : Contract S I O W) (i : Nat → I) (o : Nat → O) where
  s : Nat → S
  w : Nat → W
  start  : c.init (s 0)
  output : ∀ n, (∀ k, k < n → c.env (s k) (i k)) → (Moore c ∨ c.env (s n) (i n)) →
    c.legal (s n) (i n) (w n) ∧ o n = c.out (s n) (i n) (w n)
  update : ∀ n, (∀ k, k ≤ n → c.env (s k) (i k)) → s (n + 1) = c.next (s n) (i n) (w n)

/-- Latency 1 at the pins, with every witness included. `box` is the real box with
    its power-on state and its other hidden choices fixed. It maps an input stream
    to the output stream. Change the input at edge `n` only within `same`. Then
    `get` must not change, also where the relation leaves the value open. This
    compares two runs, so no `Guarantee` implies it. It stays an assumption about
    the real box for each latency 1 entry. A box owes it where it owes outputs. -/
def Independent (c : Contract S I O W) (box : (Nat → I) → Nat → O)
    (run : ∀ i, Guarantee c i (box i)) (same : I → I → Prop) (get : O → α) : Prop :=
  ∀ i j n, (∀ k, k < n → i k = j k) → same (i n) (j n) →
    (∀ k, k < n → c.env ((run i).s k) (i k)) →
    (Moore c ∨ c.env ((run i).s n) (i n) ∧ c.env ((run j).s n) (j n)) →
    get (box i n) = get (box j n)

end SpinalLean.BlackBox.V1

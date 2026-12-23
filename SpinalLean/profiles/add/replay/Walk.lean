import Lean

/-! The dependency walk of P5e. The replay and the source-side listing use
this same code. It follows the names in the type and value of each
declaration, the whole block of an inductive type, its constructors and
recursors, and the right sides of the recursor rules. This is the set that
`leanexport` writes for a list of roots. -/

namespace SpinalLean.P5e

open Lean

/-- Recursors by inductive type, from any collection of declarations. -/
def recursorMap (cs : List ConstantInfo) : Std.HashMap Name (Array Name) :=
  cs.foldl (init := {}) fun m ci =>
    match ci with
    | .recInfo r => r.all.foldl (init := m) fun m t => m.insert t ((m.getD t #[]).push r.name)
    | _ => m

def dependencies (recs : Std.HashMap Name (Array Name)) (ci : ConstantInfo) : NameSet :=
  let extra : List Name := match ci with
    | .inductInfo i => i.all ++ i.ctors ++ (i.all.foldl (fun a t => a ++ (recs.getD t #[]).toList) [])
    | .ctorInfo k => [k.induct]
    | .recInfo r => r.all ++ r.rules.foldl (fun a rule => a ++ rule.rhs.getUsedConstants.toList) []
    | _ => []
  extra.foldl (·.insert ·) ci.getUsedConstantsAsSet

/-- The transitive closure of `roots`. Names without a declaration are returned
separately. -/
partial def closure (find : Name → Option ConstantInfo) (recs : Std.HashMap Name (Array Name))
    (roots : List Name) : NameSet × NameSet :=
  go roots {} {}
where
  go : List Name → NameSet → NameSet → NameSet × NameSet
    | [], seen, missing => (seen, missing)
    | n :: ns, seen, missing =>
      if seen.contains n || missing.contains n then go ns seen missing else
      match find n with
      | none => go ns seen (missing.insert n)
      | some ci => go ((dependencies recs ci).toList ++ ns) (seen.insert n) missing

def sorted (s : NameSet) : Array Name :=
  s.toArray.qsort fun a b => a.toString < b.toString

/-- Axioms in the closure of `roots`. -/
def axiomsIn (find : Name → Option ConstantInfo) (s : NameSet) : Array Name :=
  sorted (s.filter fun n => (find n).any (·.isAxiom))

end SpinalLean.P5e

import Noema.Ingest.IR
import Std.Data.HashMap
import Std.Data.HashSet

/-!
# Rank observed extraction barriers by affected requests (WG-7179)

Use the frontend's result *before* closure. The ordinary closure diagnostic
keeps one failed edge per declaration, so following it alone would lose
independent blockers. Read references from complete IR declarations only.
On a direct refusal the frontend stopped at its first error. Dependencies
discovered while reading an incomplete body need not belong to that body.
Counts measure exposure to a capability, not guaranteed gains from fixing it.
-/
namespace Noema.Ingest.Refusals

structure Cause where
  refusal : Unsupported
  roots : List String

structure Blocker where
  capability : String
  roots : List String
  causes : List Cause

/-- Keep both the original head and reason in each cause. Unrecognized
diagnostics remain distinct instead of being assigned a guessed capability. -/
def classify (u : Unsupported) : String :=
  if u.head == "internal" then "frontend exception"
  else if u.reason.startsWith "recursor " then "recursion recovery"
  else if u.reason.startsWith "decidable equality on " then "decidable equality"
  else if u.reason.endsWith "which has a built-in representation" then "built-in representation"
  else match u.reason with
    | "typeclass-polymorphic function" | "typeclass parameter"
    | "class method whose instance does not reduce to a known function" =>
      "typeclass specialization"
    | "dependent function type" | "type variable that is not a type parameter"
    | "indexed inductive family" | "casesOn of an indexed family"
    | "inductive with a non-type parameter" => "dependent types"
    | "proof parameter" | "proof-carrying field" | "proposition-valued inductive"
    | "theorem" => "proof or proposition"
    | "unsafe or partial definition" | "opaque constant (partial or implemented_by)"
    | "unsafe inductive type" | "axiom" => "no safe transparent definition"
    | "partially applied type" | "partially applied type parameters"
    | "missing constructor type parameters" => "type parameter application"
    | "unsupported type" | "unsupported proposition" | "unsupported application head"
    | "unsupported expression form" => u.reason ++ " (" ++ u.head ++ ")"
    | _ => u.reason

private def sorted (s : Std.HashSet String) : List String :=
  s.toArray.qsort (· < ·) |>.toList

/-- Reverse edges allow each direct refusal to reach all its callers, including
all members of a recursive component. Each name enters the frontier once.
A simple reverse path has at most one edge per distinct referring declaration. -/
private def affected (parents : Std.HashMap String (List String))
    (requested : Std.HashSet String) (start : String) : List String := Id.run do
  let mut seen : Std.HashSet String := {start}
  let mut frontier := #[start]
  let mut roots : Array String := #[]
  for _ in [0:parents.size + 1] do
    if frontier.isEmpty then break
    let mut next := #[]
    for n in frontier do
      if requested.contains n then roots := roots.push n
      for p in parents.getD n [] do
        unless seen.contains p do
          seen := seen.insert p
          next := next.push p
    frontier := next
  return (roots.qsort (· < ·)).toList

/-- The raw frontend emits one declaration or first refusal per name.
Include absent references and absent requests, but ignore unrelated side
discoveries. A root can depend on multiple capabilities, and counts only
once for each, even via multiple causes. Ties break by capability name. -/
def rank (raw : Ingested) (roots : List String) : List Blocker := Id.run do
  let requested := Std.HashSet.ofList roots
  let mut parents : Std.HashMap String (List String) := {}
  let mut defined : Std.HashSet String := {}
  for d in raw.decls do
    defined := defined.insert d.name
    for r in d.refs do
      parents := parents.insert r (d.name :: parents.getD r [])
  let mut errors : Std.HashMap String Unsupported := {}
  for u in raw.unsupported do errors := errors.insert u.name u
  for n in parents.keys ++ roots do
    unless defined.contains n || errors.contains n do
      errors := errors.insert n ⟨n, n, "missing declaration"⟩
  let mut groups : Std.HashMap String (List Cause) := {}
  for (name, u) in errors do
    let hits := affected parents requested name
    if hits.isEmpty then continue
    let key := classify u
    groups := groups.insert key (⟨u, hits⟩ :: groups.getD key [])
  let mut result : Array Blocker := #[]
  for (key, causes) in groups do
    let hits := sorted (Std.HashSet.ofList (causes.flatMap (·.roots)))
    let causes := causes.mergeSort fun a b => a.refusal.name ≤ b.refusal.name
    result := result.push ⟨key, hits, causes⟩
  return (result.qsort fun a b =>
    a.roots.length > b.roots.length ||
      (a.roots.length == b.roots.length && a.capability < b.capability)).toList

end Noema.Ingest.Refusals

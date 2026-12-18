module

public import Lean.Environment
import all Lean.Environment

/-! WG-7202. Observe theorem realizations in one consumer's private import
environment. This does not certify their proofs or grant a graph exception.
An observer must retain every owner's dependency edges and evidence. -/
namespace LeanElab.SharedTheorems
open Lean

/-- In the pinned importer, the first module gets the name index, while
each compatible theorem replaces the previous constant. Keep both answers
and the original proof terms in compiler import order. -/
public structure Observation where
  consumer : Name
  declaration : Name
  selectedOwner : Name
  proofOwner : Name
  realizations : Array (Name × TheoremVal)

/-- Per declaration, supply the complete owner table from the individual
compiled modules. An owner outside this consumer's imports is an error. -/
public abbrev Candidates := Std.HashMap Name (Std.HashMap Name ConstantInfo)

-- Ordinary Expr BEq ignores binder names and annotations. Replay of an
-- individual record must also account for those in the type and proof.
private def sameRecord (ci : ConstantInfo) (t : TheoremVal) : Bool :=
  match ci with
  | .thmInfo u => u.name == t.name && u.levelParams == t.levelParams && u.all == t.all &&
      u.type.equal t.type && u.value.equal t.value
  | _ => false

private def matchesOwners (obs : Observation) (expected : Std.HashMap Name ConstantInfo) : Bool :=
  expected.size == obs.realizations.size && obs.realizations.all fun (owner,t) =>
    expected[owner]?.any (sameRecord · t)

private def reconcile (consumer n selectedOwner : Name) (resolved : ConstantInfo)
    (entries : List (Name × ConstantInfo)) : Except String Observation := do
  let (first,base) :: _ :: _ := entries | throw s!"expected multiple realizations of {n}"
  unless first == selectedOwner do throw s!"unexpected imported owner of {n} in {consumer}"
  let mut seen : Std.HashSet Name := {}
  let mut realizations := #[]
  for (owner,ci) in entries do
    if owner == consumer || seen.contains owner then throw s!"duplicate or local owner of {n}: {owner}"
    seen := seen.insert owner
    -- Only complete theorem records qualify. The theorem/theorem branch
    -- checks the exact type, level parameters, name and mutual block.
    -- It never consults the constant map (only the axiom branch does).
    let .thmInfo t := ci | throw s!"non-theorem realization of {n} in {owner}"
    unless ci.name == n && !ci.isUnsafe && !ci.isPartial && Lean.subsumesInfo {} ci base do
      throw s!"incompatible theorem realization of {n} in {owner}"
    realizations := realizations.push (owner,t)
  let some (proofOwner,last) := realizations.back? | throw s!"missing realization of {n}"
  unless sameRecord resolved last do throw s!"unexpected imported proof of {n} in {consumer}"
  return {consumer, declaration := n, selectedOwner, proofOwner, realizations}

/-- Pass the result of loading exactly `#[{module := consumer}]` through
`ImportPool.environment`. A union of catalog roots can select a different
owner or proof. Scan the module tables once for the entire requested set.
An absent, single-owner or incompatible request fails the observation. -/
public def observe (env : Environment) (consumer : Name) (requested : Candidates) :
    Except String (Std.HashMap Name Observation) := do
  unless env.header.imports == #[{module := consumer}] && !env.header.isModule &&
      (env.getModuleIdx? consumer).isSome do
    throw s!"expected private imports of {consumer} alone"
  if requested.isEmpty then return {}
  let modules := env.header.moduleNames
  unless modules.size == env.header.moduleData.size do throw "incomplete module tables"
  let mut rows : Std.HashMap Name (List (Name × ConstantInfo)) := {}
  for owner in modules, md in env.header.moduleData do
    unless md.constNames.size == md.constants.size do throw s!"incomplete constants in {owner}"
    for n in md.constNames, ci in md.constants do
      if !requested.contains n then continue
      unless ci.name == n do throw s!"mislabelled constant {n} in {owner}"
      rows := rows.insert n ((owner,ci) :: rows.getD n [])
  let mut out := {}
  for (n,expected) in requested do
    let some idx := env.getModuleIdxFor? n | throw s!"missing imported owner of {n}"
    let some owner := modules[idx.toNat]? | throw s!"invalid imported owner of {n}"
    let some ci := env.find? n (skipRealize := true) | throw s!"missing imported theorem {n}"
    let observed ← reconcile consumer n owner ci (rows.getD n []).reverse
    unless matchesOwners observed expected do throw s!"different theorem records for {n} in {consumer}"
    out := Std.HashMap.insert out n observed
  return out

/- The two proofs intentionally differ. Switching the selected owner, using
the first proof, or silently dropping an owner must all be detectable. -/
private def controls : Bool := Id.run do
  let n := `shared
  let a : TheoremVal :=
    {name := n, levelParams := [], type := mkConst ``True, value := mkConst ``True.intro}
  let b := {a with value := .letE `x a.type a.value (.bvar 0) false}
  let entries := [(`Left,ConstantInfo.thmInfo a),(`Right,.thmInfo b)]
  let check := reconcile `Join n
  let .ok got := check `Left (.thmInfo b) entries | return false
  unless got.selectedOwner == `Left && got.proofOwner == `Right &&
      got.realizations == #[(`Left,a),(`Right,b)] do return false
  let expected := Std.HashMap.ofList entries
  unless matchesOwners got expected do return false
  let renamed := {b with value := .letE `y a.type a.value (.bvar 0) false}
  if matchesOwners got (expected.erase `Left) ||
      matchesOwners got (expected.insert `Extra (.thmInfo a)) ||
      matchesOwners got (expected.insert `Left (.thmInfo b)) ||
      matchesOwners got (expected.insert `Right (.thmInfo renamed)) then return false
  if (check `Right (.thmInfo b) entries).toOption.isSome ||
      (check `Left (.thmInfo a) entries).toOption.isSome ||
      (check `Left (.thmInfo a) (entries.take 1)).toOption.isSome then return false
  for ci in [ConstantInfo.thmInfo {b with type := mkConst ``False},
      .thmInfo {b with levelParams := [`u]}, .thmInfo {b with all := [n,`other]},
      .thmInfo {b with name := `other},
      .axiomInfo {toConstantVal := b.toConstantVal, isUnsafe := false},
      .axiomInfo {toConstantVal := b.toConstantVal, isUnsafe := true}] do
    if (check `Left ci [(`Left,.thmInfo a),(`Right,ci)]).toOption.isSome then return false
  for owner in [`Join,`Left] do
    if (check `Left (.thmInfo b) [(`Left,.thmInfo a),(owner,.thmInfo b)]).toOption.isSome then
      return false
  return true

#guard controls

end LeanElab.SharedTheorems

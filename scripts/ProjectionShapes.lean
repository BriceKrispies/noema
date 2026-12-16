import Lean

/-!
Read [{module, name}, ...] from stdin in a trusted, compiled checkout. Return
the source layout and zero-based field index or a refusal for each request.
This checks Lean declarations only. It neither reads nor certifies a translation.
-/
open Lean

private structure Request where
  module : String
  name : String
  deriving FromJson

private def identifier (s : String) : Bool :=
  (s.splitOn ".").all fun part =>
    match part.toList with
    | [] => false
    | c :: cs => c.isAlpha && cs.all (fun x => x.isAlphanum || x == '_' || x == '\'')

-- Keep the source names unambiguous in both the frontend and the blind checker.
private def checkName (env : Environment) (n : Name) : Except String Unit := do
  let .str _ suffix := n | throw s!"unsupported dependency name {n}"
  let raw := n.toString (escape := false)
  unless identifier raw && raw.toName == n && raw == n.toString &&
      !n.isInternal && !n.hasMacroScopes && !isPrivateName n &&
      !["brecOn", "binductionOn", "below", "ibelow", "rec", "recOn", "noConfusion",
        "noConfusionType", "sizeOf_spec"].contains suffix do
    throw s!"unsupported dependency name {n}"
  if env.contains (n ++ `_unsafe_rec) then throw s!"recursive companion for {n}"

/-- Check every direct field against the raw constructor telescope, projection
metadata and accessor body. In particular, never unfold a field type alias. -/
private def recordFields (env : Environment) (r : Name) : Except String (Array Name) := do
  checkName env r
  let ctor := r ++ `mk
  let some info := getStructureInfo? env r | throw s!"unsupported record or field type {r}"
  let some (.inductInfo iv) := env.find? r | throw s!"missing inductive {r}"
  unless iv.ctors == [ctor] do throw s!"expected the default constructor {ctor}"
  checkName env ctor
  let some (.ctorInfo cv) := env.find? ctor | throw s!"missing constructor {ctor}"
  unless ![``Char, ``Nat, ``Int, ``Bool, ``String, ``Unit, ``PUnit, ``UInt8, ``UInt16,
      ``UInt32, ``UInt64, ``ByteArray, ``Array].contains r &&
      !iv.isUnsafe && !cv.isUnsafe && iv.type.isSort && !iv.type.isProp &&
      iv.levelParams.isEmpty && cv.levelParams.isEmpty && iv.numParams == 0 &&
      iv.numIndices == 0 && cv.numParams == 0 && cv.induct == r &&
      cv.numFields == info.fieldNames.size && 0 < cv.numFields && cv.numFields <= 64 do
    throw s!"expected a safe monomorphic record with 1 to 64 fields at {r}"
  let mut types := #[]
  let mut ty := cv.type
  for i in [:cv.numFields] do
    let .forallE x (.const t []) rest .default := ty
      | throw s!"expected an explicit, closed field at {ctor} index {i}"
    let some p := info.getProjFn? i | throw s!"missing projection at {ctor} index {i}"
    checkName env p
    let some pi := env.getProjectionFnInfo? p | throw s!"missing projection metadata for {p}"
    let some (.defnInfo d) := env.find? p | throw s!"missing projection body for {p}"
    unless pi.ctorName == ctor && pi.i == i && pi.numParams == 0 && !pi.fromClass &&
        info.fieldNames[i]? == some x && p == r ++ x && d.safety == .safe &&
        d.levelParams.isEmpty && d.type == mkForall `self .default (mkConst r) (mkConst t) &&
        d.value == mkLambda `self .default (mkConst r) (.proj r i (.bvar 0)) do
      throw s!"inconsistent or unsafe projection {p} at {ctor} index {i}"
    types := types.push t
    ty := rest
  unless ty == mkConst r do throw s!"unexpected constructor result for {ctor}"
  return types

/-- Charge each occurrence, including shared subtrees, against the same
expanded-size and nesting limits as check-blind-lean.py. -/
private def layout (env : Environment) (path : NameSet) (t : Name) (remaining : Nat) :
    Nat → Except String (Json × Nat)
  | 0 => throw "record description too deep"
  | depth + 1 => do
    if remaining == 0 then throw "record description too large"
    if !path.isEmpty && [``Nat, ``Int, ``UInt8, ``String, ``Bool].contains t then
      return (.str t.toString, remaining - 1)
    if path.contains t then throw s!"cyclic record layout at {t}"
    let mut budget := remaining - 1
    let mut fields := #[]
    for child in ← recordFields env t do
      let (field, left) ← layout env (path.insert t) child budget depth
      fields := fields.push field
      budget := left
    return (Json.mkObj [("record", .str t.toString), ("fields", .arr fields)], budget)

private def projection (env : Environment) (q : Request) : Except String (List (String × Json)) := do
  unless identifier q.module && identifier q.name do throw "unsupported Lean identifier"
  let n := q.name.toName
  unless (env.find? n).isSome do throw "missing declaration"
  let some owner := env.getModuleIdxFor? n | throw "missing declaration"
  unless env.getModuleIdx? q.module.toName == some owner do
    throw "declaration belongs to another module"
  let some pi := env.getProjectionFnInfo? n | throw "not a structure projection"
  let some r := env.getProjectionStructureName? n | throw "missing projection constructor"
  let some info := getStructureInfo? env r | throw "missing structure metadata"
  unless info.getProjFn? pi.i == some n do throw "unexpected projection at source index"
  let (domain, _) ← layout env {} r 4096 33
  let fields ← (← domain.getObjVal? "fields").getArr?
  let some result := fields[pi.i]? | throw "field index outside source layout"
  return [("domain", domain), ("result", result), ("index", toJson pi.i)]

private def row (q : Request) (outcome : Except String (List (String × Json))) : Json :=
  let details := match outcome with
    | .ok fields => fields
    | .error reason => [("reason", .str reason)]
  Json.mkObj (("module", .str q.module) :: ("name", .str q.name) :: details)

/-- Import once when possible. A missing module or a collision between
independent executable roots must not suppress unrelated requests. -/
private def inspectRows (qs : Array Request) : Nat → IO (Array Json)
  | 0 => pure (qs.map fun q => row q (.error "module import failed"))
  | fuel + 1 => do
    let mut modules : NameSet := {}
    for q in qs do
      if identifier q.module then modules := modules.insert q.module.toName
    try
      -- Both metadata lookups read imported module entries directly.
      let env ← importModules (modules.toArray.map fun m => { module := m }) {} (loadExts := false)
      return qs.map fun q => row q (projection env q)
    catch _ =>
      if modules.size <= 1 then return qs.map fun q => row q (.error "module import failed")
      let mid := qs.size / 2
      return (← inspectRows (qs.extract 0 mid) fuel) ++ (← inspectRows (qs.extract mid) fuel)

def main : IO Unit := do
  let input ← IO.ofExcept (Json.parse (← (← IO.getStdin).readToEnd))
  let qs : Array Request ← IO.ofExcept (fromJson? input)
  initSearchPath (← findSysroot)
  IO.println (Json.arr (← inspectRows qs qs.size)).compress

import LeanElab.SharedTheorems
import LeanElab.Export
import Lean
import Noema.Graph.Hash

/-! Opt-in compiler diagnostics for shared imported theorems (WG-7202).
The catalog remains the primary artifact. This separate report has no
kernel replay, writer, impact or edit authority. -/
namespace LeanElab.SharedExport
open Lean

-- The LeanExport wire format uses de Bruijn indices, indexed names and
-- universe levels. Intern individual occurrences with ExprStructEq here:
-- ordinary Expr equality merges distinct binder names and annotations.
private structure Tables where
  names : Std.HashMap Name Nat := ({} : Std.HashMap Name Nat).insert .anonymous 0
  levels : Std.HashMap Level Nat := ({} : Std.HashMap Level Nat).insert .zero 0
  expressions : ExprStructMap Nat := {}
  rows : Array Json := #[]

private abbrev Encode := StateT Tables (Except String)

private def nameId (n : Name) : Encode Nat := do
  if let some i := (← get).names[n]? then return i
  let (tag,v) ← match n with
    | .anonymous => throw "missing anonymous name"
    | .str p s => pure ("str", Json.mkObj [("pre",toJson (← nameId p)),("str",.str s)])
    | .num p i => pure ("num", Json.mkObj [("pre",toJson (← nameId p)),("i",toJson i)])
  let i := (← get).names.size
  modify fun s => {s with names := s.names.insert n i, rows := s.rows.push (.mkObj [("in",toJson i),(tag,v)])}
  return i

private def levelId (l : Level) : Encode Nat := do
  if let some i := (← get).levels[l]? then return i
  let (tag,v) ← match l with
    | .zero => throw "missing zero level"
    | .mvar _ => throw "unresolved level variable"
    | .param n => pure ("param",toJson (← nameId n))
    | .succ a => pure ("succ",toJson (← levelId a))
    | .max a b => pure ("max",toJson [← levelId a,← levelId b])
    | .imax a b => pure ("imax",toJson [← levelId a,← levelId b])
  let i := (← get).levels.size
  modify fun s => {s with levels := s.levels.insert l i, rows := s.rows.push (.mkObj [("il",toJson i),(tag,v)])}
  return i

private def binder : BinderInfo → String
  | .default => "default"
  | .implicit => "implicit"
  | .strictImplicit => "strictImplicit"
  | .instImplicit => "instImplicit"

private def metadata (m : MData) : Except String Json := do
  let mut fields := []
  let mut seen : Std.HashSet String := {}
  for (k,v) in m.entries do
    let s := k.toString
    unless !seen.contains s && Syntax.decodeNameLit ("`" ++ s) == some k do
      throw "ambiguous expression metadata name"
    if v matches .ofSyntax _ then throw "syntax in expression metadata"
    seen := seen.insert s
    fields := (s,Json.str (reprStr v)) :: fields
  return .mkObj fields

private def exprId (e : Expr) : Encode Nat := do
  if let some i := (← get).expressions[ExprStructEq.mk e]? then return i
  let (tag,v) ← match e with
    | .mvar _ | .fvar _ => throw "open theorem expression"
    | .bvar i => pure ("bvar",toJson i)
    | .lit (.natVal n) => pure ("natVal",Json.str (toString n))
    | .lit (.strVal s) => pure ("strVal",Json.str s)
    | .sort l => pure ("sort",toJson (← levelId l))
    | .const n us => pure ("const",Json.mkObj [("name",toJson (← nameId n)),("us",toJson (← us.mapM levelId))])
    | .app f a => pure ("app",Json.mkObj [("fn",toJson (← exprId f)),("arg",toJson (← exprId a))])
    | .forallE n d b bi | .lam n d b bi =>
      pure (if e.isLambda then "lam" else "forallE",Json.mkObj [
        ("name",toJson (← nameId n)),("type",toJson (← exprId d)),("body",toJson (← exprId b)),
        ("binderInfo",.str (binder bi))])
    | .letE n d a b nd => pure ("letE",Json.mkObj [
        ("name",toJson (← nameId n)),("type",toJson (← exprId d)),("value",toJson (← exprId a)),
        ("body",toJson (← exprId b)),("nondep",.bool nd)])
    | .proj n i a => pure ("proj",Json.mkObj [
        ("typeName",toJson (← nameId n)),("idx",toJson i),("struct",toJson (← exprId a))])
    | .mdata m a => do
      let data ← ofExcept (metadata m)
      pure ("mdata",Json.mkObj [("data",data),("expr",toJson (← exprId a))])
  let i := (← get).expressions.size
  modify fun s => {s with
    expressions := s.expressions.insert ⟨e⟩ i
    rows := s.rows.push (.mkObj [("ie",toJson i),(tag,v)])}
  return i

private def theoremRow (t : TheoremVal) : Encode Json := do
  let n ← nameId t.name
  let params ← t.levelParams.mapM nameId
  for p in t.levelParams do discard <| levelId (.param p)
  let ty ← exprId t.type
  let value ← exprId t.value
  let all ← t.all.mapM nameId
  return .mkObj [("thm",.mkObj [("name",toJson n),("levelParams",toJson params),
    ("type",toJson ty),("value",toJson value),("all",toJson all)])]

def record (t : TheoremVal) : Except String String := do
  if t.type.hasLooseBVars || t.value.hasLooseBVars then throw s!"open theorem {t.name}"
  let (row,state) ← (theoremRow t).run {}
  return (Json.mkObj [("typeHash",.str (toString t.type.hash.toNat)),
    ("bodyHash",.str (toString t.value.hash.toNat)),("terms",.arr (state.rows.push row))]).compress

structure Request where
  output : System.FilePath
  consumers : Array String

/-- Parse the optional suffix separately from the catalog roots. A consumer
must already be present in the catalog. It cannot enlarge the import pool. -/
def parse (args : List String) : IO (List String × Option Request) := do
  let plain := args.takeWhile (· != "--shared-theorems")
  if plain.length == args.length then return (args,none)
  let [output,file] := args.drop (plain.length + 1)
    | throw (IO.userError "expected --shared-theorems OUTPUT.json CONSUMERS.json")
  let json ← IO.ofExcept (Json.parse (← IO.FS.readFile file))
  let consumers : Array String ← IO.ofExcept (fromJson? json)
  if consumers.isEmpty || consumers.any String.isEmpty ||
      (Std.HashSet.ofList consumers.toList).size != consumers.size then
    throw (IO.userError "expected a nonempty list of distinct consumer modules")
  if ← System.FilePath.pathExists output then throw (IO.userError "shared theorem output already exists")
  return (plain,some ⟨output,consumers.qsort (· < ·)⟩)

def modulePin (mn : Name) (md : ModuleData) (path sha : String) (payload : ByteArray) : Json :=
  let imports := md.imports.map fun i => Json.mkObj [("module",.str i.module.toString),
    ("importAll",.bool i.importAll),("isExported",.bool i.isExported),("isMeta",.bool i.isMeta)]
  .mkObj [("module",.str mn.toString),("path",.str path),("sourceSha256",.str sha),
    ("payloadSha256",.str (Noema.Hash.sha256HexBA payload)),("isModule",.bool md.isModule),
    ("imports",.arr imports)]

private def theoremJson (obs : SharedTheorems.Observation) : Except String Json := do
  let mut rows := #[]
  let mut selected := none
  for (owner,t) in obs.realizations do
    let data ← record t
    let digest := Noema.Hash.sha256HexBA data.toUTF8
    if owner == obs.proofOwner then
      unless (← record obs.selectedProof) == data do throw "selected proof serialization changed"
      selected := some digest
    rows := rows.push (Json.mkObj [("owner",.str owner.toString),
      ("recordSha256",.str digest),("record",.str data)])
  let some digest := selected | throw "missing selected proof"
  return .mkObj [("name",.str obs.declaration.toString),("selectedOwner",.str obs.selectedOwner.toString),
    ("proofOwner",.str obs.proofOwner.toString),("selectedRecordSha256",.str digest),("realizations",.arr rows)]

-- ConstantInfo BEq alone allows binder changes in types, values and rules.
private def exactRecord (a b : ConstantInfo) : Bool :=
  a == b && a.type.equal b.type &&
    match a, b with
    | .recInfo x, .recInfo y => (x.rules.zip y.rules).all fun (r,s) => r.rhs.equal s.rhs
    | _, _ => match a.value? (allowOpaque := true), b.value? (allowOpaque := true) with
      | some x, some y => x.equal y
      | none, none => true
      | _, _ => false

-- The module index can point at an IR-only extra name. Only actual
-- declarations belong in candidates. In a homogeneous compatible group
-- Lean registers the first module but retains the last constant record.
private def referenceStatus (project : Std.HashSet Name) (modules : Array Name) (n : Name)
    (copies : List (Nat × ConstantInfo)) (selected : Option Name) (actual : Option ConstantInfo) :
    Except String (Option (String × Array Name)) := do
  let mut owners := #[]
  let mut previous := none
  let mut last := none
  let mut mixed := false
  for (i,ci) in copies do
    let some owner := modules[i]? | throw s!"invalid owner index for {n}"
    if previous.any (· >= i) || ci.name != n then throw s!"invalid declaration slots for {n}"
    previous := some i
    if last.any (fun prior => LeanElab.kind prior != LeanElab.kind ci) then mixed := true
    last := some ci
    owners := owners.push owner
  let matchesIndex := selected == owners[0]?
  let matchesValue := last.any fun ci => actual.any (exactRecord ci)
  if owners.any project.contains then
    unless owners.all project.contains && matchesIndex && matchesValue && !mixed do
      throw s!"conflicting project and imported ownership for {n}"
    return none
  if selected.any project.contains then throw s!"project IR index without a declaration for {n}"
  let status :=
    if owners.isEmpty && selected.isNone && actual.isNone then "missing"
    else if mixed || !matchesIndex || !matchesValue then "unresolved"
    else if owners.size == 1 then "unique"
    else "ambiguous"
  return some (status,owners)

private def referenceControls : Bool := Id.run do
  let n := `law
  let a : TheoremVal := {
    name := n, levelParams := [], type := mkConst ``True
    value := .letE `x (mkConst ``True) (mkConst ``True.intro) (.bvar 0) false}
  let left := ConstantInfo.thmInfo a
  let right := ConstantInfo.thmInfo {a with
    value := .letE `y (mkConst ``True) (mkConst ``True.intro) (.bvar 0) false}
  let ax := ConstantInfo.axiomInfo {name := n, levelParams := [], type := a.type, isUnsafe := false}
  let test := referenceStatus {`Project} #[`Z,`A,`Project] n
  let pair := [(0,left),(1,right)]
  let .ok (some ("missing",#[])) := test [] none none | return false
  let .ok (some ("unresolved",#[])) := test [] (some `Z) none | return false
  let .ok (some ("unique",#[`A])) := test [(1,right)] (some `A) (some right) | return false
  let .ok (some ("unresolved",#[`A])) := test [(1,right)] (some `Z) (some right) | return false
  let .ok (some ("ambiguous",#[`Z,`A])) := test pair (some `Z) (some right) | return false
  let .ok (some ("unresolved",_)) := test pair (some `Z) (some left) | return false
  let .ok (some ("unresolved",_)) := test [(0,ax),(1,right)] (some `Z) (some right) | return false
  let .ok none := test [(2,left)] (some `Project) (some left) | return false
  return (test pair.reverse (some `A) (some left)).toOption.isNone &&
    (test [(1,left),(1,right)] (some `A) (some right)).toOption.isNone &&
    (test [(0,left),(2,right)] (some `Z) (some right)).toOption.isNone &&
    (test [(2,left)] (some `Z) (some left)).toOption.isNone &&
    (test [] (some `Project) none).toOption.isNone

#guard referenceControls

/-- Only names used directly in this consumer's own compiled declarations.
Use the graph exporter's complete reference relation, including recursor
rules. The private-scope incidence index rereads actual declaration slots
in the environment, independently of Lean's name-to-module index. -/
private def externalReferences (scope : ImportPool.Scope) (project : Std.HashSet Name)
    (consumer : Name) : Except String Json := do
  let env := scope.env
  let some mi := env.getModuleIdx? consumer | throw s!"missing consumer {consumer}"
  let some md := env.header.moduleData[mi.toNat]? | throw s!"missing compiled consumer {consumer}"
  let mut wanted : NameHashSet := {}
  for ci in md.constants do
    for n in LeanElab.references ci do wanted := wanted.insert n
  let some indexed := scope.records? wanted | throw "missing compiler owner index"
  let records ← indexed
  let modules := env.header.moduleNames
  let mut rows := #[]
  let mut previous := none
  for (text,n) in (wanted.toList.toArray.map fun n => (n.toString,n)).qsort (fun a b => a.1 < b.1) do
    if previous == some text then throw s!"ambiguous printed reference {text} in {consumer}"
    previous := some text
    let selected ← (env.getModuleIdxFor? n).mapM fun idx => do
      let some owner := modules[idx.toNat]? | throw s!"invalid registered owner for {n}"
      return owner
    let some (status,owners) ← referenceStatus project modules n (records.getD n []).reverse
        selected (env.find? n (skipRealize := true)) | continue
    rows := rows.push (Json.mkObj [("name",.str text),("status",.str status),
      ("ownerCandidates",toJson (owners.map Name.toString)),("selectedOwner",toJson (selected.map Name.toString))])
  return .arr rows

/-- The sidecar binds the actual catalog encoding. It never modifies the
catalog payloads, receipts or source graph, and is never loaded by ingest. -/
def encode (pool : ImportPool.Pool) (req : Request) (pin : String) (catalog : ByteArray)
    (modules : Array (Name × Json)) : IO ByteArray := do
  let mut names : Std.HashMap String Name := {}
  for (mn,_) in modules do
    if names.contains mn.toString then throw (IO.userError s!"ambiguous project module {mn}")
    names := names.insert mn.toString mn
  let consumers ← req.consumers.mapM fun name => do
    let some mn := names[name]? | throw (IO.userError s!"consumer outside catalog: {name}")
    return mn
  let project := Std.HashSet.ofList (modules.toList.map Prod.fst)
  let requests ← IO.ofExcept (pool.sharedRequests project (allKinds := true))
  let mut results := #[]
  let mut external : Std.HashSet Name := {}
  for consumer in consumers do
    -- Even a consumer without repeated project names can reference external
    -- constants. Use one private environment for both observations.
    let roots := #[{module := consumer : Import}]
    let scope ← pool.scopedEnvironment roots
    let requested ← IO.ofExcept (requests consumer)
    let entries ← IO.ofExcept (SharedTheorems.observe scope.env consumer requested)
    let references ← IO.ofExcept (externalReferences scope project consumer)
    -- The project graph may end at an external import and resume at a
    -- project module below it. Bind the importer's actual project order
    -- even for consumers without any visible collision.
    let mut order := #[]
    let privateOrder ← pool.privateOrder roots
    unless scope.env.header.moduleNames == privateOrder do
      throw (IO.userError s!"private import order changed in {consumer}")
    for owner in privateOrder do
      if project.contains owner then
        order := order.push (Json.str owner.toString)
      else if !external.contains owner then
        if names.contains owner.toString then throw (IO.userError s!"ambiguous imported module {owner}")
        names := names.insert owner.toString owner
        external := external.insert owner
    let sorted := entries.toArray.qsort fun a b => a.1.toString < b.1.toString
    let mut rows := #[]
    let mut previous := none
    for (n,obs) in sorted do
      if previous == some n.toString || obs.consumer != consumer || obs.declaration != n then
        throw (IO.userError s!"ambiguous shared theorem {n} in {consumer}")
      previous := some n.toString
      rows := rows.push (← IO.ofExcept (theoremJson obs))
    results := results.push (Json.mkObj [("module",.str consumer.toString),("privateProjectOrder",.arr order),
      ("externalReferences",references),("theorems",.arr rows)])
  -- Store each reachable external header once. Only the table is sorted.
  -- The private importer follows every edge in header order, including repeats.
  let mut headers : Array (String × Json) := #[]
  for (mn,md) in pool.modules do
    if external.contains mn then
      let imports := md.imports.map fun i => Json.str i.module.toString
      headers := headers.push (mn.toString,Json.mkObj [("module",.str mn.toString),("imports",.arr imports)])
  unless headers.size == external.size do throw (IO.userError "incomplete external import table")
  let ordered := headers.qsort fun a b => a.1 < b.1
  let report := Json.mkObj [("schema",.str "lean.sharedTheorems.v3"),("diagnosticOnly",.bool true),
    ("compiler",.str Lean.versionString),("toolchain",.str pin),
    ("catalogSha256",.str (Noema.Hash.sha256HexBA catalog)),
    ("modules",.arr (modules.map Prod.snd)),("externalImports",.arr (ordered.map Prod.snd)),
    ("consumers",.arr results)]
  return report.compress.toUTF8

end LeanElab.SharedExport

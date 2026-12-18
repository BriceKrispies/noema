import LeanElab.Index

/-! Index the import closure of an explicitly selected set of compiled Lean modules.
The graph has its own identity. It never overwrites a full kernel export or upgrades
a source census. The index contains structural hashes, not proof certificates. -/
namespace LeanElab.Closure
open Noema Noema.Layer1 NoemaShell
open Noema.Json (J)

def graphTy := "lean.graph.Closure"
def rowTy := "lean.graph.Declaration"
def modTy := "lean.graph.Module"
def types : List (ObjId × SemObject) :=
  let refs := SourceSeq.ty .str
  let fields := [Ty.str, .bool, .int, .int, SourceSeq.ty .int, refs, refs]
  [SourceSeq.object, (rowTy,.type ⟨0,kinds.map (fun k => ⟨k,fields⟩)⟩),
   (modTy,.type ⟨0,[⟨"Module",[.str,refs,SourceSeq.ty (.adt rowTy [])]⟩]⟩),
   (graphTy,.type ⟨0,[⟨"Closure",[.str,refs,SourceSeq.ty (.adt modTy [])]⟩]⟩)]

private def strings (v : DataVal) : Except String (List String) := do
  let some xs := SourceSeq.unpack v | throw "invalid symbol sequence"
  xs.mapM fun x => do
    let .lit (.str s) := x | throw "invalid symbol"
    return s

private def rowsOf (d : DataVal) : Except String (List DataVal) :=
  match SourceSeq.unpack d with | some xs => .ok xs | none => .error "invalid declaration sequence"

private abbrev Binding := String × String

/-- The catalog supplies these only after checking the source step and its
outputs. A standalone closure has no source or executable attestations. -/
structure SourceInfo where
  path : String
  link : String
  roles : Option DataVal := none
  proof : Option String := none
  members : Std.HashSet String := {}
  programs : Std.HashMap String J := {}

private structure Roles where
  body : List String
  family : List String
  derived : Bool

private structure Signature where
  kind : String
  isUnsafe : Bool
  typeHash : Int
  bodyHash : Int
  range : DataVal
  types : List String
  refs : List String
  roles : Option Roles

private def readRoles (info : Option SourceInfo) : Except String (Std.HashMap String Roles) := do
  let some data := info.bind (·.roles) | return {}
  let mut roles := {}
  for row in ← rowsOf data do
    let .con "Roles" 0 [.lit (.str n),body,family,.lit (.bool derived)] := row
      | throw "invalid dependency roles"
    if Std.HashMap.contains roles n then throw s!"duplicate dependency roles for {n}"
    roles := Std.HashMap.insert roles n (Roles.mk (← strings body) (← strings family) derived)
  return roles

/-- Different executable environments can use the same qualified name.
Resolve references in the caller's own module and transitive imports.
Never cross an unrelated executable boundary on a name match. -/
def visibleModules (imports : Std.HashMap String (List String))
    (caller : String) : Std.HashSet String := Id.run do
  let mut queue := #[caller]
  let mut seen : Std.HashSet String := {caller}
  for i in [:imports.size] do
    let some m := queue[i]? | break
    for s in imports.getD m [] do
      unless seen.contains s do
        seen := seen.insert s
        if imports.contains s then queue := queue.push s
  return seen

private def reverseImports (imports : Std.HashMap String (List String)) :
    Std.HashMap String (List String) := Id.run do
  let mut clients : Std.HashMap String (List String) := {}
  for (m, _) in imports do clients := clients.insert m []
  for (m, deps) in imports do
    for dep in deps do
      if let some prev := clients[dep]? then clients := clients.insert dep (m :: prev)
  return clients

/-- Check all names in an affected module's scope, even if its particular
caller never mentions the conflicting import. Only names with multiple
owners can collide, and a diamond visits a shared owner just once. -/
private def checkScope (caller : String) (scope : Std.HashSet String)
    (shared : Std.HashMap String (List String)) (diagnostic : Bool)
    (conflicts : Std.HashSet Binding) : Except String (Std.HashSet Binding) := do
  let mut found : Std.HashSet String := {}
  let mut conflicts := conflicts
  for m in scope do
    for n in shared.getD m [] do
      if found.contains n then
        unless diagnostic do throw s!"multiple visible definitions of {n} in {caller}"
        conflicts := conflicts.insert (caller,n)
      found := found.insert n
  return conflicts

private def moduleNames (ms : List String) : J := .arr ((ms.mergeSort (· ≤ ·)).map J.str)

private def describeCore (graph : DataVal) (p : J)
    (sources : Std.HashMap String SourceInfo) (diagnostic : Bool) : Except String J := do
  let .con _ 0 [.lit (.str version),roots,modules] := graph | throw "invalid graph"
  let name := Repo.param? p "name"
  let uses := Repo.param? p "uses"
  let typeUses := Repo.param? p "typeUses"
  let mod := Repo.param? p "module"
  let impact := Repo.param? p "impact"
  let mut report := #[]
  let mut rows := #[]
  let mut users : Std.HashMap String (List Binding) := {}
  let mut signatures : Std.HashMap Binding Signature := {}
  let mut owners : Std.HashMap String (List String) := {}
  let mut shared : Std.HashMap String (List String) := {}
  let mut imports : Std.HashMap String (List String) := {}
  let mut count := 0
  for m in ← rowsOf modules do
    let .con _ 0 [.lit (.str mn),imps,ds] := m | throw "invalid module"
    let entries ← rowsOf ds
    count := count + entries.length
    let imported ← strings imps
    if imports.contains mn then throw s!"duplicate module {mn}"
    imports := imports.insert mn imported
    report := report.push (J.obj [("module",.str mn),("declarations",.num entries.length),
      ("imports",.arr (imported.map J.str))])
    let selected := !diagnostic && mod.all (· == mn) && [mod,name,uses,typeUses].any Option.isSome
    if !selected && impact.isNone then continue
    let roles ← readRoles sources[mn]?
    let recorded := (sources[mn]?.bind (·.roles)).isSome
    if recorded && roles.size != entries.length then throw s!"incomplete dependency roles for {mn}"
    for d in entries do
      let .con _ k [.lit (.str n), .lit (.bool uns), .lit (.int ty), .lit (.int hash), range, ts, rs] := d
        | throw "invalid declaration"
      let refs ← strings rs
      let ts ← strings ts
      if impact.isSome then
        let some kind := kinds[k]? | throw "invalid declaration kind"
        if signatures.contains (mn,n) then throw s!"duplicate declaration {mn}: {n}"
        unless ts.all refs.contains do throw s!"missing type reference in {mn}: {n}"
        if recorded then
          let some r := roles[n]? | throw s!"missing dependency roles for {mn}: {n}"
          let all := ts ++ r.body ++ r.family
          unless refs.all all.contains && all.all refs.contains do
            throw s!"inconsistent dependency roles for {mn}: {n}"
        signatures := signatures.insert (mn,n) ⟨kind,uns,ty,hash,range,ts,refs,roles[n]?⟩
        let prior := owners.getD n []
        if let [first] := prior then shared := shared.insert first (n :: shared.getD first [])
        unless prior.isEmpty do shared := shared.insert mn (n :: shared.getD mn [])
        owners := owners.insert n (mn :: prior)
        for dep in refs do users := users.insert dep ((mn,n) :: users.getD dep [])
      unless selected && name.all (· == n) && uses.all refs.contains do continue
      unless typeUses.all ts.contains do continue
      let span ← (← rowsOf range).mapM fun v => do
        let .lit (.int i) := v | throw "invalid position"
        pure (J.num i)
      let some kind := kinds[k]? | throw "invalid declaration kind"
      rows := rows.push (J.obj [("module",.str mn),("name",.str n),("kind",.str kind),
        ("unsafe",.bool uns),("typeHash",.str (toString ty)),
        ("bodyHash",if hash < 0 then .null else .str (toString hash)),
        ("range",if span.isEmpty then .null else .arr span),
        ("typeUses",.arr (ts.map J.str)),("uses",.arr (refs.map J.str))])
  let mut affected : Array Binding := #[]
  let mut visible : Std.HashMap String (Std.HashSet String) := {}
  let mut conflicts : Std.HashSet Binding := {}
  let mut target := J.null
  if let some n := impact then
    let start ← match owners.getD n [] with
      | [] => do
        if mod.isSome then throw s!"no recorded owner for {n} in the selected module"
        unless users.contains n do throw s!"unknown declaration or reference {n}"
        pure ""
      | [owner] => do
        unless mod.all (· == owner) do throw s!"{n} belongs to {owner}"
        pure owner
      | ms => do
        let some m := mod.filter ms.contains | throw s!"ambiguous declaration {n}, select its module"
        pure m
    if diagnostic then
      target := .obj [("name",.str n),("module",if start.isEmpty then .null else .str start)]
    let mut queue := #[(start,n)]
    let mut seen : Std.HashSet Binding := {(start,n)}
    let mut clients : Std.HashMap String (List String) := {}
    let mut audience : Std.HashMap String (Std.HashSet String) := {}
    for i in [:count+1] do
      let some dep := queue[i]? | break
      -- An external reference can seed a query but is not a declaration in this graph.
      if signatures.contains dep then affected := affected.push dep
      let ms := owners.getD dep.2 []
      -- A declaration need not reference itself. Reject a second owner
      -- visible alongside this binding even if the importing module never
      -- uses the name. Keep disjoint executables and unrelated names apart.
      if ms.length > 1 then
        if clients.isEmpty then clients := reverseImports imports
        for m in ms do
          unless audience.contains m do audience := audience.insert m (visibleModules clients m)
        let selected := audience.getD dep.1 {}
        for m in ms do
          if m == dep.1 then continue
          for caller in audience.getD m {} do
            if selected.contains caller then
              unless diagnostic do throw s!"multiple visible definitions of {dep.2} in {caller}"
              conflicts := conflicts.insert (caller,dep.2)
      for user in users.getD dep.2 [] do
        if !ms.isEmpty then
          if !visible.contains user.1 then
            visible := visible.insert user.1 (visibleModules imports user.1)
          let scope := visible.getD user.1 {}
          unless scope.contains dep.1 do continue
        unless seen.contains user do
          seen := seen.insert user
          queue := queue.push user
  let sorted := affected.qsort fun a b => a.2 < b.2 || (a.2 == b.2 && a.1 < b.1)
  let mut declarations := #[]
  let mut proofNames := #[]
  let mut proofs := #[]
  let mut unindexed : Std.HashSet String := {}
  let mut checkedScopes : Std.HashSet String := {}
  if impact.isSome then
    for (_,imps) in imports do
      for mn in imps do
        if !imports.contains mn then unindexed := unindexed.insert mn
  for id in sorted do
    let some sig := signatures[id]? | throw "missing affected declaration"
    if !visible.contains id.1 then visible := visible.insert id.1 (visibleModules imports id.1)
    let scope := visible.getD id.1 {}
    unless shared.isEmpty || checkedScopes.contains id.1 do
      conflicts ← checkScope id.1 scope shared diagnostic conflicts
      checkedScopes := checkedScopes.insert id.1
    let info := sources[id.1]?
    let mut deps := #[]
    let mut unresolved := false
    for n in sig.refs do
      let candidates := (owners.getD n []).filter scope.contains
      let roles := [("type",J.bool (sig.types.contains n)),
        ("body",(sig.roles.map fun r => J.bool (r.body.contains n)).getD .null),
        ("family",(sig.roles.map fun r => J.bool (r.family.contains n)).getD .null)]
      if diagnostic then
        unless candidates matches [_] do unresolved := true
        deps := deps.push (J.obj ([("name",.str n),("ownerCandidates",moduleNames candidates)] ++ roles))
        continue
      let owner ← match candidates with
        | [] => pure none
        | [m] => pure (some m)
        | _ => throw s!"multiple visible definitions of {n} in {id.1}"
      let graph := owner.bind (fun m => sources[m]?) |>.map (·.link)
      if owner.isNone then unresolved := true
      deps := deps.push (J.obj ([("name",.str n),("module",(owner.map J.str).getD .null),
        ("graph",(graph.map J.str).getD .null)] ++ roles))
    let binding := [("module",J.str id.1),("name",J.str id.2)]
    let mut unknown := #[]
    if sig.roles.isNone then unknown := unknown.push (J.str "dependencyRoles")
    if unresolved then unknown := unknown.push (J.str "dependencyOwner")
    if info.isNone then unknown := unknown.push (J.str "sourceBinding")
    if diagnostic then
      declarations := declarations.push (J.obj (binding ++ [("kind",.str sig.kind),("unsafe",.bool sig.isUnsafe),
        ("path",(info.map fun s => J.str s.path).getD .null),("dependencies",.arr deps.toList),
        ("unknown",.arr unknown.toList)]))
      continue
    let span ← (← rowsOf sig.range).mapM fun v => do
      let .lit (.int i) := v | throw "invalid source range"
      pure (J.num i)
    let check := info.bind fun s => if s.members.contains id.2 then s.proof else none
    let program := info.bind (fun s => s.programs[id.2]?)
    if check.isNone then unknown := unknown.push (J.str "checkedMember")
    if program.isNone && (sig.kind == "definition" || sig.kind == "opaque") then
      unknown := unknown.push (J.str "storedProgramAndEffects")
    declarations := declarations.push (J.obj (binding ++ [("kind",.str sig.kind),("unsafe",.bool sig.isUnsafe),
      ("path",(info.map fun s => J.str s.path).getD .null),
      ("graph",(info.map fun s => J.str s.link).getD .null),
      ("range",if span.isEmpty then .null else .arr span),
      ("origin",.str (if sig.roles.any (·.derived) then "derivedOperation"
        else if sig.kind == "recursor" then "recursor"
        else if span.isEmpty then "noSourceRange" else "sourceRange")),
      ("derivedOperation",(sig.roles.map fun r => J.bool r.derived).getD .null),
      ("dependencies",.arr deps.toList),("rolesKnown",.bool sig.roles.isSome),
      ("checkedMember",(check.map J.str).getD .null),("storedProgram",program.getD .null),
      ("unknown",.arr unknown.toList),
      ("typeHash",.str (toString sig.typeHash)),
      ("bodyHash",if sig.bodyHash < 0 then .null else .str (toString sig.bodyHash))]))
    if sig.kind == "theorem" then
      proofNames := proofNames.push (J.str id.2)
      proofs := proofs.push (J.obj binding)
  if diagnostic then
    let mut ambiguous := #[]
    for (caller,n) in conflicts.toList.mergeSort (fun a b => a.1 < b.1 || (a.1 == b.1 && a.2 ≤ b.2)) do
      if !visible.contains caller then visible := visible.insert caller (visibleModules imports caller)
      let scope := visible.getD caller {}
      ambiguous := ambiguous.push (J.obj [("scope",.str caller),("name",.str n),
        ("ownerCandidates",moduleNames ((owners.getD n []).filter scope.contains))])
    return .obj [("scope",.str "conservativeIndexedDependencies"),("target",target),
      ("possibleDeclarations",.arr declarations.toList),("ambiguousOwners",.arr ambiguous.toList),
      ("unindexedImports",moduleNames unindexed.toList)]
  return .obj [("compiler",.str version),("roots",.arr ((← strings roots).map J.str)),
               ("modules",.num report.size),("declarations",.num count),
               ("inventory",if p.get? "inventory" matches some (.bool true) then .arr report.toList else .null),
               ("matches",.arr rows.toList),("unindexedImports",.arr ((unindexed.toList.mergeSort (· ≤ ·)).map J.str)),
               ("affectedDeclarations",.arr declarations.toList),
               ("affectedTheorems",.arr proofNames.toList),("affectedProofs",.arr proofs.toList)]

def describe (graph : DataVal) (p : J)
    (sources : Std.HashMap String SourceInfo := {}) : Except String J :=
  describeCore graph p sources false

/-- The diagnostic follows every possible reverse edge in the indexed scopes.
Only a separate entry point can request it, never a flag on an impact query. -/
def inspectDependencies (graph : DataVal) (p : J)
    (sources : Std.HashMap String SourceInfo := {}) : Except String J := do
  unless (Repo.param? p "impact").isSome do throw "missing inspection target"
  describeCore graph p sources true

private def ingest (p : J) : IO (Except (Int × String × J) J) := Repo.ioErr do
  let some (.arr xs) := p.get? "roots" | throw (IO.userError "roots must be an array of compiled module names")
  if xs.isEmpty then throw (IO.userError "at least one compiled root is required")
  let roots ← xs.mapM fun v => do
    let .str s := v | throw (IO.userError "expected a module name")
    unless (Lean.Syntax.decodeNameLit ("`" ++ s)).isSome do throw (IO.userError "invalid module name")
    pure s
  IO.FS.withTempFile fun _ path => do
    let out ← exporterOutput (#["--closure",path.toString] ++ roots.toArray)
    unless out.exitCode == 0 do throw (IO.userError out.stderr)
    let data ← IO.FS.readBinFile path
    let some graph := Fast.decodeDataBA data | throw (IO.userError "invalid compiler graph encoding")
    unless Fast.encodeDataBA graph == data do throw (IO.userError "noncanonical graph encoding")
    let .obj summary ← IO.ofExcept (describe graph .null) | throw (IO.userError "invalid graph summary")
    let id := "lean.graph:" ++ Hash.sha256HexBA data
    let objects := types ++ [(id,SemObject.value ⟨.adt graphTy [],graph⟩)]
    let ops := objects.map fun (i,o) => J.obj [("put",.arr [.str i, Api.encObject o])]
    return .obj ([("graph",.str id),("_commit",.obj [("ops",.arr ops),
      ("message",.str ("Index compiled imports of " ++ ", ".intercalate roots))])] ++ summary)

def plugin : Plugin where
  name := "lean-closure"
  methods := fun _ => [
    ("lean.ingestClosure","Index compiled project dependencies of roots (array). Excludes the toolchain library.",fun _ p => ingest p),
    ("lean.closure","Read a graph by id. Optional module, name, uses, typeUses, impact, inventory.",fun sv p => pure do
      let some id := Repo.param? p "graph" | Repo.errOf Api.eParams "graph is required"
      let some (.value ⟨.adt ty [],v⟩) := (Repo.headSnapshot sv).bind (·.get? id)
        | Repo.errOf Api.eNotFound "no compiled graph under this id"
      unless ty == graphTy && id == "lean.graph:" ++ Hash.sha256HexBA (Fast.encodeDataBA v) do
        Repo.errOf Api.eRejected "compiled graph identity changed"
      (describe v p).mapError (fun e => (Api.eParams,e,.null)))]

end LeanElab.Closure

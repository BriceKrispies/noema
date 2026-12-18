import LeanElab.Catalog

/-! Invalidation for the single-literal edit rule. The two reports come from
Catalog.query on separate snapshots. The caller checks the complete inventory,
programs, proof terms and rekeying first. Nothing here approves new obligations,
discharges an unknown or accepts an impact list from the edit request. -/
namespace LeanElab.RebindImpact
open Noema Noema.Ingest NoemaShell
open Noema.Json (J)

private abbrev Binding := String × String
private abbrev Keys := Std.HashMap String String

private def field (row : J) (k : String) : Except String String := do
  let some s := Repo.param? row k | throw s!"missing impact {k}"
  return s

private def read (report : J) : Except String (List Binding × Std.HashMap Binding J × J) := do
  let some (.arr rows) := report.get? "affectedDeclarations" | throw "missing impacted declarations"
  let some (.bool true) := report.get? "wholeTreeTraceChecked" | throw "incomplete impact trace"
  let some (.arr files) := report.get? "unindexedLean" | throw "missing source scope"
  let some (.arr imports) := report.get? "unindexedImports" | throw "missing import scope"
  let mut keys := #[]
  let mut index := {}
  for row in rows do
    let key := (← field row "module",← field row "name")
    if Std.HashMap.contains index key then throw s!"duplicate impacted declaration {key}"
    index := Std.HashMap.insert index key row
    keys := keys.push key
  return (keys.toList,index,.obj [("impactSha256",.str (← field report "impactSha256")),
    ("unindexedLean",.arr files),("unindexedImports",.arr imports)])

/-- Reconstruct the required indexed inputs and declaration closure from
one compiler inventory before comparing the two impact reports. Equal
read lists can both lack an import. Catalog has checked each recorded
blob against this revision's census, including its mode and bytes.
Unindexed imports stay in the pending report as unresolved evidence. -/
def checkClosure (modules : Keys) (imports : Std.HashMap String (List String))
    (traces : Std.HashMap String (List Read))
    (declarations : Std.HashMap Binding (String × List String))
    (target : Binding) (report : J) : Except String Unit := do
  let mut paths : Keys := {}
  for (path,mn) in modules do
    if paths.contains mn then throw s!"duplicate indexed module {mn}"
    paths := paths.insert mn path
  let mut scopes : Std.HashMap String (Std.HashSet String) := {}
  let mut consumed : Std.HashMap String (Std.HashSet String) := {}
  for (path,mn) in modules do
    let some reads := traces[path]? | throw s!"missing compiler trace in {path}"
    let mut inputs : Std.HashSet String := {}
    for r in reads do
      if let .blob file mode blob := r then
        unless mode.isEmpty || blob.isEmpty do inputs := inputs.insert file
    -- Grammar.read requires the toolchain before catalog enrichment.
    -- Catalog.checkInputs reads Lake's configuration before any module.
    for required in ["lean-toolchain", "lakefile.lean"] do
      unless inputs.contains required do throw s!"missing compiler input {required} in {path}"
    let mut scope : Std.HashSet String := {}
    let mut pending := [mn]
    while !pending.isEmpty do
      let m :: rest := pending | break
      pending := rest
      if scope.contains m then continue
      let some source := paths[m]? | continue
      unless inputs.contains source do throw s!"missing compiler input {source} in {path}"
      let some deps := imports[m]? | throw s!"missing compiler imports for {m}"
      scope := scope.insert m
      pending := deps ++ pending
    scopes := scopes.insert mn scope
    consumed := consumed.insert mn inputs
  -- Resolve edges at their source before traversing them. A matching
  -- name in a disjoint executable must not create another obligation.
  let mut owners : Std.HashMap String (List String) := {}
  for ((mn,n),_) in declarations do
    owners := owners.insert n (mn :: owners.getD n [])
  let mut users : Std.HashMap Binding (List Binding) := {}
  let mut unresolved : Std.HashSet Binding := {}
  for (user,(_,refs)) in declarations do
    let some scope := scopes[user.1]? | throw s!"missing compiler scope for {user.1}"
    let some reads := consumed[user.1]? | throw s!"missing compiler inputs for {user.1}"
    for n in refs do
      let candidates := owners.getD n []
      let visible := candidates.filter scope.contains
      -- A missing intermediate module can hide a proof-only caller.
      -- A positive read of a provider plus a reference with no visible
      -- owner is evidence of a gap, never authority to select that owner.
      if visible.isEmpty then
        for owner in candidates do
          if paths[owner]?.any reads.contains then unresolved := unresolved.insert (owner,n)
      for owner in visible do
        let key := (owner,n)
        users := users.insert key (user :: users.getD key [])
  let (_,rows,_) ← read report
  let mut seen : Std.HashSet Binding := {}
  let mut pending := [target]
  while !pending.isEmpty do
    let key :: rest := pending | break
    pending := rest
    if seen.contains key then continue
    if unresolved.contains key then throw s!"unresolved indexed caller of {key.2} from {key.1}"
    let some (kind,_) := declarations[key]? | throw s!"missing compiler declaration {key}"
    let some row := rows[key]? | throw s!"missing impact obligation {key}"
    unless (← field row "kind") == kind && paths[key.1]? == some (← field row "path") do
      throw s!"misbound impact obligation {key}"
    seen := seen.insert key
    pending := users.getD key [] ++ pending
  unless seen.size == rows.size do throw "unexpected impact obligation"

/-- Preserve the names and multiplicity of actual entry effects. Missing
program evidence stays unknown and cannot stand in for an empty effect list. -/
private def program (row : J) : Except String (Option (String × List String)) := do
  match row.get? "storedProgram" with
  | some .null => return none
  | some p =>
    let some (.arr xs) := p.get? "entryEffects" | throw "missing entry effects"
    let some eff := xs.mapM J.getStr? | throw "invalid entry effects"
    return some (← field p "id",eff)
  | none => throw "missing impact program field"

/-- Match by owner and declaration, never by mutable receipt key. In this
rule neither adding nor removing a caller or theorem is authorized. -/
def pair (ids : Keys) (target : Binding) (before after : J) : Except String J := do
  let (keys,a,oldScope) ← read before
  let (fresh,b,newScope) ← read after
  unless a.contains target do throw "missing original target obligation"
  let mut rows := #[]
  for key in keys do
    let some x := a[key]? | throw "missing original impact"
    let kind ← field x "kind"
    let role := if key == target then "target" else if kind == "theorem" then "proof" else "caller"
    let some y := b[key]? | throw s!"removed {role} obligation {key}"
    unless (← field y "path") == (← field x "path") && (← field y "kind") == kind &&
        (← field x "typeHash") == (← field y "typeHash") do throw s!"changed {role} binding or type {key}"
    let graph ← field x "graph"
    let next ← field y "graph"
    unless ids[graph]? == some next do throw s!"unmapped impact graph {key}"
    let mut rekeyed := graph != next
    match x.get? "checkedMember", y.get? "checkedMember" with
    | some .null, some .null => pure ()
    | some (.str k), some (.str v) =>
      unless ids[k]? == some v do throw s!"unmapped checked member {key}"
      rekeyed := rekeyed || k != v
    | _, _ => throw s!"changed checked member coverage {key}"
    match ← program x, ← program y with
    | none, none => pure ()
    | some (k,eff), some (v,nextEff) =>
      unless ids[k]? == some v do throw s!"unmapped impacted program {key}"
      unless eff == nextEff do throw s!"changed entry effects {key}"
      rekeyed := rekeyed || k != v
    | _, _ => throw s!"changed program or effect coverage {key}"
    rows := rows.push (J.obj [("before",x),("after",y),("reason",.str role),
      ("identity",.str (if rekeyed then "rekeyed" else "retained"))])
  for key in fresh do
    unless a.contains key do throw s!"introduced impact obligation {key}"
  return .obj [("state",.str "pending"),("before",oldScope),("after",newScope),
    ("obligations",.arr rows.toList)]

/-- Ingest accumulates objects. A change of active key does not permit
deleting or overwriting the historical object. Check the actual revision
delta independently of the paired compiler inventory. Additional writer
outputs outside that inventory are reported separately, never certified.
Include both endpoints of moves even when already present in the store. -/
def snapshot (old new : Snapshot) (r : RootRec) (ids reverse : Keys) : Except String J := do
  let d := diffIdx old new
  if let k :: _ := d.removed then throw s!"removed parent object {k}"
  let head := headId r.repo r.path
  for k in d.changed do
    unless k == head || ids[k]? == some k do throw s!"unrelated parent object changed {k}"
  let other := d.added.filter (!reverse.contains ·)
  if !other.isEmpty then
    let mut extra := Std.HashSet.ofList other
    for sid in r.steps do
      if reverse.contains sid then continue
      let some step := (new.get? sid).bind StepRec.ofObject | throw "missing writer step"
      extra := extra.erase sid
      for (k,h) in step.outputs do
        if extra.contains k then
          let some o := new.get? k | throw s!"missing writer output {k}"
          unless Repo.contentHex o == h do throw s!"stale writer output {k}"
          extra := extra.erase k
    for k in other do
      if extra.contains k then throw s!"unrelated candidate object {k}"
  let mut seeds := d.added ++ d.changed
  for (x,y) in ids do
    if x != y then seeds := x :: y :: seeds
  let affected := fun (s : Snapshot) => J.arr ((s.affected seeds).map J.str)
  return .obj [("diff",Api.encDiff d),("otherWriterAdditions",.arr (other.map J.str)),
    ("affectedOld",affected old),("affectedNew",affected new)]

end LeanElab.RebindImpact

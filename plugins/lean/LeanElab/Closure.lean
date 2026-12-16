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

/-- Different executable environments can use the same qualified name.
Resolve references in the caller's own module and transitive imports.
Never cross an unrelated executable boundary on a name match. -/
private def visibleModules (imports : Std.HashMap String (List String))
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

def describe (graph : DataVal) (p : J) : Except String J := do
  let .con _ 0 [.lit (.str version),roots,modules] := graph | throw "invalid graph"
  let name := Repo.param? p "name"
  let uses := Repo.param? p "uses"
  let typeUses := Repo.param? p "typeUses"
  let mod := Repo.param? p "module"
  let impact := Repo.param? p "impact"
  let mut report := #[]
  let mut rows := #[]
  let mut users : Std.HashMap String (List Binding) := {}
  let mut proofs : Std.HashSet Binding := {}
  let mut owners : Std.HashMap String (List String) := {}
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
    let selected := mod.all (· == mn) && [mod,name,uses,typeUses].any Option.isSome
    if !selected && impact.isNone then continue
    for d in entries do
      let .con _ k [.lit (.str n), .lit (.bool uns), .lit (.int ty), .lit (.int hash), range, ts, rs] := d
        | throw "invalid declaration"
      let refs ← strings rs
      if impact.isSome then
        owners := owners.insert n (mn :: owners.getD n [])
        if k == 2 then proofs := proofs.insert (mn,n)
        for dep in refs do users := users.insert dep ((mn,n) :: users.getD dep [])
      unless selected && name.all (· == n) && uses.all refs.contains do continue
      let ts ← strings ts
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
    let mut queue := #[(start,n)]
    let mut visible : Std.HashMap String (Std.HashSet String) := {}
    let mut seen : Std.HashSet Binding := {(start,n)}
    for i in [:count+1] do
      let some dep := queue[i]? | break
      if proofs.contains dep then affected := affected.push dep
      let ms := owners.getD dep.2 []
      for user in users.getD dep.2 [] do
        unless seen.contains user do
          if !ms.isEmpty && user.1 != dep.1 then
            if !visible.contains user.1 then
              visible := visible.insert user.1 (visibleModules imports user.1)
            let scope := visible.getD user.1 {}
            unless scope.contains dep.1 do continue
            if ms.any (fun m => m != dep.1 && scope.contains m) then
              throw s!"multiple visible definitions of {dep.2} in {user.1}"
          seen := seen.insert user
          queue := queue.push user
  let sorted := affected.qsort fun a b => a.2 < b.2 || (a.2 == b.2 && a.1 < b.1)
  return .obj [("compiler",.str version),("roots",.arr ((← strings roots).map J.str)),
               ("modules",.num report.size),("declarations",.num count),
               ("inventory",if p.get? "inventory" matches some (.bool true) then .arr report.toList else .null),
               ("matches",.arr rows.toList),("affectedTheorems",.arr (sorted.toList.map (J.str ∘ Prod.snd))),
               ("affectedProofs",.arr (sorted.toList.map fun (mn,n) => .obj [("module",.str mn),("name",.str n)]))]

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

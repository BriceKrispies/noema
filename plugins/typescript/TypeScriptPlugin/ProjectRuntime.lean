import TypeScriptPlugin.NativeEdit
import TypeScriptPlugin.RuntimeOrigins
import TypeScriptPlugin.RuntimeQuery
import Noema.Coherent
import Noema.Incr.Dirty

/-! The project is the unit of publication. Runtime names local to the compiler
(including generated dispatch tables) are relocated together, then mapped back
only within the sealed unit when the reference machine is invoked. -/
namespace TypeScriptPlugin.ProjectRuntime
open Noema JsTree

private abbrev J := Lean.Json
private abbrev Names := Std.HashMap String String
private abbrev Entries := List (ObjId × SemObject)

def indexId (project : String) := "ts.runtime.index:" ++ project
def unitId (project : String) := "ts:" ++ project

mutual
private def relocate (names : Names) : Expr → Expr
  | .ref k ts => .ref (names.getD k k) ts
  | .fn a e b x => .fn a e b (relocate names x)
  | .app f x => .app (relocate names f) (relocate names x)
  | .letE x y => .letE (relocate names x) (relocate names y)
  | .con t ts n xs => .con t ts n (relocateList names xs)
  | .case x xs => .case (relocate names x) (relocateList names xs)
  | .prim p xs => .prim p (relocateList names xs)
  | .ite x y z => .ite (relocate names x) (relocate names y) (relocate names z)
  | .perform op x => .perform op (relocate names x)
  | x => x
private def relocateList (names : Names) : List Expr → List Expr
  | [] => []
  | x :: xs => relocate names x :: relocateList names xs
end

private def rewriteObject (names : Names) : SemObject → SemObject
  | .defn d => .defn { d with body := relocate names d.body }
  | obj => obj

private def descriptor (project : String) (j : J) : ObjId × SemObject :=
  (indexId project,.value ⟨.str,.lit (.str j.compress)⟩)

def status (project : String) (s : Snapshot) : Except String J := do
  let some (.value ⟨.str,.lit (.str text)⟩) := s.get? (indexId project)
    | throw "runtime.missing: ingest this project with a runtime-capable compiler"
  Lean.Json.parse text

private def validateInputs (t : Tree) (texts : Std.HashMap String String) (manifest : J) : Except String Unit := do
  let mut seen : Std.HashSet String := {}
  for row in ← manifest.getObjValAs? (Array J) "files" do
    let path ← row.getObjValAs? String "path"
    let some text := texts[path]? | throw s!"runtime.missing-input {path}"
    if seen.contains path || Hash.sha256HexBA text.toUTF8 != (← row.getObjValAs? String "sha256") then
      throw s!"runtime.invalid-input {path}"
    seen := seen.insert path
  unless seen.size == texts.size do throw "runtime.incomplete-manifest"
  let mut exported : Std.HashSet String := {}
  for file in t.files do
    let path := JsTree.unitsStr file.path
    if exported.contains path then throw s!"runtime.duplicate-input {path}"
    exported := exported.insert path
  for (path,_) in texts do
    unless path.endsWith ".json" || exported.contains path do throw s!"runtime.incomplete-export {path}"

/-- Follow references, stopping at dynamic dispatch. Keep a shortest witness
path to each request kind. These are potential dependencies, never a claim
that a call or a request necessarily happens on a particular input. -/
private def requestPaths (idx : Incr.SnapIndex) (support root : String) : J := Id.run do
  let mut todo := #[(root,[root])]
  let mut seen := ({} : Std.HashSet String).insert root
  let mut kinds : Std.HashSet String := {}
  let mut paths := #[]
  let mut dispatch := false
  for i in [:idx.size] do
    let some (id,back) := todo[i]? | break
    let some (.defn d) := idx[id]? | continue
    let localId := (id.drop support.length).toString
    if id.startsWith support then
      if ["js.heap.invoke","js.heap.invokeH","js.heap.construct", "js.heap.constructH"].contains localId then
        dispatch := true
        continue
      for op in RuntimeQuery.requests localId do
        unless kinds.contains op do
          kinds := kinds.insert op
          paths := paths.push (Lean.Json.mkObj [("request",.str op),("path",Lean.toJson back.reverse)])
    for ref in d.body.refs do
      if !seen.contains ref && idx.contains ref then
        seen := seen.insert ref
        todo := todo.push (ref,ref :: back)
  return Lean.Json.mkObj [("paths",.arr paths),("openDispatch",.bool dispatch)]

/-- The previous revision is eligible only after verifying its full compiler
inventory. Reuse a path summary only if the kernel dependency certificate
covers the whole transitive closure, including cyclic dispatch tables.
Always regenerate source anchors and compiler unknowns. -/
private def summarize (project : String) (entries : Entries) (rows : List J)
    (original : Option Snapshot) : Except String (List J × Nat) := do
  let now := Snapshot.ofList entries
  let idx := Incr.SnapIndex.of now
  let mut prior : Std.HashMap String J := {}
  let mut dirty := none
  if let some old := original then
    let previous ← status project old
    for row in ← previous.getObjValAs? (Array J) "origins" do
      prior := prior.insert (← row.getObjValAs? String "scoped") (← row.getObjVal? "requestDependencies")
    if !prior.isEmpty then dirty := Incr.reuseDirty old now idx
  let mut reused := 0
  let mut result := #[]
  for row in rows do
    let id ← row.getObjValAs? String "scoped"
    let summary ← match prior[id]? with
      | some saved => do
        if Incr.reusable dirty id then
          reused := reused + 1
          pure saved
        else pure (requestPaths idx ("ts.runtime:" ++ project ++ ":support:") id)
      | none => pure (requestPaths idx ("ts.runtime:" ++ project ++ ":support:") id)
    result := result.push (row.mergeObj (Lean.Json.mkObj [("requestDependencies",summary)]))
  return (result.toList,reused)

/-- A refused unit retains its writer and checker inventory and an explicit
reason. Never expose a partial program as an executable unit. -/
def build (project : String) (texts : Std.HashMap String String) (query input : J)
    (original : Option Snapshot) (fresh := false) : Except String (Entries × Nat) := do
  let manifest ← input.getObjVal? "manifest"
  let t ← NativeEdit.tree (input.mergeObj (Lean.Json.mkObj [
    ("sources", Lean.Json.mkObj (texts.toList.map fun (p,s) => (p,.str s)))]))
  validateInputs t texts manifest
  let t := if fresh then JsCensus.referenceTree t else t
  let inputs : JsCensus.TreeAnalysis t := {}
  let r := if fresh then JsCensus.runFresh t else JsCensus.run t inputs
  let vs := JsCensus.verdictMap t r inputs
  let counts := Lean.Json.mkObj ([Census.Cls.translated,.erased,.lexical,.refused].map fun cls =>
    (cls.name, Lean.toJson (vs.toList.countP fun (_,v) => v.cls == cls)))
  let base := Lean.Json.mkObj [("project",.str project),("compilerInputs",manifest),("nodes",counts),
    ("rules",.str "ts-checked/v1"),("hostProtocol",.str "js.host/v1"),
    ("exportDigest",.str (Hash.sha256HexBA (← input.getObjValAs? String "export").toUTF8))]
  let runtime ← match NativeEdit.checkedSnapshot t r vs with
    | .ok s => pure s
    | .error e =>
      if !e.contains "js.refused." then throw e
      return ([descriptor project (base.mergeObj (Lean.Json.mkObj [
        ("complete",.bool false),("refusal",.str e),("origins",.arr #[])]))],0)
  let defs := NativeEdit.sourceDefs t r
  let (rows,links) ← RuntimeOrigins.rows project t defs query
  unless rows.length == r.rows.length + r.consts.length do throw "runtime.incomplete-origins"
  let mut names : Names := {}
  for row in rows do
    let id ← row.getObjValAs? String "id"
    let some (.defn _) := runtime.get? id | throw s!"runtime.missing-source-definition {id}"
    names := names.insert id (← row.getObjValAs? String "scoped")
  let mut mappings := #[]
  for (id,obj) in runtime.entries do
    let dst := if obj.kind == "defn" then names.getD id ("ts.runtime:" ++ project ++ ":support:" ++ id)
      else id
    names := names.insert id dst
    mappings := mappings.push (Lean.toJson [id,dst])
  let entries := runtime.entries.map fun (id,obj) => (names.getD id id,rewriteObject names obj)
  let (summaries,reused) ← summarize project entries rows original
  let metadata := base.mergeObj (Lean.Json.mkObj [
    ("complete",.bool true),("origins",.arr summaries.toArray),("bindings",.arr mappings),
    ("constructs",Lean.toJson r.rows.length),("definitions",Lean.toJson rows.length)])
  return (descriptor project metadata :: (links ++ entries),reused)

def checkUnit (s : Snapshot) (project : String) : Except String Unit := do
  let unit := unitId project
  Coherent.check s
  let members := Std.HashSet.ofList (← Coherent.memberIds s unit)
  for (id,_) in s.entries do
    if ProjectQuery.owned project id && id != Coherent.sealId unit && !members.contains id then
      throw s!"runtime.untracked-object {id}"
  let metadata ← status project s
  let rows ← metadata.getObjValAs? (List J) "origins"
  let mut seen : Std.HashSet String := {}
  for row in rows do
    let stable ← row.getObjValAs? String "stable"
    let key := project ++ ":" ++ stable
    let target := "ts.runtime:" ++ key
    let writer := ProjectQuery.fileKey project (← row.getObjValAs? String "file")
    let symbol ← row.getObjValAs? String "symbol"
    let rule ← row.getObjValAs? String "rule"
    let [sl,sc,el,ec] ← row.getObjValAs? (List Nat) "span" | throw "runtime.invalid-span"
    let up : Layer2.Translation := ⟨RuntimeOrigins.dialect.name,key,[.defined target rule]⟩
    let down : Layer2.Link := ⟨RuntimeOrigins.dialect.name,"RuntimeDefinition",key,[.node writer 3 sl sc el ec]⟩
    unless !seen.contains target && RuntimeOrigins.dialect.rules.contains rule &&
        row.getObjValD "scoped" == .str target && row.getObjValD "writer" == .str writer &&
        members.contains writer && members.contains target && members.contains ("ts.runtime.construct:" ++ key) &&
        (symbol.isEmpty || members.contains ("l2.link:" ++ symbol)) &&
        s.get? up.object.1 == some up.object.2 && s.get? down.object.1 == some down.object.2 do
      throw s!"runtime.inconsistent-origin {key}"
    seen := seen.insert target
  for id in members do
    if id.startsWith ("ts.runtime:" ++ project ++ ":source:") && !seen.contains id then
      throw s!"runtime.missing-origin {id}"

/-- Recover the original kernel names only from a verified revision.
No compiler invocation, external libraries or live checkout are needed. -/
def load (s : Snapshot) (project : String) : Except String (Snapshot × List J × J) := do
  let some _ := s.get? (Coherent.sealId (unitId project)) | throw "runtime.missing-seal"
  checkUnit s project
  let metadata ← status project s
  unless (← metadata.getObjValAs? Bool "complete") do
    throw ("runtime.refused: " ++ (← metadata.getObjValAs? String "refusal"))
  let rows ← metadata.getObjValAs? (List J) "origins"
  let mut inverse : Names := {}
  let mut entries := #[]
  let index := Incr.SnapIndex.of s
  let mut ids : Std.HashSet String := {}
  for pair in ← metadata.getObjValAs? (Array (List String)) "bindings" do
    let [id,qualifiedId] := pair | throw "runtime.invalid-binding"
    if ids.contains id || inverse.contains qualifiedId then throw s!"runtime.duplicate-binding {id}"
    let some obj := index[qualifiedId]? | throw s!"runtime.dangling-binding {id}"
    if obj.kind == "defn" then
      unless qualifiedId.startsWith ("ts.runtime:" ++ project ++ ":") do throw "runtime.foreign-definition"
    else unless id == qualifiedId && (obj.kind == "type" || obj.kind == "effect") do
      throw s!"runtime.invalid-support {id}"
    ids := ids.insert id
    inverse := inverse.insert qualifiedId id
    entries := entries.push (id,obj)
  for row in rows do
    let id ← row.getObjValAs? String "id"
    unless inverse[(← row.getObjValAs? String "scoped")]? == some id do throw s!"runtime.invalid-origin {id}"
  return (Snapshot.ofList (entries.toList.map fun (id,obj) => (id,rewriteObject inverse obj)),rows,metadata)

end TypeScriptPlugin.ProjectRuntime

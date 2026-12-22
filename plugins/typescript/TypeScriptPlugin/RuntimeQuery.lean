import TypeScriptPlugin.JsAgree
import Noema.Incr.Index
import Noema.Query.SemanticDiff
import Noema.Lang.File
import Noema.Lang.PrintObj
import Noema.Lang.Store

/-! Read a verified, unscoped runtime snapshot. This path neither launches the
TypeScript front end nor fills gaps from the currently installed JS library. -/
namespace TypeScriptPlugin.RuntimeQuery
open Noema Noema.Incr

private abbrev J := Lean.Json

private def select (origins : List J) (key : String) (byFile := false) : Except String (List J) := do
  let fields := ["key", "id", "stable", "scoped", "construct", "symbol"] ++
    (if byFile then ["file", "writer"] else [])
  let rows := origins.filter fun row => fields.any fun field => row.getObjValD field == .str key
  if key.isEmpty || rows.isEmpty then throw s!"runtime.unknown-origin {key}"
  return rows

private def lookup (p : Program) (row : J) : Except String (DefId × DefDecl) := do
  let id ← row.getObjValAs? String "id"
  let some d := p.def? id | throw s!"runtime.missing-definition {id}"
  return (id, d)

/-- A reference includes passing a definition as a value. In particular the
invokers dispatch dynamically, so this list cannot establish a closed set of
call targets. Keep compiler unknowns separate and never turn a missing frontier
into an empty list. The host flag applies to the definition's arrow type,
independently of module initialization and any particular observation. -/
def requests (helper : String) : List String :=
  match helper with
  | "js.host.getV" | "js.host.getH" => ["get"]
  | "js.host.setV" | "js.host.setH" => ["set"]
  | "js.host.methodV" | "js.host.methodH" => ["get","apply"]
  | "js.host.applyV" | "js.host.applyH" => ["apply"]
  | "js.host.newV" | "js.host.newH" => ["new"]
  | "js.host.globalV" | "js.host.globalH" => ["global"]
  | "js.host.clockV" | "js.host.clockH" => ["clock"]
  | "js.host.loadModuleV" | "js.host.loadModuleH" => ["loadModule"]
  | "js.host.iterElemsV" | "js.host.iterElemsH" => ["iter"]
  | _ => []

private def effects (p : Program) (row : J) : Except String J := do
  let (_, d) ← lookup p row
  let refs := d.body.refs.eraseDups.filter fun id => (p.def? id).isSome
  let host := JsHost.performsHost d.ty
  let helpers := refs.filter fun id => id.startsWith "js.host."
  let dispatch := refs.filter fun id =>
    ["js.heap.invoke", "js.heap.invokeH", "js.heap.construct", "js.heap.constructH"].contains id
  let file ← row.getObjValAs? String "file"
  let initId := "js.mod.eval:" ++ file
  let init := match p.def? initId with
    | some decl => Lean.Json.mkObj [("id", .str initId), ("host", .bool (JsHost.performsHost decl.ty))]
    | none => Lean.Json.null
  return row.mergeObj (Lean.Json.mkObj [
    ("host", .bool host), ("possibleEffects", Lean.toJson (if host then [JsHost.hostEff] else [])),
    ("directRefs", Lean.toJson refs), ("hostHelpers", Lean.toJson helpers),
    ("directRequests",Lean.toJson (helpers.flatMap requests).eraseDups),
    ("dispatchRefs", Lean.toJson dispatch), ("moduleInitializer", init),
    ("unresolved", row.getObjValD "unresolved"), ("observed", .null),
    ("scope", .str "definition type and direct references, open call graph")])

private def checkEntry (p : Program) (key0 : String) : Except String Unit := do
  let key := if key0.startsWith "new:" then JsAgree.dropStr key0 4 else key0
  let found := if key.startsWith "lib:" then (p.def? ("js.lib." ++ JsAgree.dropStr key 4)).isSome
    else (p.def? (JsTranslate.unboundId key)).isSome || (p.def? (JsTranslate.defId key)).isSome
  unless found do throw s!"runtime.unknown-entry {key0}"

/-- Compare the existing JS agreement observations only. Do not infer equality
of callbacks from their ordinal, or of values hidden by rendering limits. -/
private def replay (p : Program) (c : JsAgree.Case) : Query.SemanticDiff.Observation :=
  let (out, log, _) := JsAgree.runCallDetails p c.key c.args c.answers none
  let ended := !["nohost", "invalid-host-event", "fuel"].contains out &&
    !out.startsWith "stuck:" && !out.startsWith "fail:"
  let effects := log.toArray.map fun req =>
    let unknown := req.contains "?" || (req.replace "hostfn:" "").contains "fn:"
    Noema.Json.J.obj ([("op", .str "js.host"), ("request", .str req)] ++
      if unknown then [("opaque", .bool true)] else [])
  { result := .str out, effects, traceEnded := ended, resultKnown := ended && !out.contains "?" }

def semanticDiff (before after : Snapshot) (input : String) (base head : J) : Except String String := do
  let p := (SnapIndex.of before).toProgram
  let q := (SnapIndex.of after).toProgram
  let mut seen : Std.HashSet String := {}
  let mut rows := #[]
  for line in JsAgree.caseLines input do
    let some c := JsAgree.parseCase line | throw "runtime.invalid-case"
    if seen.contains c.id then throw s!"runtime.duplicate-case {c.id}"
    checkEntry p c.key
    checkEntry q c.key
    seen := seen.insert c.id
    rows := rows.push (Query.SemanticDiff.compareCase c.id (.str line) (replay p c) (replay q c))
  if rows.isEmpty then throw "runtime.empty-cases"
  let stamp ← Noema.Json.parse (Lean.Json.mkObj [("base", base), ("head", head)]).compress
  let .obj fields := stamp | throw "runtime.invalid-stamp"
  return (Noema.Json.J.obj (fields ++ [("scope", .str "JS agreement completions and ordered host requests"),
    ("summary", Query.SemanticDiff.summary rows.toList), ("cases", .arr rows.toList)])).render ++ "\n"

/-- The same tape grammar, module evaluation, callback and request order, fuel
limit and nohost result as js-observe. No request is sent to a live host. -/
def observe (programSnap : Snapshot) (input : String) (stamp : J) : Except String String := do
  let p := SnapIndex.toProgram (SnapIndex.of programSnap)
  let mut cases := #[]
  let mut seen : Std.HashSet String := {}
  for line in JsAgree.caseLines input do
    let some c := JsAgree.parseCase line | throw "runtime.invalid-case"
    if seen.contains c.id then throw s!"runtime.duplicate-case {c.id}"
    checkEntry p c.key
    seen := seen.insert c.id
    cases := cases.push (c,Hash.sha256HexBA line.toUTF8)
  if cases.isEmpty then throw "runtime.empty-cases"
  let mut output := ""
  for (c,digest) in cases do
    let outcome := JsAgree.runCall p c.key c.args c.answers
    output := output ++ (stamp.mergeObj (Lean.Json.mkObj [
      ("id", .str c.id), ("key", .str c.key), ("outcome", .str outcome),
      ("caseDigest",.str digest)])).compress ++ "\n"
  return output

/-- Use the same kernel observer for a checked JS program. Preserve the
module initializer, host tape, callbacks and microtask checkpoint. Replay
without observation as an independent check on each reported outcome. -/
def branches (programSnap : Snapshot) (origins : List J) (key : String)
    (input : Option String) (stamp : J) : Except String String := do
  let p := SnapIndex.toProgram (SnapIndex.of programSnap)
  let [row] ← select origins key | throw s!"runtime.ambiguous-origin {key}"
  let (name,_) ← lookup p row
  unless (Check.checkEntries p programSnap.entries).isEmpty do throw "runtime.invalid-branch-program"
  let pl ← Noema.Query.Branches.plan p name
  let mut runs := #[]
  if let some text := input then
    let mut seen : Std.HashSet String := {}
    for line in JsAgree.caseLines text do
      let some c := JsAgree.parseCase line | throw "runtime.invalid-case"
      if c.id.isEmpty || seen.contains c.id then throw s!"runtime.duplicate-case {c.id}"
      seen := seen.insert c.id
      let entry := if c.key.startsWith "new:" then JsAgree.dropStr c.key 4 else c.key
      let found := if entry.startsWith "lib:" then (p.def? ("js.lib." ++ JsAgree.dropStr entry 4)).isSome
        else (p.def? (JsTranslate.unboundId entry)).isSome || (p.def? (JsTranslate.defId entry)).isSome
      unless found do throw s!"runtime.unknown-entry {c.key}"
      let (outcome,some trace) := JsAgree.runCallObserved pl.program c.key c.args c.answers (some {})
        | throw "runtime.missing-trace"
      unless outcome == JsAgree.runCall p c.key c.args c.answers do
        throw s!"runtime.trace-divergence {c.id}"
      let complete := !["fuel","nohost","invalid-host-event","stuck:"].any (outcome.startsWith ·)
      let evidence := Lean.Json.mkObj [("key",.str c.key),("caseDigest",.str (Hash.sha256HexBA line.toUTF8))]
      runs := runs.push (⟨c.id,trace,outcome,evidence,complete⟩ : Noema.Query.Branches.Observation)
    if runs.isEmpty then throw "runtime.empty-cases"
  let result ← Noema.Query.Branches.report pl runs
  return ((result.mergeObj stamp).mergeObj (Lean.Json.mkObj [("origin",row)])).compress ++ "\n"

def run (programSnap : Snapshot) (origins : List J) (args : List String) : Except String String := do
  let p := SnapIndex.toProgram (SnapIndex.of programSnap)
  match args with
  | ["export"] =>
    let text := Lang.printSnapshot programSnap
    let decoded ← ((Lang.parseObjects text).mapError (·.render))
    unless decoded.toList == programSnap.entries do
      throw "runtime.export: object round trip failed"
    return text
  | ["origins", key] =>
    let rows ← (select origins key true)
    return (Lean.Json.arr rows.toArray).compress ++ "\n"
  | ["effects"] =>
    let rows ← (origins.mapM (effects p))
    return (Lean.Json.arr rows.toArray).compress ++ "\n"
  | ["read", key] | ["effects", key] =>
    let [row] ← (select origins key)
      | throw s!"runtime.ambiguous-origin {key}"
    let result ← (effects p row)
    if args == ["read", key] then
      let (id, d) ← (lookup p row)
      let (text, _, _) := Lang.printFile { snap := programSnap } [(id, .defn d)]
      return (result.mergeObj (Lean.Json.mkObj [("definition", .str text)])).compress ++ "\n"
    else return result.compress ++ "\n"
  | _ => throw "runtime: expected read KEY, effects [KEY], origins KEY, export or observe --cases FILE"

end TypeScriptPlugin.RuntimeQuery

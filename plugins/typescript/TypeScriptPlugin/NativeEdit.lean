import TypeScriptPlugin.JsCensus
import TypeScriptPlugin.JsAgree
import TypeScriptPlugin.NativeDelta
import Noema.Lang.File
import Noema.Lang.PrintObj
import Noema.Lang.Store

/-! Checked projection of a TypeScript project. The caller pairs expression
changes with concrete writer terminals, then independently translates the
written project and compares the entire canonical program. -/
namespace TypeScriptPlugin.NativeEdit
open Noema JsTree JsLib JsTranslate JsCensus JsAgree

private abbrev J := Lean.Json

/-- No staged file is read between checking and lowering. -/
def tree (input : J) : Except String Tree := do
  let d ← Export.decode (← input.getObjValAs? String "export")
  if let p :: _ := d.check then throw p
  let sources ← input.getObjVal? "sources"
  let mut srcs := #[]
  for f in d.files do
    let path := unitsStr f.path
    let s ← sources.getObjValAs? String path
    unless s.utf8ByteSize == f.bytes && Hash.sha256HexBA s.toUTF8 == f.sha256 do
      throw s!"native.source.mismatch {path}"
    srcs := srcs.push (utf16Units s)
  return JsModules.withAliasMemo (Tree.ofDoc d srcs)

def checkedSnapshot (t : Tree) (r : Run) (vs : Std.HashMap Nat Census.Verdict := verdictMap t r) : Except String Snapshot := do
  for (c, result) in r.rows do
    if let .error e := result then throw s!"{c.key}: {e.name} {locate t e.node}"
  for (_, result) in r.constRows do
    if let .error e := result then throw s!"{e.name} {locate t e.node}"
  unless vs.size == t.nodes.size do throw "native.incomplete-node-coverage"
  for n in t.nodes do
    if let some v := vs.get? n.id then
      if v.cls == .refused then throw s!"{v.name} {v.loc}"
  let defs := defsOf r
  -- JsCensus supplies the concrete heap bootstrap and dispatch table for
  -- this program. Remove only the corresponding library defaults, before
  -- checking uniqueness of all generated, translated and library entries.
  let slots := ["js.heap.start","js.heap.invoke","js.heap.invokeH","js.heap.construct", "js.heap.constructH"]
  let lib := libraryDefs.filter fun (id,_) => !(slots.contains id && r.extra.any (·.1 == id))
  let types := [(valueId, valueDecl), (propId, propDecl)] ++ JsHeap.types ++ JsRegex.types
  let entries : List (ObjId × SemObject) := (hostEff, .effect ⟨valueTy, valueTy⟩) ::
    (types.map (fun (id, ty) => (id, .type ty))) ++
    ((lib ++ defs).map (fun (id, dd) => (id, .defn dd)))
  let mut seen : Std.HashSet String := {}
  for (id,_) in entries do
    if seen.contains id then throw s!"native.duplicate {id}"
    seen := seen.insert id
  let p := program defs
  for (id,d) in defs do
    unless typeChecks p d do throw s!"native.untyped {id}"
  return Snapshot.ofList entries

private def replacement (s : Snapshot) (id text : String) : Except String DefDecl := do
  let cs ← (Lang.parseSurface text).mapError (·.render)
  match cs.toList with
  | [.app _ "$def" [_], .app _ "$:=" [_,_]] | [.app _ "object" [_,_]] => pure ()
  | _ => throw "native.input: expected one signature and equation or one canonical definition"
  let p ← (Lang.elabFile { store := some s } text).mapError (·.render)
  -- The surface check above disallows explicit notes. Only binder display
  -- names synthesized by the elaborator can accompany the definition.
  let [(key,.defn d)] := p.objs.toList.filter (fun o => o.1 != id ++ "#names")
    | throw "native.input: extra object, hole or missing definition"
  unless key == id do throw "native.identity: changed definition name"
  return d

/-- A path is a sequence of result edges after all argument binders.
An equal guard is mandatory even if both outcomes happen to coincide. -/
private def results (arity : Nat) (path : String) (a b : Expr) : Except String (List J) := do
  match a, b with
  | .ite g t e, .ite g' t' e' =>
    unless g == g' do throw s!"writer.typescript.lower.unsupported {path}: changed condition"
    let yes ← results arity (path ++ "T") t t'
    let no ← results arity (path ++ "F") e e'
    return yes ++ no
  | .var x, .var y =>
    unless x % 2 == 0 && y % 2 == 0 && x < 2 * arity && y < 2 * arity do
      throw s!"writer.typescript.lower.unsupported {path}: not an argument"
    return [Lean.Json.mkObj [("path",.str path),("from",Lean.toJson (arity - 1 - x/2)),
      ("to",Lean.toJson (arity - 1 - y/2))]]
  | _, _ =>
    unless a == b do throw s!"writer.typescript.lower.unsupported {path}: expected parameter result"
    return []
termination_by structural a

private def resultPaths (arity : Nat) : Nat → Expr → Expr → Except String (List J)
  | 0, a, b => results arity "" a b
  | n+1, .fn dom [] cod a, .fn dom' [] cod' b => do
    unless dom == valueTy && dom == dom' && cod == cod' do throw "native.binder: parameter type changed"
    resultPaths arity n a b
  | _, _, _ => throw "writer.typescript.lower.unsupported: expected pure parameter binders"

def sourceDefs (t : Tree) (r : Run) : List (Construct × DefDecl) :=
  let consts := moduleConsts t |>.filterMap fun (n,k) => do
    let d ← r.consts.lookup (defId k)
    return (⟨k,n⟩,d)
  (r.rows.filterMap fun (c,d) => d.toOption.map (c,·)) ++ consts

private def source (t : Tree) (c : Construct) (d : DefDecl) : J :=
  Lean.Json.mkObj [("key",.str c.key),("file",.str (t.fileName c.node.file)),
    ("content",.str (Hash.contentIdOfBA (.defn d)).hex),
    ("start",Lean.toJson c.node.start),("end",Lean.toJson c.node.stop),("kind",.str c.node.kind),
    ("paths",Lean.toJson ((resultPaths (paramCount t c.node) (paramCount t c.node) d.body d.body).toOption.getD [])),
    ("leaves",Lean.toJson (NativeDelta.leaves d.body))]

def view (t : Tree) (r : Run) (input : J) (a : TreeAnalysis t := {}) : Except String J := do
  let s ← match checkedSnapshot t r (verdictMap t r a) with
    | .ok s => pure s
    | .error e => do
      if (input.getObjValAs? Bool "probe").toOption == some true && e.contains "js.refused." then
        return Lean.Json.mkObj [("refused",.str e)]
      throw e
  let defs := sourceDefs t r
  if (input.getObjValAs? Bool "exportProgram").toOption == some true then
    let text := Lang.printSnapshot s
    let decoded ← (Lang.parseObjects text).mapError (·.render)
    unless decoded.toList == s.entries do throw "native.export: object round trip failed"
    return .str text
  if (input.getObjValAs? Bool "census").toOption == some true then
    let mut readable := 0
    for (c,d) in defs do
      let id := defId c.key
      let (text,n,_) := Lang.printFile { snap := s } [(id,.defn d)]
      let parsed ← (replacement s id text).mapError (fun e => s!"native.census {id}: {e}")
      unless parsed == d do throw s!"native.census: changed definition {id}"
      readable := readable + n
    return Lean.Json.mkObj [("objects",Lean.toJson s.entries.length),
      ("equations",Lean.toJson readable),
      ("constructs",Lean.toJson r.rows.length),("definitions",Lean.toJson (defs.map fun (c,d) => source t c d))]
  let key ← input.getObjValAs? String "key"
  let id := defId key
  let [(c,old)] := defs.filter (fun x => x.1.key == key)
    | throw s!"native.target: missing or ambiguous {key}"
  let arity := paramCount t c.node
  let d ← match input.getObjVal? "replacement" with
    | .ok txt => replacement s id (← txt.getStr?)
    | .error _ => pure old
  unless old.ty == d.ty && old.params == d.params && typeChecks (program (defsOf r)) d do
    throw s!"native.signature: type, effects or body rejected for {key}"
  let paths := (resultPaths arity arity old.body d.body).toOption
  -- A lifted closure can also occur inline in its caller. Require explicit
  -- equations for all copies, and use the same snapshot for execution.
  let mut edits : Std.HashMap String DefDecl := ({} : Std.HashMap String DefDecl).insert id d
  if let .ok linked := input.getObjVal? "related" then
    for row in ← linked.getArr? do
      let other ← row.getObjValAs? String "key"
      let oid := defId other
      let [(_,base)] := defs.filter (fun x => x.1.key == other)
        | throw s!"native.target: missing or ambiguous {other}"
      let change ← replacement s oid (← row.getObjValAs? String "definition")
      if edits.contains oid || old == d || base == change then
        throw s!"native.related: duplicate or unchanged definition {other}"
      unless base.ty == change.ty && base.params == change.params && typeChecks (program (defsOf r)) change do
        throw s!"native.signature: type, effects or body rejected for {other}"
      edits := edits.insert oid change
  let entries := s.entries.map fun (k,o) => (k, ((edits.get? k).map SemObject.defn).getD o)
  let snap := Snapshot.ofList entries
  if let .ok cases := input.getObjVal? "cases" then
    let p := program ((defsOf r).map fun (k,o) => (k, (edits.get? k).getD o))
    let mut lines := #[]
    for line in caseLines (← cases.getStr?) do
      let some a := parseCase line | throw "invalid native observation"
      let result := runCall p a.key a.args a.answers
      lines := lines.push (Lean.Json.mkObj [("id",.str a.id),("key",.str a.key),("outcome",.str result)])
    return .arr lines
  let (text,_,_) := Lang.printFile { snap := snap } [(id,.defn d)]
  let boundary := String.join ((JsHost.listing t (a.boundary.read t.copyChildren)).map (· ++ "\n"))
  let delta := NativeDelta.changes old.body d.body
  return Lean.Json.mkObj [("text",.str text),("paths",Lean.toJson paths),
    ("source",source t c old),("delta",Lean.toJson delta.toOption),
    ("id",.str id),("base",.str (Hash.contentIdOfBA (.defn old)).hex),
    ("intent",.str (Hash.contentIdOfBA (.defn d)).hex),("equal",.bool (old == d)),
    ("boundary",.str boundary),("objects",Lean.toJson entries.length),
    ("inventory", Lean.toJson (defs.map (·.1.key))),("program",.str (Lang.printSnapshot snap))]

end TypeScriptPlugin.NativeEdit

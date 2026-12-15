import Noema.Query.Engine

/-! A compiler plugin can anchor a query construct in its own exact source
object. The association names that object and its repository-relative file.
A missing source object cannot supply a location. -/
namespace NoemaShell.QuerySources
open Noema Noema.Query Noema.Layer1

def typeId := "q.SourceFile"
def typeObject : ObjId × SemObject := (typeId,.type ⟨0,[⟨"File",[.str,.str]⟩]⟩)
def key (id : ObjId) := "q.source:" ++ id
def object (id path : String) : ObjId × SemObject :=
  (key id,.value ⟨.adt typeId [],.con typeId 0 [strD id,strD path]⟩)

def index (snap : Snapshot) : Index := Id.run do
  let base := Index.ofEntries snap.entries
  unless snap.entries.any (fun (id,_) => id.startsWith "q.source:") do return base
  let entries := Std.HashMap.ofList snap.entries
  let mut files : Std.HashMap String String := {}
  for (id,o) in snap.entries do
    if !id.startsWith "q.source:" then continue
    let .value ⟨.adt ty [],.con t 0 [.lit (.str source),.lit (.str path)]⟩ := o | continue
    if ty == typeId && t == typeId && id == key source && entries.contains source then
      files := files.insert source path
  if files.isEmpty then return base
  let constructs := base.constructs.map fun c => Id.run do
    if !c.file.isEmpty then return c
    let some (.value vd) := entries[Layer2.linkId c.dialect c.key]? | return c
    let some link := Layer2.Link.ofD vd.val | return c
    for down in link.down do
      let .node id how sl sc el ec := down | continue
      if let some path := files[id]? then
        return {c with file := path, how, sl, sc, el, ec, reason := ""}
    return c
  return {base with constructs, files := (dedup (base.files.toList ++ files.toList.map Prod.snd)).toArray}

/-- Standard graph commands for incoming symbol references and the checker type
at the location of a symbol. The underlying relations are also available in Datalog. -/
def answer (ix : Index) (rel arg : String) (incoming : Bool) : List String := Id.run do
  let targets := ix.matches arg
  if targets.isEmpty then return [s!"unresolved: no construct matches {arg}"]
  let mut out := []
  for c in targets do
    let mut known := []
    let mut unknown := []
    for f in ix.facts do
      match f with
      | .edge r src dst how a =>
        if r == rel && (if incoming then dst == c.name else src == c.name) then
          known := s!"  {if incoming then src else dst} at {a.pos} ({how})" :: known
      | .unknown r src hint _ _ =>
        let relevant := if incoming then hintReaches hint (dialectOf src) [c.name] [c.dialect] else src == c.name
        if r == rel && relevant then
          if let some line := unknownLine f then unknown := line :: unknown
    out := out ++ [s!"{rel} {c.name} ({whereIs c})"] ++ sortStrings known ++
      [s!"unresolved ({unknown.length}):"] ++ sortStrings unknown
  return out
end NoemaShell.QuerySources

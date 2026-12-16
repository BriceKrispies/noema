import CsharpExport.Layer2
import CsharpExport.Rows
import Noema.Query.Link
import Noema.Query.Facts
/-!
# C# constructs and facts for cross-language queries (WG-6596)

From the Roslyn export (`nsem`) this writes what the query layer reads, with the dialect `csharp-roslyn`:

* **constructs and links** (`Spec`): one object per type, method, constructor and property (the dialect's own object types
  `csharp.type` and `csharp.member`), each with its `l2.link` to the layer-1 C# tree.  The key is the assembly and the
  documentation comment id, as `CsharpExport.L2` declares, so a construct's name is the resolver rows' id of its symbol.
* **facts** (`Noema.Query.Facts`), each with the site of the operation in the export:
  * `calls`: an `Invocation`, an `ObjectCreation` or a `PropertyReference` whose target is a member of the export.
    The model's resolution is the evidence (`roslyn-semantic-model`). The body names the target by documentation id
    only: it is the caller's assembly's member when that assembly declares one (the compiler binds a name to its own
    source first), else the one assembly that does; several are an `unknown`.  Which implementations a call of an interface,
    abstract or virtual member runs is `rules/common/dispatch.dl`'s (NM-25), over the `implements_member` rows.
  * `row`: the resolver rows (NM-21, `CsharpExport.Rows`), with `--rows`. A native import's `consumes ffi:<entry point>`
    is `rules/csharp/ffi.dl`'s, over its `attribute` rows (NM-25).
  * `unknown`: reflection, `dynamic` use and run-time compiled expressions, as the export's `effect` records name them,
    with their reason; and every operation the export refused (`analysis`), so a query over a construct that holds one says so.

Everything here is pure; `QueryCmd` moves the bytes.
-/
namespace CsharpExport.Query
open Noema Noema.Layer1 Noema.Layer2 Noema.Query CsharpExport CsharpExport.L2

def tType : TypeId := "csharp.type"
def tMember : TypeId := "csharp.member"

/-- The type declarations of the dialect's two object types (a type's object id is its type id). -/
def typeObjects : List (ObjId × SemObject) :=
  [(tType, .type ⟨0, [⟨"Type", [.str, .str, .int]⟩]⟩),
   (tMember, .type ⟨0, [⟨"Method", [.str, .str, .int]⟩, ⟨"Ctor", [.str, .str, .int]⟩, ⟨"Property", [.str, .str, .int]⟩]⟩)]

def kindCtor : String → Nat
  | "method" => 0
  | "ctor" => 1
  | _ => 2

def idPrefixOf (kind : String) : String :=
  if kind == "type" then "csharp.type:" else "csharp." ++ kind ++ ":"

/-- The line and column (from 1, columns in bytes, as `Noema.Query.treeStarts` counts them) of byte `b` of a stored
tree. -/
def bytePos (t : Noema.Layer1.Tree) (b : Nat) : Nat × Nat := Id.run do
  let mut line := 1
  let mut col := 1
  let mut off := 0
  for it in t.items do
    for c in it.text.data do
      if off == b then return (line, col)
      if c == 10 then
        line := line + 1
        col := 1
      else col := col + 1
      off := off + 1
  return (line, col)

/-- The construct kind of a declaration the exporter writes no `type` or `member` record for: the synthesized entry
point of top-level statements, a primary constructor, an indexer, an operator. Other kinds have no construct. -/
def rowKind : String → Option String
  | "method" | "operator" => some "method"
  | "ctor" => some "ctor"
  | "property" | "indexer" => some "property"
  | "type" => some "type"
  | _ => none

/-- The construct specs of an export; `prefix` is the project directory in the repository (`dotnet`). Only declarations
in the repository's own files count, once per key: a partial type or method also declared in generated output (an
import generator's half) is the source's declaration. A declared symbol with no `type` or `member` record is a
construct from its `decl` row, so every symbol of a construct kind has one; `pos` places the row's bytes (path, low,
high) as lines and columns of the stored file. -/
def specs (recs : List Rec) (prefix_ : String) (pos : String → Nat → Nat → Option (Nat × Nat × Nat × Nat)) : List Spec :=
  let src := Rows.srcFiles recs
  let own := (constructs recs).filter (src.contains ·.file)
  let (seen, uniq) := own.foldl (fun (seen, acc) c => if seen.contains c.key then (seen, acc) else (seen.insert c.key, acc.push c))
    (({} : Std.HashSet String), (#[] : Array CsharpExport.L2.Construct))
  let pre := dialect.name ++ ":"
  let fromRows := (recs.filterMap Rows.ofRec).foldl (fun (seen, acc) r =>
    match r.rel, r.cols with
    | "decl", [sym, kind, _, _, _] =>
      match rowKind kind with
      | some k =>
        let key := (sym.drop pre.length).toString
        if !sym.startsWith pre || seen.contains key || !src.contains r.file then (seen, acc)
        else match pos (prefix_ ++ "/" ++ r.file) r.lo r.hi with
          | some span => (seen.insert key, acc.push { kind := k, key, asm := "", doc := "", file := r.file, span })
          | none => (seen, acc)
      | none => (seen, acc)
    | _, _ => (seen, acc)) (seen, (#[] : Array CsharpExport.L2.Construct))
  (uniq ++ fromRows.2).toList.map fun c =>
    let (sl, sc, el, ec) := c.span
    let isType := c.kind == "type"
    { dialect := dialect.name, kind := c.kind, key := c.key, objId := idPrefixOf c.kind ++ c.key
      typeId := if isType then tType else tMember
      value := .con (if isType then tType else tMember) (if isType then 0 else kindCtor c.kind)
        [strD c.key, strD (prefix_ ++ "/" ++ c.file), natD sl]
      path := prefix_ ++ "/" ++ c.file, sl, sc, el, ec }

/-! ## Facts -/

def field (s : String) : String := Noema.Query.escape s

def edgeLine (rel src dst how path : String) (sl sc el ec : Nat) : String :=
  "\t".intercalate ["edge", rel, field src, field dst, how, field path, s!"{sl}:{sc}-{el}:{ec}"]

def unknownLine (rel src hint reason path : String) (sl sc el ec : Nat) : String :=
  "\t".intercalate ["unknown", rel, field src, field hint, field reason, field path, s!"{sl}:{sc}-{el}:{ec}"]

def nameOf (key : String) : String := dialect.name ++ ":" ++ key

/-- The assemblies a call's target documentation id may name, from the caller's assembly `asm`: `asms` are the
assemblies that declare a member with that id. One is the target; several are ambiguous. -/
def targetAsms (asms : List String) (asm : String) : List String :=
  if asms.contains asm then [asm] else asms

#guard targetAsms ["A", "B"] "B" == ["B"] && targetAsms ["A"] "B" == ["A"] && targetAsms ["A", "C"] "B" == ["A", "C"]

/-- The facts of an export, one line each, in the export's order. Only sites in the repository's own files are written
(`file` records of kind `src`): SDK-generated and source-generated files are not in layer 1. With `rows`, the resolver
rows follow (`CsharpExport.Rows`). -/
def facts (recs : List Rec) (prefix_ : String) (rows : Bool := true) : List String := Id.run do
  let members : Std.HashMap String (List String) := (constructs recs).foldl (fun m c =>
    if c.kind == "type" then m else
    let asms := m.getD c.doc []
    if asms.contains c.asm then m else m.insert c.doc (asms ++ [c.asm])) {}
  let src := Rows.srcFiles recs
  let mut out : Array String := #[]
  for (asm, r) in L2.withAssembly recs do
    let nameOf (doc : String) : String := nameOf (keyOf asm doc)
    match r.tag with
    | "body" =>
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 3 ""
      let file := unhex (r.toks.getD 6 "")
      let path := prefix_ ++ "/" ++ file
      let (sl, sc, el, ec) := spanAt r 7
      let extra := unhex (r.toks.getD 11 "")
      if src.contains file && (kind == "Invocation" || kind == "ObjectCreation" || kind == "PropertyReference") then
        match members.get? extra with
        | none => pure ()
        | some asms =>
          match targetAsms asms asm with
          | [a] => out := out.push (edgeLine "calls" (nameOf owner) (CsharpExport.Query.nameOf (keyOf a extra)) "roslyn-semantic-model" path sl sc el ec)
          | as_ =>
            out := out.push (unknownLine "calls" (nameOf owner) (";".intercalate (as_.map fun a => CsharpExport.Query.nameOf (keyOf a extra)))
              s!"{extra} names a member of {as_.length} other assemblies" path sl sc el ec)
    | "effect" =>
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 1 ""
      let detail := unhex (r.toks.getD 2 "")
      let file := unhex (r.toks.getD 3 "")
      let path := prefix_ ++ "/" ++ file
      let (sl, sc, el, ec) := spanAt r 4
      -- an import declaration (`attribute|library|entry point`, or `extern`) is rules/csharp/ffi.dl's
      if !src.contains file || (kind == "pinvoke" && (detail.contains '|' || detail == "extern")) then pure ()
      else if kind == "pinvoke" then
        out := out.push (unknownLine "calls" (nameOf owner) "" s!"pinvoke: {detail}, the native boundary, the target is chosen at run time" path sl sc el ec)
      else if kind == "reflection" || kind == "expression-compile" then
        out := out.push (unknownLine "calls" (nameOf owner) "" s!"{kind}: {detail}, the target is chosen at run time" path sl sc el ec)
      else if kind == "dynamic" then
        out := out.push (unknownLine "calls" (nameOf owner) "" s!"dynamic binding ({detail}), the member is chosen at run time" path sl sc el ec)
      else
        out := out.push (edgeLine "effect" (nameOf owner) s!"effect:{kind}:{detail}" "roslyn-effect-record" path sl sc el ec)
    | "refusal" =>
      let owner := unhex (r.toks.getD 0 "")
      let why := unhex (r.toks.getD 1 "")
      let file := unhex (r.toks.getD 2 "")
      let (sl, sc, el, ec) := spanAt r 3
      if src.contains file then
        out := out.push (unknownLine "analysis" (nameOf owner) "*" s!"the export does not cover {why}" (prefix_ ++ "/" ++ file) sl sc el ec)
    | _ => pure ()
  if rows then out := out ++ (Rows.lines recs prefix_).1
  return out.toList

end CsharpExport.Query

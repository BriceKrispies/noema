import CsharpExport.Layer2
import CsharpExport.Rows
import Noema.Query.Link
import Noema.Query.Facts
/-!
# C# constructs and facts for cross-language queries (WG-6596)

From the Roslyn export (`nsem`) this writes what the query layer reads, with the dialect `csharp-roslyn`:

* **constructs and links** (`Spec`): one object per type, method, constructor and property (the dialect's own object types
  `csharp.type` and `csharp.member`), each with its `l2.link` to the layer-1 C# tree.  The key is the documentation
  comment id, as `CsharpExport.L2` declares.
* **facts** (`Noema.Query.Facts`), each with the site of the operation in the export:
  * `calls`: an `Invocation`, an `ObjectCreation` or a `PropertyReference` whose target is a member of the export.
    The model's resolution is the evidence (`roslyn-semantic-model`).  Which implementations a call of an interface,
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

/-- The construct specs of an export; `prefix` is the project directory in the repository (`dotnet`). Only declarations
in the repository's own files count, once per key: a partial type or method also declared in generated output (an
import generator's half) is the source's declaration. -/
def specs (recs : List Rec) (prefix_ : String) : List Spec :=
  let src := Rows.srcFiles recs
  let own := (constructs recs).filter (src.contains ·.file)
  let uniq := (own.foldl (fun (seen, acc) c => if seen.contains c.key then (seen, acc) else (seen.insert c.key, acc.push c))
    (({} : Std.HashSet String), (#[] : Array CsharpExport.L2.Construct))).2.toList
  uniq.map fun c =>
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

/-- The facts of an export, one line each, in the export's order. Only sites in the repository's own files are written
(`file` records of kind `src`): SDK-generated and source-generated files are not in layer 1. With `rows`, the resolver
rows follow (`CsharpExport.Rows`). -/
def facts (recs : List Rec) (prefix_ : String) (rows : Bool := true) : List String := Id.run do
  let members : Std.HashSet String := (constructs recs).foldl (fun s c => if c.kind != "type" then s.insert c.key else s) {}
  let src := Rows.srcFiles recs
  let mut out : Array String := #[]
  for r in recs do
    match r.tag with
    | "body" =>
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 3 ""
      let file := unhex (r.toks.getD 6 "")
      let path := prefix_ ++ "/" ++ file
      let (sl, sc, el, ec) := spanAt r 7
      let extra := unhex (r.toks.getD 11 "")
      if src.contains file && (kind == "Invocation" || kind == "ObjectCreation" || kind == "PropertyReference") && members.contains extra then
        out := out.push (edgeLine "calls" (nameOf owner) (nameOf extra) "roslyn-semantic-model" path sl sc el ec)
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

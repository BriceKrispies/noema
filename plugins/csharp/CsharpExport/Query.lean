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
    The model's resolution is the evidence (`roslyn-semantic-model`).  A call of an interface member is also an
    unknown `calls` (the implementation is chosen at run time: `virtual-dispatch`); its implementations are the
    `implements_member` rows, which rules match (NM-25), not guessed here.
  * `consumes`: an extern method imported from a native library consumes the C ABI symbol `ffi:<entry point>`, the
    entry point the import attribute names (else the method's name; evidence `csharp-pinvoke`).
  * `row`: the resolver rows (NM-21, `CsharpExport.Rows`), with `--rows`.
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

/-- The construct specs of an export; `prefix` is the project directory in the repository (`dotnet`). -/
def specs (recs : List Rec) (prefix_ : String) : List Spec :=
  (constructs recs).map fun c =>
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

/-- The entry point a native import names: the third field of a `DllImport`/`LibraryImport` effect detail
(`attribute|library|entry point`, the member's own name when the attribute gives none); an `extern` without an import
attribute is bound by its own name. -/
def ffiEntry (owner detail : String) : String :=
  match detail.splitOn "|" with
  | [_, _, entry] => if entry.isEmpty then (((owner.splitOn "(").headD owner).splitOn ".").getLast?.getD owner else entry
  | _ => (((owner.splitOn "(").headD owner).splitOn ".").getLast?.getD owner

#guard ffiEntry "M:A.Native.Version" "System.Runtime.InteropServices.DllImportAttribute|fees|fee_version" == "fee_version"
#guard ffiEntry "M:A.Native.Quote(System.Int32)" "extern" == "Quote"

/-- The facts of an export, one line each, in the export's order. Only sites in the repository's own files are written
(`file` records of kind `src`): SDK-generated and source-generated files are not in layer 1. With `rows`, the resolver
rows follow (`CsharpExport.Rows`). -/
def facts (recs : List Rec) (prefix_ : String) (rows : Bool := true) : List String := Id.run do
  let members : Std.HashSet String := (constructs recs).foldl (fun s c => if c.kind != "type" then s.insert c.key else s) {}
  let ifaceTypes : Std.HashSet String := recs.foldl (fun s r =>
    if r.tag == "type" && r.toks.getD 1 "" == "Interface" then s.insert (unhex (r.toks.getD 0 "")) else s) {}
  let src := Rows.srcFiles recs
  -- the owner type of a member: `M:A.B.C.m(..)` belongs to `T:A.B.C`
  let ownerType (doc : String) : String :=
    let body := (doc.drop 2).toString
    let head := (body.splitOn "(").headD body
    "T:" ++ (".".intercalate ((head.splitOn ".").dropLast))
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
        -- the implementations are the `implements_member` and `overrides` rows, matched by rules (NM-25)
        if ifaceTypes.contains (ownerType extra) then
          out := out.push (unknownLine "calls" (nameOf owner) ""
            s!"virtual dispatch: {extra} is an interface member, its implementation is chosen at run time" path sl sc el ec)
    | "effect" =>
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 1 ""
      let detail := unhex (r.toks.getD 2 "")
      let file := unhex (r.toks.getD 3 "")
      let path := prefix_ ++ "/" ++ file
      let (sl, sc, el, ec) := spanAt r 4
      if !src.contains file then pure ()
      else if kind == "pinvoke" && (detail.contains '|' || detail == "extern") then
        out := out.push (edgeLine "consumes" (nameOf owner) ("ffi:" ++ ffiEntry owner detail) "csharp-pinvoke" path sl sc el ec)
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

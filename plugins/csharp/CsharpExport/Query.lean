import CsharpExport.Layer2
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
    unknown `calls` (the implementation is chosen at run time: `virtual-dispatch`).
  * `consumes`: an extern method imported from a native library consumes the C ABI symbol `ffi:<name>` (evidence
    `csharp-pinvoke`).
  * `unknown`: reflection, `dynamic` use and run-time compiled expressions, as the export's `effect` records name them,
    with their reason; and every operation the export refused (`analysis`), so a query over a construct that holds one says so.
* **provides**: the minimal-API routes (`MapGet`, `MapPost`, ...) are registered in top-level statements, which the export
  has no member for; they are unknowns of relation `provides` naming the route, never edges.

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

/-- A route template with its parameters replaced by `{}`: `/reports/fees/{memberId:long}` is `/reports/fees/{}`. -/
def normRoute (p : String) : String := Id.run do
  let mut out := ""
  let mut depth := 0
  for c in p.toList do
    if c == '{' then
      if depth == 0 then out := out ++ "{}"
      depth := depth + 1
    else if c == '}' then depth := depth - 1
    else if depth == 0 then out := out.push c
  return out

/-- The facts of an export, one line each, in the export's order. -/
def facts (recs : List Rec) (prefix_ : String) : List String := Id.run do
  let members : List String := (constructs recs).filter (·.kind != "type") |>.map (·.key)
  let ifaceTypes : List String := recs.filterMap fun r =>
    if r.tag == "type" && r.toks.getD 1 "" == "Interface" then some (unhex (r.toks.getD 0 "")) else none
  -- the owner type of a member: `M:A.B.C.m(..)` belongs to `T:A.B.C`
  let ownerType (doc : String) : String :=
    let body := (doc.drop 2).toString
    let head := (body.splitOn "(").headD body
    "T:" ++ (".".intercalate ((head.splitOn ".").dropLast))
  let isIfaceMember (doc : String) : Bool := ifaceTypes.contains (ownerType doc)
  -- the members of other types with the interface member's name and parameter list: the implementations in the export
  let implementors (doc : String) : List String :=
    let tail := (doc.drop (ownerType doc).length).toString
    members.filter fun m => m != doc && m.endsWith tail && !isIfaceMember m
  -- the body records by owner, to read a route's literal argument
  let bodies := recs.filter (·.tag == "body")
  let mut out : List String := []
  for r in recs do
    match r.tag with
    | "body" =>
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 3 ""
      let path := prefix_ ++ "/" ++ unhex (r.toks.getD 6 "")
      let (sl, sc, el, ec) := spanAt r 7
      let extra := unhex (r.toks.getD 11 "")
      if kind == "Invocation" || kind == "ObjectCreation" || kind == "PropertyReference" then
        if members.contains extra then
          out := out ++ [edgeLine "calls" (nameOf owner) (nameOf extra) "roslyn-semantic-model" path sl sc el ec]
          if isIfaceMember extra then
            let impls := implementors extra
            out := out ++ [unknownLine "calls" (nameOf owner) (";".intercalate (impls.map nameOf))
              s!"virtual dispatch: {extra} is an interface member, its implementation is chosen at run time (candidates: the same member of {impls.length} other types of the export)" path sl sc el ec]
        else if kind == "Invocation" && extra.startsWith "M:Microsoft.AspNetCore.Builder.EndpointRouteBuilderExtensions.Map" then
          -- the route is the first literal argument: a child `Argument` of this invocation holding a `Literal`
          let lit := bodies.findSome? fun b =>
            if unhex (b.toks.getD 0 "") == owner && b.toks.getD 3 "" == "Literal" && b.toks.getD 2 "" != "-" then
              let (a, c, _, _) := spanAt b 7
              if (a > sl || (a == sl && c ≥ sc)) && a ≤ el then
                let t := unhex (b.toks.getD 11 "")
                if t.startsWith "/" then some t else none
              else none
            else none
          let verb := ((extra.drop 70).toString.splitOn "(").headD ""
          match lit with
          | some route =>
            out := out ++ [unknownLine "provides" (nameOf owner) ("http:" ++ verb.toUpper ++ " " ++ normRoute route)
              s!"route registered in a top-level statement (no member of the export holds it): {verb} {route}" path sl sc el ec]
          | none => out := out ++ [unknownLine "provides" (nameOf owner) "http:*" "route registration with a route that is not a literal" path sl sc el ec]
    | "effect" =>
      let owner := unhex (r.toks.getD 0 "")
      let kind := r.toks.getD 1 ""
      let detail := unhex (r.toks.getD 2 "")
      let path := prefix_ ++ "/" ++ unhex (r.toks.getD 3 "")
      let (sl, sc, el, ec) := spanAt r 4
      if kind == "pinvoke" then
        let name := (((owner.splitOn "(").headD owner).splitOn ".").getLast?.getD owner
        out := out ++ [edgeLine "consumes" (nameOf owner) ("ffi:" ++ name) "csharp-pinvoke" path sl sc el ec]
      else if kind == "reflection" || kind == "expression-compile" then
        out := out ++ [unknownLine "calls" (nameOf owner) "" s!"{kind}: {detail}, the target is chosen at run time" path sl sc el ec]
      else if kind == "dynamic" then
        out := out ++ [unknownLine "calls" (nameOf owner) "" s!"dynamic binding ({detail}), the member is chosen at run time" path sl sc el ec]
      else
        out := out ++ [edgeLine "effect" (nameOf owner) s!"effect:{kind}:{detail}" "roslyn-effect-record" path sl sc el ec]
    | "refusal" =>
      let owner := unhex (r.toks.getD 0 "")
      let why := unhex (r.toks.getD 1 "")
      let path := prefix_ ++ "/" ++ unhex (r.toks.getD 2 "")
      let (sl, sc, el, ec) := spanAt r 3
      out := out ++ [unknownLine "analysis" (nameOf owner) "*" s!"the export does not cover {why}" path sl sc el ec]
    | _ => pure ()
  return out

end CsharpExport.Query

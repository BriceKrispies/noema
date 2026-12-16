import Noema.Layer2.Contract
import CsharpExport.Model
/-!
# The C# dialect of layer 2 (WG-6542)

Layer 2 of `docs/VISION.md` holds one language's meaning after its front end; for C# that is the Roslyn semantic model
exported by `plugins/csharp/exporter`.  The dialect follows `Noema.Layer2.Contract`:

* **constructs**: one per named type (store object `csharp.type:<key>`), and one per method, constructor and property
  (`csharp.method:`, `csharp.ctor:`, `csharp.property:`, all of the type `csharp.member`, told apart by the constructor
  0, 1, 2).  A construct's key is its assembly and its Roslyn documentation comment id, `<assembly>:<doc id>` (`T:`,
  `M:`, `P:` ... with the full signature of a method): the documentation id is the language's own and stable across
  edits to other members, but unique only within an assembly (two programs' top-level statements are both
  `M:Program.{Main}$(System.String[])`). The construct's name, `csharp-roslyn:<assembly>:<doc id>`, is the resolver
  rows' id of the symbol (NM-38), as a library symbol is `lib:<assembly>:<doc id>`.
* **links down** (`l2.link:csharp-roslyn:<key>`): the layer-1 node (C# syntax, NSYN plugin `csharp`) the construct's
  span is in.  `linkOf` takes that node as an argument; finding it in the store is the ingest's job.  A construct with
  no span is `Unlinked "no-span"`, one with no syntax node is `Unlinked "no-syntax-item"`.
* **links up** (`l2.up:csharp-roslyn:<key>`): none yet.  The translation to layer 3 is not written, so no construct
  has an `l2.up` object; `Coverage` counts them as untranslated.  The rule ids are declared for that translation.
-/
namespace CsharpExport.L2
open Noema Noema.Layer2

def dialect : Dialect :=
  { name := "csharp-roslyn"
    grammar := "csharp"
    kinds :=
      [ { name := "type", typeId := "csharp.type", idPrefix := "csharp.type:", ctor := none },
        { name := "method", typeId := "csharp.member", idPrefix := "csharp.method:", ctor := some 0 },
        { name := "ctor", typeId := "csharp.member", idPrefix := "csharp.ctor:", ctor := some 1 },
        { name := "property", typeId := "csharp.member", idPrefix := "csharp.property:", ctor := some 2 } ]
    rules := ["csharp-roslyn.type", "csharp-roslyn.method", "csharp-roslyn.ctor", "csharp-roslyn.property"]
    keys := "the assembly and the Roslyn documentation comment id of the symbol, `<assembly>:<doc id>` (T:, M:, P:)" }

/-- A construct of the export: its kind, key (`<assembly>:<doc id>`), assembly, documentation id, file and span. -/
structure Construct where
  kind : String
  key : String
  asm : String
  doc : String
  file : String
  span : Nat × Nat × Nat × Nat
  deriving Repr, BEq

/-- The key of a symbol of an assembly. -/
def keyOf (asm doc : String) : String := asm ++ ":" ++ doc

/-- The assembly of each record: the one its project segment names (`project` records), `""` before the first. -/
def withAssembly (recs : List Rec) : List (String × Rec) :=
  (recs.foldl (fun (acc : String × Array (String × Rec)) r =>
    let asm := if r.tag == "project" then unhex (r.toks.getD 2 "") else acc.1
    (asm, acc.2.push (asm, r))) ("", #[])).2.toList

/-- The constructs of a decoded export, in the export's order. -/
def constructs (recs : List Rec) : List Construct :=
  (withAssembly recs).filterMap fun (asm, r) =>
    match r.tag with
    | "type" =>
      let d := unhex (r.toks.getD 0 "")
      some ⟨"type", keyOf asm d, asm, d, unhex (r.toks.getD 4 ""), spanAt r 5⟩
    | "member" =>
      let d := unhex (r.toks.getD 0 "")
      some ⟨r.toks.getD 2 "", keyOf asm d, asm, d, unhex (r.toks.getD 7 ""), spanAt r 8⟩
    | _ => none

/-- The layer-1 link of one construct: `syn` is the syntax node its span is in, with the `how` of the layer-2
contract (1 exact, 2 by name, 3 contained), when the store has one. -/
def linkOf (c : Construct) (syn : Option (String × Nat)) : Link :=
  let (sl, sc, el, ec) := c.span
  let down : Down :=
    if sl == 0 then .unlinked "no-span"
    else
      match syn with
      | none => .unlinked "no-syntax-item"
      | some (item, how) => .node item how sl sc el ec
  ⟨dialect.name, c.kind, c.key, [down]⟩

end CsharpExport.L2

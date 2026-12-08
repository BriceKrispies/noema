import Noema.Query.Nodes
import Noema.Query.Facts
import Noema.Query.Index
/-!
# C# minimal-API routes for cross-language queries (WG-6596)

The Roslyn export has no records for top-level statements, so `app.MapGet("/health", handler)` is read from the stored
layer-1 tree of the file (the `csharp` grammar): a call of a member named `MapGet`, `MapPost`, `MapPut`, `MapDelete` or
`MapPatch` whose first argument is a string literal.  The route is handled by a pseudo-source `route:<METHOD> <path>` that
`provides` the endpoint and `calls` the constructs the handler's own calls name (matched by the text `Type.Method` against
the stored `csharp-roslyn` constructs; several matches make an unknown `calls` listing them).  Pure.
-/
namespace CsharpExport.Routes
open Noema Noema.Layer1 Noema.Query

structure File where
  path : String
  tree : Tree
  ns : Array Node
  cs : Array (Array Nat)

def File.ofTree (kinds : Array String) (path : String) (t : Tree) : File :=
  let ns := nodes kinds t
  ⟨path, t, ns, children ns⟩

def File.kids (f : File) (i : Nat) : Array Nat := f.cs.getD i #[]
def File.node (f : File) (i : Nat) : Node := f.ns.getD i default
def File.text (f : File) (i : Nat) : String := nodeText f.tree (f.node i)

def File.args (f : File) (call : Nat) : List Nat :=
  match (f.kids call).find? fun c => (f.node c).kind == "argument_list" with
  | none => []
  | some a => ((f.kids a).filter fun c => (f.node c).kind == "argument").toList

def File.within (f : File) (c i : Nat) : Bool :=
  let a := f.node c
  let b := f.node i
  a.first ≤ b.first && b.last ≤ a.last

/-- The text of a string literal argument: its content nodes. -/
def File.literal (f : File) (arg : Nat) : Option String :=
  (f.kids arg).findSome? fun c =>
    if (f.node c).kind == "string_literal" then
      some ((f.kids c).foldl (fun acc k => if (f.node k).kind == "string_literal_content" then acc ++ f.text k else acc) "")
    else none

def routeVerbs : List (String × String) :=
  [("MapGet", "GET"), ("MapPost", "POST"), ("MapPut", "PUT"), ("MapDelete", "DELETE"), ("MapPatch", "PATCH")]

def clean (s : String) : String := (s.replace " " "").replace "\n" "" |>.replace "\r" ""

def line (k rel src x y path : String) (n : Node) : String :=
  "\t".intercalate [k, rel, escape src, escape x, escape y, escape path, s!"{n.sl}:{n.sc}-{n.el}:{n.ec}"]

/-- The fact lines of the routes of a file; `members` are the `csharp-roslyn` construct names of the store. -/
def facts (members : Array String) (f : File) : List String := Id.run do
  let mut out : List String := []
  let calls := (List.range f.ns.size).filter fun i => (f.node i).kind == "invocation_expression"
  for c in calls do
    let callee := match (f.kids c)[0]? with | some k => clean (f.text k) | none => ""
    match routeVerbs.find? fun (m, _) => callee.endsWith ("." ++ m) with
    | none => pure ()
    | some (_, verb) =>
      match f.args c with
      | a0 :: rest =>
        match f.literal a0 with
        | none => pure ()
        | some route =>
          let n := f.node c
          let src := s!"route:{verb} {normRoute route}"
          out := out ++ [line "edge" "provides" src s!"http:{verb} {normRoute route}" "csharp-map-literal" f.path n]
          match rest with
          | h :: _ =>
            for i in List.range f.ns.size do
              if f.within h i && (f.node i).kind == "invocation_expression" then
                let t := match (f.kids i)[0]? with | some k => clean (f.text k) | none => ""
                if t.contains '.' then
                  let cands := members.toList.filter fun m =>
                    let head := (m.splitOn "(").headD m
                    head.endsWith ("." ++ t)
                  match cands with
                  | [m] => out := out ++ [line "edge" "calls" src m "csharp-callee-name" f.path (f.node i)]
                  | [] => pure ()
                  | ms => out := out ++ [line "unknown" "calls" src (";".intercalate ms) s!"`{t}` names {ms.length} members by name" f.path (f.node i)]
          | [] => pure ()
      | [] => pure ()
  return out

end CsharpExport.Routes

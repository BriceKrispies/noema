import Lean
import Noema.Layer1.Model
import Noema.Graph.Hash

/-! Print an import-only Lean module from its compiled import table. Line endings
and the final newline are source facts. A candidate must match the Git blob's
SHA-256 before the index records a writer for the file. -/
namespace LeanElab.Header
open Lean Noema Noema.Layer1

def importId := "lean.elab.Import"
def layoutId := "lean.elab.HeaderLayout"
def headerId := "lean.elab.Header"

def importType : SemObject := .type ⟨0, [⟨"Import", [.str, .bool, .bool, .bool]⟩]⟩
def layoutType : SemObject := .type ⟨0, [⟨"Unknown", []⟩, ⟨"Exact", [.str, .bool, .bool]⟩]⟩

def importD (i : Import) : DataVal := .con importId 0 [strD i.module.toString,
  .lit (.bool i.importAll), .lit (.bool i.isExported), .lit (.bool i.isMeta)]

def readImport : DataVal → Option Import
  | .con _ 0 [.lit (.str n), .lit (.bool all), .lit (.bool exp), .lit (.bool metaFlag)] => do
    return { module := ← Syntax.decodeNameLit ("`" ++ n), importAll := all, isExported := exp, isMeta := metaFlag }
  | _ => none

/-- The compiler inserts two imports of Init unless the source specified prelude.
Preserve source order, visibility, meta imports and import-all semantics. -/
private def lines (isModule : Bool) (imports : List Import) : List String :=
  let implicitInit : List Import := [{ module := `Init }, { module := `Init, isMeta := true }]
  let noPrelude := imports.take 2 == implicitInit
  let explicit := if noPrelude then imports.drop 2 else imports
  (if isModule then ["module"] else []) ++ (if noPrelude then [] else ["prelude"]) ++ explicit.map fun i =>
    (if isModule && i.isExported then "public " else "") ++ (if i.isMeta then "meta " else "") ++
    "import " ++ (if i.importAll then "all " else "") ++ i.module.toString

def render (isModule : Bool) (imports : List Import) (crlf finalNewline : Bool) : String :=
  let nl := if crlf then "\r\n" else "\n"
  nl.intercalate (lines isModule imports) ++ (if finalNewline then nl else "")

def layout (data : ModuleData) (digest : Option String) : DataVal := Id.run do
  if data.constants.isEmpty then
    if let some expected := digest then
      for crlf in [false, true] do
        for eol in [true, false] do
          let src := render data.isModule data.imports.toList crlf eol
          if Noema.Hash.sha256HexBA src.toUTF8 == expected then
            return .con layoutId 1 [strD expected, .lit (.bool crlf), .lit (.bool eol)]
  return .con layoutId 0 []

end LeanElab.Header

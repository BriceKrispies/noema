import LeanElab.SortReplay
import NoemaShell.SortAnalysis
import Noema.Layer1.SourceSeq
import Noema.Api.Codec
import Noema.Ingest.Refusals

/-! WG-7179. Keep a dependent Lean declaration at its full type. A native
record is data, never an executable Noema definition or transaction authority.
Revalidate its identity, dependencies and diagnostic against the live imports
and submit the decoded body to the kernel before making any equality claim. -/
namespace LeanElab.DefinitionStore
open Lean Noema.Layer1

def diagnosticTy := "lean.native.SortSite"
def definitionTy := "lean.native.Definition"

def schema : List (Noema.ObjId × Noema.SemObject) := [
  SourceSeq.object,
  (diagnosticTy, .type ⟨0, [⟨"Site", [.str, .str, .str]⟩]⟩),
  (definitionTy, .type ⟨0, [⟨"Definition", [
    .str, .str, .str, SourceSeq.ty .str, SourceSeq.ty .str,
    SourceSeq.ty (.adt diagnosticTy []), .str]⟩]⟩)]

def key (n : Name) := "lean.native.definition:" ++ n.toString

structure Request where
  root : Name
  causes : Array Name

private def text (s : String) : Noema.DataVal := .lit (.str s)

private def references (e : Expr) : Noema.DataVal :=
  SourceSeq.pack ((e.getUsedConstants.qsort Name.lt).map fun n => text n.toString)

/-- Keep original type and value dependencies distinct. The names are
observations of the imported Lean environment, not additional store ids. -/
private def record (req : Request) (pin : String) (payload : Json) :
    MetaM (Noema.DataVal × Array String) := do
  let env ← getEnv
  let some (.defnInfo d) := env.find? req.root | throwError "no definition {req.root}"
  let some idx := env.getModuleIdxFor? req.root | throwError "no owner for {req.root}"
  let owner := env.header.moduleNames[idx.toNat]!
  let mut sites := #[]
  let mut kinds := #[]
  for cause in req.causes do
    let diag ← NoemaShell.SortAnalysis.analyze req.root cause
    kinds := kinds.push diag.kind
    sites := sites.push (Noema.DataVal.con diagnosticTy 0 [
      text cause.toString, text diag.kind, text (toJson diag).compress])
  return (.con definitionTy 0 [
    text req.root.toString, text owner.toString, text pin,
    references d.type, references d.value, SourceSeq.pack sites,
    text payload.compress], kinds)

/-- Resolve exact compiler names. A formatted name must identify just one
imported constant. Never rebuild a Lean.Name by splitting printed text. -/
def resolve (env : Environment) (wanted : Array String) :
    Except String (Std.HashMap String Name) := do
  let members := Std.HashSet.ofArray wanted
  let mut out := {}
  for md in env.header.moduleData do
    for ci in md.constants do
      let n := ci.name
      let s := n.toString (escape := false)
      if !members.contains s then continue
      if let some other := (out : Std.HashMap String Name)[s]? then
        unless n == other do throw s!"ambiguous imported name {s}"
      out := out.insert s n
  for s in wanted do
    unless out.contains s do throw s!"unknown imported name {s}"
  return out

def capture (reqs : Array Request) (pin : String) : MetaM (Array (String × String)) := do
  let .ok terms := SortReplay.capture (← getEnv) (reqs.map (·.root))
    | throwError "failed to capture Lean declarations"
  unless terms.size == reqs.size do throwError "incomplete capture"
  let mut rows := #[]
  for req in reqs, term in terms do
    match term with
    | .error why => throwError "capture {req.root}: {why}"
    | .ok data =>
      let (obj, _) ← record req pin data
      rows := rows.push (key req.root, Noema.Api.dataHexBA obj)
  return rows

/-- The caller supplies the expected names, causes and environment pin
independently of the database. Refuse a missing, reordered or stale row. -/
def replay (reqs : Array Request) (pin : String) (rows : Array (String × String)) :
    MetaM (Array Json) := do
  unless reqs.size == rows.size do throwError "wrong readback count"
  let mut data := #[]
  let mut tags := #[]
  for req in reqs, (id, hex) in rows do
    unless key req.root == id do throwError "wrong declaration key {id}"
    let .ok val := Noema.Api.decDataHexBA hex | throwError "malformed value {id}"
    let .con _ 0 [_, _, _, _, _, _, .lit (.str raw)] := val | throwError "bad shape {id}"
    let .ok payload := Json.parse raw | throwError "malformed terms {id}"
    let (expected, kinds) ← record req pin payload
    unless val == expected && Noema.Api.dataHexBA expected == hex do
      throwError "stale metadata, dependencies, environment or noncanonical encoding for {id}"
    data := data.push (req.root, payload)
    tags := tags.push kinds
  let .ok checks := SortReplay.replay (← getEnv) data | throwError "declaration replay failed"
  unless checks.size == rows.size do throwError "incomplete declaration replay"
  let mut result := #[]
  for req in reqs, kinds in tags, check in checks do
    let outcome := match check with
      | .ok axs => ("axioms", toJson (axs.map (·.toString)))
      | .error why => ("refused", Json.str why)
    result := result.push (Json.mkObj [
      ("root", toJson (req.root.toString (escape := false))),
      ("key", toJson (key req.root)), ("kinds", toJson kinds), outcome])
  return result

end LeanElab.DefinitionStore

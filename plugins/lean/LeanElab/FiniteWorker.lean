import LeanElab.Finite
import LeanElab.DefinitionWorker
import LeanElab.Export

namespace LeanElab.Finite
open Lean Noema Noema.Layer1
open Noema.Json (J)

private def domains (d : DefinitionVal) : Option (List String) := do
  guard (d.safety == .safe && d.levelParams.isEmpty)
  let mut ty := d.type
  let mut dom := #[]
  for _ in [:7] do
    let .forallE _ arg body _ := ty | break
    guard ([``Bool,``Unit,``Nat,``Int,``String].any arg.isConstOf)
    dom := dom.push arg.constName!.toString
    ty := body
  guard ([``Bool,``Unit,``Nat,``Int,``String,``Char,``UInt8,``UInt16,``UInt32,``UInt64].any ty.isConstOf)
  -- Kernel reduction of chained String.append materializes character lists
  -- for each prefix. Only literal string results enter automatic replay.
  if ty.isConstOf ``String && dom.all (fun a => a == "Bool" || a == "Unit") then
    guard (d.value.consumeMData matches .lit (.strVal _))
  return dom.toList

private def lower (env : Environment) (d : DefinitionVal) (dom : List String)
    (pre : String) : IO (Option DataVal) := do
  let finite := (inputs dom).toOption
  let n := d.name
  let ctx : Lean.Core.Context := {fileName := n.toString,fileMap := FileMap.ofString ""}
  let ir := NoemaShell.Ingest.irName n
  let decls ← if finite.isSome then do
      let (found,_) ← ((NoemaShell.Ingest.ingest [n]).run').toIO ctx {env}
      let tree := found.pruneTo [ir]
      unless tree.unsupported.isEmpty do return none
      pure tree.decls
    else do
      -- A reflected lambda cannot call another function. Do not chase an
      -- unbounded dependency closure only to discover an unsupported body.
      let action := (NoemaShell.Ingest.ingestOne n).run.run {}
      let ((.ok (),st),_) ← action.run'.toIO ctx {env} | return none
      unless st.pending.isEmpty do return none
      pure st.decls.toList
  let .ok objects := Noema.Ingest.translate pre decls | return none
  let snap := Snapshot.ofList objects
  if let .error _ := Check.checkSnapshot snap then return none
  let id := pre ++ "." ++ ir
  let prog := snap.toProgram
  let mut calls := #[]
  for args in finite.getD [] do
    let lits := args.map Api.encLit
    let .ok reply := Definition.compareCall env d prog id lits | return none
    let some result := reply.get? "result" | return none
    calls := calls.push (.con callTy 0 [SourceSeq.pack (lits.toArray.map (strD ∘ J.render)),strD result.render])
  let table ← if finite.isSome then
      pure (DataVal.con tableTy 0 [strD n.toString,strD id,SourceSeq.pack (dom.toArray.map strD),
        SourceSeq.pack calls])
    else do
      let some (.defn body) := snap.get? id | return none
      let result := (dom.foldl (fun t _ => t.bindingBody!) d.type).constName!.toString
      let some term := reflectBody body dom result | return none
      let .ok ty := Lean.Kernel.check env {} term | return none
      unless Lean.Kernel.isDefEqGuarded env {} ty d.type &&
          Lean.Kernel.isDefEqGuarded env {} term d.value do return none
      pure (DataVal.con symbolicTy 0 [strD n.toString,strD id,SourceSeq.pack ((result :: dom).toArray.map strD),
        strD (Hash.contentIdOfBA (.defn body)).hex])
  let members := objects.toArray.map fun (key,o) =>
    DataVal.con "Object" 0 [strD key,bytesD (Fast.encObjectBA o)]
  return some (.con "Program" 0 [table,SourceSeq.pack members])

/-- Only definitions that survived translation, snapshot checking, reduction
and Lean kernel equality on all inputs are exported. This does not establish
a claim about the other declarations in the same source file. -/
def verified (env : Environment) (defs : Array ConstantInfo) (digest : String) : IO (Array DataVal) := do
  let mut tables := #[]
  let verbose := (← IO.getEnv "NOEMA_CATALOG_TRACE") == some "1"
  for ci in defs do
    let .defnInfo d := ci | continue
    let some dom := domains d | continue
    if (rangeOf env ci).isNone then continue
    if verbose then IO.eprintln s!"  translating {d.name}"
    try
      if let some v ← lower env d dom ("lean.eval." ++ digest) then tables := tables.push v
    catch e =>
      if verbose then IO.eprintln s!"  unsupported {d.name}: {e}"
  return tables

end LeanElab.Finite

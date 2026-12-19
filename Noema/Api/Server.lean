import Noema.Api.Handle
import Noema.Api.Deploy
import Noema.Incr.Validation
import Noema.Incr.Plan
import Noema.Wasm.Diff
import Noema.Api.Optimize
import Noema.Api.Cost
/-!
# The complete pure server

`Server.handle` dispatches every method of the agent interface: the store,
transaction, query and execution methods of `Noema.Api.Handle` and the
deployment methods of `Noema.Api.Deploy`.  The shell (`NoemaShell.Rpc`) calls
only this function.
-/
namespace Noema.Api
open Noema.Api.Deploy (DeployState deployMethods callDeploy)
open Noema.Json

structure Server where
  api : ApiState
  deploy : DeployState := {}
  /-- Incremental type-check cache; valid by construction (`refresh_valid`). -/
  checks : Incr.Cache (Option (Except Check.Diag Unit)) := Incr.Cache.empty

def Server.init : Server := { api := ApiState.init }

def incrDescriptions : List (String × String) :=
  [("incr.plan", "Incremental regeneration plan between revisions a and b: changed, affected (reverse dependencies), dependency-ordered layers and bounded jobs."),
   ("wasm.run", "Lower an expression to IR, generate a WebAssembly module, validate it and run it in the pure Wasm interpreter. Imports resolve only against 'grants' (default none: a module needing any import is refused, Noema.Wasm.instantiate_ungranted). 'compare': also run the IR machine and report agreement."),
   ("incr.check", "Incrementally type check every object of a revision, reusing cached results of objects whose dependencies are unchanged (Noema.Incr.checkCache_values: equals clean checking). Set validate=true to compare all results to a fresh check and replace mismatches.")]

def deployDescriptions : List (String × String) :=
  deployMethods.map (fun m => (m.name, m.summary)) ++ incrDescriptions ++
  Optimize.optimizeMethods.map (fun m => (m.name, m.summary)) ++
  Cost.costMethods.map (fun m => (m.name, m.summary))

def encIds (xs : List ObjId) : J := .arr (xs.map .str)

def incrCall (sv : Server) (m : String) (p : J) : Option (R (Server × J)) :=
  match m with
  | "incr.plan" => some do
    let a ← pNat p "a" 0
    let b ← pNat p "b" 0
    let some ra := sv.api.store.getRev a | fail eNotFound s!"no revision {a}"
    let some rb := sv.api.store.getRev b | fail eNotFound s!"no revision {b}"
    let batch ← pNat p "batch" 16
    let pl := Incr.planWith ra.snapshot rb.snapshot (Incr.defaultPriority rb.snapshot []) batch
    .ok (sv, .obj [("changed", encIds pl.changed), ("affected", encIds pl.affected),
                   ("layers", .arr (pl.layers.map encIds)), ("jobs", .arr (pl.jobs.map encIds)),
                   ("guarantees", encIds ["Noema.Incr.plan_complete", "Noema.Incr.plan_order", "Noema.Incr.plan_nodup"])])
  | "incr.check" => some do
    let rv ← revOf sv.api p
    let candidate := Incr.checkCache sv.checks rv.snapshot
    let validate ← match p.get? "validate" with
      | none => pure false
      | some (.bool v) => pure v
      | some _ => fail eParams "validate must be a boolean"
    let checked := if validate then Incr.Validation.validateCheck candidate rv.snapshot
      else ⟨candidate, true⟩
    let r := checked.value
    let errs := r.values.filterMap fun (id, v) => match v with
      | some (.error d) => some (J.obj [("object", .str id), ("diagnostic", encDiag d)])
      | _ => none
    .ok ({ sv with checks := r.cache }, .obj ((if validate then
          [("matchedFresh", J.bool checked.matched)] else []) ++ [("rev", .num rv.id), ("objects", .num r.values.length),
          ("recomputed", encIds r.recomputed), ("errors", .arr errs),
          ("guarantee", .str "Noema.Incr.checkCache_values")]))
  | "wasm.run" => some do
    let rv ← revOf sv.api p
    let e ← decExprP p
    let grants ← match p.get? "grants" with
      | some j => liftD (decList (fun x => need x.getStr? "grants are import names") j)
      | none => .ok []
    match Check.infer rv.snapshot.toProgram [] [] e with
    | .error d => fail eType "expression does not type check (wasm.run grants no effects to the checker)" (encDiag d)
    | .ok _ => pure ()
    match Compile.lower rv.snapshot e with
    | .error _ => fail eRejected "lowering failed"
    | .ok prog =>
      match Wasm.Gen.genWasmChecked prog with
      | .error why => fail eRejected why
      | .ok (m, info) =>
      let diags := Wasm.validate m
      let (wo, _) := Wasm.Diff.runWasm m info grants Wasm.Diff.noHost
      let bytes := Wasm.encodeBytes m
      let cmp := if (match p.get? "compare" with | some (.bool true) => true | _ => false) then
          let r := Wasm.Diff.diffReport rv.snapshot e Wasm.Diff.noHost (some grants)
          J.obj [("ir", .str r.ir.fmt), ("agree", .bool (r.ir.beq r.wasm)), ("roundTrip", .bool r.roundTrip)]
        else .null
      .ok (sv, .obj [("bytes", .num bytes.size), ("valid", .bool diags.isEmpty), ("diagnostics", .num diags.length),
                     ("imports", .arr ((Wasm.Gen.requiredImports prog).map .str)), ("grants", .arr (grants.map .str)),
                     ("outcome", .str wo.fmt), ("compare", cmp),
                     ("guarantees", encIds ["Noema.Wasm.instantiate_ungranted", "Noema.Wasm.invoke_no_hostCall_empty"])])
  | _ => none

def Server.handleJ (sv : Server) (req : J) (extra : List (String × String) := []) : Server × J :=
  let id := (req.get? "id").getD .null
  let params := (req.get? "params").getD (.obj [])
  match req.get? "method" with
  | some (.str m) =>
    match callDeploy sv.api.store sv.deploy m params with
    | some (.ok (ds, r)) => ({ sv with deploy := ds }, ok id r)
    | some (.error (c, msg, d)) => (sv, err id c msg d)
    | none =>
      match Optimize.callOptimize sv.api.store m params with
      | some (.ok r) => (sv, ok id r)
      | some (.error (c, msg, d)) => (sv, err id c msg d)
      | none =>
      match Cost.callCost sv.api.store m params with
      | some (.ok r) => (sv, ok id r)
      | some (.error (c, msg, d)) => (sv, err id c msg d)
      | none =>
      match incrCall sv m params with
      | some (.ok (sv', r)) => (sv', ok id r)
      | some (.error (c, msg, d)) => (sv, err id c msg d)
      | none => let (a, r) := Api.handleJ (deployDescriptions ++ extra) sv.api req; ({ sv with api := a }, r)
  | _ => let (a, r) := Api.handleJ (deployDescriptions ++ extra) sv.api req; ({ sv with api := a }, r)

/-- Answer a request that has been parsed already (a large request is parsed once). -/
def Server.handleParsed (sv : Server) (parsed : Except String J) (extra : List (String × String) := []) :
    Server × String :=
  match parsed with
  | .error e => (sv, (err .null eParse e).render)
  | .ok req => let (sv', r) := sv.handleJ req extra; (sv', r.render)

def Server.handle (sv : Server) (line : String) (extra : List (String × String) := []) : Server × String :=
  sv.handleParsed (parse line) extra

end Noema.Api

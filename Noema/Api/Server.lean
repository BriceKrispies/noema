import Noema.Api.Handle
import Noema.Api.Deploy
import Noema.Incr.Cache
import Noema.Incr.Plan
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
  checks : Incr.Cache (Option (Except Check.Diag Unit)) := []

def Server.init : Server := { api := ApiState.init }

def incrDescriptions : List (String × String) :=
  [("incr.plan", "Incremental regeneration plan between revisions a and b: changed, affected (reverse dependencies), dependency-ordered layers and bounded jobs."),
   ("incr.check", "Incrementally type check every object of a revision, reusing cached results whose dependency closure is byte-identical (Noema.Incr.checkCache_values: equals clean checking).")]

def deployDescriptions : List (String × String) :=
  deployMethods.map (fun m => (m.name, m.summary)) ++ incrDescriptions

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
    let r := Incr.checkCache sv.checks rv.snapshot
    let errs := r.values.filterMap fun (id, v) => match v with
      | some (.error d) => some (J.obj [("object", .str id), ("diagnostic", encDiag d)])
      | _ => none
    .ok ({ sv with checks := r.cache }, .obj [("rev", .num rv.id), ("objects", .num r.values.length),
          ("recomputed", encIds r.recomputed), ("errors", .arr errs),
          ("guarantee", .str "Noema.Incr.checkCache_values")])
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
      match incrCall sv m params with
      | some (.ok (sv', r)) => (sv', ok id r)
      | some (.error (c, msg, d)) => (sv, err id c msg d)
      | none => let (a, r) := Api.handleJ (deployDescriptions ++ extra) sv.api req; ({ sv with api := a }, r)
  | _ => let (a, r) := Api.handleJ (deployDescriptions ++ extra) sv.api req; ({ sv with api := a }, r)

def Server.handle (sv : Server) (line : String) (extra : List (String × String) := []) : Server × String :=
  match parse line with
  | .error e => (sv, (err .null eParse e).render)
  | .ok req => let (sv', r) := sv.handleJ req extra; (sv', r.render)

end Noema.Api

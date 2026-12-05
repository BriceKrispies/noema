import Noema.Api.Handle
import Noema.Api.Deploy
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

def Server.init : Server := { api := ApiState.init }

def deployDescriptions : List (String × String) :=
  deployMethods.map fun m => (m.name, m.summary)

def Server.handleJ (sv : Server) (req : J) : Server × J :=
  let id := (req.get? "id").getD .null
  let params := (req.get? "params").getD (.obj [])
  match req.get? "method" with
  | some (.str m) =>
    match callDeploy sv.api.store sv.deploy m params with
    | some (.ok (ds, r)) => ({ sv with deploy := ds }, ok id r)
    | some (.error (c, msg, d)) => (sv, err id c msg d)
    | none => let (a, r) := Api.handleJ deployDescriptions sv.api req; ({ sv with api := a }, r)
  | _ => let (a, r) := Api.handleJ deployDescriptions sv.api req; ({ sv with api := a }, r)

def Server.handle (sv : Server) (line : String) : Server × String :=
  match parse line with
  | .error e => (sv, (err .null eParse e).render)
  | .ok req => let (sv', r) := sv.handleJ req; (sv', r.render)

end Noema.Api

import NoemaShell.Shell
import Noema.Query.Engine
import NoemaShell.QuerySources
import Noema.Query.Derived
/-!
# Reading and writing the objects of a query (WG-6596)

The shell side shared by every tool that hands objects to the store or reads a snapshot for a query: open the database,
take the head snapshot, commit a list of objects in batches through `txn.commit` (the same path every plugin uses),
and build the query `Index`.  Plugins call these; nothing here knows a language.
-/
namespace NoemaShell.FactStore
open Noema Noema.Json Noema.Api NoemaShell

def req (id : Nat) (method : String) (params : J) : String :=
  (J.obj [("jsonrpc", .str "2.0"), ("id", .num id), ("method", .str method), ("params", params)]).render

def errorOf (resp : String) : Option String :=
  match parse resp with
  | .ok j => (j.get? "error").map (·.render)
  | .error e => some s!"unparsed response: {e}"

/-- The head snapshot of the main branch. -/
def head? (sv : Server) : Option Snapshot := do
  let r ← sv.api.store.head Store.mainBranch
  let rv ← sv.api.store.getRev r
  some rv.snapshot

def chunks (n : Nat) (xs : List α) : List (List α) :=
  go (xs.length + 1) xs
where
  go : Nat → List α → List (List α)
    | 0, _ => []
    | _, [] => []
    | f + 1, ys => ys.take (max n 1) :: go f (ys.drop (max n 1))

/-- Commits objects in batches of `batch`; objects already stored with the same content id are sent again (the store keeps
one). Returns the server after the last commit, or the first error. -/
def commitObjects (h : Rpc.Hooks) (sv : Server) (objs : List (ObjId × SemObject)) (message : String) (batch : Nat := 200) :
    IO (Except String Server) := do
  let mut st := sv
  let mut n := 1
  for grp in chunks batch objs do
    -- one stage per batch (WG-6711): the encoding and rendering of the request, then the RPC step's own spans
    let (st', resp) ← Telemetry.stage "facts.batch" do
      Telemetry.attrNat "objects" (fun _ => grp.length)
      let line ← Telemetry.spanPure (fun _ => "facts.batch.encode") fun _ =>
        req n "txn.commit" (J.obj [("message", .str message), ("ops", .arr (grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]))])
      Telemetry.attrNat "request_bytes" (fun _ => line.utf8ByteSize)
      Rpc.step h st line
    n := n + 1
    match errorOf resp with
    | some e => return .error s!"txn.commit: {String.ofList (e.toList.take 600)}"
    | none => st := st'
  return .ok st

/-- A derived output is published only after all its transactions succeed. -/
structure BatchStep where
  objects : List (ObjId × SemObject)
  publish : IO Unit := pure ()

/-- Materialize a projection of the checked head once. The producer sees only
that projection and may write only outside its domain (including absent keys).
Carry forward each actual committed server, retaining the normal transaction
boundaries and checks. Even a step with no writes must check the session. -/
def deriveBatch (path message : String) (reads : ObjId → Bool)
    (prepare : List (ObjId × SemObject) → IO α) (items : List ι)
    (name : ι → String) (derive : α → ι → IO BatchStep) : IO Unit := do
  if items.isEmpty then return
  withCheckedServer path fun h sv => do
    let some snap := head? sv | throw (IO.userError "no head revision")
    let input ← prepare (snap.entries.filter fun p => reads p.1)
    let mut state := sv
    for item in items do
      let current := state
      state ← Telemetry.stage "facts.program" do
        Telemetry.attr "program" fun _ => name item
        try
          if let some e ← h.checkSession then throw (IO.userError e)
          let step ← derive input item
          if step.objects.any (fun p => reads p.1) then
            throw (IO.userError "output overlaps the cached input domain")
          let result ← Telemetry.stage "facts.commit" (commitObjects h current step.objects message)
          let next ← IO.ofExcept result
          if let some e ← h.checkSession then throw (IO.userError e)
          step.publish
          pure next
        catch e => throw (IO.userError s!"{name item}: {e}")

/-- Commits `puts`, then removes `removes`, in transactions of `batch` operations. A change or removal of a stored
value needs an equivalence unless the transaction authorizes it: `authorize` names the objects whose change or removal
is intended. Returns the server after the last commit, or the first error. -/
def commitOps (h : Rpc.Hooks) (sv : Server) (puts : List (ObjId × SemObject)) (removes : List ObjId) (message : String)
    (authorize : Std.HashSet ObjId := {}) (batch : Nat := 200) : IO (Except String Server) := do
  let ops : List (ObjId × J) := puts.map (fun (id, o) => (id, J.obj [("put", .arr [.str id, encObject o])])) ++
    removes.map fun id => (id, J.obj [("remove", .str id)])
  let mut st := sv
  let mut n := 1
  for grp in chunks batch ops do
    let auth := (grp.filter fun (id, _) => authorize.contains id).map fun (id, _) => J.str id
    let (st', resp) ← Rpc.step h st (req n "txn.commit" (J.obj [("message", .str message), ("ops", .arr (grp.map (·.2))),
      ("authorizedChanges", .arr auth)]))
    n := n + 1
    match errorOf resp with
    | some e => return .error s!"txn.commit: {String.ofList (e.toList.take 600)}"
    | none => st := st'
  return .ok st

/-- The query index of the head snapshot of a store database. -/
def loadIndex (dbPath : String) : IO Noema.Query.Index := do
  let (db, sv) ← openServer dbPath
  -- the engine also answers from the derivation's edges (lowered declared heads)
  let ix := match head? sv with
    | some snap =>
      let es := snap.entries
      let ix := QuerySources.index snap
      { ix with facts := ix.facts ++ Noema.Query.derivedEdges es }
    | none => {}
  Sqlite.close db
  return ix

end NoemaShell.FactStore

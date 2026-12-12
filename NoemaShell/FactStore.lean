import NoemaShell.Shell
import Noema.Query.Engine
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
def commitObjects (h : Rpc.Hooks) (sv : Server) (objs : List (ObjId × SemObject)) (message : String) (batch : Nat := 200)
    (authorize : Bool := false) : IO (Except String Server) := do
  let mut st := sv
  -- with `authorize`, replacing an object's content is an intended change (a re-ingest), not one to prove
  let auth (grp : List (ObjId × SemObject)) : List (String × J) :=
    if authorize then [("authorizedChanges", J.arr (grp.map fun p => .str p.1))] else []
  let mut n := 1
  for grp in chunks batch objs do
    -- one stage per batch (WG-6711): the encoding and rendering of the request, then the RPC step's own spans
    let (st', resp) ← Telemetry.stage "facts.batch" do
      Telemetry.attrNat "objects" (fun _ => grp.length)
      let line ← Telemetry.spanPure (fun _ => "facts.batch.encode") fun _ =>
        req n "txn.commit" (J.obj ([("message", .str message), ("ops", .arr (grp.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]))] ++ auth grp))
      Telemetry.attrNat "request_bytes" (fun _ => line.utf8ByteSize)
      Rpc.step h st line
    n := n + 1
    match errorOf resp with
    | some e => return .error s!"txn.commit: {String.ofList (e.toList.take 600)}"
    | none => st := st'
  return .ok st

/-- Remove objects by id, in batches of `batch`; every id must be in the head snapshot. -/
def removeObjects (h : Rpc.Hooks) (sv : Server) (ids : List ObjId) (message : String) (batch : Nat := 200) :
    IO (Except String Server) := do
  let mut st := sv
  let mut n := 1
  for grp in chunks batch ids do
    let ops := grp.map fun id => J.obj [("remove", .str id)]
    let (st', resp) ← Rpc.step h st (req n "txn.commit"
      (J.obj [("message", .str message), ("ops", .arr ops), ("authorizedChanges", .arr (grp.map .str))]))
    n := n + 1
    match errorOf resp with
    | some e => return .error s!"txn.commit: {String.ofList (e.toList.take 600)}"
    | none => st := st'
  return .ok st

/-- The query index of the head snapshot of a store database. -/
def loadIndex (dbPath : String) : IO Noema.Query.Index := do
  let (db, sv) ← openServer dbPath
  let ix := match head? sv with
    | some snap => Noema.Query.Index.ofEntries snap.entries
    | none => {}
  Sqlite.close db
  return ix

end NoemaShell.FactStore

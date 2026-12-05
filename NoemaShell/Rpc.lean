import Noema.Api.Server
/-!
# JSON-RPC over stdio (imperative shell)

Reads one JSON-RPC request per line from stdin, answers it with the pure
`Noema.Api.Server.handle`, and writes one response line.  All semantic work
happens in the pure core; this loop only moves bytes and, when the store
changed, asks the persistence hook to write it.  If persisting fails (for
example another process committed first) the change is not acknowledged: the
response is replaced by a structured error and the state is reloaded.
-/
namespace NoemaShell.Rpc
open Noema Noema.Api Noema.Json

structure Hooks where
  /-- Persist the step from the first to the second state; `some msg` on failure. -/
  persist : Server → Server → IO (Option String) := fun _ _ => pure none
  /-- Fresh state after a failed persist. -/
  reload : Server → IO Server := pure
  /-- Methods implemented by the shell (they need files or processes). -/
  shell : List (String × String × (Server → J → IO (Except (Int × String × J) J))) := []

def storeChanged (a b : Server) : Bool :=
  a.api.store.revs.length != b.api.store.revs.length || a.api.store.branches != b.api.store.branches ||
  a.api.store.proposals.length != b.api.store.proposals.length ||
  (a.api.store.proposals.map (reprStr ·.state)) != (b.api.store.proposals.map (reprStr ·.state))

def stripRight (s : String) : String := String.ofList (s.toList.reverse.dropWhile Char.isWhitespace).reverse

/-- Answer one line, persisting if needed. -/
def step (h : Hooks) (st : Server) (line : String) : IO (Server × String) := do
  if let .ok req := parse line then
    if let some (.str m) := req.get? "method" then
      if let some (_, _, f) := h.shell.find? (·.1 == m) then
        let id := (req.get? "id").getD .null
        let r ← try f st ((req.get? "params").getD (.obj [])) catch e => pure (.error (5, s!"shell failure: {e}", .null))
        return (st, match r with
          | .ok j => (ok id j).render
          | .error (c, msg, d) => (err id c msg d).render)
  let (st', resp) := st.handle line (h.shell.map fun (n, d, _) => (n, d))
  if storeChanged st st' then
    match ← h.persist st st' with
    | none => pure (st', resp)
    | some msg =>
      let id := match parse line with | .ok j => (j.get? "id").getD .null | .error _ => .null
      pure (← h.reload st, (err id 4 "not persisted: the change was not committed" (.str msg)).render)
  else pure (st', resp)

partial def loop (h : Hooks) (stdin : IO.FS.Stream) (stdout : IO.FS.Stream) (st : Server) : IO Server := do
  let line ← stdin.getLine
  if line.isEmpty then return st
  let l := stripRight line
  if l.isEmpty then loop h stdin stdout st else
  let (st', resp) ← step h st l
  stdout.putStrLn resp
  stdout.flush
  loop h stdin stdout st'

def serve (h : Hooks) (st : Server) : IO Server := do
  loop h (← IO.getStdin) (← IO.getStdout) st

def request (method params : String) : String :=
  s!"\{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":{(J.str method).render},\"params\":{params}}"

end NoemaShell.Rpc

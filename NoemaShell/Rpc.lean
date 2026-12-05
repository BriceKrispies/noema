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

def storeChanged (a b : Server) : Bool :=
  a.api.store.revs.length != b.api.store.revs.length || a.api.store.branches != b.api.store.branches ||
  a.api.store.proposals.length != b.api.store.proposals.length ||
  (a.api.store.proposals.map (reprStr ·.state)) != (b.api.store.proposals.map (reprStr ·.state))

def stripRight (s : String) : String := String.ofList (s.toList.reverse.dropWhile Char.isWhitespace).reverse

/-- Answer one line, persisting if needed. -/
def step (h : Hooks) (st : Server) (line : String) : IO (Server × String) := do
  let (st', resp) := st.handle line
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

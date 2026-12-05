import Noema.Api.Server
/-!
# JSON-RPC over stdio (imperative shell)

Reads one JSON-RPC request per line from stdin, answers it with the pure
`Noema.Api.handle`, and writes one response line.  All semantic work happens in
the pure core; this loop only moves bytes and (when a persistence hook is
given) saves the store after each state-changing request.
-/
namespace NoemaShell.Rpc
open Noema Noema.Api

/-- Hooks the shell provides around the pure handler. -/
structure Hooks where
  /-- Called after a request changed the store (persistence). -/
  persist : Server → Server → IO Unit := fun _ _ => pure ()

partial def loop (h : Hooks) (stdin : IO.FS.Stream) (stdout : IO.FS.Stream) (st : Server) : IO Server := do
  let line ← stdin.getLine
  if line.isEmpty then return st
  let l := String.ofList (line.toList.reverse.dropWhile Char.isWhitespace).reverse
  if l.isEmpty then loop h stdin stdout st else
  let (st', resp) := st.handle l
  if st'.api.store.revs.length != st.api.store.revs.length || st'.api.store.branches != st.api.store.branches
     || st'.api.store.proposals.length != st.api.store.proposals.length then
    h.persist st st'
  stdout.putStrLn resp
  stdout.flush
  loop h stdin stdout st'

def serve (h : Hooks) (st : Server) : IO Server := do
  loop h (← IO.getStdin) (← IO.getStdout) st

/-- One request from the command line. -/
def callOnce (st : Server) (method : String) (params : String) : Server × String :=
  st.handle s!"\{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":{(Json.J.str method).render},\"params\":{params}}"

end NoemaShell.Rpc

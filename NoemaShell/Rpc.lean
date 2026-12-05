import Noema.Api.Handle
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
  persist : ApiState → ApiState → IO Unit := fun _ _ => pure ()
  extra : List (String × String) := []

partial def loop (h : Hooks) (stdin : IO.FS.Stream) (stdout : IO.FS.Stream) (st : ApiState) : IO ApiState := do
  let line ← stdin.getLine
  if line.isEmpty then return st
  let l := String.ofList (line.toList.reverse.dropWhile Char.isWhitespace).reverse
  if l.isEmpty then loop h stdin stdout st else
  let (st', resp) := handle h.extra st l
  if st'.store.revs.length != st.store.revs.length || st'.store.branches != st.store.branches
     || st'.store.proposals.length != st.store.proposals.length then
    h.persist st st'
  stdout.putStrLn resp
  stdout.flush
  loop h stdin stdout st'

def serve (h : Hooks) (st : ApiState) : IO ApiState := do
  loop h (← IO.getStdin) (← IO.getStdout) st

/-- One request from the command line. -/
def callOnce (st : ApiState) (method : String) (params : String) : ApiState × String :=
  handle [] st s!"\{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":{(Json.J.str method).render},\"params\":{params}}"

end NoemaShell.Rpc

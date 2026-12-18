import Std.Data.HashSet
import Noema.Api.Server
import Noema.Api.Candidate
import NoemaShell.Telemetry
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

/-- A plugin query has no effects or commit channel. Its reply can be
discarded if a concurrent writer invalidates the input snapshot. -/
abbrev StoreRead := String × String × (Server → J → R J)

structure Hooks where
  /-- Persist the step from the first to the second state; `some msg` on failure. -/
  persist : Server → Server → IO (Option String) := fun _ _ => pure none
  /-- Fresh state after a failed persist. -/
  reload : Server → IO Server := pure
  /-- Methods implemented by the shell (they need files or processes). -/
  shell : List (String × String × (Server → J → IO (Except (Int × String × J) J))) := []
  /-- Installed pure constructors. Only the API can turn their output into a store change. -/
  editRules : List Candidate.Rule := []
  storeReads : List StoreRead := []
  /-- Runs before a pure method handles a request: the shell's chance to attach what only it can
  establish (e.g. that a Lean proof was accepted by the sandboxed checker) to the commit policy
  for this one request.  The attestation is cleared again afterwards. -/
  prepare : Server → J → IO Server := fun sv _ => pure sv
  /-- Return a reason only for a confirmed version change. Failures opening
  the store or reading the version throw and do not authorize a retry. -/
  checkSession : IO (Option String) := pure none
  /-- Discard partially loaded state if opening or hydration fails. -/
  invalidate : IO Unit := pure ()
  /-- Runs before every request: the shell's chance to finish opening the store.  A store opened lazily is
  built on the first request that reaches the server (WG-6473), so a session reads nothing it is not asked. -/
  ready : Server → IO Server := pure
  /-- Answers a request without the pure server when the shell can, before `ready`: a store opened lazily
  answers read requests on demand (`Noema.Api.demandJ`, WG-6473).  `none` sends the request on. -/
  answer : Server → J → IO (Option String) := fun _ _ => pure none
  /-- Read-only shell methods can use an isolated database reader before
  opening the mutable session. The result never enters commit dispatch. -/
  readShell : String → J → Option (IO (Except (Int × String × J) J)) := fun _ _ => none

def storeChanged (a b : Server) : Bool :=
  a.api.store.revs.length != b.api.store.revs.length || a.api.store.branches != b.api.store.branches ||
  a.api.store.proposals.length != b.api.store.proposals.length ||
  (a.api.store.proposals.map (reprStr ·.state)) != (b.api.store.proposals.map (reprStr ·.state))

def stripRight (s : String) : String := String.ofList (s.toList.reverse.dropWhile Char.isWhitespace).reverse

/-- Answer one line, persisting if needed. -/
def clearAttestation (sv : Server) : Server :=
  let api := sv.api
  { sv with api := { api with policy := { api.policy with primAttested := [] },
                              primPolicy := { api.primPolicy with attested := [] } } }

def request (method params : String) : String :=
  s!"\{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":{(J.str method).render},\"params\":{params}}"

/-- JSON preserves repeated keys. Reject an ambiguous envelope before any
lookup can choose a method, request id or set of parameters. -/
private def duplicateEnvelopeKey : J → Bool
  | .obj fields => (Std.HashSet.ofList (fields.map Prod.fst)).size != fields.length
  | _ => false

/-- The method named by a request line (for telemetry names only). -/
def methodOf (line : String) : String :=
  match parse line with
  | .ok req =>
    if duplicateEnvelopeKey req then "(invalid request)"
    else match req.get? "method" with | some (.str m) => m | _ => "(no method)"
  | .error _ => "(unparsed)"

private def handlePure (h : Hooks) (st : Server) (parsed : Except String J) : Server × String := Id.run do
  if let .ok req := parsed then
    if let some (.str m) := req.get? "method" then
      if let some (_,_,read) := h.storeReads.find? (·.1 == m) then
        let id := (req.get? "id").getD .null
        match read st ((req.get? "params").getD (.obj [])) with
        | .ok reply => return (st, (ok id reply).render)
        | .error (c,msg,d) => return (st, (err id c msg d).render)
      if let some rule := h.editRules.find? (·.name == m) then
        let id := (req.get? "id").getD .null
        match Candidate.run rule st.api ((req.get? "params").getD (.obj [])) with
        | .ok (api,reply) => return ({ st with api }, (ok id reply).render)
        | .error (c,msg,d) => return (st, (err id c msg d).render)
  return st.handleParsed parsed ((h.shell.map fun (n,d,_) => (n,d)) ++
    (h.storeReads.map fun (n,d,_) => (n,d)) ++
    h.editRules.map fun rule => (rule.name,rule.summary))

private def unavailable (id : J) (e : IO.Error) : String :=
  (err id 5 "store session unavailable" (.str (toString e))).render

/-- Only a confirmed change can suggest a retry. Never use this after a
shell handler or a successful persist, since either can have effects. -/
private def sessionError (h : Hooks) (id : J) : IO (Option String) := do
  try
    let some msg ← h.checkSession | return none
    return some (err id 4 "store session invalidated, retry the request" (.str msg)).render
  catch e =>
    h.invalidate
    return some (unavailable id e)

/-- Check both ends of the lazy read. Loading the edits, objects and
headers uses separate transactions. A new revision can make an otherwise
valid edit row look dangling before the second version check even runs. -/
private def loadSession (h : Hooks) (st : Server) (req : J) (shellOwns : Bool) :
    IO (String ⊕ Server) := do
  let id := (req.get? "id").getD .null
  if let some resp ← sessionError h id then return .inl resp
  try
    unless shellOwns do
      if let some resp ← Telemetry.span "rpc.demand" (h.answer st req) then
        if let some failure ← sessionError h id then return .inl failure
        return .inl resp
    let ready ← h.ready st
    if let some resp ← sessionError h id then return .inl resp
    return .inr ready
  catch e =>
    -- The first check succeeded, so we can still consult that connection
    -- before discarding a partially hydrated store.
    if let some resp ← sessionError h id then return .inl resp
    h.invalidate
    return .inl (unavailable id e)

def step (h : Hooks) (st0 : Server) (line : String) : IO (Server × String) := do
  let parsed ← Telemetry.spanPure (fun _ => "rpc.parse") fun _ => parse line
  let mut loaded := st0
  if let .ok req := parsed then
    if duplicateEnvelopeKey req then
      return (st0, (err .null eInvalid "duplicate JSON-RPC request field").render)
    if let some (.str method) := req.get? "method" then
      Telemetry.attr "method" (fun _ => method)
    let shellOwns : Bool := match req.get? "method" with
      | some (.str m) => (h.shell.find? (·.1 == m)).isSome
      | _ => false
    if shellOwns then
      if let some (.str m) := req.get? "method" then
        if let some read := h.readShell m ((req.get? "params").getD (.obj [])) then
          let id := (req.get? "id").getD .null
          let r ← Telemetry.spanWith (fun _ => "rpc.shell " ++ m) do
            try read catch e => pure (.error (5, s!"shell failure: {e}", .null))
          match r with
          | .error (c, msg, d) => return (st0, (err id c msg d).render)
          | .ok j => return (st0, (ok id j).render)
    match ← loadSession h st0 req shellOwns with
    | .inl resp => return (st0, resp)
    | .inr sv => loaded := sv
  else
    return st0.handleParsed parsed []
  let st0 := loaded
  let mut st := st0
  if let .ok req := parsed then
    if let some (.str m) := req.get? "method" then
      if let some (_, _, f) := h.shell.find? (·.1 == m) then
        let id := (req.get? "id").getD .null
        -- the checker's verdicts are attached before a shell method reads the policy (compile, run)
        let stP ← Telemetry.span "rpc.prepare" (do try h.prepare st req catch _ => pure st0)
        -- Preparation itself may have waited on a checker. This is the
        -- last safe point to request a retry before the handler has effects.
        if let some failure ← sessionError h id then return (st0, failure)
        let r ← Telemetry.spanWith (fun _ => "rpc.shell " ++ m) do
          try f stP ((req.get? "params").getD (.obj [])) catch e => pure (.error (5, s!"shell failure: {e}", .null))
        match r with
        | .error (c, msg, d) => return (clearAttestation stP, (err id c msg d).render)
        | .ok j =>
          -- a shell method may ask for a commit by returning `_commit` (the params of a `txn.commit`):
          -- the pure server applies it (full pipeline), and it is persisted like any other commit
          match j.get? "_commit" with
          | none => return (clearAttestation stP, (ok id j).render)
          | some c =>
            let rest := match j with | .obj kvs => kvs.filter (·.1 != "_commit") | o => [("result", o)]
            let (st1, resp) := stP.handle (request "txn.commit" c.render) []
            let outcome : J := match parse resp with
              | .ok rj => (rj.get? "error").getD ((rj.get? "result").getD .null)
              | .error _ => .null
            let st' := clearAttestation st1
            let reply := (ok id (.obj (rest ++ [("commit", outcome)]))).render
            if storeChanged st0 st' then
              match ← h.persist st0 st' with
              | none => return (st', reply)
              | some msg => return (← h.reload st0, (err id 4 "not persisted: the change was not committed" (.str msg)).render)
            else return (st', reply)
    st ← Telemetry.span "rpc.prepare" (do try h.prepare st req catch _ => pure st0)
  -- the span is named from the request already parsed (WG-6711: parsing a large request line a second time only to
  -- name its span cost as much as the parse itself)
  let methodName : Unit → String := fun _ => match parsed with
    | .ok req => match req.get? "method" with | some (.str m) => m | _ => "(no method)"
    | .error _ => "(unparsed)"
  let (st1, resp) ← Telemetry.spanPure (fun _ => "rpc.pure " ++ methodName ())
    (fun _ => handlePure h st parsed)
  let st' := clearAttestation st1
  if storeChanged st0 st' then
    match ← Telemetry.span "rpc.persist" (h.persist st0 st') with
    | none => pure (st', resp)
    | some msg =>
      let id := match parsed with | .ok j => (j.get? "id").getD .null | .error _ => .null
      pure (← Telemetry.span "rpc.reload" (h.reload st0), (err id 4 "not persisted: the change was not committed" (.str msg)).render)
  else
    -- Only pure calls can be discarded here. Never report a retry after
    -- a successful persist or after an effectful shell handler has run.
    let id := match parsed with | .ok j => (j.get? "id").getD .null | .error _ => .null
    if let some failure ← sessionError h id then return (st0, failure)
    pure (st', resp)

partial def loop (h : Hooks) (stdin : IO.FS.Stream) (stdout : IO.FS.Stream) (st : Server) : IO Server := do
  let line ← stdin.getLine
  if line.isEmpty then return st
  let l := stripRight line
  if l.isEmpty then loop h stdin stdout st else
  let (st', resp) ← Telemetry.span "rpc.request" (step h st l)
  stdout.putStrLn resp
  stdout.flush
  loop h stdin stdout st'

def serve (h : Hooks) (st : Server) : IO Server := do
  loop h (← IO.getStdin) (← IO.getStdout) st

end NoemaShell.Rpc

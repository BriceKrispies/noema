import NoemaShell.Rpc
import NoemaShell.Store
import NoemaShell.ExecMethods
import NoemaShell.Plugin
import NoemaShell.ProofCheck
import NoemaShell.Bench
import NoemaShell.Telemetry
import NoemaShell.TelProfile
import NoemaShell.RunsCli
import NoemaShell.BuildUnits
import NoemaShell.Repo
import NoemaShell.Toolchain
open NoemaShell Noema

def usage : String :=
  "noema [--db PATH] [--permit CAPS] rpc                  serve JSON-RPC 2.0 on stdin/stdout (one request per line)\n" ++
  "noema [--db PATH] call METHOD [PARAMS] answer one request (PARAMS: JSON object)\n" ++
  "noema [--db PATH] bench init | list | run [NAMES] | history [NAME] | compare A B   benchmark harness and scoreboard
" ++
  "noema sandbox cleanup                  finish the cleanup of sandboxed launches that died (ACEs, staging directories, profiles)\n" ++
  "noema toolchain manifest|stage|verify|status ...   stage a tool's directory tree by hash manifest (see `noema toolchain`)
" ++
  "noema units plan MANIFEST OUT         the build units of a language plugin planned: one owner per file (docs/design/build-units.md)\n" ++
  "noema describe                         print the self-description of the API\n" ++
  "noema telemetry summary FILE           summarise a telemetry file (top spans, counters, threads)\n" ++
  "noema --telemetry[=PATH] ...           record spans to PATH (JSON Lines); without it, each run is recorded in the run journal\n" ++
  "noema runs list | show ID | path        the run journal (%LOCALAPPDATA%\\Noema\\runs, NOEMA_RUNS_DIR; NOEMA_JOURNAL=off disables)\n" ++
  "noema --db PATH integrity              validate the database (SQLite checks + full semantic re-validation)\n" ++
  "noema --db PATH backup FILE | export FILE | gc\n" ++
  "Without --db the store lives in memory for the session.
" ++
  "--permit CAPS: operator compilation policy for executables, a JSON list of {kind, scope}; default: nothing.
" ++
  "noema [--db PATH] ingest ROOT [--rev R] [--path P] [--plan | --verify [--depth LEVEL] [--allow-shallow DIR]...] [--json]
" ++
  "noema [--db PATH] ingest ROOT --verify --inventory [--rev R] [--depth LEVEL] [--json]   full tree with current tools
" ++
  "noema [--db PATH] checkout REV DIR [--root REPO [--path P] | --selection FILE --selection-sha256 HEX] [--writers-only] [--certify-modes] [--json]   publish exact writer output
" ++
  "noema [--db PATH] census [--commit C] [--json]   levels and reasons of the ingested files
" ++
  "--prim-accept STATUSES: comma-separated agreement-evidence statuses (proven, bounded-verified, assumed) under which a backend$
" ++
  "  compiles a primitive's fast path instead of its reference definition; default: proven."

def orFail {α : Type} (x : Store.M α) : IO α := do
  match ← x.run with
  | .ok a => pure a
  | .error e => throw (IO.userError e.describe)

/-- Open (or create) a database and load its store, installing the trusted
foundation on a fresh database. -/
def openServer (path : String) : IO (Sqlite.Db × Api.Server) := do
  let db ← Telemetry.span "store.open" (orFail (Store.openStore path))
  let lz ← Telemetry.span "store.lazy" (orFail (Store.openLazy db))
  let s ← Telemetry.span "store.load" (orFail lz.toStore)
  let s ← if s.revs.length == 1 then do
      Telemetry.span "store.persist.genesis" (orFail (Store.appendCommit db s Api.genesisStore)); pure Api.genesisStore
    else pure s
  pure (db, { api := { store := s, policy := Api.defaultPolicy } })

/-- Open a database for a session that answers requests: only the revision rows, branches and proposals are
read now (`Store.openLazy`).  Read requests that `Noema.Api.demandJ` plans are answered on demand from those
headers and one read (an object is checked when it is read; a row that fails the check is answered as an error),
which is the server's answer (`Noema.Api.demandJ_rows`).  The pure store is built by the returned `ready` hook
when the first other request arrives (WG-6473).  A fresh database is opened as `openServer` does. -/
private def initVersionedSession (db : Sqlite.Db) :
    IO (Nat × Sqlite.Db × Api.Server × (Api.Server → IO Api.Server) × (Api.Server → Json.J → IO (Option String))) := do
  -- Sample before loading any headers. An intervening commit must invalidate
  -- this session too, even if it races the very first request.
  let version ← orFail (Store.sessionVersion db)
  let lz ← Telemetry.span "store.lazy" (orFail (Store.openLazy db))
  let fresh := lz.heads.size == 1
  if fresh then
    let s ← orFail lz.toStore
    Telemetry.span "store.persist.genesis" (orFail (Store.appendCommitAtVersion db s Api.genesisStore (some version)))
  let built ← IO.mkRef false
  let ready := fun (sv : Api.Server) => do
    if ← built.get then pure sv
    else
      let s ← if fresh then pure Api.genesisStore else Telemetry.span "store.load" (orFail lz.toStore)
      built.set true
      pure { sv with api := { sv.api with store := s } }
  let heads : Api.Heads := ⟨lz.heads.toList, lz.branches⟩
  let answer := fun (_ : Api.Server) (req : Json.J) => do
    if fresh || (← built.get) then return none
    match Api.demandJ heads req with
    | none => return none
    | some (a, k) =>
      let got : Store.M Api.Got := match a with
        | .nothing => pure .nothing
        | .object i id => do pure (.object (← lz.get i id))
        | .count i => do pure (.count (← lz.listing i).size)
      match ← got.run with
      | .ok g => return some (k g).render
      | .error e =>
        return some (Api.err ((req.get? "id").getD .null) 4 "the store failed a check on read" (.str e.describe)).render
  let store := if fresh then Api.genesisStore else Store.initial
  pure (version, db, { api := { store, policy := Api.defaultPolicy } }, ready, answer)

private def openVersionedSession (path : String) :
    IO (Nat × Sqlite.Db × Api.Server × (Api.Server → IO Api.Server) × (Api.Server → Json.J → IO (Option String))) := do
  let db ← Telemetry.span "store.open" (orFail (Store.openStore path))
  try initVersionedSession db
  catch e =>
    Sqlite.close db
    throw e

def openServerLazy (path : String) :
    IO (Sqlite.Db × Api.Server × (Api.Server → IO Api.Server) × (Api.Server → Json.J → IO (Option String))) := do
  return (← openVersionedSession path).2

def dbHooks (db : Sqlite.Db) (version : Option Nat := none) : Rpc.Hooks where
  persist a b := do
    match ← Telemetry.span "store.persist" (Store.appendCommitAtVersion db a.api.store b.api.store version).run with
    | .ok _ => pure none
    | .error e => pure (some e.describe)
  reload sv := do
    match ← Telemetry.span "store.load" (do let lz ← Store.openLazy db; lz.toStore).run with
    | .ok s => pure { sv with api := { sv.api with store := s } }
    | .error _ => pure sv

private def versionCheck (db : Sqlite.Db) (version : Nat) (invalidate : IO Unit) : IO (Option String) := do
  if (← orFail (Store.sessionVersion db)) == version then return none
  invalidate
  return some "another connection changed the database"

/-- One fully checked store for a sequence of requests. Own commits advance the
server returned by Rpc.step. A foreign commit invalidates the whole session,
including a change during hydration or during a read-only operation. Persistence
also checks the pinned version under the write lock. -/
def withCheckedServer (path : String) (use : Rpc.Hooks → Api.Server → IO α) : IO α := do
  let (version, db, base, ready, _) ← openVersionedSession path
  try
    let check := versionCheck db version (pure ())
    let sv ← ready base
    if let some e ← check then throw (IO.userError e)
    let result ← use { dbHooks db (some version) with checkSession := check } sv
    if let some e ← check then throw (IO.userError e)
    return result
  finally
    Sqlite.close db

/-- Operator compilation policy (`--permit JSON`); empty by default. -/
def shellMethods (ps : List Plugin) (permitted : Authority.Policy) (repo : System.FilePath) (db? : Option String := none) :
    List (String × String × (Api.Server → Json.J → IO (Except (Int × String × Json.J) Json.J))) :=
  (Exec.descriptions.map fun (n, d) =>
    (n, d, fun sv j => if n == "tool.run" then Exec.toolRun repo sv permitted j else if n == "compile.native" then Exec.compileNative repo sv permitted j else if n == "compile.wasm" then Exec.compileWasm repo sv permitted j else Exec.execNative repo sv permitted j)) ++
  Plugin.methodsOf ps repo ++ ProofCheck.methods repo ++ Bench.methods repo db? permitted (Plugin.benchExtension ps) ++
  Repo.methods (Plugin.claimersOf ps) (ps.flatMap (·.writers)) (ps.flatMap (·.formats)) (ps.flatMap (·.elaborators))
    (ps.flatMap (·.ingestTools)) repo

def runWith (ps : List Plugin) (db? : Option String) (k : Rpc.Hooks → Api.Server → IO UInt32) (permitted : Authority.Policy := [])
    (primPolicy : Primitive.Policy := {}) (lazy : Bool := false) : IO UInt32 := do
  let repo ← IO.currentDir
  let sm := shellMethods ps permitted repo db?
  let editRules := ps.flatMap (·.editRules)
  let storeReads := ps.flatMap (·.storeReads)
  let prep := fun sv j => ProofCheck.attestPrimitives repo sv j
  match db? with
  | none => k { shell := sm, editRules, storeReads, prepare := prep } { Api.Server.init with api := { Api.Server.init.api with permitted, primPolicy } }
  | some p =>
    if lazy then
      -- A projection must not open a writable connection, create a new
      -- database or migrate a store. Defer ordinary session initialization
      -- until a request needs it, then keep its state for subsequent calls.
      let session ← IO.mkRef (none : Option (Sqlite.Db × Rpc.Hooks))
      let invalidate : IO Unit := do
        if let some (db, _) ← session.get then
          session.set none
          Sqlite.close db
      let ordinary : IO Rpc.Hooks := do
        if let some (_, hooks) ← session.get then return hooks
        let (version, db, _, ready, answer) ← openVersionedSession p
        -- Keep the version immutable for the lifetime of this cache. A retry
        -- must reopen the headers and replace the store before using it.
        let checkSession := versionCheck db version invalidate
        let hooks := { dbHooks db (some version) with ready, answer, checkSession }
        session.set (some (db, hooks))
        return hooks
      let writers := Repo.registeredWriters (ps.flatMap (·.writers)) (ps.flatMap (·.formats)) (ps.flatMap (·.elaborators))
      let hooks : Rpc.Hooks := {
        shell := sm, editRules, storeReads, prepare := prep, invalidate
        readShell := fun method params =>
          if method == NoemaShell.Ownership.sources || method == NoemaShell.Ownership.consumers then
            if (sm.filter (·.1 == method)).length != 1 then
              some (pure (.error (Api.eRejected, "ambiguous ownership method", .null)))
            else some (NoemaShell.Ownership.pinned p method params)
          else if method == "checkout.print" && Repo.hasSelection params then
            if (sm.filter (·.1 == method)).length != 1 then
              some (pure (.error (Api.eRejected, "ambiguous checkout method", .null)))
            else some (Repo.checkoutH (ps.flatMap (·.ingestTools)) writers (.pinned p) params)
          else none
        checkSession := do (← ordinary).checkSession
        ready := fun sv => do (← ordinary).ready sv
        answer := fun sv req => do (← ordinary).answer sv req
        persist := fun a b => do (← ordinary).persist a b
        reload := fun sv => do
          invalidate
          try
            let hooks ← ordinary
            hooks.ready sv
          catch _ =>
            invalidate
            pure sv }
      try
        k hooks { api := { store := Store.initial, policy := Api.defaultPolicy, permitted, primPolicy } }
      finally
        invalidate
    else
      let (db, sv) ← openServer p
      let r ← k { dbHooks db with shell := sm, editRules, storeReads, prepare := prep } { sv with api := { sv.api with permitted, primPolicy } }
      Sqlite.close db
      pure r

/-- Run `k` holding the ingest lock of the store (WG-7042): an exclusive OS lock on `<db>.ingest.lock`, named from the
database's absolute path (lower-cased on Windows, so two spellings of one file take one lock). A second ingest of the same
store is refused by name; the OS releases the lock when the process ends, so a killed ingest leaves no stale lock. -/
def withIngestLock (db? : Option String) (k : IO UInt32) : IO UInt32 := do
  let some db := db? | k
  let abs ← try IO.FS.realPath db catch _ => do
    let cwd ← IO.currentDir
    pure (if (System.FilePath.mk db).isAbsolute then System.FilePath.mk db else cwd / db)
  let name := (if System.Platform.isWindows then abs.toString.toLower else abs.toString) ++ ".ingest.lock"
  let h ← IO.FS.Handle.mk name .append
  unless ← h.tryLock do
    throw (IO.userError s!"another ingest holds the store lock {name}")
  try k finally h.unlock

def dispatch (ps : List Plugin) (db? : Option String) (permitted : Authority.Policy) (pp : Primitive.Policy := {}) : List String → IO UInt32
  | ["rpc"] => runWith ps db? (permitted := permitted) (primPolicy := pp) (lazy := true) fun h sv => do discard <| Rpc.serve h sv; pure 0
  | "bench" :: rest => runWith ps db? (permitted := permitted) (primPolicy := pp) fun h sv => Bench.cli (Plugin.benchExtension ps).flags h sv rest
  | ["describe"] => runWith ps none fun h sv => do IO.println (← Rpc.step h sv (Rpc.request "noema.describe" "{}")).2; pure 0
  | ["call", m] => runWith ps db? (permitted := permitted) (primPolicy := pp) (lazy := true) fun h sv => do IO.println (← Rpc.step h sv (Rpc.request m "{}")).2; pure 0
  | ["call", m, p] => runWith ps db? (permitted := permitted) (primPolicy := pp) (lazy := true) fun h sv => do IO.println (← Rpc.step h sv (Rpc.request m p)).2; pure 0
  | ["integrity"] => match db? with
    | some p => do
      let (db, _) ← openServer p
      let s ← orFail (Store.integrityCheck db)
      IO.println s!"\{\"ok\":true,\"revisions\":{s.revs.length}}"; Sqlite.close db; pure 0
    | none => do IO.eprintln usage; pure 2
  | ["backup", f] => withDb db? fun db => orFail (Store.backup db f)
  | ["export", f] => withDb db? fun db => orFail (Store.exportFile db f)
  | ["gc"] => withDb db? fun db => do let n ← orFail (Store.gc db); IO.println s!"\{\"collected\":{n}}"
  | ["telemetry", "summary", f] => Telemetry.summary f
  | "telemetry" :: "profile" :: rest => TelProfile.profile rest
  | "runs" :: rest => RunsCli.cli rest
  | "units" :: rest => BuildUnits.cli rest
  | "ingest" :: rest => withIngestLock db? (runWith ps db? (permitted := permitted) (primPolicy := pp) fun h sv => Repo.cliIngest h sv rest)
  | "checkout" :: rest => runWith ps db? (permitted := permitted) (primPolicy := pp) (lazy := true) fun h sv => Repo.cliCheckout h sv rest
  | "census" :: rest => runWith ps db? (permitted := permitted) (primPolicy := pp) fun h sv => Repo.cliCensus h sv rest
  | "toolchain" :: rest => Toolchain.cli rest
  | ["sandbox", "cleanup"] => do
    let (n, fails) ← Sandbox.cleanup
    IO.println s!"\{\"finished\":{n}}"
    for f in fails do IO.eprintln s!"sandbox cleanup: revoke still failing: {f}"
    pure (if fails.isEmpty then 0 else 1)
  | _ => do IO.eprintln usage; pure 2
where
  withDb (db? : Option String) (f : Sqlite.Db → IO Unit) : IO UInt32 := do
    match db? with
    | some p => let (db, _) ← openServer p; f db; Sqlite.close db; pure 0
    | none => IO.eprintln usage; pure 2

def mainWith (ps : List Plugin) (args : List String) : IO UInt32 := Telemetry.withSwitch args fun args => do
  try
    let rec opts (db? : Option String) (perm : Authority.Policy) (pp : Primitive.Policy) : List String → IO UInt32
      | "--db" :: p :: rest => opts (some p) perm pp rest
      | "--permit" :: j :: rest => do
        match Json.parse j >>= Exec.decPolicy with
        | .ok pol => opts db? (perm ++ pol) pp rest
        | .error e => throw (IO.userError s!"--permit: {e}")
      | "--prim-accept" :: l :: rest => do
        match (l.splitOn ",").mapM (fun n => Api.decVStatusName n.trimAscii.toString) with
        | .ok sts => opts db? perm { pp with accept := sts } rest
        | .error e => throw (IO.userError s!"--prim-accept: {e}")
      | rest => dispatch ps db? perm pp rest
    opts none [] {} args
  catch e =>
    IO.eprintln s!"noema: {e}"
    pure 1

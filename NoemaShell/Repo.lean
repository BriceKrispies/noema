import NoemaShell.Rpc
import NoemaShell.Plugin
import Noema.Ingest.Repo
import NoemaShell.GitDir
/-!
# Repository ingest in the shell (WG-6539)

`noema ingest <root>`, `noema checkout <rev> <dir>` and `noema census` are thin wrappers over the RPC methods
`ingest.plan`, `ingest.run`, `ingest.status`, `ingest.verify` and `checkout.print`. The pure decisions live in
`Noema.Ingest.Repo`; this module reads the repository (the tree of one commit and the bytes of its blobs), supplies the
claimers of the plugins, and writes checkouts.

Git is read by Noema itself (`Noema.Git`, WG-6554): no git process runs, and the only authority needed is read access
to the repository's .git directory. The repository ingested is never written to.
Changes to the store go through the pure transaction pipeline: a method returns `_commit` and the RPC loop
commits it (`NoemaShell.Rpc.step`).
-/
namespace NoemaShell.Repo
open Noema Noema.Api Noema.Json Noema.Ingest Noema.Git

/-- A commit of a repository, or a subtree of one, as the ingest sees it. -/
structure Target where
  root : System.FilePath
  repo : String
  commit : String
  /-- The census key: the commit, with `:path` when the tree is a subtree. -/
  key : String
  /-- The subtree listed (empty: the whole tree). -/
  path : String

/-- Run a read of the repository at `root` with the pure reader (`Noema.Git`). -/
def withRepo {α : Type} (root : System.FilePath) (x : Source IO → Noema.Git.R IO α) : IO α := do
  let src ← GitDir.openRepo root
  GitDir.run (x src)

/-- Resolve a revision and optional subtree of a repository root (read only). -/
def resolve (root : System.FilePath) (rev path : String) : IO Target := do
  let sha ← withRepo root fun src => resolveCommit src rev
  let repo := root.fileName.getD "repo"
  let key := if path.isEmpty then sha else s!"{sha}:{path}"
  pure { root, repo, commit := sha, key, path }

/-- The files of a target: the tree listing, with the bytes of every blob `want` selects (each checked against
its SHA-1 name by the reader). Submodules are refused: they are not part of the tree this ingest stores. -/
def readTree (t : Target) (want : FileIn → Bool) : IO (List FileIn) :=
  withRepo t.root fun src => do
    let listed ← listCommit src t.commit t.path
    for e in listed do
      if e.kind != "blob" then
        throw s!"'{e.path}' is a {e.kind} (mode {e.mode}); only blobs are ingested"
    listed.toList.mapM fun e => do
      let f : FileIn := { path := e.path, mode := e.mode, gitBlob := e.id, bytes := [] }
      if want f then
        let o ← readObj src chainFuel e.id
        pure { f with bytes := o.content.toList }
      else pure f

/-- The snapshot of the main branch's head, if the store has one. -/
def headSnapshot (sv : Server) : Option Snapshot := do
  let h ← sv.api.store.head Noema.Store.mainBranch
  let r ← sv.api.store.getRev h
  pure r.snapshot

def censuses (snap : Snapshot) : List CensusDecl :=
  snap.entries.filterMap fun (_, o) => match o with
    | .census d => some d
    | _ => none

def strParam (p : J) (k dflt : String) : String :=
  match p.get? k with
  | some (.str s) => s
  | _ => dflt

def param? (p : J) (k : String) : Option String :=
  match p.get? k with
  | some (.str s) => if s.isEmpty then none else some s
  | _ => none

def errOf {α : Type} (code : Int) (msg : String) : Except (Int × String × J) α := .error (code, msg, .null)

def ioErr {α : Type} (x : IO α) : IO (Except (Int × String × J) α) := do
  try pure (.ok (← x)) catch e => pure (errOf eRejected (toString e))

/-- The ingest counts of a target against a store: sources already stored, sources new, census stored. -/
def counts (stored : ObjId → Bool) (t : Target) (files : List FileIn) : Nat × Nat × Bool :=
  let ids := sourceIds t.repo files
  let fresh := (ids.filter fun i => !stored i).length
  (ids.length - fresh, fresh, stored (censusId t.repo t.key))

def planJson (t : Target) (files : List FileIn) (stored : ObjId → Bool) : J :=
  let (reused, fresh, cs) := counts stored t files
  .obj [("repo", .str t.repo), ("commit", .str t.key), ("files", .num files.length),
        ("newSources", .num fresh), ("reusedSources", .num reused), ("censusStored", .bool cs),
        ("wouldWrite", .num (if cs then 0 else fresh + 1))]

def planH (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  match param? p "root" with
  | none => pure (errOf eParams "ingest.plan: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      let files ← readTree t (fun _ => false)
      let snap := (headSnapshot sv).getD Snapshot.empty
      pure (planJson t files (fun i => (snap.get? i).isSome))

def runH (cs : List Claimer) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  match param? p "root" with
  | none => pure (errOf eParams "ingest.run: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      let snap := (headSnapshot sv).getD Snapshot.empty
      let stored : ObjId → Bool := fun i => (snap.get? i).isSome
      let censusDone := stored (censusId t.repo t.key)
      let files ← readTree t (fun f => !censusDone && !stored (sourceId t.repo f.mode f.gitBlob f.path))
      let objs := newObjects stored t.repo t.key cs files
      let (reused, fresh, census) := counts stored t files
      let base : List (String × J) :=
        [("repo", .str t.repo), ("commit", .str t.key), ("files", .num files.length),
         ("written", .num objs.length), ("reused", .num reused), ("newSources", .num fresh),
         ("census", .str (censusId t.repo t.key)), ("censusStored", .bool census)]
      if objs.isEmpty then pure (.obj base)
      else
        let ops := objs.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
        let commit := J.obj [("ops", .arr ops), ("author", .str "noema-ingest"),
          ("message", .str s!"ingest {t.repo} at {t.key}")]
        pure (.obj (base ++ [("_commit", commit)]))

/-- Census summary as JSON: counts by level and by reason. -/
def censusSummary (c : CensusDecl) : J :=
  let (lv, rs) := tally c
  let pairs (xs : List (String × Nat)) : J := .obj (xs.map fun (k, n) => (k, .num n))
  .obj [("repo", .str c.repo), ("commit", .str c.commit), ("files", .num c.entries.length),
        ("levels", pairs lv), ("reasons", pairs rs)]

def censusEntries (c : CensusDecl) : J :=
  .arr (c.entries.map fun e => .obj [("path", .str e.path), ("source", .str e.source),
    ("level", .str e.level), ("reason", .str e.reason)])

def statusH (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  let snap := (headSnapshot sv).getD Snapshot.empty
  match param? p "commit" with
  | none => pure (.ok (.obj [("censuses", .arr ((censuses snap).map censusSummary))]))
  | some k =>
    match (censuses snap).filter (fun c => c.commit == k || c.commit.startsWith (k ++ ":") || c.commit.startsWith k) with
    | [] => pure (errOf eNotFound s!"no census for commit '{k}'")
    | [c] => pure (.ok (.obj [("census", censusSummary c), ("entries", censusEntries c)]))
    | _ => pure (errOf eParams s!"commit '{k}' names more than one census")

def verifyH (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  match param? p "root" with
  | none => pure (errOf eParams "ingest.verify: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      let snap := (headSnapshot sv).getD Snapshot.empty
      match snap.get? (censusId t.repo t.key) with
      | some (.census c) =>
        let get : ObjId → Option SemObject := fun i => snap.get? i
        let mut problems := verifyStored get c
        let files ← readTree t (fun _ => true)
        -- the census lists exactly the tree's files, with the same modes and blobs
        let want := files.map fun f => (f.path, f.mode, f.gitBlob)
        let got := c.entries.filterMap fun e => match get e.source with
          | some (.source s) => some (e.path, s.mode, s.gitBlob)
          | _ => none
        if want != got then problems := problems ++ ["census entries do not match the tree at this commit"]
        -- the stored bytes are the blobs git holds
        for f in files do
          match get (sourceId t.repo f.mode f.gitBlob f.path) with
          | some (.source s) => if s.bytes != f.bytes then problems := problems ++ [s!"'{f.path}': stored bytes differ from the repository"]
          | _ => pure ()
        pure (.obj [("commit", .str t.key), ("files", .num files.length), ("ok", .bool problems.isEmpty),
                    ("problems", .arr (problems.map .str))])
      | _ => throw (IO.userError s!"no census for {t.key}: ingest it first")

/-- Write the files of a checkout. The directory must be absent or empty: nothing is overwritten or removed. -/
def writeCheckout (dir : System.FilePath) (files : List (String × String × List UInt8)) : IO Unit := do
  if (← dir.pathExists) then
    if !(← dir.isDir) || !(← dir.readDir).isEmpty then
      throw (IO.userError s!"checkout: {dir} exists and is not empty")
  IO.FS.createDirAll dir
  for (p, _, bs) in files do
    let full := dir / p
    if let some par := full.parent then IO.FS.createDirAll par
    IO.FS.writeBinFile full (ByteArray.mk bs.toArray)

def checkoutH (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  let snap := (headSnapshot sv).getD Snapshot.empty
  match param? p "commit", param? p "dir" with
  | some k, some dir =>
    match (censuses snap).filter (fun c => c.commit == k || c.commit.startsWith (k ++ ":") || c.commit.startsWith k) with
    | [c] =>
      match checkoutFiles (fun i => snap.get? i) c with
      | .error e => pure (errOf eRejected e)
      | .ok files => ioErr do
        writeCheckout (System.FilePath.mk dir) files
        pure (.obj [("commit", .str c.commit), ("dir", .str dir), ("files", .num files.length)])
    | [] => pure (errOf eNotFound s!"no census for commit '{k}': ingest it first")
    | _ => pure (errOf eParams s!"commit '{k}' names more than one census")
  | _, _ => pure (errOf eParams "checkout.print: 'commit' and 'dir' are required")

def methods (cs : List Claimer) : List ShellMethod := [
  ("ingest.plan", "Plan an ingest of a repository tree without writing: files, sources already stored and new, whether the census is stored. Params: root, rev (default HEAD), path (subtree).",
    fun sv p => planH sv p),
  ("ingest.run", "Ingest a repository tree at a commit: every file becomes a source object (exact bytes, provenance, SHA-256), each file is claimed by a plugin or stays bytes, not understood, and the census is stored. Re-ingesting writes nothing new. Params: root, rev, path.",
    fun sv p => runH cs sv p),
  ("ingest.status", "The census of a commit (levels and reasons, every entry) or, without 'commit', the censuses of the store. Params: commit (optional).",
    fun sv p => statusH sv p),
  ("ingest.verify", "Check a stored census against the repository: the same files, modes and blobs, stored bytes equal to the blobs, SHA-256 of each source. Params: root, rev, path.",
    fun sv p => verifyH sv p),
  ("checkout.print", "Print a stored commit back to a directory, byte for byte, from its census and source objects. The directory must be absent or empty. Params: commit, dir.",
    fun sv p => checkoutH sv p)]

/-- Run one method through the RPC loop and print its result (`--json`: the whole response line). -/
def cliCall (h : Rpc.Hooks) (sv : Server) (m : String) (params : J) (raw : Bool) : IO UInt32 := do
  let (_, resp) ← Rpc.step h sv (Rpc.request m params.render)
  if raw then
    IO.println resp
    return 0
  match parse resp with
  | .ok j =>
    match j.get? "error" with
    | some e =>
      let msg := match e.get? "message" with | some (.str s) => s | _ => resp
      IO.eprintln s!"noema: {msg}"
      pure 1
    | none =>
      IO.println ((j.get? "result").getD .null).render
      pure 0
  | .error e =>
    IO.eprintln s!"noema: {e}"
    pure 1

/-- The arguments of an ingest command: the first positional argument and the flags. -/
structure Flags where
  positional : List String := []
  rev : Option String := none
  path : Option String := none
  depth : Option String := none
  commit : Option String := none
  json : Bool := false
  plan : Bool := false
  verify : Bool := false

def parseFlags : List String → Flags → Except String Flags
  | [], f => .ok { f with positional := f.positional.reverse }
  | "--rev" :: v :: rest, f => parseFlags rest { f with rev := some v }
  | "--path" :: v :: rest, f => parseFlags rest { f with path := some v }
  | "--depth" :: v :: rest, f => parseFlags rest { f with depth := some v }
  | "--commit" :: v :: rest, f => parseFlags rest { f with commit := some v }
  | "--json" :: rest, f => parseFlags rest { f with json := true }
  | "--plan" :: rest, f => parseFlags rest { f with plan := true }
  | "--verify" :: rest, f => parseFlags rest { f with verify := true }
  | a :: rest, f =>
    if a.startsWith "--" then .error s!"unknown flag {a}"
    else parseFlags rest { f with positional := a :: f.positional }

/-- `noema ingest <root> [--rev R] [--path P] [--depth L] [--plan | --verify] [--json]`. -/
def cliIngest (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match parseFlags args {} with
  | .error e => do IO.eprintln s!"noema ingest: {e}"; pure 2
  | .ok f =>
    match f.positional with
    | [root] =>
      let base : List (String × J) := [("root", .str root)] ++
        (match f.rev with | some r => [("rev", .str r)] | none => []) ++
        (match f.path with | some r => [("path", .str r)] | none => []) ++
        (match f.depth with | some r => [("depth", .str r)] | none => [])
      let m := if f.plan then "ingest.plan" else if f.verify then "ingest.verify" else "ingest.run"
      cliCall h sv m (.obj base) f.json
    | _ => do IO.eprintln "usage: noema ingest <root> [--rev R] [--path P] [--plan | --verify] [--json]"; pure 2

/-- `noema checkout <rev> <dir>`. -/
def cliCheckout (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match parseFlags args {} with
  | .error e => do IO.eprintln s!"noema checkout: {e}"; pure 2
  | .ok f =>
    match f.positional with
    | [rev, dir] => cliCall h sv "checkout.print" (.obj [("commit", .str rev), ("dir", .str dir)]) f.json
    | _ => do IO.eprintln "usage: noema checkout <rev> <dir> [--json]"; pure 2

/-- `noema census [--commit C] [--json]`. -/
def cliCensus (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match parseFlags args {} with
  | .error e => do IO.eprintln s!"noema census: {e}"; pure 2
  | .ok f =>
    let params : J := match f.commit with | some c => .obj [("commit", .str c)] | none => .obj []
    cliCall h sv "ingest.status" params f.json

end NoemaShell.Repo

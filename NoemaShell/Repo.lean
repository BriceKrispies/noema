import NoemaShell.Rpc
import NoemaShell.Store
import NoemaShell.Plugin
import NoemaShell.Ownership
import NoemaShell.Ignore
import Noema.Ingest.Repo
import Noema.Ingest.Steps
import NoemaShell.GitDir
import NoemaShell.CheckoutFold
import NoemaShell.Telemetry
import NoemaShell.Computation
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
open Noema Noema.Api Noema.Json Noema.Ingest Noema.Git Noema.Layer1

/-- A commit of a repository, or a subtree of one, as the ingest sees it. -/
structure Target where
  root : System.FilePath
  repo : String
  commit : String
  /-- The census key: the commit, with `:path` when the tree is a subtree. -/
  key : String
  /-- The subtree listed (empty: the whole tree). -/
  path : String
  policy : Ignore.Policy := {}

/-- Selection is part of the Git revision, never the caller's working copy. -/
private def policyAt (src : Source IO) (sha : String) : Noema.Git.R IO Ignore.Policy := do
  let root ← treeAt src sha ""
  let tree ← readObj src chainFuel root
  let entries ← Noema.Git.fromExcept (parseTree root tree.content)
  let some entry := entries.find? (·.name == Ignore.file) | return {}
  unless entry.mode == "100644" || entry.mode == "100755" do throw ".noemaignore must be a regular file"
  let blob ← readObj src chainFuel entry.id
  unless blob.kind == .blob do throw "invalid .noemaignore blob"
  return (← Noema.Git.fromExcept (Ignore.parse blob.content)).1

private def selected (src : Source IO) (t : Target) : Noema.Git.R IO (Array Listed) := do
  let base := if t.path.isEmpty then "" else t.path ++ "/"
  let id ← treeAt src t.commit t.path
  listTreeWhere src (fun p dir => t.policy.skip (base ++ p) dir) maxDepth id "" #[]

private def exclusions (t : Target) : J := .arr (t.policy.rules.map J.str)

/-- Run a read of the repository at `root` with the pure reader (`Noema.Git`). -/
def withRepo {α : Type} (root : System.FilePath) (x : Source IO → Noema.Git.R IO α) : IO α := do
  let src ← GitDir.openRepo root
  GitDir.run (x src)

/-- Whether `dir` is itself a repository (a `.git` entry, or a bare repository / git directory). -/
def isRepoRoot (dir : System.FilePath) : IO Bool := do
  pure ((← (dir / ".git").pathExists) || ((← (dir / "objects").pathExists) && (← (dir / "HEAD").pathExists)))

/-- The repository enclosing `dir` and `dir`'s path inside it (empty when `dir` is the repository root), found by
walking up from `dir` to the nearest directory that is a repository (WG-7063). `none` when no directory above is one. -/
def enclosingRepo (dir : System.FilePath) : IO (Option (System.FilePath × String)) := do
  let abs ← IO.FS.realPath dir
  let mut cur := abs
  let mut below : List String := []
  for _ in [0:64] do
    if ← isRepoRoot cur then return some (cur, "/".intercalate below)
    let some parent := cur.parent | return none
    below := (cur.fileName.getD "") :: below
    cur := parent
  pure none

/-- Resolve a revision and optional subtree of a repository root (read only). A `root` that is not itself a repository
but lies inside one is a project subtree of it: the target is that repository with the project's path below it
prefixed to `path`, and the repository name stays the project directory's name, so a project ingested from inside a
larger repository is named, and its files are identified, as they were when it was a repository of its own. -/
def resolve (root : System.FilePath) (rev path : String) : IO Target := do
  let (root, path, repo) ← do
    if ← isRepoRoot root then pure (root, path, root.fileName.getD "repo")
    else match ← enclosingRepo root with
      | some (r, below) =>
        let full := if below.isEmpty then path else if path.isEmpty then below else below ++ "/" ++ path
        pure (r, full, (← IO.FS.realPath root).fileName.getD "repo")
      | none => pure (root, path, root.fileName.getD "repo")
  let path := "/".intercalate ((path.splitOn "/").filter (· != ""))
  let (sha,policy) ← withRepo root fun src => do
    let sha ← resolveCommit src rev
    pure (sha,← policyAt src sha)
  if policy.excludesSubtree path then throw (IO.userError s!"'{path}' excluded by .noemaignore")
  let key := if path.isEmpty then sha else s!"{sha}:{path}"
  pure { root, repo, commit := sha, key, path, policy }

/-- The files of a target: the tree listing, with the bytes of every blob `want` selects (each checked against
its SHA-1 name by the reader). A gitlink (a submodule, mode 160000) is listed with its pinned commit in `gitBlob` and
no bytes (WG-7309). -/
def readTree (t : Target) (want : FileIn → Bool) : IO (List FileIn) :=
  withRepo t.root fun src => do
    let listed ← selected src t
    for e in listed do
      if e.kind != "blob" && e.kind != "commit" then
        throw s!"'{e.path}' is a {e.kind} (mode {e.mode}); only blobs and submodules are ingested"
    listed.toList.mapM fun e => do
      let f : FileIn := { path := e.path, mode := e.mode, gitBlob := e.id, bytes := [] }
      if e.kind == "blob" && want f then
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

/-! ## The toolchain, roots and the run snapshot (WG-7042) -/

/-- Cached refusals from absent workers expire on installation. A parser upgrade
also invalidates cached trees even when the shell is unchanged. -/
private def identifyTools (tools : List IngestTool) (base : String) (files : List String)
    (extras : List String := []) :
    IO (String × Std.HashMap String String × List String) := do
  let main := Hash.sha256HexBA (← IO.FS.readBinFile (← IO.appPath))
  let tools := tools.filter fun t =>
    files.any fun f => t.claims (if base.isEmpty then f else base ++ "/" ++ f)
  if tools.isEmpty && extras.isEmpty then return (main,{},[main])
  -- `extras`: what the tree reads from submodules (WG-7309): for each, the toolchain identity of its ingest, or that it
  -- is absent. Never the pin: moving a pin changes the tree, not `K`, so the steps that did not read through it are
  -- reused. They are part of `K`, so a root never changes its census in place when a submodule becomes present.
  if tools.isEmpty then
    return (Hash.sha256HexBA ("\n".intercalate (main :: extras)).toUTF8, {}, main :: extras)
  let mut seen : Std.HashMap String String := {}
  let mut hashes := [main]
  for tool in tools do
    let path := tool.path
    if seen.contains path.toString then continue
    let digest ← if ← path.pathExists then
      pure (Hash.sha256HexBA (← IO.FS.readBinFile path))
    else pure "absent"
    seen := seen.insert path.toString digest
    hashes := digest :: hashes
  let ordered := hashes.reverse ++ extras
  return (Hash.sha256HexBA ("\n".intercalate ordered).toUTF8,seen,ordered)

def toolSha (tools : List IngestTool) (base : String) (files : List String) (extras : List String := []) :
    IO String :=
  return (← identifyTools tools base files extras).1

/-- Every ingest root of a snapshot (a scan of the store: for status, checkout and verification, not for ingest). -/
def roots (snap : Snapshot) : List (ObjId × RootRec) :=
  snap.entries.filterMap fun (id, o) =>
    if id.startsWith "ingest.root:" then (RootRec.ofObject o).map (id, ·) else none

/-- The roots of a tree key (a prefix of it is enough), one per census. A root names no commit: a commit is
resolved to its tree key with the git reader first (`keyOf`). -/
def rootsOfKey (snap : Snapshot) (k : String) : List (ObjId × RootRec) :=
  let rs := (roots snap).filter fun (_, r) => r.tree.startsWith k
  rs.foldl (fun acc (i, r) => if acc.any (·.2.census == r.census) then acc else acc ++ [(i, r)]) []

/-- The trusted foundation: what a fresh store holds before any ingest. -/
def genesisSnap : Snapshot :=
  ((Noema.Api.genesisStore.head Noema.Store.mainBranch).bind Noema.Api.genesisStore.getRev).map (·.snapshot)
    |>.getD Snapshot.empty

def contentHex (o : SemObject) : String := (Hash.contentIdOfBA o).hex

/-- The step records of the root a head names, grouped by step identity: the candidates for reuse. -/
def previousSteps (snap : Snapshot) (root : Option RootRec) : Std.HashMap String (Array (ObjId × StepRec)) := Id.run do
  let some root := root | return {}
  let mut m : Std.HashMap String (Array (ObjId × StepRec)) := {}
  for sid in root.steps do
    if let some s := (snap.get? sid).bind StepRec.ofObject then
      m := m.insert s.identity ((m.getD s.identity #[]).push (sid, s))
  return m

/-- The result of one step: what it read, what it produced, and the file's level and reason. -/
structure StepOut where
  reads : List Read := []
  outputs : List (ObjId × SemObject) := []
  level : String
  reason : String
  deriving BEq

/-- One step of the run, run or reused: its record id, the file it is about (its census index and full path), its
name, outputs, level and reason, and its new record when it ran. -/
structure Done where
  sid : ObjId
  index : Nat
  path : String
  name : String
  outputs : List (ObjId × SemObject)
  level : String
  reason : String
  ran : Option SemObject

/-! ## `ingest.plan`, `ingest.run` -/

/-- The tree key of a target: the git tree id of the whole tree, with `:path` for a subtree. The whole tree, not the
subtree's own id: a step reads any file of the tree by its full path, so a subtree's result depends on the whole tree
(an edit outside the subtree can change it). Steps are still reused by their traces. -/
def treeKeyOf (src : Noema.Git.Source IO) (t : Target) : IO String := do
  pure ((← GitDir.run (treeAt src t.commit "")) ++ (if t.path.isEmpty then "" else ":" ++ t.path))

/-! ## Submodules (WG-7309)

A gitlink (a tree entry of mode 160000) is a census entry whose source is a gitlink record: its path, its mode and the
commit it pins. A submodule whose pinned commit is present on this machine is ingested as a tree of its own, with its
own census and root, and the gitlink record names that root. One whose commit is absent is a named gap (census level
`reference`) and the ingest still succeeds. Which submodules are present is read like any external input: it is part of
`K` (`identifyTools`' `extras`), so the same tree ingested with another set of submodules present is another root. -/

/-- What a step may read of one repository: its regular files at full repository paths (those of every submodule
present locally included, below its gitlink path), every gitlink with its pinned commit, and the gitlinks whose commit
is not present locally. -/
structure View where
  files : Array (String × String × String) := #[]
  gitlinks : Array (String × String) := #[]
  unavailable : Array (String × String) := #[]
  /-- The readers of the repository and of every submodule present locally (index 0: the repository itself). -/
  srcs : Array (Source IO) := #[]
  /-- For a blob id of `files`, the index in `srcs` of a reader holding it. -/
  owner : Std.HashMap String Nat := {}

/-- The directory and reader holding a submodule's pinned commit, when this machine has it: the submodule's own
repository at `<root>/<path>`, else git's store for it at `<common>/modules/<path>`. `none` when neither has the commit
(including when git's store names the submodule differently from its path). Only committed objects are read. -/
def submoduleAt (root : System.FilePath) (rel commit : String) : IO (Option (System.FilePath × Source IO)) := do
  let (_, common) ← GitDir.locate root
  for dir in [root / rel, common / "modules" / rel] do
    if ← isRepoRoot dir then
      let found ← try
          let src ← GitDir.openRepo dir
          let o ← GitDir.run (readObj src chainFuel commit)
          pure (if o.kind == .commit then some (dir, src) else none)
        catch _ => pure none
      if let some r := found then return some r
  return none

/-- The child target of a gitlink: the submodule's repository, named by its directory, at its pinned commit. -/
def childTarget (dir : System.FilePath) (src : Source IO) (path commit : String) : IO Target := do
  let pol ← GitDir.run (policyAt src commit)
  pure { root := dir, repo := (System.FilePath.mk path).fileName.getD path, commit, key := commit, path := "", policy := pol }

/-- The view of the tree at `commit` (all of it, from its root): its files, its gitlinks and, recursively, those of every
submodule present locally, below the gitlink's path. `above` is the path of this tree from the outermost repository. -/
def viewOf : Nat → System.FilePath → Source IO → Nat → String → String → (String → Bool → Bool) → View → IO View
  | 0, _, _, _, _, above, _, _ => throw (IO.userError s!"submodules nest deeper than the limit at '{above}'")
  | fuel + 1, root, src, idx, commit, above, skip, v0 => do
    let id ← GitDir.run (treeAt src commit "")
    let listed ← GitDir.run (listTreeWhere src skip maxDepth id "" #[])
    let mut v : View := v0
    for e in listed do
      let full := above ++ e.path
      if e.kind == "commit" then
        v := { v with gitlinks := v.gitlinks.push (full, e.id) }
        match ← submoduleAt root e.path e.id with
        | some (dir, child) =>
          let sub ← childTarget dir child e.path e.id
          let ci := v.srcs.size
          v := { v with srcs := v.srcs.push child }
          v ← viewOf fuel dir child ci e.id (full ++ "/") (fun p d => sub.policy.skip p d) v
        | none => v := { v with unavailable := v.unavailable.push (full, e.id) }
      else if e.mode == "100644" || e.mode == "100755" then
        v := { v with files := v.files.push (full, e.mode, e.id), owner := v.owner.insert e.id idx }
    return v

/-- What a tree reads from its submodules, as it enters `K`: for each gitlink of the tree (in tree order), the toolchain
identity of the submodule's ingest when it is present locally, else its pin. Nested submodules come in through the
submodule's own identity. -/
def submoduleExtras (tools : List IngestTool) : Nat → Target → Source IO → IO (List String)
  | 0, t, _ => throw (IO.userError s!"submodules nest deeper than the limit at '{t.repo}'")
  | fuel + 1, t, src => do
    let listed ← GitDir.run (selected src t)
    let mut out : List String := []
    for e in listed do
      if e.kind == "commit" then
        let rel := if t.path.isEmpty then e.path else t.path ++ "/" ++ e.path
        match ← submoduleAt t.root rel e.id with
        | some (dir, child) =>
          let sub ← childTarget dir child rel e.id
          let ks ← submoduleExtras tools fuel sub child
          let (k, _, _) ← identifyTools tools "" ((← GitDir.run (selected child sub)).toList.map (·.path)) ks
          out := out ++ [s!"submodule {e.path} {k}"]
        | none => out := out ++ [s!"submodule {e.path} absent"]
    return out

/-- The toolchain identity `K` of a target, with what it reads from its submodules. -/
def toolOf (tools : List IngestTool) (t : Target) (src : Source IO) (listed : Array Listed) :
    IO (String × Std.HashMap String String × List String) := do
  identifyTools tools t.path (listed.toList.map (·.path)) (← submoduleExtras tools 64 t src)

def planH (tools : List IngestTool) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  if (p.get? "inventory").isSome then return errOf eParams "inventory requires ingest.verify"
  match param? p "root" with
  | none => pure (errOf eParams "ingest.plan: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      let all ← readTree t (fun _ => false)
      let files := all.filter (·.mode != "160000")
      let snap := (headSnapshot sv).getD Snapshot.empty
      let fresh := (sourceIds t.repo files).filter fun i => (snap.get? i).isNone
      let src ← GitDir.openRepo t.root
      let listed ← GitDir.run (selected src t)
      let (tool,_,toolHashes) ← toolOf tools t src listed
      let rid := rootId t.repo (← treeKeyOf src t) tool
      let view ← viewOf 64 t.root src 0 t.commit "" (fun p d => t.policy.skip p d) { srcs := #[src] }
      pure (.obj [("repo", .str t.repo), ("commit", .str t.key), ("gitCommit", .str t.commit),
        ("toolHashes", .arr (toolHashes.map J.str)), ("files", .num files.length),
        ("newSources", .num fresh.length), ("reusedSources", .num (files.length - fresh.length)),
        ("submodules", .num view.gitlinks.size),
        ("unavailableSubmodules", .arr (view.unavailable.toList.map fun (g, c) =>
          .obj [("path", .str g), ("commit", .str c)])),
        ("exclusions",exclusions t), ("root", .str rid), ("rootStored", .bool (snap.get? rid).isSome)])

/-- A stored root whose census, sources, step records and step outputs (with the recorded content ids) are all still
stored. Only such a root lets an ingest of its tree skip the steps; a root something was removed under is re-run, which
reuses every intact step and restores the rest. -/
def rootIntactAux (snap : Snapshot) : Nat → ObjId → Bool
  | 0, _ => false
  | fuel + 1, rid =>
    match (snap.get? rid).bind RootRec.ofObject with
    | none => false
    | some r =>
      -- a gitlink's child root has to be intact too (WG-7309), to the depth submodules nest
      let censusOk := match snap.get? r.census with
        | some (.census c) => c.entries.all fun e => match snap.get? e.source with
          | none => false
          | some o => match GitlinkRec.ofObject o with
            | some g => g.child.isEmpty || rootIntactAux snap fuel g.child
            | none => true
        | _ => false
      censusOk && r.steps.all fun sid => match (snap.get? sid).bind StepRec.ofObject with
        | none => false
        | some s => s.outputs.all fun (i, c) => match snap.get? i with
          | some o => contentHex o == c
          | none => false

def rootIntact (snap : Snapshot) (rid : ObjId) : Bool := rootIntactAux snap 64 rid

/-- The level order: a file's level is the highest any of its steps reached. -/
def levelRank (l : String) : Nat := (["bytes", "syntax", "semantics", "meaning"].idxOf? l).getD 0

/-- Run `go`, or reuse a stored record of the same step whose every read still holds and whose outputs are still
stored as recorded. A step's result depends only on its trace: `go` sees the trusted foundation, never the store. -/
private def step (validate : Bool) (snap : Snapshot) (prev : Std.HashMap String (Array (ObjId × StepRec)))
    (holds : Read → Bool) (tool name path mode blob : String) (index : Nat) (go : IO StepOut) : IO Done := do
  let ident := stepIdentity name tool path mode blob
  let stored := fun ((i, c) : ObjId × String) => match snap.get? i with
    | some o => contentHex o == c && o.deps.all (fun d => (snap.get? d).isSome)
    | none => false
  match (prev.getD ident #[]).find? (fun (_, s) => s.reads.all holds && s.outputs.all stored) with
  | some (sid, s) => do
    let outputs := s.outputs.filterMap fun (i, _) => (snap.get? i).map (i, ·)
    if validate then
      let saved : StepOut := ⟨s.reads, outputs, s.level, s.reason⟩
      let _ ← Computation.verify "ingest.step" (· == ·) saved go
    pure { sid, index, path, name, outputs, level := s.level, reason := s.reason, ran := none }
  | none =>
    let r ← Telemetry.span "ingest.step" do
      Telemetry.attr "step" (fun _ => name)
      Telemetry.attr "path" (fun _ => path)
      go
    let rec_ : StepRec :=
      { name, tool, path, mode, blob, reads := r.reads,
        outputs := r.outputs.map (fun (i, o) => (i, contentHex o)), level := r.level, reason := r.reason }
    pure { sid := rec_.id, index, path, name, outputs := r.outputs, level := r.level, reason := r.reason,
           ran := some rec_.toValue }

/-- What one tree of a run contributes: its root, toolchain identity and census, the objects it writes (its submodules'
included), the ids it rewrites in place, and its counts. -/
structure TreeRun where
  rid : ObjId
  treeKey : String
  tool : String
  census : ObjId := ""
  puts : Array (ObjId × SemObject) := #[]
  changed : Array ObjId := #[]
  files : Nat := 0
  stepsRun : Nat := 0
  stepsReused : Nat := 0
  newSources : Nat := 0
  gitlinks : Nat := 0
  gaps : Nat := 0

/-- The state shared by every tree of one ingest run. -/
structure RunEnv where
  tools : List IngestTool
  cs : List Claimer
  formats : List SourceFormat
  es : List SourceElaborator
  snap : Snapshot
  validate : Bool
  digests : IO.Ref (Std.HashMap String (Option String))

/-- The root a head names, when the store holds it. -/
def headRootRec (snap : Snapshot) (hid : ObjId) : Option RootRec :=
  (snap.get? hid).bind headRoot? |>.bind snap.get? |>.bind RootRec.ofObject

/-- The root of the submodule at `path` that the previous root of a tree recorded, when it is stored: the candidates
whose steps the submodule's new root may reuse. -/
def previousChild (snap : Snapshot) (prev : Option RootRec) (path : String) : Option RootRec := do
  let r ← prev
  let some (.census c) := snap.get? r.census | none
  let e ← c.entries.find? (·.path == path)
  let g ← (snap.get? e.source).bind GitlinkRec.ofObject
  guard (!g.child.isEmpty)
  (snap.get? g.child).bind RootRec.ofObject

/-- Ingest one tree of a run: `ingest(T, K)` (docs/design/incremental-ingest.md) for the repository `t`, read by `src`.
The submodules of the tree present locally are ingested first, as trees of their own, and their gitlink entries name
their roots; an absent one is a named gap. `prevRoot` is the previous root of this tree: the candidates for reuse.
Recursion into submodules is bounded by `fuel`. -/
def ingestTree (env : RunEnv) : Nat → Target → Source IO → Option RootRec → IO TreeRun
  | 0, t, _, _ => throw (IO.userError s!"submodules nest deeper than the limit at '{t.repo}'")
  | fuel + 1, t, src, prevRoot => do
      let snap := env.snap
      let tools := env.tools
      let cs := env.cs
      let formats := env.formats
      let es := env.es
      let validate := env.validate
      let digests := env.digests
      let listed ← Telemetry.span "ingest.list" (GitDir.run (selected src t))
      for e in listed do
        if e.kind != "blob" && e.kind != "commit" then
          throw (IO.userError s!"'{e.path}' is a {e.kind} (mode {e.mode}); only blobs and submodules are ingested")
      let fullOf := fun (f : String) => if t.path.isEmpty then f else t.path ++ "/" ++ f
      -- the submodules first: each present one is a tree of its own, each absent one a gap
      let mut kids : Array TreeRun := #[]
      let mut kidOf : Std.HashMap String (Option TreeRun) := {}
      let mut extras : List String := []
      for e in listed do
        if e.kind == "commit" then
          match ← submoduleAt t.root (fullOf e.path) e.id with
          | some (dir, child) =>
            let sub ← childTarget dir child (fullOf e.path) e.id
            let kid ← ingestTree env fuel sub child (previousChild snap prevRoot e.path)
            kids := kids.push kid
            kidOf := kidOf.insert e.path (some kid)
            extras := extras ++ [s!"submodule {e.path} {kid.tool}"]
          | none =>
            kidOf := kidOf.insert e.path none
            extras := extras ++ [s!"submodule {e.path} absent"]
      let (tool,toolDigests,_) ← identifyTools tools t.path (listed.toList.map (·.path)) extras
      let treeKey ← treeKeyOf src t
      let rid := rootId t.repo treeKey tool
      let gitCache ← IO.mkRef ({} : Noema.Git.Cache)
      let blobBytes := fun (id : String) => Telemetry.span "ingest.blob" do
        let o ← GitDir.runIn gitCache (readObj src chainFuel id)
        pure o.content
      let mut puts : Array (ObjId × SemObject) := kids.foldl (fun acc k => acc ++ k.puts) #[]
      let mut changed : Array ObjId := kids.foldl (fun acc k => acc ++ k.changed) #[]
      let kidSum := fun (f : TreeRun → Nat) => kids.foldl (fun a k => a + f k) 0
      let ownGitlinks := (listed.filter (·.kind == "commit")).size
      let mut result : TreeRun := { rid, treeKey, tool }
      let intact := rootIntact snap rid
      if intact && !validate then
        let census := (((snap.get? rid).bind RootRec.ofObject).map (·.census)).getD ""
        let ownGaps := (kidOf.toList.filter (·.2.isNone)).length
        result := { result with census := census, puts := puts, changed := changed }
        result := { result with gitlinks := ownGitlinks + kidSum (·.gitlinks), gaps := kidSum (·.gaps) + ownGaps }
      else
        -- the whole tree at this commit, as a step reads it, submodules present locally included (regular files, full
        -- repository paths; every gitlink with its pin)
        let view ← Telemetry.span "ingest.view" (viewOf 64 t.root src 0 t.commit "" (fun p d => t.policy.skip p d) { srcs := #[src] })
        -- blob reads through `at_` may land in a submodule's store
        let caches ← view.srcs.mapM fun _ => IO.mkRef ({} : Noema.Git.Cache)
        let blobAny := fun (id : String) => Telemetry.span "ingest.blob" do
          let i := view.owner.getD id 0
          let (some cache, some reader) := (caches[i]?, view.srcs[i]?)
            | throw (IO.userError s!"blob {id}: no reader")
          let o ← GitDir.runIn cache (readObj reader chainFuel id)
          pure o.content
        let entries : List (String × String × String) := view.files.toList
        let atMap : Std.HashMap String (String × String) :=
          let m := entries.foldl (fun m (p, md, b) => m.insert p (md, b)) {}
          view.gitlinks.foldl (fun (m : Std.HashMap String (String × String)) (p, c) => m.insert p ("160000", c)) m
        let at_ := fun (q : String) => atMap.getD q ("", "")
        -- a read under an absent submodule stops the ingest by name: no result is recorded for it. A walk lists the
        -- files that are present; which submodules are absent is part of `K`, so a walk's result stays a function of
        -- (tree, `K`)
        let gitlinks := view.gitlinks.toList
        let absent := view.unavailable.toList
        let guardRead : String → IO Unit := fun q => do
          if let some why := absentRead absent q then throw (IO.userError why)
        let prev ← Telemetry.spanPure (fun _ => "ingest.previous") fun _ => previousSteps snap prevRoot
        -- each walk a recorded read names, digested once for the run
        let mut walks : Std.HashMap (String × String) String := {}
        for (_, rs) in prev.toList do
          for (_, s) in rs do
            for r in s.reads do
              if let .walk pre flt _ := r then
                unless walks.contains (pre, flt) do walks := walks.insert (pre, flt) (walkDigest entries pre flt)
        let wmap := walks
        let holds : Read → Bool := Read.holds at_ (fun pre flt => wmap.getD (pre, flt) (walkDigest entries pre flt))
        -- ids the previous head's steps produced: the only stored ids this run may rewrite
        let owned : Std.HashSet ObjId := prev.fold (fun acc _ rs => rs.foldl (fun acc (_, s) =>
          s.outputs.foldl (fun acc (i, _) => acc.insert i) acc) acc) {}
        let mut census : Array CensusEntry := #[]
        let mut done : Array Done := #[]
        let mut fresh := 0
        let mut gaps := 0
        for l in listed do
          if l.kind == "commit" then
            -- a gitlink: its pinned commit is the entry; its tree is ingested below it, or is a named gap
            match kidOf.getD l.path none with
            | some kid =>
              let gid := gitlinkId t.repo l.id l.path kid.rid
              puts := puts.push (gid, (GitlinkRec.mk l.path "160000" l.id kid.rid).toValue)
              let why := s!"submodule pinned at {l.id}, ingested as {kid.rid}"
              census := census.push { path := l.path, source := gid, level := "bytes", reason := why }
            | none =>
              gaps := gaps + 1
              let gid := gitlinkId t.repo l.id l.path ""
              puts := puts.push (gid, (GitlinkRec.mk l.path "160000" l.id "").toValue)
              let why := s!"submodule pinned at {l.id}: commit {l.id} not present locally"
              census := census.push { path := l.path, source := gid, level := "reference", reason := why }
            continue
          let f : FileIn := { path := l.path, mode := l.mode, gitBlob := l.id, bytes := [] }
          let index := census.size
          let sid := sourceId t.repo f.mode f.gitBlob f.path
          if let some saved := snap.get? sid then
            if validate then
              let _ ← Computation.verify "ingest.source" (· == ·) saved do
                let b ← blobBytes f.gitBlob
                return SemObject.source (sourceOf t.repo { f with bytes := b.toList })
          else
            fresh := fresh + 1
            let b ← blobBytes f.gitBlob
            let so ← Telemetry.spanPure (fun _ => "ingest.source") fun _ => SemObject.source (sourceOf t.repo { f with bytes := b.toList })
            puts := puts.push (sid, so)
          let path := fullOf f.path
          let (lvl0, why0) ← Telemetry.spanPure (fun _ => "ingest.claim") fun _ => levelOf cs path
          census := census.push { path := f.path, source := sid, level := lvl0.name, reason := why0 }
          if let some fmt := formats.find? (·.claims path) then
            done := done.push (← step validate snap prev holds tool s!"format:{fmt.name}" path f.mode f.gitBlob index do
              let bytes ← blobBytes f.gitBlob
              pure <| match fmt.read bytes with
                | .error why => { level := "bytes", reason := s!"{fmt.name}: {why}" }
                | .ok v =>
                  if fmt.write v != some bytes then { level := "bytes", reason := s!"{fmt.name}: writer differs from Git blob" }
                  else { outputs := fmt.types ++ [(fmt.key (Hash.sha256HexBA bytes), .value v)], level := "syntax",
                         reason := s!"{fmt.name}: parsed source model and exact writer" })
          -- A semantic checker and a syntax reader can both own the same
          -- source. Each has an independent trace, writer and refusal.
          for compiler in es.filter (·.claims path) do
            done := done.push (← step validate snap prev holds tool s!"elaborator:{compiler.name}" path f.mode f.gitBlob index do
              let trace ← IO.mkRef (#[] : Array Read)
              -- A read through a submodule records each pin (the gitlink's commit) before the file it reaches, so the
              -- trace holds (child commit, path, blob); a read under an absent submodule fails naming its gitlink.
              let enter := fun (q : String) => do
                guardRead q
                for r in pinReads gitlinks q do trace.modify (·.push r)
              let inputs : SourceInputs := {
                toolDigest := fun p => toolDigests[p.toString]?
                textDigest := fun q => do
                  enter q
                  let (md, id) := at_ q
                  trace.modify (·.push (.blob q md id))
                  if id.isEmpty || md == "160000" then return none
                  unless validate do
                    if let some digest := (← digests.get)[id]? then return digest
                  let bytes ← blobAny id
                  let digest := (String.fromUTF8? bytes).map (fun t => Hash.sha256HexBA t.crlfToLf.toUTF8)
                  digests.modify (·.insert id digest)
                  return digest
                list := fun pre => do
                  trace.modify (·.push (.walk pre "**" (walkDigest entries pre "**")))
                  pure ((entries.filter fun (q, _, _) => q.startsWith pre && walkMatches "**" q).map (·.1)).toArray
                bytes := fun q => do
                  enter q
                  let (md, id) := at_ q
                  trace.modify (·.push (.blob q md id))
                  if id.isEmpty then pure (.error s!"missing input {q}")
                  else if md == "160000" then pure (.error s!"'{q}' is a submodule")
                  else do
                    let b ← blobAny id
                    pure (.ok b) }
              let mut failed : Option String := none
              for (q, agrees) in compiler.inputs do
                if failed.isNone then
                  match ← inputs.bytes q with
                  | .error why => failed := some why
                  | .ok b => unless agrees b do failed := some s!"compiler input differs from Git: {q}"
              if let some why := failed then
                return { reads := (← trace.get).toList, level := "bytes", reason := why }
              let bytes ← blobBytes f.gitBlob
              let result ← compiler.read inputs path bytes
              let reads := (← trace.get).toList
              let checked : Except String (SourceElaboration × List (ObjId × SemObject)) := result.bind fun r => do
                let mut next := genesisSnap
                for (id, obj) in r.objects do
                  if let some old := next.get? id then
                    unless old == obj do throw s!"conflicting object {id}"
                  else
                    next := ⟨next.map.insert id obj⟩
                -- A freshly produced writer must work with exactly the same
                -- inputs it will receive after persistence. Ancillary opaque
                -- outputs remain in the step, outside the writer projection.
                let projected ← writerView genesisSnap next (r.objects.map fun (id, _) => (id, none))
                let some rendered := compiler.writer projected path (Hash.sha256HexBA bytes) | throw "compiler model has no writer"
                unless (← rendered) == bytes do throw "compiler writer differs from Git"
                return (r, r.objects)
              pure <| match checked with
                | .ok (r, outs) => { reads, outputs := outs, level := r.level.name, reason := r.reason }
                | .error why => { reads, level := "bytes", reason := s!"compiler: {why}" })
        -- the run's outputs, merged in canonical order (full path, then step name): an id two steps produce with
        -- different content, or that another producer already stored, holds the files at bytes
        let order := done.qsort fun a b => a.path < b.path || (a.path == b.path && a.name < b.name)
        let mut merged : Std.HashMap ObjId (SemObject × Nat) := {}
        let mut refused : Std.HashMap Nat String := {}
        for d in order do
          for (i, o) in d.outputs do
            match merged[i]? with
            | some (o', k) =>
              unless o' == o do
                refused := (refused.insert d.index s!"conflicting output {i}").insert k s!"conflicting output {i}"
            | none =>
              merged := merged.insert i (o, d.index)
              if let some old := snap.get? i then
                if old != o && !owned.contains i then
                  refused := refused.insert d.index s!"output {i} is stored by another producer"
        -- one level per file: the highest any step reached (ties: claim, then format, then elaborator)
        for d in done do
          census := census.modify d.index fun e =>
            if levelRank d.level >= levelRank e.level then { e with level := d.level, reason := d.reason } else e
        -- a step that refused (bytes) under a higher level keeps its reason: a check at a deeper level says why
        let mut refusals : Std.HashMap Nat (Array String) := {}
        for d in order do
          if d.level == "bytes" then refusals := refusals.insert d.index ((refusals.getD d.index #[]).push d.reason)
        for (k, rs) in refusals.toList do
          census := census.modify k fun e =>
            if e.level == "bytes" then e else { e with reason := "; ".intercalate (e.reason :: rs.toList) }
        for (k, why) in refused.toList do
          census := census.modify k fun e => { e with level := "bytes", reason := why }
        for d in order do
          if let some r := d.ran then puts := puts.push (d.sid, r)
          unless refused.contains d.index do
            for (i, o) in d.outputs do
              if let some old := snap.get? i then
                if old != o then
                  puts := puts.push (i, o)
                  changed := changed.push i
              else puts := puts.push (i, o)
        let c : CensusDecl := { repo := t.repo, tree := treeKey, entries := census.toList }
        let cid := censusIdOf c
        let rootRec : RootRec :=
          { repo := t.repo, path := t.path, tree := treeKey, census := cid,
            tool := toolId tool, steps := (order.map (·.sid)).toList }
        if validate && intact then
          unless snap.get? rid == some rootRec.toValue && snap.get? cid == some (.census c) do
            throw (IO.userError "reuse mismatch: ingest.root")
          Telemetry.count "compute.validated.ingest.root" 1
        -- the step record types only with a step record that uses them (otherwise nothing would reach them); the
        -- gitlink type only with a gitlink that uses it
        let anyRan := done.any (·.ran.isSome)
        let anyGitlink := ownGitlinks > 0
        let types := recordTypes.filter fun (i, _) =>
          (anyRan || !([stepTyId, readTyId, outTyId].contains i)) && (anyGitlink || i != gitlinkTyId)
        puts := types.toArray ++ #[(toolId tool, toolValue tool Lean.versionString)] ++ puts ++
          #[(cid, .census c), (rid, rootRec.toValue)]
        result := { result with census := cid, puts := puts, changed := changed, files := census.size }
        result := { result with stepsRun := (done.filter (·.ran.isSome)).size + kidSum (·.stepsRun) }
        result := { result with stepsReused := (done.filter (·.ran.isNone)).size + kidSum (·.stepsReused) }
        result := { result with newSources := fresh + kidSum (·.newSources) }
        result := { result with gitlinks := ownGitlinks + kidSum (·.gitlinks), gaps := gaps + kidSum (·.gaps) }
      return result

def runH (tools : List IngestTool) (cs : List Claimer) (formats : List SourceFormat) (es : List SourceElaborator) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  if (p.get? "inventory").isSome then return errOf eParams "inventory requires ingest.verify"
  match param? p "root" with
  | none => pure (errOf eParams "ingest.run: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      let snap := (headSnapshot sv).getD Snapshot.empty
      let src ← GitDir.openRepo t.root
      let digests ← IO.mkRef ({} : Std.HashMap String (Option String))
      let validate ← Computation.validationEnabled
      let env : RunEnv := { tools, cs, formats, es, snap, validate, digests }
      let hid := headId t.repo t.path
      let tr ← ingestTree env 64 t src (headRootRec snap hid)
      let rid := tr.rid
      let treeKey := tr.treeKey
      let mut puts := tr.puts
      let mut changed := tr.changed
      let stats : List (String × J) := [("files", .num tr.files), ("stepsRun", .num tr.stepsRun),
        ("stepsReused", .num tr.stepsReused), ("newSources", .num tr.newSources), ("census", .str tr.census),
        ("submodules", .num tr.gitlinks), ("gaps", .num tr.gaps)]
      if snap.get? hid != some (headValue rid) then
        puts := puts.push (hid, headValue rid)
        if (snap.get? hid).isSome then changed := changed.push hid
      -- only what the store does not hold already
      let ops ← Telemetry.spanPure (fun _ => "ingest.encode") fun _ => Id.run do
        let mut seen : Std.HashSet ObjId := {}
        let mut ops := #[]
        for (id, o) in puts do
          if seen.contains id then continue
          seen := seen.insert id
          if snap.get? id != some o then ops := ops.push (J.obj [("put", .arr [.str id, encObject o])])
        return ops
      let base : List (String × J) :=
        [("repo", .str t.repo), ("gitCommit", .str t.commit), ("commit", .str t.key), ("tree", .str treeKey),
         ("exclusions",exclusions t), ("root", .str rid)] ++ stats ++ [("written", .num ops.size)]
      if ops.isEmpty then pure (.obj base)
      else
        let commit := J.obj [("ops", .arr ops.toList), ("author", .str "noema-ingest"),
          ("message", .str s!"ingest {t.repo} at {t.key}"), ("authorizedChanges", .arr (changed.toList.map J.str))]
        pure (.obj (base ++ [("_commit", commit)]))

/-! ## Status, verification, reachability -/

/-- Census summary as JSON: counts by level and by reason. -/
def censusSummary (c : CensusDecl) : J :=
  let (lv, rs) := tally c
  let pairs (xs : List (String × Nat)) : J := .obj (xs.map fun (k, n) => (k, .num n))
  .obj [("repo", .str c.repo), ("tree", .str c.tree), ("files", .num c.entries.length),
        ("levels", pairs lv), ("reasons", pairs rs)]

/-- The census entries as JSON. A gitlink entry (a submodule) also lists its mode, its pinned commit and the root of
the submodule's own ingest (`null` for a gap) (WG-7309). -/
def censusEntries (snap : Snapshot) (c : CensusDecl) : J :=
  .arr (c.entries.map fun e =>
    let base := [("path", J.str e.path), ("source", .str e.source), ("level", .str e.level), ("reason", .str e.reason)]
    match (snap.get? e.source).bind GitlinkRec.ofObject with
    | some g => .obj (base ++ [("gitlink", .obj [("mode", .str g.mode), ("commit", .str g.commit),
        ("root", if g.child.isEmpty then .null else .str g.child)])])
    | none => .obj base)

/-- The tree key a request names: `commit` resolved with the git reader when `root` (a repository directory) is
given, else `commit` taken as a tree key or a prefix of one. -/
def keyOf (p : J) (k : String) : IO String := do
  match param? p "root" with
  | some root =>
    let t ← resolve (System.FilePath.mk root) k (strParam p "path" "")
    treeKeyOf (← GitDir.openRepo t.root) t
  | none => pure k

def withCensus (snap : Snapshot) (rs : List (ObjId × RootRec)) : List (RootRec × CensusDecl) :=
  rs.filterMap fun (_, r) => match snap.get? r.census with
    | some (.census c) => some (r, c)
    | _ => none

def statusH (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  if (p.get? "inventory").isSome then return errOf eParams "inventory requires ingest.verify"
  let snap := (headSnapshot sv).getD Snapshot.empty
  match param? p "commit" with
  | none => pure (.ok (.obj [("censuses", .arr ((withCensus snap (roots snap)).map fun (_, c) => censusSummary c))]))
  | some k =>
    ioErr do
      match withCensus snap (rootsOfKey snap (← keyOf p k)) with
      | [] => throw (IO.userError s!"no census for '{k}'")
      | [(_, c)] => pure (.obj [("census", censusSummary c), ("entries", censusEntries snap c)])
      | _ => throw (IO.userError s!"'{k}' names more than one census")

abbrev RegisteredWriters := List WriterSpec

/-- A blob may have parsed under a different imported grammar in an older
tree. Only this root's successful steps can supply a writer for this path.
This diagnostic path deliberately projects live values so edits can be
compared against Git. Inventory and checkout require pinned outputs. -/
private def namedRootWriter (writers : RegisteredWriters) (snap : Snapshot) (root : RootRec) :
    Snapshot → String → String → Option (String × Except String ByteArray) := Id.run do
  let mut active : Std.HashMap (String × String) (List ObjId) := {}
  for sid in root.steps do
    let some obj := snap.get? sid | continue
    let some step := StepRec.ofObject obj | continue
    unless sid == step.id && step.toValue == obj && toolId step.tool == root.tool do
      return fun _ _ _ => some ("root", .error s!"invalid writer step '{sid}'")
    if step.level != "bytes" && !step.outputs.isEmpty then
      if active.contains (step.path,step.name) then
        return fun _ _ _ => some ("root", .error s!"ambiguous writer step '{sid}'")
      active := active.insert (step.path,step.name) (step.outputs.map Prod.fst)
  return fun store path sha =>
    let full := if root.path.isEmpty then path else root.path ++ "/" ++ path
    let invoke := fun (name : String) (ids : List ObjId) (write : SourceWriter) =>
      match writerView genesisSnap store (ids.map (·, none)) with
      | .error e => some (name, .error e)
      | .ok view => (write view full sha).map (name, ·)
    writers.findSome? fun
      | .step name write => do
        invoke name (← active[(full,name)]?) write
      | .independent w => do
        let ids := w.inputs full sha
        guard (ids.any fun id => (store.get? id).isSome)
        invoke ("independent:" ++ w.name) ids w.write

def rootWriter (writers : RegisteredWriters) (snap : Snapshot) (root : RootRec) : SourceWriter :=
  let writer := namedRootWriter writers snap root
  fun store path sha => (writer store path sha).map Prod.snd

/-- What verification finds wrong with a root's step records: an output no longer stored with the content the step
produced (another toolchain overwrote it), or a step record missing. -/
def staleSteps (snap : Snapshot) (r : RootRec) : List String :=
  r.steps.flatMap fun sid => match (snap.get? sid).bind StepRec.ofObject with
    | none => [s!"step record '{sid}' is not stored"]
    | some s => s.outputs.filterMap fun (i, c) => match snap.get? i with
      | some o => if contentHex o == c then none else some s!"'{s.path}': output '{i}' of step {s.name} is stale"
      | none => some s!"'{s.path}': output '{i}' of step {s.name} is not stored"

/-- The (path, mode, Git id) a census entry records: a source's blob, or a gitlink's pinned commit (WG-7309). -/
def entryIdentity (get : ObjId → Option SemObject) (e : CensusEntry) : Option (String × String × String) :=
  match get e.source with
  | some (.source s) => some (e.path, s.mode, s.gitBlob)
  | some o => (GitlinkRec.ofObject o).map fun g => (e.path, g.mode, g.commit)
  | none => none

/-- What verification finds wrong with a stored census without git: `verifyStored` for its files, and for each gitlink
the record's path, mode and identity. -/
def verifyCensus (get : ObjId → Option SemObject) (c : CensusDecl) : List String :=
  let isGitlink := fun (e : CensusEntry) => ((get e.source).bind GitlinkRec.ofObject).isSome
  verifyStored get { c with entries := c.entries.filter (!isGitlink ·) } ++
    (c.entries.filter isGitlink).filterMap fun e => match (get e.source).bind GitlinkRec.ofObject with
      | some g =>
        if g.path != e.path then some s!"'{e.path}': gitlink names path '{g.path}'"
        else if g.mode != "160000" then some s!"'{e.path}': gitlink has mode '{g.mode}'"
        else if e.source != gitlinkId c.repo g.commit g.path g.child then some s!"'{e.path}': gitlink record is misnamed"
        else none
      | none => none

/-- The submodules of a stored census, for verification: each one listed (with its pin, and its root or its gap), and
for each one ingested, what is wrong with its stored census and steps and which of its entries (nested submodules
included) lie below the requested depth. A gap is an entry at level `reference` of the census that holds it. -/
structure SubReport where
  problems : List String := []
  below : List J := []
  submodules : List J := []

def submoduleReport (snap : Snapshot) (levels : List String) (required : Nat) (exempt : List String) :
    Nat → String → CensusDecl → SubReport
  | 0, _, _ => { problems := ["submodules nest deeper than the limit"] }
  | fuel + 1, base, c => Id.run do
    let get := fun (i : ObjId) => snap.get? i
    let mut out : SubReport := {}
    for e in c.entries do
      let some g := (get e.source).bind GitlinkRec.ofObject | continue
      let path := base ++ e.path
      out := { out with submodules := out.submodules ++ [.obj [("path", .str path), ("mode", .str g.mode),
        ("commit", .str g.commit), ("root", if g.child.isEmpty then .null else .str g.child),
        ("gap", .bool g.child.isEmpty), ("reason", .str e.reason)]] }
      if g.child.isEmpty then continue
      match (get g.child).bind RootRec.ofObject with
      | none => out := { out with problems := out.problems ++ [s!"'{path}': submodule root '{g.child}' is not stored"] }
      | some r =>
        match get r.census with
        | some (.census cc) =>
          let sub := path ++ "/"
          let ingested := fun (x : CensusEntry) => ((get x.source).bind GitlinkRec.ofObject).any (!·.child.isEmpty)
          let below := (cc.entries.filter fun x =>
            !ingested x && !exempt.any (fun dir => (sub ++ x.path).startsWith dir) &&
              !(levels.idxOf? x.level).any (· ≥ required)).map fun x =>
            J.obj [("path", .str (sub ++ x.path)), ("level", .str x.level), ("exactWrite", .bool false),
              ("reason", .str x.reason)]
          let inner := submoduleReport snap levels required exempt fuel sub cc
          out := { out with
            problems := out.problems ++ ((verifyCensus get cc ++ staleSteps snap r).map (s!"'{path}': " ++ ·)) ++ inner.problems,
            below := out.below ++ below ++ inner.below, submodules := out.submodules ++ inner.submodules }
        | _ => out := { out with problems := out.problems ++ [s!"'{path}': submodule census '{r.census}' is not stored"] }
    return out

private def inventoryRead : Read → J
  | .blob path mode blob => .obj [("kind", .str "blob"), ("path", .str path),
      ("mode", .str mode), ("gitBlob", .str blob)]
  | .walk pre filter digest => .obj [("kind", .str "walk"), ("prefix", .str pre),
      ("filter", .str filter), ("digest", .str digest)]

/-- Match the entire recorded trace against the same selected Git tree the readers saw.
The root orders steps by path and name. Keep that order for the returned evidence. -/
private def inventorySteps (snap : Snapshot) (files : List FileIn) (tool : String) (r : RootRec) :
    Except String (Std.HashMap String (Array (StepRec × J))) := do
  let entries := files.filterMap fun f =>
    if f.mode == "100644" || f.mode == "100755" then some (f.path, f.mode, f.gitBlob) else none
  let atMap : Std.HashMap String (String × String) := entries.foldl (fun m (p, md, b) => m.insert p (md,b)) {}
  let mut walks : Std.HashMap (String × String) String := {}
  let mut byPath : Std.HashMap String (Array (StepRec × J)) := {}
  let mut previous : Option (String × String) := none
  for sid in r.steps do
    let some obj := snap.get? sid | throw s!"missing step '{sid}'"
    let some s := StepRec.ofObject obj | throw s!"invalid step '{sid}'"
    unless s.tool == tool && s.id == sid && s.toValue == obj do throw s!"wrong step identity '{sid}'"
    if let some (path, name) := previous then
      unless path < s.path || (path == s.path && name < s.name) do
        throw s!"duplicate or unordered step '{sid}'"
    previous := some (s.path, s.name)
    unless ["bytes","syntax","semantics","meaning"].contains s.level do throw s!"unknown level in '{sid}'"
    for read in s.reads do
      if let .walk pre filter _ := read then
        unless filter == "**" do throw s!"unsupported walk in '{sid}'"
        unless walks.contains (pre,filter) do walks := walks.insert (pre,filter) (walkDigest entries pre filter)
      unless read.holds (fun p => atMap.getD p ("","")) (fun p f => walks.getD (p,f) "") do
        throw s!"stale read in '{sid}'"
    let row := J.obj [("id", .str sid), ("content", .str (contentHex obj)), ("plugin", .str s.name),
      ("level", .str s.level), ("reason", .str s.reason), ("reads", .arr (s.reads.map inventoryRead)),
      ("outputs", .arr (s.outputs.map fun (id, cid) => .obj [("id", .str id), ("content", .str cid)]))]
    byPath := byPath.insert s.path ((byPath.getD s.path #[]).push (s,row))
  return byPath

/-- A census label is a summary of the registered readers' steps. Recompute it in
dispatch order (last equal level wins), appending any refusals in root order. -/
private def checkInventoryLevel (cs : List Claimer) (formats : List SourceFormat) (es : List SourceElaborator)
    (f : FileIn) (sha : String) (e : CensusEntry) (steps : List StepRec) : Except String Unit := do
  let format := formats.find? (·.claims f.path)
  let names := (format.toList.map ("format:" ++ ·.name)) ++
    ((es.filter (·.claims f.path)).map ("elaborator:" ++ ·.name))
  unless steps.map (·.name) == names.mergeSort (· < ·) do throw s!"'{f.path}': wrong reader inventory"
  -- Format steps have a fixed output schema. Elaborators may repeat shared type
  -- objects when combining reader results. Preserve those occurrences verbatim.
  if let some fmt := format then
    let some s := steps.find? (·.name == "format:" ++ fmt.name) | throw s!"'{f.path}': missing format step"
    let expected := fmt.types.map Prod.fst ++ [fmt.key sha]
    unless (s.level == "bytes" && s.outputs.isEmpty) ||
        (s.level == "syntax" && s.outputs.map Prod.fst == expected) do
      throw s!"'{f.path}': invalid format level or outputs"
  let (initial, why) := levelOf cs f.path
  let mut level := initial.name
  let mut reason := why
  for name in names do
    let some step := steps.find? (·.name == name) | throw s!"'{f.path}': missing step '{name}'"
    unless step.mode == f.mode && step.blob == f.gitBlob do throw s!"'{f.path}': wrong step subject"
    if levelRank step.level >= levelRank level then
      level := step.level
      reason := step.reason
  if level != "bytes" then
    reason := "; ".intercalate (reason :: ((steps.filter (·.level == "bytes")).map (·.reason)))
  unless level == e.level && reason == e.reason do throw s!"'{f.path}': census disagrees with reader steps"

/-- Inventory is an observation of one verified head. No caller supplies rows or
overrides the tool identity. Unknown files still have a row and an empty step list. -/
private def inventoryFields (sv : Server) (cs : List Claimer) (formats : List SourceFormat)
    (es : List SourceElaborator) (t : Target) (key tool : String) (r : RootRec) (c : CensusDecl)
    (files : List FileIn) (measured : List CensusEntry) (exact : Std.HashMap String String) :
    Except String (List (String × J)) := do
  let some rev := sv.api.store.head Noema.Store.mainBranch >>= sv.api.store.getRev | throw "missing main revision"
  let snap := rev.snapshot
  let rid := rootId t.repo key tool
  unless r.repo == t.repo && r.path.isEmpty && r.tree == key && snap.get? rid == some r.toValue do
    throw "invalid full-tree ingest root"
  let toolObj := toolValue tool Lean.versionString
  unless r.tool == toolId tool && snap.get? r.tool == some toolObj do throw "invalid ingest tool"
  unless c.repo == t.repo && c.tree == key && r.census == censusIdOf c do throw "invalid census identity"
  unless !files.isEmpty && files.length == c.entries.length && files.length == measured.length do
    throw "empty or incomplete inventory"
  let mut byPath ← inventorySteps snap files tool r
  let mut seen : Std.HashSet String := {}
  let mut rows := #[]
  for f in files, e in c.entries, m in measured do
    if seen.contains f.path then throw s!"duplicate inventory path '{f.path}'"
    seen := seen.insert f.path
    unless f.path == e.path && e.source == sourceId t.repo f.mode f.gitBlob f.path do
      throw s!"'{f.path}': wrong census source identity"
    let some (.source s) := snap.get? e.source | throw s!"'{f.path}': missing source"
    unless s.repo == t.repo && s.path == f.path && s.mode == f.mode && s.gitBlob == f.gitBlob do
      throw s!"'{f.path}': wrong source provenance"
    let steps := (byPath.getD f.path #[]).toList
    byPath := byPath.erase f.path
    checkInventoryLevel cs formats es f s.sha256 e (steps.map Prod.fst)
    rows := rows.push (J.obj [("path", .str f.path), ("mode", .str s.mode), ("gitBlob", .str s.gitBlob),
      ("source", .str e.source), ("sha256", .str s.sha256), ("sourceContent", .str (contentHex (.source s))),
      ("level", .str m.level), ("reason", .str m.reason), ("exactWrite", .bool (exact.contains f.path)),
      ("writer", (exact[f.path]?.map J.str).getD .null), ("steps", .arr (steps.map Prod.snd))])
  unless byPath.isEmpty do throw "root contains steps outside the inventory"
  return [("repo", .str t.repo), ("gitCommit", .str t.commit), ("root", .str rid),
    ("rootContent", .str (contentHex r.toValue)), ("census", .str r.census),
    ("censusContent", .str (contentHex (.census c))), ("tool", .str r.tool),
    ("toolContent", .str (contentHex toolObj)), ("leanVersion", .str Lean.versionString),
    ("revision", .num rev.id), ("snapshot", .str rev.snapId.hex), ("entries", .arr rows.toList)]

def verifyH (tools : List IngestTool) (writers : RegisteredWriters) (cs : List Claimer)
    (formats : List SourceFormat) (es : List SourceElaborator) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  match param? p "root" with
  | none => pure (errOf eParams "ingest.verify: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let inventory ← match p.get? "inventory" with
        | none => pure false
        | some (.bool b) => pure b
        | _ => throw (IO.userError "inventory must be a boolean")
      if (p.get? "inventory").isSome then
        let .obj fields := p | throw (IO.userError "inventory expects an object")
        let names := fields.map Prod.fst
        unless names.eraseDups == names do throw (IO.userError "duplicate inventory parameter")
        if inventory then
          for k in names do
            unless ["inventory", "root", "rev", "depth"].contains k do
              throw (IO.userError s!"full-root inventory does not accept '{k}'")
          if (p.get? "rev").isSome && (param? p "rev").isNone then throw (IO.userError "invalid inventory revision")
      let levels := ["bytes", "syntax", "semantics", "meaning"]
      let requested ← match p.get? "depth" with
        | none => pure "bytes"
        | some (.str name) => pure name
        | _ => throw (IO.userError "depth must be a string")
      let some required := levels.idxOf? requested
        | throw (IO.userError s!"unknown ingest depth '{requested}' (expected {levels})")
      let exempt ← match p.get? "allowShallow" with
        | none => pure []
        | some (.arr xs) => xs.mapM fun x => do
          let .str raw := x | throw (IO.userError "allowShallow expects repository-relative directory names")
          let dir := if raw.endsWith "/" then (raw.dropEnd 1).toString else raw
          unless safePath dir do throw (IO.userError s!"invalid allowShallow directory '{dir}'")
          return dir ++ "/"
        | _ => throw (IO.userError "allowShallow must be an array of directories")
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      if inventory && !t.path.isEmpty then throw (IO.userError "inventory requires the repository root")
      let snap := (headSnapshot sv).getD Snapshot.empty
      let git ← GitDir.openRepo t.root
      let key ← treeKeyOf git t
      let listed ← GitDir.run (selected git t)
      -- a gitlink is listed with mode 160000 and its pinned commit in `gitBlob`
      let files ← listed.toList.mapM fun e => do
        unless e.kind == "blob" || e.kind == "commit" do
          throw (IO.userError s!"'{e.path}' is a {e.kind}, expected a Git blob or a submodule")
        pure ({path := e.path, mode := e.mode, gitBlob := e.id, bytes := []} : FileIn)
      let (tool,_,toolHashes) ← toolOf tools t git listed
      let rid := rootId t.repo key tool
      let found : Option RootRec := match (snap.get? rid).bind RootRec.ofObject with
        | some r => some r
        | none => if inventory then none else
            ((roots snap).find? fun ((_, r) : ObjId × RootRec) => r.repo == t.repo && r.tree == key).map (·.2)
      match found, found.bind (fun (r : RootRec) => snap.get? r.census) with
      | some r, some (.census c) =>
        let get : ObjId → Option SemObject := fun i => snap.get? i
        if inventory then
          if let some g := files.find? (·.mode == "160000") then
            throw (IO.userError s!"inventory does not cover the submodule '{g.path}' (pinned at {g.gitBlob})")
        let mut problems := verifyCensus get c ++ staleSteps snap r
        -- the census lists exactly the tree's files and gitlinks, with the same modes and blobs or pinned commits
        let want := files.map fun f => (f.path, f.mode, f.gitBlob)
        let got := c.entries.filterMap (entryIdentity get)
        if want != got then problems := problems ++ ["census entries do not match the tree at this commit"]
        -- each submodule: its record, whether this machine has its commit, and the ingest of it the store holds
        let present ← files.filterM fun f => do
          if f.mode != "160000" then return false
          return (← submoduleAt t.root (if t.path.isEmpty then f.path else t.path ++ "/" ++ f.path) f.gitBlob).isSome
        for e in c.entries do
          if let some g := (get e.source).bind GitlinkRec.ofObject then
            if g.child.isEmpty && present.any (·.path == e.path) then
              problems := problems ++ [s!"'{e.path}': submodule commit {g.commit} is present locally but was ingested as a gap"]
            if !g.child.isEmpty && !present.any (·.path == e.path) then
              problems := problems ++ [s!"'{e.path}': submodule commit {g.commit} was ingested but is not present locally"]
        let writer ← if inventory then do
          let calls ← IO.ofExcept (projectWriters genesisSnap snap writers rid tool Lean.versionString r c)
          pure (fun (_ : Snapshot) (path _ : String) => calls[path]?.map fun call => (call.name, call.render))
        else pure (namedRootWriter writers snap r)
        let mut exact : Std.HashMap String String := {}
        -- Compare one Git blob at a time. The store already holds the source
        -- lists. Retaining a second list of every byte scales with the tree.
        let cache ← IO.mkRef ({} : Noema.Git.Cache)
        for f in files do
          if f.mode == "160000" then continue
          let bytes := (← GitDir.runIn cache (readObj git chainFuel f.gitBlob)).content
          match get (sourceId t.repo f.mode f.gitBlob f.path) with
          | some (.source s) =>
            if s.bytes.toByteArray != bytes then problems := problems ++ [s!"'{f.path}': stored bytes differ from the repository"]
            match writer snap f.path s.sha256 with
            | some (name, .ok printed) =>
              if printed == bytes then exact := exact.insert f.path name
              else problems := problems ++ [s!"'{f.path}': writer output differs from the Git blob"]
            | some (_, .error e) => problems := problems ++ [s!"'{f.path}': {e}"]
            | none => pure ()
          | _ => pure ()
        let components := (t.path.splitOn "/").filter (· != "")
        let base := if components.isEmpty then "" else "/".intercalate components ++ "/"
        -- A compiler index may be added after the original census. An exact
        -- reconstruction from a registered source model establishes syntax.
        let measured := c.entries.map fun e =>
          if e.level == "bytes" && exact.contains e.path then
            {e with level := "syntax", reason := e.reason ++ "; verified exact writer from stored source model"}
          else e
        -- a submodule ingested below this tree is not itself a file: its own entries carry the levels (`submoduleReport`)
        let ingestedGitlink := fun (e : CensusEntry) =>
          ((get e.source).bind GitlinkRec.ofObject).any fun g => !g.child.isEmpty
        let requiredEntries := measured.filter fun e =>
          !ingestedGitlink e && !exempt.any (fun dir => (base ++ e.path).startsWith dir)
        let unmet := requiredEntries.filter fun e =>
          !(levels.idxOf? e.level).any (· ≥ required) || (requested == "meaning" && !exact.contains e.path)
        -- the submodules ingested below this tree: their stored consistency, and their entries below the depth
        let subs := submoduleReport snap levels required exempt 64 base c
        problems := problems ++ subs.problems
        let extra ← if inventory then do
          unless problems.isEmpty do throw (IO.userError ("; ".intercalate problems))
          let fields ← IO.ofExcept (inventoryFields sv cs formats es t key tool r c files measured exact)
          pure (("toolHashes", J.arr (toolHashes.map J.str)) :: fields)
        else pure []
        pure (.obj ([("commit", .str t.key), ("tree", .str key), ("files", .num files.length), ("depth", .str requested),
          ("exclusions",exclusions t), ("requiredFiles", .num requiredEntries.length),
          ("levels", .obj (levels.map fun l => (l, .num (requiredEntries.filter (·.level == l)).length))),
          ("exactWrites", .num (requiredEntries.filter fun e => exact.contains e.path).length),
          ("ok", .bool (problems.isEmpty && unmet.isEmpty && subs.below.isEmpty)),
          ("belowDepth", .arr (unmet.map (fun e => .obj [("path", .str (base ++ e.path)), ("level", .str e.level),
            ("exactWrite", .bool (exact.contains e.path)), ("reason", .str e.reason)]) ++ subs.below)),
          ("submodules", .arr subs.submodules), ("problems", .arr (problems.map .str))] ++ extra))
      | _, _ =>
        if inventory then throw (IO.userError s!"no census for current tool root '{rid}': ingest it first")
        throw (IO.userError s!"no census for {t.key}: ingest it first")

/-- The objects a store holds beyond the trusted foundation, as `(content id, id)` sorted by id: every object
(`all`), what the ingest heads reach (`closure`), or what every ingest root reaches (`roots`). -/
def idListing (snap : Snapshot) (what : String) : Except String (List (String × ObjId)) := do
  let g := genesisSnap
  let beyond := fun (id : ObjId) (o : SemObject) => g.get? id != some o
  let fuel := snap.map.size + 1
  let pick (from_ : List ObjId) : List (String × ObjId) :=
    let base := closure (fun i => snap.get? i) fuel from_
    let observations := snap.entries.filterMap fun (id, o) => do
      let root ← Noema.Api.Ownership.attached id o
      guard (base.contains root)
      return id
    let reach := if observations.isEmpty then base else
      closure (fun i => snap.get? i) fuel (observations ++ from_)
    (snap.entries.filter fun (id, o) => reach.contains id && beyond id o).map fun (id, o) => (contentHex o, id)
  match what with
  | "all" => pure ((snap.entries.filter fun (id, o) => beyond id o).map fun (id, o) => (contentHex o, id))
  | "closure" => pure (pick ((snap.entries.filter (·.1.startsWith "ingest.head:")).map (·.1)))
  | "roots" => pure (pick ((snap.entries.filter (·.1.startsWith "ingest.root:")).map (·.1) ++
      (snap.entries.filter (·.1.startsWith "ingest.head:")).map (·.1)))
  | w => throw s!"unknown listing '{w}' (all, closure, roots)"

/-- A checkout must be representable without interpreting a component as
a device, stream, administrative directory or normalization alias. -/
private def safeComponent (s : String) : Bool := Id.run do
  if s.isEmpty || s.endsWith "." || s.endsWith " " ||
      s.toList.any (fun c => c.toNat < 32 || "<>:\"/\\|?*".contains c) then return false
  let lower := checkoutFold s
  -- Git's is_hfs_dotgit (utf8.c) ignores these scalars even when the
  -- directory entry retains them. Never strip them from ordinary names.
  let dotGit := if lower.utf8ByteSize == lower.length then lower == ".git" else
    (lower.toList.filter fun c =>
      let n := c.toNat
      !((0x200c ≤ n && n ≤ 0x200f) || (0x202a ≤ n && n ≤ 0x202e) ||
        (0x206a ≤ n && n ≤ 0x206f) || n == 0xfeff)) == ".git".toList
  let stem := ((lower.splitOn ".").headD "").trimAsciiEnd.toString
  if dotGit || lower == "git~1" || ["con","prn","aux","nul","clock$","conin$","conout$"].contains stem then
    return false
  if stem.length == 4 && (stem.startsWith "com" || stem.startsWith "lpt") &&
      "0123456789¹²³".contains (stem.drop 3).toString.front then return false
  return true

private structure CheckoutPlan where
  dirs : Array (Nat × String) := #[]
  leaves : Array (Nat × String) := #[]

/-- Compare all fold and normalization aliases in one namespace per parent.
After that check, index nodes by exact spelling. A shared directory has to
be spelled identically, and a file can never be a parent. -/
private def pathPlan (paths : List (String × Bool)) : Except (String × String) CheckoutPlan := do
  let mut seen : Std.HashMap (Nat × String) (String × Option Nat) := {}
  let mut spellings : Std.HashMap (Nat × String) String := {}
  let mut plan : CheckoutPlan := {}
  -- a path marked as a directory (a gitlink, WG-7309) is an empty directory unless files lie below it
  for (path, isDir) in paths do
    let mut parent := 0
    let parts := path.splitOn "/"
    for name in parts, i in [:parts.length] do
      for spelling in checkoutCollisionKeys name do
        let alias := (parent, spelling)
        if let some old := spellings[alias]? then
          if old != name then throw (old, path)
        else spellings := spellings.insert alias name
      let key := (parent, name)
      let file := i + 1 == parts.length && !isDir
      if let some (old, child) := seen[key]? then
        let some index := child | throw (old, path)
        if file || old != name then throw (old, path)
        parent := index
      else if file then
        seen := seen.insert key (path, none)
        plan := {plan with leaves := plan.leaves.push (parent, name)}
      else
        plan := {plan with dirs := plan.dirs.push (parent, name)}
        parent := plan.dirs.size
        seen := seen.insert key (name, some parent)
  return plan

def caseCollision (c : CensusDecl) : Option (String × String) :=
  match pathPlan (c.entries.map fun e => (e.path, false)) with
  | .ok _ => none
  | .error pair => some pair

@[extern "noema_publish_checkout"]
private opaque publishCheckout (target stage : @& String) (dirs files : @& Array (Nat × String))
    (modes : @& ByteArray) (payloads : @& Array ByteArray) : IO Unit

private def destination (dir : System.FilePath) : IO String := do
  let cwd ← IO.currentDir
  let abs := (cwd / dir).normalize.toString
  let sep := System.FilePath.pathSeparator.toString
  let drive :: parts := abs.splitOn sep | throw (IO.userError "checkout: invalid destination")
  let localDrive := if System.Platform.isWindows then
      drive.length == 2 && drive.front.isAlpha && drive.endsWith ":"
    else drive.isEmpty
  let parts := parts.filter (· != ".")
  unless localDrive && !parts.isEmpty && parts.all safeComponent do
    throw (IO.userError "checkout: expected a local destination without aliases or parent traversal")
  return sep.intercalate (drive :: parts)

/-- Every writer has succeeded and every path and mode has been checked
before the first filesystem mutation. Keep the rendered bytes packed. -/
def writeCheckout (dir : System.FilePath) (files : List (String × String × ByteArray))
    (gitlinks : List String := []) : IO Unit := do
  let target ← destination dir
  -- a gitlink is written as a directory: the pointer to its submodule, empty unless the submodule is materialised
  let plan ← IO.ofExcept ((pathPlan (gitlinks.map (·, true) ++ files.map fun (p, _) => (p, false))).mapError fun (a,b) =>
    s!"checkout: path collision between '{a}' and '{b}'")
  for path in gitlinks do
    unless safePath path && (path.splitOn "/").all safeComponent do
      throw (IO.userError s!"unsafe checkout path: {path}")
  let mut modes := ByteArray.empty
  let mut payloads := #[]
  for (path, mode, bytes) in files do
    unless safePath path && (path.splitOn "/").all safeComponent do
      throw (IO.userError s!"unsafe checkout path: {path}")
    unless mode == "100644" || mode == "100755" do
      throw (IO.userError s!"checkout: unsupported mode {mode} at '{path}'")
    if System.Platform.isWindows && mode == "100755" then
      throw (IO.userError s!"checkout: cannot preserve executable mode on Windows at '{path}'")
    modes := modes.push (if mode == "100755" then 1 else 0)
    payloads := payloads.push bytes
  let stage := ".noema-" ++ ((Hash.sha256HexBA (← IO.getRandomBytes 16)).take 24).toString
  publishCheckout target stage plan.dirs plan.leaves modes payloads

private def exactFields (j : J) (names : List String) : Except String Unit := do
  let .obj fields := j | throw "checkout: expected an object"
  unless (fields.map Prod.fst).mergeSort (· < ·) == names.mergeSort (· < ·) do
    throw "checkout: missing, duplicate or unexpected selection field"

private def requiredString (j : J) (name : String) : Except String String := do
  let some value := param? j name | throw s!"checkout: invalid '{name}'"
  return value

/-- Gather only the inputs declared by a checked step or independent writer.
The pure view constructors still check all identities and reject raw inputs. -/
private def subset {m : Type → Type} [Monad m] (get : ObjId → m (Option SemObject))
    (ids : List ObjId) : ExceptT String m Snapshot := do
  let mut snap := Snapshot.empty
  for id in ids do
    if (snap.get? id).isSome then continue
    let some obj ← get id | throw s!"missing writer input '{id}'"
    snap := snap.insert id obj
  return snap

/-- Resolve the same checked writer calls over live in-memory objects or a
read-only database transaction. No writer receives the lookup function. -/
private def projectSelection {m : Type → Type} [Monad m] (get : ObjId → m (Option SemObject))
    (writers : RegisteredWriters) (tree reader : String) (selection : J) :
    ExceptT String m (List WriterCall) := do
  let rid ← requiredString selection "root"
  unless rid.startsWith "ingest.root:" do throw "checkout: invalid selected root identity"
  let some obj ← get rid | throw "checkout: missing selected root"
  let some r := RootRec.ofObject obj | throw "checkout: invalid selected root"
  unless tree.length ≥ 40 && r.tree == tree &&
      (← requiredString selection "rootContent") == contentHex obj && obj == r.toValue &&
      (tree.drop 40).toString == (if r.path.isEmpty then "" else ":" ++ r.path) do
    throw "checkout: selection does not match the pinned generation"
  let some (.arr hashes) := selection.get? "toolHashes" | throw "checkout: invalid tool list"
  let hashes ← hashes.mapM fun value => do
    let .str s := value | throw "checkout: invalid tool digest"
    unless s == "absent" || (s.length == 64 && s.toList.all ("0123456789abcdef".contains ·)) do
      throw "checkout: invalid tool digest"
    return s
  unless hashes.head? == some reader do throw "checkout: wrong generation reader"
  let tool := if hashes.length == 1 then reader else Hash.sha256HexBA ("\n".intercalate hashes).toUTF8
  unless rid == rootId r.repo tree tool && r.tool == toolId tool do throw "checkout: wrong generation tool"
  unless (← get r.tool) == some (toolValue tool Lean.versionString) do throw "checkout: wrong generation tool"
  let some (.arr entries) := selection.get? "entries" | throw "checkout: missing selected inputs"
  if entries.isEmpty then throw "checkout: empty selection"
  let members ← match r.stepIndex with
    | .error message => throw message
    | .ok index => pure index
  let base := if r.path.isEmpty then "" else r.path ++ "/"
  entries.mapM fun row => do
    exactFields row ["path", "mode", "gitBlob", "sha256", "writer", "step"]
    let path ← requiredString row "path"
    let fullPath := base ++ path
    let subject : WriterSubject := ⟨path, ← requiredString row "mode", ← requiredString row "gitBlob",
      ← requiredString row "sha256"⟩
    let name ← requiredString row "writer"
    let matchesName := writers.filter fun
      | .step n _ => n == name
      | .independent w => "independent:" ++ w.name == name
    let [writer] := matchesName | throw s!"{path}: missing or ambiguous writer"
    match writer with
    | .step _ write =>
      let sid ← requiredString row "step"
      let identity := stepIdentity name tool fullPath subject.mode subject.blob
      unless members[identity]? == some sid do
        throw s!"{path}: foreign writer step"
      let some stepObj ← get sid | throw s!"{path}: missing selected step"
      let some s := StepRec.ofObject stepObj | throw s!"{path}: invalid selected step"
      unless s.id == sid && s.toValue == stepObj && s.name == name && s.path == fullPath &&
          s.tool == tool && s.mode == subject.mode && s.blob == subject.blob &&
          ["syntax","semantics","meaning"].contains s.level && !s.outputs.isEmpty do
        throw s!"{path}: wrong selected step"
      let snap ← subset get (s.outputs.map Prod.fst)
      let inputs ← writerView genesisSnap snap (s.outputs.map fun (i,cid) => (i, some cid))
      return {subject, fullPath, name, inputs, write}
    | .independent w =>
      let some .null := row.get? "step" | throw s!"{path}: independent writer cannot name a step"
      let snap ← subset get (independentKeys r subject w)
      let inputs ← independentView genesisSnap snap r subject w
      return {subject, fullPath, name, inputs, write := w.write}

inductive CheckoutSource where
  | session (sv : Server)
  | pinned (db : String)

/-- Authenticate the complete manifest before parsing it. A database-backed
selection always reads the current committed branch in a fresh transaction,
including after other requests in the same RPC session. -/
private def selectedCalls (writers : RegisteredWriters) (source : CheckoutSource) (tree raw pin : String) :
    IO (List WriterCall) := do
  unless Hash.sha256HexBA raw.toUTF8 == pin do throw (IO.userError "checkout: selection digest mismatch")
  let selection ← IO.ofExcept (parse raw)
  IO.ofExcept (exactFields selection ["snapshot", "root", "rootContent", "toolHashes", "entries"])
  let snapshot ← IO.ofExcept (requiredString selection "snapshot")
  let reader := Hash.sha256HexBA (← IO.FS.readBinFile (← IO.appPath))
  match source with
  | .session sv =>
    let some rev := sv.api.store.head Noema.Store.mainBranch >>= sv.api.store.getRev
      | throw (IO.userError "checkout: no current revision")
    unless snapshot == rev.snapId.hex do throw (IO.userError "checkout: wrong snapshot")
    IO.ofExcept (projectSelection (m := Id) rev.snapshot.get? writers tree reader selection).run
  | .pinned db =>
    let read := Store.withPinnedRead db Noema.Store.mainBranch snapshot fun get =>
      (projectSelection get writers tree reader selection).run
    match ← read.run with
    | .ok calls => IO.ofExcept calls
    | .error e => throw (IO.userError s!"checkout: {e.describe}")

private def printCalls (dir : String) (calls : List WriterCall) : IO J := do
  let rendered ← calls.mapM fun call => do
    let path := call.subject.path
    let bytes ← IO.ofExcept (call.render.mapError fun why => s!"{path}: {why}")
    return (path, call.subject.mode, bytes)
  writeCheckout (System.FilePath.mk dir) rendered
  return .obj [("dir", .str dir), ("files", .num rendered.length),
    ("modesCertified", .bool (!System.Platform.isWindows))]

/-- What a checkout of a stored tree prints: its files (paths from the checkout directory) and its gitlinks, each with
its pinned commit and whether its submodule's files are printed below it (WG-7309). -/
structure CheckoutTree where
  files : Array (String × String × ByteArray) := #[]
  gitlinks : Array (String × String × Bool) := #[]

/-- The toolchain extras of a stored root: what its census says about each submodule, as `submoduleExtras` computes
them from git when it is ingested. -/
private def storedExtras (snap : Snapshot) (c : CensusDecl) : IO (List String) := do
  let mut out : List String := []
  for e in c.entries do
    if let some g := (snap.get? e.source).bind GitlinkRec.ofObject then
      if g.child.isEmpty then out := out ++ [s!"submodule {e.path} absent"]
      else
        let some cr := (snap.get? g.child).bind RootRec.ofObject
          | throw (IO.userError s!"checkout: the root of submodule '{e.path}' is not stored")
        out := out ++ [s!"submodule {e.path} {(cr.tool.drop "ingest.tool:".length).toString}"]
  return out

/-- Render a stored tree for checkout: every file through its writer, every gitlink as a pointer, and with
`materialize` the files of each submodule that was ingested, below its gitlink path (recursively). -/
private def renderRoot (tools : List IngestTool) (writers : RegisteredWriters) (snap : Snapshot)
    (materialize : Bool) : Nat → String → ObjId → RootRec → IO CheckoutTree
  | 0, above, _, _ => throw (IO.userError s!"checkout: submodules nest deeper than the limit at '{above}'")
  | fuel + 1, above, rid, r => do
    let some (.census c) := snap.get? r.census | throw (IO.userError s!"checkout: missing census for '{rid}'")
    if let some (a, b) := caseCollision c then
      throw (IO.userError s!"checkout: path collision between '{a}' and '{b}'")
    let tool ← toolSha tools r.path (c.entries.map (·.path)) (← storedExtras snap c)
    let projected ← IO.ofExcept (projectWriters genesisSnap snap writers rid tool Lean.versionString r c)
    let mut out : CheckoutTree := {}
    for entry in c.entries do
      if let some g := (snap.get? entry.source).bind GitlinkRec.ofObject then
        let path := above ++ entry.path
        if materialize && !g.child.isEmpty then
          let some cr := (snap.get? g.child).bind RootRec.ofObject
            | throw (IO.userError s!"checkout: the root of submodule '{entry.path}' is not stored")
          let sub ← renderRoot tools writers snap materialize fuel (path ++ "/") g.child cr
          out := { files := out.files ++ sub.files, gitlinks := (out.gitlinks.push (path, g.commit, true)) ++ sub.gitlinks }
        else out := { out with gitlinks := out.gitlinks.push (path, g.commit, false) }
      else
        let some call := projected[entry.path]? | throw (IO.userError s!"{entry.path}: missing exact source writer")
        let bytes ← IO.ofExcept (call.render.mapError fun why => s!"{entry.path}: {why}")
        out := { out with files := out.files.push (above ++ entry.path, call.subject.mode, bytes) }
    return out

def hasSelection (p : J) : Bool :=
  (p.get? "selection").isSome || (p.get? "selectionSha256").isSome

def checkoutH (tools : List IngestTool) (writers : RegisteredWriters) (source : CheckoutSource) (p : J) :
    IO (Except (Int × String × J) J) := ioErr do
  let .obj fields := p | throw (IO.userError "checkout expects an object")
  let names := fields.map Prod.fst
  unless names.eraseDups == names do throw (IO.userError "duplicate checkout parameter")
  unless names.all (["commit","dir","root","path","writersOnly","selection","selectionSha256","certifyModes",
      "submodules"].contains ·) do
    throw (IO.userError "unknown checkout parameter")
  let k ← IO.ofExcept (requiredString p "commit")
  let dir ← IO.ofExcept (requiredString p "dir")
  -- `submodules`: also print the files of each submodule that was ingested, below its gitlink (default: pointers only)
  let materialize ← match p.get? "submodules" with
    | none => pure false
    | some (.bool b) => pure b
    | _ => throw (IO.userError "submodules must be a boolean")
  if materialize && hasSelection p then
    throw (IO.userError "checkout: a selection has no submodules to print")
  if let some value := p.get? "writersOnly" then
    let .bool _ := value | throw (IO.userError "writersOnly must be a boolean")
  if let some value := p.get? "certifyModes" then
    let .bool cert := value | throw (IO.userError "certifyModes must be a boolean")
    if cert && System.Platform.isWindows then
      throw (IO.userError "checkout: cannot certify Unix modes on Windows")
  if hasSelection p then
    if (p.get? "root").isSome || (p.get? "path").isSome then
      throw (IO.userError "checkout: selection requires an exact stored tree key")
    let raw ← IO.ofExcept (requiredString p "selection")
    let pin ← IO.ofExcept (requiredString p "selectionSha256")
    let calls ← selectedCalls writers source k raw pin
    let .obj receipt ← printCalls dir calls | throw (IO.userError "invalid checkout receipt")
    return .obj ([("sourceTree", .str k), ("selectionSha256", .str pin)] ++ receipt)
  let .session sv := source | throw (IO.userError "checkout: missing pinned selection")
  for field in ["root","path"] do
    if (p.get? field).isSome && (param? p field).isNone then throw (IO.userError s!"invalid checkout {field}")
  if (p.get? "path").isSome && (p.get? "root").isNone then throw (IO.userError "checkout: path requires root")
  let snap := (headSnapshot sv).getD Snapshot.empty
  let key ← keyOf p k
  let candidates := (roots snap).filter (fun (_, r) => r.tree.startsWith key)
  let exact := candidates.filter (fun (_, r) => r.tree == key)
  let selected := if exact.isEmpty && key.length < 40 then candidates else exact
  match selected with
  | [(rid, r)] =>
    let some (.census c) := snap.get? r.census | throw (IO.userError s!"missing census for '{k}'")
    let tree ← renderRoot tools writers snap materialize 64 "" rid r
    writeCheckout (System.FilePath.mk dir) tree.files.toList (tree.gitlinks.toList.map (·.1))
    -- a gitlink is a pointer: its path, mode 160000 and pinned commit are in the receipt, since an empty directory
    -- cannot carry them
    return .obj [("tree", .str c.tree), ("dir", .str dir), ("files", .num tree.files.size),
      ("gitlinks", .arr (tree.gitlinks.toList.map fun (path, commit, mat) =>
        .obj [("path", .str path), ("mode", .str "160000"), ("commit", .str commit), ("materialized", .bool mat)])),
      ("modesCertified", .bool (!System.Platform.isWindows))]
  | [] => throw (IO.userError s!"no census for '{k}': ingest it first")
  | _ => throw (IO.userError s!"'{k}' names more than one ingest root")

def registeredWriters (extraWriters : List IndependentWriter) (formats : List SourceFormat)
    (es : List SourceElaborator) : RegisteredWriters :=
  (Ignore.elaborator :: es).map (fun e => WriterSpec.step ("elaborator:" ++ e.name) e.writer) ++
    extraWriters.map WriterSpec.independent ++ formats.map (fun f => WriterSpec.step ("format:" ++ f.name) f.writer)

def methods (cs : List Claimer) (extraWriters : List IndependentWriter := []) (formats : List SourceFormat := [])
    (es : List SourceElaborator := []) (tools : List IngestTool := [])
    (repo : System.FilePath := ".") : List ShellMethod :=
  let writers := registeredWriters extraWriters formats es
  let es := Ignore.elaborator :: es
  NoemaShell.Ownership.plugin.methods repo ++
  [
  ("ingest.plan", "Plan a repository ingest without writing. Report files, new sources, stored census and exclusions from the revision's root .noemaignore. Params: root, rev (default HEAD), path (subtree).",
    fun sv p => planH tools sv p),
  ("ingest.run", "Ingest a repository tree at a commit (docs/design/incremental-ingest.md): every file becomes a source object, each plugin step runs or is reused when every read it recorded still holds, and the census, the root and the head are committed in one transaction. Params: root, rev, path.",
    fun sv p => runH tools cs formats es sv p),
  ("ingest.status", "The census of a tree (levels and reasons, every entry) or, without 'commit', the censuses of the store. Params: commit (a tree key or a prefix; with root, a revision of that repository), root, path.",
    fun sv p => statusH sv p),
  ("ingest.verify", "Check the census, modes, blobs and stored bytes against the repository. Params: root, rev, path, depth (bytes, syntax, semantics, meaning), allowShallow (directories exempt from the depth check). With inventory=true, require the full repository and current tools and return each source, writer, reader trace and output. No path or allowShallow permitted. Levels summarize stored reader claims. Verification reruns writers but does not rerun elaborators or certify formal coverage.",
    fun sv p => verifyH tools writers cs formats es sv p),
  ("checkout.print", "Publish exact writer output to an absent or empty directory under an existing parent. Params: commit (a tree key or prefix; with root, a revision), root, path, dir, writersOnly (always enforced), certifyModes, submodules (also print the files of each ingested submodule below its gitlink; otherwise a gitlink is an empty directory and the receipt lists its pinned commit). For a subset use an exact tree key, selection (JSON text) and an independent selectionSha256 pin.",
    fun sv p => checkoutH tools writers (.session sv) p)]

/-- Run one method through the RPC loop and print its result (`--json`: the whole response line). -/
def cliCall (h : Rpc.Hooks) (sv : Server) (m : String) (params : J) (raw : Bool) : IO UInt32 := do
  let (_, resp) ← Rpc.step h sv (Rpc.request m params.render)
  match parse resp with
  | .ok j =>
    if raw then IO.println resp
    match j.get? "error" with
    | some e =>
      let msg := match e.get? "message" with | some (.str s) => s | _ => resp
      IO.eprintln s!"noema: {msg}"
      pure 1
    | none =>
      let result := (j.get? "result").getD .null
      unless raw do IO.println result.render
      if m == "ingest.verify" then
        return if result.get? "ok" matches some (.bool true) then 0 else 1
      if m == "txn.commit" then
        return if result.get? "committed" matches some (.bool true) then 0 else 1
      if m == "ingest.run" then
        if let some receipt@(.obj _) := result.get? "commit" then
          return if receipt.get? "committed" matches some (.bool true) then 0 else 1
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
  allowShallow : List String := []
  commit : Option String := none
  json : Bool := false
  plan : Bool := false
  verify : Bool := false
  inventory : Bool := false
  /-- `--ids all|closure|roots` (or several, comma-separated): list objects beyond the trusted foundation (`idListing`). -/
  ids : Option String := none
  /-- `--root DIR`: the repository a `--commit` or checkout revision is resolved in. -/
  repoRoot : Option String := none

def parseFlags : List String → Flags → Except String Flags
  | [], f => .ok { f with positional := f.positional.reverse }
  | "--rev" :: v :: rest, f => parseFlags rest { f with rev := some v }
  | "--path" :: v :: rest, f => parseFlags rest { f with path := some v }
  | "--depth" :: v :: rest, f => parseFlags rest { f with depth := some v }
  | "--allow-shallow" :: v :: rest, f => parseFlags rest { f with allowShallow := v :: f.allowShallow }
  | "--commit" :: v :: rest, f => parseFlags rest { f with commit := some v }
  | "--json" :: rest, f => parseFlags rest { f with json := true }
  | "--plan" :: rest, f => parseFlags rest { f with plan := true }
  | "--verify" :: rest, f => parseFlags rest { f with verify := true }
  | "--inventory" :: rest, f => parseFlags rest { f with inventory := true }
  | "--ids" :: v :: rest, f => parseFlags rest { f with ids := some v }
  | "--root" :: v :: rest, f => parseFlags rest { f with repoRoot := some v }
  | a :: rest, f =>
    if a.startsWith "--" then .error s!"unknown flag {a}"
    else parseFlags rest { f with positional := a :: f.positional }

/-- `noema ingest <root> [--rev R] [--path P] [--depth L] [--plan | --verify [--inventory]] [--json]`, or `noema ingest --ids WHAT`. -/
def cliIngest (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match parseFlags args {} with
  | .error e => do IO.eprintln s!"noema ingest: {e}"; pure 2
  | .ok f =>
    if f.inventory && (!f.verify || f.plan || f.ids.isSome || f.repoRoot.isSome || f.commit.isSome) then
      IO.eprintln "Use --inventory with ingest ROOT --verify and an optional --rev or --depth."
      return 2
    match f.ids, f.positional with
    | some what, [] =>
      -- several listings (`all,closure`) from one load of the store, each line prefixed with its listing
      let snap := (headSnapshot sv).getD Snapshot.empty
      let names := (what.splitOn ",").filter (· != "")
      let out ← IO.getStdout
      for w in names do
        match idListing snap w with
        | .error e => do IO.eprintln s!"noema ingest: {e}"; return 2
        | .ok rows =>
          for (cid, id) in rows do
            out.putStrLn (if !what.contains ',' then s!"{cid}\t{id}" else s!"{w}\t{cid}\t{id}")
      pure 0
    | some _, _ => do IO.eprintln "noema ingest --ids takes no repository"; pure 2
    | none, [root] =>
      if (!f.allowShallow.isEmpty || f.depth.isSome) && (!f.verify || f.plan) then
        IO.eprintln "Use --verify with --depth or --allow-shallow to check stored coverage."
        return 2
      let base : List (String × J) := [("root", .str root)] ++
        (match f.rev with | some r => [("rev", .str r)] | none => []) ++
        (match f.path with | some r => [("path", .str r)] | none => []) ++
        (match f.depth with | some r => [("depth", .str r)] | none => []) ++
        (if f.inventory then [("inventory", .bool true)] else []) ++
        (if f.allowShallow.isEmpty then [] else [("allowShallow", .arr (f.allowShallow.map .str))])
      let m := if f.plan then "ingest.plan" else if f.verify then "ingest.verify" else "ingest.run"
      cliCall h sv m (.obj base) f.json
    | none, _ => do IO.eprintln "usage: noema ingest <root> [--rev R] [--path P] [--plan | --verify [--depth LEVEL] [--allow-shallow DIR]...] [--json]\n       noema ingest <root> --verify --inventory [--rev R] [--depth LEVEL] [--json]\n       noema ingest --ids all|closure|roots"; pure 2

/-- Keep checkout flags separate from ingest options. A duplicate cannot
silently replace an earlier root, selection or pin. -/
private def checkoutFlags : List String → List String → List (String × String) →
    Except String (List String × List (String × String))
  | [], pos, opts => return (pos.reverse, opts)
  | arg :: rest, pos, opts => do
    if !arg.startsWith "--" then return ← checkoutFlags rest (arg :: pos) opts
    if (opts.lookup arg).isSome then throw s!"duplicate checkout flag {arg}"
    if ["--writers-only", "--certify-modes", "--submodules", "--json"].contains arg then
      return ← checkoutFlags rest pos ((arg, "") :: opts)
    unless ["--root", "--path", "--selection", "--selection-sha256"].contains arg do
      throw s!"unknown checkout option {arg}"
    let value :: rest := rest | throw s!"missing value for {arg}"
    if value.startsWith "--" || value.isEmpty then throw s!"missing value for {arg}"
    checkoutFlags rest pos ((arg, value) :: opts)

/-- `noema checkout <rev> <dir>`. -/
def cliCheckout (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match checkoutFlags args [] [] with
  | .error e => do IO.eprintln s!"noema checkout: {e}"; pure 2
  | .ok ([rev, dir], opts) =>
    let mut fields : List (String × J) := [("commit", .str rev), ("dir", .str dir),
      ("writersOnly", .bool true), ("certifyModes", .bool (opts.lookup "--certify-modes").isSome)]
    if (opts.lookup "--submodules").isSome then fields := fields ++ [("submodules", .bool true)]
    for (flag, name) in [("--root","root"), ("--path","path"), ("--selection-sha256","selectionSha256")] do
      if let some value := opts.lookup flag then fields := (name, .str value) :: fields
    if let some file := opts.lookup "--selection" then
      let some raw := String.fromUTF8? (← IO.FS.readBinFile file)
        | IO.eprintln "noema checkout: selection must be UTF-8"; return 2
      fields := ("selection", .str raw) :: fields
    cliCall h sv "checkout.print" (.obj fields) (opts.lookup "--json").isSome
  | _ => do
    IO.eprintln "usage: noema checkout <tree-or-rev> <dir> [--root REPO [--path P] | --selection FILE --selection-sha256 HEX] [--writers-only] [--certify-modes] [--submodules] [--json]"
    pure 2

/-- `noema census [--commit C] [--json]`. -/
def cliCensus (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match parseFlags args {} with
  | .error e => do IO.eprintln s!"noema census: {e}"; pure 2
  | .ok {inventory := true, ..} => do IO.eprintln "--inventory requires ingest --verify"; pure 2
  | .ok f =>
    let params : J := .obj ((match f.commit with | some c => [("commit", .str c)] | none => []) ++
      (match f.repoRoot with | some r => [("root", .str r)] | none => []) ++
      (match f.path with | some r => [("path", .str r)] | none => []))
    cliCall h sv "ingest.status" params f.json

end NoemaShell.Repo

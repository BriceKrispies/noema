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

/-- Apply a source format to each file it owns, including sources stored by an
older ingest. Only advance the census when the typed model reproduces the blob. -/
private def formatObjects (formats : List SourceFormat) (snap : Snapshot) (t : Target)
    (files : List FileIn) (c : CensusDecl) : List (ObjId × SemObject) × CensusDecl := Id.run do
  let mut added := #[]
  let mut ids : Std.HashSet String := {}
  let mut entries := #[]
  for (f, e) in files.zip c.entries do
    let some fmt := formats.find? (fun fmt => fmt.claims f.path)
      | entries := entries.push e
        continue
    let (digest, bytes) := match snap.get? (sourceId t.repo f.mode f.gitBlob f.path) with
      | some (.source src) => (src.sha256, src.bytes.toByteArray)
      | _ => (Hash.sha256Hex f.bytes, f.bytes.toByteArray)
    let key := fmt.key digest
    -- Another ingestor may already have established a deeper level for this file.
    let record := fun level reason => if e.level == "bytes" then {e with level, reason} else e
    let model : Except String ValueDecl := match snap.get? key with
      | some (.value v) => .ok v
      | some _ => .error "stored file model has the wrong type"
      | none => fmt.read bytes
    match model with
    | .error why =>
      entries := entries.push (record "bytes" s!"{fmt.name}: {why}")
    | .ok v =>
      if fmt.write v != some bytes then
        entries := entries.push (record "bytes" s!"{fmt.name}: writer differs from Git blob")
        continue
      for (id, obj) in fmt.types ++ [(key, SemObject.value v)] do
        unless ids.contains id || (snap.get? id).isSome do
          ids := ids.insert id
          added := added.push (id, obj)
      entries := entries.push (record "syntax" s!"{fmt.name}: parsed source model and exact writer")
  return (added.toList, {c with entries := entries.toList})

private def sourceInputs (t : Target) (files : List FileIn) : IO SourceInputs := do
  let src ← GitDir.openRepo t.root
  let regular := fun (m : String) => m == "100644" || m == "100755"
  let pairs ← if t.path.isEmpty then pure ((files.filter (fun f => regular f.mode)).map (fun f => (f.path, f.gitBlob))).toArray
    else do
      let all ← GitDir.run (listCommit src t.commit "")
      pure ((all.filter (fun e => e.kind == "blob" && regular e.mode)).map fun e => (e.path, e.id))
  let blobs := pairs.foldl (fun (m : Std.HashMap String String) (p,id) => m.insert p id) {}
  return {paths := pairs.map (·.1), bytes := fun p => do
    let some id := blobs[p]? | return .error s!"missing input {p}"
    try
      let obj ← GitDir.run (readObj src chainFuel id)
      return if obj.kind == .blob then .ok obj.content else .error s!"{p} is not a blob"
    catch e => return .error e.toString}

private def checkInputs (inputs : SourceInputs) (compiler : SourceElaborator) : IO (Except String Unit) := do
  for (path, agrees) in compiler.inputs do
    match ← inputs.bytes path with
    | .error reason => return .error reason
    | .ok b => unless agrees b do return .error s!"compiler input differs from Git: {path}"
  return .ok ()

private def elaborateSources (es : List SourceElaborator) (snap : Snapshot) (t : Target)
    (files : List FileIn) (models : List (ObjId × SemObject)) (c : CensusDecl) :
    IO (List (ObjId × SemObject) × CensusDecl) := do
  let full := fun (f : FileIn) => if t.path.isEmpty then f.path else t.path ++ "/" ++ f.path
  unless files.any (fun f => es.any (fun e => e.claims (full f))) do return (models,c)
  let inputs ← sourceInputs t files
  let mut working : Snapshot := ⟨models.foldl (fun m (id,o) => m.insert id o) snap.map⟩
  let mut added := models.toArray
  let mut entries := #[]
  for (f, entry) in files.zip c.entries do
    let path := full f
    let some compiler := es.find? (fun x => x.claims path) | entries := entries.push entry; continue
    if let .error reason ← checkInputs inputs compiler then
      entries := entries.push {entry with level := "bytes", reason}
      continue
    let bytes := match snap.get? entry.source with
      | some (.source s) => s.bytes.toByteArray
      | _ => f.bytes.toByteArray
    let digest := Hash.sha256HexBA bytes
    if entry.level == "meaning" then
      if let some (.ok rendered) := compiler.writer working path digest then
        if rendered == bytes then
          entries := entries.push entry
          continue
    let result ← compiler.read inputs path bytes
    let checked : Except String (SourceElaboration × Snapshot × Array (ObjId × SemObject)) := result.bind fun r => do
      let mut next := working
      let mut delta := #[]
      for (id,obj) in r.objects do
        if let some old := next.get? id then
          unless old == obj do throw s!"conflicting stored object {id}"
        else
          next := ⟨next.map.insert id obj⟩
          delta := delta.push (id,obj)
      let some rendered := compiler.writer next path digest | throw "compiler model has no writer"
      unless (← rendered) == bytes do throw "compiler writer differs from Git"
      return (r, next, delta)
    match checked with
    | .ok (r, next, delta) =>
      working := next
      added := added ++ delta
      entries := entries.push {entry with level := r.level.name, reason := r.reason}
    | .error reason =>
      entries := entries.push {entry with level := "bytes", reason := s!"compiler: {reason}"}
  return (added.toList, {c with entries := entries.toList})

def runH (cs : List Claimer) (formats : List SourceFormat) (es : List SourceElaborator) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  match param? p "root" with
  | none => pure (errOf eParams "ingest.run: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
      let t ← resolve (System.FilePath.mk root) (strParam p "rev" "HEAD") (strParam p "path" "")
      let snap := (headSnapshot sv).getD Snapshot.empty
      let stored : ObjId → Bool := fun i => (snap.get? i).isSome
      let censusDone := stored (censusId t.repo t.key)
      let files ← readTree t (fun f => !censusDone && !stored (sourceId t.repo f.mode f.gitBlob f.path))
      let cid := censusId t.repo t.key
      let mut objs := newObjects stored t.repo t.key cs files
      let mut replace := false
      unless formats.isEmpty && es.isEmpty do
        let initial := match snap.get? cid with
          | some (.census c) => c
          | _ => censusOf t.repo t.key cs files
        let (syntaxModels, syntaxCensus) := formatObjects formats snap t files initial
        let (models, census) ← elaborateSources es snap t files syntaxModels syntaxCensus
        if census != initial then
          replace := censusDone
          objs := (objs.filter (·.1 != cid)) ++ models ++ [(cid, .census census)]
        else
          objs := objs ++ models
      let (reused, fresh, census) := counts stored t files
      let base : List (String × J) :=
        [("repo", .str t.repo), ("gitCommit", .str t.commit), ("files", .num files.length),
         ("written", .num objs.length), ("reused", .num reused), ("newSources", .num fresh),
         ("census", .str (censusId t.repo t.key)), ("censusStored", .bool census)]
      if objs.isEmpty then pure (.obj (base ++ [("commit", .str t.key)]))
      else
        let ops := objs.map fun (id, o) => J.obj [("put", .arr [.str id, encObject o])]
        let commit := J.obj ([("ops", .arr ops), ("author", .str "noema-ingest"),
          ("message", .str s!"ingest {t.repo} at {t.key}")] ++
          (if replace then [("authorizedChanges", .arr [.str cid])] else []))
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

def writeSource (writers : List SourceWriter) (snap : Snapshot) (path sha : String) :
    Option (Except String ByteArray) :=
  writers.findSome? fun write => write snap path sha

def verifyH (writers : List SourceWriter) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  match param? p "root" with
  | none => pure (errOf eParams "ingest.verify: 'root' (a repository directory) is required")
  | some root =>
    ioErr do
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
        let mut exact : Std.HashSet String := {}
        for f in files do
          match get (sourceId t.repo f.mode f.gitBlob f.path) with
          | some (.source s) =>
            if s.bytes != f.bytes then problems := problems ++ [s!"'{f.path}': stored bytes differ from the repository"]
            match writeSource writers snap f.path s.sha256 with
            | some (.ok printed) =>
              if printed.toList == f.bytes then exact := exact.insert f.path
              else problems := problems ++ [s!"'{f.path}': writer output differs from the Git blob"]
            | some (.error e) => problems := problems ++ [s!"'{f.path}': {e}"]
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
        let requiredEntries := measured.filter fun e => !exempt.any (fun dir => (base ++ e.path).startsWith dir)
        let unmet := requiredEntries.filter fun e =>
          !(levels.idxOf? e.level).any (· ≥ required) || (requested == "meaning" && !exact.contains e.path)
        pure (.obj [("commit", .str t.key), ("files", .num files.length), ("depth", .str requested),
          ("requiredFiles", .num requiredEntries.length),
          ("levels", .obj (levels.map fun l => (l, .num (requiredEntries.filter (·.level == l)).length))),
          ("exactWrites", .num (requiredEntries.filter fun e => exact.contains e.path).length),
          ("ok", .bool (problems.isEmpty && unmet.isEmpty)),
          ("belowDepth", .arr (unmet.map fun e => .obj [("path", .str (base ++ e.path)), ("level", .str e.level),
            ("exactWrite", .bool (exact.contains e.path)), ("reason", .str e.reason)])), ("problems", .arr (problems.map .str))])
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

def checkoutH (writers : List SourceWriter) (sv : Server) (p : J) : IO (Except (Int × String × J) J) := do
  let snap := (headSnapshot sv).getD Snapshot.empty
  match param? p "commit", param? p "dir" with
  | some k, some dir =>
    match (censuses snap).filter (fun c => c.commit == k || c.commit.startsWith (k ++ ":") || c.commit.startsWith k) with
    | [c] =>
      ioErr do
        let only := p.get? "writersOnly" matches some (.bool true)
        let rendered ← c.entries.mapM fun entry => do
          let path := entry.path
          unless safePath path do throw (IO.userError s!"unsafe checkout path: {path}")
          let some (.source s) := snap.get? entry.source | throw (IO.userError s!"{path}: missing source")
          unless s.path == path do throw (IO.userError s!"{path}: source is for {s.path}")
          match writeSource writers snap path s.sha256 with
          | some (.ok printed) =>
            if Hash.sha256HexBA printed != s.sha256 then throw (IO.userError s!"{path}: writer output has the wrong digest")
            return (path, s.mode, printed.toList)
          | some (.error why) => throw (IO.userError s!"{path}: {why}")
          | none =>
            if only then throw (IO.userError s!"{path}: missing exact source writer")
            return (path, s.mode, s.bytes)
        writeCheckout (System.FilePath.mk dir) rendered
        pure (.obj [("commit", .str c.commit), ("dir", .str dir), ("files", .num rendered.length)])
    | [] => pure (errOf eNotFound s!"no census for commit '{k}': ingest it first")
    | _ => pure (errOf eParams s!"commit '{k}' names more than one census")
  | _, _ => pure (errOf eParams "checkout.print: 'commit' and 'dir' are required")

def methods (cs : List Claimer) (extraWriters : List SourceWriter := []) (formats : List SourceFormat := [])
    (es : List SourceElaborator := []) : List ShellMethod :=
  let writers := es.map (·.writer) ++ extraWriters ++ formats.map SourceFormat.writer
  [
  ("ingest.plan", "Plan an ingest of a repository tree without writing: files, sources already stored and new, whether the census is stored. Params: root, rev (default HEAD), path (subtree).",
    fun sv p => planH sv p),
  ("ingest.run", "Ingest a repository tree at a commit: every file becomes a source object (exact bytes, provenance, SHA-256), each file is claimed by a plugin or stays bytes, not understood, and the census is stored. Re-ingesting writes nothing new. Params: root, rev, path.",
    fun sv p => runH cs formats es sv p),
  ("ingest.status", "The census of a commit (levels and reasons, every entry) or, without 'commit', the censuses of the store. Params: commit (optional).",
    fun sv p => statusH sv p),
  ("ingest.verify", "Check the census, modes, blobs and stored bytes against the repository. Params: root, rev, path, depth (bytes, syntax, semantics, meaning), allowShallow (directories exempt from the depth check).",
    fun sv p => verifyH writers sv p),
  ("checkout.print", "Print a stored commit to an absent or empty directory. Set writersOnly to require every file to be reconstructed by its writer. Params: commit, dir, writersOnly.",
    fun sv p => checkoutH writers sv p)]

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
      if (!f.allowShallow.isEmpty || f.depth.isSome) && (!f.verify || f.plan) then
        IO.eprintln "Use --verify with --depth or --allow-shallow to check stored coverage."
        return 2
      let base : List (String × J) := [("root", .str root)] ++
        (match f.rev with | some r => [("rev", .str r)] | none => []) ++
        (match f.path with | some r => [("path", .str r)] | none => []) ++
        (match f.depth with | some r => [("depth", .str r)] | none => []) ++
        (if f.allowShallow.isEmpty then [] else [("allowShallow", .arr (f.allowShallow.map .str))])
      let m := if f.plan then "ingest.plan" else if f.verify then "ingest.verify" else "ingest.run"
      cliCall h sv m (.obj base) f.json
    | _ => do IO.eprintln "usage: noema ingest <root> [--rev R] [--path P] [--plan | --verify [--depth LEVEL] [--allow-shallow DIR]...] [--json]"; pure 2

/-- `noema checkout <rev> <dir>`. -/
def cliCheckout (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  let only := args.contains "--writers-only"
  match parseFlags (args.filter (· != "--writers-only")) {} with
  | .error e => do IO.eprintln s!"noema checkout: {e}"; pure 2
  | .ok f =>
    match f.positional with
    | [rev, dir] => cliCall h sv "checkout.print" (.obj [("commit", .str rev), ("dir", .str dir),
        ("writersOnly", .bool only)]) f.json
    | _ => do IO.eprintln "usage: noema checkout <rev> <dir> [--writers-only] [--json]"; pure 2

/-- `noema census [--commit C] [--json]`. -/
def cliCensus (h : Rpc.Hooks) (sv : Server) (args : List String) : IO UInt32 := do
  match parseFlags args {} with
  | .error e => do IO.eprintln s!"noema census: {e}"; pure 2
  | .ok f =>
    let params : J := match f.commit with | some c => .obj [("commit", .str c)] | none => .obj []
    cliCall h sv "ingest.status" params f.json

end NoemaShell.Repo

import Noema.Ingest.PluginContract
import Noema.Graph.Hash
/-!
# Ingest of a repository tree: source objects, censuses, checkout (WG-6539)

The pure part of `noema ingest`. The shell (`NoemaShell.Repo`) reads git and hands the files of one tree
in as `FileIn`; this module decides object identities, levels and reasons, which objects a commit's ingest
writes, what a checkout prints and what verification compares. It performs no I/O.

Identity. A source object is named by repository, git mode, git blob id and path, not by its commit, so an
unchanged file is the same object, with the same content, at every commit and is never written twice. The
census of `noema ingest` names a tree, not a commit, and is named by its own content (`Noema.Ingest.Steps`,
WG-7042); only the ingest's root names the commit. `censusId` is the commit-named census of the separate
layer-1 pipeline (`noema-syntax commit`), until that pipeline becomes a step of `noema ingest`.
-/
namespace Noema.Ingest

/-- A file of a tree as the shell read it: path, git mode, git blob id (SHA-1 hex) and exact bytes. -/
structure FileIn where
  path : String
  mode : String
  gitBlob : String
  bytes : List UInt8

/-- The identity of a source object (see the module comment). -/
def sourceId (repo mode gitBlob path : String) : ObjId :=
  s!"source:{repo}:{mode}:{gitBlob}:{path}"

/-- The commit-named census of the separate layer-1 pipeline (`noema-syntax commit`). -/
def censusId (repo commit : String) : ObjId :=
  s!"census:{repo}:{commit}"

/-- A file's level and reason: bytes not understood unless a plugin claims it. A claimed file is still
bytes until its plugin exports a syntax tree (WG-6475). -/
def levelOf (cs : List Claimer) (path : String) : Level × String :=
  match classify cs path with
  | none => (.bytes, "bytes, not understood")
  | some c => (.bytes, s!"claimed by {c.name}; no syntax export yet (WG-6475)")

/-- The source object of a file. -/
def sourceOf (repo : String) (f : FileIn) : SourceDecl :=
  { repo, path := f.path, mode := f.mode, gitBlob := f.gitBlob,
    sha256 := Hash.sha256Hex f.bytes, bytes := f.bytes }

/-- The census of a tree before any step: one entry per file, in the order given (git's tree order), at the level
its claimer gives it. `tree` is the tree's key. -/
def censusOf (repo tree : String) (cs : List Claimer) (files : List FileIn) : CensusDecl :=
  { repo, tree, entries := files.map fun f =>
      let (lvl, why) := levelOf cs f.path
      { path := f.path, source := sourceId repo f.mode f.gitBlob f.path, level := lvl.name, reason := why } }

/-- The source object identities of a tree, from the tree listing alone (no bytes needed). -/
def sourceIds (repo : String) (files : List FileIn) : List ObjId :=
  files.map fun f => sourceId repo f.mode f.gitBlob f.path

/-- Writer provenance deliberately has no source payload. Only the projection
stage opens a source object. The renderer needs neither it nor a store handle. -/
structure WriterSubject where
  path : String
  mode : String
  blob : String
  sha : String

def writerSubject (snap : Snapshot) (repo : String) (e : CensusEntry) : Except String WriterSubject := do
  let some (.source s) := snap.get? e.source | throw s!"{e.path}: missing source"
  unless s.repo == repo && s.path == e.path && e.source == sourceId repo s.mode s.gitBlob e.path do
    throw s!"{e.path}: wrong source provenance"
  return ⟨e.path, s.mode, s.gitBlob, s.sha256⟩

abbrev WriterFn := Snapshot → String → String → Option (Except String ByteArray)

/-- A post-ingest writer has no ingest step. Its registration declares the
keys it needs from path and digest alone. An empty list means inapplicable. -/
structure IndependentWriter where
  name : String
  inputs : String → String → List ObjId
  write : WriterFn

inductive WriterSpec where
  | step (name : String) (write : WriterFn)
  | independent (writer : IndependentWriter)

/-- A path a checkout may write: relative, no empty, `.` or `..` component, no drive or backslash. -/
def safePath (p : String) : Bool :=
  !p.isEmpty && !p.startsWith "/" && !p.contains '\\' && !p.contains ':' &&
    (p.splitOn "/").all fun c => !c.isEmpty && c != "." && c != ".."

/-- The files a checkout prints: each census entry's path, git mode and exact bytes from its source object. -/
def checkoutFiles (get : ObjId → Option SemObject) (c : CensusDecl) :
    Except String (List (String × String × List UInt8)) :=
  c.entries.mapM fun e =>
    if !safePath e.path then .error s!"census entry '{e.path}' is not a safe relative path"
    else match get e.source with
      | some (.source s) =>
        if s.path == e.path then .ok (e.path, s.mode, s.bytes)
        else .error s!"census entry '{e.path}' names source '{e.source}' of path '{s.path}'"
      | _ => .error s!"census entry '{e.path}': source '{e.source}' is not stored"

/-- What verification finds wrong with a stored census, without git: each entry's source is present, names
its path and holds bytes whose SHA-256 is the recorded one. An empty list means the store is consistent. -/
def verifyStored (get : ObjId → Option SemObject) (c : CensusDecl) : List String :=
  c.entries.filterMap fun e =>
    match get e.source with
    | some (.source s) =>
      if s.path != e.path then some s!"'{e.path}': source names path '{s.path}'"
      else if Hash.sha256Hex s.bytes != s.sha256 then some s!"'{e.path}': stored bytes do not hash to the recorded SHA-256"
      else none
    | _ => some s!"'{e.path}': source '{e.source}' is not stored"

/-- Count one more occurrence of `k` in an association list, keeping first-seen order. -/
def bumpCount (k : String) : List (String × Nat) → List (String × Nat)
  | [] => [(k, 1)]
  | (k', n) :: rest => if k == k' then (k', n + 1) :: rest else (k', n) :: bumpCount k rest

/-- The level counts and reason counts of a census, for `ingest.status` and `noema census`. -/
def tally (c : CensusDecl) : List (String × Nat) × List (String × Nat) :=
  (c.entries.foldl (fun acc e => bumpCount e.level acc) [],
   c.entries.foldl (fun acc e => bumpCount e.reason acc) [])

end Noema.Ingest

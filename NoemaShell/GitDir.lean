import Noema.Git.Repo
/-!
# Reading a `.git` directory (WG-6554)

The only I/O of the git reader.  It opens files under one repository's git directory, read only, and nothing
else: no child process, no write.  `openRepo` finds the git directory (a `.git` directory, or a `.git` file naming
one, as a linked worktree has, with its `commondir`), loads each pack that has both its `.idx` and `.pack`, and
returns the `Noema.Git.Source` whose questions are answered from those files.  The authority this needs is read
access to the git directory (and, for a linked worktree, to its common directory).
-/
namespace NoemaShell.GitDir
open Noema.Git

/-- The bytes of a file, or `none` if it does not exist (a directory is not a file). -/
def readIfFile (p : System.FilePath) : IO (Option ByteArray) := do
  try
    if (← p.pathExists) && !(← p.isDir) then pure (some (← IO.FS.readBinFile p)) else pure none
  catch e =>
    -- A loose file or obsolete pack can disappear between the stat and open.
    match e with
    | .noFileOrDirectory .. => pure none
    | _ => throw e

def text (p : System.FilePath) : IO (Option String) := do
  match ← readIfFile p with
  | none => pure none
  | some b => pure ((String.fromUTF8? b).map fun s => s.trimAscii.toString)

/-- The git directory of `root` and the common directory holding objects and refs. -/
def locate (root : System.FilePath) : IO (System.FilePath × System.FilePath) := do
  let dotgit := root / ".git"
  if !(← dotgit.pathExists) then
    -- `root` may itself be a bare repository or a git directory
    if (← (root / "objects").pathExists) && (← (root / "HEAD").pathExists) then return (root, root)
    throw (IO.userError s!"{root}: no .git directory")
  if ← dotgit.isDir then return (dotgit, dotgit)
  let some t ← text dotgit | throw (IO.userError s!"{dotgit}: unreadable")
  let some d := if t.startsWith "gitdir:" then some (t.drop 7).trimAscii.toString else none
    | throw (IO.userError s!"{dotgit}: not a gitdir file")
  let gd : System.FilePath := if (System.FilePath.mk d).isAbsolute then System.FilePath.mk d else root / d
  match ← text (gd / "commondir") with
  | some c =>
    let cd : System.FilePath := if (System.FilePath.mk c).isAbsolute then System.FilePath.mk c else gd / c
    pure (gd, cd)
  | none => pure (gd, gd)

/-- Load every pack of the common directory that has both files. -/
def loadPacks (common : System.FilePath) : IO (Array Pack) := do
  let dir := common / "objects" / "pack"
  if !(← dir.pathExists) then return #[]
  let names := (← dir.readDir).map (·.fileName) |>.filter (·.endsWith ".idx")
  let names := names.qsort (· < ·)
  let mut packs : Array Pack := #[]
  for n in names do
    let stem := (n.dropEnd 4).toString
    let some idx ← readIfFile (dir / n) | continue
    let some data ← readIfFile (dir / (stem ++ ".pack")) | continue
    match Pack.ofBytes stem idx data with
    | .ok p => packs := packs.push p
    | .error e => throw (IO.userError e)
  pure packs

/-- Open the repository at `root` for reading. -/
def openRepo (root : System.FilePath) : IO (Source IO) := do
  let (gd, common) ← locate root
  if ← (common / "objects" / "info" / "alternates").pathExists then
    throw (IO.userError s!"{root}: refused, the repository uses alternate object stores")
  let packs ← loadPacks common
  let initial : Source IO := {
    packs
    readLoose := fun id => readIfFile (common / "objects" / (id.take 2).toString / (id.drop 2).toString)
    readRef := fun n => readIfFile ((if n == "HEAD" then gd else common) / n)
    packedRefs := readIfFile (common / "packed-refs") }
  -- Reuse a published pack for later migrated objects. The original source
  -- and its cache retain their own immutable ordering throughout the read.
  let latest ← IO.mkRef initial
  return { initial with refreshPacks := some fun id => do
    let current ← latest.get
    if (findPacked current id).isSome then return current.packs
    let found ← loadPacks common
    latest.set { initial with packs := found }
    return found }

/-- Run a read of the repository from a fresh cache. -/
def run {α : Type} (x : R IO α) : IO α := do
  match ← ((x.run {}).run) with
  | .ok (a, _) => pure a
  | .error e => throw (IO.userError e)

/-- Run a read of the repository with a cache kept across reads (one ingest's blob reads share delta bases, so a
chain is inflated once per run rather than once per object). -/
def runIn {α : Type} (cache : IO.Ref Cache) (x : R IO α) : IO α := do
  match ← ((x.run (← cache.get)).run) with
  | .ok (a, c) => cache.set c; pure a
  | .error e => throw (IO.userError e)

end NoemaShell.GitDir

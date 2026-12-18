import Noema.Api.Json
import NoemaShell.GitDir
/-!
# Incremental ingest equals full ingest, on a fixture repository (WG-7042)

`docs/design/incremental-ingest.md`, "The equivalence statement". A git fixture with two commits `C0` and `C1` whose
difference covers an edited file, a new file, a deleted file, a moved file, a case-only rename, a non-ASCII path, an
unchanged file whose step is reused, and a new file that a step had probed and not found (the configuration oracle's
walk of `corpus/`). Then, with `noema` on fresh stores:

* A, the full ingest of `C1`, holds nothing its head does not reach;
* B, the full ingest of `C0` then `C1`, reaches from its head exactly A's objects (id and content id, no exceptions),
  and holds nothing its roots do not reach;
* the incremental run reran only the steps whose reads changed;
* a third commit with the same tree as `C1` gives a store identical to A (equal trees, equal snapshot).

Each claim is checked once here. Two repeated-ingest claims of the same statement (ingesting `C1` again writes nothing;
moving the head back to `C0` and forward gives the same closure) and the kill and toolchain variants are checked by
`scripts/check-incremental-ingest.py`, the coordinator check, which runs them on the first pair.

Runs from the project root after `lake build noemaingesttest noemacli`; git makes the fixture.
-/
namespace NoemaTests.IngestTest

/-- `noema`, built next to this test. -/
def dist : IO String := do pure ((← IO.appDir) / "noema.exe").toString

/-- `PATH` with the Lean toolchain's `bin` first: the Lean index exporter `noema` starts finds the toolchain there, as under `lake env`. -/
def toolchainPath : IO String := do
  let r ← IO.Process.output { cmd := "lean", args := #["--print-prefix"] }
  unless r.exitCode == 0 do throw (IO.userError s!"lean --print-prefix: {r.stderr}")
  let bin := (System.FilePath.mk r.stdout.trimAscii.toString) / "bin"
  pure (bin.toString ++ System.SearchPath.separator.toString ++ ((← IO.getEnv "PATH").getD ""))

def run (cmd : String) (args : Array String) (cwd : Option System.FilePath := none)
    (env : Array (String × Option String) := #[]) : IO String := do
  let r ← IO.Process.output { cmd, args, cwd, env }
  unless r.exitCode == 0 do
    throw (IO.userError s!"{cmd} {args}: exit {r.exitCode}: {r.stderr}")
  pure r.stdout

def git (repo : System.FilePath) (args : Array String) : IO String :=
  run "git" (#["-c", "user.name=fixture", "-c", "user.email=fixture@example.invalid", "-c", "core.autocrlf=false",
    "-c", "core.ignorecase=false", "-c", "commit.gpgsign=false", "-c", "maintenance.auto=false",
    "-c", "gc.auto=0"] ++ args) (some repo)

def write (repo : System.FilePath) (path : String) (text : String) : IO Unit := do
  let f := repo / path
  if let some d := f.parent then IO.FS.createDirAll d
  IO.FS.writeFile f text

/-- The last JSON line of an ingest's output. -/
def ingest (path : String) (db repo : System.FilePath) (rev : String) : IO Noema.Json.J := do
  let out ← run (← dist) #["--db", db.toString, "ingest", repo.toString, "--rev", rev]
    (env := #[("PATH", some path)])
  let line := ((out.splitOn "\n").filter (·.startsWith "{")).getLastD "{}"
  IO.ofExcept (Noema.Json.parse line)

/-- The listings `whats` of one store, from one load: one list of lines per listing (as the coordinator check reads them). -/
def idsMany (path : String) (db : System.FilePath) (whats : List String) : IO (List (List String)) := do
  let arg := String.intercalate "," whats ++ (if whats.length == 1 then "," else "")
  let out ← run (← dist) #["--db", db.toString, "ingest", "--ids", arg] (env := #[("PATH", some path)])
  let lines := (out.splitOn "\n").filter (· != "")
  pure <| whats.map fun w => lines.filterMap fun ln =>
    match ln.splitOn "\t" with
    | k :: rest => if k == w then some (String.intercalate "\t" rest) else none
    | [] => none

def num (j : Noema.Json.J) (k : String) : Nat :=
  match j.get? k with
  | some (.num n) => n.toNat
  | _ => 1000000

def check (failures : IO.Ref (Array String)) (name : String) (ok : Bool) : IO Unit := do
  IO.println s!"{if ok then "ok  " else "FAIL"} {name}"
  unless ok do failures.modify (·.push name)

open Noema.Git NoemaShell

/-- Publish only the named objects. Leave a writable copy of the index for the corruption control. -/
private def publish (repo : System.FilePath) (ids : List String) : IO System.FilePath := do
  let r ← IO.Process.output {
    cmd := "git", cwd := some repo
    args := #["pack-objects", "-q", "--index-version=2", "--threads=1", "--window=10", "--depth=10", ".git/staged"]}
    (some (String.join (ids.map (· ++ "\n"))))
  unless r.exitCode == 0 do throw (IO.userError r.stderr)
  let suffix := r.stdout.trimAscii.toString
  let dir := repo / ".git" / "objects" / "pack"
  for ext in [".pack", ".idx"] do
    let bytes ← IO.FS.readBinFile (repo / ".git" / ("staged-" ++ suffix ++ ext))
    IO.FS.writeBinFile (dir / ("pack-" ++ suffix ++ ext)) bytes
  discard <| git repo #["prune-packed"]
  return dir / ("pack-" ++ suffix)

/-- Deterministic loose-to-packed transition after enumeration (WG-7178). The replacement pack
reuses (pack 0, offset 12) for an unrelated delta base. Keep the old index without its pack. -/
private def packTransition (failures : IO.Ref (Array String)) (repo linked : System.FilePath) : IO Unit := do
  let old := "k\tv\nunchanged\t1\n".toUTF8
  let oldId := objectName .blob old
  let common := String.join ((List.range 256).map fun i => s!"line {i} for a shared delta base\n")
  let a := (common ++ "first\n").toUTF8
  let b := (common ++ "second\n").toUTF8
  let aId := objectName .blob a
  let bId := objectName .blob b
  IO.FS.writeBinFile (repo / "left") a
  IO.FS.writeBinFile (repo / "right") b
  discard <| git repo #["add", "left", "right"]
  discard <| git repo #["commit", "-qm", "pack transition"]
  discard <| git repo #["worktree", "add", "--detach", "--no-checkout", linked.toString, "HEAD"]
  let first ← publish repo [oldId]
  let readers ← [repo, linked].mapM fun root => do
    let src ← GitDir.openRepo root
    let cache ← IO.mkRef ({} : Cache)
    let entries ← GitDir.runIn cache do listCommit src (← resolveCommit src "HEAD") ""
    unless entries.any (fun e => e.path == "left" && e.id == aId) &&
        entries.any (fun e => e.path == "right" && e.id == bId) &&
        findPacked src oldId == some (0, 12) && (findPacked src aId).isNone do
      throw (IO.userError "unexpected initial pack or tree")
    discard <| GitDir.runIn cache (readObj src chainFuel oldId)
    return (src, cache)
  let control ← GitDir.openRepo repo
  let bad ← GitDir.openRepo linked
  let second ← publish repo [aId, bId]
  IO.FS.removeFile (first.addExtension "pack")
  unless (← control.readLoose aId).isNone && (← control.readLoose bId).isNone do
    throw (IO.userError "Git did not prune the newly packed loose files")
  let #[p] ← GitDir.loadPacks (repo / ".git") | throw (IO.userError "unexpected replacement packs")
  let delta := fun (id : String) => match (unhex? id).bind p.find? with
    | some off => match p.entryAt off with
      | .ok (.refDelta ..) | .ok (.ofsDelta ..) => true
      | _ => false
    | none => false
  check failures "replacement pack exercises delta resolution" (delta aId || delta bId)
  for (src, cache) in readers do
    for (id, bytes) in [(aId, a), (oldId, old), (bId, b), (oldId, old)] do
      let obj ← GitDir.runIn cache (readObj src chainFuel id)
      check failures s!"interleaved Git read {id}" (obj.kind == .blob && obj.content == bytes)
  let absent := objectName .blob "absent".toUTF8
  let missing ← ((readObj control chainFuel absent).run {}).run
  check failures "genuinely missing Git object" (match missing with
    | .error e => e == s!"object {absent}: not found"
    | _ => false)
  -- Redirect a valid index entry to a different object. Both payloads inflate
  -- correctly, so this fails only if the refreshed result is checked by name.
  let idx := second.addExtension "idx"
  let raw ← IO.FS.readBinFile idx
  let j := if beNat raw (Pack.off32At 2 0) 4 == 12 then 1 else 0
  let i := Pack.off32At 2 j
  IO.FS.writeBinFile idx (raw.extract 0 i ++ ByteArray.mk #[0,0,0,12] ++ raw.extract (i+4) raw.size)
  let victim := hexOf (raw.extract (Pack.shaAt j) (Pack.shaAt (j+1)))
  let rejected ← ((readObj bad chainFuel victim).run {}).run
  check failures "corrupt published pack refused by object name" (match rejected with
    | .error e => e.contains victim && e.contains "content hashes to"
    | _ => false)

def main : IO UInt32 := do
  let tmp ← IO.FS.createTempDir
  let failures ← IO.mkRef #[]
  try
    let repo := tmp / "fixture"
    IO.FS.createDirAll repo
    discard <| git repo #["init", "-q", "-b", "main"]
    write repo "keep.tsv" "k\tv\nunchanged\t1\n"
    write repo "a.tsv" "k\tv\n1\t2\n"
    write repo "Foo.txt" "case\n"
    write repo "gone.txt" "deleted at C1\n"
    write repo "moved/m.txt" "moved at C1\n"
    write repo "plugins/data/oracle/expected/json/x.txt" "expectation\n"
    discard <| git repo #["add", "-A"]
    discard <| git repo #["commit", "-qm", "C0"]
    let c0 := (← git repo #["rev-parse", "HEAD"]).trimAscii.toString
    write repo "a.tsv" "k\tv\n1\t3\n"
    write repo "c.tsv" "new\ttable\n"
    discard <| git repo #["rm", "-q", "gone.txt"]
    IO.FS.createDirAll (repo / "other")
    discard <| git repo #["mv", "moved/m.txt", "other/m.txt"]
    -- a case-only rename, in two moves so a case-insensitive file system allows it
    discard <| git repo #["mv", "Foo.txt", "foo.tmp"]
    discard <| git repo #["mv", "foo.tmp", "foo.txt"]
    write repo "é.txt" "non-ASCII path\n"
    write repo "corpus/x" "{\"a\": 1}\n"
    discard <| git repo #["add", "-A"]
    discard <| git repo #["commit", "-qm", "C1"]
    let c1 := (← git repo #["rev-parse", "HEAD"]).trimAscii.toString
    discard <| git repo #["commit", "-q", "--allow-empty", "-m", "C2, the tree of C1"]
    let c2 := (← git repo #["rev-parse", "HEAD"]).trimAscii.toString
    -- Keep the Git fixture read-only until all ingest tasks finish. Each independent database gets a
    -- task, with a fresh CLI process for each ingest and listing. B alone
    -- needs a prior revision. Join all tasks before checking results so a
    -- failed command cannot race another task's temporary directory cleanup.
    let path ← toolchainPath
    let build := fun (db root : System.FilePath) (rev : String) (whats : List String)
        (prev : Option String) => IO.asTask (do
      if let some base := prev then discard <| ingest path db root base
      let result ← ingest path db root rev
      pure (result, ← idsMany path db whats)) Task.Priority.dedicated
    let b ← build (tmp / "b.db") repo c1 ["closure", "all", "roots"] (some c0)
    let a ← build (tmp / "a.db") repo c1 ["all", "closure"] none
    let d ← build (tmp / "d.db") repo c2 ["all"] none
    let e ← build (tmp / "e.db") (repo / "other") c1 ["all"] none
    let ra ← IO.wait a
    let rb ← IO.wait b
    let rd ← IO.wait d
    let re ← IO.wait e
    let (full, [allA, cloA]) ← IO.ofExcept ra | throw (IO.userError "listings of A")
    let (incr, [cloB, allB, rootsB]) ← IO.ofExcept rb | throw (IO.userError "listings of B")
    let (_, [allD]) ← IO.ofExcept rd | throw (IO.userError "listing of D")
    let (_, [allE]) ← IO.ofExcept re | throw (IO.userError "listing of E")
    check failures "full: A holds nothing its head does not reach" (allA == cloA)
    check failures "incremental: B's head closure equals A, id and content id" (cloB == allA)
    check failures "history kept: B holds nothing its roots do not reach" (allB == rootsB)
    check failures s!"incremental reran only changed steps (full ran {num full "stepsRun"}; incremental ran {num incr "stepsRun"}, reused {num incr "stepsReused"})"
      -- The unchanged table and the expectation's text are reused. The oracle
      -- itself depends on the changed corpus. Three text paths changed identity.
      (num incr "stepsReused" == 2 && num incr "stepsRun" == 6)
    check failures "equal trees give an identical store" (allD == allA)
    check failures "the census lists the case-only rename and the non-ASCII path"
      ((allA.any (·.endsWith ":foo.txt")) && (allA.any (·.endsWith ":é.txt")) && !(allA.any (·.endsWith ":Foo.txt")))
    -- a project inside the repository (WG-7063): ingested by its directory, named and rooted as its own repository
    check failures "a project directory inside a repository is ingested as a subtree named for the project"
      (allE.any (·.contains "source:other:") && allE.any (·.endsWith ":m.txt") && !(allE.any (·.endsWith ":other/m.txt")))
    packTransition failures repo (tmp / "linked")
  catch e =>
    failures.modify (·.push e.toString)
    IO.eprintln s!"FAIL {e}"
  IO.FS.removeDirAll tmp
  let f ← failures.get
  IO.println (if f.isEmpty then "ingest equivalence: all passed" else s!"ingest equivalence: {f.size} failed")
  pure (if f.isEmpty then 0 else 1)

end NoemaTests.IngestTest

def main : IO UInt32 := NoemaTests.IngestTest.main

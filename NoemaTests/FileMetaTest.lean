import Noema
import NoemaTests.SandboxBatch
import NoemaTests.PinnedGcc
/-!
# `noema-filemeta-test`: `host.file.meta` and `host.file.list` (WG-6519)

Owner decision (2026-12-07): the native file family gains the metadata and the listing of a native path, scoped by
`--allow-read` like a read, each answering a `FileOut` so that a failure is a value.  This test compiles the C runtime
(`noema_rt.c`, `noema_win.c`, `noema_fx_file.c`) with the pinned gcc together with a driver
(`NoemaTests/c/filemeta_driver.c`) that performs one request as a program does, and runs it in the sandbox (8 GB
memory cap, 10 minute wall limit; the operating system lets it read the whole fixture, so every refusal seen is the
runtime's).

The fixture (a fresh directory under `out/filemeta`) is an `allowed` directory, the only `--allow-read` root, and an
`outside` directory beside it:

    allowed/a.txt  allowed/empty.bin  allowed/Zeta.txt  allowed/é.txt  allowed/sub/c.txt
    allowed/esc   -> outside            (a junction: it leads out of the grant)
    allowed/inner -> allowed/sub        (a junction that stays inside)
    outside/secret.txt

Checks against the operating system (Lean's `IO.FS`): the kind (file, directory, link) and the length of each file,
and the sorted listing of each directory; a missing path and a listing of a file fail with the system's code.
Negative checks: a path outside the grant is denied before anything is opened (exit 12); a link that leads out of the
grant is refused when followed (status 1, EACCES) by meta and by list, and described as a link when not followed.

Usage: `noema-filemeta-test`.
-/
open Noema NoemaShell

namespace NoemaTests.FileMetaTest

def batchMemory : Nat := 8000000000
def batchMs : Nat := 600000

def hex (b : ByteArray) : String :=
  String.join (b.toList.map fun x =>
    let d := "0123456789abcdef".toList
    String.ofList [d[x.toNat / 16]!, d[x.toNat % 16]!])

def u64le (n : Nat) : ByteArray := ⟨(List.range 8).map (fun i => (n / 2 ^ (8 * i) % 256).toUInt8) |>.toArray⟩

/-- meta's data for a kind and a length. -/
def metaData (kind : Nat) (len : Nat) : String := hex (ByteArray.mk #[kind.toUInt8] ++ u64le len)

/-- list's data: the names, sorted bytewise, each followed by LF. -/
def listData (names : List String) : String :=
  let sorted := names.toArray.qsort (fun a b => decide (a.toUTF8.toList < b.toUTF8.toList)) |>.toList
  hex (String.join (sorted.map (· ++ "\n"))).toUTF8

def kindOf (t : IO.FS.FileType) : Nat :=
  match t with
  | .dir => 1
  | .symlink => 2
  | _ => 0

def cap (s : String) : String := String.ofList (s.toList.take 400)

end NoemaTests.FileMetaTest

open NoemaTests.FileMetaTest in
def main (args : List String) : IO UInt32 := do
  let repo ← IO.currentDir
  let tool := "tool.filemeta"
  let snap ← match ← NoemaTests.PinnedGcc.driverSnapshot repo [(tool, [])] with
    | .ok s => pure s
    | .error e => do IO.println s!"FAIL gcc: {e}"; return 1
  let rd (p : String) := IO.FS.readFile (repo / p)
  let src := "#define NRT_LIBRARY 1\n" ++ (← rd "codegen/runtime/noema_rt.c") ++ "\n" ++
    (← rd "codegen/runtime/noema_win.c") ++ "\n" ++ (← rd "codegen/runtime/noema_fx_file.c") ++ "\n" ++
    (← rd "NoemaTests/c/filemeta_driver.c")
  let bytes ← match ← NoemaTests.PinnedGcc.compileC repo snap tool src (cache := some (repo / "out" / "cbackend-cache")) with
    | .ok b => pure b
    | .error e => do IO.println s!"FAIL compile: {e}"; return 1
  -- `--warm` (scripts/test.sh, untimed): the compile is cached, nothing runs
  if args.contains "--warm" then return 0
  -- a fresh fixture each run (never removed by the test: it holds junctions)
  let stamp ← IO.monoNanosNow
  let base := repo / "out" / "filemeta"
  IO.FS.createDirAll base
  IO.FS.writeBinFile (base / "filemeta.exe") bytes
  let exe := (← IO.FS.realPath (base / "filemeta.exe")).toString
  let rootP := base / s!"fx-{stamp}"
  IO.FS.createDirAll (rootP / "allowed" / "sub")
  IO.FS.createDirAll (rootP / "outside")
  let root ← IO.FS.realPath rootP
  let A := root / "allowed"
  let O := root / "outside"
  IO.FS.writeFile (A / "a.txt") "hello"
  IO.FS.writeFile (A / "empty.bin") ""
  IO.FS.writeFile (A / "Zeta.txt") "zz"
  IO.FS.writeFile (A / "é.txt") "accent"
  IO.FS.writeFile (A / "sub" / "c.txt") "0123456789"
  IO.FS.writeFile (O / "secret.txt") "secret"
  -- Create both junctions in one process. Pass the fixture root as data,
  -- so quoting in a checkout path cannot change the PowerShell commands.
  let setup ← IO.Process.output {
    cmd := "powershell.exe",
    env := #[("NOEMA_META_FIXTURE", some root.toString)],
    args := #["-NoProfile", "-NonInteractive", "-Command",
      "$ErrorActionPreference='Stop'; $a=Join-Path $env:NOEMA_META_FIXTURE 'allowed'; " ++
      "New-Item -ItemType Junction -Path (Join-Path $a 'esc') -Target (Join-Path $env:NOEMA_META_FIXTURE 'outside') | Out-Null; " ++
      "New-Item -ItemType Junction -Path (Join-Path $a 'inner') -Target (Join-Path $a 'sub') | Out-Null"] }
  if setup.exitCode != 0 then
    IO.println s!"FAIL junctions: {setup.stderr}"
    return 1
  let grant := ["--allow-read", A.toString]
  -- the last argument is a path: the driver takes it as the hex of its UTF-8 bytes
  let hexLast (args : List String) : List String :=
    match args.reverse with
    | p :: rest => (hex p.toUTF8 :: rest).reverse
    | [] => []
  let junctions := [(A / "esc").toString, (A / "inner").toString]
  let run (args : List String) : IO Sandbox.SandboxResult :=
    Sandbox.launch exe (hexLast args ++ grant) ""
      { memoryLimitBytes := batchMemory, cpuLimitMs := batchMs, wallTimeoutMs := batchMs,
        grants := [{ path := root.toString, data := true }] }
  let mut passed := 0
  let mut failed := 0
  let check (name : String) (r : Sandbox.SandboxResult) (want : String) (code : UInt32) : IO Bool := do
    if r.stdout.trimAscii.toString == want && r.exitCode == code && !r.timedOut then return true
    IO.println s!"FAIL {name}: want exit {code} {want.quote}"
    IO.println s!"  got exit {r.exitCode} stdout {(cap r.stdout).quote} stderr {(cap r.stderr).quote}"
    return false
  -- meta against the operating system: kind for everything, length for files
  let paths := [(A / "a.txt", true), (A / "empty.bin", true), (A / "é.txt", true), (A / "sub", true),
                      (A / "sub" / "c.txt", true), (A / "inner", true), (A / "a.txt", false), (A / "sub", false),
                      (A / "esc", false), (A / "inner", false), (A, true)]
  let results ← NoemaTests.sandboxBatch paths fun (p, follow) =>
    run ["meta", if follow then "1" else "0", p.toString]
  for ((p, follow), r) in results do
    let md ← if follow then p.metadata else p.symlinkMetadata
    -- a junction not followed is a link (a name-surrogate reparse point, as Rust's `symlink_metadata` says);
    -- Lean's `symlinkMetadata` reports it as a directory, so the two junctions are stated
    let k := if !follow && junctions.contains p.toString then 2 else kindOf md.type
    let ok ← if k == 0 then
        check s!"meta {follow} {p}" r s!"OUT 0 0 {metaData 0 md.byteSize.toNat}" 0
      else
        -- a directory's or a link's length is what the system reports: only the kind is compared
        let got := r.stdout.trimAscii.toString
        let pre := s!"OUT 0 0 {hex (ByteArray.mk #[k.toUInt8])}"
        if got.startsWith pre && got.length == pre.length + 16 && r.exitCode == 0 then pure true
        else check s!"meta {follow} {p} (kind {k})" r pre 0
    if ok then passed := passed + 1 else failed := failed + 1
  -- list against the operating system
  for d in [A, A / "sub", A / "inner"] do
    let names := (← d.readDir).toList.map (·.fileName)
    if ← check s!"list {d}" (← run ["list", d.toString]) s!"OUT 0 0 {listData names}" 0 then passed := passed + 1
    else failed := failed + 1
  -- failures are values: the system's codes (2 file not found, 3 path not found, 267 not a directory)
  for (name, args, want) in [("meta of a missing file", ["meta", "1", (A / "nope.txt").toString], "OUT 2 2 "),
      ("meta under a missing directory", ["meta", "1", (A / "nodir" / "x").toString], "OUT 2 3 "),
      ("list of a missing directory", ["list", (A / "nodir").toString], "OUT 2 2 "),
      ("list of a file", ["list", (A / "a.txt").toString], "OUT 2 267 ")] do
    if ← check name (← run args) want.trimAscii.toString 0 then passed := passed + 1 else failed := failed + 1
  -- negative: outside the grant, lexically (denied before anything is opened)
  let denied (op : String) := s!"\{\"outcome\":\"denied\",\"op\":\"{op}\",\"message\":\"authority denied: not authorized by requested, permitted and granted authority\"}"
  for (name, args, op) in [("meta outside the grant", ["meta", "1", (O / "secret.txt").toString], "host.file.meta"),
      ("meta of the grant's parent", ["meta", "1", root.toString], "host.file.meta"),
      ("list outside the grant", ["list", O.toString], "host.file.list")] do
    if ← check name (← run args) (denied op) 12 then passed := passed + 1 else failed := failed + 1
  -- negative: a link that leads out of the grant is refused when followed (EACCES = 13)
  for (name, args) in [("meta following the escaping junction", ["meta", "1", (A / "esc").toString]),
      ("meta of a file through the escaping junction", ["meta", "1", (A / "esc" / "secret.txt").toString]),
      ("list through the escaping junction", ["list", (A / "esc").toString])] do
    if ← check name (← run args) "OUT 1 13" 0 then passed := passed + 1 else failed := failed + 1
  -- without a switch nothing is granted
  let r ← Sandbox.launch exe (hexLast ["meta", "1", (A / "a.txt").toString]) ""
    { memoryLimitBytes := batchMemory, cpuLimitMs := batchMs, wallTimeoutMs := batchMs,
      grants := [{ path := root.toString, data := true }] }
  if ← check "meta without --allow-read" r (denied "host.file.meta") 12 then passed := passed + 1 else failed := failed + 1
  IO.println s!"{passed} checks passed, {failed} failed (fixture {root})"
  return if failed == 0 then 0 else 1

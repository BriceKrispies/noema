import NoemaShell.GitDir
/-!
# `noema-gitread`: the git reader as a command (WG-6554)

`noema-gitread dump <root> <rev> <path> <outdir>` reads the repository at `<root>` with the pure reader and writes,
in `<outdir>`, `ls.txt` in the format of `git ls-tree -r -z <rev>[:<path>]` and `blobs.bin` in the format of
`git cat-file --batch` for the blob entries in listing order.  `scripts/gitcheck.sh` compares both with git's own
output, git being run by the script only, never by this program.  Authority needed: read access to the git
directory, write access to `<outdir>`.
-/
open NoemaShell Noema.Git

def dump (root rev path outdir : String) : IO UInt32 := do
  let t0 ← IO.monoMsNow
  let src ← GitDir.openRepo (System.FilePath.mk root)
  let t1 ← IO.monoMsNow
  let (commit, listed, blobs) ← GitDir.run (do
    let commit ← resolveCommit src rev
    let listed ← listCommit src commit path
    let mut blobs : ByteArray := ByteArray.empty
    for e in listed do
      if e.kind == "blob" then
        let o ← readObj src chainFuel e.id
        blobs := blobs ++ s!"{e.id} blob {o.content.size}\n".toUTF8 ++ o.content ++ "\n".toUTF8
    pure (commit, listed, blobs))
  let t2 ← IO.monoMsNow
  let ls := String.join (listed.toList.map fun e => s!"{e.mode} {e.kind} {e.id}\t{e.path}\x00")
  IO.FS.createDirAll outdir
  IO.FS.writeBinFile (System.FilePath.mk outdir / "ls.txt") ls.toUTF8
  IO.FS.writeBinFile (System.FilePath.mk outdir / "blobs.bin") blobs
  IO.println s!"commit {commit} entries {listed.size} blobBytes {blobs.size} openMs {t1 - t0} readMs {t2 - t1}"
  pure 0

def main (args : List String) : IO UInt32 := do
  try
    match args with
    | ["dump", root, rev, path, outdir] => dump root rev path outdir
    | _ => IO.eprintln "usage: noema-gitread dump <root> <rev> <path> <outdir>"; pure 2
  catch e => IO.eprintln s!"noema-gitread: {e}"; pure 1

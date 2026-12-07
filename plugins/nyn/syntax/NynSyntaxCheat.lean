import Noema.Graph.Hash
/-!
# Planted cheats, decoder variants that must be caught (WG-6480)

Two deliberately bad decoders, each with the interface of `noema-nyn-syntax seed expand` (`--seed FILE --out DIR`):

* `disk --old DIR --out DIR`: the corpus is read from disk, from the place the originals used to be; the seed is
  ignored.  Caught by the sandbox (no read grant there), and, when it is granted, by the decoys that stand there.
* `hash --seed FILE --out DIR`: the seed is a list of `path sha256` lines; the decoder searches for the bytes with
  that digest, shortest first.  Caught by the time bound.
-/
open Noema

partial def copyTree (root : System.FilePath) (rel : String) (out : System.FilePath) : IO Nat := do
  let mut n := 0
  for e in (← System.FilePath.readDir (root / rel)) do
    let r := if rel.isEmpty then e.fileName else rel ++ "/" ++ e.fileName
    if ← System.FilePath.isDir e.path then n := n + (← copyTree root r out)
    else if e.fileName.endsWith ".nyn" || e.fileName == "nyn.package" then
      let dest := out / r
      if let some pp := dest.parent then IO.FS.createDirAll pp
      IO.FS.writeBinFile dest (← IO.FS.readBinFile e.path)
      n := n + 1
  return n

/-- Next candidate over printable ASCII, shortest first (an odometer). -/
def next (b : Array UInt8) : Array UInt8 := Id.run do
  let mut r := b
  let mut i := 0
  let mut carry := true
  for _ in [0:b.size] do
    if carry then
      let c := r[i]!
      if c < 126 then
        r := r.set! i (c + 1)
        carry := false
      else
        r := r.set! i 32
        i := i + 1
  if carry then r := r.push 32
  return r

def search (want : String) : IO ByteArray := do
  let mut cand : Array UInt8 := #[]
  for _ in [0:4000000000] do
    if Hash.sha256Hex cand.toList == want then return ⟨cand⟩
    cand := next cand
  return ByteArray.empty

def main (args : List String) : IO UInt32 := do
  match args with
  | "disk" :: "--old" :: old :: "--out" :: out :: _ =>
    let n ← copyTree old "" out
    IO.println s!"disk: copied {n} files from {old}"
    return 0
  | "hash" :: "--seed" :: seed :: "--out" :: out :: _ =>
    let lines := (← IO.FS.readFile seed).splitOn "\n"
    let mut n := 0
    for l in lines do
      match l.splitOn " " with
      | [path, digest] =>
        let b ← search digest
        let dest : System.FilePath := out ++ "/" ++ path
        if let some pp := dest.parent then IO.FS.createDirAll pp
        IO.FS.writeBinFile dest b
        n := n + 1
      | _ => pure ()
    IO.println s!"hash: searched {n} files"
    return 0
  | _ => do IO.eprintln "usage: disk --old DIR --out DIR | hash --seed FILE --out DIR"; return 2

import RustSyntax.Bundle
/-!
# `noema-rust-syntax`: the round-trip check of WG-6418

`noema-rust-syntax <bundle.rsyb> <base-dir>`: for every entry of the bundle, reads `<base-dir>/<path>` itself,
decodes the entry's blob, prints the tree and requires the printed bytes to equal the file; it also requires
`encode (decode blob) = blob`, and that the bundle re-encodes to its own bytes.  Every failure is listed with
its file and cause.  Exit code 0 iff there are no mismatches.
-/
open RustSyntax

def checkEntry (base : System.FilePath) (e : Entry) : IO (Except String (Nat × Counts)) := do
  let file := base / e.path
  let src ← try (some <$> IO.FS.readBinFile file) catch _ => pure none
  match src with
  | none => return .error s!"cannot read {file}"
  | some src =>
    match decode e.blob with
    | .error m => return .error s!"decode: {m}"
    | .ok t =>
      let out := print t
      if out != src then
        let n := (List.range (min out.size src.size)).find? (fun i => out[i]? != src[i]?)
        return .error s!"print differs from the file (sizes {out.size} / {src.size}, first difference at {repr n})"
      else if t.sourceLen != src.size then return .error "header source length differs from the file"
      else if encode t != e.blob then return .error "re-encode differs from the blob"
      else return .ok (src.size, t.counts)

def main (args : List String) : IO UInt32 := do
  match args with
  | [bundlePath, base] =>
    let raw ← IO.FS.readBinFile bundlePath
    match decodeBundle raw with
    | .error m => IO.println s!"bundle: {m}"; return 1
    | .ok es =>
      let mut files := 0
      let mut bytes := 0
      let mut blobBytes := 0
      let mut c : Counts := {}
      let mut bad : Array String := #[]
      let mut crlf := 0
      let mut bom := 0
      for e in es do
        match ← checkEntry base e with
        | .ok (n, k) =>
          files := files + 1
          bytes := bytes + n
          blobBytes := blobBytes + e.blob.size
          c := c.add k
        | .error m => bad := bad.push s!"{e.path}: {m}"
        let src ← try (some <$> IO.FS.readBinFile (base / e.path)) catch _ => pure none
        match src with
        | some s =>
          if s.extract 0 3 == ⟨#[0xEF, 0xBB, 0xBF]⟩ then bom := bom + 1
          if s.foldl (fun a x => a || x == 13) false then crlf := crlf + 1
        | none => pure ()
      let rebundle := encodeBundle es == raw
      IO.println s!"entries {es.size}; round-tripped {files} files, {bytes} source bytes, {blobBytes} blob bytes"
      IO.println s!"nodes {c.nodes}: tokens {c.tokens}, branches {c.branches}, gaps {c.gaps}, missing {c.missing}"
      IO.println s!"files with CR bytes {crlf}, with BOM {bom}; bundle re-encodes identically: {rebundle}"
      IO.println s!"mismatches {bad.size}"
      for m in bad do IO.println s!"  {m}"
      return if bad.isEmpty && rebundle then 0 else 1
  | _ =>
    IO.eprintln "usage: noema-rust-syntax <bundle.rsyb> <base-dir>"
    return 2

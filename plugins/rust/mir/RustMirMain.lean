import NoemaShell.Telemetry
import RustMir.Blob
/-!
# `noema-rust-mir`: the NMRX decoder's byte check (WG-6440)

```
noema-rust-mir check FILE.nmrx...
```

For every blob: decode it (`RustMir.decode`), count what it holds, re-encode it (`RustMir.encode`) and require
the bytes to be identical to the file.  A refusal prints the byte offset, the construct and the enclosing
item indices.  Exit code 0 iff every blob decodes and re-encodes to itself.
-/
open RustMir

structure Counts where
  bodies : Nat := 0
  statements : Nat := 0
  terminators : Nat := 0
  locals : Nat := 0
  types : Nat := 0
  defs : Nat := 0
  strings : Nat := 0

def Counts.add (a b : Counts) : Counts :=
  { bodies := a.bodies + b.bodies, statements := a.statements + b.statements,
    terminators := a.terminators + b.terminators, locals := a.locals + b.locals, types := a.types + b.types,
    defs := a.defs + b.defs, strings := a.strings + b.strings }

def RustMir.Crate.counts (c : Crate) : Counts :=
  { bodies := c.bodies.length,
    statements := c.bodies.foldl (fun n b => b.blocks.foldl (fun n k => n + k.stmts.length) n) 0,
    terminators := c.bodies.foldl (fun n b => n + b.blocks.length) 0,
    locals := c.bodies.foldl (fun n b => n + b.locals.length) 0,
    types := c.types.length, defs := c.defs.length, strings := c.strings.length }

def RustMir.Err.render (e : Err) : String :=
  s!"offset {e.pos}: {e.what}" ++ (if e.path.isEmpty then "" else s!" (item indices, innermost first: {e.path})")

/-- The first offset where two byte arrays differ. -/
def firstDiff (a b : ByteArray) : Nat :=
  (List.range (min a.size b.size)).find? (fun i => a[i]? != b[i]?) |>.getD (min a.size b.size)

def checkOne (path : String) : IO (Option Counts × Nat × Nat × Nat) := do
  let raw ← IO.FS.readBinFile path
  let t0 ← IO.monoMsNow
  match decode raw with
  | .error e =>
    IO.println s!"{path}: REFUSED at {e.render}"
    return (none, raw.size, 0, 0)
  | .ok c =>
    let t1 ← IO.monoMsNow
    let out := encode c
    let t2 ← IO.monoMsNow
    let k := c.counts
    if out == raw then
      IO.println s!"{path}: identical ({raw.size} bytes; {k.bodies} bodies, {k.statements} statements, {k.terminators} terminators, {k.types} types, {k.defs} defs, {k.strings} strings; decode {t1 - t0} ms, encode {t2 - t1} ms)"
      return (some k, raw.size, t1 - t0, t2 - t1)
    else
      IO.println s!"{path}: MISMATCH (sizes {raw.size} / {out.size}, first difference at byte {firstDiff raw out})"
      return (none, raw.size, t1 - t0, t2 - t1)

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args =>
  match args with
  | "check" :: files@(_ :: _) => do
    let mut total : Counts := {}
    let mut ok := 0
    let mut bytes := 0
    let mut decMs := 0
    let mut encMs := 0
    for f in files do
      let (r, n, d, e) ← checkOne f
      bytes := bytes + n
      decMs := decMs + d
      encMs := encMs + e
      if let some k := r then
        ok := ok + 1
        total := total.add k
    IO.println s!"blobs {files.length}: identical {ok}, not identical {files.length - ok}"
    IO.println s!"total {bytes} bytes, {total.bodies} bodies, {total.statements} statements, {total.terminators} terminators, {total.locals} locals, {total.types} types, {total.defs} defs, {total.strings} strings"
    IO.println s!"time: decode {decMs} ms, encode {encMs} ms"
    return if ok == files.length then 0 else 1
  | _ => do
    IO.eprintln "usage: noema-rust-mir check FILE.nmrx..."
    return 2

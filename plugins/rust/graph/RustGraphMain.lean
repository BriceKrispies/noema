import NoemaShell.Shell
import RustMir.Blob
import RustGraph.Items
/-!
# `noema-rust-graph` (WG-6446)

```
noema-rust-graph check FILE.nmrx...
```
-/
open Noema RustGraph

namespace RustGraphMain

def firstDiff (a b : ByteArray) : Nat :=
  (List.range (min a.size b.size)).find? (fun i => a[i]? != b[i]?) |>.getD (min a.size b.size)

def tableSizes (c : RustMir.Crate) : List (String × Nat) :=
  [("strings", c.strings.length), ("spans", c.spans.length), ("defs", c.defs.length), ("types", c.types.length),
   ("consts", c.consts.length), ("allocs", c.allocs.length), ("bodies", c.bodies.length), ("adts", c.adts.length),
   ("impls", c.impls.length), ("traits", c.traits.length), ("aliases", c.aliases.length), ("foreign", c.foreign.length)]

def checkOne (path : String) : IO Bool := do
  let raw ← IO.FS.readBinFile path
  let c ← match RustMir.decode raw with
    | .ok c => pure c
    | .error e => do IO.println s!"{path}: REFUSED {e.what}"; return false
  let t0 ← IO.monoMsNow
  let (items, mem, infos) := crateItems c
  let t1 ← IO.monoMsNow
  let itemMap : Std.HashMap String DataVal := items.foldl (fun m i => m.insert i.key i.toD) {}
  let locMap : Std.HashMap String LocSpan := items.foldl (fun m i => match i.loc with | some l => m.insert i.key l | none => m) {}
  let infoMap : Std.HashMap String Info := infos.foldl (fun m (k, i) => m.insert k i) {}
  let hdr : Header := ⟨c.strings.getD c.crateName ByteArray.empty, c.strings.getD c.crateType ByteArray.empty,
    c.strings.getD c.edition ByteArray.empty, c.overflowChecks⟩
  match rebuild hdr mem (itemMap[·]?) (locMap[·]?) (infoMap[·]?) with
  | .error e => IO.println s!"{path}: rebuild failed: {e}"; return false
  | .ok out =>
    let t2 ← IO.monoMsNow
    if out == raw then
      IO.println s!"{path}: identical ({raw.size} bytes, {items.size} items; localize {t1 - t0} ms, rebuild {t2 - t1} ms)"
      return true
    else
      IO.println s!"{path}: DIFFERENT (sizes {raw.size} / {out.size}, first difference at byte {firstDiff raw out})"
      match RustMir.decode out with
      | .ok c2 =>
        for ((n, a), (_, b)) in (tableSizes c).zip (tableSizes c2) do
          if a != b then IO.println s!"  {n}: {a} in the blob, {b} rebuilt"
        let firstBad (name : String) (xs ys : List ByteArray) : IO Unit := do
          match (xs.zip ys).findIdx? (fun (a, b) => a != b) with
          | some i => IO.println s!"  first differing {name} entry: {i}"
          | none => pure ()
        firstBad "string" c.strings c2.strings
      | .error e => IO.println s!"  rebuilt blob does not decode: {e.what}"
      return false

def check (files : List String) : IO UInt32 := do
  let mut ok := 0
  for f in files do
    if ← checkOne f then ok := ok + 1
  IO.println s!"crates {files.length}: identical {ok}"
  return if ok == files.length then 0 else 1

end RustGraphMain

def main (args : List String) : IO UInt32 := NoemaShell.Telemetry.withSwitch args fun args =>
  match args with
  | "check" :: files@(_ :: _) => RustGraphMain.check files
  | _ => do IO.eprintln "usage: noema-rust-graph check FILE.nmrx..."; return 2

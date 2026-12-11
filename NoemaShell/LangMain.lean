import NoemaShell.Shell
import Noema.Lang.Store
/-!
# `noema-lang`: the Noema language, Tier 0 (WG-6693)

```
noema-lang print     --db DB [--out FILE]       the head snapshot of a store as canonical clauses
noema-lang parse     --in FILE                  read a text; counts per kind and the snapshot id, or line:col and exit 1
noema-lang fmt       --in FILE [--out FILE]     the normal form of a text (objects in id order, one clause a line)
noema-lang roundtrip --db DB [--out FILE]       print the head snapshot, read the text back and compare:
                                                every object, every content id, the snapshot id, and the text itself
```

Everything pure is `Noema.Lang.Store`; this file reads a store, writes a file and reports.  Nothing is
committed to any store: a refusal writes nothing.
-/
open Noema Noema.Lang NoemaShell

def langHead? (sv : Api.Server) : Option Snapshot := do
  let r ← sv.api.store.head Store.mainBranch
  let rv ← sv.api.store.getRev r
  some rv.snapshot

structure Cfg where
  db : String := ""
  inp : String := ""
  out : String := ""

def parseArgs : List String → Cfg → Except String Cfg
  | [], c => .ok c
  | "--db" :: v :: r, c => parseArgs r { c with db := v }
  | "--in" :: v :: r, c => parseArgs r { c with inp := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | a :: _, _ => .error s!"unknown or incomplete argument `{a}`"

def langUsage : String :=
  "usage: noema-lang print --db DB [--out FILE] | parse --in FILE | fmt --in FILE [--out FILE] | roundtrip --db DB [--out FILE]"

def kindCounts (objs : Array (ObjId × SemObject)) : List (String × Nat) :=
  let m : Std.HashMap String Nat := objs.foldl (init := {}) fun m (_, o) => m.insert o.kind (m.getD o.kind 0 + 1)
  m.toList.toArray.qsort (fun a b => a.1 < b.1) |>.toList

def showCounts (objs : Array (ObjId × SemObject)) : String :=
  ", ".intercalate ((kindCounts objs).map fun (k, n) => s!"{k} {n}")

def loadHead (db : String) : IO Snapshot := do
  let (h, sv) ← openServer db
  Sqlite.close h
  match langHead? sv with
  | some s => pure s
  | none => throw (IO.userError "no head revision")

def snapId (entries : List (ObjId × SemObject)) : String :=
  (Hash.snapshotId (Snapshot.ofList entries)).hex

def doPrint (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln langUsage; return 2
  let s ← loadHead c.db
  let text := printSnapshot s
  if c.out.isEmpty then IO.print text else IO.FS.writeFile c.out text
  IO.eprintln s!"printed {s.entries.length} objects, {text.utf8ByteSize} bytes"
  return 0

def readText (p : String) : IO String := do
  match String.fromUTF8? (← IO.FS.readBinFile p) with
  | some t => pure t
  | none => throw (IO.userError s!"{p}: not UTF-8")

def doParse (c : Cfg) : IO UInt32 := do
  if c.inp.isEmpty then IO.eprintln langUsage; return 2
  let text ← readText c.inp
  match parseObjects text with
  | .error e => IO.eprintln s!"{c.inp}:{e.render}"; return 1
  | .ok objs =>
    IO.println s!"{objs.size} objects ({showCounts objs}); snapshot id {snapId objs.toList}"
    return 0

def doFmt (c : Cfg) : IO UInt32 := do
  if c.inp.isEmpty then IO.eprintln langUsage; return 2
  match fmtText (← readText c.inp) with
  | .error e => IO.eprintln s!"{c.inp}:{e.render}"; return 1
  | .ok t =>
    if c.out.isEmpty then IO.print t else IO.FS.writeFile c.out t
    return 0

def doRoundtrip (c : Cfg) : IO UInt32 := do
  if c.db.isEmpty then IO.eprintln langUsage; return 2
  let t0 ← IO.monoMsNow
  let s ← loadHead c.db
  let entries := s.entries
  let t1 ← IO.monoMsNow
  let text := printObjects entries
  if !c.out.isEmpty then IO.FS.writeFile c.out text
  let t2 ← IO.monoMsNow
  match parseObjects text with
  | .error e =>
    IO.eprintln s!"REFUSED at {e.render}"
    return 1
  | .ok objs =>
    let t3 ← IO.monoMsNow
    let mut idMismatch := 0
    let mut objMismatch := 0
    let mut cidMismatch := 0
    let n := entries.length
    if objs.size != n then
      IO.eprintln s!"object count differs: stored {n}, read {objs.size}"
    for (a, b) in entries.zip objs.toList do
      if a.1 != b.1 then idMismatch := idMismatch + 1
      else if a.2 != b.2 then
        objMismatch := objMismatch + 1
        if objMismatch ≤ 5 then IO.eprintln s!"object differs: {a.1}"
      else if (Hash.contentIdOf a.2).hex != (Hash.contentIdOf b.2).hex then
        cidMismatch := cidMismatch + 1
    let snapA := (Hash.snapshotId s).hex
    let snapB := snapId objs.toList
    let text2 := printObjects (Snapshot.ofList objs.toList).entries
    let t4 ← IO.monoMsNow
    let fixed := text2 == text
    IO.println s!"objects: {n} ({showCounts objs})"
    IO.println s!"text: {text.utf8ByteSize} bytes"
    IO.println s!"order mismatches: {idMismatch}; objects not equal: {objMismatch}; content ids not equal: {cidMismatch}"
    IO.println s!"snapshot id: stored {snapA}, read {snapB}, {if snapA == snapB then "identical" else "DIFFERENT"}"
    IO.println s!"print(parse(text)) = text: {fixed}"
    IO.println s!"ms: load {t1 - t0}, print {t2 - t1}, parse {t3 - t2}, compare {t4 - t3}"
    return if idMismatch == 0 && objMismatch == 0 && cidMismatch == 0 && snapA == snapB && fixed && objs.size == n then 0 else 1

def main (args : List String) : IO UInt32 := do
  match args with
  | cmd :: rest =>
    match parseArgs rest {} with
    | .error e => IO.eprintln e; IO.eprintln langUsage; return 2
    | .ok c =>
      match cmd with
      | "print" => doPrint c
      | "parse" => doParse c
      | "fmt" => doFmt c
      | "roundtrip" => doRoundtrip c
      | _ => IO.eprintln langUsage; return 2
  | [] => IO.eprintln langUsage; return 2

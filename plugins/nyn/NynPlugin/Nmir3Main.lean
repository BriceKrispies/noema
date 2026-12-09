import Std.Data.HashMap
import NynPlugin.NMIR
import NynPlugin.Nmir3Load
import NynPlugin.Nmir3Eval
import Codegen.C
import NynPlugin.Nmir3Agree
/-!
# `noema-nmir3`: NMIR raised to layer 3 (WG-6646)

```
noema-nmir3 census NAME=FILE.nmir ... [--out FILE.tsv]
noema-nmir3 eval NAME=FILE.nmir --fn SYMBOL [--ret-bytes N] [--args W,W,...]
```

`census` translates every function of each program (`NynPlugin.Nmir3`), type-checks every definition against the
program's kernel `Program`, and prints the counts: translated (and type-checked), refused by rule.  `--out` writes one
row per function: program, symbol, `translated` or the rule, the reason.

`eval` runs one translated function on the reference machine with a fresh image (every static of the program at an
address of its own), a stack and, for a function that returns through memory, a result region of `--ret-bytes` bytes
whose address is the first argument word; it prints the outcome and the result region's bytes.
-/
open NynPlugin NynPlugin.Nmir3 Noema

def loadProgram (spec : String) : IO (String × NMIR.Module) := do
  let (name, file) := match spec.splitOn "=" with
    | [n, f] => (n, f)
    | _ => ("program", spec)
  let bytes ← IO.FS.readBinFile file
  match NMIR.decode bytes with
  | .ok m => pure (name, m)
  | .error e => throw (IO.userError s!"{file}: {e}")

def ruleOf (e : String) : String × String :=
  match e.splitOn "|" with
  | r :: rest => (r, "|".intercalate rest)
  | [] => ("?", e)

def census (specs : List String) (out : Option String) : IO UInt32 := do
  let mut rows : Array String := #["program\tsymbol\tstatus\treason"]
  let mut total := 0
  let mut okAll := 0
  let mut badTypes := 0
  for spec in specs do
    let (name, m) ← loadProgram spec
    let t0 ← IO.monoMsNow
    let p := Nmir3.program name m
    let defs := defsOf p
    let P := kernelProgram defs
    let mut byRule : Std.HashMap String Nat := {}
    let mut ok := 0
    for (s, r) in p.fns do
      match r with
      | .ok d =>
        match checkDef P d with
        | .ok () => ok := ok + 1; rows := rows.push s!"{name}\t{s}\ttranslated\t"
        | .error e =>
          badTypes := badTypes + 1
          byRule := byRule.insert "TYPE-ERROR" ((byRule.getD "TYPE-ERROR" 0) + 1)
          rows := rows.push s!"{name}\t{s}\tTYPE-ERROR\t{e.take 300}"
      | .error e =>
        let (rule, why) := ruleOf e
        byRule := byRule.insert rule ((byRule.getD rule 0) + 1)
        rows := rows.push s!"{name}\t{s}\t{rule}\t{why}"
    -- the runtime definitions type-check too
    for (k, d) in runtimeDefs do
      match checkDef P d with
      | .ok () => pure ()
      | .error e => IO.println s!"runtime {k}: {e}"; badTypes := badTypes + 1
    let t1 ← IO.monoMsNow
    total := total + p.fns.size
    okAll := okAll + ok
    let rules := byRule.toList.map (fun (r, n) => s!"{r} {n}")
    IO.println s!"{name}: {p.fns.size} functions, {ok} translated and type-checked, refused: {rules}; image {p.image.size} symbols; {t1 - t0} ms"
  IO.println s!"all: {total} functions, {okAll} translated, {total - okAll} refused or failing; type errors {badTypes}"
  match out with
  | some f => IO.FS.writeFile f ("\n".intercalate rows.toList ++ "\n")
  | none => pure ()
  return if badTypes == 0 then 0 else 1

/-- A fresh image: every image symbol at its own address from `0x10000000`, 16-aligned; the statics' regions. -/
def freshImage (p : Prog) (keep : Std.HashSet String) : Array Nat × Array Nmir3.Region := Id.run do
  let mut addr := 0x10000000
  let mut img : Array Nat := #[]
  let mut regions : Array Nmir3.Region := #[]
  for l in p.image do
    img := img.push addr
    match p.statics.get? l with
    | some (bytes, _, isMut) =>
      if keep.contains l then regions := regions.push ⟨addr, ⟨bytes.toArray.map (·.toUInt8)⟩, isMut⟩
      addr := addr + roundUp (max bytes.length 1) 16
    | none => addr := addr + 16
  return (img, regions)

def hex (b : ByteArray) : String :=
  String.join (b.toList.map fun x => let s := String.ofList (Nat.toDigits 16 x.toNat); if s.length < 2 then "0" ++ s else s)

def evalCmd (spec sym : String) (retBytes : Nat) (args : List Nat) : IO UInt32 := do
  let (name, m) ← loadProgram spec
  let p := Nmir3.program name m
  let P := kernelProgram (defsOf p)
  match p.fns.find? (·.1 == sym) with
  | none => IO.println s!"no function {sym}"; return 1
  | some (_, .error e) => IO.println s!"{sym} is refused: {e}"; return 1
  | some (_, .ok _) =>
    let (img, statics) := freshImage p (p.dataClosure sym)
    let resAddr := 0x70000000
    let mem := statics ++ (if retBytes > 0 then #[⟨resAddr, ⟨Array.replicate retBytes 0⟩, true⟩] else #[])
    let argWords := (if retBytes > 0 then [resAddr] else []) ++ args
    let t0 ← IO.monoMsNow
    let (o, steps) := evalFn P (fnDefId name sym) argWords.toArray mem 0x60000000 img [] 100000000
    let t1 ← IO.monoMsNow
    IO.println s!"steps {steps}, {t1 - t0} ms"
    match o with
    | .ret w mem' =>
      IO.println s!"returned word {w}"
      for r in mem' do
        if r.base == resAddr then IO.println s!"result region {r.data.size} bytes: {hex r.data}"
      return 0
    | .failed msg => IO.println s!"failed: {msg}"; return 1
    | .request s ws => IO.println s!"host request {s} {ws}"; return 1
    | .outOfFuel => IO.println "out of fuel"; return 1
    | .stuck w => IO.println s!"stuck: {w}"; return 1

def flagVal (k : String) : List String → Option String
  | a :: b :: rest => if a == k then some b else flagVal k (b :: rest)
  | _ => none

def main (args : List String) : IO UInt32 := do
  match args with
  | "census" :: rest =>
    let specs := rest.filter (fun a => a.contains '=') |>.filter (fun a => !a.startsWith "--")
    census specs (flagVal "--out" rest)
  | "fx" :: specs => do
    let (lines, ok) := Nmir3Fx.fixtureCheck
    for l in lines do IO.println s!"fixture {l}"
    let mut rows : Array String := #["program	symbol	writes	reads	sources"]
    let outF := flagVal "--out" specs
    for spec in specs.filter (fun a => a.contains '=' && !a.startsWith "--") do
      let (name, m) ← loadProgram spec
      let t0 ← IO.monoMsNow
      let sums := Nmir3.summaries m
      let mut byClass : Std.HashMap String Nat := {}
      let mut writers := 0
      let mut pure := 0
      for f in m.functions do
        let sm := (sums.get? f.symbol).getD {}
        if !sm.writes.isEmpty then writers := writers + 1
        if sm.sources.isEmpty then pure := pure + 1
        let classes := (sm.sources.toList.map (·.1)).eraseDups
        for c in classes do byClass := byClass.insert c ((byClass.getD c 0) + 1)
        let srcs := (sm.sources.toList.map fun (c, w) => s!"{c}:{w}").toArray.qsort (· < ·)
        rows := rows.push s!"{name}	{f.symbol}	{",".intercalate (sm.writes.toList.toArray.qsort (· < ·)).toList}	{",".intercalate (sm.reads.toList.toArray.qsort (· < ·)).toList}	{",".intercalate srcs.toList}"
      let t1 ← IO.monoMsNow
      IO.println s!"{name}: {m.functions.size} functions summarised ({sums.size} with a summary), {writers} write state, {pure} have no source; functions per source class {byClass.toList}; {t1 - t0} ms"
    match outF with
    | some f => IO.FS.writeFile f ("
".intercalate rows.toList ++ "
")
    | none => pure ()
    return if ok then 0 else 1
  | "lowered" :: spec :: sym :: _ => do
    let (_, m) ← loadProgram spec
    let ad := Nmir3.adaptEach m
    match (m.functions.zip ad).find? (·.1.symbol == sym) with
    | some (_, some fn) =>
      IO.println (Codegen.Text.appendAll (Codegen.Text.leaves (Codegen.C.decls (lowerFn fn)) []) "")
      return 0
    | _ => IO.println "no such function, or refused by the adapter"; return 1
  | "agree-prep" :: spec :: rest => do
    let dir := (flagVal "--dir" rest).getD "."
    let (name, m) ← loadProgram spec
    let p := Nmir3.program name m
    let fns := Agree.tested p
    IO.FS.writeFile (dir ++ "/module.c") (NynPlugin.emitModule (toNV m))
    IO.FS.writeFile (dir ++ "/harness.c") (Agree.harnessC p fns)
    IO.FS.writeFile (dir ++ "/tested.txt") ("
".intercalate fns.toList ++ "
")
    IO.println s!"{name}: {p.fns.size} functions, {fns.size} tested (translated, no host effect reachable); harness written"
    return 0
  | "agree-cases" :: spec :: rest => do
    let dir := (flagVal "--dir" rest).getD "."
    let (name, m) ← loadProgram spec
    let p := Nmir3.program name m
    let cases := Agree.genCases p (Agree.tested p)
    IO.FS.writeFile (dir ++ "/cases.txt") ("\n".intercalate (cases.toList.map (·.line)) ++ "\n")
    IO.println s!"{name}: {cases.size} cases over {(cases.toList.map (·.fn)).eraseDups.length} functions"
    return 0
  | "agree-compare" :: spec :: rest => do
    let dir := (flagVal "--dir" rest).getD "."
    let fuel := ((flagVal "--fuel" rest).bind String.toNat?).getD 3000000
    let (name, m) ← loadProgram spec
    let p := Nmir3.program name m
    let fns := Agree.tested p
    let cases := Agree.genCases p fns
    let act ← IO.FS.lines (dir ++ "/actual.txt")
    -- every run of the C program prints the image addresses it was loaded with, then its cases' lines
    let mut img : Array Nat := Array.replicate p.image.size 0
    let mut actMap : Std.HashMap Nat (String × Array Nat) := {}
    for l in act do
      match l.splitOn " " with
      | ["I", i, a] => match i.toNat?, a.toNat? with
        | some i, some a => img := img.setIfInBounds i a
        | _, _ => pure ()
      | id :: _ => match id.toNat? with
        | some n => actMap := actMap.insert n (l, img)
        | none => pure ()
      | _ => pure ()
    let defs := defsOf p
    let P := kernelProgram defs
    let PA := kernelProgramFill defs 0xA5
    -- the C run's bytes (hex) of cases whose hashes differed, when the script has rechecked them
    let mut recheck : Std.HashMap Nat (String × Array Nat) := {}
    match flagVal "--recheck" rest with
    | some f =>
      let mut im := img
      for l in ← IO.FS.lines f do
        match l.splitOn " " with
        | ["I", i, a] => match i.toNat?, a.toNat? with
          | some i, some a => im := im.setIfInBounds i a
          | _, _ => pure ()
        | id :: _ => match id.toNat? with
          | some n => recheck := recheck.insert n (l, im)
          | none => pure ()
        | _ => pure ()
    | none => pure ()
    let mut pending : Array Nat := #[]
    let mut undet := 0
    let mut undetBytes := 0
    let mut same := 0
    let mut wrong : Array String := #[]
    let mut notRun := 0
    let mut dropped : Std.HashMap String Nat := {}
    let mut bothFault := 0
    let mut agreeFns : Std.HashSet Nat := {}
    let t0 ← IO.monoMsNow
    for c in cases do
      let (a, im) := match actMap.get? c.id with
        | some (l, im) => (some l, im)
        | none => (none, img)
      match Agree.judge p P fns im fuel c (rest.contains "--hex") with
      | .error why =>
        let a' := a.getD ""
        if (a'.splitOn " ")[1]? == some "F" && why.startsWith "nmir3:" then bothFault := bothFault + 1
        dropped := dropped.insert why ((dropped.getD why 0) + 1)
      | .ok e =>
        match a with
        | none => notRun := notRun + 1
        | some a =>
          let ok := if (e.splitOn " ")[1]? == some "T" then (a.splitOn " ").take 3 == (e.splitOn " ").take 3 else a == e
          if ok then
            same := same + 1
            agreeFns := agreeFns.insert c.fn
          else
            match recheck.get? c.id with
            | none => pending := pending.push c.id
            | some (ah, imh) =>
              -- byte by byte, where layer 3 determines the byte (the same under both choices of fresh frame bytes)
              match Agree.judge p P fns imh fuel c true, Agree.judge p PA fns imh fuel c true with
              | .ok z, .ok f =>
                let zs := z.splitOn " "
                let fs := f.splitOn " "
                let cs := ah.splitOn " "
                let mut good := zs.length == cs.length && zs.take 2 == cs.take 2
                let mut free := 0
                for ((zx, fx), cx) in (zs.drop 2).zip (fs.drop 2) |>.zip (cs.drop 2) do
                  if zx == fx then
                    if zx != cx then
                      -- a hex dump: compare per byte; a word: compare whole
                      if zx.length == cx.length && zx.length % 2 == 0 && zx.length > 20 then
                        for i in [0:zx.length / 2] do
                          let zb := (zx.drop (2 * i)).take 2
                          if zb != (cx.drop (2 * i)).take 2 then good := false
                      else good := false
                  else
                    for i in [0:zx.length / 2] do
                      let zb := (zx.drop (2 * i)).take 2
                      let fb := (fx.drop (2 * i)).take 2
                      if zb != fb then free := free + 1
                      else if zb != (cx.drop (2 * i)).take 2 then good := false
                if good then
                  undet := undet + 1
                  undetBytes := undetBytes + free
                  agreeFns := agreeFns.insert c.fn
                else wrong := wrong.push s!"{fns[c.fn]?.getD "?"}: layer 3 {z.take 400}\n  other frame fill {f.take 400}\n  C {ah.take 400}"
              | _, _ => wrong := wrong.push s!"{fns[c.fn]?.getD "?"}: the hex rerun of layer 3 failed"
    let t1 ← IO.monoMsNow
    IO.FS.writeFile (dir ++ "/recheck-ids.txt") (String.join (pending.toList.map (s!"{·}\n")))
    IO.println s!"{name}: {cases.size} cases; {same + undet} agree ({undet} of them after setting aside {undetBytes} bytes that layer 3 leaves undetermined: copies of fresh stack bytes) over {agreeFns.size} of {fns.size} tested functions; {wrong.size} WRONG; {pending.size} differ by hash, awaiting the byte recheck; {notRun} compared cases the C run did not reach; not comparisons: {dropped.toList} (of which C also faulted: {bothFault}); {t1 - t0} ms"
    for w in wrong.toList.take 30 do IO.println w
    return if wrong.isEmpty && pending.isEmpty then 0 else 1
  | "externs" :: specs => do
    let mut all : Std.HashMap String (List String) := {}
    for spec in specs do
      let (name, m) ← loadProgram spec
      let p := Nmir3.program name m
      let defined : Std.HashSet String := p.fns.foldl (fun h (s, _) => h.insert s) {}
      for (_, (_, cs)) in p.uses.toList do
        for c in cs do
          unless defined.contains c do
            let ps := all.getD c []
            unless ps.contains name do all := all.insert c (name :: ps)
    for (c, ps) in all.toList.toArray.qsort (fun a b => a.1 < b.1) do
      IO.println s!"{c}	{",".intercalate ps}"
    return 0
  | "eval" :: spec :: rest =>
    let sym := (flagVal "--fn" rest).getD ""
    let rb := ((flagVal "--ret-bytes" rest).bind String.toNat?).getD 0
    let ws := ((flagVal "--args" rest).map (fun s => (s.splitOn ",").filterMap String.toNat?)).getD []
    evalCmd spec sym rb ws
  | _ => IO.println "usage: noema-nmir3 census NAME=FILE.nmir ... [--out F] | eval NAME=FILE --fn SYM [--ret-bytes N]"; return 2

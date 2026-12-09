import Std.Data.HashMap
import NynPlugin.NMIR
import NynPlugin.Nmir3Load
import NynPlugin.Nmir3Eval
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
def freshImage (p : Prog) : Array Nat × Array Nmir3.Region := Id.run do
  let mut addr := 0x10000000
  let mut img : Array Nat := #[]
  let mut regions : Array Nmir3.Region := #[]
  for l in p.image do
    img := img.push addr
    match p.statics.get? l with
    | some (bytes, _, isMut) =>
      regions := regions.push ⟨addr, ⟨bytes.toArray.map (·.toUInt8)⟩, isMut⟩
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
    let (img, statics) := freshImage p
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
  | "eval" :: spec :: rest =>
    let sym := (flagVal "--fn" rest).getD ""
    let rb := ((flagVal "--ret-bytes" rest).bind String.toNat?).getD 0
    let ws := ((flagVal "--args" rest).map (fun s => (s.splitOn ",").filterMap String.toNat?)).getD []
    evalCmd spec sym rb ws
  | _ => IO.println "usage: noema-nmir3 census NAME=FILE.nmir ... [--out F] | eval NAME=FILE --fn SYM [--ret-bytes N]"; return 2

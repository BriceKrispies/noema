import RustStd.Eval
/-!
# `noema-rust-std`: the Rust standard-library models (WG-6442)

```
noema-rust-std check  --models DIR [--extra FILE]...
noema-rust-std list   --models DIR [--extra FILE]...
noema-rust-std eval   --models DIR [--extra FILE]... EXPR
noema-rust-std agree  --models DIR [--extra FILE]... --cases FILE --expected FILE [--fuel N] [--out FILE]
```

* `check` loads every `*.nm` file of DIR (and the extra files), elaborates it and type checks the whole result
  with the kernel checker.
* `list` prints `M<TAB>path` for each modelled census item and `R<TAB>path<TAB>reason` for each refusal.
* `eval` runs one expression on the reference machine and prints its canonical answer.
* `agree` runs every case of FILE (`ID<TAB>expression` per line) on the reference machine and compares the answer
  with the line of the same ID in the expected file written by the Rust harness (`ID<TAB>answer`); it prints each
  difference and a count per model (the part of an ID before `#`), and writes the per-model counts to `--out`.
-/
open Noema RustStd

structure Opts where
  models : List String := []
  extra : List String := []
  cases : String := ""
  expected : String := ""
  out : String := ""
  ids : String := ""
  fuel : Nat := 200000000
  rest : List String := []

def parseOpts : List String → Opts → Opts
  | "--models" :: d :: more, o => parseOpts more { o with models := o.models ++ [d] }
  | "--extra" :: f :: more, o => parseOpts more { o with extra := o.extra ++ [f] }
  | "--cases" :: f :: more, o => parseOpts more { o with cases := f }
  | "--expected" :: f :: more, o => parseOpts more { o with expected := f }
  | "--out" :: f :: more, o => parseOpts more { o with out := f }
  | "--ids" :: f :: more, o => parseOpts more { o with ids := f }
  | "--fuel" :: n :: more, o => parseOpts more { o with fuel := n.toNat?.getD o.fuel }
  | x :: more, o => parseOpts more { o with rest := o.rest ++ [x] }
  | [], o => o

def sortStrings (xs : List String) : List String :=
  (xs.toArray.qsort (fun a b => a < b)).toList

def readModelFiles (o : Opts) : IO (Except String (List Sx)) := do
  let mut files : List String := []
  for d in o.models do
    let entries ← System.FilePath.readDir d
    let names := entries.toList.map (fun e => e.path.toString) |>.filter (·.endsWith ".nm")
    files := files ++ sortStrings names
  files := files ++ o.extra
  let mut forms : List Sx := []
  for f in files do
    let text ← IO.FS.readFile f
    match readModels text with
    | .error e => return .error s!"{f}: {e}"
    | .ok xs => forms := forms ++ xs
  return .ok forms

def loadAll (o : Opts) : IO (Except String Loaded) := do
  match ← readModelFiles o with
  | .error e => return .error e
  | .ok forms =>
    -- the census table: display path, def path, call sites, kind (tab separated)
    let mut ids : Std.HashMap String String := {}
    if o.ids != "" then
      for line in (← IO.FS.readFile o.ids).splitOn "
" do
        match line.splitOn "	" with
        | disp :: id :: _ => ids := ids.insert disp id
        | _ => pure ()
    return load ids forms

def kernelCheck (l : Loaded) : List (String × String) :=
  let entries : List (ObjId × SemObject) :=
    (l.types.map fun (i, d) => (i, SemObject.type d)) ++ (l.defs.map fun (i, d) => (i, SemObject.defn d))
  (Check.checkEntries l.program entries).map fun (i, d) => (i, reprStr d)

def cmdCheck (o : Opts) : IO UInt32 := do
  match ← loadAll o with
  | .error e => IO.eprintln s!"load: {e}"; return 1
  | .ok l =>
    let bad := kernelCheck l
    for (i, d) in bad.take 40 do IO.eprintln s!"REJECTED {i}: {d}"
    IO.println s!"types {l.types.length}, definitions {l.defs.length} ({l.census.length} census items), refusals {l.refusals.length}, kernel-rejected {bad.length}"
    return if bad.isEmpty then 0 else 1

def cmdList (o : Opts) : IO UInt32 := do
  match ← loadAll o with
  | .error e => IO.eprintln s!"load: {e}"; return 1
  | .ok l =>
    for p in l.census do IO.println s!"M\t{p}"
    for (p, why) in l.refusals do IO.println s!"R\t{p}\t{why}"
    return 0

def elabClosed (l : Loaded) (text : String) : Except String Expr := do
  let forms ← readModels text
  let some sx := forms.head? | throw "empty expression"
  let r := (elabE l.reg 4000 [] none sx).run {}
  match r with
  | .error e => throw e
  | .ok ((e, _), st) =>
    let e := mapExprTy (zonkPure st.sol) e
    if exprHasMeta e then throw "type arguments could not be inferred" else pure e

def cmdEval (o : Opts) : IO UInt32 := do
  match ← loadAll o with
  | .error e => IO.eprintln s!"load: {e}"; return 1
  | .ok l =>
    let text := String.intercalate " " o.rest
    match elabClosed l text with
    | .error e => IO.eprintln s!"elab: {e}"; return 1
    | .ok e =>
      let (out, n) := runText l.program o.fuel e
      IO.println s!"{out}\t({n} steps)"
      return 0

def splitTab (line : String) : Option (String × String) :=
  match line.splitOn "\t" with
  | id :: rest => if rest.isEmpty then none else some (id, String.intercalate "\t" rest)
  | [] => none

def modelOf (id : String) : String :=
  match (id.splitOn "#").reverse with
  | _ :: rest@(_ :: _) => String.intercalate "#" rest.reverse
  | _ => id

structure Tally where
  cases : Nat := 0
  equal : Nat := 0

def cmdAgree (o : Opts) : IO UInt32 := do
  match ← loadAll o with
  | .error e => IO.eprintln s!"load: {e}"; return 1
  | .ok l =>
    let bad := kernelCheck l
    if !bad.isEmpty then
      for (i, d) in bad.take 20 do IO.eprintln s!"REJECTED {i}: {d}"
      return 1
    let cases := (← IO.FS.readFile o.cases).splitOn "\n" |>.filterMap splitTab
    let expectedLines := (← IO.FS.readFile o.expected).splitOn "\n" |>.filterMap splitTab
    let expected : Std.HashMap String String := expectedLines.foldl (fun m (i, v) => m.insert i v) {}
    let mut tallies : Std.HashMap String Tally := {}
    let mut order : Array String := #[]
    let mut shown := 0
    let mut steps := 0
    for (id, text) in cases do
      let m := modelOf id
      let t := tallies.getD m {}
      if !tallies.contains m then order := order.push m
      let (got, n) : String × Nat := match elabClosed l text with
        | .error e => (s!"ELAB-ERROR {e}", 0)
        | .ok e => runText l.program o.fuel e
      steps := steps + n
      let want := expected.getD id "MISSING"
      let same := got == want
      tallies := tallies.insert m { cases := t.cases + 1, equal := t.equal + (if same then 1 else 0) }
      if !same && shown < 60 then
        shown := shown + 1
        IO.println s!"DIFF {id}\n  expr: {text.take 300}\n  noema: {got.take 6000}\n  rust:  {want.take 6000}"
    let sorted := sortStrings order.toList
    let mut total := 0
    let mut equal := 0
    let mut report := ""
    for m in sorted do
      let t := tallies.getD m {}
      total := total + t.cases
      equal := equal + t.equal
      report := report ++ s!"{m}\t{t.cases}\t{t.equal}\n"
    if o.out != "" then IO.FS.writeFile o.out report
    IO.println s!"agreement: {total} cases over {sorted.length} models, equal {equal}, different {total - equal}; {steps} reference-machine steps"
    return if total == equal && total > 0 then 0 else 1

def main (args : List String) : IO UInt32 := do
  match args with
  | "check" :: rest => cmdCheck (parseOpts rest {})
  | "list" :: rest => cmdList (parseOpts rest {})
  | "eval" :: rest => cmdEval (parseOpts rest {})
  | "agree" :: rest => cmdAgree (parseOpts rest {})
  | _ =>
    IO.eprintln "usage: noema-rust-std (check|list|eval|agree) --models DIR [--extra FILE] ..."
    return 2

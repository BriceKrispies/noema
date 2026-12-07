import NynSyntax.Census
import NynSyntax.Keys
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# `noema-nyn-syntax` (WG-6469)

```
noema-nyn-syntax census --base DIR [--out census.tsv] [--md census.md]
noema-nyn-syntax check  --base DIR
```
-/
open NynSyntax

def programs : List String :=
  ["tools/nemora_render", "tools/nemora_kernels", "tools/valley_export", "tools/bake_assets",
   "tools/world_index_valley", "tools/bake_textures", "tools/bake_placement", "tools/bake_terrain",
   "tools/bake_aggregates", "tools/bake_impostor"]

/-- Source directories named by WG-6469 that no program of the valley chain compiles. -/
def extraDirs : List String := ["engine/bake_light/src"]

structure Cfg where
  base : String := ""
  out : String := ""
  md : String := ""
  rest : List String := []

def parseArgs : List String → Cfg → Cfg
  | "--base" :: v :: r, c => parseArgs r { c with base := v }
  | "--out" :: v :: r, c => parseArgs r { c with out := v }
  | "--md" :: v :: r, c => parseArgs r { c with md := v }
  | x :: r, c => parseArgs r { c with rest := c.rest ++ [x] }
  | [], c => c

/-- Every `.nyn` file at or below `dir` (relative to `base`), relative paths, sorted. -/
def listNyn (base : String) (dir : String) : IO (Array String) := do
  let mut found : Array String := #[]
  let mut pending : List String := [dir]
  for _ in [0:100000] do
    match pending with
    | [] => pure ()
    | d :: rest =>
      pending := rest
      let ents ← (System.FilePath.readDir (base ++ "/" ++ d))
      for e in ents do
        let rel := d ++ "/" ++ e.fileName
        if ← System.FilePath.isDir e.path then pending := rel :: pending
        else if e.fileName.endsWith ".nyn" then found := found.push rel
  return found.qsort (· < ·)

structure Prog where
  dir : String
  root : String
  srcDirs : Array String
  files : Array String

structure FileInfo where
  path : String
  bytes : Nat
  module : String
  imports : Array String

def readFileInfo (base path : String) : IO (FileInfo × ByteArray) := do
  let b ← IO.FS.readBinFile (base ++ "/" ++ path)
  let p := parse b
  let imps := p.items.filterMap fun it => if it.kind == "import" then some it.name else none
  return ({ path, bytes := b.size, module := p.module, imports := imps }, b)

structure Census where
  files : Array String
  progs : Array Prog
  uses : Std.HashMap String (Array String)
  infos : Std.HashMap String FileInfo
  reached : Std.HashMap String (Array String)
  totalReach : Std.HashSet String
  extra : Array String
  unresolved : Array (String × String)

def computeCensus (c : Cfg) : IO Census := do
  -- programs
  let mut progs : Array Prog := #[]
  for d in programs do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ d ++ "/build.nyn")
    let bd := buildDecl b
    let dirs := bd.dirs.map (resolveDir d)
    let mut files : Array String := #[]
    for sd in dirs do files := files ++ (← listNyn c.base sd)
    progs := progs.push { dir := d, root := bd.root, srcDirs := dirs, files := (files.qsort (· < ·)) }
  let mut extra : Array String := #[]
  for d in extraDirs do extra := extra ++ (← listNyn c.base d)
  -- the union of files, with the programs that compile each
  let mut uses : Std.HashMap String (Array String) := {}
  for p in progs do
    for f in p.files do uses := uses.insert f ((uses.getD f #[]).push p.dir)
  for f in extra do uses := uses.insert f ((uses.getD f #[]).push "engine/bake_light")
  let all := (uses.toArray.map (·.1)).qsort (· < ·)
  let buildFiles := programs.map (· ++ "/build.nyn")
  let allWithBuild := (all ++ buildFiles.toArray).qsort (· < ·)
  -- module map
  let mut infos : Std.HashMap String FileInfo := {}
  let mut modOf : Std.HashMap String String := {}
  for f in allWithBuild do
    let (fi, _) ← readFileInfo c.base f
    infos := infos.insert f fi
    if fi.module != "" then modOf := modOf.insert fi.module f
  -- reachability per program
  let mut reached : Std.HashMap String (Array String) := {}
  let mut totalReach : Std.HashSet String := {}
  for p in progs do
    let mut seen : Std.HashSet String := {}
    let mut queue : List String := [p.root]
    for _ in [0:100000] do
      match queue with
      | [] => pure ()
      | m :: rest =>
        queue := rest
        if !seen.contains m then
          seen := seen.insert m
          match modOf.get? m with
          | none => pure ()
          | some f =>
            for imp in (infos.get? f).map (·.imports) |>.getD #[] do
              match importTarget (fun x => modOf.contains x) imp with
              | some t => queue := t :: queue
              | none => pure ()
    let files := (seen.toList.filterMap fun m => modOf.get? m).toArray.qsort (· < ·)
    reached := reached.insert p.dir files
    for f in files do totalReach := totalReach.insert f
  let mut unresolved : Array (String × String) := #[]
  for f in allWithBuild do
    for imp in ((infos.get? f).map (·.imports)).getD #[] do
      if (importTarget (fun x => modOf.contains x) imp).isNone then unresolved := unresolved.push (f, imp)
  return { files := allWithBuild, progs, uses, infos, reached, totalReach, extra, unresolved }

def census (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let { files := allWithBuild, progs, uses, infos, reached, totalReach, extra, unresolved } := ce
  let all := (allWithBuild.filter fun f => !f.endsWith "/build.nyn")
  let buildFiles := (allWithBuild.filter fun f => f.endsWith "/build.nyn").toList
  -- the report
  let mut md := ""
  md := md ++ "| program | root module | source directories | files compiled | bytes | files reached from the root | bytes reached |\n|---|---|---|---|---|---|---|\n"
  for p in progs do
    let bytes := p.files.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
    let rf := reached.getD p.dir #[]
    let rbytes := rf.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
    md := md ++ s!"| `{p.dir}` | `{p.root}` | {p.srcDirs.size} | {p.files.size} | {bytes} | {rf.size} | {rbytes} |\n"
  let totalBytes := all.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
  let buildBytes := buildFiles.foldl (fun a f => a + ((infos.get? f).map (·.bytes) |>.getD 0)) 0
  md := md ++ s!"\nunique source files {all.size} ({totalBytes} bytes), of which {extra.size} only in the extra directories; build.nyn files {buildFiles.length} ({buildBytes} bytes); reached from some root {totalReach.size}\n"
  md := md ++ s!"imports that name no module of the census: {unresolved.size}
"
  IO.println md
  unless c.md.isEmpty do IO.FS.writeFile c.md md
  unless c.out.isEmpty do
    let mut tsv := "path\tbytes\tmodule\treached\tprograms\n"
    for f in allWithBuild do
      let fi := (infos.get? f).getD { path := f, bytes := 0, module := "", imports := #[] }
      let isBuild := f.endsWith "/build.nyn"
      tsv := tsv ++ s!"{f}\t{fi.bytes}\t{fi.module}\t{if totalReach.contains f then "yes" else if isBuild then "build" else "no"}\t{",".intercalate ((uses.getD f #[]).toList.map fun d => (d.splitOn "/").getLast!)}\n"
    IO.FS.writeFile c.out tsv
  return 0

/-- Parse every census file, require the print to equal the file, count what was found. -/
def check (c : Cfg) : IO UInt32 := do
  let ce ← computeCensus c
  let mut bad : Array String := #[]
  let mut bytes := 0
  let mut files := 0
  let mut kinds : Std.HashMap String Nat := {}
  let mut items := 0
  let mut dupKeys := 0
  let mut tokens := 0
  let mut unknown := 0
  let mut others : Array String := #[]
  let mut dupSample : Array String := #[]
  let mut taken : Std.HashMap String Nat := {}
  for f in ce.files do
    let b ← IO.FS.readBinFile (c.base ++ "/" ++ f)
    let toks := lex b
    let lexed := toks.foldl (fun o t => o ++ t.text) ByteArray.empty
    if lexed != b then bad := bad.push s!"{f}: tokens do not concatenate to the file"
    tokens := tokens + toks.size
    unknown := unknown + (toks.filter fun t => t.kind == kUnknown).size
    let p := parse b
    if p.print != b then bad := bad.push s!"{f}: parts do not print to the file"
    else
      let mut ok := true
      for it in p.items do
        let o := Nodes.print ByteArray.empty (nodesOf it.core)
        if o != it.core then ok := false
        kinds := kinds.insert it.kind (kinds.getD it.kind 0 + 1)
        if it.kind == "other" then others := others.push s!"{f}: {String.fromUTF8! (it.core.extract 0 (min 60 it.core.size))}"
      if !ok then bad := bad.push s!"{f}: a core does not print through its tree"
      else
        files := files + 1
        bytes := bytes + b.size
    items := items + p.items.size
    let (keys, t') := itemKeys (moduleOf f p) p.items taken
    taken := t'
    let dups := keys.filter fun k => (k.splitOn "#").length > 2
    dupKeys := dupKeys + dups.size
    dupSample := dupSample ++ dups
  IO.println s!"check: {ce.files.size} files, {files} round-tripped ({bytes} bytes), mismatches {bad.size}"
  IO.println s!"tokens {tokens}, unknown tokens {unknown}, items {items}, keys numbered for a repeated name {dupKeys}, unresolved imports {ce.unresolved.size}"
  for (k, n) in kinds.toList.toArray.qsort (fun a b => a.1 < b.1) do IO.println s!"  {k}: {n}"
  for d in dupSample.toList.take 25 do IO.println s!"  numbered: {d}"
  for m in bad do IO.println s!"  MISMATCH {m}"
  for o in others.toList.take 20 do IO.println s!"  other: {o}"
  for (f, i) in ce.unresolved.toList.take 20 do IO.println s!"  unresolved import {i} in {f}"
  return if bad.isEmpty then 0 else 1

def main (args : List String) : IO UInt32 :=
  match args with
  | "census" :: r => census (parseArgs r {})
  | "check" :: r => check (parseArgs r {})
  | "ls" :: d :: _ => do
    for e in (← System.FilePath.readDir d) do IO.println e.path
    return 0
  | _ => do IO.eprintln "usage: noema-nyn-syntax census|check|commit|print|link"; return 2

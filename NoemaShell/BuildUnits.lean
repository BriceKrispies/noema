import Noema
import Std.Data.HashMap
/-!
# Build units: who owns each source file (WG-6772, `docs/design/build-units.md`)

A repository is built as units (a TypeScript project's configurations, a C# repository's projects, a Rust
workspace's crates).  A language plugin reports its units and the files each includes; this module decides, once and for
every language, which unit processes which file.  Nothing in it knows what a unit is.

Manifest (text, written by the plugin), one record per line, tab separated:

    unit  NAME  ROOT  FINGERPRINT       a unit; ROOT is its directory relative to the project ("" for the project's own)
    file  PATH                           a file the last unit includes (the same spelling in every unit)

* **Chain.**  The units that include a file, most specific first: the deeper root, then the fewer files, then the name.
  Files with the same chain form a group; groups are ordered by their most specific unit in the same way.
* **Ownership.**  A file is offered to the head of its chain.  A unit that rejects it hands it on to the next one; the last
  one refuses it.  A unit is offered only the files of its group (in rank order, only those the earlier ranks rejected),
  so a unit that includes files another unit owns does not process them, and a unit offered no file is never built.
* **Aliases.**  The fingerprint is a digest of everything that decides a unit's verdicts.  A unit whose fingerprint equals
  that of an earlier unit of its chain gives the verdict of that unit for every file offered to it (they were all rejected
  there), so it is planned as an alias of it (`aliasOf`, a program index) and is not processed again.  An empty
  fingerprint is never an alias.

The plan is JSON: `{"base":".","units":[{"name","programs"}],"programs":[{"unit","unitIndex","group","rank","ranks","aliasOf","files"}]}`:
the units in processing order (the most specific first, so every file's earlier chain members run before its unit) and the
programs, one per unit of each group's chain.
-/
namespace NoemaShell.BuildUnits
open Noema.Json

structure BUnit where
  name : String
  root : String
  fp : String
  files : Array String
  deriving Inhabited

structure Program where
  unit : Nat
  group : Nat
  rank : Nat
  ranks : Nat
  aliasOf : Option Nat
  files : Array String
  deriving Inhabited

/-- Parse a manifest: the units in file order. -/
def parseManifest (text : String) : Except String (Array BUnit) := do
  let mut out : Array BUnit := #[]
  for line in text.splitOn "\n" do
    let l := line.replace "\r" ""
    if l.isEmpty then continue
    match l.splitOn "\t" with
    | ["unit", name, root, fp] => out := out.push { name, root, fp, files := #[] }
    | ["file", path] =>
      if out.isEmpty then throw "a file record before any unit"
      let u := out.back!
      out := out.pop.push { u with files := u.files.push path }
    | _ => throw s!"bad manifest line: {l}"
  return out

def depth (root : String) : Nat := ((root.splitOn "/").filter (· != "")).length

/-- Is unit `a` more specific than unit `b`: the deeper root, then the fewer files, then the name. -/
def moreSpecific (us : Array BUnit) (a b : Nat) : Bool :=
  let ua := us[a]!
  let ub := us[b]!
  let da := depth ua.root
  let db := depth ub.root
  if da != db then da > db
  else if ua.files.size != ub.files.size then ua.files.size < ub.files.size
  else ua.name < ub.name

/-- The units in processing order (the most specific first; every file's chain is a subsequence of it, so a unit's earlier
chain members have run before it) and the programs: one per unit of each group's chain, in processing order of the groups.
A program's `unit` is the unit's position in the returned order. -/
def plan (us0 : Array BUnit) : Array BUnit × Array Program := Id.run do
  let us := ((Array.range us0.size).qsort (moreSpecific us0)).map fun i => us0[i]!
  -- the chain of each file: the units that include it, most specific first
  let mut chains : Std.HashMap String (Array Nat) := {}
  for u in [0:us.size] do
    for f in us[u]!.files do
      chains := chains.insert f ((chains.getD f #[]).push u)
  -- the files of each chain
  let mut groups : Std.HashMap String (Array Nat × Array String) := {}
  for (f, ch) in chains.toList do
    let k := String.intercalate "\n" (ch.toList.map fun u => us[u]!.name)
    let (c, fs) := groups.getD k (ch, #[])
    groups := groups.insert k (c, fs.push f)
  let ordered := groups.toArray.qsort fun (ka, (ca, _)) (kb, (cb, _)) =>
    let a := ca[0]!
    let b := cb[0]!
    if depth us[a]!.root != depth us[b]!.root then depth us[a]!.root > depth us[b]!.root
    else if us[a]!.files.size != us[b]!.files.size then us[a]!.files.size < us[b]!.files.size
    else ka < kb
  let mut progs : Array Program := #[]
  let mut gi := 0
  for (_, (ch, fs)) in ordered do
    let files := fs.qsort (· < ·)
    let base := progs.size
    for r in [0:ch.size] do
      let u := ch[r]!
      let fp := us[u]!.fp
      let mut alias : Option Nat := none
      if !fp.isEmpty then
        for r' in [0:r] do
          if alias.isNone && (us[ch[r']!]!).fp == fp then alias := some (base + r')
      progs := progs.push { unit := u, group := gi, rank := r, ranks := ch.size, aliasOf := alias, files }
    gi := gi + 1
  return (us, progs)

def planJson (us : Array BUnit) (ps : Array Program) : J :=
  let n (k : Nat) : J := .num (Int.ofNat k)
  let idxs := (List.range ps.size)
  .obj [("base", .str "."),
    ("units", .arr ((List.range us.size).map fun u => .obj [
      ("name", .str us[u]!.name),
      ("programs", .arr (idxs.filter (fun i => ps[i]!.unit == u) |>.map n))])),
    ("programs", .arr (ps.toList.map fun p => .obj [
      ("unit", .str us[p.unit]!.name), ("unitIndex", n p.unit), ("group", n p.group), ("rank", n p.rank), ("ranks", n p.ranks),
      ("aliasOf", match p.aliasOf with | some a => n a | none => .null),
      ("files", .arr (p.files.toList.map J.str))]))]

def programLine (us : Array BUnit) (i : Nat) (p : Program) : String :=
  s!"PROGRAM {i} {us[p.unit]!.name} {p.files.size} files rank {p.rank}/{p.ranks} unit {p.unit}" ++
    (match p.aliasOf with | some a => s!" alias {a}" | none => "")

def cli : List String → IO UInt32
  | ["plan", manifest, out] => do
    match parseManifest (← IO.FS.readFile manifest) with
    | .error e => do IO.eprintln s!"noema units plan: {e}"; pure 1
    | .ok us0 =>
      let (us, ps) := plan us0
      IO.FS.writeFile out ((planJson us ps).render ++ "\n")
      let mut i := 0
      for p in ps do
        IO.println (programLine us i p)
        i := i + 1
      pure 0
  | _ => do
    IO.eprintln "noema units plan MANIFEST OUT     the programs of a units manifest: one owner per file, aliases, plan JSON to OUT"
    pure 2

end NoemaShell.BuildUnits

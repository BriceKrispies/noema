import Noema.Query.Datalog.Base
import Noema.Query.Derive
/-!
# Change impact between two snapshots (NM-34)

Two snapshots are two revisions of one store: each holds its own layer 1, resolver rows and last derivation. A
comparison program is a set of rule files whose header says `% compare: base head`; `derive` leaves them out. It reads
every base relation of a snapshot, and every declared head of that snapshot's last derivation, under the side's prefix:
`base_decl`, `head_decl`, `base_sink`, `head_sink`. Pairing is by name: the relations hold the ids each snapshot gives,
and the rules say which ids must agree. The program's exported heads are its answer, printed one row per line as
`relation<TAB>columns`; an exported `unknown_x(Src, Hint)` is printed as `unknown<TAB><file stem>.x<TAB>Src<TAB>Hint`.

Built-ins that read base relations themselves (`eval_string`, `inside`, `data_key`) see neither side; a comparison
program reads rows only.
-/
namespace Noema.Query.Impact
open Noema.Query Noema.Query.Datalog

/-- The sides of a comparison, in the order their rows are made. -/
def sides : List String := ["base", "head"]

/-- The `% compare:` line of a file, if it has one. -/
def compareLine? (text : String) : Option String :=
  (text.splitOn "\n").findSome? fun l =>
    let l := (l.dropEndWhile (· == '\r')).toString.trimAscii.toString
    if l.startsWith "% compare:" then some (l.drop 10).toString.trimAscii.toString else none

/-- A comparison file: `derive` does not load it. -/
def isCompare (text : String) : Bool := (compareLine? text).isSome

/-- The side and the snapshot relation a prefixed relation name reads. -/
def split? (p : String) : Option (String × String) :=
  sides.findSome? fun sd => if p.startsWith (sd ++ "_") then some (sd, (p.drop (sd.length + 1)).toString) else none

#guard split? "base_decl" == some ("base", "decl") && split? "head_sink" == some ("head", "sink") && split? "decl" == none

/-- A comparison program: the rules of its files, and each exported relation with its file. -/
structure Cmp where
  rules : List Rule
  exports : List (String × Derive.RuleFile)

/-- Read the comparison files. A relation defined in two files must be a role (`% roles:`) of one of them. -/
def load (files : List Derive.RuleFile) : Except String Cmp := do
  let mut rules : List Rule := []
  let mut exports : List (String × Derive.RuleFile) := []
  let mut owner : List (String × String) := []
  let roles := files.flatMap fun f => (Derive.header f.text).roles
  for f in files do
    let words := ((compareLine? f.text).getD "").splitOn " " |>.filter (· != "")
    if words != sides then throw s!"impact.compare_header: {f.path}: the header is `% compare: base head`"
    let p ← match parse f.text with
      | .ok p => pure p
      | .error e => throw s!"{f.path}: {e}"
    if !p.queries.isEmpty then throw s!"impact.query: {f.path}: a comparison file has no `?` queries"
    for r in p.rules do
      let h := r.head.pred
      if (split? h).isSome then throw s!"impact.side_head: {f.path}:{r.line}: {h} is a snapshot relation"
      match owner.lookup h with
      | some g => if g != f.path && !roles.contains h then
          throw s!"impact.helper_shared: {f.path}:{r.line}: {h} is defined in {g}; name it in % roles:"
      | none => owner := owner ++ [(h, f.path)]
    rules := rules ++ p.rules
    exports := exports ++ (Derive.header f.text).exports.map (·, f)
  return { rules, exports }

/-- The snapshot relations a program reads from one side, without the prefix. -/
def wanted (p : Cmp) (side : String) : List String :=
  (namedPreds p.rules).filterMap fun q => match split? q with
    | some (sd, r) => if sd == side then some r else none
    | none => none

/-- One side's base relations under its prefix, and the files whose trees could not be read. -/
def sideBase (src : Source) (p : Cmp) (side : String) : List (String × Rel) × List String :=
  let names := wanted p side
  let (b, bad) := baseFor src [{ head := ⟨"q", []⟩, line := 0, body := names.map fun n => .simple (.pos ⟨n, []⟩) }]
  ((b.filter (names.contains ·.1)).map fun (n, r) => (side ++ "_" ++ n, r), bad)

/-- A row as an output line. -/
def line (rel stem : String) (t : Tuple) : String :=
  let cols := t.map fun v => (Val.show v).foldl (fun acc c =>
    if c == '\n' then acc ++ "\\n" else if c == '\r' then acc ++ "\\r" else if c == '\t' then acc ++ "\\t" else acc.push c) ""
  if rel.startsWith "unknown_" then "\t".intercalate (["unknown", stem ++ "." ++ (rel.drop 8).toString] ++ cols)
  else "\t".intercalate (rel :: cols)

/-- Evaluate a program over both sides' relations: each file's output lines, sorted and without repeats. -/
def run (base : List (String × Rel)) (p : Cmp) : Except String (List (Derive.RuleFile × List String)) := do
  let d ← evaluate base { rules := p.rules, queries := [] }
  let files := p.exports.foldl (fun acc (_, f) => if acc.any (·.path == f.path) then acc else acc ++ [f]) []
  return files.map fun f =>
    let ls := (p.exports.filter (·.2.path == f.path)).flatMap fun (rel, _) => (d.rel rel).toList.map (line rel f.stem)
    (f, (ls.eraseDups.mergeSort fun a b => decide (a ≤ b)))

private def demoFile : Derive.RuleFile := ⟨"common/cmp.dl",
  "% compare: base head\n% exports: added, unknown_twice\nadded(X) :- head_x(X), !base_x(X).\nunknown_twice(X, \"n\") :- base_x(X), head_x(X).\n"⟩
private def demoBase : List (String × Rel) :=
  [("base_x", #[[s "a"]]), ("head_x", #[[s "a"], [s "b"]])]

#guard ((load [demoFile]).bind (run demoBase)).toOption.map (·.map (·.2)) ==
  some [["added\tb", "unknown\tcmp.twice\ta\tn"]]
#guard (load [demoFile]).toOption.map (wanted · "head") == some ["x"]
-- a file without the header, or one that defines a snapshot relation, is refused by name
#guard (match load [⟨"a.dl", "p(1).\n"⟩] with | .error e => e.startsWith "impact.compare_header" | .ok _ => false)
#guard (match load [⟨"a.dl", "% compare: base head\nhead_x(1).\n"⟩] with | .error e => e.startsWith "impact.side_head" | .ok _ => false)
#guard (match load [⟨"a.dl", "% compare: base head\nr(1).\n"⟩, ⟨"b.dl", "% compare: base head\nr(2).\n"⟩] with
  | .error e => e.startsWith "impact.helper_shared" | .ok _ => false)
#guard (load [⟨"a.dl", "% compare: base head\n% roles: r\np(X) :- r(X).\n"⟩, ⟨"b.dl", "% compare: base head\nr(2).\n"⟩]).toOption.isSome

end Noema.Query.Impact

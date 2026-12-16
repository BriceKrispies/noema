import Noema.Query.Derived
/-!
# `noema-query reach ENTRY`: an entry point's sinks with their evidence and guards (NM-25)

The rules decide; this only reads their rows and prints them. `rules/common/reach.dl` derives, for every entry point
(`entry`), the functions it reaches (`reaches`), the hops of its shortest walks (`reach_step`) and its sinks (`sink`:
what a reached function reads, writes, consumes or provides, as any rule lowers it); `rules/common/guards.dl` derives the
branch conditions of each site (`guarded`). For each sink of the entry the answer gives:

* the sink, its site and the rule that derived the edge it stands for;
* one shortest chain of hops from the entry to the function that holds it, each hop with its kind, site and guards;
* the guards of the sink's own site.

Every answer ends with its `unresolved` section: the near misses (`derived_unknown`) of the reached functions and the
entry's truncated hops. Pure: the caller gives the rows and the text of a condition node.
-/
namespace Noema.Query.Reach
open Noema.Query

/-- The rows of the declared heads the answer reads, from the last derivation. -/
structure Rows where
  entry : List WRow := []
  reaches : List WRow := []
  steps : List WRow := []
  sinks : List WRow := []
  guarded : List WRow := []
  derived : List DFact := []
  deriving Inhabited

def col (w : WRow) (i : Nat) : String := w.cols.getD i ""

def place (w : WRow) : String := w.at_.file ++ ":" ++ toString w.at_.sl

/-- Whether a function id is the one asked for: the id, its documentation id, or its name without the parameters, in
full or after a `.` or `:`. -/
def names (fn arg : String) : Bool :=
  let bare := (fn.splitOn "(").headD fn
  fn == arg || bare == arg || bare.endsWith ("." ++ arg) || bare.endsWith (":" ++ arg)

#guard names "csharp-roslyn:Shop:M:Shop.Program.Main(System.String[])" "Shop.Program.Main"
#guard names "csharp-roslyn:Shop:M:Shop.Program.Main(System.String[])" "Main" && !names "csharp-roslyn:Shop:M:Shop.Domain" "Main"
#guard names "csharp-roslyn:Shop.Web:M:Program.{Main}$(System.String[])" "Shop.Web:M:Program.{Main}$"

/-- Source text on one line: every run of layout one space. -/
def collapse (s : String) : String :=
  " ".intercalate (((s.map fun c => if c.isWhitespace then ' ' else c).splitOn " ").filter (· != ""))

#guard collapse "a  ==\n   null " == "a == null"

/-- The guards of a site, an OR of ANDs: `when a and !(b) or c`. -/
def guardText (gs : List WRow) (text : String → String) (site : String) : Option String :=
  let mine := gs.filter (col · 4 == site)
  if mine.isEmpty then none else
  let alts := (mine.map (col · 1)).eraseDups.mergeSort fun a b => decide (a.toNat?.getD 0 ≤ b.toNat?.getD 0)
  let conj (a : String) : String :=
    let cs := (mine.filter (col · 1 == a)).map fun w =>
      let t := text (col w 2)
      if col w 3 == "1" then t else "!(" ++ t ++ ")"
    " and ".intercalate cs.eraseDups
  some ("when " ++ " or ".intercalate (alts.map conj))

/-- One shortest chain of hops from the entry to `fn`, entry first, walking back over the steps whose depth falls by
one each time. -/
def chain (steps : List WRow) (e fn : String) : List WRow := Id.run do
  let mut out : List WRow := []
  let mut cur := fn
  for _ in [0:steps.length + 1] do
    if cur == e then break
    match steps.find? (col · 2 == cur) with
    | none => break
    | some s =>
      out := s :: out
      cur := col s 1
  return out

/-- The answer for every entry the argument names. -/
def answer (r : Rows) (text : String → String) (arg : String) : List String := Id.run do
  let es := r.entry.filter fun w => names (col w 0) arg || col w 2 == arg
  if es.isEmpty then return [s!"reach: no entry point named `{arg}` (rules/common/entry.dl)"]
  let mut out : Array String := #[]
  for e in (es.map (col · 0)).eraseDups do
    let at_ := es.filter (col · 0 == e)
    for w in at_ do
      out := out.push s!"entry {e}  {col w 1}  {col w 2}  {place w}"
    let reached := r.reaches.filter (col · 0 == e)
    let fns := (reached.map (col · 1)).eraseDups
    let deepest := reached.foldl (fun m w => max m ((col w 2).toNat?.getD 0)) 0
    let bus := reached.foldl (fun m w => max m ((col w 3).toNat?.getD 0)) 0
    out := out.push s!"  reaches {fns.length} functions, at most {deepest} hops and {bus} keyed hops away"
    let steps := r.steps.filter (col · 0 == e)
    let sinks := (r.sinks.filter (col · 0 == e)).mergeSort fun a b =>
      decide (col a 1 ++ " " ++ col a 2 ++ place a ≤ col b 1 ++ " " ++ col b 2 ++ place b)
    for s in sinks do
      let (kind, target, fn) := (col s 1, col s 2, col s 3)
      out := out.push s!"sink {kind} {target}"
      let by_ := r.derived.filter fun d => match d.fact with
        | .edge rel a b _ at_ => rel == kind && a == fn && b == target && at_.file == s.at_.file && at_.sl == s.at_.sl
        | _ => false
      out := out.push s!"  at {place s} in {fn}"
      for d in by_ do out := out.push s!"  derived by {(d.how.splitOn "@").headD d.how}"
      if let some g := guardText r.guarded text (col s 4) then out := out.push s!"  {g}"
      out := out.push "  path"
      for h in chain steps e fn do
        out := out.push s!"    {col h 1} -{col h 3}-> {col h 2}  at {place h}"
        if let some g := guardText r.guarded text (col h 5) then out := out.push s!"      {g}"
    if sinks.isEmpty then out := out.push "  no sinks"
    -- near misses of the reached functions and the entry's truncated hops
    let unk := r.derived.filterMap fun d => match d.fact with
      | .unknown rel src hint reason at_ =>
        if (rel == "truncated" && src == e) || (rel != "truncated" && fns.contains src) then
          some s!"  {reason}  {src}  {hint}  {at_.file}:{at_.sl}"
        else none
      | _ => none
    out := out.push "unresolved"
    for u in unk.eraseDups do out := out.push u
  return out.toList

private def wrow (rel : String) (cols : List String) (file : String) (line : Nat) : WRow :=
  ⟨rel, cols, "q.ruleset:0", "rule:x.dl:1@q.rule:0", ⟨"syn.file:r:" ++ file, file, line, 1, line, 9⟩⟩

private def demo : Rows := {
  entry := [wrow "entry" ["cs:Main", "main", "cs:Program", "p.cs#3"] "p.cs" 3]
  reaches := [wrow "reaches" ["cs:Main", "cs:Main", "0", "0", "p.cs#3"] "p.cs" 3,
              wrow "reaches" ["cs:Main", "cs:Load", "1", "0", "a.cs#5"] "a.cs" 5]
  steps := [wrow "reach_step" ["cs:Main", "cs:Main", "cs:Load", "call", "1", "p.cs#9"] "p.cs" 7]
  sinks := [wrow "sink" ["cs:Main", "consumes", "ffi:load", "cs:Load", "a.cs#6"] "a.cs" 6]
  guarded := [wrow "guarded" ["cs:Main", "0", "p.cs#8", "0", "p.cs#9"] "p.cs" 7]
  derived := [⟨.edge "consumes" "cs:Load" "ffi:load" "rule:ffi.dl:4@q.rule:1" ⟨"syn.file:r:a.cs", "a.cs", 6, 1, 6, 9⟩,
    "q.ruleset:0", "rule:ffi.dl:4@q.rule:1"⟩] }

#guard answer demo (fun n => if n == "p.cs#8" then "quiet" else n) "Main" == [
  "entry cs:Main  main  cs:Program  p.cs:3",
  "  reaches 2 functions, at most 1 hops and 0 keyed hops away",
  "sink consumes ffi:load",
  "  at a.cs:6 in cs:Load",
  "  derived by rule:ffi.dl:4",
  "  path",
  "    cs:Main -call-> cs:Load  at p.cs:7",
  "      when !(quiet)",
  "unresolved"]
#guard answer demo id "Nothing" == ["reach: no entry point named `Nothing` (rules/common/entry.dl)"]

end Noema.Query.Reach

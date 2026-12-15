import Noema.Query.Datalog.Eval
import Noema.Query.Census
import Noema.Graph.Hash
/-!
# Datalog over the query index: the base relations

The relations a program reads, taken from the index of one snapshot and the tokens of its layer-1 trees
(`docs/design/query-datalog.md`). Pure: the tokens of a file are given by the caller.
-/
namespace Noema.Query.Datalog
open Noema.Query Noema.Hash

/-- The last part of a construct key: its name as written in the source, without a `#n` duplicate mark. -/
def shortName (key : String) : String :=
  let k := (key.splitOn "#").headD key
  let a := (k.splitOn ":").getLastD k
  (a.splitOn ".").getLastD a

/-- The SHA-256 of a construct's tokens (comments and layout are not tokens), with every token equal to its own short
name left out, so two copies under different names, recursive ones included, agree. -/
def bodyHash (c : Construct) (toks : Array Tok) : String :=
  let sn := shortName c.key
  let kept := toks.filter fun t =>
    posLe (c.sl, c.sc) (t.sl, t.sc) && posLe (t.el, t.ec) (c.el, c.ec) && t.text != sn
  sha256HexBA ("\n".intercalate (kept.toList.map (·.text))).toUTF8

def s (x : String) : Val := .str x

/-- Every base relation of an index. -/
def baseRelations (ix : Index) (toksOf : String → Option (Array Tok)) : List (String × Rel) :=
  let constructs := ix.constructs.map fun c => [s c.name, s c.kind, s c.file, .nat c.sl, .nat c.el]
  let facts := ix.facts.filterMap fun
    | .edge rel src dst how a => some [s rel, s src, s dst, s how, s a.file, .nat a.sl]
    | .unknown .. => none
  let unknowns := ix.facts.filterMap fun
    | .unknown rel src hint reason a => some [s rel, s src, s hint, s reason, s a.file, .nat a.sl]
    | .edge .. => none
  let sites := ix.facts.map fun f =>
    let a := f.site
    let (target, evidence, status) := match f with
      | .edge _ _ dst how _ => (dst, how, "resolved")
      | .unknown _ _ hint reason _ => (hint, reason, "unknown")
    [s f.rel, s f.src, s target, s evidence, s status, s a.file, .nat a.sl, .nat a.sc, .nat a.el, .nat a.ec]
  let byFile : Std.HashMap String (Array Construct) := ix.constructs.foldl (fun m c =>
    if c.file.isEmpty || c.sl == 0 then m else m.insert c.file ((m.getD c.file #[]).push c)) {}
  let bodies := byFile.fold (fun acc file cs =>
    match toksOf file with
    | none => acc
    | some toks => cs.foldl (fun acc c => acc.push [s c.name, s (bodyHash c toks)]) acc) #[]
  [("construct", constructs), ("fact", facts), ("unknown", unknowns), ("body", bodies),
   ("fact_span", sites), ("file", ix.files.map fun f => [s f])]

/-- Rules every program starts with. -/
def prelude : String := "
calls(A, B) :- fact(\"calls\", A, B, _, _, _).
effect(A, E) :- fact(\"effect\", A, E, _, _, _).
consumes(A, E) :- fact(\"consumes\", A, E, _, _, _).
provides(A, E) :- fact(\"provides\", A, E, _, _, _).
reads(A, X) :- fact(\"reads\", A, X, _, _, _).
writes(A, X) :- fact(\"writes\", A, X, _, _, _).
lines(F, L) :- construct(F, _, _, S, E), S > 0, L = E - S + 1.
"

/-- Parse a program after the prelude, evaluate it over the base relations, and give each query's rows. -/
def run (base : List (String × Rel)) (text : String) : Except String (List (Query × List Tuple)) := do
  let pre ← parse prelude
  let p ← parse text
  let prog : Program := { rules := pre.rules ++ p.rules, queries := p.queries }
  let d ← evaluate base prog
  return prog.queries.map fun q => (q, answer d q)

private def demo : List (String × Rel) :=
  [("construct", #[[s "f", s "fn", s "a.ts", .nat 1, .nat 3], [s "g", s "fn", s "b.ts", .nat 1, .nat 9],
                   [s "h", s "fn", s "b.ts", .nat 10, .nat 12]]),
   ("fact", #[[s "calls", s "g", s "f", s "", s "b.ts", .nat 2], [s "calls", s "h", s "f", s "", s "b.ts", .nat 11]]),
   ("unknown", #[]), ("body", #[[s "f", s "x"], [s "h", s "x"]]), ("file", #[[s "a.ts"], [s "b.ts"]])]

#guard (run demo "hot(F, N) :- construct(F, _, _, _, _), N = count A : (calls(A, F)), N > 0. ? hot(F, N).").toOption.map
  (·.map fun (_, rows) => rows.map Tuple.line) == some [["f\t2"]]
#guard (run demo "dup(A, B) :- body(A, H), body(B, H), A < B. ? dup(A, B).").toOption.map
  (·.map fun (_, rows) => rows.map Tuple.line) == some [["f\th"]]
#guard (run demo "long(F, L) :- lines(F, L), L > 5. ? long(F, L).").toOption.map
  (·.map fun (_, rows) => rows.map Tuple.line) == some [["g\t9"]]
#guard shortName "ts:src/a.ts:Outer.inner#2" == "inner"

end Noema.Query.Datalog

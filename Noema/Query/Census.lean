import Noema.Query.Nodes
import Noema.Query.Engine
/-!
# What the store holds about a file, and where a set of numbers occurs (WG-6553)

Two questions of the gap report, answered from the index and the stored layer-1 trees only:

* `fileCensus`: for each file of layer 1, the form it is stored in (a tree or kept as bytes), the constructs of each
  dialect that lie in it and the facts and unknowns whose site is in it.  A scenario that names a file is judged by this
  line: no construct and no fact means the model holds the file's bytes and nothing of its meaning.
* `literalHits`: where numeric literals occur.  A question is a list of alternatives (`15`, `100`, `120|1.2`); a construct
  holds the answer when its extent holds a literal of every alternative.  A number inside a string literal counts and is
  marked, because a string that code evaluates at run time is code.  The hits are the innermost such constructs; a file with
  tokens that answer the question but no construct holding them gives the smallest window of lines that does, with the
  file as the source.  Comments are not searched.

Everything here is pure and names no language.
-/
namespace Noema.Query
open Noema Noema.Layer1

private def isDigit (c : Char) : Bool := '0' ≤ c && c ≤ '9'

/-- The number a token starts with: digits, `_` dropped, and one `.` followed by digits (a type suffix or a hexadecimal prefix ends it). -/
def numLit? (s : String) : Option String :=
  match s.toList with
  | c :: _ =>
    if !isDigit c then none else
      let cs := s.toList
      let (a, rest) := cs.span fun x => isDigit x || x == '_'
      let a := a.filter (· != '_')
      let frac : List Char :=
        match rest with
        | '.' :: r => if (r.head?.map isDigit).getD false then '.' :: r.takeWhile isDigit else []
        | _ => []
      some (String.ofList (a ++ frac))
  | [] => none

/-- The numbers written inside a text (a string literal's content): maximal digit runs, with a fraction, that are not part of a word. -/
def numbersIn (s : String) : List String :=
  go (s.length + 1) s.toList ' ' []
where
  go : Nat → List Char → Char → List String → List String
    | 0, _, _, acc => acc.reverse
    | _, [], _, acc => acc.reverse
    | f + 1, c :: rest, prev, acc =>
      if isDigit c && !(prev.isAlpha || isDigit prev || prev == '_') then
        let (ds, r1) := (c :: rest).span isDigit
        let (frac, r2) : List Char × List Char :=
          match r1 with
          | '.' :: r => if (r.head?.map isDigit).getD false then ('.' :: r.takeWhile isDigit, r.dropWhile isDigit) else ([], r1)
          | _ => ([], r1)
        let whole := ds ++ frac
        let wordy := match r2 with | x :: _ => x.isAlpha || x == '_' | [] => false
        go f r2 (whole.getLast?.getD ' ') (if wordy then acc else String.ofList whole :: acc)
      else go f rest c acc

/-- A number written in the code: its value, whether it is inside a string, and where. -/
structure Lit where
  value : String
  inString : Bool
  sl : Nat
  sc : Nat
  el : Nat
  ec : Nat
  deriving Repr, Inhabited

private def isCommentText (t : String) : Bool :=
  t.startsWith "//" || t.startsWith "#" || t.startsWith "/*" || t.startsWith "--" || t.startsWith "<!--"

/-- The numbers of a file's tokens, in source order: a token that starts with a digit, or the numbers inside any other
token that is not a comment (a string's content). -/
def tokenLits (toks : Array Tok) : Array Lit := Id.run do
  let mut out : Array Lit := #[]
  for t in toks do
    match numLit? t.text with
    | some v => out := out.push ⟨v, false, t.sl, t.sc, t.el, t.ec⟩
    | none =>
      if t.text.length > 2 && !isCommentText t.text then
        for v in numbersIn t.text do out := out.push ⟨v, true, t.sl, t.sc, t.el, t.ec⟩
  return out


/-- Whether the literals `ls` answer the question: each alternative list has a literal among them. -/
def answers (qs : List (List String)) (ls : Array Lit) : Bool :=
  qs.all fun alts => ls.any fun l => alts.contains l.value

def inString (qs : List (List String)) (ls : Array Lit) : Bool :=
  qs.any fun alts => ls.any fun l => l.inString && alts.contains l.value

/-- The literals of `ls` inside a span. -/
def litsIn (ls : Array Lit) (sl sc el ec : Nat) : Array Lit :=
  ls.filter fun l => posLe (sl, sc) (l.sl, l.sc) && posLe (l.el, l.ec) (el, ec)

/-- The smallest window of lines of a file that answers the question, as `(first line, last line)`, over windows of at most
`span` lines. -/
def smallestWindow (qs : List (List String)) (ls : Array Lit) (span : Nat) : Option (Nat × Nat) := Id.run do
  let wanted (l : Lit) : Bool := qs.any (·.contains l.value)
  let mut best : Option (Nat × Nat) := none
  for a in ls do
    if wanted a then
      let w := ls.filter fun l => l.sl ≥ a.sl && l.el ≤ a.sl + span
      if answers qs w then
        let last := (w.foldl (fun m l => if wanted l && m < l.el then l.el else m) a.sl)
        let cand := (a.sl, last)
        match best with
        | none => best := some cand
        | some b => if cand.2 - cand.1 < b.2 - b.1 then best := some cand
  return best

/-- The answer to a question about numbers: `toksOf path` is the tokens of a stored file (`none` when the file is kept as bytes). -/
def literalHits (ix : Index) (toksOf : String → Option (Array Tok)) (qs : List (List String)) : List String := Id.run do
  let mut out : List String := []
  let mut raw : List String := []
  let files := (sortStrings ix.files.toList)
  for p in files do
    match toksOf p with
    | none => pure ()
    | some toks =>
      let ls := tokenLits toks
      if answers qs ls then
        let cs := ix.constructs.toList.filter fun c => c.file == p && c.sl > 0
        let holding := cs.filter fun c => answers qs (litsIn ls c.sl c.sc c.el c.ec)
        -- the innermost: no other holding construct lies inside it
        let inner := holding.filter fun c => !(holding.any fun d =>
          d.name != c.name && posLe (c.sl, c.sc) (d.sl, d.sc) && posLe (d.el, d.ec) (c.el, c.ec) && (d.sl, d.sc, d.el, d.ec) != (c.sl, c.sc, c.el, c.ec))
        if inner.isEmpty then
          match smallestWindow qs ls 24 with
          | some (a, b) =>
            let ms := ls.filter fun l => l.sl ≥ a && l.el ≤ b
            let mark := if inString qs ms then "  [a number inside a string literal]" else ""
            out := out ++ [s!"  file:{p}  {p}:{a}-{b}  (no construct of the store holds it){mark}"]
          | none => pure ()
        else
          for c in inner do
            let ms := litsIn ls c.sl c.sc c.el c.ec
            let mark := if inString qs ms then "  [a number inside a string literal]" else ""
            out := out ++ [s!"  {c.name}  {p}:{c.sl}:{c.sc}-{c.el}:{c.ec}{mark}"]
  for p in files do
    if (toksOf p).isNone then raw := raw ++ [p]
  let found := dedup out
  let head := s!"constructs holding numbers {" and ".intercalate (qs.map fun a => "|".intercalate a)} ({found.length}):"
  return head :: (if found.isEmpty then ["  none found"] else found)
    ++ [s!"unresolved: {raw.length} files are kept as bytes and were not searched"]

/-- One line per file of layer 1: `path TAB form TAB constructs TAB facts TAB unknowns`, where the constructs are `dialect=n` joined by `,`. -/
def fileCensus (ix : Index) (formOf : String → String) : List String :=
  (sortStrings ix.files.toList).map fun p =>
    let cs := ix.constructs.toList.filter (·.file == p)
    let ds := dedup (cs.map (·.dialect))
    let cstr := ",".intercalate (ds.map fun d => s!"{d}={(cs.filter (·.dialect == d)).length}")
    let facts := ix.facts.toList.filter fun f => f.site.file == p
    let unk := facts.filter fun f => match f with | .unknown .. => true | _ => false
    s!"{p}\t{formOf p}\t{cstr}\t{facts.length - unk.length}\t{unk.length}"

end Noema.Query

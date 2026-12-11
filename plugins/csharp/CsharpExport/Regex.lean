import Noema.Lib.Regex.Run
/-!
# The .NET dialect of the shared regular-expression engine (WG-6696)

`System.Text.RegularExpressions` over `Noema.Regex`: the parser of the .NET pattern syntax into the shared form
(`Noema.Regex.Node`), and the operations of `Regex` over the engine's `scan` (`Noema.Regex.Run`). The engine is the one
the JavaScript dialect uses (WG-6621); only the syntax, the `Params` and the loops below are .NET.

Domain. Pattern and input are ASCII (every code unit below 128): the classes `\\d`, `\\w`, `\\s`, the case mapping of
`IgnoreCase` and `\\b` are then the ASCII sets, which the agreement checks character by character against the runtime. A
non-ASCII pattern or input is refused by name (`regex.refused.non-ascii`), never matched approximately.

Supported syntax: literals and the escapes `\\t \\n \\r \\f \\v \\a \\e \\0 \\xHH \\uHHHH`, escaped punctuation, `.`, `^`, `$`,
`\\A \\z \\Z \\b \\B`, `\\d \\D \\w \\W \\s \\S`, classes (ranges, negation, class escapes), alternation, capturing and
non-capturing groups, lookahead, inline and scoped options `i m s`, backreferences `\\1`..`\\9`, and the quantifiers
`* + ? {n} {n,} {n,m}` with their lazy forms. The options `IgnoreCase`, `Multiline`, `Singleline`, `Compiled` and
`CultureInvariant`. Everything else is refused by name: named groups, lookbehind, atomic groups, conditionals, comments,
class subtraction, Unicode categories, `\\G`, `\\k`, `\\p`, `\\c`, octal escapes, the options `ExplicitCapture`,
`IgnorePatternWhitespace`, `RightToLeft`, `ECMAScript` and `NonBacktracking`, a quantified assertion, a repeated group that
can match the empty string (the runtime's empty-iteration rule differs from the engine's), and a backreference under
`IgnoreCase`.

The differences of .NET from the ECMAScript the engine was first written for are parameters or parse results: a
backreference to a group that did not take part fails (`unsetBackrefFails`), `$` also matches before a final line feed
(`dollarFinalNewline`), `.` and the line anchors know only `\\n` (`lineEnd`), and a repetition does not reset the groups
it contains (the parser gives the repetition no group list).
-/
namespace CsharpExport.Rx

open Noema Noema.Regex Noema.Regex.Run

/-- A parse failure: the pattern is invalid (the runtime throws `RegexParseException`), or the construct is outside the
dialect model and refused by name. -/
inductive PErr where
  | invalid (msg : String)
  | refused (name : String)

abbrev R := Except PErr

/-- The parameters of the .NET dialect (see the module comment). -/
def params : Params :=
  { digit := [(48, 57)], word := [(48, 57), (65, 90), (95, 95), (97, 122)], space := [(9, 13), (32, 32)],
    lineEnd := [(10, 10)], dollarFinalNewline := true, unsetBackrefFails := true, fold := false, unitBits := 16 }

/-- The prefix of the engine's definitions in the program that runs it. -/
def pre : String := "net.regex"

def prog : Program := Noema.Regex.Run.program params pre

/-- The mutant engine of the mutation fixture: greedy and lazy quantifiers exchanged. -/
def progMutant : Program := Noema.Regex.Run.program params pre true

structure Fl where
  ic : Bool := false
  ml : Bool := false
  sl : Bool := false

structure PS where
  gc : Nat := 0
  maxRef : Nat := 0
  fl : Fl := {}

def isDig (u : Nat) : Bool := 48 ≤ u && u ≤ 57
def isLetter (u : Nat) : Bool := (65 ≤ u && u ≤ 90) || (97 ≤ u && u ≤ 122)
def hexVal? (u : Nat) : Option Nat :=
  if 48 ≤ u && u ≤ 57 then some (u - 48) else if 65 ≤ u && u ≤ 70 then some (u - 55)
  else if 97 ≤ u && u ≤ 102 then some (u - 87) else none

def invalid {α : Type} (m : String) : R α := .error (.invalid m)
def refuse {α : Type} (n : String) : R α := .error (.refused ("regex.refused." ++ n))

/-- Whether the node can match the empty string (a zero-width assertion can). -/
def nullable : Node → Bool
  | .empty => true
  | .char _ => false
  | .any _ => false
  | .set _ _ => false
  | .seq xs => xs.attach.all fun ⟨x, _⟩ => nullable x
  | .alt xs => xs.attach.any fun ⟨x, _⟩ => nullable x
  | .group _ n => nullable n
  | .rep _ mn _ _ n => mn == 0 || nullable n
  | .bol _ => true
  | .eol _ => true
  | .wordb _ => true
  | .look _ _ => true
  | .backref _ => true

def foldNode (st : PS) (n : Node) : R Node :=
  if st.fl.ic then
    match n.fold with
    | .ok m => pure m
    | .error e => .error (.refused e)
  else pure n

def charNode (st : PS) (u : Nat) : R Node := foldNode st (.char u)

/-- The class of a letter after a backslash, when it is one: `d D w W s S`. -/
def classEscape? (u : Nat) : Option (Kind × Bool) :=
  match u with
  | 100 => some (.digit, false) | 68 => some (.digit, true)
  | 119 => some (.word, false) | 87 => some (.word, true)
  | 115 => some (.space, false) | 83 => some (.space, true)
  | _ => none

/-- The character a simple escape letter stands for. -/
def simpleEscape? (u : Nat) : Option Nat :=
  match u with
  | 116 => some 9 | 110 => some 10 | 114 => some 13 | 102 => some 12 | 118 => some 11 | 97 => some 7 | 101 => some 27
  | _ => none

/-- A hex escape `\\xHH` or `\\uHHHH` after the letter: the value and the rest. -/
def hexEscape (digits : Nat) (cs : List Nat) : R (Nat × List Nat) :=
  let ds := cs.take digits
  if ds.length != digits then invalid "Insufficient hexadecimal digits"
  else match ds.mapM hexVal? with
    | some vs => pure (vs.foldl (fun a v => a * 16 + v) 0, cs.drop digits)
    | none => invalid "Insufficient hexadecimal digits"

/-- The escape after a backslash inside or outside a class that stands for one character, with the rest. -/
def charEscape (cs : List Nat) : R (Nat × List Nat) :=
  match cs with
  | [] => invalid "Illegal \\ at end of pattern"
  | u :: rest =>
    match simpleEscape? u with
    | some c => pure (c, rest)
    | none =>
      if u == 120 then hexEscape 2 rest
      else if u == 117 then hexEscape 4 rest
      else if isLetter u || isDig u || u == 95 then refuse s!"escape-{String.singleton (Char.ofNat u)}"
      else if u < 128 then pure (u, rest)
      else refuse "non-ascii"

/-- Whether the text starts a counted quantifier `{n}`, `{n,}` or `{n,m}`; its bounds and the rest. -/
def counted? (cs : List Nat) : Option (Nat × Option Nat × List Nat) :=
  match cs with
  | 123 :: rest =>
    let ds := rest.takeWhile isDig
    if ds.isEmpty then none else
    let after := rest.drop ds.length
    let num := ds.foldl (fun a d => a * 10 + (d - 48)) 0
    match after with
    | 125 :: r => some (num, some num, r)
    | 44 :: 125 :: r => some (num, none, r)
    | 44 :: more =>
      let ds2 := more.takeWhile isDig
      if ds2.isEmpty then none else
      match more.drop ds2.length with
      | 125 :: r => some (num, some (ds2.foldl (fun a d => a * 10 + (d - 48)) 0), r)
      | _ => none
    | _ => none
  | _ => none

/-- A quantifier after an atom: the bounds, and whether it is lazy, with the rest. -/
def quantifier? (cs : List Nat) : R (Option (Nat × Option Nat × Bool × List Nat)) :=
  let q : Option (Nat × Option Nat × List Nat) :=
    match cs with
    | 42 :: r => some (0, none, r)
    | 43 :: r => some (1, none, r)
    | 63 :: r => some (0, some 1, r)
    | _ => counted? cs
  match q with
  | none => pure none
  | some (mn, mx, rest) =>
    if mn > 1000 || mx.getD 0 > 1000 then refuse "repeat-count"
    else if mx.any (fun m => mn > m) then invalid "Illegal {x,y} with x > y"
    else
      let lz : Bool × List Nat := match rest with
        | 63 :: r => (true, r)
        | r => (false, r)
      let nested := match lz.2 with
        | 42 :: _ | 43 :: _ | 63 :: _ => true
        | r => (counted? r).isSome
      if nested then invalid "Nested quantifier" else pure (some (mn, mx, lz.1, lz.2))

mutual
/-- The items of a character class; `cs` starts after the `[`. -/
def classItems : Nat → PS → List Nat → List Item → Bool → R (List Item × List Nat)
  | 0, _, _, _, _ => refuse "pattern-too-deep"
  | fuel + 1, st, cs, acc, first =>
    match cs with
    | [] => invalid "Unterminated [] set"
    | 93 :: rest => if first then classItems fuel st rest (acc ++ [.range 93 93]) false else pure (acc, rest)
    | 91 :: 58 :: _ => refuse "posix-class"
    | 45 :: 91 :: _ => if acc.isEmpty then classItems fuel st (91 :: cs.drop 2) (acc ++ [.range 45 45]) false else refuse "class-subtraction"
    | 92 :: rest =>
      match rest with
      | [] => invalid "Illegal backslash at end of pattern"
      | u :: rest2 =>
        match classEscape? u with
        | some (k, neg) =>
          -- a class escape as the start of a range is outside the dialect
          match rest2 with
          | 45 :: x :: _ => if x != 93 then refuse "class-escape-range" else classItems fuel st rest2 (acc ++ [.cls k neg]) false
          | _ => classItems fuel st rest2 (acc ++ [.cls k neg]) false
        | none =>
          if u == 98 then rangeFrom fuel st 8 rest2 acc
          else if u == 112 || u == 80 then refuse "unicode-category"
          else if isDig u then refuse "octal-escape"
          else do
            let (c, rest3) ← charEscape rest
            rangeFrom fuel st c rest3 acc
    | u :: rest =>
      if u ≥ 128 then refuse "non-ascii" else rangeFrom fuel st u rest acc

/-- After a single character `lo`: a range `lo-hi` when a hyphen and a character follow. -/
def rangeFrom : Nat → PS → Nat → List Nat → List Item → R (List Item × List Nat)
  | 0, _, _, _, _ => refuse "pattern-too-deep"
  | f + 1, st, lo, rest, acc =>
    match rest with
    | 45 :: 91 :: _ => refuse "class-subtraction"
    | 45 :: 93 :: _ => classItems f st rest (acc ++ [.range lo lo]) false
    | 45 :: hiStart =>
      match hiStart with
      | [] => invalid "Unterminated [] set"
      | 92 :: esc =>
        match esc with
        | [] => invalid "Illegal backslash at end of pattern"
        | u :: esc2 =>
          if (classEscape? u).isSome then refuse "class-escape-range"
          else if u == 98 then
            (if lo > 8 then invalid "[x-y] range in reverse order"
             else classItems f st esc2 (acc ++ [.range lo 8]) false)
          else do
            let (hi, r2) ← charEscape esc
            if lo > hi then invalid "[x-y] range in reverse order"
            else classItems f st r2 (acc ++ [.range lo hi]) false
      | hi :: r2 =>
        if hi ≥ 128 then refuse "non-ascii"
        else if lo > hi then invalid "[x-y] range in reverse order"
        else classItems f st r2 (acc ++ [.range lo hi]) false
    | _ => classItems f st rest (acc ++ [.range lo lo]) false
end

/-- A character class after `[`: the set node and the rest. -/
def classNode (fuel : Nat) (st : PS) (cs : List Nat) : R (Node × List Nat) := do
  let (neg, cs1) := match cs with
    | 94 :: r => (true, r)
    | r => (false, r)
  let (items, rest) ← classItems fuel st cs1 [] true
  let n ← foldNode st (.set neg items)
  pure (n, rest)

/-- Parses the flags of `(?imsx-imsx` after the question mark: the new flags and the rest, which starts at `)` or `:`. -/
def optionFlags (fl : Fl) : Nat → List Nat → Bool → R (Fl × List Nat)
  | 0, _, _ => refuse "pattern-too-deep"
  | f + 1, cs, off =>
    match cs with
    | 105 :: r => optionFlags { fl with ic := !off } f r off
    | 109 :: r => optionFlags { fl with ml := !off } f r off
    | 115 :: r => optionFlags { fl with sl := !off } f r off
    | 45 :: r => optionFlags fl f r true
    | 110 :: _ | 120 :: _ => refuse "inline-option-n-or-x"
    | 41 :: _ | 58 :: _ => pure (fl, cs)
    | _ => invalid "Unrecognized grouping construct"

mutual
/-- An alternation until `)` or the end: the node, the rest and the state (the flags are the group's: the caller
restores them). -/
def parseAlt : Nat → PS → List Nat → R (Node × List Nat × PS)
  | 0, _, _ => refuse "pattern-too-deep"
  | f + 1, st, cs => do
    let (first, rest, st1) ← parseSeq f st cs []
    match rest with
    | 124 :: more => do
        let (alts, rest2, st2) ← altTail f st1 more [first]
        pure (.alt alts, rest2, st2)
    | _ => pure (first, rest, st1)

def altTail : Nat → PS → List Nat → List Node → R (List Node × List Nat × PS)
  | 0, _, _, _ => refuse "pattern-too-deep"
  | f + 1, st, cs, acc => do
    let (n, rest, st1) ← parseSeq f st cs []
    match rest with
    | 124 :: more => altTail f st1 more (acc ++ [n])
    | _ => pure (acc ++ [n], rest, st1)

/-- A sequence of quantified atoms until `|`, `)` or the end. -/
def parseSeq : Nat → PS → List Nat → List Node → R (Node × List Nat × PS)
  | 0, _, _, _ => refuse "pattern-too-deep"
  | f + 1, st, cs, acc =>
    match cs with
    | [] => pure (mkSeq acc, [], st)
    | 124 :: _ => pure (mkSeq acc, cs, st)
    | 41 :: _ => pure (mkSeq acc, cs, st)
    | _ => do
      let (n, quantifiable, rest, st1) ← parseAtom f st cs
      match ← quantifier? rest with
      | none => parseSeq f st1 rest (acc ++ [n])
      | some (mn, mx, lazy, rest2) =>
        if !quantifiable then refuse "quantified-assertion"
        else if nullable n then refuse "empty-iteration"
        else parseSeq f st1 rest2 (acc ++ [.rep lazy mn mx [] n])

def mkSeq (xs : List Node) : Node :=
  match xs with
  | [] => .empty
  | [x] => x
  | _ => .seq xs

/-- One atom: its node, whether a quantifier may follow it, the rest and the state. -/
def parseAtom : Nat → PS → List Nat → R (Node × Bool × List Nat × PS)
  | 0, _, _ => refuse "pattern-too-deep"
  | f + 1, st, cs =>
    match cs with
    | [] => invalid "internal"
    | 40 :: rest => parseGroup f st rest
    | 91 :: rest => do
        let (n, r) ← classNode f st rest
        pure (n, true, r, st)
    | 46 :: rest => pure (.any st.fl.sl, true, rest, st)
    | 94 :: rest => pure (.bol st.fl.ml, false, rest, st)
    | 36 :: rest => pure (.eol st.fl.ml, false, rest, st)
    | 92 :: rest => parseEscape st rest
    | 42 :: _ | 43 :: _ | 63 :: _ => invalid "Quantifier following nothing"
    | 123 :: _ =>
        if (counted? cs).isSome then invalid "Quantifier following nothing"
        else do
          let n ← charNode st 123
          pure (n, true, cs.drop 1, st)
    | u :: rest =>
        if u ≥ 128 then refuse "non-ascii" else do
          let n ← charNode st u
          pure (n, true, rest, st)

def refExit (st : PS) (i : Nat) (rest : List Nat) : R (Node × Bool × List Nat × PS) :=
  if st.fl.ic then refuse "backref-ignorecase"
  else pure (.backref i, true, rest, { st with maxRef := max st.maxRef i })

/-- An escape outside a class (after the backslash). -/
def parseEscape (st : PS) (cs : List Nat) : R (Node × Bool × List Nat × PS) :=
  match cs with
  | [] => invalid "Illegal \\ at end of pattern"
  | u :: rest =>
    match classEscape? u with
    | some (k, neg) => do
        let n ← foldNode st (.set false [.cls k neg])
        pure (n, true, rest, st)
    | none =>
      if u == 98 then pure (.wordb false, false, rest, st)
      else if u == 66 then pure (.wordb true, false, rest, st)
      else if u == 65 then pure (.bol false, false, rest, st)
      else if u == 122 then pure (.look true (.any true), false, rest, st)
      else if u == 90 then pure (.eol false, false, rest, st)
      else if u == 71 then refuse "escape-G"
      else if u == 107 then refuse "named-backreference"
      else if u == 112 || u == 80 then refuse "unicode-category"
      else if u == 99 then refuse "control-escape"
      else if u == 48 then
        match rest with
        | d :: _ => if isDig d then refuse "octal-escape" else do
            let n ← charNode st 0
            pure (n, true, rest, st)
        | [] => do
            let n ← charNode st 0
            pure (n, true, rest, st)
      else if isDig u then
        match rest with
        | d :: _ => if isDig d then refuse "multi-digit-backreference" else refExit st (u - 48) rest
        | [] => refExit st (u - 48) rest
      else do
        let (c, rest2) ← charEscape cs
        let n ← charNode st c
        pure (n, true, rest2, st)

/-- A group after the opening parenthesis. -/
def parseGroup : Nat → PS → List Nat → R (Node × Bool × List Nat × PS)
  | 0, _, _ => refuse "pattern-too-deep"
  | f + 1, st, cs =>
    match cs with
    | 63 :: 58 :: rest => do
        let saved := st.fl
        let (n, r, st1) ← parseAlt f st rest
        closeGroup (n, r, { st1 with fl := saved }) true
    | 63 :: 61 :: rest => do
        let saved := st.fl
        let (n, r, st1) ← parseAlt f st rest
        let (n', _, r', s') ← closeGroup (n, r, { st1 with fl := saved }) true
        pure (.look false n', false, r', s')
    | 63 :: 33 :: rest => do
        let saved := st.fl
        let (n, r, st1) ← parseAlt f st rest
        let (n', _, r', s') ← closeGroup (n, r, { st1 with fl := saved }) true
        pure (.look true n', false, r', s')
    | 63 :: 60 :: 61 :: _ | 63 :: 60 :: 33 :: _ => refuse "lookbehind"
    | 63 :: 60 :: _ | 63 :: 39 :: _ => refuse "named-group"
    | 63 :: 62 :: _ => refuse "atomic-group"
    | 63 :: 35 :: _ => refuse "comment-group"
    | 63 :: 40 :: _ => refuse "conditional-group"
    | 63 :: rest => do
        let (fl', after) ← optionFlags st.fl (rest.length + 1) rest false
        match after with
        | 41 :: r => pure (.empty, false, r, { st with fl := fl' })
        | 58 :: r => do
            let saved := st.fl
            let (n, r2, st1) ← parseAlt f { st with fl := fl' } r
            let (n', q, r3, s3) ← closeGroup (n, r2, { st1 with fl := saved }) true
            pure (n', q, r3, s3)
        | _ => invalid "Unrecognized grouping construct"
    | _ => do
        let idx := st.gc + 1
        let saved := st.fl
        let (n, r, st1) ← parseAlt f { st with gc := idx } cs
        let (n', _, r', s') ← closeGroup (.group idx n, r, { st1 with fl := saved }) true
        pure (n', true, r', s')

def closeGroup (x : Node × List Nat × PS) (q : Bool) : R (Node × Bool × List Nat × PS) :=
  match x.2.1 with
  | 41 :: r => pure (x.1, q, r, x.2.2)
  | _ => invalid "Not enough )'s"
end

/-- A parsed pattern: the node and the number of capturing groups. -/
structure Parsed where
  node : Node
  groups : Nat

/-- The refusal named for an option bit outside the model, if any. -/
def optionRefusal (opts : Nat) : Option String :=
  if opts % 8 ≥ 4 then some "regex.refused.option-explicitcapture"
  else if (opts / 32) % 2 == 1 then some "regex.refused.option-ignorepatternwhitespace"
  else if (opts / 64) % 2 == 1 then some "regex.refused.option-righttoleft"
  else if (opts / 256) % 2 == 1 then some "regex.refused.option-ecmascript"
  else if (opts / 1024) % 2 == 1 then some "regex.refused.option-nonbacktracking"
  else if opts ≥ 2048 then some "regex.refused.option-unknown"
  else none

/-- The pattern (ASCII code units) under the options of `RegexOptions` (an integer). -/
def parse (opts : Nat) (cs : List Nat) : R Parsed := do
  if let some n := optionRefusal opts then throw (.refused n)
  if cs.any (· ≥ 128) then refuse "non-ascii"
  let st : PS := { fl := { ic := opts % 2 == 1, ml := (opts / 2) % 2 == 1, sl := (opts / 16) % 2 == 1 } }
  let (n, rest, st1) ← parseAlt (4 * cs.length + 16) st cs
  match rest with
  | [] =>
    if st1.maxRef > st1.gc then invalid "Reference to undefined group number"
    else pure { node := n, groups := st1.gc }
  | _ => invalid "Too many )'s"

/-! ## Operations -/

abbrev Caps := List (Option (Nat × Nat))

/-- The scan of one position and after, as the groups' spans (group 0 first; none for a group that took no part). -/
def scanAt (P : Program) (p : Parsed) (us : List Nat) (st : Nat) : Except String (Option Caps) :=
  match Noema.Regex.Run.scan P pre us p.node st false 20000000 with
  | .error e => .error e
  | .ok none => .ok none
  | .ok (some caps) => .ok (some ((List.range (p.groups + 1)).map fun g => groupSpan caps g))

/-- Every match, left to right: after an empty match the next scan starts one unit later (the runtime's bump-along). -/
def allMatches (P : Program) (p : Parsed) (us : List Nat) : Except String (List Caps) :=
  go (us.length + 2) 0 []
where
  go : Nat → Nat → List Caps → Except String (List Caps)
    | 0, _, acc => .ok acc
    | f + 1, st, acc =>
      if st > us.length then .ok acc else
      match scanAt P p us st with
      | .error e => .error e
      | .ok none => .ok acc
      | .ok (some caps) =>
        match caps.head? with
        | some (some (s, e)) => go f (if e == s then e + 1 else e) (acc ++ [caps])
        | _ => .error "regex.refused.engine-result"

/-- The text of a span of the input. -/
def textOf (us : List Nat) (sp : Nat × Nat) : List Nat := (us.drop sp.1).take (sp.2 - sp.1)

/-- `Regex.Replace(input, replacement)` for a replacement with no `$`: the matches replaced from left to right. -/
def replaceAll (us repl : List Nat) (ms : List Caps) : List Nat :=
  let (out, prev) := ms.foldl (fun (acc : List Nat × Nat) caps =>
    match caps.head? with
    | some (some (s, e)) => (acc.1 ++ textOf us (acc.2, s) ++ repl, e)
    | _ => acc) ([], 0)
  out ++ us.drop prev

/-- `Regex.Split(input)`: the pieces between the matches, and the groups that took part after each piece. -/
def splitPieces (us : List Nat) (ms : List Caps) : List (List Nat) :=
  match ms with
  | [] => [us]
  | _ =>
    let (out, prev) := ms.foldl (fun (acc : List (List Nat) × Nat) caps =>
      match caps.head? with
      | some (some (s, e)) =>
        let groups := (caps.drop 1).filterMap fun g => g.map (textOf us)
        (acc.1 ++ [textOf us (acc.2, s)] ++ groups, e)
      | _ => acc) ([], 0)
    out ++ [us.drop prev]

end CsharpExport.Rx

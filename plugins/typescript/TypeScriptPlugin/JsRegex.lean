import Noema.Lib.Regex.Matcher
import TypeScriptPlugin.JsLib
import TypeScriptPlugin.JsLibStd
import TypeScriptPlugin.JsNum
import TypeScriptPlugin.JsHeap
import TypeScriptPlugin.JsRegexDispatch
/-!
# JavaScript RegExp over the shared matcher, and the String methods that take one (WG-6621)

The ECMAScript dialect of `Noema.Regex`. The shared form and matcher are language-neutral; this module holds what is
JavaScript:

* the syntax (`parseLiteral`): the source of a regular-expression literal into `Noema.Regex.Node`, with the flags
  `g`, `m`, `s`, `y`. Every construct the form lacks, and the flags `i`, `u`, are refused by name
  (`js.refused.regexp-*`), never approximated;
* the replacement patterns of `String.prototype.replace` (`$$`, `$&`, `` $` ``, `$'`, `$n`, `$nn`), parsed by
  `parseTemplate` into parts that `js.regex.expand` expands;
* the methods over the shared `scan`: `replaceTpl` and `replaceFn` (`replace` with a string or with a function of one
  parameter), `test`, `search`, `split` (no limit), `exec` (also non-global `match` with numbered captures)
  and `matchAll` (`match` with the `g` flag). The loops follow ECMA-262: `lastIndex` advances by one
  code unit after an empty match, and `split` is the sticky splitter, which the unanchored scan from each position
  reproduces.

Strings are UTF-16 code units, as `JsLib` represents them. A regular-expression literal is a fresh object each time it
is evaluated, so a literal used as an argument always starts at `lastIndex` 0.
-/
namespace TypeScriptPlugin.JsRegex

open Noema Noema.Regex Noema.Regex.Dsl TypeScriptPlugin.JsLib
open Noema.Regex.Matcher (mkDef fld)

/-! ## The dialect's parameters and names -/

/-- The ECMAScript white space and line terminators (WhiteSpace and LineTerminator, ECMA-262 section 12): the set of `\s`. -/
def esSpace : List (Nat × Nat) :=
  [(9, 13), (32, 32), (0xA0, 0xA0), (0x1680, 0x1680), (0x2000, 0x200A), (0x2028, 0x2029), (0x202F, 0x202F),
    (0x205F, 0x205F), (0x3000, 0x3000), (0xFEFF, 0xFEFF)]

/-- ECMAScript: ASCII `\d` and `\w` (and `\b` by `\w`), the ECMAScript white space for `\s`, the line ends LF, CR, LS and
PS, and `$` before the end of the input only. -/
def params : Params :=
  { digit := [(48, 57)], word := [(48, 57), (65, 90), (95, 95), (97, 122)], space := esSpace,
    lineEnd := [(10, 10), (13, 13), (0x2028, 0x2029)], dollarFinalNewline := false, fold := false, unitBits := 16 }

/-- The prefix of the definitions of this dialect's matcher and loops. -/
def pre : String := "js.regex"


/-! ## Syntax -/

/-- A parse result: the node, the number of capturing groups, whether a group is named, and the flags. -/
structure Parsed where
  node : Node
  groups : Nat
  named : Bool
  global : Bool
  sticky : Bool
  multiline : Bool
  dotAll : Bool
  /-- The observable value of the standard source getter. Never interpreted. -/
  source : Array UInt16

/-- EscapeRegExpPattern for the supported non-UnicodeSets grammar.
Escape unquoted delimiters outside character classes and spell each line
terminator as an escape. A backslash already quoting a line terminator
supplies that escape's backslash. Preserve all other UTF-16 code units,
including surrogate halves, brackets and already escaped delimiters. -/
def escapedSource (pattern : List Nat) : Array UInt16 :=
  let units := if pattern.isEmpty then [40, 63, 58, 41] else scan false pattern
  (units.map UInt16.ofNat).toArray
where
  escapeLine : Nat → Option (List Nat)
    | 10 => some [92, 110]
    | 13 => some [92, 114]
    | 0x2028 => some [92, 117, 50, 48, 50, 56]
    | 0x2029 => some [92, 117, 50, 48, 50, 57]
    | _ => none
  scan (inClass : Bool) : List Nat → List Nat
    | [] => []
    | 92 :: u :: us => (escapeLine u).getD [92, u] ++ scan inClass us
    | u :: us =>
      let quoted := if u == 47 && !inClass then [92, 47] else (escapeLine u).getD [u]
      quoted ++ scan (u == 91 || (inClass && u != 93)) us

#guard escapedSource [] == #[40, 63, 58, 41]
#guard escapedSource [47, 91, 47, 93, 92, 47] == #[92, 47, 91, 47, 93, 92, 47]
#guard escapedSource [92, 10, 13, 0x2028, 0x2029] ==
  #[92, 110, 92, 114, 92, 117, 50, 48, 50, 56, 92, 117, 50, 48, 50, 57]
#guard escapedSource [92, 91, 47, 0xD800] == #[92, 91, 92, 47, 0xD800]

/-- The parser's state: the capturing groups of the whole pattern, the index of the next one, and the flags the nodes
resolve (`s` and `m`). -/
structure PS where
  total : Nat
  next : Nat
  dotAll : Bool
  multi : Bool

def isDigitU (u : Nat) : Bool := u ≥ 48 && u ≤ 57

def isAlnumU (u : Nat) : Bool := (u ≥ 48 && u ≤ 57) || (u ≥ 65 && u ≤ 90) || (u ≥ 97 && u ≤ 122)

def hexOf? (u : Nat) : Option Nat :=
  if u ≥ 48 && u ≤ 57 then some (u - 48)
  else if u ≥ 65 && u ≤ 70 then some (u - 55)
  else if u ≥ 97 && u ≤ 102 then some (u - 87)
  else none

/-- The units after the `]` that closes a class whose body starts at `us`. -/
def skipClass : List Nat → List Nat
  | [] => []
  | 92 :: _ :: rest => skipClass rest
  | 93 :: rest => rest
  | _ :: rest => skipClass rest

/-- The number of capturing groups of a pattern (outside classes and escapes), and whether one is named. -/
def countGroups : Nat → List Nat → Nat → Bool → Nat × Bool
  | 0, _, n, nm => (n, nm)
  | _ + 1, [], n, nm => (n, nm)
  | f + 1, 92 :: _ :: rest, n, nm => countGroups f rest n nm
  | f + 1, 91 :: rest, n, nm => countGroups f (skipClass rest) n nm
  | f + 1, 40 :: 63 :: 60 :: c :: rest, n, nm =>
    if c == 61 || c == 33 then countGroups f rest n nm else countGroups f (c :: rest) (n + 1) true
  | f + 1, 40 :: 63 :: rest, n, nm => countGroups f rest n nm
  | f + 1, 40 :: rest, n, nm => countGroups f rest (n + 1) nm
  | f + 1, _ :: rest, n, nm => countGroups f rest n nm

/-- The `\d` `\D` `\w` `\W` `\s` `\S` class of a letter, if it is one. -/
def classOf? (c : Nat) : Option (Kind × Bool) :=
  match c with
  | 100 => some (.digit, false)
  | 68 => some (.digit, true)
  | 119 => some (.word, false)
  | 87 => some (.word, true)
  | 115 => some (.space, false)
  | 83 => some (.space, true)
  | _ => none

/-- The escapes that denote one code unit: `\t` `\n` `\v` `\f` `\r`, `\cX`, `\xHH`, `\uHHHH`, and the identity escape of a
non-alphanumeric unit. Any other escape is refused by name. -/
def charEscape (c : Nat) (r : List Nat) : Except String (Nat × List Nat) :=
  if c == 116 then .ok (9, r)
  else if c == 110 then .ok (10, r)
  else if c == 118 then .ok (11, r)
  else if c == 102 then .ok (12, r)
  else if c == 114 then .ok (13, r)
  else if c == 99 then controlEscape r
  else if c == 120 then hexEscape2 r
  else if c == 117 then hexEscape4 r
  else if isAlnumU c then .error "js.refused.regexp-escape"
  else .ok (c, r)
where
  controlEscape : List Nat → Except String (Nat × List Nat)
    | l :: r2 => if (l ≥ 65 && l ≤ 90) || (l ≥ 97 && l ≤ 122) then .ok (l % 32, r2)
      else .error "js.refused.regexp-control-escape"
    | [] => .error "js.refused.regexp-control-escape"
  hexEscape2 : List Nat → Except String (Nat × List Nat)
    | h1 :: h2 :: r2 => hex2 h1 h2 r2
    | _ => .error "js.refused.regexp-hex-escape"
  hex2 (h1 h2 : Nat) (r2 : List Nat) : Except String (Nat × List Nat) :=
    match hexOf? h1, hexOf? h2 with
    | some a, some b => .ok (16 * a + b, r2)
    | _, _ => .error "js.refused.regexp-hex-escape"
  hexEscape4 : List Nat → Except String (Nat × List Nat)
    | h1 :: h2 :: h3 :: h4 :: r2 => hex4 h1 h2 h3 h4 r2
    | _ => .error "js.refused.regexp-unicode-escape"
  hex4 (h1 h2 h3 h4 : Nat) (r2 : List Nat) : Except String (Nat × List Nat) :=
    match hexOf? h1, hexOf? h2, hexOf? h3, hexOf? h4 with
    | some a, some b, some d, some e => .ok (4096 * a + 256 * b + 16 * d + e, r2)
    | _, _, _, _ => .error "js.refused.regexp-unicode-escape"

/-- Whether the units at a class item's end are a `-` that starts a range (not one that ends the class). -/
def dashRange : List Nat → Bool
  | 45 :: x :: _ => x != 93
  | _ => false

/-- A class atom: one code unit, or a class escape. -/
inductive ClassAtom where
  | ch (u : Nat)
  | cls (k : Kind) (neg : Bool)

/-- The `\0`: NUL when no digit follows. -/
def nulEscape (r : List Nat) : Except String (ClassAtom × List Nat) :=
  match r with
  | d :: _ => if isDigitU d then .error "js.refused.regexp-octal-escape" else .ok (.ch 0, r)
  | [] => .ok (.ch 0, r)

/-- One atom of a class (`r` starts after the atom's first unit). -/
def classEscape (c : Nat) (r : List Nat) : Except String (ClassAtom × List Nat) :=
  match classOf? c with
  | some (k, neg) => .ok (.cls k neg, r)
  | none =>
    if c == 98 then .ok (.ch 8, r)
    else if c == 66 then .error "js.refused.regexp-class-escape"
    else if c == 48 then nulEscape r
    else (do
      let (u, r2) ← charEscape c r
      return (.ch u, r2))

def classAtom : List Nat → Except String (ClassAtom × List Nat)
  | 92 :: c :: r => classEscape c r
  | [92] => .error "js.refused.regexp-syntax"
  | c :: r => .ok (.ch c, r)
  | [] => .error "js.refused.regexp-syntax"

mutual

def classItems : Nat → List Nat → List Item → Except String (List Item × List Nat)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | _ + 1, [], _ => .error "js.refused.regexp-unterminated-class"
  | _ + 1, 93 :: rest, acc => .ok (acc.reverse, rest)
  | f + 1, us, acc => do
    let (a, rest) ← classAtom us
    classItem f a rest acc

/-- One class item after its first atom `a`, whose following units are `rest`. -/
def classItem : Nat → ClassAtom → List Nat → List Item → Except String (List Item × List Nat)
  | 0, _, _, _ => .error "js.refused.regexp-depth"
  | f + 1, .cls k n, rest, acc =>
    if dashRange rest then .error "js.refused.regexp-class-range"
    else classItems f rest (.cls k n :: acc)
  | f + 1, .ch lo, rest, acc =>
    if dashRange rest then classRange f lo (rest.drop 1) acc
    else classItems f rest (.range lo lo :: acc)

/-- The range `lo-` followed by the atom `r` (a single unit, or a refused class escape). -/
def classRange : Nat → Nat → List Nat → List Item → Except String (List Item × List Nat)
  | 0, _, _, _ => .error "js.refused.regexp-depth"
  | f + 1, lo, r, acc => do
    let (b, rest3) ← classAtom r
    match b with
    | .ch hi =>
      if hi < lo then .error "js.refused.regexp-class-range-order"
      else classItems f rest3 (.range lo hi :: acc)
    | .cls _ _ => .error "js.refused.regexp-class-range"

/-- A class after its `[`: the set node, and the units after the `]`. -/
def parseClass : Nat → List Nat → Except String (Node × List Nat)
  | f, r => do
    let neg := r.head? == some 94
    let body := if neg then r.tail else r
    let (items, rest) ← classItems f body []
    return (.set neg items, rest)

end

/-- The digits at the head of `us` as a number, with the units after them. -/
def digitsOf (us : List Nat) : Option (Nat × List Nat) :=
  digitsGo us 0 0
where
  digitsGo : List Nat → Nat → Nat → Option (Nat × List Nat)
    | u :: rest, acc, k =>
      if isDigitU u then digitsGo rest (10 * acc + (u - 48)) (k + 1)
      else if k == 0 then none else some (acc, u :: rest)
    | [], acc, k => if k == 0 then none else some (acc, [])

/-- The laziness suffix of a quantifier. -/
def lazySuffix (r : List Nat) : Bool × List Nat :=
  match r with
  | 63 :: r2 => (true, r2)
  | _ => (false, r)

/-- A quantifier with bounds (`mn`, `mx`, none when unbounded), then its laziness suffix. -/
def finishQuant (mn : Nat) (mx : Option Nat) (r : List Nat) :
    Except String (Option (Nat × Option Nat × Bool × List Nat)) :=
  let (l, r2) := lazySuffix r
  match mx with
  | some m => if m < mn then .error "js.refused.regexp-quantifier-range" else .ok (some (mn, mx, l, r2))
  | none => .ok (some (mn, mx, l, r2))

/-- The bounded quantifier `{n}` `{n,}` `{n,m}` at the head of `us`, after its `{`; a malformed bound is no quantifier. -/
def braceQuant (r : List Nat) : Except String (Option (Nat × Option Nat × Bool × List Nat)) :=
  match digitsOf r with
  | some (n, 125 :: r2) => finishQuant n (some n) r2
  | some (n, 44 :: 125 :: r2) => finishQuant n none r2
  | some (n, 44 :: r2) =>
    match digitsOf r2 with
    | some (m, 125 :: r3) => finishQuant n (some m) r3
    | _ => .ok none
  | _ => .ok none

/-- The quantifier at the head of `us`, if it is one: the minimum, the maximum (none when unbounded), whether it is
lazy, and the units after it. -/
def quantOf (us : List Nat) : Except String (Option (Nat × Option Nat × Bool × List Nat)) :=
  match us with
  | 42 :: r => finishQuant 0 none r
  | 43 :: r => finishQuant 1 none r
  | 63 :: r => finishQuant 0 (some 1) r
  | 123 :: r => braceQuant r
  | _ => .ok none

/-- An escape outside a class (`c` is the unit after the `\`): its node, whether it is an assertion, and the rest. -/
def escapeNode (c : Nat) (r : List Nat) (st : PS) : Except String (Node × Bool × List Nat) :=
  match classOf? c with
  | some (k, neg) => .ok (.set false [.cls k neg], false, r)
  | none =>
    if c == 98 then .ok (.wordb false, true, r)
    else if c == 66 then .ok (.wordb true, true, r)
    else if c == 107 then .error "js.refused.regexp-named-backref"
    else if c ≥ 49 && c ≤ 57 then backrefEscape c r st
    else if c == 48 then (nulEscape r |>.map fun (a, rest) => (classNode a, false, rest))
    else (do
      let (u, r2) ← charEscape c r
      return (.char u, false, r2))
where
  classNode : ClassAtom → Node
    | .ch u => .char u
    | .cls k n => .set false [.cls k n]
  backrefEscape (c : Nat) (r : List Nat) (st : PS) : Except String (Node × Bool × List Nat) :=
    match digitsOf (c :: r) with
    | some (n, rest) =>
      if n ≤ st.total then .ok (.backref n, false, rest) else .error "js.refused.regexp-octal-escape"
    | none => .error "js.refused.regexp-syntax"

/-- The units after a `)` (the group's end). -/
def closeGroup (inner : Node) (rest : List Nat) (st : PS) (wrap : Node → Node) (assertion : Bool) :
    Except String (Node × List Nat × PS × Bool) :=
  match rest with
  | 41 :: rest2 => .ok (wrap inner, rest2, st, assertion)
  | _ => .error "js.refused.regexp-unterminated-group"

/-- The units after `<name>` of a named group whose text starts at `us`. -/
def skipName : List Nat → List Nat
  | 62 :: rest => rest
  | _ :: rest => skipName rest
  | [] => []

mutual

/-- A disjunction: alternatives separated by `|`, up to a `)` or the end. The fuel (one unit per call) bounds the
recursion; exhausting it refuses the pattern by name. -/
def parseDisj : Nat → List Nat → PS → Except String (Node × List Nat × PS)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | f + 1, r, st => do
    let (a, rest, st1) ← parseAlt f r st []
    match rest with
    | 124 :: rest2 => do
      let (b, rest3, st2) ← parseDisj f rest2 st1
      return (joinAlt a b, rest3, st2)
    | _ => return (a, rest, st1)

/-- The alternation of `a` and a disjunction `b`. -/
def joinAlt (a b : Node) : Node :=
  match b with
  | .alt xs => .alt (a :: xs)
  | y => .alt [a, y]

/-- A sequence of terms up to `|`, `)` or the end. -/
def parseAlt : Nat → List Nat → PS → List Node → Except String (Node × List Nat × PS)
  | 0, _, _, _ => .error "js.refused.regexp-depth"
  | f + 1, us, st, acc =>
    if us.isEmpty || us.head? == some 124 || us.head? == some 41 then .ok (.seq acc.reverse, us, st)
    else do
      let (t, rest, st1) ← parseTerm f us st
      parseAlt f rest st1 (t :: acc)

/-- A term: an atom or an assertion, with its quantifier. -/
def parseTerm : Nat → List Nat → PS → Except String (Node × List Nat × PS)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | f + 1, us, st => do
    let (atom, rest, st1, assertion) ← parseAtom f us st
    let q ← quantOf rest
    match q with
    | none => return (atom, rest, st1)
    | some (mn, mx, lazy, rest2) =>
      if assertion then .error "js.refused.regexp-quantified-assertion"
      else return (.rep lazy mn mx atom.groups atom, rest2, st1)

/-- One atom or assertion: the node, the units after it, the state, and whether it is an assertion. -/
def parseAtom : Nat → List Nat → PS → Except String (Node × List Nat × PS × Bool)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | f + 1, us, st =>
    match us with
    | [] => .error "js.refused.regexp-syntax"
    | 94 :: r => .ok (.bol st.multi, r, st, true)
    | 36 :: r => .ok (.eol st.multi, r, st, true)
    | 46 :: r => .ok (.any st.dotAll, r, st, false)
    | 40 :: 63 :: 61 :: r => groupAtom f r st (fun n => .look false n) true
    | 40 :: 63 :: 33 :: r => groupAtom f r st (fun n => .look true n) true
    | 40 :: 63 :: 60 :: c :: r =>
      if c == 61 || c == 33 then .error "js.refused.regexp-lookbehind"
      else namedGroup f (c :: r) st
    | 40 :: 63 :: 58 :: r => groupAtom f r st id false
    | 40 :: 63 :: _ => .error "js.refused.regexp-group-syntax"
    | 40 :: r => capture f r st
    | 91 :: r => classAtom' f r st
    | 92 :: c :: r => escapeAtom c r st
    | [92] => .error "js.refused.regexp-syntax"
    | 42 :: _ => .error "js.refused.regexp-syntax"
    | 43 :: _ => .error "js.refused.regexp-syntax"
    | 63 :: _ => .error "js.refused.regexp-syntax"
    | 123 :: _ => .error "js.refused.regexp-literal-brace"
    | 125 :: _ => .error "js.refused.regexp-literal-brace"
    | 93 :: _ => .error "js.refused.regexp-literal-brace"
    | u :: r => .ok (.char u, r, st, false)

/-- A group whose body starts at `r` (after the `(?:`, `(?=`, `(?!`), wrapped by `wrap`. -/
def groupAtom : Nat → List Nat → PS → (Node → Node) → Bool → Except String (Node × List Nat × PS × Bool)
  | 0, _, _, _, _ => .error "js.refused.regexp-depth"
  | f + 1, r, st, wrap, assertion => do
    let (inner, rest, st1) ← parseDisj f r st
    closeGroup inner rest st1 wrap assertion

/-- A capturing group whose body starts at `r` (after the `(`). -/
def capture : Nat → List Nat → PS → Except String (Node × List Nat × PS × Bool)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | f + 1, r, st => do
    let idx := st.next
    let (inner, rest, st1) ← parseDisj f r { st with next := idx + 1 }
    closeGroup inner rest st1 (fun n => .group idx n) false

/-- A named capturing group, `(?<name>` with `us` the whole text from `(`. -/
def namedGroup : Nat → List Nat → PS → Except String (Node × List Nat × PS × Bool)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | f + 1, us, st => do
    let idx := st.next
    let (inner, rest, st1) ← parseDisj f (skipName us) { st with next := idx + 1 }
    closeGroup inner rest st1 (fun n => .group idx n) false

/-- A class atom at `r` (after the `[`). -/
def classAtom' : Nat → List Nat → PS → Except String (Node × List Nat × PS × Bool)
  | 0, _, _ => .error "js.refused.regexp-depth"
  | f + 1, r, st => do
    let (node, rest) ← parseClass f r
    return (node, rest, st, false)

/-- An escape atom (`c` is the unit after the `\`). -/
def escapeAtom (c : Nat) (r : List Nat) (st : PS) : Except String (Node × List Nat × PS × Bool) := do
  let (node, assertion, rest) ← escapeNode c r st
  return (node, rest, st, assertion)

end

/-- The flags of a literal: `g`, `m`, `s`, `y` (each at most once); `i` and `u` are refused by name, and any other unit
is an invalid flag. -/
def parseFlags : List Nat → (Bool × Bool × Bool × Bool) → Except String (Bool × Bool × Bool × Bool)
  | [], acc => .ok acc
  | f :: rest, (g, m, s, y) =>
    if f == 103 then (if g then .error "js.refused.regexp-flags" else parseFlags rest (true, m, s, y))
    else if f == 109 then (if m then .error "js.refused.regexp-flags" else parseFlags rest (g, true, s, y))
    else if f == 115 then (if s then .error "js.refused.regexp-flags" else parseFlags rest (g, m, true, y))
    else if f == 121 then (if y then .error "js.refused.regexp-flags" else parseFlags rest (g, m, s, true))
    else if f == 105 then .error "js.refused.regexp-flag-i"
    else if f == 117 then .error "js.refused.regexp-flag-u"
    else .error "js.refused.regexp-flags"

/-- The source of a regular-expression literal (its raw text, `/pattern/flags`) as the shared form. -/
def parseLiteral (text : List Nat) : Except String Parsed := do
  match text with
  | 47 :: body =>
    match body.reverse.findIdx? (· == 47) with
    | none => .error "js.refused.regexp-syntax"
    | some k => parseSource (body.take (body.length - 1 - k)) (body.drop (body.length - k))
  | _ => .error "js.refused.regexp-syntax"
where
  /-- The pattern `pat` and the flags `fls` of a literal. -/
  parseSource (pat fls : List Nat) : Except String Parsed := do
    let (g, m, s, y) ← parseFlags fls (false, false, false, false)
    let (total, named) := countGroups (pat.length + 1) pat 0 false
    let (node, rest, st1) ← parseDisj (6 * pat.length + 8) pat { total := total, next := 1, dotAll := s, multi := m }
    if !rest.isEmpty then .error "js.refused.regexp-syntax"
    else
      let _ ← Params.validate params
      return {
        node := node, groups := st1.next - 1, named := named, global := g,
        sticky := y, multiline := m, dotAll := s, source := escapedSource pat }

/-! ## Replacement patterns -/

/-- A part of a replacement: literal units, the matched text, the text before or after the match, or a group. -/
inductive TPart where
  | lit (us : List Nat)
  | whole
  | pre
  | post
  | grp (n : Nat)

/-- The literal buffer (reversed) flushed into the parts, newest first. -/
def flushBuf (buf : List Nat) (out : List TPart) : List TPart :=
  if buf.isEmpty then out else TPart.lit buf.reverse :: out


/-- The group a `$` followed by the digit `d1` and the units `r` names, with the units after it: `$nn` when the two
digits name a group, else `$n` when `n` does; none when neither does (ECMA-262 GetSubstitution: the `$` is literal). -/
def dollarGroup (groups d1 : Nat) (r : List Nat) : Option (Nat × List Nat) :=
  let v1 := d1 - 48
  let two : Option (Nat × List Nat) :=
    match r with
    | d2 :: r2 =>
      if isDigitU d2 && (v1 * 10 + (d2 - 48) ≥ 1) && (v1 * 10 + (d2 - 48) ≤ groups) then
        some (v1 * 10 + (d2 - 48), r2)
      else none
    | [] => none
  match two with
  | some p => some p
  | none => if v1 ≥ 1 && v1 ≤ groups then some (v1, r) else none

/-- The parts of a replacement string, with `groups` capturing groups and `named` when a group is named. The fuel
(one unit per call) bounds the recursion. -/
def tplGo : Nat → Nat → Bool → List Nat → List Nat → List TPart → Except String (List TPart)
  | 0, _, _, _, _, _ => .error "js.refused.regexp-depth"
  | _ + 1, _, _, [], buf, out => .ok (flushBuf buf out).reverse
  | f + 1, groups, named, 36 :: 36 :: r, buf, out => tplGo f groups named r (36 :: buf) out
  | f + 1, groups, named, 36 :: 38 :: r, buf, out => tplGo f groups named r [] (TPart.whole :: flushBuf buf out)
  | f + 1, groups, named, 36 :: 96 :: r, buf, out => tplGo f groups named r [] (TPart.pre :: flushBuf buf out)
  | f + 1, groups, named, 36 :: 39 :: r, buf, out => tplGo f groups named r [] (TPart.post :: flushBuf buf out)
  | f + 1, groups, named, 36 :: 60 :: r, buf, out =>
    if named then .error "js.refused.regexp-named-replacement" else tplGo f groups named r (60 :: 36 :: buf) out
  | f + 1, groups, named, 36 :: d1 :: r, buf, out =>
    if isDigitU d1 then
      match dollarGroup groups d1 r with
      | some (n, r2) => tplGo f groups named r2 [] (TPart.grp n :: flushBuf buf out)
      | none => tplGo f groups named (d1 :: r) (36 :: buf) out
    else tplGo f groups named (d1 :: r) (36 :: buf) out
  | f + 1, groups, named, u :: r, buf, out => tplGo f groups named r (u :: buf) out

/-- The parts of a replacement string literal for a pattern with `groups` groups. -/
def parseTemplate (us : List Nat) (groups : Nat) (named : Bool) : Except String (List TPart) :=
  tplGo (us.length + 1) groups named us [] []

/-! ## Kernel definitions -/

def tplId : TypeId := "js.regex.Part"
def tplTy : Ty := .adt tplId []

/-- The kernel type of a replacement part: `lit` 0 (bytes), `whole` 1, `pre` 2, `post` 3, `grp` 4 (group index). -/
def tplDecl : TypeDecl :=
  ⟨0, [⟨"lit", [.bytes]⟩, ⟨"whole", []⟩, ⟨"pre", []⟩, ⟨"post", []⟩, ⟨"grp", [.int]⟩]⟩

/-- The kernel constant of a part. -/
def encodePart : TPart → Expr
  | .lit us => .con tplId [] 0 [.lit (.bytes (JsNum.unitsLE (us.map fun u => UInt16.ofNat u).toArray))]
  | .whole => .con tplId [] 1 []
  | .pre => .con tplId [] 2 []
  | .post => .con tplId [] 3 []
  | .grp n => .con tplId [] 4 [.lit (.int n)]

/-- The kernel array of a template. -/
def encodeTemplate (ps : List TPart) : Expr :=
  ps.foldl (fun acc p => .prim (.arrPush tplTy) [acc, encodePart p]) (.prim (.arrEmpty tplTy) [])

def vTy : Ty := valueTy
def bytesT : Ty := .bytes
def capsT : Ty := capsTy
def repTy : Ty := .arrow capsTy [] bytesT

/-- Field `i` (0 group, 1 start, 2 end, 3 rest) of the newest capture entry `caps`: group 0 is the whole match. -/
def capField (caps : B) (i : Nat) : B := caseB caps [(0, fun _ => intB 0), (4, fun fs => fld fs i)]

/-- The text of one part of a replacement, for the captures `caps` (group 0 first) of the match in `s`. -/
def partText (pre : String) (s part caps : B) : B :=
  caseB part [
    (1, fun fs => fld fs 0),
    (0, fun _ => unitSub s (capField caps 1) (subB (capField caps 2) (capField caps 1))),
    (0, fun _ => unitSub s (intB 0) (capField caps 1)),
    (0, fun _ => unitSub s (capField caps 2) (subB (unitLen s) (capField caps 2))),
    (1, fun fs => callB (pre ++ ".groupText") [s, fld fs 0, caps])]

/-- The expansion of the parts `idx`.. of a template over the captures `caps`. -/
def expandGo (pre : String) : DefDecl := mkDef [bytesT, .array tplTy, capsT, .int, bytesT] bytesT fun xs =>
  match xs with
  | [s, parts, caps, idx, acc] =>
    iteB (eqB idx (arrLenB tplTy parts)) acc
      (callB (pre ++ ".expandGo") [s, parts, caps, addB idx (intB 1),
        bytesCat acc (partText pre s (arrGetB tplTy parts idx) caps)])
  | _ => failB bytesT "regex.refused.internal-arity"

/-- The replacement loop (ECMA-262 `RegExp.prototype[@@replace]`): the matches from `cursor` on, each replaced by
`rep caps`; `last` is the end of the previous match. `global` continues after the first match. -/
def replLoop (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool, .bool, repTy, .int, .int, bytesT] bytesT fun xs =>
  match xs with
  | [s, re, global, sticky, rep, cursor, last, acc] =>
    letB (unitLen s) fun n =>
      let tailB := bytesCat acc (unitSub s last (subB n last))
      iteB (ltB n cursor) tailB
        (letB (callB (pre ++ ".scan") [s, re, cursor, sticky]) fun r =>
          caseB r [
            (0, fun _ => tailB),
            (1, fun gs => letB (fld gs 0) fun caps =>
              letB (capField caps 1) fun st =>
                letB (capField caps 2) fun e =>
                  letB (bytesCat (bytesCat acc (unitSub s last (subB st last))) (appB rep caps)) fun piece =>
                    iteB global
                      (callB (pre ++ ".replLoop") [s, re, global, sticky, rep,
                        iteB (eqB e st) (addB e (intB 1)) e, e, piece])
                      (bytesCat piece (unitSub s e (subB n e))))])
  | _ => failB bytesT "regex.refused.internal-arity"

/-- `replace` with a template: the replacement parts over the matches. -/
def replaceTpl (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool, .bool, .array tplTy] bytesT fun xs =>
  match xs with
  | [s, re, global, sticky, parts] =>
    callB (pre ++ ".replLoop") [s, re, global, sticky,
      fnB capsT bytesT (fun caps => callB (pre ++ ".expand") [s, parts, caps]), intB 0, intB 0, emptyBytesB]
  | _ => failB bytesT "regex.refused.internal-arity"

/-- `replace` with a function of one parameter: the function's result, as a string, for the matched text. -/
def replaceFn (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool, .bool, .arrow vTy [] vTy] bytesT fun xs =>
  match xs with
  | [s, re, global, sticky, cb] =>
    callB (pre ++ ".replLoop") [s, re, global, sticky,
      fnB capsT bytesT (fun caps =>
        callB "js.lib.toStr" [appB cb (conB valueId 4 [callB (pre ++ ".groupText") [s, intB 0, caps]])]),
      intB 0, intB 0, emptyBytesB]
  | _ => failB bytesT "regex.refused.internal-arity"

/-- `test`: whether the pattern matches (at 0 when sticky). -/
def testD (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool] .bool fun xs =>
  match xs with
  | [s, re, sticky] =>
    caseB (callB (pre ++ ".scan") [s, re, intB 0, sticky]) [(0, fun _ => boolB false), (1, fun _ => boolB true)]
  | _ => failB .bool "regex.refused.internal-arity"

/-- `search`: the index of the first match, -1 when none. -/
def searchD (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool] .int fun xs =>
  match xs with
  | [s, re, sticky] =>
    caseB (callB (pre ++ ".scan") [s, re, intB 0, sticky])
      [(0, fun _ => intB (-1)), (1, fun gs => capField (fld gs 0) 1)]
  | _ => failB .int "regex.refused.internal-arity"

/-- Append capture slots in numeric order, including nonparticipating groups.
An unset or reset capture creates an own property whose value is undefined.
This differs from the empty string used by substitution templates. -/
def appendCaptures (pre : String) : DefDecl :=
  mkDef [bytesT, capsT, .int, .int, .array vTy] (.array vTy) fun xs =>
    match xs with
    | [s, caps, i, count, acc] =>
      iteB (ltB count i) acc
        (letB (caseB (callB (pre ++ ".lookup") [i, caps]) [
          (0, fun _ => JsLibStd.undefB),
          (4, fun fs => let start := fld fs 1
            iteB (ltB start (intB 0)) JsLibStd.undefB
              (JsLibStd.strVB (unitSub s start (subB (fld fs 2) start))))]) fun val =>
          callB (pre ++ ".appendCaptures") [s, caps, addB i (intB 1), count, arrPushB vTy acc val])
    | _ => failB (.array vTy) "regex.refused.internal-arity"

/-- RegExpBuiltinExec on a fresh literal. Its own lastIndex starts at zero
and the matcher does not escape. On success allocate a new array, including
the three enumerable data properties in spec order. Named groups require
an additional null-prototype object and are refused before lowering. -/
def execD (pre : String) : DefDecl :=
  mkDef [bytesT, nodeTy, .bool, .int, JsHeap.heapTy] JsHeap.resTy fun xs =>
    match xs with
    | [s, re, sticky, count, h] =>
      caseB (callB (pre ++ ".scan") [s, re, intB 0, sticky]) [
        (0, fun _ => JsHeap.resB (conB valueId 1 []) h),
        (1, fun gs => letB (fld gs 0) fun caps =>
          letB (callB (pre ++ ".appendCaptures") [s, caps, intB 0, count, arrEmptyB vTy]) fun vals =>
            let add (slots : B) (name : String) (v : B) : B :=
              arrPushB JsHeap.slotTy slots (JsHeap.slotB (JsLibStd.strLit name)
                (JsHeap.dataPd v (boolB true) (boolB true) (boolB true)))
            let slots := add (JsHeap.arraySlots vals) "index" (JsLibStd.numVB (JsLibStd.fofIntB (capField caps 1)))
            let slots := add slots "input" (JsLibStd.strVB s)
            let slots := add slots "groups" JsLibStd.undefB
            callB "js.heap.alloc" [JsHeap.objB (intB 1) (JsLibStd.refVB (intB JsHeap.arrayProtoIndex))
              (boolB true) slots, h])]
    | _ => failB JsHeap.resTy "regex.refused.internal-arity"

/-- The pieces of `split` from `q` on, the last piece starting at `p` (ECMA-262 `@@split`, with the splitter's sticky
matches at each position reproduced by the unanchored scan). -/
def splitGo (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .int, .int, .int, .int, .array vTy] (.array vTy) fun xs =>
  match xs with
  | [s, re, count, n, p, q, acc] =>
    let pushTail (a : B) : B := arrPushB vTy a (conB valueId 4 [unitSub s p (subB n p)])
    iteB (leB n q) (pushTail acc)
      (letB (callB (pre ++ ".scan") [s, re, q, boolB false]) fun r =>
        caseB r [
          (0, fun _ => pushTail acc),
          (1, fun gs => letB (fld gs 0) fun caps =>
            letB (capField caps 1) fun st =>
              letB (capField caps 2) fun e =>
                iteB (leB n st) (pushTail acc)
                  (iteB (eqB e p)
                    (callB (pre ++ ".splitGo") [s, re, count, n, p, addB st (intB 1), acc])
                    (callB (pre ++ ".splitGo") [s, re, count, n, e, e,
                      callB (pre ++ ".appendCaptures") [s, caps, intB 1, count,
                        arrPushB vTy acc (conB valueId 4 [unitSub s p (subB st p)])]])))])
  | _ => failB (.array vTy) "regex.refused.internal-arity"

/-- `split` without a limit, inserting captures after each nonempty advance. -/
def splitD (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .int] (.array vTy) fun xs =>
  match xs with
  | [s, re, count] =>
    letB (unitLen s) fun n =>
      iteB (eqB n (intB 0))
        (caseB (callB (pre ++ ".scan") [s, re, intB 0, boolB true]) [
          (0, fun _ => arrPushB vTy (arrEmptyB vTy) (conB valueId 4 [s])),
          (1, fun _ => arrEmptyB vTy)])
        (callB (pre ++ ".splitGo") [s, re, count, n, intB 0, intB 0, arrEmptyB vTy])
  | _ => failB (.array vTy) "regex.refused.internal-arity"

/-- The matches from `cursor` on, as string values, appended to `acc` (`match` with `g`). -/
def matchGo (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool, .int, .array vTy] (.array vTy) fun xs =>
  match xs with
  | [s, re, sticky, cursor, acc] =>
    letB (unitLen s) fun n =>
      iteB (ltB n cursor) acc
        (letB (callB (pre ++ ".scan") [s, re, cursor, sticky]) fun r =>
          caseB r [
            (0, fun _ => acc),
            (1, fun gs => letB (fld gs 0) fun caps =>
              letB (capField caps 1) fun st =>
                letB (capField caps 2) fun e =>
                  callB (pre ++ ".matchGo") [s, re, sticky, iteB (eqB e st) (addB e (intB 1)) e,
                    arrPushB vTy acc (conB valueId 4 [unitSub s st (subB e st)])])])
  | _ => failB (.array vTy) "regex.refused.internal-arity"

/-- `match` with the `g` flag: the array of the matched strings, or null when nothing matches. -/
def matchAllD (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool] vTy fun xs =>
  match xs with
  | [s, re, sticky] =>
    letB (callB (pre ++ ".matchGo") [s, re, sticky, intB 0, arrEmptyB vTy]) fun arr =>
      iteB (eqB (arrLenB vTy arr) (intB 0)) (conB valueId 1 []) (conB valueId 5 [arr])
  | _ => failB vTy "regex.refused.internal-arity"

/-- The expansion of a template over the captures (`js.regex.expand`). -/
def expandD (pre : String) : DefDecl := mkDef [bytesT, .array tplTy, capsT] bytesT fun xs =>
  match xs with
  | [s, parts, caps] => callB (pre ++ ".expandGo") [s, parts, caps, intB 0, emptyBytesB]
  | _ => failB bytesT "regex.refused.internal-arity"

/-- The loop definitions of a matcher under the prefix `pre` (`swapLazy` exchanges greedy and lazy: the mutation). -/
def loopDefs (pre : String) (swapLazy : Bool) : List (DefId × DefDecl) :=
  Noema.Regex.Matcher.defs params pre swapLazy ++
  [ (pre ++ ".expandGo", expandGo pre), (pre ++ ".expand", expandD pre), (pre ++ ".replLoop", replLoop pre),
    (pre ++ ".replaceTpl", replaceTpl pre), (pre ++ ".replaceFn", replaceFn pre), (pre ++ ".test", testD pre),
    (pre ++ ".appendCaptures", appendCaptures pre), (pre ++ ".exec", execD pre),
    (pre ++ ".search", searchD pre), (pre ++ ".splitGo", splitGo pre), (pre ++ ".split", splitD pre),
    (pre ++ ".matchGo", matchGo pre), (pre ++ ".matchAll", matchAllD pre) ]

/-- The value-level wrappers of the methods under the prefix `pre`, as the agreement calls them (`lib:` keys): each
answers a `js.Value`, as Node does. -/
def testV (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool] vTy fun xs =>
  match xs with
  | [s, re, y] => conB valueId 2 [callB (pre ++ ".test") [s, re, y]]
  | _ => failB vTy "regex.refused.internal-arity"

def searchV (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool] vTy fun xs =>
  match xs with
  | [s, re, y] => conB valueId 3 [primB (.fOfInt .f64) [callB (pre ++ ".search") [s, re, y]]]
  | _ => failB vTy "regex.refused.internal-arity"

def replaceTplV (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool, .bool, .array tplTy] vTy fun xs =>
  match xs with
  | [s, re, g, y, parts] => conB valueId 4 [callB (pre ++ ".replaceTpl") [s, re, g, y, parts]]
  | _ => failB vTy "regex.refused.internal-arity"

/-- `replace` with the identity function: the input, when every match is found and copied exactly. -/
def replaceFnV (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool, .bool] vTy fun xs =>
  match xs with
  | [s, re, g, y] => conB valueId 4 [callB (pre ++ ".replaceFn") [s, re, g, y, fnB vTy vTy (fun x => x)]]
  | _ => failB vTy "regex.refused.internal-arity"

def splitV (pre : String) : DefDecl := mkDef [bytesT, nodeTy] vTy fun xs =>
  match xs with
  | [s, re] => conB valueId 5 [callB (pre ++ ".split") [s, re, intB 0]]
  | _ => failB vTy "regex.refused.internal-arity"

def matchV (pre : String) : DefDecl := mkDef [bytesT, nodeTy, .bool] vTy fun xs =>
  match xs with
  | [s, re, y] => callB (pre ++ ".matchAll") [s, re, y]
  | _ => failB vTy "regex.refused.internal-arity"

/-- The wrappers under the library prefix `lib`, for the engine under `pre`. -/
def wrapperDefs (pre lib : String) : List (DefId × DefDecl) :=
  [ (lib ++ ".test", testV pre), (lib ++ ".search", searchV pre), (lib ++ ".replaceTpl", replaceTplV pre),
    (lib ++ ".replaceFn", replaceFnV pre), (lib ++ ".split", splitV pre), (lib ++ ".matchAll", matchV pre) ]

/-- The prefix of the mutant engine of the mutation fixture (its library prefix is `js.lib.mut`). -/
def mutantPre : String := "js.mut"

/-- The kernel definitions of the dialect: the engine under `js.regex` with its value wrappers under `js.lib.regex`, and
the mutant engine (greedy and lazy exchanged) under `js.mut` with wrappers under `js.lib.mut`, which the mutation fixture
runs against the same expectations. -/
def defs : List (DefId × DefDecl) :=
  loopDefs pre false ++ wrapperDefs pre "js.lib.regex" ++ loopDefs mutantPre true ++ wrapperDefs mutantPre "js.lib.mut" ++
    JsRegexDispatch.defs

/-- The kernel types of the dialect: the shared form's types and the replacement part. -/
def types : List (TypeId × TypeDecl) := Noema.Regex.types ++ [(tplId, tplDecl)]

end TypeScriptPlugin.JsRegex

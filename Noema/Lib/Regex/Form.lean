import Noema.Lib.Regex.Dsl
/-!
# The shared regular-expression form (WG-6621)

One internal form for every dialect of regular expressions. A dialect's parser (in its plugin) produces a `Node`; the
matcher (`Noema.Regex.Matcher`) runs any `Node` under a `Params` value. Nothing here names a language.

## The form (`Node`)

* `empty`: matches the empty string.
* `char u`: the code unit `u`.
* `any dotAll`: one code unit; when `dotAll` is false, not one of the line ends of `Params.lineEnd`.
* `set neg items`: one code unit that is in the union of `items` (or not, when `neg`). An item is `range lo hi`
  (inclusive code units) or `cls kind neg` (the class `digit`, `word` or `space`, negated when `neg`).
* `seq xs`, `alt xs`: concatenation and ordered alternation (the first alternative that succeeds).
* `group idx n`: capturing group number `idx` (from 1, in order of the opening parenthesis).
* `rep lazy min max groups n`: repetition of `n`, at least `min` and at most `max` times (`max = none` is unbounded),
  greedy unless `lazy`. `groups` lists the capturing groups inside `n`: each iteration resets them (ECMA-262
  RepeatMatcher step 4).
* `bol multi`, `eol multi`: start and end of input, or of a line when `multi`.
* `wordb neg`: a word boundary (`\b`), or a non-boundary when `neg`.
* `look neg n`: lookahead, positive or negative (`neg`). Captures of a positive lookahead are kept.
* `backref idx`: the text last captured by group `idx`; an unset group matches the empty string.

The form has no flags: every flag is resolved by the parser into the node (`dotAll`, `multi`, the case folding of
`Node.fold`). The only matcher-level choices are the `Params` below.

## Parameters (`Params`)

The matcher has no character set of its own. A dialect gives the sets as data:

* `digit`, `word`, `space`: the inclusive code-unit ranges of `\d`, `\w` and `\s` (`\b` uses `word`);
* `lineEnd`: the units that end a line (`.` does not match them; `^` and `$` match beside them in multiline mode);
* `dollarFinalNewline`: `$` also matches before a final `LF` at the end of the input (.NET);
* `unsetBackrefFails`: a backreference to a group that did not participate fails (.NET) instead of matching the empty
  string (ECMAScript);
* `fold`: ASCII case folding, applied by the parser through `Node.fold`;
* `unitBits`: the string unit. Strings are UTF-16 code units, so only `16` is implemented; `Params.validate` refuses
  any other width by name.

Negated classes (`\D`, `\W`, `\S`, a negated set) are the complement of the ranges, so a dialect needs no further data
for them.

## Kernel encoding

`Node.encode` gives the node as a kernel constant (`regex.Node`, constructor order as in `types`). A dialect
parser therefore produces a `Node`; the translation embeds `Node.encode` in the call.
-/
namespace Noema.Regex

open Noema

/-- The class of a `cls` item. -/
inductive Kind where
  | digit | word | space
  deriving Repr, DecidableEq, Inhabited

/-- A member of a character set: an inclusive range of code units, or a class. -/
inductive Item where
  | range (lo hi : Nat)
  | cls (k : Kind) (neg : Bool)
  deriving Repr, DecidableEq, Inhabited

/-- The regular-expression form. -/
inductive Node where
  | empty
  | char (u : Nat)
  | any (dotAll : Bool)
  | set (neg : Bool) (items : List Item)
  | seq (xs : List Node)
  | alt (xs : List Node)
  | group (idx : Nat) (n : Node)
  | rep (lazy : Bool) (min : Nat) (max : Option Nat) (groups : List Nat) (n : Node)
  | bol (multi : Bool)
  | eol (multi : Bool)
  | wordb (neg : Bool)
  | look (neg : Bool) (n : Node)
  | backref (idx : Nat)
  deriving Inhabited

/-- The capturing groups occurring in a node, in order. -/
def Node.groups : Node → List Nat
  | .group i n => i :: n.groups
  | .seq xs => xs.attach.flatMap fun ⟨x, _⟩ => x.groups
  | .alt xs => xs.attach.flatMap fun ⟨x, _⟩ => x.groups
  | .rep _ _ _ _ n => n.groups
  | .look _ n => n.groups
  | _ => []

/-- The parameters of the matcher: the character sets and the line ends of a dialect, as data. -/
structure Params where
  /-- The inclusive ranges of the class `digit` (`\d`). -/
  digit : List (Nat × Nat) := [(48, 57)]
  /-- The inclusive ranges of the class `word` (`\w`, and the word characters of `\b`). -/
  word : List (Nat × Nat) := [(48, 57), (65, 90), (95, 95), (97, 122)]
  /-- The inclusive ranges of the class `space` (`\s`). -/
  space : List (Nat × Nat) := []
  /-- The units that end a line: `.` does not match them, and `^` and `$` match beside them in multiline mode. -/
  lineEnd : List (Nat × Nat) := [(10, 10), (13, 13), (0x2028, 0x2029)]
  /-- `$` also matches before a final LF at the end of the input (.NET); not in ECMAScript. -/
  dollarFinalNewline : Bool := false
  /-- A backreference to a group that did not take part in the match fails (.NET); in ECMAScript it matches the empty
  string. -/
  unsetBackrefFails : Bool := false
  /-- ASCII case folding, applied by the parser through `Node.fold`. -/
  fold : Bool := false
  /-- The string unit in bits: strings are UTF-16 code units, so `16`; the only width implemented. -/
  unitBits : Nat := 16
  deriving Repr, Inhabited

/-- Refuses, by name, a parameter whose meaning is not implemented. -/
def Params.validate (p : Params) : Except String Unit :=
  if p.unitBits != 16 then .error "regex.refused.unit-width"
  else .ok ()

/-- The ASCII case image of a code unit (a letter's other case; any other unit is itself). -/
def asciiToggle (u : Nat) : Nat :=
  if 65 ≤ u ∧ u ≤ 90 then u + 32 else if 97 ≤ u ∧ u ≤ 122 then u - 32 else u

/-- The ranges of the case images of the letters of a range. -/
def rangeImages (lo hi : Nat) : List Item :=
  let up := if max lo 65 ≤ min hi 90 then [Item.range (max lo 65 + 32) (min hi 90 + 32)] else []
  let low := if max lo 97 ≤ min hi 122 then [Item.range (max lo 97 - 32) (min hi 122 - 32)] else []
  up ++ low

/-- Case folding by normalisation (`Params.fold`): a character gains its ASCII case image, a set gains the images of
its ranges. A negated class under folding has no ASCII-image meaning in this form and is refused by name. -/
def Node.fold : Node → Except String Node
  | .char u => if asciiToggle u == u then .ok (.char u)
      else .ok (.set false [.range u u, .range (asciiToggle u) (asciiToggle u)])
  | .set neg items => do
      if items.any (fun | .cls _ true => true | _ => false) then .error "regex.refused.fold-negated-class"
      else
        let extra := items.flatMap fun | .range lo hi => rangeImages lo hi | _ => []
        .ok (.set neg (items ++ extra))
  | .seq xs => do return .seq (← xs.attach.mapM fun ⟨x, _⟩ => x.fold)
  | .alt xs => do return .alt (← xs.attach.mapM fun ⟨x, _⟩ => x.fold)
  | .group i n => do return .group i (← n.fold)
  | .rep l mn mx gs n => do return .rep l mn mx gs (← n.fold)
  | .look neg n => do return .look neg (← n.fold)
  | n => .ok n

/-! ### Kernel encoding -/

def nodeId : TypeId := "regex.Node"
def itemId : TypeId := "regex.Item"
def capsId : TypeId := "regex.Caps"
def resId : TypeId := "regex.Res"

def nodeTy : Ty := .adt nodeId []
def itemTy : Ty := .adt itemId []
def capsTy : Ty := .adt capsId []
def resTy : Ty := .adt resId []

/-- The kernel types of the form. `Node` constructors in order: `empty` 0, `char` 1, `any` 2, `set` 3, `seq` 4, `alt` 5,
`group` 6, `rep` 7, `bol` 8, `eol` 9, `wordb` 10, `look` 11, `backref` 12. `Item`: `range` 0, `cls` 1 (kind 0 digit, 1
word, 2 space). `Caps` (a list of captures, the newest first): `nil` 0, `cons` 1 (group, start, end, rest; start -1 when
the group is unset). `Res`: `none` 0, `some` 1 (the captures of a successful match). -/
def types : List (TypeId × TypeDecl) :=
  [ (nodeId, ⟨0, [⟨"empty", []⟩, ⟨"char", [.int]⟩, ⟨"any", [.bool]⟩, ⟨"set", [.bool, .array itemTy]⟩,
      ⟨"seq", [.array nodeTy]⟩, ⟨"alt", [.array nodeTy]⟩, ⟨"group", [.int, nodeTy]⟩,
      ⟨"rep", [.bool, .int, .int, .array .int, nodeTy]⟩, ⟨"bol", [.bool]⟩, ⟨"eol", [.bool]⟩, ⟨"wordb", [.bool]⟩,
      ⟨"look", [.bool, nodeTy]⟩, ⟨"backref", [.int]⟩]⟩),
    (itemId, ⟨0, [⟨"range", [.int, .int]⟩, ⟨"cls", [.int, .bool]⟩]⟩),
    (capsId, ⟨0, [⟨"nil", []⟩, ⟨"cons", [.int, .int, .int, capsTy]⟩]⟩),
    (resId, ⟨0, [⟨"none", []⟩, ⟨"some", [capsTy]⟩]⟩) ]

private def arrayE (t : Ty) (xs : List Expr) : Expr :=
  xs.foldl (fun acc x => .prim (.arrPush t) [acc, x]) (.prim (.arrEmpty t) [])

private def intE (i : Nat) : Expr := .lit (.int i)
private def boolE (b : Bool) : Expr := .lit (.bool b)

def Kind.code : Kind → Nat
  | .digit => 0 | .word => 1 | .space => 2

def encodeItem : Item → Expr
  | .range lo hi => .con itemId [] 0 [intE lo, intE hi]
  | .cls k neg => .con itemId [] 1 [intE k.code, boolE neg]

/-- The kernel constant of a node. -/
def Node.encode : Node → Expr
  | .empty => .con nodeId [] 0 []
  | .char u => .con nodeId [] 1 [intE u]
  | .any d => .con nodeId [] 2 [boolE d]
  | .set neg items => .con nodeId [] 3 [boolE neg, arrayE itemTy (items.map encodeItem)]
  | .seq xs => .con nodeId [] 4 [arrayE nodeTy (xs.attach.map fun ⟨x, _⟩ => x.encode)]
  | .alt xs => .con nodeId [] 5 [arrayE nodeTy (xs.attach.map fun ⟨x, _⟩ => x.encode)]
  | .group i n => .con nodeId [] 6 [intE i, n.encode]
  | .rep lazy mn mx gs n =>
      .con nodeId [] 7 [boolE lazy, intE mn, .lit (.int (match mx with | some m => (m : Int) | none => -1)),
        arrayE .int (gs.map intE), n.encode]
  | .bol m => .con nodeId [] 8 [boolE m]
  | .eol m => .con nodeId [] 9 [boolE m]
  | .wordb neg => .con nodeId [] 10 [boolE neg]
  | .look neg n => .con nodeId [] 11 [boolE neg, n.encode]
  | .backref i => .con nodeId [] 12 [intE i]

end Noema.Regex

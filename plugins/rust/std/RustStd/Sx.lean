/-!
# Surface syntax of the Rust standard-library models (WG-6442)

Models are written as S-expressions (`models/*.nm`).  This module is the reader: atoms, double-quoted
strings, `( )` and `[ ]` lists, `;` comments, and one template form that repeats a body over a list of
substitutions:

    (@each ($W) (u8 u16 u32) FORM...)          ; `$W` is replaced inside every atom and string
    (@each ($A $B) ((u8 8) (u16 16)) FORM...)  ; several variables take their values from a tuple

Everything is total: recursion is bounded by a fuel argument, never `partial`.
-/
namespace RustStd

inductive Sx where
  | atom (s : String)
  | str (s : String)
  | list (xs : List Sx)
  deriving Inhabited

namespace Sx

mutual
def fmt : Sx → String
  | .atom s => s
  | .str s => "\"" ++ s ++ "\""
  | .list xs => "(" ++ fmtList xs ++ ")"
def fmtList : List Sx → String
  | [] => ""
  | [x] => fmt x
  | x :: xs => fmt x ++ " " ++ fmtList xs
end

def isAtom (a : String) : Sx → Bool
  | .atom s => s == a
  | _ => false

def atomName? : Sx → Option String
  | .atom s => some s
  | _ => none

end Sx

/-! ## Reader -/

private def isDelim (c : Char) : Bool :=
  c == '(' || c == ')' || c == '[' || c == ']' || c == '"' || c == ';' || c.isWhitespace

/-- Reads an atom: characters up to a delimiter. -/
private def takeAtom : Nat → List Char → List Char → List Char × List Char
  | 0, acc, cs => (acc.reverse, cs)
  | fuel + 1, acc, cs =>
    match cs with
    | [] => (acc.reverse, [])
    | c :: rest => if isDelim c then (acc.reverse, cs) else takeAtom fuel (c :: acc) rest

private def hexVal (c : Char) : Option Nat :=
  if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - '0'.toNat)
  else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 'a'.toNat + 10)
  else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - 'A'.toNat + 10)
  else none

private def takeHex : Nat → Nat → List Char → Option (Nat × List Char)
  | 0, _, _ => none
  | fuel + 1, acc, cs =>
    match cs with
    | '}' :: rest => some (acc, rest)
    | c :: rest => match hexVal c with
      | some v => takeHex fuel (acc * 16 + v) rest
      | none => none
    | [] => none

/-- Reads a string body after the opening quote. -/
private def takeStr : Nat → List Char → List Char → Except String (List Char × List Char)
  | 0, _, _ => .error "string too long"
  | fuel + 1, acc, cs =>
    match cs with
    | [] => .error "unterminated string"
    | '"' :: rest => .ok (acc.reverse, rest)
    | '\\' :: 'n' :: rest => takeStr fuel ('\n' :: acc) rest
    | '\\' :: 't' :: rest => takeStr fuel ('\t' :: acc) rest
    | '\\' :: 'r' :: rest => takeStr fuel ('\r' :: acc) rest
    | '\\' :: '0' :: rest => takeStr fuel (Char.ofNat 0 :: acc) rest
    | '\\' :: '"' :: rest => takeStr fuel ('"' :: acc) rest
    | '\\' :: '\\' :: rest => takeStr fuel ('\\' :: acc) rest
    | '\\' :: 'u' :: '{' :: rest =>
      match takeHex 9 0 rest with
      | some (n, rest') =>
        if n.isValidChar then takeStr fuel (Char.ofNat n :: acc) rest'
        else .error "string escape: not a scalar value"
      | none => .error "bad \\u{..} escape"
    | '\\' :: _ => .error "unknown string escape"
    | c :: rest => takeStr fuel (c :: acc) rest

private def skipLine : Nat → List Char → List Char
  | 0, cs => cs
  | fuel + 1, cs =>
    match cs with
    | [] => []
    | '\n' :: rest => rest
    | _ :: rest => skipLine fuel rest

/-- Reader with an explicit stack of open lists (each held reversed). -/
private def readGo : Nat → List (List Sx) → List Char → Except String (List Sx)
  | 0, _, _ => .error "reader: input too large"
  | fuel + 1, stack, cs =>
    match cs with
    | [] =>
      match stack with
      | [top] => .ok top.reverse
      | _ => .error "unbalanced parentheses: missing )"
    | c :: rest =>
      if c.isWhitespace then readGo fuel stack rest
      else if c == ';' then readGo fuel stack (skipLine cs.length rest)
      else if c == '(' || c == '[' then readGo fuel ([] :: stack) rest
      else if c == ')' || c == ']' then
        match stack with
        | top :: parent :: more => readGo fuel ((Sx.list top.reverse :: parent) :: more) rest
        | _ => .error "unbalanced parentheses: extra )"
      else if c == '"' then
        match takeStr cs.length [] rest with
        | .error e => .error e
        | .ok (s, rest') =>
          match stack with
          | top :: more => readGo fuel ((Sx.str (String.ofList s) :: top) :: more) rest'
          | [] => .error "reader: empty stack"
      else
        let (a, rest') := takeAtom cs.length [] cs
        match stack with
        | top :: more => readGo fuel ((Sx.atom (String.ofList a) :: top) :: more) rest'
        | [] => .error "reader: empty stack"

def readSx (text : String) : Except String (List Sx) :=
  let cs := text.toList
  readGo (cs.length + 2) [[]] cs

/-! ## Templates -/

/-- Replaces every occurrence of a variable inside the text of atoms and strings. -/
def substText (m : List (String × String)) (s : String) : String :=
  m.foldl (fun acc (k, v) => acc.replace k v) s

def substSx (m : List (String × String)) : Nat → Sx → Sx
  | 0, x => x
  | fuel + 1, x =>
    match x with
    | .atom s => .atom (substText m s)
    | .str s => .str (substText m s)
    | .list xs => .list (xs.map (substSx m fuel))

/-- Expands `@each` forms, splicing the copies into the enclosing list. -/
def expandList : Nat → List Sx → Except String (List Sx)
  | 0, _ => .error "template nesting too deep"
  | fuel + 1, xs => do
    let mut out : List Sx := []
    for x in xs do
      match x with
      | .list (.atom "@each" :: .list vars :: .list items :: body) =>
        let names := vars.filterMap Sx.atomName?
        if names.length != vars.length then throw "@each: variables must be atoms"
        for it in items do
          let vals : List Sx :=
            match names, it with
            | [_], _ => [it]
            | _, .list vs => vs
            | _, _ => []
          if vals.length != names.length then throw s!"@each: item {it.fmt} does not match the variables"
          let sub := names.zip (vals.map fun v => match v with
            | .atom s => s | .str s => s | .list _ => v.fmt)
          let body' := body.map (substSx sub 100000)
          let body'' ← expandList fuel body'
          out := out ++ body''
      | .list ys =>
        let ys' ← expandList fuel ys
        out := out ++ [Sx.list ys']
      | other => out := out ++ [other]
    return out

def readModels (text : String) : Except String (List Sx) := do
  let xs ← readSx text
  expandList 4000 xs

end RustStd

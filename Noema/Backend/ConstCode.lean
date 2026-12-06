import Noema.Compile.IR
/-!
# Native backend: closed constants as compact text

A closed constructor expression of the IR (only `con` and `lit` nodes) always evaluates to
the same value, with no effect and no failure (`constValue`).  The native backend embeds
large ones as one string literal decoded once at run time, instead of a Lean term per
node: elaborating and compiling a program's embedded input data then costs a string, not
a term of its size.

Format (prefix, self-delimiting): a value is `C<type>,<tag>,<n>,` followed by its `n`
fields, or a literal `I<int>,` `B0` `B1` `S<chars>,<string>` `U`
`W<width><nat>,` (fixed width and float bit patterns) `Y<n>,<byte>,...`.  Strings carry
their length in characters, so any character may occur in them.  `decConst (encConst v) =
some v` is checked below on samples covering every case.
-/
namespace Noema.Backend

open Noema Noema.Compile

mutual
/-- The value of a closed constructor expression. -/
def constValue : IRExpr → Option IRValue
  | .lit l => some (.lit l)
  | .con t k args => (constValues args).map (.con t k)
  | _ => none
def constValues : List IRExpr → Option (List IRValue)
  | [] => some []
  | e :: es => do some ((← constValue e) :: (← constValues es))
end

def encNatC (n : Nat) : String := toString n ++ ","

def encStrC (s : String) : String := encNatC s.length ++ s

def encLitC : Lit → String
  | .int v => "I" ++ (if v < 0 then "-" else "") ++ encNatC v.natAbs
  | .bool b => if b then "B1" else "B0"
  | .str s => "S" ++ encStrC s
  | .unit => "U"
  | .u8 v => "W0" ++ encNatC v.toNat
  | .u16 v => "W1" ++ encNatC v.toNat
  | .u32 v => "W2" ++ encNatC v.toNat
  | .u64 v => "W3" ++ encNatC v.toNat
  | .i32 v => "W4" ++ encNatC v.toNat
  | .i64 v => "W5" ++ encNatC v.toNat
  | .f32 v => "W6" ++ encNatC v.toNat
  | .f64 v => "W7" ++ encNatC v.toNat
  | .bytes bs => "Y" ++ encNatC bs.bytes.length ++ String.join (bs.bytes.map fun b => encNatC b.toNat)

mutual
/-- The encoding of a closed value, appended to `acc`.  The string is only ever extended in order,
so its cost is linear in the size of the value (WG-6262: the former right-nested concatenation
copied every subterm's text once per enclosing level).  Arrays (`IRValue.arr`) have no literal
form, so they have no encoding (`none`): a constant containing one is not embedded. -/
def encConstAcc : IRValue → String → Option String
  | .lit l, acc => some (acc ++ encLitC l)
  | .con t k fs, acc => encConstFieldsAcc fs (acc ++ "C" ++ encStrC t ++ encNatC k ++ encNatC fs.length)
  | .clo f env, acc => encConstFieldsAcc env (acc ++ "K" ++ encNatC f ++ encNatC env.length)
  | .arr _, _ => none
def encConstFieldsAcc : List IRValue → String → Option String
  | [], acc => some acc
  | v :: vs, acc => (encConstAcc v acc).bind (encConstFieldsAcc vs)
end

/-- The encoding of a closed value (`none` when it contains an array). -/
def encConst (v : IRValue) : Option String := encConstAcc v ""

/-- Digits up to a comma. -/
def decNatC : List Char → Nat → Option (Nat × List Char)
  | ',' :: rest, acc => some (acc, rest)
  | c :: rest, acc => if c.isDigit then decNatC rest (acc * 10 + (c.toNat - '0'.toNat)) else none
  | [], _ => none

/-- The first `n` characters (in linear time in `n`). -/
def takeC : Nat → List Char → List Char → Option (List Char × List Char)
  | 0, cs, acc => some (acc.reverse, cs)
  | _ + 1, [], _ => none
  | n + 1, c :: cs, acc => takeC n cs (c :: acc)

def decStrC (cs : List Char) : Option (String × List Char) := do
  let (n, rest) ← decNatC cs 0
  let (s, r) ← takeC n rest []
  some (String.ofList s, r)

def decLitC : List Char → Option (Lit × List Char)
  | 'I' :: '-' :: cs => (decNatC cs 0).map fun (n, r) => (.int (-(n : Int)), r)
  | 'I' :: cs => (decNatC cs 0).map fun (n, r) => (.int n, r)
  | 'B' :: '0' :: cs => some (.bool false, cs)
  | 'B' :: '1' :: cs => some (.bool true, cs)
  | 'S' :: cs => (decStrC cs).map fun (s, r) => (.str s, r)
  | 'U' :: cs => some (.unit, cs)
  | 'W' :: w :: cs => (decNatC cs 0).bind fun (n, r) =>
    match w with
    | '0' => some (.u8 (UInt8.ofNat n), r) | '1' => some (.u16 (UInt16.ofNat n), r)
    | '2' => some (.u32 (UInt32.ofNat n), r) | '3' => some (.u64 (UInt64.ofNat n), r)
    | '4' => some (.i32 (UInt32.ofNat n), r) | '5' => some (.i64 (UInt64.ofNat n), r)
    | '6' => some (.f32 (UInt32.ofNat n), r) | '7' => some (.f64 (UInt64.ofNat n), r)
    | _ => none
  | 'Y' :: cs => do
    let (n, r) ← decNatC cs 0
    let rec bytes : Nat → List Char → List UInt8 → Option (List UInt8 × List Char)
      | 0, r, acc => some (acc.reverse, r)
      | m + 1, r, acc => (decNatC r 0).bind fun (b, r') => bytes m r' (UInt8.ofNat b :: acc)
    let (bs, r') ← bytes n r []
    some (.bytes (ByteArray.ofBytes bs), r')
  | _ => none

mutual
/-- Decode one value (fuel: the input length bounds the nesting). -/
def decConstV : Nat → List Char → Option (IRValue × List Char)
  | 0, _ => none
  | fuel + 1, 'C' :: cs => do
    let (t, r1) ← decStrC cs
    let (k, r2) ← decNatC r1 0
    let (n, r3) ← decNatC r2 0
    let (fs, r4) ← decConstVs fuel n r3
    some (.con t k fs, r4)
  | fuel + 1, 'K' :: cs => do
    let (f, r1) ← decNatC cs 0
    let (n, r2) ← decNatC r1 0
    let (env, r3) ← decConstVs fuel n r2
    some (.clo f env, r3)
  | _ + 1, cs => (decLitC cs).map fun (l, r) => (.lit l, r)
def decConstVs : Nat → Nat → List Char → Option (List IRValue × List Char)
  | _, 0, cs => some ([], cs)
  | 0, _ + 1, _ => none
  | fuel + 1, n + 1, cs => do
    let (v, r1) ← decConstV fuel cs
    let (vs, r2) ← decConstVs fuel n r1
    some (v :: vs, r2)
end

def decConst (s : String) : Option IRValue :=
  let cs := s.toList
  match decConstV (cs.length + 1) cs with
  | some (v, []) => some v
  | _ => none

/-! Round trips over every encoding case. -/

def constSamples : List IRValue :=
  [.con "lean.List" 1 [.lit (.int (-42)), .con "lean.List" 0 []],
   .con "T" 3 [.lit (.str "a,b\"c\nä€😀"), .lit (.str ""), .lit (.bool true), .lit (.bool false), .lit .unit],
   .con "W" 0 [.lit (.u8 255), .lit (.u16 65535), .lit (.u32 4294967295), .lit (.u64 18446744073709551615),
     .lit (.i32 2147483648), .lit (.i64 9223372036854775808), .lit (.f32 1065353216),
     .lit (.f64 4607182418800017408), .lit (.bytes (ByteArray.ofBytes [0, 1, 255])),
     .lit (.bytes (ByteArray.ofBytes []))],
   .lit (.int 123456789012345678901234567890), .lit (.int 0),
   .clo 3 [.lit (.int 1), .con "P" 0 []]]

mutual
/-- Structural equality of IR values (no `DecidableEq` instance on `IRValue`). -/
def irValueEq : IRValue → IRValue → Bool
  | .lit a, .lit b => a == b
  | .con t k fs, .con t' k' fs' => t == t' && k == k' && irValueEqs fs fs'
  | .clo f e, .clo f' e' => f == f' && irValueEqs e e'
  | _, _ => false  -- includes `.arr`: arrays are never closed constants (`encConst`)
def irValueEqs : List IRValue → List IRValue → Bool
  | [], [] => true
  | a :: as, b :: bs => irValueEq a b && irValueEqs as bs
  | _, _ => false
end

#guard constSamples.all fun v => match (encConst v).bind decConst with
  | some w => irValueEq v w
  | none => false

end Noema.Backend

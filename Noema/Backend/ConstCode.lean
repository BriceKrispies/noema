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
  | .i8 v => "W8" ++ encNatC v.toNat
  | .i16 v => "W9" ++ encNatC v.toNat
  | .u128 lo hi => "Wa" ++ encNatC (lo.toNat + 2 ^ 64 * hi.toNat)
  | .i128 lo hi => "Wb" ++ encNatC (lo.toNat + 2 ^ 64 * hi.toNat)
  | .char c => "Wc" ++ encNatC c.val.toNat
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

/-! ### Decoding

The decoder walks the string by position (`String.Pos.Raw`), so it allocates no character list; every
function takes the position of the next unread character and returns the position after what it
read.  Fuel (the string's byte size bounds the number of steps and the nesting) keeps every
definition structurally recursive. -/

/-- Digits up to a comma, from position `p`. -/
def decNatC (s : String) (p : String.Pos.Raw) (acc : Nat) : Nat → Option (Nat × String.Pos.Raw)
  | 0 => none
  | fuel + 1 =>
    if s.utf8ByteSize ≤ p.byteIdx then none
    else
      let c := String.Pos.Raw.get s p
      if c == ',' then some (acc, String.Pos.Raw.next s p)
      else if c.isDigit then decNatC s (String.Pos.Raw.next s p) (acc * 10 + (c.toNat - '0'.toNat)) fuel
      else none

/-- Position after `n` characters from `p` (`none` past the end). -/
def skipC (s : String) (p : String.Pos.Raw) : Nat → Option String.Pos.Raw
  | 0 => some p
  | n + 1 => if s.utf8ByteSize ≤ p.byteIdx then none else skipC s (String.Pos.Raw.next s p) n

def decStrC (s : String) (p : String.Pos.Raw) : Option (String × String.Pos.Raw) := do
  let (n, p1) ← decNatC s p 0 (s.utf8ByteSize + 1)
  let q ← skipC s p1 n
  some (String.Pos.Raw.extract s p1 q, q)

def decLitC (s : String) (p : String.Pos.Raw) : Option (Lit × String.Pos.Raw) :=
  if s.utf8ByteSize ≤ p.byteIdx then none else
  let p1 := String.Pos.Raw.next s p
  match String.Pos.Raw.get s p with
  | 'I' =>
    if String.Pos.Raw.get s p1 == '-' then
      (decNatC s (String.Pos.Raw.next s p1) 0 (s.utf8ByteSize + 1)).map fun (n, r) => (.int (-(n : Int)), r)
    else (decNatC s p1 0 (s.utf8ByteSize + 1)).map fun (n, r) => (.int n, r)
  | 'B' => if String.Pos.Raw.get s p1 == '0' then some (.bool false, String.Pos.Raw.next s p1)
           else if String.Pos.Raw.get s p1 == '1' then some (.bool true, String.Pos.Raw.next s p1) else none
  | 'S' => (decStrC s p1).map fun (str, r) => (.str str, r)
  | 'U' => some (.unit, p1)
  | 'W' =>
    (decNatC s (String.Pos.Raw.next s p1) 0 (s.utf8ByteSize + 1)).bind fun (n, r) =>
      match String.Pos.Raw.get s p1 with
      | '0' => some (.u8 (UInt8.ofNat n), r) | '1' => some (.u16 (UInt16.ofNat n), r)
      | '2' => some (.u32 (UInt32.ofNat n), r) | '3' => some (.u64 (UInt64.ofNat n), r)
      | '4' => some (.i32 (UInt32.ofNat n), r) | '5' => some (.i64 (UInt64.ofNat n), r)
      | '6' => some (.f32 (UInt32.ofNat n), r) | '7' => some (.f64 (UInt64.ofNat n), r)
      | '8' => some (.i8 (UInt8.ofNat n), r) | '9' => some (.i16 (UInt16.ofNat n), r)
      | 'a' => if n < 2 ^ 128 then some (.u128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64)), r) else none
      | 'b' => if n < 2 ^ 128 then some (.i128 (UInt64.ofNat n) (UInt64.ofNat (n / 2 ^ 64)), r) else none
      | 'c' => match charOfNat n with | .ok c => some (.char c, r) | .error _ => none
      | _ => none
  | 'Y' => do
    let (n, r) ← decNatC s p1 0 (s.utf8ByteSize + 1)
    let rec bytes : Nat → String.Pos.Raw → List UInt8 → Option (List UInt8 × String.Pos.Raw)
      | 0, r, acc => some (acc.reverse, r)
      | m + 1, r, acc => (decNatC s r 0 (s.utf8ByteSize + 1)).bind fun (b, r') => bytes m r' (UInt8.ofNat b :: acc)
    let (bs, r') ← bytes n r []
    some (.bytes (ByteArray.ofBytes bs), r')
  | _ => none

mutual
/-- Decode one value from position `p` (fuel: the input size bounds the nesting). -/
def decConstV (s : String) : Nat → String.Pos.Raw → Option (IRValue × String.Pos.Raw)
  | 0, _ => none
  | fuel + 1, p =>
    if s.utf8ByteSize ≤ p.byteIdx then none else
    match String.Pos.Raw.get s p with
    | 'C' => do
      let (t, r1) ← decStrC s (String.Pos.Raw.next s p)
      let (k, r2) ← decNatC s r1 0 (s.utf8ByteSize + 1)
      let (n, r3) ← decNatC s r2 0 (s.utf8ByteSize + 1)
      let (fs, r4) ← decConstVs s fuel n r3
      some (.con t k fs, r4)
    | 'K' => do
      let (f, r1) ← decNatC s (String.Pos.Raw.next s p) 0 (s.utf8ByteSize + 1)
      let (n, r2) ← decNatC s r1 0 (s.utf8ByteSize + 1)
      let (env, r3) ← decConstVs s fuel n r2
      some (.clo f env, r3)
    | _ => (decLitC s p).map fun (l, r) => (.lit l, r)
def decConstVs (s : String) : Nat → Nat → String.Pos.Raw → Option (List IRValue × String.Pos.Raw)
  | _, 0, p => some ([], p)
  | 0, _ + 1, _ => none
  | fuel + 1, n + 1, p => do
    let (v, r1) ← decConstV s fuel p
    let (vs, r2) ← decConstVs s fuel n r1
    some (v :: vs, r2)
end

def decConst (s : String) : Option IRValue :=
  match decConstV s (s.utf8ByteSize + 1) ⟨0⟩ with
  | some (v, p) => if p.byteIdx == s.utf8ByteSize then some v else none
  | none => none

/-! Round trips over every encoding case. -/

def constSamples : List IRValue :=
  [.con "lean.List" 1 [.lit (.int (-42)), .con "lean.List" 0 []],
   .con "T" 3 [.lit (.str "a,b\"c\nä€😀"), .lit (.str ""), .lit (.bool true), .lit (.bool false), .lit .unit],
   .con "W" 0 [.lit (.u8 255), .lit (.u16 65535), .lit (.u32 4294967295), .lit (.u64 18446744073709551615),
     .lit (.i32 2147483648), .lit (.i64 9223372036854775808), .lit (.f32 1065353216),
     .lit (.f64 4607182418800017408), .lit (.bytes (ByteArray.ofBytes [0, 1, 255])),
     .lit (.bytes (ByteArray.ofBytes [])),
     .lit (.i8 128), .lit (.i16 32768), .lit (.u128 18446744073709551615 18446744073709551615),
     .lit (.i128 0 9223372036854775808), .lit (.char (Char.ofNat 1114111)), .lit (.char 'a')],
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

import RustTranslate.Eval
/-!
# The agreement corpus (WG-6441)

Which translated functions are run, and with which inputs.  A function is a candidate when it is a free function with
no type parameters, its signature is scalars and `&str`, and everything it can reach is translated (or a stand-in).
Inputs are the edge classes of each parameter type plus values from a fixed-seed generator; the plan is plain text so
the Lean run and the Rust run read the same file:

```
fn <id> <unique path> <parameter types, comma separated> <result type>
case <id> <argument tokens>
```

Tokens: integers in decimal, `true` / `false`, a `char` as its code point, floats as `0x<bits>`, a string as
`s:<hex of its UTF-8 bytes>`.
-/
namespace RustTranslate
open Noema

/-- The fixed seed of the corpus (the plan says so; the harness and the run never draw their own values). -/
def corpusSeed : UInt64 := 0x4E4F454D41363434

def xorshift (x : UInt64) : UInt64 :=
  let x := x ^^^ (x <<< 13)
  let x := x ^^^ (x >>> 7)
  x ^^^ (x <<< 17)

def hashStr (s : String) : UInt64 :=
  s.toUTF8.foldl (fun h b => (h ^^^ b.toUInt64) * 0x100000001B3) 0xCBF29CE484222325

/-- The kernel type of a Rust type name of the corpus, and its width if an integer. -/
def corpusTy : String → Option Ty
  | "bool" => some .bool | "char" => some .char | "f32" => some .f32 | "f64" => some .f64
  | "&str" => some .str | "()" => some .unit
  | n => (StandIn.intW? n).map IntWidth.ty

def intEdges (w : IntWidth) : List Int :=
  let mx := w.maxInt
  let mn := w.minInt
  ([0, 1, 2, 3, 7, 8, 15, 16, 31, 32, 63, 64, 127, 128, 255, 256, 1000, 65535, 65536, -1, -2, -128, -129, mn, mn + 1, mx, mx - 1,
    mx / 2, mx / 2 + 1, 4294967295, 4294967296, 9223372036854775807, -9223372036854775808] : List Int).filter w.inRange
    |>.eraseDups

def charEdges : List Nat := [0x61, 0x5A, 0x30, 0x20, 0x7F, 0xE9, 0x3B1, 0x1F600, 0x10FFFF, 0, 0xD7FF, 0xE000, 0x22, 0x27]

def f32Edges : List Nat :=
  [0x00000000, 0x80000000, 0x3F800000, 0xBF800000, 0x3F000000, 0x00000001, 0x007FFFFF, 0x00800000, 0x7F7FFFFF,
   0x7F800000, 0xFF800000, 0x7FC00000, 0x40490FDB, 0x4B800000, 0x4B7FFFFF, 0x437F8000, 0xC2F00000]

def f64Edges : List Nat :=
  [0x0000000000000000, 0x8000000000000000, 0x3FF0000000000000, 0xBFF0000000000000, 0x3FE0000000000000,
   0x0000000000000001, 0x000FFFFFFFFFFFFF, 0x0010000000000000, 0x7FEFFFFFFFFFFFFF, 0x7FF0000000000000,
   0xFFF0000000000000, 0x7FF8000000000000, 0x400921FB54442D18, 0x4340000000000000, 0x433FFFFFFFFFFFFF,
   0x406FF00000000000, 0xC05E000000000000]

def strPool : List String :=
  ["", "a", "abc", "  x ", "'quoted'", "\"dq\"", "0x1f", "self", "main", "let", "fn", "u32", "_x", "x_y9", "1abc",
   "αβγ", "日本語", "a/b/c.nyn", "std::io", "::", "ab\u0000cd", "'", "\"", "if", "else", "return", "true", "Self",
   "kernel", "compute", "fragment", "f32", "r#raw", "tab\tsep", "ünï", "x", "0", "9", "/usr/lib", "name=value", "name = value"]

def hexTok (n : Nat) (digits : Nat) : String :=
  let h := Nat.toDigits 16 n
  "0x" ++ String.ofList (List.replicate (digits - h.length) '0' ++ h)

/-- The edge tokens of a parameter type. -/
def edgeTokens (ty : String) : List String :=
  match ty with
  | "bool" => ["true", "false"]
  | "char" => charEdges.map toString
  | "f32" => f32Edges.map (hexTok · 8)
  | "f64" => f64Edges.map (hexTok · 16)
  | "&str" => strPool.map fun s => "s:" ++ hexOf s.toUTF8
  | "()" => ["()"]
  | n => match StandIn.intW? n with
    | some w => (intEdges w).map toString
    | none => []

/-- A pseudo-random token of a type: an integer of the width (a mix of full-range and small values), a char, bits. -/
def randomToken (ty : String) (r : UInt64) : String :=
  match ty with
  | "char" => toString (match [0x61 + (r.toNat % 26), r.toNat % 0xD800, 0xE000 + (r.toNat % 0x1000)] with
      | xs => xs.getD ((r.toNat / 7) % 3) 0x61)
  | "f32" => hexTok (r.toNat % 4294967296) 8
  | "f64" => hexTok r.toNat 16
  | "bool" => if r % 2 == 0 then "true" else "false"
  | "&str" => (match strPool[r.toNat % strPool.length]? with | some s => "s:" ++ hexOf s.toUTF8 | none => "s:")
  | "()" => "()"
  | n => match StandIn.intW? n with
    | some w =>
      let bits := (r.toNat / 11) % (w.bits + 1)
      let v : Nat := (xorshift r).toNat * (2 ^ 64) + (xorshift (xorshift r)).toNat
      let m := v % (2 ^ bits)
      toString (w.toInt (m % w.modulus))
    | none => "0"

structure Cand where
  path : String
  params : List String
  ret : String

/-- Up to `limit` argument lists: all combinations of edge tokens if they fit, else a seeded sample of them mixed with
random tokens. -/
def casesOf (c : Cand) (limit : Nat) : List (List String) :=
  let edges := c.params.map edgeTokens
  let total := edges.foldl (fun n e => n * e.length) 1
  if c.params.isEmpty then [[]]
  else if total ≤ limit then
    edges.foldr (fun e acc => e.flatMap fun t => acc.map (t :: ·)) [[]]
  else
    let seed := corpusSeed ^^^ hashStr c.path
    let (_, out) := (List.range limit).foldl (fun (st : UInt64 × List (List String)) _ =>
      let (s, acc) := st
      let (s, toks) := c.params.foldl (fun (st2 : UInt64 × List String) p =>
        let s1 := xorshift st2.1
        let es := edgeTokens p
        let tok :=
          if (s1 / 3) % 4 == 0 then randomToken p (xorshift s1)
          else es.getD (s1.toNat % (max es.length 1)) "0"
        (s1, st2.2 ++ [tok])) (s, [])
      (s, acc ++ [toks])) (xorshift seed, [])
    out

/-- Parse a token as the literal of kernel type `ty`. -/
def parseLit (ty : String) (tok : String) : Option Lit :=
  match ty with
  | "bool" => if tok == "true" then some (.bool true) else if tok == "false" then some (.bool false) else none
  | "char" => tok.toNat?.bind fun n => if h : n.isValidChar then some (.char (Char.ofNatAux n h)) else none
  | "f32" => (hexNat? (tok.drop 2).toString).map fun n => .f32 (UInt32.ofNat n)
  | "f64" => (hexNat? (tok.drop 2).toString).map fun n => .f64 (UInt64.ofNat n)
  | "()" => some .unit
  | "&str" =>
    if tok.startsWith "s:" then
      (unhex (tok.drop 2).toString).bind fun bs => (String.fromUTF8? bs).map Lit.str
    else none
  | n => match StandIn.intW? n with
    | some w => (parseInt? tok).map fun i => w.lit (w.wrap i)
    | none => none
where
  hexNat? (s : String) : Option Nat :=
    s.foldl (fun acc c => acc.bind fun a => (if c.isDigit then some (c.toNat - 48)
      else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 87) else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - 55) else none).map
        fun d => a * 16 + d) (some 0)
  unhex (s : String) : Option ByteArray :=
    let cs := s.toList
    let rec go : List Char → List UInt8 → Option (List UInt8)
      | a :: b :: rest, acc => (hexNat? (String.ofList [a, b])).bind fun n => go rest (n.toUInt8 :: acc)
      | [], acc => some acc.reverse
      | _, _ => none
    termination_by cs => cs.length
    decreasing_by all_goals simp +arith
    (go cs []).map fun l => ⟨l.toArray⟩
  parseInt? (s : String) : Option Int :=
    if s.startsWith "-" then (s.drop 1).toString.toNat?.map fun n => -(n : Int) else s.toNat?.map fun n => (n : Int)

end RustTranslate

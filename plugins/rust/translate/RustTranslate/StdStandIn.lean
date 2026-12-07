import RustTranslate.Census
/-!
# Test stand-ins for standard-library items (WG-6441)

The translation rules call standard-library items as `rust.std.<path>` (NAMING.md).  Those models are WG-6442's.  The
agreement run needs the few the sampled functions call, so this module defines them, only as stand-ins for the run:
each one is a plain kernel expression of the item's documented behaviour, and the agreement run tests it like any
other function (it is called by functions whose results are compared with the Rust build).  Nothing outside the
agreement run refers to this module.  A stand-in is looked up from the item's readable path (`stdDisplay`), because the
unique path only numbers the impl.
-/
namespace RustTranslate
open Noema

namespace StandIn

def optionT : TypeId := "rust.std.core::option::Option"
def resultT : TypeId := "rust.std.core::result::Result"
def orderingT : TypeId := "rust.std.core::cmp::Ordering"
def tryFromErrT : TypeId := "rust.std.core::num::error::TryFromIntError"

def types : List (TypeId × TypeDecl) :=
  [ (optionT, ⟨1, [⟨"None", []⟩, ⟨"Some", [.tvar 0]⟩]⟩),
    (resultT, ⟨2, [⟨"Ok", [.tvar 0]⟩, ⟨"Err", [.tvar 1]⟩]⟩),
    (orderingT, ⟨0, [⟨"Less", []⟩, ⟨"Equal", []⟩, ⟨"Greater", []⟩]⟩),
    (tryFromErrT, ⟨0, [⟨"TryFromIntError", []⟩]⟩) ]

def intW? : String → Option IntWidth
  | "u8" => some .u8 | "u16" => some .u16 | "u32" => some .u32 | "u64" => some .u64 | "usize" => some .u64
  | "u128" => some .u128 | "i8" => some .i8 | "i16" => some .i16 | "i32" => some .i32 | "i64" => some .i64
  | "isize" => some .i64 | "i128" => some .i128 | _ => none

def unit : Expr := .lit .unit
def litU (w : IntWidth) (n : Nat) : B := B.lit (IntRules.lit w n)
def v (n : Nat) : B := B.var n
def optTy (t : Ty) : Ty := .adt optionT [t]
def none_ (t : Ty) : B := B.con optionT [t] 0 []
def some_ (t : Ty) (x : B) : B := B.con optionT [t] 1 [x]

def def2 (params : List (Nat × Ty)) (ret : Ty) (nt : Nat) (body : B) : DefDecl :=
  { params := nt, ty := curryTy (params.map (·.2)) ret, body := B.close (entryFn params ret body) }

def toInt (w : IntWidth) (x : B) : B := B.lift1 (fun a => .prim (.iToInt w) [a]) x
def ofInt (w : IntWidth) (x : B) : B := B.lift1 (fun a => .prim (.iOfInt w) [a]) x

/-- `x` clamped to the range of `w`, `x` an unbounded integer. -/
def saturate (w : IntWidth) (r : B) : B :=
  B.ite (B.prim .intLt [r, B.lit (IntRules.int w.minInt)]) (litU w (w.wrap w.minInt))
    (B.ite (B.prim .intLt [B.lit (IntRules.int w.maxInt), r]) (litU w (w.wrap w.maxInt)) (ofInt w r))

def exactOp (op : IntOp) (w : IntWidth) (a b : B) : B :=
  B.prim (match op with | .add => .intAdd | .sub => .intSub | _ => .intMul) [toInt w a, toInt w b]

/-- Count from the low end: the index of the first set bit, else the width. -/
def trailingZeros (w : IntWidth) (a : B) : B :=
  (List.range w.bits).foldr
    (fun i acc => B.ite (B.prim (.iCmp .ne w) [B.prim (.iBin .and w) [a, litU w (2 ^ i)], litU w 0])
      (B.lit (IntRules.lit .u32 i)) acc)
    (B.lit (IntRules.lit .u32 w.bits))

def leadingZeros (w : IntWidth) (a : B) : B :=
  (List.range w.bits).foldr
    (fun k acc => B.ite (B.prim (.iCmp .ne w) [B.prim (.iBin .and w) [a, litU w (2 ^ (w.bits - 1 - k))], litU w 0])
      (B.lit (IntRules.lit .u32 k)) acc)
    (B.lit (IntRules.lit .u32 w.bits))

/-- `s[off + i ..]` starts with `p[i ..]` byte by byte. -/
def bytesEqAtName : DefId := "rust.std.standin.bytes_eq_at"

def bytesEqAt : DefDecl :=
  let s := Ty.str
  def2 [(1, s), (2, s), (3, .int), (4, .int)] .bool 0
    (B.ite (B.prim .intLt [v 4, B.prim .strByteLen [v 2]])
      (B.ite (B.prim (.iCmp .eq .u8) [B.prim .strByteAt [v 1, B.prim .intAdd [v 3, v 4]], B.prim .strByteAt [v 2, v 4]])
        (B.appN (B.ref bytesEqAtName []) [v 1, v 2, v 3, B.prim .intAdd [v 4, B.lit (IntRules.int 1)]])
        (B.lit (IntRules.bool false)))
      (B.lit (IntRules.bool true)))

def containsFromName : DefId := "rust.std.standin.contains_from"

def containsFrom : DefDecl :=
  let s := Ty.str
  def2 [(1, s), (2, s), (3, .int)] .bool 0
    (B.ite (B.prim .intLt [B.prim .intSub [B.prim .strByteLen [v 1], B.prim .strByteLen [v 2]], v 3])
      (B.lit (IntRules.bool false))
      (B.ite (B.appN (B.ref bytesEqAtName []) [v 1, v 2, v 3, B.lit (IntRules.int 0)])
        (B.lit (IntRules.bool true))
        (B.appN (B.ref containsFromName []) [v 1, v 2, B.prim .intAdd [v 3, B.lit (IntRules.int 1)]])))

def helpersBase : List (DefId × DefDecl) := [(bytesEqAtName, bytesEqAt), (containsFromName, containsFrom)]

def strLen (s : B) : B := B.lift1 (fun a => .prim (.iOfInt .u64) [.prim .strByteLen [a]]) s

/-- The stand-in for a method of an integer type. -/
def intMethod (w : IntWidth) (name : String) : Option DefDecl :=
  let t := w.ty
  let bin := fun (f : B → B → B) => some (def2 [(1, t), (2, t)] t 0 (f (v 1) (v 2)))
  match name with
  | "wrapping_add" => bin fun a b => B.prim (.iBin .add w) [a, b]
  | "wrapping_sub" => bin fun a b => B.prim (.iBin .sub w) [a, b]
  | "wrapping_mul" => bin fun a b => B.prim (.iBin .mul w) [a, b]
  | "saturating_add" => bin fun a b => saturate w (exactOp .add w a b)
  | "saturating_sub" => bin fun a b => saturate w (exactOp .sub w a b)
  | "saturating_mul" => bin fun a b => saturate w (exactOp .mul w a b)
  | "div_ceil" =>
    bin fun a b =>
      B.ite (B.prim (.iCmp .gt w) [B.prim (.iBin .rem w) [a, b], litU w 0])
        (B.prim (.iBin .add w) [B.prim (.iBin .div w) [a, b], litU w 1]) (B.prim (.iBin .div w) [a, b])
  | "wrapping_shl" =>
    some (def2 [(1, t), (2, .u32)] t 0 (B.lift2 (IntRules.shift .shl w .u32) (v 1) (v 2)))
  | "wrapping_shr" =>
    some (def2 [(1, t), (2, .u32)] t 0 (B.lift2 (IntRules.shift .shr w .u32) (v 1) (v 2)))
  | "checked_shl" =>
    some (def2 [(1, t), (2, .u32)] (optTy t) 0
      (B.ite (B.prim (.iCmp .lt .u32) [v 2, litU .u32 w.bits])
        (some_ t (B.lift2 (IntRules.shift .shl w .u32) (v 1) (v 2))) (none_ t)))
  | "checked_shr" =>
    some (def2 [(1, t), (2, .u32)] (optTy t) 0
      (B.ite (B.prim (.iCmp .lt .u32) [v 2, litU .u32 w.bits])
        (some_ t (B.lift2 (IntRules.shift .shr w .u32) (v 1) (v 2))) (none_ t)))
  | "trailing_zeros" => some (def2 [(1, t)] .u32 0 (trailingZeros w (v 1)))
  | "leading_zeros" => some (def2 [(1, t)] .u32 0 (leadingZeros w (v 1)))
  | "MAX" => some { params := 0, ty := t, body := B.close (litU w (w.wrap w.maxInt)) }
  | "MIN" => some { params := 0, ty := t, body := B.close (litU w (w.wrap w.minInt)) }
  | _ => none

/-- `From<S> for D`, a lossless conversion. -/
def fromImpl (s d : String) : Option DefDecl :=
  match s, d with
  | "bool", _ =>
    (intW? d).map fun w => def2 [(1, .bool)] w.ty 0 (B.lift1 (IntRules.boolToInt w) (v 1))
  | "u32", "f64" => some (def2 [(1, .u32)] .f64 0 (B.lift1 (IntRules.intToFloat .u32 .f64) (v 1)))
  | "f32", "f64" => some (def2 [(1, .f32)] .f64 0 (B.prim .fExt [v 1]))
  | _, _ =>
    match intW? s, intW? d with
    | some a, some b => some (def2 [(1, a.ty)] b.ty 0 (B.lift1 (IntRules.intToInt a b) (v 1)))
    | _, _ => none

def tryFromImpl (s d : String) : Option DefDecl :=
  match intW? s, intW? d with
  | some a, some b =>
    let r : Ty := .adt resultT [b.ty, .adt tryFromErrT []]
    let ok := B.con resultT [b.ty, .adt tryFromErrT []] 0 [B.lift1 (IntRules.intToInt a b) (v 1)]
    let err := B.con resultT [b.ty, .adt tryFromErrT []] 1 [B.con tryFromErrT [] 0 []]
    some (def2 [(1, a.ty)] r 0
      (B.ite (B.prim .boolAnd
        [B.prim .intLe [toInt a (v 1), B.lit (IntRules.int b.maxInt)],
         B.prim .intLe [B.lit (IntRules.int b.minInt), toInt a (v 1)]]) ok err))
  | _, _ => none

/-- The closure convention of `NAMING.md`: a closure parameter bounded by `FnMut` or `FnOnce` is the pair of its code
and its state, the code takes the state first and returns the result with the final state, and the function returns
the final pair after its result. -/
def pairTy (f : Ty) (ins : List Ty) (out : Ty) : Ty :=
  .adt (tupleName 2) [curryTy (f :: ins) (.adt (tupleName 2) [out, f]), f]

/-- Call the closure pair `fv` on `args`; `k` builds the result from the call's result and the final pair. -/
def callPair (fv : B) (f : Ty) (ins : List Ty) (out : Ty) (args : List B) (k : B → B → B) : B :=
  let codeTy := curryTy (f :: ins) (.adt (tupleName 2) [out, f])
  B.caseF fv [(2, fun cs =>
    B.caseF (B.appN (v (cs.getD 0 0)) (v (cs.getD 1 0) :: args)) [(2, fun rs =>
      k (v (rs.getD 0 0)) (B.con (tupleName 2) [codeTy, f] 0 [v (cs.getD 0 0), v (rs.getD 1 0)]))])]

def ret2 (r : Ty) (f : Ty) (ins : List Ty) (out : Ty) (a b : B) : B :=
  B.con (tupleName 2) [r, pairTy f ins out] 0 [a, b]

/-- `Option<T>` methods (the type parameters are the impl's `T`, then the method's own). -/
def optionMethod (name : String) : Option DefDecl :=
  let t : Ty := .tvar 0
  let u : Ty := .tvar 1
  let f : Ty := .tvar 2
  let opt := optTy t
  match name with
  | "is_some" => some (def2 [(1, opt)] .bool 1
      (B.caseF (v 1) [(0, fun _ => B.lit (IntRules.bool false)), (1, fun _ => B.lit (IntRules.bool true))]))
  | "is_none" => some (def2 [(1, opt)] .bool 1
      (B.caseF (v 1) [(0, fun _ => B.lit (IntRules.bool true)), (1, fun _ => B.lit (IntRules.bool false))]))
  | "unwrap_or" => some (def2 [(1, opt), (2, t)] t 1
      (B.caseF (v 1) [(0, fun _ => v 2), (1, fun ns => v (ns.getD 0 0))]))
  | "map" => some (def2 [(1, opt), (2, pairTy f [t] u)] (.adt (tupleName 2) [optTy u, pairTy f [t] u]) 3
      (B.caseF (v 1) [(0, fun _ => ret2 (optTy u) f [t] u (none_ u) (v 2)),
        (1, fun ns => callPair (v 2) f [t] u [v (ns.getD 0 0)] fun r p => ret2 (optTy u) f [t] u (some_ u r) p)]))
  | "and_then" => some (def2 [(1, opt), (2, pairTy f [t] (optTy u))] (.adt (tupleName 2) [optTy u, pairTy f [t] (optTy u)]) 3
      (B.caseF (v 1) [(0, fun _ => ret2 (optTy u) f [t] (optTy u) (none_ u) (v 2)),
        (1, fun ns => callPair (v 2) f [t] (optTy u) [v (ns.getD 0 0)] fun r p => ret2 (optTy u) f [t] (optTy u) r p)]))
  | "map_or" => some (def2 [(1, opt), (2, u), (3, pairTy f [t] u)] (.adt (tupleName 2) [u, pairTy f [t] u]) 3
      (B.caseF (v 1) [(0, fun _ => ret2 u f [t] u (v 2) (v 3)),
        (1, fun ns => callPair (v 3) f [t] u [v (ns.getD 0 0)] fun r p => ret2 u f [t] u r p)]))
  | "is_some_and" => some (def2 [(1, opt), (2, pairTy u [t] .bool)] (.adt (tupleName 2) [.bool, pairTy u [t] .bool]) 2
      (B.caseF (v 1) [(0, fun _ => ret2 .bool u [t] .bool (B.lit (IntRules.bool false)) (v 2)),
        (1, fun ns => callPair (v 2) u [t] .bool [v (ns.getD 0 0)] fun r p => ret2 .bool u [t] .bool r p)]))
  | _ => none

/-- `bool::then_some`. -/
def thenSome : DefDecl :=
  def2 [(1, .bool), (2, .tvar 0)] (optTy (.tvar 0)) 1 (B.ite (v 1) (some_ (.tvar 0) (v 2)) (none_ (.tvar 0)))

def isSpace (b : B) : B :=
  B.prim .boolOr [B.prim (.iCmp .eq .u8) [b, litU .u8 32],
    B.prim .boolAnd [B.prim (.iCmp .ge .u8) [b, litU .u8 9], B.prim (.iCmp .le .u8) [b, litU .u8 13]]]

def trimStartName : DefId := "rust.std.standin.trim_start_from"
def trimEndName : DefId := "rust.std.standin.trim_end_to"

/-- The index of the first non-space byte at or after `i`. -/
def trimStartFrom : DefDecl :=
  def2 [(1, .str), (2, .int)] .int 0
    (B.ite (B.prim .intLt [v 2, B.prim .strByteLen [v 1]])
      (B.ite (isSpace (B.prim .strByteAt [v 1, v 2]))
        (B.appN (B.ref trimStartName []) [v 1, B.prim .intAdd [v 2, B.lit (IntRules.int 1)]]) (v 2))
      (v 2))

/-- The index after the last non-space byte, looking down from `i`. -/
def trimEndTo : DefDecl :=
  def2 [(1, .str), (2, .int)] .int 0
    (B.ite (B.prim .intLt [B.lit (IntRules.int 0), v 2])
      (B.ite (isSpace (B.prim .strByteAt [v 1, B.prim .intSub [v 2, B.lit (IntRules.int 1)]]))
        (B.appN (B.ref trimEndName []) [v 1, B.prim .intSub [v 2, B.lit (IntRules.int 1)]]) (v 2))
      (v 2))

def trimHelpers : List (DefId × DefDecl) := [(trimStartName, trimStartFrom), (trimEndName, trimEndTo)]

/-- `str::trim_start` and `str::trim`, for ASCII white space only (the stand-in is not the model of WG-6442). -/
def trimMethod (name : String) : Option DefDecl :=
  let from_ := B.appN (B.ref trimStartName []) [v 1, B.lit (IntRules.int 0)]
  let len := B.prim .strByteLen [v 1]
  match name with
  | "trim_start" => some (def2 [(1, .str)] .str 0 (B.prim .strSlice [v 1, from_, B.prim .intSub [len, from_]]))
  | "trim" =>
    some (def2 [(1, .str)] .str 0
      (B.bind 5 from_ (B.bind 6 (B.appN (B.ref trimEndName []) [v 1, B.prim .strByteLen [v 1]])
        (B.prim .strSlice [v 1, v 5, B.ite (B.prim .intLt [v 6, v 5]) (B.lit (IntRules.int 0)) (B.prim .intSub [v 6, v 5])]))))
  | _ => none

/-- `str::strip_prefix(&str)`. -/
def stripPrefix : DefDecl :=
  def2 [(1, .str), (2, .str)] (optTy .str) 0
    (B.ite (B.prim .intLe [B.prim .strByteLen [v 2], B.prim .strByteLen [v 1]])
      (B.ite (B.appN (B.ref bytesEqAtName []) [v 1, v 2, B.lit (IntRules.int 0), B.lit (IntRules.int 0)])
        (some_ .str (B.prim .strSlice [v 1, B.prim .strByteLen [v 2], B.prim .intSub [B.prim .strByteLen [v 1], B.prim .strByteLen [v 2]]]))
        (none_ .str))
      (none_ .str))

/-- `starts_with(char)` / `ends_with(char)` for an ASCII character. -/
def charPattern (name : String) : Option DefDecl :=
  let code := B.prim .charToU32 [v 2]
  let n := B.prim .strByteLen [v 1]
  let nonEmpty := B.prim .intLt [B.lit (IntRules.int 0), n]
  let isAscii := B.prim (.iCmp .lt .u32) [code, litU .u32 128]
  let byteIs := fun (i : B) => B.prim (.iCmp .eq .u8) [B.prim .strByteAt [v 1, i], B.lift1 (IntRules.intToInt .u32 .u8) code]
  match name with
  | "starts_with" => some (def2 [(1, .str), (2, .char)] .bool 0
      (B.ite isAscii (B.ite nonEmpty (byteIs (B.lit (IntRules.int 0))) (B.lit (IntRules.bool false)))
        (B.fail .bool "non-ASCII char pattern")))
  | "ends_with" => some (def2 [(1, .str), (2, .char)] .bool 0
      (B.ite isAscii (B.ite nonEmpty (byteIs (B.prim .intSub [n, B.lit (IntRules.int 1)])) (B.lit (IntRules.bool false)))
        (B.fail .bool "non-ASCII char pattern")))
  | _ => none

def resultUnwrapOr : DefDecl :=
  def2 [(1, .adt resultT [.tvar 0, .tvar 1]), (2, .tvar 0)] (.tvar 0) 2
    (B.caseF (v 1) [(1, fun ns => v (ns.getD 0 0)), (1, fun _ => v 2)])

def strMethod (name : String) : Option DefDecl :=
  match name with
  | "len" => some (def2 [(1, .str)] .u64 0 (strLen (v 1)))
  | "is_empty" => some (def2 [(1, .str)] .bool 0 (B.prim (.iCmp .eq .u64) [strLen (v 1), litU .u64 0]))
  | _ => none

/-- `s.starts_with(p)`, `s.ends_with(p)`, `s.contains(p)` for `p: &str`. -/
def strPattern (name : String) : Option DefDecl :=
  let lens := fun (a b : B) => B.prim .intLe [B.prim .strByteLen [b], B.prim .strByteLen [a]]
  let f := B.lit (IntRules.bool false)
  match name with
  | "starts_with" => some (def2 [(1, .str), (2, .str)] .bool 0
      (B.ite (lens (v 1) (v 2)) (B.appN (B.ref bytesEqAtName []) [v 1, v 2, B.lit (IntRules.int 0), B.lit (IntRules.int 0)]) f))
  | "ends_with" => some (def2 [(1, .str), (2, .str)] .bool 0
      (B.ite (lens (v 1) (v 2))
        (B.appN (B.ref bytesEqAtName []) [v 1, v 2, B.prim .intSub [B.prim .strByteLen [v 1], B.prim .strByteLen [v 2]], B.lit (IntRules.int 0)]) f))
  | "contains" => some (def2 [(1, .str), (2, .str)] .bool 0
      (B.appN (B.ref containsFromName []) [v 1, v 2, B.lit (IntRules.int 0)]))
  | _ => none

/-- `Ord::max` and `Ord::min` at an integer type. -/
def ordMethod (w : IntWidth) (name : String) : Option DefDecl :=
  let t := w.ty
  match name with
  | "max" => some (def2 [(1, t), (2, t)] t 0 (B.ite (B.prim (.iCmp .gt w) [v 1, v 2]) (v 1) (v 2)))
  | "min" => some (def2 [(1, t), (2, t)] t 0 (B.ite (B.prim (.iCmp .le w) [v 1, v 2]) (v 1) (v 2)))
  | _ => none

def afterLast (s : String) (sep : String) : String := (s.splitOn sep).getLast?.getD s

/-- The readable path parts: for `core::num::<impl u64>::wrapping_mul`, ("u64", "wrapping_mul"). -/
def implOf (display : String) (prefix_ : String) : Option (String × String) :=
  if display.startsWith prefix_ then
    let rest := (display.drop prefix_.length).toString
    match rest.splitOn ">::" with
    | [ty, name] => some (ty, name)
    | _ => none
  else none

/-- The stand-in for the model named `name` (readable path `display`), if there is one. -/
def forName (name display : String) : Option DefDecl :=
  match name.splitOn "@" with
  | [base, arg] =>
    if base == "rust.std.core::cmp::Ord::max" then (intW? arg).bind (ordMethod · "max")
    else if base == "rust.std.core::cmp::Ord::min" then (intW? arg).bind (ordMethod · "min")
    else if arg == "&str" then
      (if afterLast base "::" == "strip_prefix" then some stripPrefix else strPattern (afterLast base "::"))
    else if arg == "char" then charPattern (afterLast base "::")
    else none
  | _ =>
    match implOf display "core::num::<impl " with
    | some (t, m) => (intW? t).bind (intMethod · m)
    | none =>
      if display == "core::f32::<impl f32>::to_bits" then some (def2 [(1, .f32)] .u32 0 (B.prim (.fToBits .f32) [v 1]))
      else if display == "core::f32::<impl f32>::from_bits" then some (def2 [(1, .u32)] .f32 0 (B.prim (.fOfBits .f32) [v 1]))
      else if display == "core::f64::<impl f64>::to_bits" then some (def2 [(1, .f64)] .u64 0 (B.prim (.fToBits .f64) [v 1]))
      else if display == "core::f64::<impl f64>::from_bits" then some (def2 [(1, .u64)] .f64 0 (B.prim (.fOfBits .f64) [v 1]))
      else if display == "core::bool::<impl bool>::then_some" then some thenSome
      else if display.startsWith "core::str::<impl str>::" then
        (match strMethod (afterLast display "::") with | some d => some d | none => trimMethod (afterLast display "::"))
      else if display.startsWith "std::option::Option::<T>::" then optionMethod (afterLast display "::")
      else if display == "std::result::Result::<T, E>::unwrap_or" then some resultUnwrapOr
      else if display.contains "std::convert::From<" then
        -- `std::convert::num::<impl std::convert::From<S> for D>::from`
        match ((display.splitOn "From<").getD 1 "").splitOn "> for " with
        | [s, rest] => fromImpl s ((rest.splitOn ">").getD 0 "")
        | _ => none
      else if display.contains "std::convert::TryFrom<" then
        match ((display.splitOn "TryFrom<").getD 1 "").splitOn "> for " with
        | [s, rest] => tryFromImpl s ((rest.splitOn ">").getD 0 "")
        | _ => none
      else none

/-- Every instance name the stand-ins provide (the translation picks these over the generic names). -/
def instanceNames : List String :=
  let ints := ["u8", "u16", "u32", "u64", "usize", "u128", "i8", "i16", "i32", "i64", "isize", "i128"]
  (ints.flatMap fun t => [s!"rust.std.core::cmp::Ord::max@{t}", s!"rust.std.core::cmp::Ord::min@{t}"]) ++
  (["starts_with", "ends_with", "contains", "strip_prefix"].map fun m => "rust.std.core::str::{impl#0}::" ++ m ++ "@&str") ++
  (["starts_with", "ends_with"].map fun m => "rust.std.core::str::{impl#0}::" ++ m ++ "@char")

def helpers : List (DefId × DefDecl) := helpersBase ++ trimHelpers

end StandIn
end RustTranslate

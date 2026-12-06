import Noema.Meta.Package
/-!
# Quotation and unquotation

`quoteX : X → Value` represents a kernel term as a Noema value of the matching
`meta.` type (`Noema.Meta.Package`); `unquoteX : Value → Option X` is its
partial inverse.  Unquotation is total on well-formed quotations and returns
`none` on anything else (wrong type name, wrong constructor index, wrong arity,
a negative integer where a natural is expected, a non-literal where a literal
is expected).  It never inspects closures.

Theorems:
* `unquote_quote*` — unquote after quote is the identity;
* `valTy_quote*` — a quotation has the meta type, in any program that contains
  the meta package (`HasMeta`).
-/
namespace Noema
namespace Meta

/-! ## Leaf encodings -/

def qI (v : Int) : Value := .lit (.int v)
def qNat (n : Nat) : Value := qI n
def qStr (s : String) : Value := .lit (.str s)
def qBool (b : Bool) : Value := .lit (.bool b)
def qU64 (v : UInt64) : Value := .lit (.u64 v)

def dI : Value → Option Int | .lit (.int v) => some v | _ => none
/-- A natural number; a negative integer is a decoding failure. -/
def dNat : Value → Option Nat
  | .lit (.int v) => if 0 ≤ v then some v.toNat else none
  | _ => none
def dStr : Value → Option String | .lit (.str s) => some s | _ => none
def dBool : Value → Option Bool | .lit (.bool b) => some b | _ => none
def dU64 : Value → Option UInt64 | .lit (.u64 v) => some v | _ => none

theorem dI_qI (v : Int) : dI (qI v) = some v := rfl
theorem dNat_qNat (n : Nat) : dNat (qNat n) = some n := by simp [dNat, qNat, qI]
theorem dStr_qStr (s : String) : dStr (qStr s) = some s := rfl
theorem dBool_qBool (b : Bool) : dBool (qBool b) = some b := rfl
theorem dU64_qU64 (v : UInt64) : dU64 (qU64 v) = some v := rfl
theorem dNat_neg (v : Int) (h : v < 0) : dNat (qI v) = none := by
  simp [dNat, qI]; omega

/-! ## Lists of strings -/

def qNil : Value := .con "meta.List" 0 []
def qCons (h t : Value) : Value := .con "meta.List" 1 [h, t]

def quoteStrs : List String → Value
  | [] => qNil
  | s :: ss => qCons (qStr s) (quoteStrs ss)

def unquoteStrs : Value → Option (List String)
  | .con "meta.List" 0 [] => some []
  | .con "meta.List" 1 [h, t] => do
    let s ← dStr h
    let ss ← unquoteStrs t
    some (s :: ss)
  | _ => none

theorem unquote_quoteStrs : (l : List String) → unquoteStrs (quoteStrs l) = some l
  | [] => rfl
  | s :: ss => by simp [quoteStrs, qCons, unquoteStrs, dStr_qStr, unquote_quoteStrs ss]

/-! ## Types -/

mutual
def quoteTy : Ty → Value
  | .int => .con "meta.Ty" 0 []
  | .bool => .con "meta.Ty" 1 []
  | .str => .con "meta.Ty" 2 []
  | .unit => .con "meta.Ty" 3 []
  | .u64 => .con "meta.Ty" 4 []
  | .tvar i => .con "meta.Ty" 5 [qNat i]
  | .arrow a e b => .con "meta.Ty" 6 [quoteTy a, quoteStrs e, quoteTy b]
  | .adt n as => .con "meta.Ty" 7 [qStr n, quoteTyList as]
  | .u8 => .con "meta.Ty" 8 []
  | .u16 => .con "meta.Ty" 9 []
  | .u32 => .con "meta.Ty" 10 []
  | .i32 => .con "meta.Ty" 11 []
  | .i64 => .con "meta.Ty" 12 []
  | .f32 => .con "meta.Ty" 13 []
  | .f64 => .con "meta.Ty" 14 []
  | .bytes => .con "meta.Ty" 15 []
  | .array t => .con "meta.Ty" 16 [quoteTy t]
  | .i8 => .con "meta.Ty" 17 []
  | .i16 => .con "meta.Ty" 18 []
  | .u128 => .con "meta.Ty" 19 []
  | .i128 => .con "meta.Ty" 20 []
  | .char => .con "meta.Ty" 21 []
def quoteTyList : List Ty → Value
  | [] => qNil
  | t :: ts => qCons (quoteTy t) (quoteTyList ts)
end

mutual
def unquoteTy : Value → Option Ty
  | .con "meta.Ty" 0 [] => some .int
  | .con "meta.Ty" 1 [] => some .bool
  | .con "meta.Ty" 2 [] => some .str
  | .con "meta.Ty" 3 [] => some .unit
  | .con "meta.Ty" 4 [] => some .u64
  | .con "meta.Ty" 5 [i] => do
    let i ← dNat i
    some (.tvar i)
  | .con "meta.Ty" 6 [a, e, b] => do
    let a ← unquoteTy a
    let e ← unquoteStrs e
    let b ← unquoteTy b
    some (.arrow a e b)
  | .con "meta.Ty" 7 [n, as] => do
    let n ← dStr n
    let as ← unquoteTyList as
    some (.adt n as)
  | .con "meta.Ty" 8 [] => some .u8
  | .con "meta.Ty" 9 [] => some .u16
  | .con "meta.Ty" 10 [] => some .u32
  | .con "meta.Ty" 11 [] => some .i32
  | .con "meta.Ty" 12 [] => some .i64
  | .con "meta.Ty" 13 [] => some .f32
  | .con "meta.Ty" 14 [] => some .f64
  | .con "meta.Ty" 15 [] => some .bytes
  | .con "meta.Ty" 16 [t] => do
    let t ← unquoteTy t
    some (.array t)
  | .con "meta.Ty" 17 [] => some .i8
  | .con "meta.Ty" 18 [] => some .i16
  | .con "meta.Ty" 19 [] => some .u128
  | .con "meta.Ty" 20 [] => some .i128
  | .con "meta.Ty" 21 [] => some .char
  | _ => none
def unquoteTyList : Value → Option (List Ty)
  | .con "meta.List" 0 [] => some []
  | .con "meta.List" 1 [h, t] => do
    let h ← unquoteTy h
    let t ← unquoteTyList t
    some (h :: t)
  | _ => none
end

mutual
theorem unquote_quoteTy : (t : Ty) → unquoteTy (quoteTy t) = some t
  | .int | .bool | .str | .unit | .u64 | .u8 | .u16 | .u32 | .i32 | .i64 | .f32 | .f64
  | .bytes | .i8 | .i16 | .u128 | .i128 | .char => rfl
  | .tvar i => by simp [quoteTy, unquoteTy, dNat_qNat]
  | .array a => by simp [quoteTy, unquoteTy, unquote_quoteTy a]
  | .arrow a e b => by
      simp [quoteTy, unquoteTy, unquote_quoteTy a, unquote_quoteStrs e, unquote_quoteTy b]
  | .adt n as => by simp [quoteTy, unquoteTy, dStr_qStr, unquote_quoteTyList as]
theorem unquote_quoteTyList : (ts : List Ty) → unquoteTyList (quoteTyList ts) = some ts
  | [] => rfl
  | t :: ts => by
      simp [quoteTyList, qCons, unquoteTyList, unquote_quoteTy t, unquote_quoteTyList ts]
end

/-! ## Literals and primitives -/

def quoteLit : Lit → Value
  | .int v => .con "meta.Lit" 0 [qI v]
  | .bool b => .con "meta.Lit" 1 [qBool b]
  | .str s => .con "meta.Lit" 2 [qStr s]
  | .unit => .con "meta.Lit" 3 []
  | .u64 v => .con "meta.Lit" 4 [qU64 v]
  | .u8 v => .con "meta.Lit" 5 [.lit (.u8 v)]
  | .u16 v => .con "meta.Lit" 6 [.lit (.u16 v)]
  | .u32 v => .con "meta.Lit" 7 [.lit (.u32 v)]
  | .i32 v => .con "meta.Lit" 8 [.lit (.i32 v)]
  | .i64 v => .con "meta.Lit" 9 [.lit (.i64 v)]
  | .f32 v => .con "meta.Lit" 10 [.lit (.f32 v)]
  | .f64 v => .con "meta.Lit" 11 [.lit (.f64 v)]
  | .bytes v => .con "meta.Lit" 12 [.lit (.bytes v)]
  | .i8 v => .con "meta.Lit" 13 [.lit (.i8 v)]
  | .i16 v => .con "meta.Lit" 14 [.lit (.i16 v)]
  | .u128 lo hi => .con "meta.Lit" 15 [qU64 lo, qU64 hi]
  | .i128 lo hi => .con "meta.Lit" 16 [qU64 lo, qU64 hi]
  | .char c => .con "meta.Lit" 17 [.lit (.char c)]

def unquoteLit : Value → Option Lit
  | .con "meta.Lit" 0 [v] => (dI v).map .int
  | .con "meta.Lit" 1 [b] => (dBool b).map .bool
  | .con "meta.Lit" 2 [s] => (dStr s).map .str
  | .con "meta.Lit" 3 [] => some .unit
  | .con "meta.Lit" 4 [v] => (dU64 v).map .u64
  | .con "meta.Lit" 5 [.lit (.u8 v)] => some (.u8 v)
  | .con "meta.Lit" 6 [.lit (.u16 v)] => some (.u16 v)
  | .con "meta.Lit" 7 [.lit (.u32 v)] => some (.u32 v)
  | .con "meta.Lit" 8 [.lit (.i32 v)] => some (.i32 v)
  | .con "meta.Lit" 9 [.lit (.i64 v)] => some (.i64 v)
  | .con "meta.Lit" 10 [.lit (.f32 v)] => some (.f32 v)
  | .con "meta.Lit" 11 [.lit (.f64 v)] => some (.f64 v)
  | .con "meta.Lit" 12 [.lit (.bytes v)] => some (.bytes v)
  | .con "meta.Lit" 13 [.lit (.i8 v)] => some (.i8 v)
  | .con "meta.Lit" 14 [.lit (.i16 v)] => some (.i16 v)
  | .con "meta.Lit" 15 [lo, hi] => do some (.u128 (← dU64 lo) (← dU64 hi))
  | .con "meta.Lit" 16 [lo, hi] => do some (.i128 (← dU64 lo) (← dU64 hi))
  | .con "meta.Lit" 17 [.lit (.char c)] => some (.char c)
  | _ => none

theorem unquote_quoteLit : (l : Lit) → unquoteLit (quoteLit l) = some l
  | .int v => by simp [quoteLit, unquoteLit, dI_qI]
  | .bool b => by simp [quoteLit, unquoteLit, dBool_qBool]
  | .str s => by simp [quoteLit, unquoteLit, dStr_qStr]
  | .unit => rfl
  | .u64 v => by simp [quoteLit, unquoteLit, dU64_qU64]
  | .u8 _ | .u16 _ | .u32 _ | .i32 _ | .i64 _ | .f32 _ | .f64 _ | .bytes _ | .i8 _ | .i16 _ | .char _ => rfl
  | .u128 lo hi | .i128 lo hi => by simp [quoteLit, unquoteLit, dU64_qU64]

/-- Constructor index of a primitive: its canonical tag. -/
def primIndex (p : Prim) : Nat := Canon.primToNat p

def primTable : List Prim :=
  [.intAdd, .intSub, .intMul, .intDiv, .intMod, .intNeg, .intLt, .intLe, .intEq,
   .boolNot, .boolAnd, .boolOr, .boolEq, .strAppend, .strEq, .strLen, .strOfInt,
   .u64Add, .u64Sub, .u64Mul, .u64AddChecked, .u64SubChecked, .u64MulChecked,
   .u64Lt, .u64Eq, .u64OfInt, .u64ToInt]

theorem primNames_length : primNames.length = primTable.length := rfl

/-- Fields of a primitive's quotation. -/
def primFields : Prim → List Value
  | .iBin o w => [qNat o.toN, qNat w.toN]
  | .iUn o w => [qNat o.toN, qNat w.toN]
  | .iCmp c w => [qNat c.toN, qNat w.toN]
  | .iConv s d => [qNat s.toN, qNat d.toN]
  | .iOfInt w | .iToInt w => [qNat w.toN]
  | .fBin o w => [qNat o.toN, qNat w.toN]
  | .fUn o w => [qNat o.toN, qNat w.toN]
  | .fCmp c w => [qNat c.toN, qNat w.toN]
  | .fFma w | .fUno w | .fOfInt w | .fToInt w | .fToBits w | .fOfBits w => [qNat w.toN]
  | .fToIntSat w d => [qNat w.toN, qNat d.toN]
  | .bytesGet k | .bytesSet k => [qNat k.toN]
  | .charCmp c => [qNat c.toN]
  | .callForeign id ps r => [qStr id, quoteTyList ps, quoteTy r]
  | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t | .arrEmpty t => [quoteTy t]
  | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => [quoteTy t, quoteTy s]
  | _ => []

def quotePrim (p : Prim) : Value := .con "meta.Prim" (primIndex p) (primFields p)

def dEnum {α : Type} (ofN : Nat → Option α) (v : Value) : Option α := do ofN (← dNat v)

/-- Array primitives (canonical tags 52 – 62), by tag and fields. -/
def unquoteArrPrim (k : Nat) : List Value → Option Prim
  | [t] => do
    let t ← unquoteTy t
    if k = 52 then some (.arrMake t) else if k = 53 then some (.arrLen t)
    else if k = 54 then some (.arrGet t) else if k = 55 then some (.arrSet t)
    else if k = 56 then some (.arrPush t) else if k = 57 then some (.arrSlice t)
    else if k = 62 then some (.arrEmpty t) else none
  | [t, s] => do
    let t ← unquoteTy t
    let s ← unquoteTy s
    if k = 58 then some (.arrFold t s) else if k = 59 then some (.arrMap t s)
    else if k = 60 then some (.arrFoldK t s) else if k = 61 then some (.arrMapK t s) else none
  | _ => none

def unquotePrim : Value → Option Prim
  | .con "meta.Prim" 27 [o, w] => do some (.iBin (← dEnum IntOp.ofN o) (← dEnum IntWidth.ofN w))
  | .con "meta.Prim" 28 [o, w] => do some (.iUn (← dEnum IntUnOp.ofN o) (← dEnum IntWidth.ofN w))
  | .con "meta.Prim" 29 [o, w] => do some (.iCmp (← dEnum NumCmp.ofN o) (← dEnum IntWidth.ofN w))
  | .con "meta.Prim" 30 [s, d] => do some (.iConv (← dEnum IntWidth.ofN s) (← dEnum IntWidth.ofN d))
  | .con "meta.Prim" 31 [w] => do some (.iOfInt (← dEnum IntWidth.ofN w))
  | .con "meta.Prim" 32 [w] => do some (.iToInt (← dEnum IntWidth.ofN w))
  | .con "meta.Prim" 33 [o, w] => do some (.fBin (← dEnum FloatOp.ofN o) (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 34 [o, w] => do some (.fUn (← dEnum FloatUnOp.ofN o) (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 35 [w] => do some (.fFma (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 36 [o, w] => do some (.fCmp (← dEnum NumCmp.ofN o) (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 37 [w] => do some (.fUno (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 38 [] => some .fExt
  | .con "meta.Prim" 39 [] => some .fTrunc
  | .con "meta.Prim" 40 [w] => do some (.fOfInt (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 41 [w] => do some (.fToInt (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 42 [w, d] => do
    some (.fToIntSat (← dEnum FloatWidth.ofN w) (← dEnum IntWidth.ofN d))
  | .con "meta.Prim" 43 [w] => do some (.fToBits (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 44 [w] => do some (.fOfBits (← dEnum FloatWidth.ofN w))
  | .con "meta.Prim" 45 [] => some .bytesMake
  | .con "meta.Prim" 46 [] => some .bytesLen
  | .con "meta.Prim" 47 [k] => do some (.bytesGet (← dEnum MemScalar.ofN k))
  | .con "meta.Prim" 48 [k] => do some (.bytesSet (← dEnum MemScalar.ofN k))
  | .con "meta.Prim" 49 [] => some .bytesSlice
  | .con "meta.Prim" 50 [] => some .bytesConcat
  | .con "meta.Prim" 51 [id, ps, r] => do
    some (.callForeign (← dStr id) (← unquoteTyList ps) (← unquoteTy r))
  | .con "meta.Prim" 63 [] => some .strLt
  | .con "meta.Prim" 64 [] => some .strByteLen
  | .con "meta.Prim" 65 [] => some .strByteAt
  | .con "meta.Prim" 66 [] => some .strOfBytes
  | .con "meta.Prim" 67 [] => some .strSlice
  | .con "meta.Prim" 68 [] => some .charOfU32
  | .con "meta.Prim" 69 [] => some .charToU32
  | .con "meta.Prim" 70 [c] => do some (.charCmp (← dEnum NumCmp.ofN c))
  | .con "meta.Prim" k fs => if k < 52 then (if fs = [] then primTable[k]? else none) else unquoteArrPrim k fs
  | _ => none

theorem dEnum_qNat {α : Type} {toN : α → Nat} {ofN : Nat → Option α} (h : ∀ a, ofN (toN a) = some a)
    (a : α) : dEnum ofN (qNat (toN a)) = some a := by
  simp [dEnum, dNat_qNat, h]

theorem unquote_quotePrim (p : Prim) : unquotePrim (quotePrim p) = some p := by
  cases p
  case arrMake | arrLen | arrGet | arrSet | arrPush | arrSlice | arrFold | arrMap | arrFoldK | arrMapK
      | arrEmpty =>
    all_goals simp [quotePrim, unquotePrim, unquoteArrPrim, primIndex, Canon.primToNat, primFields,
      unquote_quoteTy]
  all_goals first
    | rfl
    | simp [quotePrim, unquotePrim, primIndex, Canon.primToNat, primFields, dStr_qStr,
        unquote_quoteTyList, unquote_quoteTy,
        dEnum_qNat IntOp.ofN_toN, dEnum_qNat IntWidth.ofN_toN, dEnum_qNat IntUnOp.ofN_toN,
        dEnum_qNat NumCmp.ofN_toN, dEnum_qNat FloatOp.ofN_toN, dEnum_qNat FloatUnOp.ofN_toN,
        dEnum_qNat FloatWidth.ofN_toN, dEnum_qNat MemScalar.ofN_toN]

/-! ## Expressions -/

mutual
def quoteExpr : Expr → Value
  | .var i => .con "meta.Expr" 0 [qNat i]
  | .lit l => .con "meta.Expr" 1 [quoteLit l]
  | .fn d e c b => .con "meta.Expr" 2 [quoteTy d, quoteStrs e, quoteTy c, quoteExpr b]
  | .app f a => .con "meta.Expr" 3 [quoteExpr f, quoteExpr a]
  | .letE v b => .con "meta.Expr" 4 [quoteExpr v, quoteExpr b]
  | .ref d ts => .con "meta.Expr" 5 [qStr d, quoteTyList ts]
  | .con t ts k as => .con "meta.Expr" 6 [qStr t, quoteTyList ts, qNat k, quoteExprList as]
  | .case s as => .con "meta.Expr" 7 [quoteExpr s, quoteExprList as]
  | .prim p as => .con "meta.Expr" 8 [quotePrim p, quoteExprList as]
  | .ite c t e => .con "meta.Expr" 9 [quoteExpr c, quoteExpr t, quoteExpr e]
  | .perform o a => .con "meta.Expr" 10 [qStr o, quoteExpr a]
  | .fail t m => .con "meta.Expr" 11 [quoteTy t, qStr m]
def quoteExprList : List Expr → Value
  | [] => qNil
  | e :: es => qCons (quoteExpr e) (quoteExprList es)
end

mutual
def unquoteExpr : Value → Option Expr
  | .con "meta.Expr" 0 [i] => do
    let i ← dNat i
    some (.var i)
  | .con "meta.Expr" 1 [l] => do
    let l ← unquoteLit l
    some (.lit l)
  | .con "meta.Expr" 2 [d, e, c, b] => do
    let d ← unquoteTy d
    let e ← unquoteStrs e
    let c ← unquoteTy c
    let b ← unquoteExpr b
    some (.fn d e c b)
  | .con "meta.Expr" 3 [f, a] => do
    let f ← unquoteExpr f
    let a ← unquoteExpr a
    some (.app f a)
  | .con "meta.Expr" 4 [v, b] => do
    let v ← unquoteExpr v
    let b ← unquoteExpr b
    some (.letE v b)
  | .con "meta.Expr" 5 [d, ts] => do
    let d ← dStr d
    let ts ← unquoteTyList ts
    some (.ref d ts)
  | .con "meta.Expr" 6 [t, ts, k, as] => do
    let t ← dStr t
    let ts ← unquoteTyList ts
    let k ← dNat k
    let as ← unquoteExprList as
    some (.con t ts k as)
  | .con "meta.Expr" 7 [s, as] => do
    let s ← unquoteExpr s
    let as ← unquoteExprList as
    some (.case s as)
  | .con "meta.Expr" 8 [p, as] => do
    let p ← unquotePrim p
    let as ← unquoteExprList as
    some (.prim p as)
  | .con "meta.Expr" 9 [c, t, e] => do
    let c ← unquoteExpr c
    let t ← unquoteExpr t
    let e ← unquoteExpr e
    some (.ite c t e)
  | .con "meta.Expr" 10 [o, a] => do
    let o ← dStr o
    let a ← unquoteExpr a
    some (.perform o a)
  | .con "meta.Expr" 11 [t, m] => do
    let t ← unquoteTy t
    let m ← dStr m
    some (.fail t m)
  | _ => none
def unquoteExprList : Value → Option (List Expr)
  | .con "meta.List" 0 [] => some []
  | .con "meta.List" 1 [h, t] => do
    let h ← unquoteExpr h
    let t ← unquoteExprList t
    some (h :: t)
  | _ => none
end

mutual
theorem unquote_quoteExpr : (e : Expr) → unquoteExpr (quoteExpr e) = some e
  | .var i => by simp [quoteExpr, unquoteExpr, dNat_qNat]
  | .lit l => by simp [quoteExpr, unquoteExpr, unquote_quoteLit]
  | .fn d e c b => by
      simp [quoteExpr, unquoteExpr, unquote_quoteTy, unquote_quoteStrs, unquote_quoteExpr b]
  | .app f a => by simp [quoteExpr, unquoteExpr, unquote_quoteExpr f, unquote_quoteExpr a]
  | .letE v b => by simp [quoteExpr, unquoteExpr, unquote_quoteExpr v, unquote_quoteExpr b]
  | .ref d ts => by simp [quoteExpr, unquoteExpr, dStr_qStr, unquote_quoteTyList]
  | .con t ts k as => by
      simp [quoteExpr, unquoteExpr, dStr_qStr, unquote_quoteTyList, dNat_qNat,
        unquote_quoteExprList as]
  | .case s as => by
      simp [quoteExpr, unquoteExpr, unquote_quoteExpr s, unquote_quoteExprList as]
  | .prim p as => by
      simp [quoteExpr, unquoteExpr, unquote_quotePrim, unquote_quoteExprList as]
  | .ite c t e => by
      simp [quoteExpr, unquoteExpr, unquote_quoteExpr c, unquote_quoteExpr t,
        unquote_quoteExpr e]
  | .perform o a => by simp [quoteExpr, unquoteExpr, dStr_qStr, unquote_quoteExpr a]
  | .fail t m => by simp [quoteExpr, unquoteExpr, unquote_quoteTy, dStr_qStr]
theorem unquote_quoteExprList : (es : List Expr) →
    unquoteExprList (quoteExprList es) = some es
  | [] => rfl
  | e :: es => by
      simp [quoteExprList, qCons, unquoteExprList, unquote_quoteExpr e,
        unquote_quoteExprList es]
end

/-! ## Declarations and objects -/

def quoteCtors : List CtorDecl → Value
  | [] => qNil
  | c :: cs => qCons (.con "meta.Ctor" 0 [qStr c.name, quoteTyList c.fields]) (quoteCtors cs)

def unquoteCtors : Value → Option (List CtorDecl)
  | .con "meta.List" 0 [] => some []
  | .con "meta.List" 1 [.con "meta.Ctor" 0 [n, fs], t] => do
    let n ← dStr n
    let fs ← unquoteTyList fs
    let t ← unquoteCtors t
    some (⟨n, fs⟩ :: t)
  | _ => none

theorem unquote_quoteCtors : (cs : List CtorDecl) → unquoteCtors (quoteCtors cs) = some cs
  | [] => rfl
  | c :: cs => by
      simp [quoteCtors, qCons, unquoteCtors, dStr_qStr, unquote_quoteTyList,
        unquote_quoteCtors cs]

def quoteDefDecl (d : DefDecl) : Value :=
  .con "meta.Obj" 0 [qNat d.params, quoteTy d.ty, quoteExpr d.body]
def quoteTypeDecl (d : TypeDecl) : Value :=
  .con "meta.Obj" 1 [qNat d.arity, quoteCtors d.ctors]
def quoteEffDecl (d : EffDecl) : Value :=
  .con "meta.Obj" 2 [quoteTy d.arg, quoteTy d.res]

/-- Only definitions, types and effects are quotable (`meta.Obj`). -/
def quoteObj : SemObject → Option Value
  | .defn d => some (quoteDefDecl d)
  | .type d => some (quoteTypeDecl d)
  | .effect d => some (quoteEffDecl d)
  | _ => none

def unquoteObj : Value → Option SemObject
  | .con "meta.Obj" 0 [p, t, b] => do
    let p ← dNat p
    let t ← unquoteTy t
    let b ← unquoteExpr b
    some (.defn ⟨p, t, b⟩)
  | .con "meta.Obj" 1 [a, cs] => do
    let a ← dNat a
    let cs ← unquoteCtors cs
    some (.type ⟨a, cs⟩)
  | .con "meta.Obj" 2 [a, r] => do
    let a ← unquoteTy a
    let r ← unquoteTy r
    some (.effect ⟨a, r⟩)
  | _ => none

theorem unquote_quoteDefDecl (d : DefDecl) : unquoteObj (quoteDefDecl d) = some (.defn d) := by
  simp [quoteDefDecl, unquoteObj, dNat_qNat, unquote_quoteTy, unquote_quoteExpr]
theorem unquote_quoteTypeDecl (d : TypeDecl) : unquoteObj (quoteTypeDecl d) = some (.type d) := by
  simp [quoteTypeDecl, unquoteObj, dNat_qNat, unquote_quoteCtors]
theorem unquote_quoteEffDecl (d : EffDecl) : unquoteObj (quoteEffDecl d) = some (.effect d) := by
  simp [quoteEffDecl, unquoteObj, unquote_quoteTy]

theorem unquote_quoteObj {o : SemObject} {v : Value} (h : quoteObj o = some v) :
    unquoteObj v = some o := by
  cases o <;> simp [quoteObj] at h <;> subst h
  · exact unquote_quoteTypeDecl _
  · exact unquote_quoteEffDecl _
  · exact unquote_quoteDefDecl _

/-! ## Typing of quotations -/

section Typing
variable {P : Program}

theorem valTy_qI (v : Int) : ValTy P (qI v) .int := .lit
theorem valTy_qNat (n : Nat) : ValTy P (qNat n) .int := .lit
theorem valTy_qStr (s : String) : ValTy P (qStr s) .str := .lit
theorem valTy_qBool (b : Bool) : ValTy P (qBool b) .bool := .lit
theorem valTy_qU64 (v : UInt64) : ValTy P (qU64 v) .u64 := .lit

theorem HasMeta.list (hm : HasMeta P) : P.type? "meta.List" = some listDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.tail _ (.tail _ (.head _))))
theorem HasMeta.ty (hm : HasMeta P) : P.type? "meta.Ty" = some tyDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.tail _ (.tail _ (.tail _ (.tail _ (.tail _ (.tail _ (.head _))))))))
theorem HasMeta.lit (hm : HasMeta P) : P.type? "meta.Lit" = some litDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.tail _ (.head _)))
theorem HasMeta.prim (hm : HasMeta P) : P.type? "meta.Prim" = some primDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.tail _ (.tail _ (.tail _ (.tail _ (.tail _ (.head _)))))))
theorem HasMeta.expr (hm : HasMeta P) : P.type? "meta.Expr" = some exprDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.head _))
theorem HasMeta.ctor (hm : HasMeta P) : P.type? "meta.Ctor" = some ctorDecl :=
  hm _ _ (by unfold metaPackage; exact .head _)
theorem HasMeta.obj (hm : HasMeta P) : P.type? "meta.Obj" = some objDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.tail _ (.tail _ (.tail _ (.head _)))))
theorem HasMeta.op (hm : HasMeta P) : P.type? "meta.Op" = some opDecl :=
  hm _ _ (by unfold metaPackage; exact .tail _ (.tail _ (.tail _ (.tail _ (.tail _ (.head _))))))

theorem valTy_qNil (hm : HasMeta P) (T : Ty) : ValTy P qNil (tList T) :=
  .con hm.list (k := 0) rfl .nil

theorem valTy_qCons (hm : HasMeta P) {T : Ty} {h t : Value}
    (hh : ValTy P h T) (ht : ValTy P t (tList T)) : ValTy P (qCons h t) (tList T) :=
  .con hm.list (k := 1) rfl (.cons hh (.cons ht .nil))

theorem valTy_quoteStrs (hm : HasMeta P) : (l : List String) → ValTy P (quoteStrs l) (tList .str)
  | [] => valTy_qNil hm _
  | s :: ss => valTy_qCons hm (valTy_qStr s) (valTy_quoteStrs hm ss)

mutual
theorem valTy_quoteTy (hm : HasMeta P) : (t : Ty) → ValTy P (quoteTy t) tTy
  | .int => .con hm.ty (k := 0) rfl .nil
  | .bool => .con hm.ty (k := 1) rfl .nil
  | .str => .con hm.ty (k := 2) rfl .nil
  | .unit => .con hm.ty (k := 3) rfl .nil
  | .u64 => .con hm.ty (k := 4) rfl .nil
  | .tvar i => .con hm.ty (k := 5) rfl (.cons (valTy_qNat i) .nil)
  | .arrow a e b =>
      .con hm.ty (k := 6) rfl
        (.cons (valTy_quoteTy hm a) (.cons (valTy_quoteStrs hm e) (.cons (valTy_quoteTy hm b) .nil)))
  | .adt n as =>
      .con hm.ty (k := 7) rfl (.cons (valTy_qStr n) (.cons (valTy_quoteTyList hm as) .nil))
  | .u8 => .con hm.ty (k := 8) rfl .nil
  | .u16 => .con hm.ty (k := 9) rfl .nil
  | .u32 => .con hm.ty (k := 10) rfl .nil
  | .i32 => .con hm.ty (k := 11) rfl .nil
  | .i64 => .con hm.ty (k := 12) rfl .nil
  | .f32 => .con hm.ty (k := 13) rfl .nil
  | .f64 => .con hm.ty (k := 14) rfl .nil
  | .bytes => .con hm.ty (k := 15) rfl .nil
  | .array t => .con hm.ty (k := 16) rfl (.cons (valTy_quoteTy hm t) .nil)
  | .i8 => .con hm.ty (k := 17) rfl .nil
  | .i16 => .con hm.ty (k := 18) rfl .nil
  | .u128 => .con hm.ty (k := 19) rfl .nil
  | .i128 => .con hm.ty (k := 20) rfl .nil
  | .char => .con hm.ty (k := 21) rfl .nil
theorem valTy_quoteTyList (hm : HasMeta P) : (ts : List Ty) → ValTy P (quoteTyList ts) (tList tTy)
  | [] => valTy_qNil hm _
  | t :: ts => valTy_qCons hm (valTy_quoteTy hm t) (valTy_quoteTyList hm ts)
end

theorem valTy_quoteLit (hm : HasMeta P) : (l : Lit) → ValTy P (quoteLit l) tLit
  | .int v => .con hm.lit (k := 0) rfl (.cons (valTy_qI v) .nil)
  | .bool b => .con hm.lit (k := 1) rfl (.cons (valTy_qBool b) .nil)
  | .str s => .con hm.lit (k := 2) rfl (.cons (valTy_qStr s) .nil)
  | .unit => .con hm.lit (k := 3) rfl .nil
  | .u64 v => .con hm.lit (k := 4) rfl (.cons (valTy_qU64 v) .nil)
  | .u8 _ => .con hm.lit (k := 5) rfl (.cons .lit .nil)
  | .u16 _ => .con hm.lit (k := 6) rfl (.cons .lit .nil)
  | .u32 _ => .con hm.lit (k := 7) rfl (.cons .lit .nil)
  | .i32 _ => .con hm.lit (k := 8) rfl (.cons .lit .nil)
  | .i64 _ => .con hm.lit (k := 9) rfl (.cons .lit .nil)
  | .f32 _ => .con hm.lit (k := 10) rfl (.cons .lit .nil)
  | .f64 _ => .con hm.lit (k := 11) rfl (.cons .lit .nil)
  | .bytes _ => .con hm.lit (k := 12) rfl (.cons .lit .nil)
  | .i8 _ => .con hm.lit (k := 13) rfl (.cons .lit .nil)
  | .i16 _ => .con hm.lit (k := 14) rfl (.cons .lit .nil)
  | .u128 lo hi => .con hm.lit (k := 15) rfl (.cons (valTy_qU64 lo) (.cons (valTy_qU64 hi) .nil))
  | .i128 lo hi => .con hm.lit (k := 16) rfl (.cons (valTy_qU64 lo) (.cons (valTy_qU64 hi) .nil))
  | .char _ => .con hm.lit (k := 17) rfl (.cons .lit .nil)

theorem valTy_quotePrim (hm : HasMeta P) (p : Prim) : ValTy P (quotePrim p) tPrim := by
  cases p with
  | callForeign id ps r =>
    exact .con hm.prim (k := 51) rfl
      (.cons (valTy_qStr id) (.cons (valTy_quoteTyList hm ps) (.cons (valTy_quoteTy hm r) .nil)))
  | _ =>
    first
    | exact .con hm.prim rfl .nil
    | exact .con hm.prim rfl (.cons (valTy_qNat _) .nil)
    | exact .con hm.prim rfl (.cons (valTy_qNat _) (.cons (valTy_qNat _) .nil))
    | exact .con hm.prim rfl (.cons (valTy_quoteTy hm _) .nil)
    | exact .con hm.prim rfl (.cons (valTy_quoteTy hm _) (.cons (valTy_quoteTy hm _) .nil))

mutual
theorem valTy_quoteExpr (hm : HasMeta P) : (e : Expr) → ValTy P (quoteExpr e) tExpr
  | .var i => .con hm.expr (k := 0) rfl (.cons (valTy_qNat i) .nil)
  | .lit l => .con hm.expr (k := 1) rfl (.cons (valTy_quoteLit hm l) .nil)
  | .fn d e c b =>
      .con hm.expr (k := 2) rfl
        (.cons (valTy_quoteTy hm d) (.cons (valTy_quoteStrs hm e)
          (.cons (valTy_quoteTy hm c) (.cons (valTy_quoteExpr hm b) .nil))))
  | .app f a =>
      .con hm.expr (k := 3) rfl
        (.cons (valTy_quoteExpr hm f) (.cons (valTy_quoteExpr hm a) .nil))
  | .letE v b =>
      .con hm.expr (k := 4) rfl
        (.cons (valTy_quoteExpr hm v) (.cons (valTy_quoteExpr hm b) .nil))
  | .ref d ts =>
      .con hm.expr (k := 5) rfl (.cons (valTy_qStr d) (.cons (valTy_quoteTyList hm ts) .nil))
  | .con t ts k as =>
      .con hm.expr (k := 6) rfl
        (.cons (valTy_qStr t) (.cons (valTy_quoteTyList hm ts)
          (.cons (valTy_qNat k) (.cons (valTy_quoteExprList hm as) .nil))))
  | .case s as =>
      .con hm.expr (k := 7) rfl
        (.cons (valTy_quoteExpr hm s) (.cons (valTy_quoteExprList hm as) .nil))
  | .prim p as =>
      .con hm.expr (k := 8) rfl
        (.cons (valTy_quotePrim hm p) (.cons (valTy_quoteExprList hm as) .nil))
  | .ite c t e =>
      .con hm.expr (k := 9) rfl
        (.cons (valTy_quoteExpr hm c) (.cons (valTy_quoteExpr hm t)
          (.cons (valTy_quoteExpr hm e) .nil)))
  | .perform o a =>
      .con hm.expr (k := 10) rfl (.cons (valTy_qStr o) (.cons (valTy_quoteExpr hm a) .nil))
  | .fail t m =>
      .con hm.expr (k := 11) rfl (.cons (valTy_quoteTy hm t) (.cons (valTy_qStr m) .nil))
theorem valTy_quoteExprList (hm : HasMeta P) :
    (es : List Expr) → ValTy P (quoteExprList es) (tList tExpr)
  | [] => valTy_qNil hm _
  | e :: es => valTy_qCons hm (valTy_quoteExpr hm e) (valTy_quoteExprList hm es)
end

theorem valTy_quoteCtors (hm : HasMeta P) : (cs : List CtorDecl) →
    ValTy P (quoteCtors cs) (tList tCtor)
  | [] => valTy_qNil hm _
  | c :: cs =>
      valTy_qCons hm
        (.con hm.ctor (k := 0) rfl
          (.cons (valTy_qStr c.name) (.cons (valTy_quoteTyList hm c.fields) .nil)))
        (valTy_quoteCtors hm cs)

theorem valTy_quoteDefDecl (hm : HasMeta P) (d : DefDecl) : ValTy P (quoteDefDecl d) tObj :=
  .con hm.obj (k := 0) rfl
    (.cons (valTy_qNat _) (.cons (valTy_quoteTy hm _) (.cons (valTy_quoteExpr hm _) .nil)))
theorem valTy_quoteTypeDecl (hm : HasMeta P) (d : TypeDecl) : ValTy P (quoteTypeDecl d) tObj :=
  .con hm.obj (k := 1) rfl (.cons (valTy_qNat _) (.cons (valTy_quoteCtors hm _) .nil))
theorem valTy_quoteEffDecl (hm : HasMeta P) (d : EffDecl) : ValTy P (quoteEffDecl d) tObj :=
  .con hm.obj (k := 2) rfl (.cons (valTy_quoteTy hm _) (.cons (valTy_quoteTy hm _) .nil))

theorem valTy_quoteObj (hm : HasMeta P) {o : SemObject} {v : Value} (h : quoteObj o = some v) :
    ValTy P v tObj := by
  cases o <;> simp [quoteObj] at h <;> subst h
  · exact valTy_quoteTypeDecl hm _
  · exact valTy_quoteEffDecl hm _
  · exact valTy_quoteDefDecl hm _

end Typing

end Meta
end Noema

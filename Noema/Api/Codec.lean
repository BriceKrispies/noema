import Noema.Api.Json
import Noema.Graph.Object
import Noema.Build.Named
import Noema.Core.Machine
import Noema.Persist.Hex
import Noema.Persist.HexFast
/-!
# JSON codec for semantic objects (agent wire format)

The structured format in which agents submit and receive semantic objects.
It is a *transport encoding* of the canonical objects, not a second program
representation: decoding produces kernel values, which are then validated by
the transaction pipeline like any other input.

Expressions are accepted either in de Bruijn form (`{"var": 0}`) or in named
form (`{"named": ...}` using `NExpr`, resolved by `NExpr.toDB`). Responses always
use de Bruijn form, which is canonical.
-/
namespace Noema.Api
open Noema.Json

def allIntWidths : List IntWidth := [.u8, .u16, .u32, .u64, .i32, .i64, .i8, .i16, .u128, .i128]
def allFloatWidths : List FloatWidth := [.f32, .f64]
def allIntOps : List IntOp :=
  [.add, .sub, .mul, .addChecked, .subChecked, .mulChecked, .div, .rem, .and, .or, .xor, .shl, .shr]
def allIntUnOps : List IntUnOp := [.not, .neg]
def allCmps : List NumCmp := [.eq, .ne, .lt, .le, .gt, .ge]
def allFloatOps : List FloatOp := [.add, .sub, .mul, .div, .min, .max]
def allFloatUnOps : List FloatUnOp := [.neg, .abs, .sqrt]
def allMemScalars : List MemScalar := allIntWidths.map .int ++ allFloatWidths.map .float

/-- Every primitive except foreign calls (which are parameterised by a foreign object). -/
def allPrims : List Prim :=
  [.intAdd, .intSub, .intMul, .intDiv, .intMod, .intNeg, .intLt, .intLe, .intEq,
   .boolNot, .boolAnd, .boolOr, .boolEq, .strAppend, .strEq, .strLen, .strOfInt,
   .u64Add, .u64Sub, .u64Mul, .u64AddChecked, .u64SubChecked, .u64MulChecked,
   .u64Lt, .u64Eq, .u64OfInt, .u64ToInt, .strLt, .strByteLen, .strByteAt, .strOfBytes,
   .strSlice, .charOfU32, .charToU32] ++ allCmps.map .charCmp ++
  allIntWidths.flatMap (fun w =>
    allIntOps.map (Prim.iBin · w) ++ allIntUnOps.map (Prim.iUn · w) ++ allCmps.map (Prim.iCmp · w) ++
    allIntWidths.map (Prim.iConv w ·) ++ [.iOfInt w, .iToInt w]) ++
  allFloatWidths.flatMap (fun w =>
    allFloatOps.map (Prim.fBin · w) ++ allFloatUnOps.map (Prim.fUn · w) ++
    allCmps.map (Prim.fCmp · w) ++ [.fFma w, .fUno w, .fOfInt w, .fToInt w, .fToBits w, .fOfBits w] ++
    allIntWidths.map (Prim.fToIntSat w ·)) ++
  [.fExt, .fTrunc, .bytesMake, .bytesLen, .bytesSlice, .bytesConcat] ++
  allMemScalars.map .bytesGet ++ allMemScalars.map .bytesSet

def _root_.Noema.IntOp.name : IntOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .addChecked => "addChecked"
  | .subChecked => "subChecked" | .mulChecked => "mulChecked" | .div => "div" | .rem => "rem"
  | .and => "and" | .or => "or" | .xor => "xor" | .shl => "shl" | .shr => "shr"
def _root_.Noema.IntUnOp.name : IntUnOp → String | .not => "not" | .neg => "neg"
def _root_.Noema.NumCmp.name : NumCmp → String
  | .eq => "eq" | .ne => "ne" | .lt => "lt" | .le => "le" | .gt => "gt" | .ge => "ge"
def _root_.Noema.FloatOp.name : FloatOp → String
  | .add => "add" | .sub => "sub" | .mul => "mul" | .div => "div" | .min => "min" | .max => "max"
def _root_.Noema.FloatUnOp.name : FloatUnOp → String | .neg => "neg" | .abs => "abs" | .sqrt => "sqrt"

def intWidthOfName : String → Option IntWidth
  | "u8" => some .u8 | "u16" => some .u16 | "u32" => some .u32 | "u64" => some .u64
  | "i32" => some .i32 | "i64" => some .i64
  | "i8" => some .i8 | "i16" => some .i16 | "u128" => some .u128 | "i128" => some .i128 | _ => none
def floatWidthOfName : String → Option FloatWidth
  | "f32" => some .f32 | "f64" => some .f64 | _ => none
def intOpOfName : String → Option IntOp
  | "add" => some .add | "sub" => some .sub | "mul" => some .mul | "addChecked" => some .addChecked
  | "subChecked" => some .subChecked | "mulChecked" => some .mulChecked | "div" => some .div
  | "rem" => some .rem | "and" => some .and | "or" => some .or | "xor" => some .xor
  | "shl" => some .shl | "shr" => some .shr | _ => none
def intUnOpOfName : String → Option IntUnOp | "not" => some .not | "neg" => some .neg | _ => none
def cmpOfName : String → Option NumCmp
  | "eq" => some .eq | "ne" => some .ne | "lt" => some .lt | "le" => some .le | "gt" => some .gt
  | "ge" => some .ge | _ => none
def floatOpOfName : String → Option FloatOp
  | "add" => some .add | "sub" => some .sub | "mul" => some .mul | "div" => some .div
  | "min" => some .min | "max" => some .max | _ => none
def floatUnOpOfName : String → Option FloatUnOp
  | "neg" => some .neg | "abs" => some .abs | "sqrt" => some .sqrt | _ => none
def memScalarOfName (s : String) : Option MemScalar :=
  match intWidthOfName s with
  | some w => some (.int w)
  | none => (floatWidthOfName s).map .float

theorem intWidthOfName_name (w : IntWidth) : intWidthOfName w.name = some w := by cases w <;> rfl
theorem floatWidthOfName_name (w : FloatWidth) : floatWidthOfName w.name = some w := by cases w <;> rfl
theorem intOpOfName_name (o : IntOp) : intOpOfName o.name = some o := by cases o <;> rfl
theorem intUnOpOfName_name (o : IntUnOp) : intUnOpOfName o.name = some o := by cases o <;> rfl
theorem cmpOfName_name (o : NumCmp) : cmpOfName o.name = some o := by cases o <;> rfl
theorem floatOpOfName_name (o : FloatOp) : floatOpOfName o.name = some o := by cases o <;> rfl
theorem floatUnOpOfName_name (o : FloatUnOp) : floatUnOpOfName o.name = some o := by cases o <;> rfl
theorem memScalarOfName_name (k : MemScalar) : memScalarOfName k.name = some k := by
  cases k with
  | int w => cases w <;> rfl
  | float w => cases w <;> rfl

def _root_.Noema.Prim.name : Prim → String
  | .intAdd => "int.add" | .intSub => "int.sub" | .intMul => "int.mul" | .intDiv => "int.div"
  | .intMod => "int.mod" | .intNeg => "int.neg" | .intLt => "int.lt" | .intLe => "int.le"
  | .intEq => "int.eq" | .boolNot => "bool.not" | .boolAnd => "bool.and" | .boolOr => "bool.or"
  | .boolEq => "bool.eq" | .strAppend => "str.append" | .strEq => "str.eq" | .strLen => "str.len"
  | .strLt => "str.lt"
  | .strByteLen => "str.byteLen"
  | .strByteAt => "str.byteAt"
  | .strOfBytes => "str.ofBytes"
  | .strSlice => "str.slice"
  | .strOfInt => "str.ofInt" | .u64Add => "u64.add" | .u64Sub => "u64.sub" | .u64Mul => "u64.mul"
  | .u64AddChecked => "u64.addChecked" | .u64SubChecked => "u64.subChecked"
  | .u64MulChecked => "u64.mulChecked" | .u64Lt => "u64.lt" | .u64Eq => "u64.eq"
  | .u64OfInt => "u64.ofInt" | .u64ToInt => "u64.toInt"
  | .iBin o w => s!"{w.name}.{o.name}"
  | .iUn o w => s!"{w.name}.{o.name}"
  | .iCmp c w => s!"{w.name}.{c.name}"
  | .iConv s d => s!"{s.name}.to.{d.name}"
  | .iOfInt w => s!"{w.name}.ofIntChecked"
  | .iToInt w => s!"{w.name}.toIntValue"
  | .fBin o w => s!"{w.name}.{o.name}"
  | .fUn o w => s!"{w.name}.{o.name}"
  | .fFma w => s!"{w.name}.fma"
  | .fCmp c w => s!"{w.name}.{c.name}"
  | .fUno w => s!"{w.name}.uno"
  | .fExt => "f32.toF64"
  | .fTrunc => "f64.toF32"
  | .fOfInt w => s!"{w.name}.ofInt"
  | .fToInt w => s!"{w.name}.toInt"
  | .fToIntSat w d => s!"{w.name}.toSat.{d.name}"
  | .fToBits w => s!"{w.name}.toBits"
  | .fOfBits w => s!"{w.name}.ofBits"
  | .bytesMake => "bytes.make" | .bytesLen => "bytes.len"
  | .bytesGet k => s!"bytes.get.{k.name}" | .bytesSet k => s!"bytes.set.{k.name}"
  | .bytesSlice => "bytes.slice" | .bytesConcat => "bytes.concat"
  | .arrMake _ => "array.make" | .arrLen _ => "array.len" | .arrGet _ => "array.get"
  | .arrSet _ => "array.set" | .arrPush _ => "array.push" | .arrSlice _ => "array.slice"
  | .arrFold _ _ => "array.fold" | .arrMap _ _ => "array.map"
  | .arrFoldK _ _ => "array.foldK" | .arrMapK _ _ => "array.mapK" | .arrEmpty _ => "array.empty"
  | .callForeign id _ _ => s!"foreign.{id}"
  | .charOfU32 => "char.ofU32" | .charToU32 => "char.toU32" | .charCmp c => s!"char.{c.name}"

/-- Look a primitive up by display name (foreign calls are not named primitives). -/
def _root_.Noema.Prim.ofName (s : String) : Option Prim := allPrims.find? (·.name == s)

/-- The 27 original primitives are named by `Prim.name` (as before). -/
theorem _root_.Noema.Prim.ofName_name (p : Prim) (h : p ∈ allPrims.take 27) :
    Prim.ofName p.name = some p := by
  simp only [allPrims] at h
  simp at h
  rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl |
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl <;> rfl

abbrev D := Except String

def need (o : Option α) (msg : String) : D α := match o with | some a => .ok a | none => .error msg

/-! ## Types -/

mutual
def encTy : Ty → J
  | .int => .str "int" | .bool => .str "bool" | .str => .str "str" | .unit => .str "unit" | .u64 => .str "u64"
  | .u8 => .str "u8" | .u16 => .str "u16" | .u32 => .str "u32" | .i32 => .str "i32" | .i64 => .str "i64"
  | .i8 => .str "i8" | .i16 => .str "i16" | .u128 => .str "u128" | .i128 => .str "i128" | .char => .str "char"
  | .f32 => .str "f32" | .f64 => .str "f64" | .bytes => .str "bytes"
  | .array t => .obj [("array", encTy t)]
  | .tvar i => .obj [("tvar", .num i)]
  | .arrow a e b => .obj [("arrow", .arr [encTy a, .arr (e.map .str), encTy b])]
  | .adt n args => .obj [("adt", .arr [.str n, .arr (encTyList args)])]
def encTyList : List Ty → List J
  | [] => []
  | t :: ts => encTy t :: encTyList ts
end

def decStrList : List J → D (List String)
  | [] => .ok []
  | j :: js => do .ok ((← need j.getStr? "expected string") :: (← decStrList js))

mutual
def decTy : J → D Ty
  | .str "int" => .ok .int | .str "bool" => .ok .bool | .str "str" => .ok .str
  | .str "unit" => .ok .unit | .str "u64" => .ok .u64
  | .str "u8" => .ok .u8 | .str "u16" => .ok .u16 | .str "u32" => .ok .u32
  | .str "i32" => .ok .i32 | .str "i64" => .ok .i64
  | .str "i8" => .ok .i8 | .str "i16" => .ok .i16 | .str "u128" => .ok .u128 | .str "i128" => .ok .i128
  | .str "char" => .ok .char
  | .str "f32" => .ok .f32 | .str "f64" => .ok .f64 | .str "bytes" => .ok .bytes
  | .obj [("array", t)] => do .ok (.array (← decTy t))
  | .obj [("tvar", .num i)] => if 0 ≤ i then .ok (.tvar i.toNat) else .error "negative tvar"
  | .obj [("arrow", .arr [a, .arr e, b])] => do .ok (.arrow (← decTy a) (← decStrList e) (← decTy b))
  | .obj [("adt", .arr [.str n, .arr args])] => do .ok (.adt n (← decTyList args))
  | _ => .error "malformed type"
def decTyList : List J → D (List Ty)
  | [] => .ok []
  | j :: js => do .ok ((← decTy j) :: (← decTyList js))
end

theorem decStrList_map (e : List String) : decStrList (e.map .str) = .ok e := by
  induction e with
  | nil => rfl
  | cons x xs ih => simp [decStrList, ih, need, J.getStr?, bind, Except.bind]

mutual
/-- Types round-trip through JSON. -/
theorem decTy_encTy : (t : Ty) → decTy (encTy t) = .ok t
  | .int | .bool | .str | .unit | .u64 | .u8 | .u16 | .u32 | .i32 | .i64 | .f32 | .f64 | .bytes
  | .i8 | .i16 | .u128 | .i128 | .char => rfl
  | .array t => by simp [encTy, decTy, decTy_encTy t, bind, Except.bind]
  | .tvar i => by simp [encTy, decTy]
  | .arrow a e b => by
    simp [encTy, decTy, decTy_encTy a, decTy_encTy b, decStrList_map, bind, Except.bind]
  | .adt n args => by
    simp [encTy, decTy, decTyList_encTyList args, bind, Except.bind]
theorem decTyList_encTyList : (ts : List Ty) → decTyList (encTyList ts) = .ok ts
  | [] => rfl
  | t :: ts => by
    simp [encTyList, decTyList, decTy_encTy t, decTyList_encTyList ts, bind, Except.bind]
end

/-! ## Literals -/

def encLit : Lit → J
  | .int v => .obj [("int", .num v)]
  | .bool b => .obj [("bool", .bool b)]
  | .str s => .obj [("str", .str s)]
  | .unit => .obj [("unit", .null)]
  | .u64 v => .obj [("u64", .num v.toNat)]
  | .u8 v => .obj [("u8", .num v.toNat)]
  | .u16 v => .obj [("u16", .num v.toNat)]
  | .u32 v => .obj [("u32", .num v.toNat)]
  | .i32 v => .obj [("i32", .num (IntWidth.i32.toInt v.toNat))]
  | .i64 v => .obj [("i64", .num (IntWidth.i64.toInt v.toNat))]
  | .i8 v => .obj [("i8", .num (IntWidth.i8.toInt v.toNat))]
  | .i16 v => .obj [("i16", .num (IntWidth.i16.toInt v.toNat))]
  | .u128 lo hi => .obj [("u128", .num (IntWidth.u128.toInt (lo.toNat + 2 ^ 64 * hi.toNat)))]
  | .i128 lo hi => .obj [("i128", .num (IntWidth.i128.toInt (lo.toNat + 2 ^ 64 * hi.toNat)))]
  | .char c => .obj [("char", .num c.val.toNat)]
  | .f32 v => .obj [("f32bits", .num v.toNat)]
  | .f64 v => .obj [("f64bits", .num v.toNat)]
  | .bytes v => .obj [("bytes", .str (Noema.Persist.hexStr v.bytes))]

/-- A fixed-width literal given by its integer meaning (range checked). -/
def decFixed (w : IntWidth) (v : Int) : D Lit :=
  if w.inRange v then .ok (w.lit (w.wrap v)) else .error s!"{w.name} out of range"

def decLit : J → D Lit
  | .obj [("int", .num v)] => .ok (.int v)
  | .obj [("bool", .bool b)] => .ok (.bool b)
  | .obj [("str", .str s)] => .ok (.str s)
  | .obj [("unit", .null)] => .ok .unit
  | .obj [("u64", .num v)] =>
    if 0 ≤ v ∧ v < UInt64.size then .ok (.u64 (UInt64.ofNat v.toNat)) else .error "u64 out of range"
  | .obj [("u8", .num v)] => decFixed .u8 v
  | .obj [("u16", .num v)] => decFixed .u16 v
  | .obj [("u32", .num v)] => decFixed .u32 v
  | .obj [("i32", .num v)] => decFixed .i32 v
  | .obj [("i64", .num v)] => decFixed .i64 v
  | .obj [("i8", .num v)] => decFixed .i8 v
  | .obj [("i16", .num v)] => decFixed .i16 v
  | .obj [("u128", .num v)] => decFixed .u128 v
  | .obj [("i128", .num v)] => decFixed .i128 v
  | .obj [("char", .num v)] =>
    if 0 ≤ v then (match charOfNat v.toNat with | .ok c => .ok (.char c) | .error m => .error m)
    else .error "char out of range"
  | .obj [("f32bits", .num v)] =>
    if 0 ≤ v ∧ v < UInt32.size then .ok (.f32 (UInt32.ofNat v.toNat)) else .error "f32 bits out of range"
  | .obj [("f64bits", .num v)] =>
    if 0 ≤ v ∧ v < UInt64.size then .ok (.f64 (UInt64.ofNat v.toNat)) else .error "f64 bits out of range"
  | .obj [("bytes", .str h)] => do .ok (.bytes (.ofBytes (← need (Noema.Persist.unhex h) "bytes: malformed hex")))
  | _ => .error "malformed literal"

/-! ## Primitives

The original primitives are their name (`"int.add"`); parameterised ones are a
one-field object naming the family with its parameters, e.g.
`{"iBin": ["add", "i32"]}`, `{"fToIntSat": ["f64", "i32"]}`,
`{"callForeign": ["libm.sinf", ["f32"], "f32"]}`. -/

def encPrimJ : Prim → J
  | .iBin o w => .obj [("iBin", .arr [.str o.name, .str w.name])]
  | .iUn o w => .obj [("iUn", .arr [.str o.name, .str w.name])]
  | .iCmp c w => .obj [("iCmp", .arr [.str c.name, .str w.name])]
  | .iConv s d => .obj [("iConv", .arr [.str s.name, .str d.name])]
  | .iOfInt w => .obj [("iOfInt", .str w.name)]
  | .iToInt w => .obj [("iToInt", .str w.name)]
  | .fBin o w => .obj [("fBin", .arr [.str o.name, .str w.name])]
  | .fUn o w => .obj [("fUn", .arr [.str o.name, .str w.name])]
  | .fFma w => .obj [("fFma", .str w.name)]
  | .fCmp c w => .obj [("fCmp", .arr [.str c.name, .str w.name])]
  | .fUno w => .obj [("fUno", .str w.name)]
  | .fExt => .str "f.ext"
  | .fTrunc => .str "f.trunc"
  | .fOfInt w => .obj [("fOfInt", .str w.name)]
  | .fToInt w => .obj [("fToInt", .str w.name)]
  | .fToIntSat w d => .obj [("fToIntSat", .arr [.str w.name, .str d.name])]
  | .fToBits w => .obj [("fToBits", .str w.name)]
  | .fOfBits w => .obj [("fOfBits", .str w.name)]
  | .bytesMake => .str "bytes.make"
  | .bytesLen => .str "bytes.len"
  | .charCmp c => .obj [("charCmp", .str c.name)]
  | .bytesGet k => .obj [("bytesGet", .str k.name)]
  | .bytesSet k => .obj [("bytesSet", .str k.name)]
  | .bytesSlice => .str "bytes.slice"
  | .bytesConcat => .str "bytes.concat"
  | .callForeign id ps r => .obj [("callForeign", .arr [.str id, .arr (encTyList ps), encTy r])]
  | .arrMake t => .obj [("arrMake", encTy t)]
  | .arrLen t => .obj [("arrLen", encTy t)]
  | .arrGet t => .obj [("arrGet", encTy t)]
  | .arrSet t => .obj [("arrSet", encTy t)]
  | .arrPush t => .obj [("arrPush", encTy t)]
  | .arrSlice t => .obj [("arrSlice", encTy t)]
  | .arrFold t s => .obj [("arrFold", .arr [encTy t, encTy s])]
  | .arrMap t s => .obj [("arrMap", .arr [encTy t, encTy s])]
  | .arrFoldK t s => .obj [("arrFoldK", .arr [encTy t, encTy s])]
  | .arrMapK t s => .obj [("arrMapK", .arr [encTy t, encTy s])]
  | .arrEmpty t => .obj [("arrEmpty", encTy t)]
  | p => .str p.name

def decPrimJBase : J → D Prim
  | .str "f.ext" => .ok .fExt
  | .str "f.trunc" => .ok .fTrunc
  | .str "bytes.make" => .ok .bytesMake
  | .str "bytes.len" => .ok .bytesLen
  | .str "bytes.slice" => .ok .bytesSlice
  | .str "bytes.concat" => .ok .bytesConcat
  | .str p => need (Prim.ofName p) s!"unknown primitive '{p}'"
  | .obj [("iBin", .arr [.str o, .str w])] => do
    .ok (.iBin (← need (intOpOfName o) "unknown integer operation") (← need (intWidthOfName w) "unknown width"))
  | .obj [("iUn", .arr [.str o, .str w])] => do
    .ok (.iUn (← need (intUnOpOfName o) "unknown integer operation") (← need (intWidthOfName w) "unknown width"))
  | .obj [("iCmp", .arr [.str o, .str w])] => do
    .ok (.iCmp (← need (cmpOfName o) "unknown comparison") (← need (intWidthOfName w) "unknown width"))
  | .obj [("iConv", .arr [.str s, .str d])] => do
    .ok (.iConv (← need (intWidthOfName s) "unknown width") (← need (intWidthOfName d) "unknown width"))
  | .obj [("iOfInt", .str w)] => do .ok (.iOfInt (← need (intWidthOfName w) "unknown width"))
  | .obj [("iToInt", .str w)] => do .ok (.iToInt (← need (intWidthOfName w) "unknown width"))
  | .obj [("fBin", .arr [.str o, .str w])] => do
    .ok (.fBin (← need (floatOpOfName o) "unknown float operation") (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fUn", .arr [.str o, .str w])] => do
    .ok (.fUn (← need (floatUnOpOfName o) "unknown float operation") (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fFma", .str w)] => do .ok (.fFma (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fCmp", .arr [.str o, .str w])] => do
    .ok (.fCmp (← need (cmpOfName o) "unknown comparison") (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fUno", .str w)] => do .ok (.fUno (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fOfInt", .str w)] => do .ok (.fOfInt (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fToInt", .str w)] => do .ok (.fToInt (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fToIntSat", .arr [.str w, .str d])] => do
    .ok (.fToIntSat (← need (floatWidthOfName w) "unknown format") (← need (intWidthOfName d) "unknown width"))
  | .obj [("fToBits", .str w)] => do .ok (.fToBits (← need (floatWidthOfName w) "unknown format"))
  | .obj [("fOfBits", .str w)] => do .ok (.fOfBits (← need (floatWidthOfName w) "unknown format"))
  | .obj [("charCmp", .str o)] => do .ok (.charCmp (← need (cmpOfName o) "unknown comparison"))
  | .obj [("bytesGet", .str k)] => do .ok (.bytesGet (← need (memScalarOfName k) "unknown scalar"))
  | .obj [("bytesSet", .str k)] => do .ok (.bytesSet (← need (memScalarOfName k) "unknown scalar"))
  | .obj [("callForeign", .arr [.str id, .arr ps, r])] => do
    .ok (.callForeign id (← decTyList ps) (← decTy r))
  | _ => .error "malformed primitive"

def decTy2 : J → D (Ty × Ty)
  | .arr [t, s] => do .ok (← decTy t, ← decTy s)
  | _ => .error "malformed primitive"

/-- Array primitives (WG-6253): `{"arrGet": <type>}`, `{"arrFold": [<type>, <type>]}`. -/
def decArrPrimJ (k : String) (v : J) : Option (D Prim) :=
  if k = "arrMake" then some (do .ok (.arrMake (← decTy v)))
  else if k = "arrLen" then some (do .ok (.arrLen (← decTy v)))
  else if k = "arrGet" then some (do .ok (.arrGet (← decTy v)))
  else if k = "arrSet" then some (do .ok (.arrSet (← decTy v)))
  else if k = "arrPush" then some (do .ok (.arrPush (← decTy v)))
  else if k = "arrSlice" then some (do .ok (.arrSlice (← decTy v)))
  else if k = "arrFold" then some (do let (t, s) ← decTy2 v; .ok (.arrFold t s))
  else if k = "arrMap" then some (do let (t, s) ← decTy2 v; .ok (.arrMap t s))
  else if k = "arrFoldK" then some (do let (t, s) ← decTy2 v; .ok (.arrFoldK t s))
  else if k = "arrMapK" then some (do let (t, s) ← decTy2 v; .ok (.arrMapK t s))
  else if k = "arrEmpty" then some (do .ok (.arrEmpty (← decTy v)))
  else none

def decPrimJ (j : J) : D Prim :=
  match j with
  | .obj [(k, v)] => match decArrPrimJ k v with
    | some r => r
    | none => decPrimJBase j
  | _ => decPrimJBase j

/-- Every primitive other than a foreign call decodes from its JSON encoding. -/
theorem decPrimJ_encPrimJ (p : Prim) (h : ∀ id ps r, p ≠ .callForeign id ps r) :
    decPrimJ (encPrimJ p) = .ok p := by
  cases p
  case arrMake | arrLen | arrGet | arrSet | arrPush | arrSlice | arrFold | arrMap | arrFoldK | arrMapK
      | arrEmpty =>
    all_goals simp (config := { decide := true }) [encPrimJ, decPrimJ, decArrPrimJ, decTy2, decTy_encTy,
      bind, Except.bind, -String.reduceEq, -String.reduceNe]
  all_goals first
    | rfl
    | (exfalso; exact h _ _ _ rfl)
    | simp (config := { decide := true }) [encPrimJ, decPrimJ, decArrPrimJ, decPrimJBase, need,
        intWidthOfName_name, floatWidthOfName_name, intOpOfName_name,
        intUnOpOfName_name, cmpOfName_name, floatOpOfName_name, floatUnOpOfName_name,
        memScalarOfName_name, bind, Except.bind, -String.reduceEq, -String.reduceNe]

/-! ## Expressions (de Bruijn) -/

mutual
def encExpr : Expr → J
  | .var i => .obj [("var", .num i)]
  | .lit l => .obj [("lit", encLit l)]
  | .fn a e c b => .obj [("fn", .obj [("dom", encTy a), ("eff", .arr (e.map .str)), ("cod", encTy c), ("body", encExpr b)])]
  | .app f a => .obj [("app", .arr [encExpr f, encExpr a])]
  | .letE v b => .obj [("let", .arr [encExpr v, encExpr b])]
  | .ref d ts => .obj [("ref", .arr [.str d, .arr (encTyList ts)])]
  | .con t ts k args => .obj [("con", .obj [("type", .str t), ("targs", .arr (encTyList ts)), ("ctor", .num k), ("args", .arr (encExprList args))])]
  | .case s alts => .obj [("case", .arr [encExpr s, .arr (encExprList alts)])]
  | .prim p args => .obj [("prim", .arr [encPrimJ p, .arr (encExprList args)])]
  | .ite c t e => .obj [("if", .arr [encExpr c, encExpr t, encExpr e])]
  | .perform op a => .obj [("perform", .arr [.str op, encExpr a])]
  | .fail ty m => .obj [("fail", .arr [encTy ty, .str m])]
def encExprList : List Expr → List J
  | [] => []
  | e :: es => encExpr e :: encExprList es
end

mutual
def decExpr : J → D Expr
  | .obj [("var", .num i)] => if 0 ≤ i then .ok (.var i.toNat) else .error "negative variable index"
  | .obj [("lit", l)] => do .ok (.lit (← decLit l))
  | .obj [("fn", .obj [("dom", a), ("eff", .arr e), ("cod", c), ("body", b)])] => do
    .ok (.fn (← decTy a) (← decStrList e) (← decTy c) (← decExpr b))
  | .obj [("app", .arr [f, a])] => do .ok (.app (← decExpr f) (← decExpr a))
  | .obj [("let", .arr [v, b])] => do .ok (.letE (← decExpr v) (← decExpr b))
  | .obj [("ref", .arr [.str d, .arr ts])] => do .ok (.ref d (← decTyList ts))
  | .obj [("con", .obj [("type", .str t), ("targs", .arr ts), ("ctor", .num k), ("args", .arr args)])] => do
    if k < 0 then .error "negative constructor index" else
    .ok (.con t (← decTyList ts) k.toNat (← decExprList args))
  | .obj [("case", .arr [s, .arr alts])] => do .ok (.case (← decExpr s) (← decExprList alts))
  | .obj [("prim", .arr [p, .arr args])] => do
    .ok (.prim (← decPrimJ p) (← decExprList args))
  | .obj [("if", .arr [c, t, e])] => do .ok (.ite (← decExpr c) (← decExpr t) (← decExpr e))
  | .obj [("perform", .arr [.str op, a])] => do .ok (.perform op (← decExpr a))
  | .obj [("fail", .arr [ty, .str m])] => do .ok (.fail (← decTy ty) m)
  | .obj [("named", n)] => do
    let ne ← decNExpr n
    ne.toDB []
  | _ => .error "malformed expression"
def decExprList : List J → D (List Expr)
  | [] => .ok []
  | j :: js => do .ok ((← decExpr j) :: (← decExprList js))
/-- Named form: `{"v": "x"}`, `{"lam": {"self": "f", "x": "n", "dom": T, "eff": [...], "cod": T, "body": N}}`,
`{"let": ["x", N, N]}`, `{"case": [N, [[["a","b"], N], ...]]}`; other forms as in de Bruijn
syntax with named sub-terms. -/
def decNExpr : J → D NExpr
  | .obj [("v", .str x)] => .ok (.var x)
  | .obj [("lit", l)] => do .ok (.lit (← decLit l))
  | .obj [("lam", .obj [("self", .str f), ("x", .str x), ("dom", a), ("eff", .arr e), ("cod", c), ("body", b)])] => do
    .ok (.fn f x (← decTy a) (← decStrList e) (← decTy c) (← decNExpr b))
  | .obj [("app", .arr [f, a])] => do .ok (.app (← decNExpr f) (← decNExpr a))
  | .obj [("let", .arr [.str x, v, b])] => do .ok (.letE x (← decNExpr v) (← decNExpr b))
  | .obj [("ref", .arr [.str d, .arr ts])] => do .ok (.ref d (← decTyList ts))
  | .obj [("con", .obj [("type", .str t), ("targs", .arr ts), ("ctor", .num k), ("args", .arr args)])] => do
    if k < 0 then .error "negative constructor index" else
    .ok (.con t (← decTyList ts) k.toNat (← decNExprList args))
  | .obj [("case", .arr [s, .arr alts])] => do .ok (.case (← decNExpr s) (← decNAlts alts))
  | .obj [("prim", .arr [p, .arr args])] => do
    .ok (.prim (← decPrimJ p) (← decNExprList args))
  | .obj [("if", .arr [c, t, e])] => do .ok (.ite (← decNExpr c) (← decNExpr t) (← decNExpr e))
  | .obj [("perform", .arr [.str op, a])] => do .ok (.perform op (← decNExpr a))
  | .obj [("fail", .arr [ty, .str m])] => do .ok (.fail (← decTy ty) m)
  | _ => .error "malformed named expression"
def decNExprList : List J → D (List NExpr)
  | [] => .ok []
  | j :: js => do .ok ((← decNExpr j) :: (← decNExprList js))
def decNAlts : List J → D (List (List String × NExpr))
  | [] => .ok []
  | .arr [.arr xs, e] :: js => do .ok (((← decStrList xs), (← decNExpr e)) :: (← decNAlts js))
  | _ :: _ => .error "malformed case alternative"
end

/-! ## Objects -/

def encList (f : α → J) (xs : List α) : J := .arr (xs.map f)

def decList (f : J → D α) : J → D (List α)
  | .arr xs => xs.mapM f
  | _ => .error "expected array"

def field (j : J) (k : String) : D J := need (j.get? k) s!"missing field '{k}'"
def fieldStr (j : J) (k : String) : D String := do need (← field j k).getStr? s!"field '{k}' must be a string"
def fieldNat (j : J) (k : String) : D Nat := do need (← field j k).getNat? s!"field '{k}' must be a natural number"

def encCtor (c : CtorDecl) : J := .obj [("name", .str c.name), ("fields", .arr (encTyList c.fields))]
def decCtor (j : J) : D CtorDecl := do
  .ok { name := ← fieldStr j "name", fields := ← decList decTy (← field j "fields") }

def encTransition (t : TransitionDecl) : J :=
  .obj [("name", .str t.name), ("param", encTy t.param), ("eff", .arr (t.eff.map .str)),
        ("guard", encExpr t.guard), ("update", encExpr t.update)]
def decTransition (j : J) : D TransitionDecl := do
  .ok { name := ← fieldStr j "name", param := ← decTy (← field j "param"),
        eff := ← decList (fun x => need x.getStr? "effect id must be a string") (← field j "eff"),
        guard := ← decExpr (← field j "guard"), update := ← decExpr (← field j "update") }

mutual
def encProp : PropExpr → J
  | .holds e => .obj [("holds", encExpr e)]
  | .all ty b => .obj [("all", .arr [encTy ty, encProp b])]
  | .obsEq a b => .obj [("obsEq", .arr [encExpr a, encExpr b])]
  | .imp a b => .obj [("imp", .arr [encProp a, encProp b])]
  | .and a b => .obj [("and", .arr [encProp a, encProp b])]
end

mutual
def decProp : J → D PropExpr
  | .obj [("holds", e)] => do .ok (.holds (← decExpr e))
  | .obj [("all", .arr [ty, b])] => do .ok (.all (← decTy ty) (← decProp b))
  | .obj [("obsEq", .arr [a, b])] => do .ok (.obsEq (← decExpr a) (← decExpr b))
  | .obj [("imp", .arr [a, b])] => do .ok (.imp (← decProp a) (← decProp b))
  | .obj [("and", .arr [a, b])] => do .ok (.and (← decProp a) (← decProp b))
  | _ => .error "malformed proposition"
end

def encRole : PropRole → J
  | .contract => .str "contract"
  | .invariant m => .obj [("invariant", .str m)]
  | .property => .str "property"
def decRole : J → D PropRole
  | .str "contract" => .ok .contract
  | .str "property" => .ok .property
  | .obj [("invariant", .str m)] => .ok (.invariant m)
  | _ => .error "malformed proposition role"

/-- A rewrite-certificate step `[ruleName, [i, j, ...]]`. -/
def encRwStep (s : String × List Nat) : J := .arr [.str s.1, .arr (s.2.map fun i => .num (Int.ofNat i))]
def decRwStep : J → D (String × List Nat)
  | .arr [.str n, path] => do
    .ok (n, ← decList (fun x => need x.getNat? "path entries must be natural numbers") path)
  | _ => .error "rewrite steps are [ruleName, [childIndex, ...]]"

def encEvidence : Evidence → J
  | .decide f => .obj [("decide", .num f)]
  | .bounded ins f => .obj [("bounded", .arr [.arr (ins.map fun row => .arr (row.map encLit)), .num f])]
  | .leanTerm t => .obj [("leanTerm", .str t)]
  | .assume r => .obj [("assume", .str r)]
  | .rewrite steps => .obj [("rewrite", encList encRwStep steps)]
def decEvidence : J → D Evidence
  | .obj [("decide", .num f)] => if 0 ≤ f then .ok (.decide f.toNat) else .error "negative fuel"
  | .obj [("bounded", .arr [rows, .num f])] => do
    if f < 0 then .error "negative fuel" else
    .ok (.bounded (← decList (decList decLit) rows) f.toNat)
  | .obj [("leanTerm", .str t)] => .ok (.leanTerm t)
  | .obj [("assume", .str r)] => .ok (.assume r)
  | .obj [("rewrite", steps)] => do .ok (.rewrite (← decList decRwStep steps))
  | _ => .error "malformed evidence"

def _root_.Noema.VStatus.name : VStatus → String
  | .proven => "proven" | .disproven => "disproven" | .runtimeEnforced => "runtime-enforced"
  | .boundedVerified => "bounded-verified" | .assumed => "assumed" | .unresolved => "unresolved"

def encBound : ResourceBound → J
  | .steps n => .obj [("steps", .num n)]
  | .allocations n => .obj [("allocations", .num n)]
  | .stackDepth n => .obj [("stackDepth", .num n)]
  | .effectCalls op n => .obj [("effectCalls", .arr [.str op, .num n])]
def decBound : J → D ResourceBound
  | .obj [("steps", .num n)] => .ok (.steps n.toNat)
  | .obj [("allocations", .num n)] => .ok (.allocations n.toNat)
  | .obj [("stackDepth", .num n)] => .ok (.stackDepth n.toNat)
  | .obj [("effectCalls", .arr [.str op, .num n])] => .ok (.effectCalls op n.toNat)
  | _ => .error "malformed resource bound"
def basisName : ResourceBasis → String
  | .proven => "proven" | .analytical => "analytical" | .simulated => "simulated"
  | .measured => "measured" | .assumed => "assumed"
def decBasis : String → D ResourceBasis
  | "proven" => .ok .proven | "analytical" => .ok .analytical | "simulated" => .ok .simulated
  | "measured" => .ok .measured | "assumed" => .ok .assumed | _ => .error "unknown resource basis"

def charsetName : ArgCharset → String
  | .digits => "digits" | .alnum => "alnum" | .ident => "ident" | .dashed => "dashed" | .any => "any"
def decCharset : String → D ArgCharset
  | "digits" => .ok .digits | "alnum" => .ok .alnum | "ident" => .ok .ident | "dashed" => .ok .dashed
  | "any" => .ok .any | _ => .error "unknown argument charset"

def encPiece : ArgPiece → J
  | .lit s => .obj [("lit", .str s)]
  | .inPath => .obj [("in", .null)]
  | .outPath => .obj [("out", .null)]
  | .str cs n => .obj [("str", .obj [("charset", .str (charsetName cs)), ("max", .num n)])]

def decPiece : J → D ArgPiece
  | .obj [("lit", .str s)] => .ok (.lit s)
  | .obj [("in", .null)] => .ok .inPath
  | .obj [("out", .null)] => .ok .outPath
  | .obj [("str", j)] => do .ok (.str (← decCharset (← fieldStr j "charset")) (← fieldNat j "max"))
  | _ => .error "malformed argument piece"

def encStrPairs (l : List (String × String)) : J := .arr (l.map fun (a, b) => .arr [.str a, .str b])
def decStrPair : J → D (String × String)
  | .arr [.str a, .str b] => .ok (a, b)
  | _ => .error "expected a [string, string] pair"

def encToolTierJ : ToolTier → J
  | .appContainer => .str "appContainer"
  | .container img dg => .obj [("container", .obj [("image", .str img), ("digest", .str dg)])]

/-- An absent `tier` key is the AppContainer tier (objects written before WG-6277). -/
def decToolTierJ : Option J → D ToolTier
  | none => .ok .appContainer
  | some (.str "appContainer") => .ok .appContainer
  | some (.obj [("container", c)]) => do .ok (.container (← fieldStr c "image") (← fieldStr c "digest"))
  | _ => .error "unknown tool tier"

def encToolTreeJ (t : ToolTree) : J :=
  .obj [("exe", .str t.exe),
        ("files", .arr (t.files.map fun f => .arr [.str f.path, .num f.size, .str f.sha256])),
        ("sources", encStrPairs t.sources), ("execWork", .bool t.execWork)]

def decTreeFileJ : J → D TreeFile
  | .arr [.str p, n, .str h] => do
    match n.getNat? with
    | some k => .ok ⟨p, k, h⟩
    | none => .error "a tree file size is a natural number"
  | _ => .error "expected a [path, size, sha256] tree file"

/-- An absent `tree` key is no toolchain tree (objects written before WG-6575). -/
def decToolTreeJ : Option J → D (Option ToolTree)
  | none => .ok none
  | some .null => .ok none
  | some j => do
    .ok (some ⟨← fieldStr j "exe", ← decList decTreeFileJ (← field j "files"),
               ← decList decStrPair (← field j "sources"),
               (match j.get? "execWork" with | some (.bool b) => b | _ => false)⟩)

def encToolDecl (d : ToolDecl) : J :=
  .obj [("name", .str d.name), ("sha256", .str d.sha256), ("paths", .arr (d.paths.map .str)),
        ("args", .arr (d.args.map fun a => .arr (a.map encPiece))),
        ("inputs", .arr (d.inputs.map .str)), ("outputs", .arr (d.outputs.map .str)),
        ("env", encStrPairs d.env), ("readRoots", .arr (d.readRoots.map .str)),
        ("staged", encStrPairs d.staged), ("maxProcs", .num d.maxProcs), ("children", encStrPairs d.children),
        ("tier", encToolTierJ d.tier),
        ("tree", match d.tree with | none => .null | some t => encToolTreeJ t),
        ("limits", .obj [("memoryMb", .num d.limits.memoryMb), ("cpuMs", .num d.limits.cpuMs),
                         ("wallMs", .num d.limits.wallMs), ("maxOutputBytes", .num d.limits.maxOutputBytes)])]

def decStrJ : J → D String
  | .str s => .ok s
  | _ => .error "expected a string"

def decToolDecl (j : J) : D ToolDecl := do
  let l ← field j "limits"
  .ok { name := ← fieldStr j "name", sha256 := ← fieldStr j "sha256",
        paths := ← decList decStrJ (← field j "paths"),
        args := ← decList (fun a => match a with
                  | .arr ps => ps.mapM decPiece
                  | _ => .error "an argument template is an array of pieces") (← field j "args"),
        inputs := ← decList decStrJ (← field j "inputs"), outputs := ← decList decStrJ (← field j "outputs"),
        env := ← decList decStrPair (← field j "env"), readRoots := ← decList decStrJ (← field j "readRoots"),
        staged := ← decList decStrPair (← field j "staged"),
        maxProcs := (match j.get? "maxProcs" with | some m => m.getNat?.getD 1 | none => 1),
        children := (match j.get? "children" with | some c => (decList decStrPair c).toOption.getD [] | none => []),
        tier := ← decToolTierJ (j.get? "tier"),
        tree := ← decToolTreeJ (j.get? "tree"),
        limits := { memoryMb := ← fieldNat l "memoryMb", cpuMs := ← fieldNat l "cpuMs",
                    wallMs := ← fieldNat l "wallMs", maxOutputBytes := ← fieldNat l "maxOutputBytes" } }

def decVStatusName : String → D VStatus
  | "proven" => .ok .proven | "disproven" => .ok .disproven | "runtime-enforced" => .ok .runtimeEnforced
  | "bounded-verified" => .ok .boundedVerified | "assumed" => .ok .assumed | "unresolved" => .ok .unresolved
  | _ => .error "unknown verification status"

def encFastImplJ : FastImpl → J
  | .prim p => .obj [("prim", encPrimJ p)]
  | .foreign id => .obj [("foreign", .str id)]
  | .intrinsic n => .obj [("intrinsic", .str n)]
def decFastImplJ : J → D FastImpl
  | .obj [("prim", p)] => do .ok (.prim (← decPrimJ p))
  | .obj [("foreign", .str id)] => .ok (.foreign id)
  | .obj [("intrinsic", .str n)] => .ok (.intrinsic n)
  | _ => .error "malformed fast implementation (prim | foreign | intrinsic)"

def encAgreementJ (a : PrimAgreement) : J :=
  .obj [("status", .str a.status.name), ("evidence", encEvidence a.evidence),
        ("binders", .arr (a.binders.map fun (n, t) => .obj [("name", .str n), ("type", .str t)])),
        ("fast", .str a.fast), ("reference", .str a.reference)]
def decAgreementJ (j : J) : D PrimAgreement := do
  .ok { status := ← decVStatusName (← fieldStr j "status"), evidence := ← decEvidence (← field j "evidence"),
        binders := ← (match j.get? "binders" with
          | some b => decList (fun x => do .ok (← fieldStr x "name", ← fieldStr x "type")) b
          | none => .ok []),
        fast := ← fieldStr j "fast", reference := ← fieldStr j "reference" }

def encPrimitiveDeclJ (d : PrimitiveDecl) : J :=
  .obj ([("params", .num d.ref.params), ("ty", encTy d.ref.ty), ("body", encExpr d.ref.body)] ++
        (match d.fast with | some f => [("fast", encFastImplJ f)] | none => []) ++
        (match d.agreement with | some a => [("agreement", encAgreementJ a)] | none => []))
def decPrimitiveDeclJ (j : J) : D PrimitiveDecl := do
  .ok { ref := { params := (← (field j "params" >>= fun x => need x.getNat? "params")),
                 ty := ← decTy (← field j "ty"), body := ← decExpr (← field j "body") },
        fast := ← (match j.get? "fast" with | some f => do .ok (some (← decFastImplJ f)) | none => .ok none),
        agreement := ← (match j.get? "agreement" with | some a => do .ok (some (← decAgreementJ a)) | none => .ok none) }

/-- A data value given as the hex text of its compact canonical encoding (`Noema.DataVal`). -/
def decDataHex (h : String) : D DataVal := do
  let bs ← need (Noema.Persist.unhex h) "value: malformed hex"
  need (DataVal.decode bs) "value: malformed compact data encoding"

/-- `decDataHex` on byte arrays (WG-6436): the same result (`decDataHex_eq`), without a list of characters or
of bytes per byte of a large value. -/
def decDataHexBA (h : String) : D DataVal := do
  let bs ← need (Noema.Persist.unhexBA h) "value: malformed hex"
  need (Fast.decodeDataBA bs) "value: malformed compact data encoding"

theorem decDataHex_eq (h : String) : decDataHex h = decDataHexBA h := by
  unfold decDataHex decDataHexBA
  have hu := Noema.Persist.unhexBA_eq h
  cases hb : Noema.Persist.unhexBA h with
  | none => rw [hb] at hu; simp [need, ← hu, bind, Except.bind]
  | some ba =>
    rw [hb] at hu; simp at hu
    simp [need, ← hu, bind, Except.bind, Fast.decodeDataBA_eq]

@[csimp] theorem decDataHex_eq_decDataHexBA : @decDataHex = @decDataHexBA := by
  funext h; exact decDataHex_eq h

/-- The hexadecimal text of the compact encoding of a data value (the `hex` of a value object). -/
def dataHex (d : DataVal) : String := Noema.Persist.hexStr (DataVal.encode d)

def dataHexBA (d : DataVal) : String := Noema.Persist.hexStrBA (Fast.encodeDataBA d)

@[csimp] theorem dataHex_eq_dataHexBA : @dataHex = @dataHexBA := by
  funext d; simp only [dataHex, dataHexBA, Noema.Persist.hexStrBA_eq, Fast.encodeDataBA_bytes]

/-- `{"ty": <type>, "hex": <compact encoding>}`. -/
def decValueDeclJ (j : J) : D ValueDecl := do
  .ok { ty := ← decTy (← field j "ty"), val := ← decDataHex (← fieldStr j "hex") }

def encObject : SemObject → J
  | .type d => .obj [("type", .obj [("arity", .num d.arity), ("ctors", encList encCtor d.ctors)])]
  | .effect d => .obj [("effect", .obj [("arg", encTy d.arg), ("res", encTy d.res)])]
  | .defn d => .obj [("defn", .obj [("params", .num d.params), ("ty", encTy d.ty), ("body", encExpr d.body)])]
  | .machine m => .obj [("machine", .obj [("state", encTy m.state), ("init", encExpr m.init),
      ("transitions", encList encTransition m.transitions), ("invariants", encList encExpr m.invariants)])]
  | .prop p => .obj [("prop", .obj [("role", encRole p.role), ("stmt", encProp p.stmt)])]
  | .evidence e => .obj [("evidence", .obj [("prop", .str e.prop), ("evidence", encEvidence e.evidence)])]
  | .resource r => .obj [("resource", .obj [("target", .str r.target), ("bound", encBound r.bound),
      ("basis", .str (basisName r.basis))])]
  | .note t s => .obj [("note", .obj [("target", .str t), ("text", .str s)])]
  | .foreign d => .obj [("foreign", .obj [("params", .arr (encTyList d.params)), ("res", encTy d.res),
      ("symbol", .str d.symbol), ("trust", .str d.trust)])]
  | .mir v b => .obj [("mir", .obj [("version", .num v), ("hex", .str (Noema.Persist.hexStr b))])]
  | .spirv b => .obj [("spirv", .obj [("hex", .str (Noema.Persist.hexStr b))])]
  | .tool d => .obj [("tool", encToolDecl d)]
  | .primitive d => .obj [("primitive", encPrimitiveDeclJ d)]
  | .cmdschema d => .obj [("cmdschema", .obj [("commands", .arr (d.commands.map fun c =>
      .obj [("name", .str c.name), ("fields", .arr (c.fields.map fun f =>
        .obj [("name", .str f.name), ("ty", .str (match f.ty with | .int => "int" | .str => "str" | .path => "path"))]))]))])]
  | .value d => .obj [("value", .obj [("ty", encTy d.ty), ("hex", .str (dataHex d.val))])]
  | .source d => .obj [("source", .obj [("repo", .str d.repo), ("commit", .str d.commit), ("path", .str d.path),
      ("mode", .str d.mode), ("gitBlob", .str d.gitBlob), ("sha256", .str d.sha256),
      ("hex", .str (Noema.Persist.hexStr d.bytes))])]
  | .census d => .obj [("census", .obj [("repo", .str d.repo), ("commit", .str d.commit),
      ("entries", .arr (d.entries.map fun e => .obj [("path", .str e.path), ("source", .str e.source),
        ("level", .str e.level), ("reason", .str e.reason)]))])]

def decObject : J → D SemObject
  | .obj [("type", j)] => do .ok (.type { arity := ← fieldNat j "arity", ctors := ← decList decCtor (← field j "ctors") })
  | .obj [("effect", j)] => do .ok (.effect { arg := ← decTy (← field j "arg"), res := ← decTy (← field j "res") })
  | .obj [("defn", j)] => do
    .ok (.defn { params := (← (field j "params" >>= fun x => need x.getNat? "params")),
                 ty := ← decTy (← field j "ty"), body := ← decExpr (← field j "body") })
  | .obj [("machine", j)] => do
    .ok (.machine { state := ← decTy (← field j "state"), init := ← decExpr (← field j "init"),
                    transitions := ← decList decTransition (← field j "transitions"),
                    invariants := ← decList decExpr (← field j "invariants") })
  | .obj [("prop", j)] => do .ok (.prop { role := ← decRole (← field j "role"), stmt := ← decProp (← field j "stmt") })
  | .obj [("evidence", j)] => do
    .ok (.evidence { prop := ← fieldStr j "prop", evidence := ← decEvidence (← field j "evidence") })
  | .obj [("resource", j)] => do
    .ok (.resource { target := ← fieldStr j "target", bound := ← decBound (← field j "bound"),
                     basis := ← decBasis (← fieldStr j "basis") })
  | .obj [("note", j)] => do .ok (.note (← fieldStr j "target") (← fieldStr j "text"))
  | .obj [("foreign", j)] => do
    .ok (.foreign { params := ← decList decTy (← field j "params"), res := ← decTy (← field j "res"),
                    symbol := ← fieldStr j "symbol", trust := ← fieldStr j "trust" })
  | .obj [("mir", j)] => do
    .ok (.mir (← fieldNat j "version") (← need (Noema.Persist.unhex (← fieldStr j "hex")) "mir: malformed hex"))
  | .obj [("spirv", j)] => do
    .ok (.spirv (← need (Noema.Persist.unhex (← fieldStr j "hex")) "spirv: malformed hex"))
  | .obj [("tool", j)] => do .ok (.tool (← decToolDecl j))
  | .obj [("primitive", j)] => do .ok (.primitive (← decPrimitiveDeclJ j))
  | .obj [("cmdschema", j)] => do
    let decF (f : J) : D CmdField := do
      let ty ← match (← fieldStr f "ty") with
        | "int" => .ok FieldTy.int | "str" => .ok FieldTy.str | "path" => .ok FieldTy.path
        | _ => .error "unknown command field type"
      .ok { name := ← fieldStr f "name", ty := ty }
    let decC (c : J) : D CmdDecl := do
      .ok { name := ← fieldStr c "name", fields := ← decList decF (← field c "fields") }
    .ok (.cmdschema { commands := ← decList decC (← field j "commands") })
  | .obj [("value", j)] => do .ok (.value (← decValueDeclJ j))
  | .obj [("source", j)] => do
    let bytes ← need (Noema.Persist.unhex (← fieldStr j "hex")) "source: malformed hex"
    let repo ← fieldStr j "repo"
    let commit ← fieldStr j "commit"
    let path ← fieldStr j "path"
    let mode ← fieldStr j "mode"
    let gitBlob ← fieldStr j "gitBlob"
    let sha256 ← fieldStr j "sha256"
    .ok (.source ⟨repo, commit, path, mode, gitBlob, sha256, bytes⟩)
  | .obj [("census", j)] => do
    let decE (e : J) : D CensusEntry := do
      let path ← fieldStr e "path"
      let source ← fieldStr e "source"
      let level ← fieldStr e "level"
      let reason ← fieldStr e "reason"
      .ok ⟨path, source, level, reason⟩
    let repo ← fieldStr j "repo"
    let commit ← fieldStr j "commit"
    let entries ← decList decE (← field j "entries")
    .ok (.census ⟨repo, commit, entries⟩)
  | _ => .error "malformed semantic object"

/-! ## Runtime values -/

mutual
def encValue : Value → J
  | .lit l => encLit l
  | .clo _ _ => .obj [("closure", .null)]
  | .con t k args => .obj [("con", .obj [("type", .str t), ("ctor", .num k), ("args", .arr (encValueList args))])]
  | .arr ⟨vs⟩ => .obj [("array", .arr (encValueList vs))]
def encValueList : List Value → List J
  | [] => []
  | v :: vs => encValue v :: encValueList vs
end

/-- Decode a first-order value (literals and constructor trees; closures cannot
be supplied from outside). -/
def decValue : Nat → J → D Value
  | 0, _ => .error "value nesting too deep"
  | fuel + 1, .obj [("con", .obj [("type", .str t), ("ctor", .num k), ("args", .arr args)])] => do
    if k < 0 then .error "negative constructor index" else
    .ok (.con t k.toNat (← args.mapM (decValue fuel)))
  | fuel + 1, .obj [("array", .arr xs)] => do .ok (.arr (← xs.mapM (decValue fuel)).toArray)
  | _ + 1, j => do .ok (.lit (← decLit j))

end Noema.Api

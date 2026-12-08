import Std.Data.HashMap
import Noema.Core.Check
import Noema.Build.Named
import RustStd.Sx
import Noema.Authority.Host
/-!
# Elaborating the model language to kernel definitions (WG-6442)

The surface language is a thin skin over the kernel: its terms become `Expr` one to one (named binders
become de Bruijn indices, the way `Noema.Build.Named` does it).  What the skin adds is inference of what
the kernel makes explicit: the domain and codomain of a lambda, the type arguments of a reference to a
generic definition, of a constructor and of an array primitive.  They are found by first-order unification
(type metavariables are `tvar` indices from `metaBase`), and every elaborated definition is afterwards
checked again by the kernel's own checker (`Noema.Check`), so a mistake here can only produce a rejected
model, never a wrong accepted one.

Forms: `(lam (x (y T)) body)`, `(let x e body)`, `(let ((x e) (y e)) body)`, `(if c a b)`,
`(case e (Ctor (x y) body) ... (_ body))`, `(the T e)`, `(fail "msg")`, `(and a b)`, `(or a b)`,
`(inst NAME (T..) args..)`, `(perform "host.op" arg)` (a host effect operation, WG-6519), applications `(f a b)` of a local, a definition (by alias or by `"census path"`),
a constructor or a primitive (`u32.add`, `str.append`, `arr.get`, ... see `primOf`), and the overloaded
operators `+ - * / % == != < <= > >= !` which pick the primitive from the type of their first operand.
-/
namespace RustStd
open Noema

abbrev metaBase : Nat := 1000

structure TInfo where
  id : TypeId
  decl : TypeDecl
  ctorNames : List String
  deriving Inhabited

structure DInfo where
  id : DefId
  params : Nat
  ty : Ty
  /-- The names of the type parameters, in order (the translation maps them to the call's substitution by name). -/
  tparams : List String := []
  deriving Inhabited

structure Reg where
  types : Std.HashMap String TInfo := {}
  /-- Types by identity (the keys of `types` are short names). -/
  typeIds : Std.HashMap String TInfo := {}
  ctors : Std.HashMap String (TInfo × Nat) := {}
  defs : Std.HashMap String DInfo := {}
  /-- Type parameters in scope while a definition body is elaborated. -/
  tps : List String := []

/-! ## Types -/

def tyAtom? : String → Option Ty
  | "int" => some .int | "bool" => some .bool | "str" => some .str | "unit" => some .unit
  | "u8" => some .u8 | "u16" => some .u16 | "u32" => some .u32 | "u64" => some .u64
  | "i8" => some .i8 | "i16" => some .i16 | "i32" => some .i32 | "i64" => some .i64
  | "u128" => some .u128 | "i128" => some .i128 | "char" => some .char
  | "f32" => some .f32 | "f64" => some .f64 | "bytes" => some .bytes
  | "usize" => some .u64 | "isize" => some .i64
  | _ => none

def intWidth? : String → Option IntWidth
  | "u8" => some .u8 | "u16" => some .u16 | "u32" => some .u32 | "u64" => some .u64
  | "i8" => some .i8 | "i16" => some .i16 | "i32" => some .i32 | "i64" => some .i64
  | "u128" => some .u128 | "i128" => some .i128
  | "usize" => some .u64 | "isize" => some .i64
  | _ => none

def tyIntWidth? : Ty → Option IntWidth
  | .u8 => some .u8 | .u16 => some .u16 | .u32 => some .u32 | .u64 => some .u64
  | .i8 => some .i8 | .i16 => some .i16 | .i32 => some .i32 | .i64 => some .i64
  | .u128 => some .u128 | .i128 => some .i128
  | _ => none

def floatWidth? : String → Option FloatWidth
  | "f32" => some .f32 | "f64" => some .f64 | _ => none

def tyOfFloat? : Ty → Option FloatWidth
  | .f32 => some .f32 | .f64 => some .f64 | _ => none

def parseTy (reg : Reg) (tps : List String) : Nat → Sx → Except String Ty
  | 0, _ => .error "type nesting too deep"
  | _ + 1, .atom s =>
    match tyAtom? s with
    | some t => .ok t
    | none =>
      match lookupIdx s tps 0 with
      | some i => .ok (.tvar i)
      | none =>
        match reg.types.get? s with
        | some ti =>
          if ti.decl.arity == 0 then .ok (.adt ti.id []) else .error s!"type {s} needs {ti.decl.arity} arguments"
        | none => .error s!"unknown type '{s}'"
  | _ + 1, .str s => .error s!"type expected, got string \"{s}\""
  | _ + 1, .list [] => .ok .unit
  | f + 1, .list (.atom h :: args) =>
    if h == "array" || h == "vec" then
      match args with
      | [a] => do .ok (.array (← parseTy reg tps f a))
      | _ => .error "array takes one argument"
    else if h == "->" then
      match args.reverse with
      | [] | [_] => .error "-> needs at least two types"
      | last :: revDoms => do
        let r ← parseTy reg tps f last
        revDoms.foldlM (fun acc d => do .ok (Ty.arrow (← parseTy reg tps f d) [] acc)) r
    else if h == "->e" then
      -- `(->e (op ...) A ... R)`: the curried arrow whose innermost arrow may perform the host operations listed
      -- (WG-6519); the list is kept sorted, the canonical order every effect set of the translation uses
      match args with
      | .list effs :: tys =>
        match tys.reverse with
        | [] | [_] => .error "->e needs at least two types"
        | last :: revDoms => do
          let es ← effs.mapM fun e => match e with
            | .str s | .atom s => .ok s
            | _ => .error "->e: an effect is a name"
          let es := es.toArray.qsort (· < ·) |>.toList
          let r ← parseTy reg tps f last
          match revDoms with
          | [] => .error "->e needs at least two types"
          | d0 :: more => do
            let inner := Ty.arrow (← parseTy reg tps f d0) es r
            more.foldlM (fun acc d => do .ok (Ty.arrow (← parseTy reg tps f d) [] acc)) inner
      | _ => .error "(->e (effects) A ... R)"
    else
      match reg.types.get? h with
      | some ti =>
        if ti.decl.arity != args.length then .error s!"type {h} takes {ti.decl.arity} arguments, got {args.length}"
        else do
          let ts ← args.mapM (parseTy reg tps f)
          .ok (.adt ti.id ts)
      | none => .error s!"unknown type constructor '{h}'"
  | _ + 1, .list _ => .error "bad type"

/-! ## Elaboration monad: metavariables -/

structure St where
  next : Nat := metaBase
  sol : Std.HashMap Nat Ty := {}

abbrev M := StateT St (Except String)

def fresh : M Ty := modifyGet fun s => (.tvar s.next, { s with next := s.next + 1 })

mutual
def zonkOnce (sol : Std.HashMap Nat Ty) : Ty → Ty
  | .tvar i => if metaBase ≤ i then (match sol.get? i with | some t => t | none => .tvar i) else .tvar i
  | .array t => .array (zonkOnce sol t)
  | .arrow a e b => .arrow (zonkOnce sol a) e (zonkOnce sol b)
  | .adt n as => .adt n (zonkOnceList sol as)
  | t => t
def zonkOnceList (sol : Std.HashMap Nat Ty) : List Ty → List Ty
  | [] => []
  | t :: ts => zonkOnce sol t :: zonkOnceList sol ts
end

def zonkPure (sol : Std.HashMap Nat Ty) (t : Ty) : Ty :=
  (List.range 12).foldl (fun acc _ => zonkOnce sol acc) t

def zonk (t : Ty) : M Ty := do pure (zonkPure (← get).sol t)

mutual
def tyHasMeta : Ty → Bool
  | .tvar i => metaBase ≤ i
  | .array t => tyHasMeta t
  | .arrow a _ b => tyHasMeta a || tyHasMeta b
  | .adt _ as => tyListHasMeta as
  | _ => false
def tyListHasMeta : List Ty → Bool
  | [] => false
  | t :: ts => tyHasMeta t || tyListHasMeta ts
end

def bindMeta (i : Nat) (t : Ty) : M Unit :=
  modify fun s => { s with sol := s.sol.insert i t }

def unify : Nat → Ty → Ty → M Unit
  | 0, _, _ => throw "unify: too deep"
  | f + 1, a, b => do
    let a ← zonk a
    let b ← zonk b
    let mismatch : M Unit := throw s!"type mismatch: expected {a}, found {b}"
    match a, b with
    | .tvar i, .tvar j =>
      if i == j then pure ()
      else if metaBase ≤ i then bindMeta i b
      else if metaBase ≤ j then bindMeta j a
      else mismatch
    | .tvar i, t => if metaBase ≤ i then bindMeta i t else mismatch
    | t, .tvar j => if metaBase ≤ j then bindMeta j t else mismatch
    | .array x, .array y => unify f x y
    | .arrow x _ y, .arrow x' _ y' => do unify f x x'; unify f y y'
    | .adt n as, .adt m bs =>
      if n == m && as.length == bs.length then
        for (x, y) in as.zip bs do unify f x y
      else mismatch
    | x, y => if x == y then pure () else mismatch

/-! ## Expressions: mapping the types they carry -/

def mapPrimTy (g : Ty → Ty) : Prim → Prim
  | .arrMake t => .arrMake (g t) | .arrLen t => .arrLen (g t)
  | .arrGet t => .arrGet (g t) | .arrSet t => .arrSet (g t)
  | .arrPush t => .arrPush (g t) | .arrSlice t => .arrSlice (g t)
  | .arrFold t s => .arrFold (g t) (g s) | .arrMap t s => .arrMap (g t) (g s)
  | .arrFoldK t s => .arrFoldK (g t) (g s) | .arrMapK t s => .arrMapK (g t) (g s)
  | .arrEmpty t => .arrEmpty (g t)
  | p => p

mutual
def mapExprTy (g : Ty → Ty) : Expr → Expr
  | .var i => .var i
  | .lit l => .lit l
  | .fn d e c b => .fn (g d) e (g c) (mapExprTy g b)
  | .app f a => .app (mapExprTy g f) (mapExprTy g a)
  | .letE v b => .letE (mapExprTy g v) (mapExprTy g b)
  | .ref d ts => .ref d (ts.map g)
  | .con t ts k as => .con t (ts.map g) k (mapExprTyList g as)
  | .case s as => .case (mapExprTy g s) (mapExprTyList g as)
  | .prim p as => .prim (mapPrimTy g p) (mapExprTyList g as)
  | .ite c t e => .ite (mapExprTy g c) (mapExprTy g t) (mapExprTy g e)
  | .perform o a => .perform o (mapExprTy g a)
  | .fail t m => .fail (g t) m
def mapExprTyList (g : Ty → Ty) : List Expr → List Expr
  | [] => []
  | e :: es => mapExprTy g e :: mapExprTyList g es
end

def primHasMeta : Prim → Bool
  | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t | .arrEmpty t => tyHasMeta t
  | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => tyHasMeta t || tyHasMeta s
  | _ => false

mutual
def exprHasMeta : Expr → Bool
  | .var _ | .lit _ => false
  | .fn d _ c b => tyHasMeta d || tyHasMeta c || exprHasMeta b
  | .app f a => exprHasMeta f || exprHasMeta a
  | .letE v b => exprHasMeta v || exprHasMeta b
  | .ref _ ts => tyListHasMeta ts
  | .con _ ts _ as => tyListHasMeta ts || exprListHasMeta as
  | .case s as => exprHasMeta s || exprListHasMeta as
  | .prim p as => primHasMeta p || exprListHasMeta as
  | .ite c t e => exprHasMeta c || exprHasMeta t || exprHasMeta e
  | .perform _ a => exprHasMeta a
  | .fail t _ => tyHasMeta t
def exprListHasMeta : List Expr → Bool
  | [] => false
  | e :: es => exprHasMeta e || exprListHasMeta es
end

/-! ## Literals -/

def parseNat? (s : String) : Option Nat :=
  if s.startsWith "0x" then
    (s.drop 2).toString.toList.foldlM (fun acc c =>
      let d := if '0' ≤ c ∧ c ≤ '9' then some (c.toNat - 48)
        else if 'a' ≤ c ∧ c ≤ 'f' then some (c.toNat - 87)
        else if 'A' ≤ c ∧ c ≤ 'F' then some (c.toNat - 55) else none
      d.map (acc * 16 + ·)) 0
  else s.toNat?

def parseInt? (s : String) : Option Int :=
  if s.startsWith "-" then (parseNat? (s.drop 1).toString).map fun n => -(n : Int)
  else (parseNat? s).map fun n => (n : Int)

def suffixes : List String :=
  ["usize", "isize", "u128", "i128", "u16", "u32", "u64", "i16", "i32", "i64", "u8", "i8", "int"]

/-- A numeral with an optional width suffix: its value and the suffix. -/
def numeral? (s : String) : Option (Int × Option String) :=
  match s.toList with
  | c :: _ =>
    if c.isDigit || (c == '-' && s.length > 1) then
      match suffixes.find? (fun sf => s.endsWith sf) with
      | some sf => (parseInt? (s.take (s.length - sf.length)).toString).map fun n => (n, some sf)
      | none => (parseInt? s).map fun n => (n, none)
    else none
  | [] => none

def litOfInt (w : IntWidth) (n : Int) : Lit := w.lit (w.wrap n)

/-! ## Primitives by name -/

def intOp? : String → Option IntOp
  | "add" => some .add | "sub" => some .sub | "mul" => some .mul
  | "addc" => some .addChecked | "subc" => some .subChecked | "mulc" => some .mulChecked
  | "div" => some .div | "rem" => some .rem | "and" => some .and | "or" => some .or
  | "xor" => some .xor | "shl" => some .shl | "shr" => some .shr
  | _ => none

def cmpOp? : String → Option NumCmp
  | "eq" => some .eq | "ne" => some .ne | "lt" => some .lt | "le" => some .le
  | "gt" => some .gt | "ge" => some .ge
  | _ => none

def floatOp? : String → Option FloatOp
  | "add" => some .add | "sub" => some .sub | "mul" => some .mul | "div" => some .div
  | "min" => some .min | "max" => some .max
  | _ => none

def memScalar? (s : String) : Option MemScalar :=
  match intWidth? s with
  | some w => some (.int w)
  | none => (floatWidth? s).map .float

/-- Primitives other than the array ones (whose types come from their arguments). -/
def primOf (name : String) : Option Prim :=
  match name.splitOn "." with
  | ["int", "add"] => some .intAdd | ["int", "sub"] => some .intSub | ["int", "mul"] => some .intMul
  | ["int", "div"] => some .intDiv | ["int", "mod"] => some .intMod | ["int", "neg"] => some .intNeg
  | ["int", "lt"] => some .intLt | ["int", "le"] => some .intLe | ["int", "eq"] => some .intEq
  | ["bool", "not"] => some .boolNot | ["bool", "and"] => some .boolAnd | ["bool", "or"] => some .boolOr
  | ["bool", "eq"] => some .boolEq
  | ["str", "append"] => some .strAppend | ["str", "eq"] => some .strEq | ["str", "len"] => some .strLen
  | ["str", "of_int"] => some .strOfInt | ["str", "lt"] => some .strLt | ["str", "blen"] => some .strByteLen
  | ["str", "bat"] => some .strByteAt | ["str", "of_bytes"] => some .strOfBytes
  | ["str", "slice"] => some .strSlice
  | ["char", "of_u32"] => some .charOfU32 | ["char", "to_u32"] => some .charToU32
  | ["char", c] => (cmpOp? c).map .charCmp
  | ["f", "ext"] => some .fExt | ["f", "trunc"] => some .fTrunc
  | ["bytes", "make"] => some .bytesMake | ["bytes", "len"] => some .bytesLen
  | ["bytes", "slice"] => some .bytesSlice | ["bytes", "concat"] => some .bytesConcat
  | ["bytes", "get", k] => (memScalar? k).map .bytesGet
  | ["bytes", "set", k] => (memScalar? k).map .bytesSet
  | [w, op] =>
    match intWidth? w with
    | some iw =>
      if op == "not" then some (.iUn .not iw)
      else if op == "neg" then some (.iUn .neg iw)
      else if op == "of_int" then some (.iOfInt iw)
      else if op == "to_int" then some (.iToInt iw)
      else match intOp? op with
        | some o => some (.iBin o iw)
        | none => (cmpOp? op).map fun c => .iCmp c iw
    | none =>
      match floatWidth? w with
      | some fw =>
        if op == "neg" then some (.fUn .neg fw)
        else if op == "abs" then some (.fUn .abs fw)
        else if op == "sqrt" then some (.fUn .sqrt fw)
        else if op == "of_int" then some (.fOfInt fw)
        else if op == "to_int" then some (.fToInt fw)
        else if op == "to_bits" then some (.fToBits fw)
        else if op == "of_bits" then some (.fOfBits fw)
        else if op == "uno" then some (.fUno fw)
        else if op == "fma" then some (.fFma fw)
        else match floatOp? op with
          | some o => some (.fBin o fw)
          | none => (cmpOp? op).map fun c => .fCmp c fw
      | none => none
  | [w, "to", d] =>
    match intWidth? w, intWidth? d with
    | some s, some t => some (.iConv s t)
    | _, _ => none
  | [w, "to_sat", d] =>
    match floatWidth? w, intWidth? d with
    | some s, some t => some (.fToIntSat s t)
    | _, _ => none
  | _ => none

def isArrPrim : String → Bool
  | "arr.make" | "arr.len" | "arr.get" | "arr.set" | "arr.push" | "arr.slice" | "arr.fold" | "arr.map"
  | "arr.empty" | "arr.lit" => true
  | _ => false

def overloaded : List String := ["+", "-", "*", "/", "%", "==", "!=", "<", "<=", ">", ">=", "!", "&", "|", "^", "<<", ">>"]

/-- The primitive an overloaded operator stands for at a type. -/
def overloadPrim (op : String) (t : Ty) : Option Prim :=
  let opName : Option String := match op with
    | "+" => some "add" | "-" => some "sub" | "*" => some "mul" | "/" => some "div" | "%" => some "rem"
    | "&" => some "and" | "|" => some "or" | "^" => some "xor" | "<<" => some "shl" | ">>" => some "shr"
    | "==" => some "eq" | "!=" => some "ne" | "<" => some "lt" | "<=" => some "le" | ">" => some "gt"
    | ">=" => some "ge" | _ => none
  match t with
  | .int =>
    match op with
    | "+" => some .intAdd | "-" => some .intSub | "*" => some .intMul | "/" => some .intDiv
    | "%" => some .intMod | "==" => some .intEq | "<" => some .intLt | "<=" => some .intLe
    | _ => none
  | .bool =>
    match op with
    | "==" => some .boolEq | "&" => some .boolAnd | "|" => some .boolOr | "!" => some .boolNot
    | _ => none
  | .str =>
    match op with
    | "+" => some .strAppend | "==" => some .strEq | "<" => some .strLt
    | _ => none
  | .char => (opName >>= cmpOp?).map .charCmp
  | .f32 | .f64 =>
    match tyOfFloat? t, opName with
    | some fw, some o =>
      match floatOp? o with
      | some fo => some (.fBin fo fw)
      | none => (cmpOp? o).map fun c => .fCmp c fw
    | _, _ => none
  | _ =>
    match tyIntWidth? t with
    | some w =>
      if op == "!" then some (.iUn .not w)
      else match opName with
        | some o =>
          match intOp? o with
          | some io => some (.iBin io w)
          | none => (cmpOp? o).map fun c => .iCmp c w
        | none => none
    | none => none

/-! ## The elaborator -/

abbrev Ctx := List (String × Ty)

def lookupCtx (x : String) : Ctx → Nat → Option (Nat × Ty)
  | [], _ => none
  | (y, t) :: rest, i => if x == y then some (i, t) else lookupCtx x rest (i + 1)

def isLamSx : Sx → Bool
  | .list (.atom "lam" :: _) => true
  | _ => false

def isNumeralSx : Sx → Bool
  | .atom s => match numeral? s with | some (_, none) => true | _ => false
  | _ => false

/-- Splits the leading arrows off a type: at most `n` of them. -/
def peelArrows : Nat → Ty → List Ty × Ty
  | 0, t => ([], t)
  | n + 1, .arrow a _ b => let (ds, r) := peelArrows n b; (a :: ds, r)
  | _ + 1, t => ([], t)

def mkApps (f : Expr) (args : List Expr) : Expr := args.foldl Expr.app f

def mkArrows (doms : List Ty) (r : Ty) : Ty := doms.foldr (fun d acc => Ty.arrow d [] acc) r

def DInfo.inst (d : DInfo) : M (List Ty × Ty) := do
  let metas ← (List.range d.params).mapM fun _ => fresh
  pure (metas, d.ty.subst metas)

def tyOf (reg : Reg) (tsx : Sx) : M Ty :=
  match parseTy reg reg.tps 64 tsx with
  | .ok t => pure t
  | .error m => throw m

mutual
partial def elabE (reg : Reg) (fuel : Nat) (ctx : Ctx) (exp : Option Ty) (sx : Sx) : M (Expr × Ty) :=
  match fuel with
  | 0 => throw "elaboration nesting too deep"
  | f + 1 => do
    match sx with
    | .str s => pure (.lit (.str s), .str)
    | .atom s => elabAtom reg f ctx exp s
    | .list [] => pure (.lit .unit, .unit)
    | .list (h :: args) => elabForm reg f ctx exp h args

partial def elabAtom (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (s : String) : M (Expr × Ty) := do
  if s == "true" then return (.lit (.bool true), .bool)
  if s == "false" then return (.lit (.bool false), .bool)
  match lookupCtx s ctx 0 with
  | some (i, t) => return (.var i, t)
  | none =>
  match numeral? s with
  | some (n, suf) =>
    let target : Option Ty ← match suf with
      | some "int" => pure (some .int)
      | some sf => pure (tyAtom? sf)
      | none => do
        match exp with
        | some t => do pure (some (← zonk t))
        | none => pure none
    match target with
    | none => return (.lit (.int n), .int)
    | some t =>
      match tyIntWidth? t with
      | some w => return (.lit (litOfInt w n), t)
      | none => return (.lit (.int n), .int)
  | none =>
  match reg.ctors.get? s with
  | some (ti, k) => elabCtor reg f ctx exp ti k []
  | none =>
  match reg.defs.get? s with
  | some d => do
    let (metas, ty) ← d.inst
    return (.ref d.id metas, ty)
  | none => throw s!"unknown name '{s}'"

partial def elabCtor (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (ti : TInfo) (k : Nat) (args : List Sx) :
    M (Expr × Ty) := do
  let some c := ti.decl.ctors[k]? | throw "constructor index out of range"
  if c.fields.length != args.length then
    throw s!"constructor {c.name} takes {c.fields.length} arguments, got {args.length}"
  let metas ← (List.range ti.decl.arity).mapM fun _ => fresh
  let resTy := Ty.adt ti.id metas
  if let some e := exp then (try unify 64 e resTy catch _ => pure ())
  let ftys := c.fields.map (·.subst metas)
  let (es, _) ← elabArgsFor reg f ctx (mkArrows ftys resTy) args
  pure (.con ti.id metas k es, resTy)

/-- Elaborates `args` against the parameters of `fnTy`: non-lambda arguments first (they fix the type
arguments), lambdas afterwards.  Returns the expressions in order and the result type. -/
partial def elabArgsFor (reg : Reg) (f : Nat) (ctx : Ctx) (fnTy : Ty) (args : List Sx) : M (List Expr × Ty) := do
  let fnTy ← zonk fnTy
  let (doms, res) := peelArrows args.length fnTy
  if doms.length != args.length then
    throw s!"applied to {args.length} arguments, but its type {fnTy} takes {doms.length}"
  let mut out : Array (Option Expr) := Array.replicate args.length none
  for pass in [0, 1] do
    let mut i := 0
    for (a, d) in args.zip doms do
      if (pass == 0) != isLamSx a then
        let (e, t) ← elabE reg f ctx (some d) a
        unify 64 d t
        out := out.set! i (some e)
      i := i + 1
  let es := out.toList.map fun o => o.getD (.lit .unit)
  pure (es, res)

partial def elabApp (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (fe : Expr) (fty : Ty) (args : List Sx) :
    M (Expr × Ty) := do
  let fty ← zonk fty
  let (doms, res) := peelArrows args.length fty
  if doms.length == args.length then
    if let some e := exp then (try unify 64 e res catch _ => pure ())
  let (es, r) ← elabArgsFor reg f ctx fty args
  pure (mkApps fe es, r)

partial def elabPrim (reg : Reg) (f : Nat) (ctx : Ctx) (_exp : Option Ty) (name : String) (args : List Sx) :
    M (Expr × Ty) := do
  if isArrPrim name then
    if name == "arr.lit" then
      -- (arr.lit T e..): an array literal, built by pushes
      match args with
      | tsx :: es => do
        let t ← tyOf reg tsx
        let mut acc : Expr := .prim (.arrEmpty t) []
        for e in es do
          let (ee, et) ← elabE reg f ctx (some t) e
          unify 64 t et
          acc := .prim (.arrPush t) [acc, ee]
        return (acc, .array t)
      | _ => throw "(arr.lit T e..)"
    else if name == "arr.empty" then
      match args with
      | [tsx] => do
        let t ← tyOf reg tsx
        return (.prim (.arrEmpty t) [], .array t)
      | _ => throw "arr.empty takes the element type"
    else
      let some first := args.head? | throw s!"{name} needs arguments"
      let rest := args.tail
      if name == "arr.make" then
        let some xsx := rest.head? | throw "arr.make n x"
        let (xe, xt) ← elabE reg f ctx none xsx
        let (ne, _) ← elabE reg f ctx (some .int) first
        return (.prim (.arrMake xt) [ne, xe], .array xt)
      let (xe, xt) ← elabE reg f ctx none first
      let xt ← zonk xt
      let .array t := xt | throw s!"{name}: first argument is not an array, it is {xt}"
      match name with
      | "arr.len" => return (.prim (.arrLen t) [xe], .int)
      | "arr.get" => do
        let [isx] := rest | throw "arr.get xs i"
        let (ie, _) ← elabE reg f ctx (some .int) isx
        return (.prim (.arrGet t) [xe, ie], t)
      | "arr.set" => do
        let [isx, vsx] := rest | throw "arr.set xs i v"
        let (ie, _) ← elabE reg f ctx (some .int) isx
        let (ve, vt) ← elabE reg f ctx (some t) vsx
        unify 64 t vt
        return (.prim (.arrSet t) [xe, ie, ve], .array t)
      | "arr.push" => do
        let [vsx] := rest | throw "arr.push xs v"
        let (ve, vt) ← elabE reg f ctx (some t) vsx
        unify 64 t vt
        return (.prim (.arrPush t) [xe, ve], .array t)
      | "arr.slice" => do
        let [osx, lsx] := rest | throw "arr.slice xs off len"
        let (oe, _) ← elabE reg f ctx (some .int) osx
        let (le, _) ← elabE reg f ctx (some .int) lsx
        return (.prim (.arrSlice t) [xe, oe, le], .array t)
      | "arr.fold" => do
        let [isx, fsx] := rest | throw "arr.fold xs init f"
        let (ie, it) ← elabE reg f ctx none isx
        let (fe, ft) ← elabE reg f ctx (some (mkArrows [it, t] it)) fsx
        unify 64 (mkArrows [it, t] it) ft
        return (.prim (.arrFold t it) [xe, ie, fe], it)
      | _ => do
        let [fsx] := rest | throw "arr.map xs f"
        let s ← fresh
        let (fe, ft) ← elabE reg f ctx (some (mkArrows [t] s)) fsx
        unify 64 (mkArrows [t] s) ft
        let s ← zonk s
        return (.prim (.arrMap t s) [xe, fe], .array s)
  else
    match primOf name with
    | none => throw s!"unknown primitive '{name}'"
    | some p =>
      let (ps, r) := p.sig
      if ps.length != args.length then
        throw s!"{name} takes {ps.length} arguments, got {args.length}"
      let mut es : List Expr := []
      for (a, d) in args.zip ps do
        let (e, t) ← elabE reg f ctx (some d) a
        unify 64 d t
        es := es ++ [e]
      pure (.prim p es, r)

partial def elabOverloaded (reg : Reg) (f : Nat) (ctx : Ctx) (op : String) (args : List Sx) : M (Expr × Ty) := do
  match args with
  | [a] =>
    let (ae, ta) ← elabE reg f ctx none a
    let ta ← zonk ta
    let some p := overloadPrim op ta | throw s!"operator {op} is not defined at {ta}"
    return (.prim p [ae], p.sig.2)
  | [a, b] =>
    -- an unsuffixed numeral takes its type from the other operand
    let swap := isNumeralSx a && !isNumeralSx b
    let (ae, ta, be, bt) ← do
      if swap then
        let (be, bt) ← elabE reg f ctx none b
        let (ae, ta) ← elabE reg f ctx (some bt) a
        pure (ae, ta, be, bt)
      else
        let (ae, ta) ← elabE reg f ctx none a
        let (be, bt) ← elabE reg f ctx (some ta) b
        pure (ae, ta, be, bt)
    let ta ← zonk ta
    -- shifts take the shift amount at any integer width
    let isShift := op == "<<" || op == ">>"
    if !isShift then unify 64 ta bt
    match overloadPrim op ta with
    | some p => return (.prim p [ae, be], p.sig.2)
    | none =>
      -- comparisons a type has only one primitive for are derived from it
      let derived : Option Expr :=
        match op, overloadPrim "<" ta, overloadPrim "==" ta with
        | ">", some lt, _ => some (.prim lt [be, ae])
        | "<=", some lt, _ => some (.prim .boolNot [.prim lt [be, ae]])
        | ">=", some lt, _ => some (.prim .boolNot [.prim lt [ae, be]])
        | "!=", _, some eq => some (.prim .boolNot [.prim eq [ae, be]])
        | _, _, _ => none
      match derived with
      | some e => return (e, .bool)
      | none => throw s!"operator {op} is not defined at {ta}"
  | _ => throw s!"operator {op} takes one or two operands"

partial def elabForm (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (h : Sx) (args : List Sx) :
    M (Expr × Ty) := do
  match h with
  | .atom "lam" =>
    match args with
    | [.list ps, body] => elabLam reg f ctx exp ps body
    | _ => throw "(lam (params) body)"
  | .atom "let" =>
    match args with
    | [.atom x, v, body] => elabLet reg f ctx exp x v body
    | [.list bs, body] =>
      match bs with
      | [] => elabE reg f ctx exp body
      | .list [.atom x, v] :: more =>
        elabLet reg f ctx exp x v (.list [.atom "let", .list more, body])
      | _ => throw "(let ((x e) ...) body)"
    | _ => throw "(let x e body)"
  | .atom "if" =>
    match args with
    | [c, t, e] => do
      let (ce, _) ← elabE reg f ctx (some .bool) c
      let (te, tt) ← elabE reg f ctx exp t
      let (ee, et) ← elabE reg f ctx (some tt) e
      unify 64 tt et
      pure (.ite ce te ee, tt)
    | _ => throw "(if c a b)"
  | .atom "and" =>
    match args with
    | [a, b] => do
      let (ae, _) ← elabE reg f ctx (some .bool) a
      let (be, _) ← elabE reg f ctx (some .bool) b
      pure (.ite ae be (.lit (.bool false)), .bool)
    | _ => throw "(and a b)"
  | .atom "or" =>
    match args with
    | [a, b] => do
      let (ae, _) ← elabE reg f ctx (some .bool) a
      let (be, _) ← elabE reg f ctx (some .bool) b
      pure (.ite ae (.lit (.bool true)) be, .bool)
    | _ => throw "(or a b)"
  | .atom "not" =>
    match args with
    | [a] => do
      let (ae, _) ← elabE reg f ctx (some .bool) a
      pure (.prim .boolNot [ae], .bool)
    | _ => throw "(not a)"
  | .atom "the" =>
    match args with
    | [tsx, e] => do
      let t ← tyOf reg tsx
      let (ee, et) ← elabE reg f ctx (some t) e
      unify 64 t et
      pure (ee, t)
    | _ => throw "(the T e)"
  | .atom "fail" | .atom "panic" =>
    match args with
    | [.str m] => do
      let t ← match exp with
        | some t => pure t
        | none => fresh
      pure (.fail t m, t)
    | _ => throw "(fail \"message\")"
  | .atom "case" =>
    match args with
    | scrut :: alts => elabCase reg f ctx exp scrut alts
    | _ => throw "(case e alts...)"
  | .atom "perform" =>
    match args with
    | [.str op, a] =>
      match Noema.Authority.hostEffects.lookup op with
      | some sig => do
        let (ae, aty) ← elabE reg f ctx (some sig.arg) a
        unify 64 sig.arg aty
        pure (.perform op ae, sig.res)
      | none => throw s!"perform: {op} is not a host operation"
    | _ => throw "(perform \"host.op\" arg)"
  | .atom "char" =>
    match args with
    | [.atom n] =>
      match parseNat? n with
      | some v =>
        if h : v.isValidChar then pure (.lit (.char (Char.ofNatAux v h)), .char)
        else throw "char: not a scalar value"
      | none => throw "(char N)"
    | _ => throw "(char N)"
  | .atom "bits" =>
    match args with
    | [.atom w, .atom n] =>
      match floatWidth? w, parseNat? n with
      | some fw, some v => pure (.lit (fw.lit v), fw.ty)
      | _, _ => throw "(bits f64 0x...)"
    | _ => throw "(bits f64 0x...)"
  | .atom "inst" =>
    match args with
    | nameSx :: .list tsx :: rest => do
      let key := match nameSx with | .str p => "@" ++ p | .atom a => a | _ => ""
      let some d := reg.defs.get? key | throw s!"inst: unknown definition {nameSx.fmt}"
      let ts ← tsx.mapM (tyOf reg)
      if ts.length != d.params then throw s!"inst: {nameSx.fmt} takes {d.params} type arguments"
      let ty := d.ty.subst ts
      elabApp reg f ctx exp (.ref d.id ts) ty rest
    | _ => throw "(inst NAME (T..) args..)"
  | .atom "app" =>
    match args with
    | fx :: rest => do
      let (fe, ft) ← elabE reg f ctx none fx
      elabApp reg f ctx exp fe ft rest
    | _ => throw "(app f args..)"
  | .atom name =>
    if overloaded.contains name then elabOverloaded reg f ctx name args
    else
    match lookupCtx name ctx 0 with
    | some (i, t) => elabApp reg f ctx exp (.var i) t args
    | none =>
    match reg.ctors.get? name with
    | some (ti, k) => elabCtor reg f ctx exp ti k args
    | none =>
    match reg.defs.get? name with
    | some d => do
      let (metas, ty) ← d.inst
      elabApp reg f ctx exp (.ref d.id metas) ty args
    | none =>
      if name.startsWith "arr." || (primOf name).isSome then elabPrim reg f ctx exp name args
      else throw s!"unknown function '{name}'"
  | .str p =>
    match reg.defs.get? ("@" ++ p) with
    | some d => do
      let (metas, ty) ← d.inst
      elabApp reg f ctx exp (.ref d.id metas) ty args
    | none => throw s!"unknown item \"{p}\""
  | other => do
    let (fe, ft) ← elabE reg f ctx none other
    elabApp reg f ctx exp fe ft args

partial def elabLet (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (x : String) (v body : Sx) :
    M (Expr × Ty) := do
  let (ve, vt) ← elabE reg f ctx none v
  let (be, bt) ← elabE reg f ((x, vt) :: ctx) exp body
  pure (.letE ve be, bt)

partial def elabLam (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (ps : List Sx) (body : Sx) :
    M (Expr × Ty) := do
  match ps with
  | [] => elabE reg f ctx exp body
  | p :: more => do
    let (x, ann) ← match p with
      | .atom x => pure (x, (none : Option Ty))
      | .list [.atom x, tsx] => do pure (x, some (← tyOf reg tsx))
      | _ => throw "lambda parameter: x or (x T)"
    let exp' : Option Ty ← match exp with
      | some t => do pure (some (← zonk t))
      | none => pure none
    let (expDom, expCod) : Option Ty × Option Ty := match exp' with
      | some (.arrow a _ b) => (some a, some b)
      | _ => (none, none)
    let dom ← match ann, expDom with
      | some t, some e => do unify 64 e t; pure t
      | some t, none => pure t
      | none, some e => pure e
      | none, none => throw s!"lambda parameter {x}: its type is not known here; write ({x} T)"
    -- the latent effects of the expected arrow (an innermost arrow of a `->e` type) annotate the function
    let effs : List EffId := match exp' with
      | some (.arrow _ e _) => e
      | _ => []
    let (be, bt) ← elabLam reg f ((x, dom) :: ("$self", .unit) :: ctx) expCod more body
    pure (.fn dom effs bt be, .arrow dom effs bt)

partial def elabCase (reg : Reg) (f : Nat) (ctx : Ctx) (exp : Option Ty) (scrut : Sx) (alts : List Sx) :
    M (Expr × Ty) := do
  let (se, st) ← elabE reg f ctx none scrut
  let st ← zonk st
  let .adt tid targs := st | throw s!"case: the scrutinee has type {st}, not a data type"
  let some ti := reg.typeIds.get? tid | throw s!"case: unknown type {tid}"
  let ctors := ti.decl.ctors
  let mut byCtor : Array (Option (List String × Sx)) := Array.replicate ctors.length none
  let mut dflt : Option Sx := none
  for a in alts do
    match a with
    | .list [.atom "_", body] => dflt := some body
    | .list [.atom c, .list vs, body] =>
      let some k := ti.ctorNames.findIdx? (· == c) | throw s!"case: {c} is not a constructor of {tid}"
      byCtor := byCtor.set! k (some (vs.filterMap Sx.atomName?, body))
    | .list [.atom c, body] =>
      let some k := ti.ctorNames.findIdx? (· == c) | throw s!"case: {c} is not a constructor of {tid}"
      byCtor := byCtor.set! k (some ([], body))
    | _ => throw s!"case: bad alternative {a.fmt}"
  let mut resTy : Option Ty := exp
  let mut outs : List Expr := []
  let mut k := 0
  for c in ctors do
    let ftys := c.fields.map (·.subst targs)
    let (names, body) ← match byCtor[k]?.getD none, dflt with
      | some (ns, b), _ => pure (ns, b)
      | none, some b => pure ((ftys.map fun _ => "_"), b)
      | none, none => throw s!"case: no alternative for {c.name}"
    let names := if names.length == ftys.length then names
      else if names.isEmpty then ftys.map fun _ => "_"
      else names
    if names.length != ftys.length then throw s!"case: {c.name} has {ftys.length} fields"
    let ctx' := (names.zip ftys).reverse ++ ctx
    let (be, bt) ← elabE reg f ctx' resTy body
    match resTy with
    | some r => unify 64 r bt
    | none => resTy := some bt
    outs := outs ++ [be]
    k := k + 1
  let some r := resTy | throw "case: no alternatives"
  pure (.case se outs, r)
end

end RustStd

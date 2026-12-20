import Noema.Build.Named
import Noema.Ingest.StrBytes
import Noema.Graph.Object
/-!
# Language-neutral ingestion IR and its translation to kernel objects

A *frontend* (for example the Lean frontend in `NoemaShell.Ingest`) reads definitions from some
other language and produces an `Ingested` value: a list of `IngestDecl`s (types with
constructors, functions with parameter types and a result type) plus a list of `Unsupported`
items (a constant name, the head of the offending sub-term, a reason).  Nothing is approximated
silently: whatever a frontend cannot express is reported, and `Ingested.close` removes every
declaration that (transitively) refers to something missing or unsupported, reporting it too.

`translate` is the only place that decides what the IR *means* in the kernel:

* `nat` and `int` both become kernel `int`.  Natural-number semantics are made explicit by the
  primitives (`Nat.sub a b` is `if a ≤ b then 0 else a - b`).
* Division and modulus never fail, as in Lean (the kernel's `Prim.intDiv`/`intMod` fail on a
  zero divisor): `x / 0 = 0` and `x % 0 = x`, for `Nat` and for `Int`.  `Int` `/` and `%` are
  Lean's `Int.ediv`/`Int.emod` (E-rounding; `Init/Data/Int/DivMod/Basic.lean`: "The `Div Int`
  and `Mod Int` instances use `Int.ediv` and `Int.emod`"), the same operations the kernel
  evaluates with `/` and `%` on `Int`, so for a non-zero divisor they are the kernel primitives.
* `Bool.and`/`Bool.or` are lazy (`if a then b else false`), like Lean's `&&`/`||`
  (`@[macro_inline]`); `ite` is the kernel `ite`.
* Multi-argument functions are curried; a function becomes a `defn` object whose body is the
  curried `fn` chain, recursion is `ref` by global name, type parameters are kernel type
  parameters.  Object ids are `<prefix>.<name>` for types and functions alike.
* Names become de Bruijn indices through `NExpr.toDB`; an unbound name is a diagnostic.
* `array τ` is the kernel's `array τ` (WG-6253), and the array operations (`IngestTerm.arr`, see
  `arrOps`) are the kernel's array primitives.  Where the source operation is total and the
  primitive fails out of bounds, the translation guards it with the bound, as the source does:
  `getD a i d` is `if i < size a then a[i] else d`, `get? a i` gives `Option.some a[i]` or
  `Option.none` (the ingested `Option` type), `set! a i v` leaves `a` unchanged out of bounds.
  `ofList l` is a recursive loop over the ingested `List` that pushes onto an empty array, and
  `toList a` a recursive loop over the indices that conses the elements from the last back to the first.
  Lean's `Array` is a structure over a `List`; its constructor `Array.mk`, its projection `Array.toList`
  and a `match` on it are these two operations, never an ingested `Array` type (WG-6406).  The
  array is always the last value a primitive receives from its binders, so an unshared array is
  updated in place by the runtime.

Binder names starting with `$` are reserved for the translator (they hold intermediate values
of lowered primitives and self references); frontends must not produce them.
-/
namespace Noema.Ingest

/-! ## The IR -/

/-- Types of the IR.  `nat` and `int` are distinguished so that primitives know which
arithmetic they mean; both are the kernel's `int`. -/
inductive IngestTy where
  | nat
  | int
  | bool
  | str
  | unit
  | tvar (name : String)
  | fn (dom cod : IngestTy)
  | adt (name : String) (args : List IngestTy)
  /-- Arrays of the element type (WG-6253). -/
  | array (elem : IngestTy)
  /-- `UInt8` (the element type of byte buffers, WG-6260). -/
  | u8
  /-- `UInt16`, `UInt32`, `UInt64`: the kernel's fixed-width unsigned types (WG-6416). -/
  | u16
  | u32
  | u64
  /-- `ByteArray`, a byte buffer (WG-6260). -/
  | bytes
  /-- Unicode scalar value, represented directly by the Noema machine. -/
  | char
  deriving Inhabited

mutual
def IngestTy.fmt : IngestTy → String
  | .nat => "Nat" | .int => "Int" | .bool => "Bool" | .str => "String" | .unit => "Unit"
  | .u8 => "UInt8" | .u16 => "UInt16" | .u32 => "UInt32" | .u64 => "UInt64" | .bytes => "ByteArray"
  | .char => "Char"
  | .tvar x => "'" ++ x
  | .fn a b => "(" ++ a.fmt ++ " -> " ++ b.fmt ++ ")"
  | .adt n args => n ++ "[" ++ IngestTy.fmtList args ++ "]"
  | .array t => "Array[" ++ t.fmt ++ "]"
def IngestTy.fmtList : List IngestTy → String
  | [] => ""
  | [t] => t.fmt
  | t :: ts => t.fmt ++ ", " ++ IngestTy.fmtList ts
end

instance : ToString IngestTy := ⟨IngestTy.fmt⟩

mutual
/-- Terms of the IR. -/
inductive IngestTerm where
  | var (x : String)
  | natLit (n : Nat)
  | intLit (n : Int)
  | boolLit (b : Bool)
  | strLit (s : String)
  | charLit (c : Char)
  | unitLit
  /-- Application of a known primitive by name (see `trPrim` for the list). -/
  | prim (name : String) (args : List IngestTerm)
  /-- Local (non-recursive) function. -/
  | lam (x : String) (dom cod : IngestTy) (body : IngestTerm)
  /-- Application of a local value (variable, lambda, partial application) to arguments. -/
  | app (f : IngestTerm) (args : List IngestTerm)
  | letE (x : String) (v body : IngestTerm)
  /-- Reference to a global function/constant by name, with type arguments, applied to
  arguments.  Recursion is a `call` of the function being defined. -/
  | call (name : String) (targs : List IngestTy) (args : List IngestTerm)
  /-- Constructor application. -/
  | con (ty : String) (targs : List IngestTy) (ctor : String) (args : List IngestTerm)
  /-- Case analysis on a value of the named algebraic type; alternatives name the fields. -/
  | matchE (ty : String) (scrut : IngestTerm) (alts : List IngestAlt)
  | ite (c t e : IngestTerm)
  /-- An array operation (one of `arrOps`) at element type `elem`. -/
  | arr (op : String) (elem : IngestTy) (args : List IngestTerm)
inductive IngestAlt where
  | mk (ctor : String) (fields : List String) (body : IngestTerm)
end

def IngestAlt.ctor : IngestAlt → String | .mk c _ _ => c
def IngestAlt.fields : IngestAlt → List String | .mk _ fs _ => fs

structure IngestCtor where
  name : String
  fields : List IngestTy
  deriving Inhabited

inductive IngestDecl where
  /-- An algebraic type with type parameters. -/
  | type (name : String) (tparams : List String) (ctors : List IngestCtor)
  /-- A function (or constant, when there are no parameters). -/
  | func (name : String) (tparams : List String) (params : List (String × IngestTy))
      (result : IngestTy) (body : IngestTerm)
  deriving Inhabited

def IngestDecl.name : IngestDecl → String
  | .type n _ _ => n
  | .func n _ _ _ _ => n

/-- Something a frontend (or the closure pass) could not ingest. -/
structure Unsupported where
  /-- The constant that could not be ingested. -/
  name : String
  /-- The head of the offending sub-term (a constant name, or a syntactic form). -/
  head : String
  reason : String
  deriving Inhabited

/-- What a frontend produces. -/
structure Ingested where
  decls : List IngestDecl
  unsupported : List Unsupported
  deriving Inhabited

/-- A frontend is anything that turns requested names into an `Ingested` value. -/
abbrev Frontend (m : Type → Type) := List String → m Ingested

/-- A translation diagnostic: the declaration and what is wrong with it. -/
structure Diag where
  decl : String
  msg : String
  deriving Inhabited

/-! ## Names referenced by declarations -/

mutual
def IngestTy.refs : IngestTy → List String
  | .adt n args => n :: IngestTy.refsList args
  | .fn a b => a.refs ++ b.refs
  | .array t => t.refs
  | _ => []
def IngestTy.refsList : List IngestTy → List String
  | [] => []
  | t :: ts => t.refs ++ IngestTy.refsList ts
end

/-- The array operations and their arities: `size a`, `push a x`, `get a i` (in bounds, proof
erased), `getD a i d`, `get? a i`, `set a i v` (in bounds, proof erased), `set! a i v`,
`replicate n v`, `ofList l`, `toList a`, `empty`. -/
def arrOps : List (String × Nat) :=
  [("size", 1), ("push", 2), ("get", 2), ("getD", 3), ("get?", 2), ("set", 3), ("set!", 3),
   ("replicate", 2), ("ofList", 1), ("toList", 1), ("empty", 0)]

/-- Types an array operation's translation uses besides its element type. -/
def arrOpRefs : String → List String
  | "get?" => ["Option"]
  | "ofList" | "toList" => ["List"]
  | _ => []

mutual
/-- Global names (types and functions) a term mentions. -/
def IngestTerm.refs : IngestTerm → List String
  | .var _ | .natLit _ | .intLit _ | .boolLit _ | .strLit _ | .charLit _ | .unitLit => []
  | .prim _ args => IngestTerm.refsList args
  | .lam _ d c b => d.refs ++ (c.refs ++ b.refs)
  | .app f args => f.refs ++ IngestTerm.refsList args
  | .letE _ v b => v.refs ++ b.refs
  | .call n ts args => n :: (IngestTy.refsList ts ++ IngestTerm.refsList args)
  | .con t ts _ args => t :: (IngestTy.refsList ts ++ IngestTerm.refsList args)
  | .matchE t s alts => t :: (s.refs ++ IngestTerm.refsAlts alts)
  | .ite c t e => c.refs ++ (t.refs ++ e.refs)
  | .arr op t args => arrOpRefs op ++ t.refs ++ IngestTerm.refsList args
def IngestTerm.refsList : List IngestTerm → List String
  | [] => []
  | t :: ts => t.refs ++ IngestTerm.refsList ts
def IngestTerm.refsAlts : List IngestAlt → List String
  | [] => []
  | .mk _ _ b :: as => b.refs ++ IngestTerm.refsAlts as
end

def IngestDecl.refs : IngestDecl → List String
  | .type _ _ cs => cs.flatMap fun c => IngestTy.refsList c.fields
  | .func _ _ ps r b => IngestTy.refsList (ps.map (·.2)) ++ r.refs ++ b.refs

/-! ## Closure: drop what refers to something missing -/

/-- Remove declarations that refer to a name no remaining declaration defines, reporting each as
unsupported; repeat until stable.  Fuel is the number of declarations (each round removes at
least one or stops). -/
def closeAux (self : String → Bool) : Nat → List IngestDecl → List Unsupported →
    List IngestDecl × List Unsupported
  | 0, ds, us => (ds, us)
  | fuel + 1, ds, us =>
    let defined := ds.map (·.name)
    let bad := ds.filterMap fun d =>
      match d.refs.find? fun r => !(defined.contains r) && !self r with
      | some r => some (d.name, r)
      | none => none
    if bad.isEmpty then (ds, us)
    else
      let ds' := ds.filter fun d => !(bad.any (·.1 == d.name))
      let us' := us ++ bad.map fun (n, r) =>
        { name := n, head := r, reason := s!"refers to unsupported or missing declaration {r}" }
      closeAux self fuel ds' us'

/-- Close an ingestion result under references. -/
def Ingested.close (i : Ingested) : Ingested :=
  let (ds, us) := closeAux (fun _ => false) (i.decls.length + 1) i.decls i.unsupported
  { decls := ds, unsupported := us }

/-- Names reachable from `roots` through declaration references. -/
def reachAux (ds : List IngestDecl) : Nat → List String → List String
  | 0, ks => ks
  | fuel + 1, ks =>
    let ks' := ds.foldl (fun acc d =>
      if acc.contains d.name then d.refs.foldl (fun a r => if a.contains r then a else a ++ [r]) acc
      else acc) ks
    if ks'.length == ks.length then ks else reachAux ds fuel ks'

/-- Keep only the declarations reachable from `roots` (side discoveries of a frontend that
nothing requested depends on are dropped). -/
def Ingested.pruneTo (i : Ingested) (roots : List String) : Ingested :=
  let keep := reachAux i.decls (i.decls.length + 1) roots
  { i with decls := i.decls.filter fun d => keep.contains d.name }

/-- The chain of unsupported items starting at `name`: each "refers to" entry leads to the
declaration it refers to; the last entry is a root cause. -/
def unsupportedChain (us : List Unsupported) : Nat → String → List Unsupported
  | 0, _ => []
  | fuel + 1, n =>
    match us.find? (·.name == n) with
    | none => []
    | some u =>
      if u.reason.startsWith "refers to" then u :: unsupportedChain us fuel u.head else [u]

/-! ## Translation to kernel objects -/

/-- What the translator knows about the declarations being translated. -/
structure Sig where
  /-- type name ↦ (arity, constructor names in order) -/
  types : List (String × Nat × List String)
  /-- function name ↦ number of type parameters -/
  funcs : List (String × Nat)

def Sig.ofDecls (ds : List IngestDecl) : Sig where
  types := ds.filterMap fun
    | .type n tps cs => some (n, tps.length, cs.map (·.name))
    | _ => none
  funcs := ds.filterMap fun
    | .func n tps _ _ _ => some (n, tps.length)
    | _ => none

def objId (pre name : String) : ObjId := pre ++ "." ++ name

mutual
/-- Kernel type of an IR type; `tps` are the type parameters in scope. -/
def IngestTy.toTy (pre : String) (sg : Sig) (tps : List String) : IngestTy → Except String Ty
  | .nat | .int => .ok .int
  | .bool => .ok .bool
  | .str => .ok .str
  | .char => .ok .char
  | .unit => .ok .unit
  | .u8 => .ok .u8
  | .u16 => .ok .u16
  | .u32 => .ok .u32
  | .u64 => .ok .u64
  | .bytes => .ok .bytes
  | .tvar x => match lookupIdx x tps 0 with
    | some i => .ok (.tvar i)
    | none => .error s!"unbound type variable '{x}'"
  | .fn a b => do .ok (.arrow (← a.toTy pre sg tps) [] (← b.toTy pre sg tps))
  | .array t => do .ok (.array (← t.toTy pre sg tps))
  | .adt n args =>
    match sg.types.find? (·.1 == n) with
    | none => .error s!"unknown type '{n}'"
    | some (_, k, _) =>
      if args.length = k then do .ok (.adt (objId pre n) (← IngestTy.toTyList pre sg tps args))
      else .error s!"type '{n}' expects {k} arguments, got {args.length}"
def IngestTy.toTyList (pre : String) (sg : Sig) (tps : List String) : List IngestTy → Except String (List Ty)
  | [] => .ok []
  | t :: ts => do .ok ((← t.toTy pre sg tps) :: (← IngestTy.toTyList pre sg tps ts))
end

/-- `let $t := v; k $t`, to use a value more than once. -/
def withTmp (t : String) (v : NExpr) (k : NExpr) : NExpr := .letE t v k

def natMax0 : NExpr := N.int 0

/-! ### The fixed-width unsigned types (WG-6416)

`UInt8`, `UInt16`, `UInt32` and `UInt64` are the kernel's `u8` .. `u64`.  Lean's operations on them are total, the
kernel's are not, so the translation states the difference exactly (as it does for `Nat`):

* `ofNat n` is `n % 2^bits` (the kernel's `iOfInt` fails outside the range); `toNat` is the unsigned value;
* `+ - *` and `land lor xor complement` wrap in both;
* `x / 0 = 0` and `x % 0 = x` (the kernel's `div` and `rem` fail on a zero divisor);
* `x <<< y` and `x >>> y` shift by `y % bits` (the kernel fails on an amount of `bits` or more);
* comparisons are the unsigned order; conversions between widths truncate or zero-extend. -/

def uintWidth : String → Option IntWidth
  | "UInt8" => some .u8 | "UInt16" => some .u16 | "UInt32" => some .u32 | "UInt64" => some .u64
  | _ => none

/-- `UInt64.add` is the width `u64` and the operation `add`. -/
def uintSplit (n : String) : Option (IntWidth × String) :=
  match n.splitOn "." with
  | [t, op] => (uintWidth t).map fun w => (w, op)
  | _ => none

def uintOps : List String :=
  ["ofNat", "toNat", "add", "sub", "mul", "div", "mod", "land", "lor", "xor", "shiftLeft", "shiftRight", "complement",
   "lt", "le", "eq", "toUInt8", "toUInt16", "toUInt32", "toUInt64"]

/-- The number of arguments of a fixed-width operation. -/
def uintArity (op : String) : Nat :=
  if op = "ofNat" || op = "toNat" || op = "complement" || op.startsWith "toUInt" then 1 else 2

def trUIntPrim (w : IntWidth) (op : String) (args : List NExpr) : Except String NExpr :=
  let zero : NExpr := .lit (w.lit 0)
  let lowBits : NExpr := .lit (w.lit (w.bits - 1))
  match op, args with
  | "ofNat", [a] => .ok (.prim (.iOfInt w) [.prim .intMod [a, N.int (2 ^ w.bits)]])
  | "toNat", [a] => .ok (.prim (.iToInt w) [a])
  | "add", [a, b] => .ok (.prim (.iBin .add w) [a, b])
  | "sub", [a, b] => .ok (.prim (.iBin .sub w) [a, b])
  | "mul", [a, b] => .ok (.prim (.iBin .mul w) [a, b])
  | "land", [a, b] => .ok (.prim (.iBin .and w) [a, b])
  | "lor", [a, b] => .ok (.prim (.iBin .or w) [a, b])
  | "xor", [a, b] => .ok (.prim (.iBin .xor w) [a, b])
  | "complement", [a] => .ok (.prim (.iUn .not w) [a])
  | "div", [a, b] =>
    .ok (.letE "$a" a (.letE "$b" b (.ite (.prim (.iCmp .eq w) [N.v "$b", zero]) zero
      (.prim (.iBin .div w) [N.v "$a", N.v "$b"]))))
  | "mod", [a, b] =>
    .ok (.letE "$a" a (.letE "$b" b (.ite (.prim (.iCmp .eq w) [N.v "$b", zero]) (N.v "$a")
      (.prim (.iBin .rem w) [N.v "$a", N.v "$b"]))))
  | "shiftLeft", [a, b] => .ok (.prim (.iBin .shl w) [a, .prim (.iBin .and w) [b, lowBits]])
  | "shiftRight", [a, b] => .ok (.prim (.iBin .shr w) [a, .prim (.iBin .and w) [b, lowBits]])
  | "lt", [a, b] => .ok (.prim (.iCmp .lt w) [a, b])
  | "le", [a, b] => .ok (.prim (.iCmp .le w) [a, b])
  | "eq", [a, b] => .ok (.prim (.iCmp .eq w) [a, b])
  | o, [a] =>
    match (if o.startsWith "toUInt" then uintWidth ("UInt" ++ (o.drop 6).toString) else none) with
    | some d => .ok (.prim (.iConv w d) [a])
    | none => .error s!"unknown fixed-width operation '{o}'"
  | o, as => .error s!"unknown fixed-width operation '{o}' with {as.length} arguments"

/-- Meaning of primitives.  Arguments are already translated. -/
def trPrim (name : String) (args : List NExpr) : Except String NExpr :=
  match name, args with
  | "Nat.add", [a, b] | "Int.add", [a, b] => .ok (N.add a b)
  | "Nat.mul", [a, b] | "Int.mul", [a, b] => .ok (N.mul a b)
  | "Int.sub", [a, b] => .ok (N.sub a b)
  | "Int.neg", [a] => .ok (.prim .intNeg [a])
  | "Nat.succ", [a] => .ok (N.add a (N.int 1))
  | "Nat.sub", [a, b] =>
    -- natural-number subtraction truncates at 0
    .ok (.letE "$a" a (.letE "$b" b (.ite (N.le (N.v "$a") (N.v "$b")) (N.int 0) (N.sub (N.v "$a") (N.v "$b")))))
  | "Nat.pred", [a] =>
    .ok (.letE "$a" a (.ite (N.le (N.v "$a") (N.int 0)) (N.int 0) (N.sub (N.v "$a") (N.int 1))))
  | "Nat.div", [a, b] | "Int.div", [a, b] =>
    -- Lean: x / 0 = 0 (the kernel primitive fails on a zero divisor)
    .ok (.letE "$a" a (.letE "$b" b (.ite (N.eq (N.v "$b") (N.int 0)) (N.int 0)
      (.prim .intDiv [N.v "$a", N.v "$b"]))))
  | "Nat.mod", [a, b] | "Int.mod", [a, b] =>
    -- Lean: x % 0 = x
    .ok (.letE "$a" a (.letE "$b" b (.ite (N.eq (N.v "$b") (N.int 0)) (N.v "$a")
      (.prim .intMod [N.v "$a", N.v "$b"]))))
  | "Nat.lt", [a, b] | "Int.lt", [a, b] => .ok (N.lt a b)
  | "Nat.le", [a, b] | "Int.le", [a, b] => .ok (N.le a b)
  | "Nat.eq", [a, b] | "Int.eq", [a, b] => .ok (N.eq a b)
  | "Int.ofNat", [a] => .ok a
  | "Int.negSucc", [a] => .ok (N.sub (.prim .intNeg [a]) (N.int 1))
  | "Int.toNat", [a] =>
    .ok (.letE "$a" a (.ite (N.lt (N.v "$a") (N.int 0)) (N.int 0) (N.v "$a")))
  | "Int.natAbs", [a] =>
    .ok (.letE "$a" a (.ite (N.lt (N.v "$a") (N.int 0)) (.prim .intNeg [N.v "$a"]) (N.v "$a")))
  | "Bool.not", [a] => .ok (.prim .boolNot [a])
  | "Bool.and", [a, b] => .ok (.ite a b (N.bool false))
  | "Bool.or", [a, b] => .ok (.ite a (N.bool true) b)
  | "Bool.eq", [a, b] => .ok (.prim .boolEq [a, b])
  | "Char.eq", [a, b] => .ok (.prim (.charCmp .eq) [a, b])
  | "Char.lt", [a, b] => .ok (.prim (.charCmp .lt) [a, b])
  | "Char.le", [a, b] => .ok (.prim (.charCmp .le) [a, b])
  | "Char.val", [a] => .ok (.prim .charToU32 [a])
  | "Char.toNat", [a] => .ok (.prim (.iToInt .u32) [.prim .charToU32 [a]])
  | "Char.ofNat", [a] =>
    -- Lean returns NUL for invalid code points. Validate the unbounded
    -- input first so truncation can never turn an invalid value into a scalar.
    let n := N.v "$code"
    let valid := NExpr.prim .boolAnd [N.le (N.int 0) n,
      .prim .boolOr [N.lt n (N.int 0xd800), .prim .boolAnd [N.lt (N.int 0xdfff) n, N.lt n (N.int 0x110000)]]]
    .ok (.letE "$code" a (.ite valid (.prim .charOfU32 [.prim (.iOfInt .u32) [n]])
      (.lit (.char (Char.ofNat 0)))))
  | "String.append", [a, b] => .ok (.prim .strAppend [a, b])
  | "String.lt", [a, b] => .ok (.prim .strLt [a, b])
  | "String.byteLen", [a] => .ok (.prim .strByteLen [a])
  | "String.byteAt", [a, b] => .ok (.prim .strByteAt [a, b])
  | "String.slice", [a, b, c] => .ok (.prim .strSlice [a, b, c])
  | "String.ofBytes", [a] => .ok (.prim .strOfBytes [a])
  | "Bytes.zeros", [n] => .ok (.prim .bytesMake [n, .lit (.u8 0)])
  | "Bytes.len", [b] => .ok (.prim .bytesLen [b])
  | "Bytes.set", [b, i, x] => .ok (.prim (.bytesSet (.int .u8)) [b, i, x])
  | "Lean.strByteAt", [a,b] => .ok ([a,b].foldl NExpr.app (.ref (StrBytes.helperId "strByteAt") []))
  | "Lean.strSlice", [a,b,c] => .ok ([a,b,c].foldl NExpr.app (.ref (StrBytes.helperId "strSlice") []))
  | "Lean.strOfBytes", [a] => .ok (.app (.ref (StrBytes.helperId "strOfBytes") []) a)
  | "Lean.bytesZeros", [n] => .ok (.app (.ref (StrBytes.helperId "bytesZeros") []) n)
  | "Lean.bytesSet", [b,i,x] => .ok ([b,i,x].foldl NExpr.app (.ref (StrBytes.helperId "bytesSet") []))
  | "String.length", [a] => .ok (.prim .strLen [a])
  | "String.eq", [a, b] => .ok (.prim .strEq [a, b])
  | "Nat.repr", [a] | "Int.repr", [a] => .ok (.prim .strOfInt [a])
  | n, as =>
    match uintSplit n with
    | some (w, op) => trUIntPrim w op as
    | none => .error s!"unknown primitive '{n}' with {as.length} arguments"

/-- Names of the primitives, for documentation and for frontends. -/
def primNames : List String :=
  ["Nat.add", "Nat.mul", "Nat.sub", "Nat.pred", "Nat.succ", "Nat.div", "Nat.mod", "Nat.lt", "Nat.le",
   "Nat.eq", "Nat.repr", "Int.add", "Int.sub", "Int.mul", "Int.neg", "Int.div", "Int.mod", "Int.lt",
   "Int.le", "Int.eq", "Int.ofNat", "Int.negSucc", "Int.toNat", "Int.natAbs", "Int.repr", "Bool.not",
   "Char.eq", "Char.lt", "Char.le", "Char.val", "Char.toNat", "Char.ofNat",
   "Bool.and", "Bool.or", "Bool.eq", "String.append", "String.length", "String.eq", "String.lt",
   "String.byteLen", "String.byteAt", "String.slice", "String.ofBytes", "Bytes.zeros",
   "Bytes.len", "Bytes.set", "Lean.strByteAt", "Lean.strSlice", "Lean.strOfBytes", "Lean.bytesZeros", "Lean.bytesSet"] ++
  (["UInt8", "UInt16", "UInt32", "UInt64"].flatMap fun t => uintOps.map fun o => t ++ "." ++ o)

/-- Order alternatives by the declared constructor order; every constructor needs exactly one. -/
def orderAlts (ctors : List String) (alts : List (String × List String × NExpr)) :
    Except String (List (List String × NExpr)) := do
  if alts.length ≠ ctors.length then
    throw s!"match has {alts.length} alternatives for {ctors.length} constructors"
  ctors.mapM fun c =>
    match alts.find? (·.1 == c) with
    | some (_, fs, b) => .ok (fs, b)
    | none => .error s!"match has no alternative for constructor '{c}'"

def ctorIndex (ctors : List String) (c : String) : Option Nat :=
  (ctors.findIdx? (· == c))

/-- Constructor index of `ctor` in the ingested type `ty`, with the type's object id. -/
def ctorOf (pre : String) (sg : Sig) (ty ctor : String) : Except String (ObjId × Nat) :=
  match sg.types.find? (·.1 == ty) with
  | none => .error s!"array operation needs the type '{ty}', which was not ingested"
  | some (_, _, cs) =>
    match ctorIndex cs ctor with
    | some i => .ok (objId pre ty, i)
    | none => .error s!"type '{ty}' has no constructor '{ctor}'"

/-- Meaning of the array operations (`arrOps`) at kernel element type `t`. -/
def trArr (pre : String) (sg : Sig) (t : Ty) (op : String) (args : List NExpr) : Except String NExpr :=
  let inBounds := N.lt (N.v "$i") (.prim (.arrLen t) [N.v "$a"])
  match op, args with
  | "size", [a] => .ok (.prim (.arrLen t) [a])
  | "push", [a, x] => .ok (.prim (.arrPush t) [a, x])
  | "get", [a, i] => .ok (.prim (.arrGet t) [a, i])
  | "set", [a, i, v] => .ok (.prim (.arrSet t) [a, i, v])
  | "replicate", [n, v] => .ok (.prim (.arrMake t) [n, v])
  | "empty", [] => .ok (.prim (.arrEmpty t) [])
  | "getD", [a, i, d] =>
    .ok (.letE "$a" a (.letE "$i" i (.letE "$d" d
      (.ite inBounds (.prim (.arrGet t) [N.v "$a", N.v "$i"]) (N.v "$d")))))
  | "set!", [a, i, v] =>
    .ok (.letE "$a" a (.letE "$i" i (.letE "$v" v
      (.ite inBounds (.prim (.arrSet t) [N.v "$a", N.v "$i", N.v "$v"]) (N.v "$a")))))
  | "get?", [a, i] => do
    let (opt, kNone) ← ctorOf pre sg "Option" "Option.none"
    let (_, kSome) ← ctorOf pre sg "Option" "Option.some"
    .ok (.letE "$a" a (.letE "$i" i
      (.ite inBounds (.con opt [t] kSome [.prim (.arrGet t) [N.v "$a", N.v "$i"]]) (.con opt [t] kNone []))))
  | "ofList", [l] => do
    let (lst, kNil) ← ctorOf pre sg "List" "List.nil"
    let (_, kCons) ← ctorOf pre sg "List" "List.cons"
    let lt : Ty := .adt lst [t]
    let aty : Ty := .array t
    let step := N.app2 (N.v "$go") (N.v "$t") (.prim (.arrPush t) [N.v "$acc", N.v "$h"])
    let alts := if kNil = 0 ∧ kCons = 1 then [([], N.v "$acc"), (["$h", "$t"], step)]
      else [(["$h", "$t"], step), ([], N.v "$acc")]
    -- `go xs acc`: the list first, the array last (it is the argument the push consumes)
    let go := NExpr.fn "$go" "$xs" lt [] (.arrow aty [] aty)
      (.fn "$goAcc" "$acc" aty [] aty (.case (N.v "$xs") alts))
    .ok (N.app2 go l (.prim (.arrEmpty t) []))
  | "toList", [a] => do
    let (lst, kNil) ← ctorOf pre sg "List" "List.nil"
    let (_, kCons) ← ctorOf pre sg "List" "List.cons"
    let lt : Ty := .adt lst [t]
    -- `go i acc` builds the list from the last element back to index 0
    let nil := NExpr.con lst [t] kNil []
    let cell := NExpr.con lst [t] kCons [.prim (.arrGet t) [N.v "$a", N.sub (N.v "$i") (N.int 1)], N.v "$acc"]
    let step := N.app2 (N.v "$go") (N.sub (N.v "$i") (N.int 1)) cell
    let go := NExpr.fn "$go" "$i" .int [] (.arrow lt [] lt)
      (.fn "$goAcc" "$acc" lt [] lt (.ite (N.le (N.v "$i") (N.int 0)) (N.v "$acc") step))
    .ok (.letE "$a" a (N.app2 go (.prim (.arrLen t) [N.v "$a"]) nil))
  | o, as => .error s!"unknown array operation '{o}' with {as.length} arguments"

mutual
def IngestTerm.tr (pre : String) (sg : Sig) (tps : List String) : IngestTerm → Except String NExpr
  | .var x => .ok (.var x)
  | .natLit n => .ok (.lit (.int n))
  | .intLit n => .ok (.lit (.int n))
  | .boolLit b => .ok (.lit (.bool b))
  | .strLit s => .ok (.lit (.str s))
  | .charLit c => .ok (.lit (.char c))
  | .unitLit => .ok (.lit .unit)
  | .prim n args => do trPrim n (← IngestTerm.trList pre sg tps args)
  | .lam x dom cod b => do
    .ok (.fn "$self" x (← dom.toTy pre sg tps) [] (← cod.toTy pre sg tps) (← b.tr pre sg tps))
  | .app f args => do
    let f' ← f.tr pre sg tps
    let as ← IngestTerm.trList pre sg tps args
    .ok (as.foldl NExpr.app f')
  | .letE x v b => do .ok (.letE x (← v.tr pre sg tps) (← b.tr pre sg tps))
  | .call n ts args =>
    match sg.funcs.find? (·.1 == n) with
    | none => .error s!"call of unknown function '{n}'"
    | some (_, k) =>
      if ts.length = k then do
        let ts' ← IngestTy.toTyList pre sg tps ts
        let as ← IngestTerm.trList pre sg tps args
        .ok (as.foldl NExpr.app (.ref (objId pre n) ts'))
      else .error s!"function '{n}' expects {k} type arguments, got {ts.length}"
  | .con t ts c args =>
    match sg.types.find? (·.1 == t) with
    | none => .error s!"unknown type '{t}'"
    | some (_, k, cs) =>
      match ctorIndex cs c with
      | none => .error s!"type '{t}' has no constructor '{c}'"
      | some i =>
        if ts.length = k then do
          .ok (.con (objId pre t) (← IngestTy.toTyList pre sg tps ts) i (← IngestTerm.trList pre sg tps args))
        else .error s!"type '{t}' expects {k} type arguments, got {ts.length}"
  | .matchE t s alts =>
    match sg.types.find? (·.1 == t) with
    | none => .error s!"unknown type '{t}'"
    | some (_, _, cs) => do
      let s' ← s.tr pre sg tps
      let alts' ← IngestTerm.trAlts pre sg tps alts
      .ok (.case s' (← orderAlts cs alts'))
  | .ite c t e => do .ok (.ite (← c.tr pre sg tps) (← t.tr pre sg tps) (← e.tr pre sg tps))
  | .arr op t args => do trArr pre sg (← t.toTy pre sg tps) op (← IngestTerm.trList pre sg tps args)
def IngestTerm.trList (pre : String) (sg : Sig) (tps : List String) : List IngestTerm → Except String (List NExpr)
  | [] => .ok []
  | t :: ts => do .ok ((← t.tr pre sg tps) :: (← IngestTerm.trList pre sg tps ts))
def IngestTerm.trAlts (pre : String) (sg : Sig) (tps : List String) :
    List IngestAlt → Except String (List (String × List String × NExpr))
  | [] => .ok []
  | .mk c fs b :: rest => do
    .ok ((c, fs, ← b.tr pre sg tps) :: (← IngestTerm.trAlts pre sg tps rest))
end

/-- `p₁ -> p₂ -> ... -> r` as a kernel type. -/
def arrows : List Ty → Ty → Ty
  | [], r => r
  | p :: ps, r => .arrow p [] (arrows ps r)

/-- The curried `fn` chain for the parameters; the body sits under all of them. -/
def curryFn : List (String × Ty) → Ty → NExpr → NExpr
  | [], _, b => b
  | (x, t) :: ps, r, b => .fn "$self" x t [] (arrows (ps.map (·.2)) r) (curryFn ps r b)

/-- Translate one declaration. -/
def IngestDecl.toObject (pre : String) (sg : Sig) : IngestDecl → Except String (ObjId × SemObject)
  | .type n tps cs => do
    let cs' ← cs.mapM fun c => do
      .ok ({ name := c.name, fields := ← IngestTy.toTyList pre sg tps c.fields } : CtorDecl)
    .ok (objId pre n, .type { arity := tps.length, ctors := cs' })
  | .func n tps ps r b => do
    let pts ← ps.mapM fun (x, t) => do .ok (x, ← t.toTy pre sg tps)
    let r' ← r.toTy pre sg tps
    let body ← b.tr pre sg tps
    let nb ← NExpr.toDB [] (curryFn pts r' body)
    .ok (objId pre n, .defn { params := tps.length, ty := arrows (pts.map (·.2)) r', body := nb })

/-- Translate a list of declarations into kernel objects under the id prefix `pre`, sorted by id
(ready to be a `Snapshot`).  All diagnostics are collected. -/
def translate (pre : String) (ds : List IngestDecl) : Except (List Diag) (List (ObjId × SemObject)) :=
  let sg := Sig.ofDecls ds
  let rs := ds.map fun d => (d.name, d.toObject pre sg)
  let errs := rs.filterMap fun (n, r) => match r with
    | .error m => some ({ decl := n, msg := m } : Diag)
    | .ok _ => none
  if errs.isEmpty then
    let entries := rs.filterMap fun (_, r) => r.toOption
    .ok ((StrBytes.link entries ++ entries).foldl
      (fun acc (id, o) => Snapshot.insertSorted id o acc) [])
  else .error errs

end Noema.Ingest

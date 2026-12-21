import Noema.Lib.Regex.Dsl
import Noema.Graph.Object
/-!
# Builder for the standard library of the Noema language (WG-6706)

The standard library (`std.*` objects, `Noema.Stdlib`) is a set of ordinary kernel definitions and types: every
definition is a `Noema.Expr` that the reference machine runs and every target lowers like any other definition, so
nothing in it is a primitive and nothing in it needs a kernel change. It is written against the level-indexed
builder of `Noema.Regex.Dsl` (`B`), extended here with generic definitions (type parameters), typed primitive
shorthands and recursive local functions.
-/
namespace Noema.Stdlib

open Noema Noema.Regex.Dsl


/-! ## Types -/

def tv (i : Nat) : Ty := .tvar i

def arrowN : List Ty → Ty → Ty
  | [], c => c
  | t :: ts, c => .arrow t [] (arrowN ts c)

def fn2T (a b c : Ty) : Ty := .arrow a [] (.arrow b [] c)

def ordT : Ty := .adt "std.Ordering" []
def optT (a : Ty) : Ty := .adt "std.Option" [a]
def tupId (n : Nat) : String := s!"std.Tuple{n}"
def tup2T (a b : Ty) : Ty := .adt (tupId 2) [a, b]
def mapT (k v : Ty) : Ty := .adt "std.Map" [k, v]
def setT (k : Ty) : Ty := .adt "std.Set" [k]
def resultT (a e : Ty) : Ty := .adt "std.Result" [a, e]

/-- The comparator type of `t`: `t -> t -> std.Ordering`. -/
def cmpT (t : Ty) : Ty := fn2T t t ordT
/-- The equality type of `t`: `t -> t -> bool`. -/
def eqT (t : Ty) : Ty := fn2T t t .bool

/-! ## Definitions -/

/-- A definition with `params` type parameters, curried arguments `tys` and result `cod`. -/
def gdef (params : Nat) (tys : List Ty) (cod : Ty) (body : List B → B) : DefDecl :=
  { params, ty := arrowN tys cod, body := fnsB tys cod body }

/-- A definition that is not a function (a constant), with `params` type parameters. -/
def cdef (params : Nat) (ty : Ty) (body : B) : DefDecl := { params, ty, body := body.run }

def a1 (f : B → B) : List B → B := fun xs => match xs with | [a] => f a | _ => failB .unit "std.arity"
def a2 (f : B → B → B) : List B → B := fun xs => match xs with | [a, b] => f a b | _ => failB .unit "std.arity"
def a3 (f : B → B → B → B) : List B → B := fun xs => match xs with
  | [a, b, c] => f a b c | _ => failB .unit "std.arity"
def a4 (f : B → B → B → B → B) : List B → B := fun xs => match xs with
  | [a, b, c, d] => f a b c d | _ => failB .unit "std.arity"
def a5 (f : B → B → B → B → B → B) : List B → B := fun xs => match xs with
  | [a, b, c, d, e] => f a b c d e | _ => failB .unit "std.arity"

/-! ## Expressions -/

def refT (d : DefId) (targs : List Ty) : B := fun _ => .ref d targs
def callT (d : DefId) (targs : List Ty) (args : List B) : B := appsB (refT d targs) args
def conT (t : TypeId) (targs : List Ty) (k : Nat) (args : List B) : B := fun d => .con t targs k (args.map (· d))

/-- A recursive function value: `body self x`. -/
def recB (dom cod : Ty) (body : B → B → B) : B := fun d => .fn dom [] cod (body (vB d) (vB (d + 1)) (d + 2))

def unitB : B := litB .unit
def trueB : B := boolB true
def falseB : B := boolB false
def strB (s : String) : B := litB (.str s)

def ordB (k : Nat) : B := conT "std.Ordering" [] k []
def ltO : B := ordB 0
def eqO : B := ordB 1
def gtO : B := ordB 2

def noneB (a : Ty) : B := conT "std.Option" [a] 0 []
def someB (a : Ty) (x : B) : B := conT "std.Option" [a] 1 [x]
def okB (a e : Ty) (x : B) : B := conT "std.Result" [a, e] 0 [x]
def errB (a e : Ty) (x : B) : B := conT "std.Result" [a, e] 1 [x]
def pairB (a b : Ty) (x y : B) : B := conT (tupId 2) [a, b] 0 [x, y]
/-- The two fields of a pair. -/
def unpair (p : B) (body : B → B → B) : B := caseB p [(2, fun fs => match fs with | [x, y] => body x y | _ => failB .unit "std.arity")]

/-! ### Integers (`int`) -/

def modB (x y : B) : B := primB .intMod [x, y]
def gtB (x y : B) : B := ltB y x
def geB (x y : B) : B := leB y x
def neB (x y : B) : B := notB (eqB x y)
def negB (x : B) : B := primB .intNeg [x]

/-! ### Fixed widths -/

def wlit (w : IntWidth) (n : Nat) : B := litB (w.lit n)
def u8B (n : Nat) : B := wlit .u8 n
def u32B (n : Nat) : B := wlit .u32 n
def u64B (n : Nat) : B := wlit .u64 n
def ibin (op : IntOp) (w : IntWidth) (x y : B) : B := primB (.iBin op w) [x, y]
def icmp (op : NumCmp) (w : IntWidth) (x y : B) : B := primB (.iCmp op w) [x, y]
def toIntB (w : IntWidth) (x : B) : B := primB (.iToInt w) [x]
def ofIntB (w : IntWidth) (x : B) : B := primB (.iOfInt w) [x]
def iconv (s d : IntWidth) (x : B) : B := primB (.iConv s d) [x]

/-! ### Machine indices (`i64`)

Searches over tables and arrays count in `i64`, not `int`: their indices, offsets and keys are far below `2^62`, so
`i64` arithmetic is exact there, and a target computes it in a machine word (an `int` costs an unbounded-integer
operation each). An index reaches an `int` operand (`str.byteAt`, `arrGet`) as `iToInt .i64 i`, which the targets
check against the length natively (`Codegen.Kernel.machineIndex?`). -/

def i64B (n : Int) : B := wlit .i64 (IntWidth.wrap .i64 n)
def addW (x y : B) : B := ibin .add .i64 x y
def subW (x y : B) : B := ibin .sub .i64 x y
def mulW (x y : B) : B := ibin .mul .i64 x y
def divW (x y : B) : B := ibin .div .i64 x y
def ltW (x y : B) : B := icmp .lt .i64 x y
def leW (x y : B) : B := icmp .le .i64 x y
def eqW (x y : B) : B := icmp .eq .i64 x y
/-- An `i64` index as the `int` operand of a primitive. -/
def idxW (x : B) : B := toIntB .i64 x
/-- The code point of a character, as an `i64`. -/
def codeW (c : B) : B := iconv .u32 .i64 (primB .charToU32 [c])

/-! ### Floats (`f64`) -/

def fB (bits : UInt64) : B := litB (.f64 bits)
def fbin (op : FloatOp) (x y : B) : B := primB (.fBin op .f64) [x, y]
def fadd (x y : B) : B := fbin .add x y
def fsub (x y : B) : B := fbin .sub x y
def fmul (x y : B) : B := fbin .mul x y
def fdiv (x y : B) : B := fbin .div x y
def fneg (x : B) : B := primB (.fUn .neg .f64) [x]
def fabs (x : B) : B := primB (.fUn .abs .f64) [x]
def fsqrt (x : B) : B := primB (.fUn .sqrt .f64) [x]
def fcmp (op : NumCmp) (x y : B) : B := primB (.fCmp op .f64) [x, y]
def flt (x y : B) : B := fcmp .lt x y
def fle (x y : B) : B := fcmp .le x y
def feq (x y : B) : B := fcmp .eq x y
/-- `x` is NaN. -/
def fnan (x : B) : B := primB (.fUno .f64) [x, x]
def fbits (x : B) : B := primB (.fToBits .f64) [x]
def fofbits (x : B) : B := primB (.fOfBits .f64) [x]
def fofInt (x : B) : B := primB (.fOfInt .f64) [x]
def ftoInt (x : B) : B := primB (.fToInt .f64) [x]

/-! ### Arrays -/

def arrSetB (t : Ty) (a i x : B) : B := primB (.arrSet t) [a, i, x]
def arrSliceB (t : Ty) (a i n : B) : B := primB (.arrSlice t) [a, i, n]
def arrMakeB (t : Ty) (n x : B) : B := primB (.arrMake t) [n, x]
def arrMapB (t s : Ty) (a f : B) : B := primB (.arrMap t s) [a, f]
def arrFoldB (t s : Ty) (a init f : B) : B := primB (.arrFold t s) [a, init, f]
/-- A literal array (pushes onto the empty array). -/
def arrOfB (t : Ty) (xs : List B) : B := xs.foldl (fun acc x => arrPushB t acc x) (arrEmptyB t)

/-- The object list of a library part: definitions and types under their ids. -/
abbrev Objs := List (ObjId × SemObject)

def defs (ds : List (DefId × DefDecl)) : Objs := ds.map fun (i, d) => (i, .defn d)

end Noema.Stdlib

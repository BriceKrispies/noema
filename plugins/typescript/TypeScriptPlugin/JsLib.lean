import Noema.Core.Syntax
import Noema.Core.Num
/-!
# The JavaScript value model and its reference definitions (WG-6576)

A JavaScript value that the translation cannot type statically is a `js.Value`, a plugin data type over the kernel's
types: `undef`, `null`, `bool`, `num` (binary64) and `str` (UTF-16LE bytes, `docs/proposals/js-layer3-b.md` section 3.1).
Its constructor order is fixed here, and every translated expression that produces a value builds one of these.

The reference definitions below are the library the translation calls. They are kernel definitions over the existing
float and integer primitives, not kernel constructors (`docs/proposals/js-layer3-synthesis.md`, D3):

* `js.lib.floor` is `Math.floor` on binary64: exact for every finite value, with the sign of zero kept.
  `js.lib.ceil` is `-floor(-x)`. `js.lib.round` is the rule of `js-layer3-b` section 5.2, with `-0` where
  JavaScript gives it.
* `js.lib.toNumber` is `ToNumber` on the values the model holds (`str` is `js.lib.strToNum`, WG-6629).
* `js.lib.truthyNum` and `js.lib.truthyVal` are `ToBoolean`.

Each reference is a candidate `PrimitiveDecl` (`docs/SPEC.md` section 5). Admission with agreement evidence is not
done here: the agreement run (`TypeScriptPlugin.JsAgree`) is the evidence the owner's decision D3 asks for.

Every definition takes its argument at index 0 and the closure itself at index 1 (`Noema.Machine`, `Value.clo`).
-/
namespace TypeScriptPlugin.JsLib

open Noema

/-- The type of a JavaScript value. -/
def valueId : TypeId := "js.Value"
def valueTy : Ty := .adt valueId []

/-- The type of one property of a record: its key (UTF-16LE bytes) and its value. -/
def propId : TypeId := "js.Prop"
def propTy : Ty := .adt propId []

/-- The constructors of `js.Value`, in order: `undef` 0, `null` 1, `bool` 2, `num` 3, `str` 4, `arr` 5 (an array of
values), `rec` 6 (an array of properties in insertion order), `set` 7 (an array of values, no two equal under
SameValueZero), `err` 8 (name and message), `throw` 9 (a thrown completion in flight, never stored), `hostfn` 10 (a
host function, by name), `prom` 11 (a fulfilled promise), `rej` 12 (a rejected promise) and `ref` 13 (a reference to
an object of the heap, `TypeScriptPlugin.JsHeap`: the index of the object), `big` 14, `kont` 15 (a generator's continuation)
and `hostcb` 16 (WG-6643: a host's answer that calls back into the program: the index of the function among the request's
arguments and the arguments of the call; only ever an answer of the host effect, never a value of the program), `hostnew`
17 (the host constructs the request's argument `i` with the arguments) and `hostcall` 18 (the host calls the method, by
name, of the instance of the program it holds as the handle, with the arguments); both answers only; `date` 19 (WG-6651: a Date object, its time value; `TypeScriptPlugin.JsDate`).
`hostevent` 20 is a recorded answer to a suspended promise wait. It carries the function previously
handed to the host and the arguments with which the event invokes it. The internal job values
`resume` 21 and `resumeHost` 22 take a completion and the heap at resumption.
`suspend` 23 pairs an awaited promise with its continuation until the async boundary binds it. `arr`, `rec` and `set` are values: code that
observes identity or aliasing uses `ref` objects of the heap instead (`docs/proposals/js-layer3-synthesis.md`, D1 option
(b)). -/
def valueDecl : TypeDecl :=
  ⟨0, [⟨"undef", []⟩, ⟨"null", []⟩, ⟨"bool", [.bool]⟩, ⟨"num", [.f64]⟩, ⟨"str", [.bytes]⟩,
       ⟨"arr", [.array valueTy]⟩, ⟨"rec", [.array propTy]⟩, ⟨"set", [.array valueTy]⟩,
       ⟨"err", [.bytes, .bytes]⟩, ⟨"throw", [valueTy]⟩, ⟨"hostfn", [.bytes]⟩,
       ⟨"prom", [valueTy]⟩, ⟨"rej", [valueTy]⟩, ⟨"ref", [.int]⟩, ⟨"big", [.int]⟩,
       ⟨"kont", [.arrow (.adt "js.Heap" []) [] (.arrow valueTy [] (.arrow valueTy [] (.adt "js.Res" [])))]⟩,
       ⟨"hostcb", [.int, .array valueTy]⟩, ⟨"hostnew", [.int, .array valueTy]⟩,
       ⟨"hostcall", [valueTy, .bytes, .array valueTy]⟩, ⟨"date", [.f64]⟩,
       ⟨"hostevent", [valueTy, .array valueTy]⟩,
       ⟨"resume", [.arrow valueTy [] (.arrow (.adt "js.Heap" []) [] (.adt "js.Res" []))]⟩,
       ⟨"resumeHost", [.arrow valueTy ["js.host"] (.arrow (.adt "js.Heap" []) ["js.host"] (.adt "js.Res" []))]⟩,
       ⟨"suspend", [valueTy, valueTy]⟩,
       -- Private matcher slot of a branded RegExp. It is never a JS value accessible by a property key.
       ⟨"regexMatcher", [.adt "regex.Node" [], .bool, .bool, .int, .bool, .bool, .bytes]⟩]⟩

def propDecl : TypeDecl := ⟨0, [⟨"prop", [.bytes, valueTy]⟩]⟩

def undefV : Expr := .con valueId [] 0 []
def nullV : Expr := .con valueId [] 1 []
def boolV (e : Expr) : Expr := .con valueId [] 2 [e]
def numV (e : Expr) : Expr := .con valueId [] 3 [e]
def strV (e : Expr) : Expr := .con valueId [] 4 [e]
def arrV (e : Expr) : Expr := .con valueId [] 5 [e]
def recV (e : Expr) : Expr := .con valueId [] 6 [e]
def setV (e : Expr) : Expr := .con valueId [] 7 [e]
def errV (name msg : Expr) : Expr := .con valueId [] 8 [name, msg]
def throwV (e : Expr) : Expr := .con valueId [] 9 [e]
def hostfnV (e : Expr) : Expr := .con valueId [] 10 [e]
def promV (e : Expr) : Expr := .con valueId [] 11 [e]
def rejV (e : Expr) : Expr := .con valueId [] 12 [e]
def refV (e : Expr) : Expr := .con valueId [] 13 [e]
def bigV (e : Expr) : Expr := .con valueId [] 14 [e]
/-- A Date object (`TypeScriptPlugin.JsDate`, WG-6651): its time value. -/
def dateV (e : Expr) : Expr := .con valueId [] 19 [e]
/-- The number of fields of each constructor of `js.Value`, by constructor number. -/
def valueArity (k : Nat) : Nat := ((valueDecl.ctors[k]?).map (·.2.length)).getD 0
def propV (k v : Expr) : Expr := .con propId [] 0 [k, v]

def f64 (bits : UInt64) : Expr := .lit (.f64 bits)
def fZero : Expr := f64 0
def fOne : Expr := f64 0x3FF0000000000000
def fHalf : Expr := f64 0x3FE0000000000000
def fTwo52 : Expr := f64 0x4330000000000000
def fNegZero : Expr := f64 0x8000000000000000
def fNaN : Expr := f64 0xFFF8000000000000

def fBin (op : FloatOp) (x y : Expr) : Expr := .prim (.fBin op .f64) [x, y]
def fCmp (c : NumCmp) (x y : Expr) : Expr := .prim (.fCmp c .f64) [x, y]
def fNeg (x : Expr) : Expr := .prim (.fUn .neg .f64) [x]
def fAbs (x : Expr) : Expr := .prim (.fUn .abs .f64) [x]
def fUnordered (x y : Expr) : Expr := .prim (.fUno .f64) [x, y]
def toInt (x : Expr) : Expr := .prim (.fToInt .f64) [x]
def ofInt (x : Expr) : Expr := .prim (.fOfInt .f64) [x]
def boolNot (x : Expr) : Expr := .prim .boolNot [x]
def boolAnd (x y : Expr) : Expr := .prim .boolAnd [x, y]
def boolOr (x y : Expr) : Expr := .prim .boolOr [x, y]
def intSub (x y : Expr) : Expr := .prim .intSub [x, y]

def boolLit (b : Bool) : Expr := .lit (.bool b)
def intLit (i : Int) : Expr := .lit (.int i)

/-- `floor` on a binary64 value held at index 0 (its closure is at index 1). -/
def floorBody : Expr :=
  -- NaN, infinities, zeros and |x| >= 2^52 (already integral) are returned as they are
  let special := boolOr (boolOr (fUnordered (.var 0) (.var 0)) (fCmp .eq (.var 0) fZero))
    (fCmp .ge (fAbs (.var 0)) fTwo52)
  -- otherwise t = trunc(x); for a negative x that is not integral, floor is t - 1
  let adjusted := Expr.ite (boolAnd (fCmp .lt (.var 1) fZero) (boolNot (fCmp .eq (ofInt (.var 0)) (.var 1))))
    (intSub (.var 0) (intLit 1)) (.var 0)
  .ite special (.var 0) (.letE (toInt (.var 0)) (ofInt adjusted))

/-- `round` (`Math.round`) on a binary64 value held at index 0: the closest integer, ties toward +infinity, with `-0`
for a result of zero from a negative value or from `-0`. -/
def roundBody : Expr :=
  .letE (.app (.ref "js.lib.floor" []) (.var 0))            -- f = floor(x)   env [f, x, self]
    (.letE (fBin .sub (.var 1) (.var 0))                    -- d = x - f      env [d, f, x, self]
      (.letE (.ite (fCmp .ge (.var 0) fHalf) (fBin .add (.var 1) fOne) (.var 1))   -- r   env [r, d, f, x, self]
        (.ite (boolAnd (fCmp .eq (.var 0) fZero) (fCmp .lt (fBin .div fOne (.var 3)) fZero))
          fNegZero (.var 0))))

/-- `ceil` (`Math.ceil`): `-floor(-x)`, which keeps the sign of zero. -/
def ceilBody : Expr :=
  fNeg (.app (.ref "js.lib.floor" []) (fNeg (.var 0)))

/-- The alternatives of a `case` on a `js.Value`: one per constructor, in constructor order (`valueDecl`). The given
alternatives cover constructors `0` up to their count; every later constructor takes `dflt`, which ignores its fields. A
`case` with fewer alternatives than constructors is a runtime stuck state (`case on a non-constructor` or `missing case
alternative`), so every case on `js.Value` in this file is built with this function. -/
def valueAlts (first : List Expr) (dflt : Expr) : List Expr :=
  first ++ List.replicate (valueDecl.ctors.length - first.length) dflt

/-- `valueAlts` with the constructor `big` (14, last) given its own alternative `big`. -/
def valueAltsBig (first : List Expr) (dflt big : Expr) : List Expr :=
  first ++ List.replicate (14 - first.length) dflt ++ [big] ++ List.replicate (valueDecl.ctors.length - 15) dflt

/-- `ToNumber` on a `js.Value` held at index 0. The alternatives bind their fields first (`Noema.Machine`, `caseAlts`:
the fields of an alternative are pushed in reverse, so the last field is index 0). Objects (constructors 5 to 13) are
refused by name: their `ToNumber` goes through `ToPrimitive` first, which the translation does not reach here. A
BigInt converts by the kernel's correctly rounded integer-to-binary64 primitive (round-to-nearest-even, as
ECMA-262 `ToNumber` on a BigInt requires; WG-6981). -/
def toNumberBody : Expr :=
  .case (.var 0)
    (valueAltsBig
      [ fNaN                                                  -- undef
      , fZero                                                 -- null
      , .ite (.var 0) fOne fZero                              -- bool b (b at index 0)
      , .var 0                                                -- num x
      , .app (.ref "js.lib.strToNum" []) (.var 0)             -- str s (`js.lib.strToNum`: exact on its domain)
      -- an array: `ToPrimitive` is its `join(",")`; a record and a set: "[object Object]", "[object Set]" (NaN)
      , .app (.ref "js.lib.strToNum" [])
          (.app (.app (.ref "js.lib.arrJoin" []) (.con valueId [] 5 [.var 0])) (.lit (.bytes (ByteArray.mk #[44, 0]))))
      , fNaN
      , fNaN ]
      (.fail .f64 "js.refused.object-to-number")
      (ofInt (.var 0)))

/-- `ToBoolean` on a binary64 value held at index 0: false for `+0`, `-0` and NaN. -/
def truthyNumBody : Expr :=
  boolNot (boolOr (fCmp .eq (.var 0) fZero) (fUnordered (.var 0) (.var 0)))

/-- `ToBoolean` on a `js.Value` held at index 0. Objects are truthy without
reading their properties or invoking ToPrimitive. Completion markers,
continuations and host protocol messages are not JavaScript values. -/
def truthyValBody : Expr :=
  let internal := Expr.fail .bool "js.refused.object-truthiness"
  let yes := boolLit true
  .case (.var 0)
    (valueAlts
      [ boolLit false
      , boolLit false
      , .var 0
      , .app (.ref "js.lib.truthyNum" []) (.var 0)
      , .prim .intLt [intLit 0, .prim .intDiv [.prim .bytesLen [.var 0], intLit 2]] -- str
      , yes, yes, yes, yes -- arr, rec, set, err
      , internal -- throw
      , yes, yes, yes, yes -- hostfn, prom, rej, ref
      , boolNot (.prim .intEq [.var 0, intLit 0]) -- big
      , internal, internal, internal, internal -- kont, hostcb, hostnew, hostcall
      , yes ] -- date, even when its time value is NaN
      internal)

/-- The definition `fn dom [] cod body` of a one-argument library function. -/
def unaryDef (dom cod : Ty) (body : Expr) : DefDecl :=
  { params := 0, ty := .arrow dom [] cod, body := .fn dom [] cod body }

/-- The library definitions, by identifier. -/
def defs : List (DefId × DefDecl) :=
  [ ("js.lib.floor", unaryDef .f64 .f64 floorBody),
    ("js.lib.ceil", unaryDef .f64 .f64 ceilBody),
    ("js.lib.round", unaryDef .f64 .f64 roundBody),
    ("js.lib.toNumber", unaryDef valueTy .f64 toNumberBody),
    ("js.lib.truthyNum", unaryDef .f64 .bool truthyNumBody),
    ("js.lib.truthyVal", unaryDef valueTy .bool truthyValBody) ]

end TypeScriptPlugin.JsLib

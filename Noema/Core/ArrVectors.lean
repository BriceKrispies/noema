import Noema.Core.Machine
/-!
# Array and byte-buffer test vectors (checked at build time, WG-6253)

Every `#guard` below runs a closed expression on the reference machine (`runFast`) when
the library is built: the array primitives, their structured out-of-bounds failures,
`fold`/`map` through function application, and byte buffers.
-/
namespace Noema.ArrVectors
open Noema

def P0 : Program := ⟨fun _ => none, fun _ => none, fun _ => none, fun _ => none⟩

def res (e : Expr) : Outcome := (runFast P0 100000 (.start e)).1

def isInt (n : Int) : Outcome → Bool
  | .value (.lit (.int m)) => m == n
  | _ => false

def isFail (m : String) : Outcome → Bool
  | .failed m' => m == m'
  | _ => false

def ints : Outcome → Option (List Int)
  | .value (.arr xs) => xs.toList.mapM fun | .lit (.int n) => some n | _ => none
  | _ => none

def i (n : Int) : Expr := .lit (.int n)
def T : Ty := .int
def mk (n x : Int) : Expr := .prim (.arrMake T) [i n, i x]
def push (a : Expr) (x : Int) : Expr := .prim (.arrPush T) [a, i x]
def lit3 : Expr := push (push (push (.prim (.arrEmpty T) []) 10) 20) 30
/-- `fn x => fn y => x + y` (curried, pure). -/
def addF : Expr := .fn .int [] (.arrow .int [] .int) (.fn .int [] .int (.prim .intAdd [.var 2, .var 0]))
/-- `fn x => x * x`. -/
def sqF : Expr := .fn .int [] .int (.prim .intMul [.var 0, .var 0])

#guard ints (res (mk 3 7)) == some [7, 7, 7]
#guard isFail arrNegLen (res (mk (-1) 0))
#guard ints (res (.prim (.arrEmpty T) [])) == some []
#guard ints (res lit3) == some [10, 20, 30]
#guard isInt 3 (res (.prim (.arrLen T) [lit3]))
#guard isInt 20 (res (.prim (.arrGet T) [lit3, i 1]))
#guard isFail arrOob (res (.prim (.arrGet T) [lit3, i 3]))
#guard isFail arrOob (res (.prim (.arrGet T) [lit3, i (-1)]))
#guard ints (res (.prim (.arrSet T) [lit3, i 2, i 99])) == some [10, 20, 99]
#guard isFail arrOob (res (.prim (.arrSet T) [lit3, i 3, i 99]))
#guard ints (res (.prim (.arrSlice T) [lit3, i 1, i 2])) == some [20, 30]
#guard ints (res (.prim (.arrSlice T) [lit3, i 3, i 0])) == some []
#guard isFail arrOob (res (.prim (.arrSlice T) [lit3, i 2, i 2]))
#guard isInt 60 (res (.prim (.arrFold T T) [lit3, i 0, addF]))
#guard isInt 5 (res (.prim (.arrFold T T) [.prim (.arrEmpty T) [], i 5, addF]))
#guard ints (res (.prim (.arrMap T T) [lit3, sqF])) == some [100, 400, 900]
#guard ints (res (.prim (.arrMap T T) [.prim (.arrEmpty T) [], sqF])) == some []
-- value semantics: updating a bound array leaves the binding unchanged
#guard ints (res (.letE lit3 (.letE (.prim (.arrSet T) [.var 0, i 0, i 1]) (.var 1)))) == some [10, 20, 30]

/-! ## Byte buffers -/

def bytesOf : Outcome → Option (List UInt8)
  | .value (.lit (.bytes b)) => some b.bytes
  | _ => none

def buf : Expr := .lit (.bytes (.ofBytes [1, 2, 3, 4]))

#guard bytesOf (res (.prim (.bytesSet (.int .u16)) [buf, i 1, .lit (.u16 0xBEEF)])) == some [1, 0xEF, 0xBE, 4]
#guard isFail bytesOob (res (.prim (.bytesSet (.int .u16)) [buf, i 3, .lit (.u16 0)]))
#guard isInt 4 (res (.prim .bytesLen [buf]))
#guard bytesOf (res (.prim .bytesMake [i 2, .lit (.u8 9)])) == some [9, 9]
#guard bytesOf (res (.letE buf (.letE (.prim (.bytesSet (.int .u8)) [.var 0, i 0, .lit (.u8 7)]) (.var 1))))
  == some [1, 2, 3, 4]

end Noema.ArrVectors

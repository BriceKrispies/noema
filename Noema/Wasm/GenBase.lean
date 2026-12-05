import Noema.Wasm.Binary
import Noema.Compile.IR
/-!
# Wasm code generation: layout, runtime-function indices and shorthands

The static part of `Noema.Wasm.Gen`: the box layout constants, the function type table,
the code generation context `Cx` (indices of runtime functions, of the primitive
functions a program uses, string and byte-buffer literal addresses) and instruction
shorthands.  The value representation is documented in `Noema.Wasm.Gen`.
-/
namespace Noema.Wasm.Gen

open Noema Noema.Compile

/-! ## Layout constants -/

def tII : Nat := 0
def tIII : Nat := 1
def tLI : Nat := 2
def tI : Nat := 3
def tLLL : Nat := 4
def tLL : Nat := 5
def tIv : Nat := 6
def tv : Nat := 7
def tIIIv : Nat := 8
def tIIII : Nat := 9

def typeTable : List FuncType :=
  [⟨[.i32], [.i32]⟩, ⟨[.i32, .i32], [.i32]⟩, ⟨[.i64], [.i32]⟩, ⟨[], [.i32]⟩,
   ⟨[.i64, .i64], [.i64]⟩, ⟨[.i64], [.i64]⟩, ⟨[.i32], []⟩, ⟨[], []⟩, ⟨[.i32, .i32, .i32], []⟩,
   ⟨[.i32, .i32, .i32], [.i32]⟩]

def gHp : Nat := 0
def gKind : Nat := 1
def gMsg : Nat := 2

def kInt : Nat := 0
def kBool : Nat := 1
def kUnit : Nat := 2
def kU64 : Nat := 3
def kStr : Nat := 4
def kClo : Nat := 5
def kCon : Nat := 6
/-- Scalar boxes `[kind][pad][bit pattern, zero-extended to 64 bits @8]` (16 bytes). -/
def kU8 : Nat := 7
def kU16 : Nat := 8
def kU32 : Nat := 9
def kI32 : Nat := 10
def kI64 : Nat := 11
def kF32 : Nat := 12
def kF64 : Nat := 13
/-- Byte buffers `[kind][length @4][bytes @8 …]`; immutable once built. -/
def kBytes : Nat := 14

def unitAddr : Nat := 8
def falseAddr : Nat := 16
def trueAddr : Nat := 24
def strBase : Nat := 32

/-- Values of global 1 when the program stops. -/
def fkFail : Nat := 1
def fkRange : Nat := 2
def fkOom : Nat := 4

def rangeMsg : String := "int out of backend range"

def msgDiv0 : String := "division by zero"
def msgU64Ovf : String := "u64 overflow"
def msgU64Unf : String := "u64 underflow"
def msgU64Range : String := "u64 out of range"
def msgSignedDivOvf : String := "signed division overflow"
def msgShift : String := "shift amount out of range"
def msgFloatNaN : String := "float to int: NaN"
def msgFloatInf : String := "float to int: infinity"
def msgBytesNeg : String := "bytes: negative length"
/-- Run-time guard for constructs outside the backend's subset; `genWasmChecked`
refuses such programs before code generation, so it is never reached from there. -/
def msgUnsupported : String := "unsupported in the wasm backend"

def allWidths : List IntWidth := [.u8, .u16, .u32, .u64, .i32, .i64]

/-- The failure messages of the fixed-width integer primitives (`IntWidth.checked`). -/
def widthMsgs : List String :=
  allWidths.flatMap fun w => [w.name ++ " overflow", w.name ++ " out of range"]

def fixedMsgs : List String :=
  [msgDiv0, msgU64Ovf, msgU64Unf, msgU64Range, illTypedPrim, msgUnsupported, msgSignedDivOvf, msgShift,
   msgFloatNaN, msgFloatInf, bytesOob, msgBytesNeg] ++ widthMsgs

def minI64 : Int := -(2 ^ 63)
def maxI64 : Int := 2 ^ 63 - 1

def importModule : String := "noema"
def importName (op : EffId) : String := "perform." ++ op

/-! ## Runtime helpers -/

inductive RT where
  | alloc | oom | failWith | rangeTrap | cons | boxInt | boxU64 | boxBool | mkClo | apply
  | bindFields | memcpy | addChk | subChk | mulChk | negChk | ediv | emod
  /-- Box of kind `k` from an `i32` / an `i64` bit pattern. -/
  | box32 (k : Nat)
  | box64 (k : Nat)
  | prim (p : Prim)
  deriving DecidableEq, Repr

/-- Kinds boxed from `i32` patterns and from `i64` patterns by `box32` / `box64`. -/
def box32Kinds : List Nat := [kU8, kU16, kU32, kI32, kF32]
def box64Kinds : List Nat := [kI64, kF64]

/-- The runtime functions that do not depend on the program. -/
def baseRT : List RT :=
  [.alloc, .oom, .failWith, .rangeTrap, .cons, .boxInt, .boxU64, .boxBool, .mkClo, .apply,
   .bindFields, .memcpy, .addChk, .subChk, .mulChk, .negChk, .ediv, .emod] ++
  box32Kinds.map .box32 ++ box64Kinds.map .box64

/-- Static code generation context.  `prims` are the primitives the program uses
(one runtime function each, after `baseRT`). -/
structure Cx where
  nImports : Nat
  ops : List EffId
  strs : List (String × Nat)
  tys : List TypeId
  nFuns : Nat
  nGlobals : Nat
  prims : List Prim
  bytesTab : List (List UInt8 × Nat)

def Cx.rt (cx : Cx) : RT → Nat
  | .prim p => cx.nImports + baseRT.length + cx.prims.idxOf p
  | r => cx.nImports + baseRT.idxOf r
def Cx.funBase (cx : Cx) : Nat := cx.nImports + baseRT.length + cx.prims.length
def Cx.globBase (cx : Cx) : Nat := cx.funBase + cx.nFuns
def Cx.mainIdx (cx : Cx) : Nat := cx.globBase + cx.nGlobals
def Cx.str (cx : Cx) (s : String) : Nat := (cx.strs.lookup s).getD 0
def Cx.bytesAt (cx : Cx) (v : List UInt8) : Nat := ((cx.bytesTab.find? (·.1 == v)).map (·.2)).getD 0
def Cx.op (cx : Cx) (op : EffId) : Nat := cx.ops.idxOf op
def Cx.ty (cx : Cx) (t : TypeId) : Nat := cx.tys.idxOf t

/-! ## Instruction shorthands -/

def lg (i : Nat) : Instr := .localGet i
def ls (i : Nat) : Instr := .localSet i
def lt (i : Nat) : Instr := .localTee i
def i32c (n : Nat) : Instr := .i32Const (UInt32.ofNat n)
def i32ci (x : Int) : Instr := .i32Const (ofInt32 x)
def i64c (x : Int) : Instr := .i64Const (ofInt64 x)
def ld (o : Nat) : Instr := .i32Load o
def st (o : Nat) : Instr := .i32Store o

def Cx.c (cx : Cx) (r : RT) : Instr := .call (cx.rt r)

/-- `if cond then <trap code> end` with the condition already on the stack. -/
def guardTrap (trap : List Instr) : List Instr := [.if_ .empty] ++ trap ++ [.unreachable, .end_]

def Cx.range (cx : Cx) : List Instr := [cx.c .rangeTrap]
def Cx.failMsg (cx : Cx) (m : String) : List Instr := [i32c (cx.str m), cx.c .failWith]

/-- Unbox the `i64` payload of an int/u64 box in local `k`. -/
def un64 (k : Nat) : List Instr := [lg k, .i64Load 8]
/-- Unbox the `i32` payload of a bool box in local `k`. -/
def unB (k : Nat) : List Instr := [lg k, ld 4]

end Noema.Wasm.Gen

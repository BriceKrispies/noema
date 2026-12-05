import Noema.Wasm.Binary
import Noema.Compile.IR
/-!
# Wasm code generation from the IR

`genWasm : IRProgram → Module` translates a closure-converted IR program
(`Noema.Compile.IR`) into a WebAssembly module of the subset of `Noema.Wasm.Syntax`.

## Value representation

Every IR value is a pointer (`i32`) to a *box* in linear memory (little endian):

| value | layout |
|---|---|
| `int` | `[0][pad][i64 value @8]` (16 bytes) |
| `bool` | `[1][0 or 1 @4]` (8 bytes; the constants live at `falseAddr` / `trueAddr`) |
| `unit` | `[2][0]` (the constant at `unitAddr`) |
| `u64` | `[3][pad][i64 bits @8]` |
| `str` | `[4][UTF-8 byte length @4][code point count @8][bytes @12 …]` |
| closure | `[5][code index @4][environment @8]` |
| constructor | `[6][interned type id @4][tag @8][field count n @12][field pointers @16 …]` |

Environments are linked lists of cons cells `[head @0][tail @4]` (`0` = empty), in
exactly the order of the IR machine's environment lists: a function body runs in
`arg :: self :: captured`, `let` pushes one cell, a `case` alternative pushes the
constructor's fields first to last (so the last field is at index 0).  The current
environment is Wasm local 0 of every generated function; every expression's code
leaves local 0 as it found it.

**Memory management**: a bump allocator (global 0 = heap pointer, 8-byte aligned,
growing memory one page at a time) and *no garbage collection*: memory is only
reclaimed when the instance is dropped.  String literals and failure messages are
preallocated, immutable boxes in the data segment.

## Semantics choices

* **int** is the kernel's unbounded `Int`, represented as a *checked* `i64`.  Every
  operation whose exact result leaves the `i64` range (addition, subtraction,
  multiplication, negation, `div` of `-2^63` by `-1`, `u64ToInt` of a value ≥ 2^63,
  literals outside the range) stops with the backend range trap: global 1 is set to
  `2` and the code executes `unreachable`.  A wrong value is never produced.
  `intDiv`/`intMod` are `Int.ediv`/`Int.emod` (Lean's `/` and `%` on `Int`, as used
  by `Prim.eval`): computed from the truncating Wasm operations with a sign fix-up.
* **u64** wraps (`u64Add/Sub/Mul`) or fails (`*Checked`, `u64OfInt`) exactly as
  `Prim.eval`, with the kernel's failure messages.
* **strings**: `strLen` is the code point count (Lean `String.length`), stored in the
  box when the string is built; `strOfInt` is the decimal rendering of `toString`.
* **failures** (`fail msg`, failing primitives): the message box address is stored in
  global 2, global 1 is set to `1`, and the code executes `unreachable`.  The
  interpreter's trap outcome carries the instance, so the message is read back from
  memory (`Noema.Wasm.Diff`).  Global 1 = `4` marks allocation failure.
* **globals** are functions of no argument recomputing the definition's body at every
  reference, exactly like the IR machine's `global` step (no memoisation).
* **closures** are called through `call_indirect` on table 0 (table index = IR code
  index) with the uniform type `(i32 env) → i32`; `apply` builds `arg :: self :: env`.
* **effects** `perform op arg` call the imported function `noema.perform.<op>` of type
  `(i32) → i32` (one import per operation used): argument and result are boxed
  values; the host writes its response into the instance's memory with the same
  allocator (`Noema.Wasm.Diff.writeVal`).
* Situations in which the IR machine is `stuck` (impossible for lowered well-typed
  programs, `Noema.Compile.lower_not_stuck`) are not detected: a missing `case`
  alternative traps with `unreachable`, other ones are unspecified.

Correctness of this translation is **not proved**; it is differentially tested
against `irRun` in `Noema.Wasm.Diff`.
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

def typeTable : List FuncType :=
  [⟨[.i32], [.i32]⟩, ⟨[.i32, .i32], [.i32]⟩, ⟨[.i64], [.i32]⟩, ⟨[], [.i32]⟩,
   ⟨[.i64, .i64], [.i64]⟩, ⟨[.i64], [.i64]⟩, ⟨[.i32], []⟩, ⟨[], []⟩, ⟨[.i32, .i32, .i32], []⟩]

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
/-- Run-time guard for constructs outside the backend's subset; `genWasmChecked`
refuses such programs before code generation, so it is never reached from there. -/
def msgUnsupported : String := "unsupported in the wasm backend"
def fixedMsgs : List String := [msgDiv0, msgU64Ovf, msgU64Unf, msgU64Range, illTypedPrim, msgUnsupported]

def minI64 : Int := -(2 ^ 63)
def maxI64 : Int := 2 ^ 63 - 1

def importModule : String := "noema"
def importName (op : EffId) : String := "perform." ++ op

/-! ## Runtime helpers -/

inductive RT where
  | alloc | oom | failWith | rangeTrap | cons | boxInt | boxU64 | boxBool | mkClo | apply
  | bindFields | memcpy | addChk | subChk | mulChk | negChk | ediv | emod
  | prim (p : Prim)
  deriving DecidableEq, Repr

def allPrims : List Prim :=
  [.intAdd, .intSub, .intMul, .intDiv, .intMod, .intNeg, .intLt, .intLe, .intEq,
   .boolNot, .boolAnd, .boolOr, .boolEq, .strAppend, .strEq, .strLen, .strOfInt,
   .u64Add, .u64Sub, .u64Mul, .u64AddChecked, .u64SubChecked, .u64MulChecked,
   .u64Lt, .u64Eq, .u64OfInt, .u64ToInt]

def rtAll : List RT :=
  [.alloc, .oom, .failWith, .rangeTrap, .cons, .boxInt, .boxU64, .boxBool, .mkClo, .apply,
   .bindFields, .memcpy, .addChk, .subChk, .mulChk, .negChk, .ediv, .emod] ++ allPrims.map .prim

def rtIdx (r : RT) : Nat := rtAll.idxOf r

/-- Static code generation context. -/
structure Cx where
  nImports : Nat
  ops : List EffId
  strs : List (String × Nat)
  tys : List TypeId
  nFuns : Nat
  nGlobals : Nat

def Cx.rt (cx : Cx) (r : RT) : Nat := cx.nImports + rtIdx r
def Cx.funBase (cx : Cx) : Nat := cx.nImports + rtAll.length
def Cx.globBase (cx : Cx) : Nat := cx.funBase + cx.nFuns
def Cx.mainIdx (cx : Cx) : Nat := cx.globBase + cx.nGlobals
def Cx.str (cx : Cx) (s : String) : Nat := (cx.strs.lookup s).getD 0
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

def primFunc (cx : Cx) : Prim → Func
  | .intAdd => ⟨tIII, [], un64 0 ++ un64 1 ++ [cx.c .addChk, cx.c .boxInt]⟩
  | .intSub => ⟨tIII, [], un64 0 ++ un64 1 ++ [cx.c .subChk, cx.c .boxInt]⟩
  | .intMul => ⟨tIII, [], un64 0 ++ un64 1 ++ [cx.c .mulChk, cx.c .boxInt]⟩
  | .intDiv => ⟨tIII, [], un64 0 ++ un64 1 ++ [cx.c .ediv, cx.c .boxInt]⟩
  | .intMod => ⟨tIII, [], un64 0 ++ un64 1 ++ [cx.c .emod, cx.c .boxInt]⟩
  | .intNeg => ⟨tII, [], un64 0 ++ [cx.c .negChk, cx.c .boxInt]⟩
  | .intLt => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Rel .ltS, cx.c .boxBool]⟩
  | .intLe => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Rel .leS, cx.c .boxBool]⟩
  | .intEq => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Rel .eq, cx.c .boxBool]⟩
  | .boolNot => ⟨tII, [], unB 0 ++ [.i32Eqz, cx.c .boxBool]⟩
  | .boolAnd => ⟨tIII, [], unB 0 ++ unB 1 ++ [.i32Bin .and, cx.c .boxBool]⟩
  | .boolOr => ⟨tIII, [], unB 0 ++ unB 1 ++ [.i32Bin .or, cx.c .boxBool]⟩
  | .boolEq => ⟨tIII, [], unB 0 ++ unB 1 ++ [.i32Rel .eq, cx.c .boxBool]⟩
  | .strAppend =>
    -- locals: 2 = len a, 3 = len b, 4 = result
    ⟨tIII, [.i32, .i32, .i32],
      [lg 0, ld 4, ls 2, lg 1, ld 4, ls 3,
       i32c 12, lg 2, .i32Bin .add, lg 3, .i32Bin .add, cx.c .alloc, ls 4,
       lg 4, i32c kStr, st 0,
       lg 4, lg 2, lg 3, .i32Bin .add, st 4,
       lg 4, lg 0, ld 8, lg 1, ld 8, .i32Bin .add, st 8,
       lg 0, i32c 12, .i32Bin .add, lg 4, i32c 12, .i32Bin .add, lg 2, cx.c .memcpy,
       lg 1, i32c 12, .i32Bin .add, lg 4, i32c 12, .i32Bin .add, lg 2, .i32Bin .add, lg 3, cx.c .memcpy,
       lg 4]⟩
  | .strEq =>
    -- locals: 2 = length, 3 = index
    ⟨tIII, [.i32, .i32],
      [lg 0, ld 4, ls 2,
       lg 2, lg 1, ld 4, .i32Rel .ne, .if_ (.val .i32), i32c falseAddr, .else_,
       .block (.val .i32), .loop .empty,
       lg 3, lg 2, .i32Rel .geU, .if_ .empty, i32c trueAddr, .br 2, .end_,
       lg 0, lg 3, .i32Bin .add, .i32Load8u 12, lg 1, lg 3, .i32Bin .add, .i32Load8u 12, .i32Rel .ne,
       .if_ .empty, i32c falseAddr, .br 2, .end_,
       lg 3, i32c 1, .i32Bin .add, ls 3, .br 0,
       .end_, .unreachable, .end_,
       .end_]⟩
  | .strLen => ⟨tII, [], [lg 0, ld 8, .i64ExtendI32u, cx.c .boxInt]⟩
  | .strOfInt =>
    -- locals: 1 v:i64, 2 u:i64, 3 neg, 4 ndigits, 5 len, 6 box, 7 pos, 8 t:i64
    ⟨tII, [.i64, .i64, .i32, .i32, .i32, .i32, .i32, .i64],
      [lg 0, .i64Load 8, ls 1,
       lg 1, i64c 0, .i64Rel .ltS, ls 3,
       lg 3, .if_ (.val .i64), i64c 0, lg 1, .i64Bin .sub, .else_, lg 1, .end_, ls 2,
       i32c 1, ls 4, lg 2, i64c 10, .i64Bin .divU, ls 8,
       .block .empty, .loop .empty,
       lg 8, .i64Eqz, .brIf 1,
       lg 4, i32c 1, .i32Bin .add, ls 4, lg 8, i64c 10, .i64Bin .divU, ls 8, .br 0,
       .end_, .end_,
       lg 4, lg 3, .i32Bin .add, ls 5,
       i32c 12, lg 5, .i32Bin .add, cx.c .alloc, ls 6,
       lg 6, i32c kStr, st 0, lg 6, lg 5, st 4, lg 6, lg 5, st 8,
       lg 3, .if_ .empty, lg 6, i32c 45, .i32Store8 12, .end_,
       lg 6, i32c 12, .i32Bin .add, lg 5, .i32Bin .add, ls 7,
       .loop .empty,
       lg 7, i32c 1, .i32Bin .sub, ls 7,
       lg 7, lg 2, i64c 10, .i64Bin .remU, .i32WrapI64, i32c 48, .i32Bin .add, .i32Store8 0,
       lg 2, i64c 10, .i64Bin .divU, ls 2,
       lg 2, .i64Eqz, .i32Eqz, .brIf 0,
       .end_,
       lg 6]⟩
  | .u64Add => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Bin .add, cx.c .boxU64]⟩
  | .u64Sub => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Bin .sub, cx.c .boxU64]⟩
  | .u64Mul => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Bin .mul, cx.c .boxU64]⟩
  | .u64AddChecked =>
    ⟨tIII, [.i64, .i64, .i64],
      un64 0 ++ [ls 2] ++ un64 1 ++ [ls 3, lg 2, lg 3, .i64Bin .add, lt 4, lg 2, .i64Rel .ltU] ++
      guardTrap (cx.failMsg msgU64Ovf) ++ [lg 4, cx.c .boxU64]⟩
  | .u64SubChecked =>
    ⟨tIII, [.i64, .i64],
      un64 0 ++ [ls 2] ++ un64 1 ++ [ls 3, lg 3, lg 2, .i64Rel .gtU] ++
      guardTrap (cx.failMsg msgU64Unf) ++ [lg 2, lg 3, .i64Bin .sub, cx.c .boxU64]⟩
  | .u64MulChecked =>
    ⟨tIII, [.i64, .i64, .i64],
      un64 0 ++ [ls 2] ++ un64 1 ++ [ls 3, lg 2, .i64Eqz, .if_ (.val .i64), i64c 0, .else_,
        lg 2, lg 3, .i64Bin .mul, lt 4, lg 2, .i64Bin .divU, lg 3, .i64Rel .ne] ++
      guardTrap (cx.failMsg msgU64Ovf) ++ [lg 4, .end_, cx.c .boxU64]⟩
  | .u64Lt => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Rel .ltU, cx.c .boxBool]⟩
  | .u64Eq => ⟨tIII, [], un64 0 ++ un64 1 ++ [.i64Rel .eq, cx.c .boxBool]⟩
  | .u64OfInt =>
    ⟨tII, [.i64], un64 0 ++ [lt 1, i64c 0, .i64Rel .ltS] ++ guardTrap (cx.failMsg msgU64Range) ++
      [lg 1, cx.c .boxU64]⟩
  | .u64ToInt =>
    ⟨tII, [.i64], un64 0 ++ [lt 1, i64c 0, .i64Rel .ltS] ++ guardTrap cx.range ++ [lg 1, cx.c .boxInt]⟩
  -- Not in `allPrims`, so never instantiated (`genE` guards, `genWasmChecked` refuses).
  | _ => ⟨tI, [], [.unreachable]⟩

def boxI64 (cx : Cx) (kind : Nat) : Func :=
  ⟨tLI, [.i32], [i32c 16, cx.c .alloc, lt 1, i32c kind, st 0, lg 1, lg 0, .i64Store 8, lg 1]⟩

def rtFunc (cx : Cx) : RT → Func
  | .alloc =>
    -- locals: 1 = old heap pointer, 2 = new heap pointer
    ⟨tII, [.i32, .i32],
      [.globalGet gHp, ls 1,
       lg 1, lg 0, .i32Bin .add, i32c 7, .i32Bin .add, i32ci (-8), .i32Bin .and, ls 2,
       .block .empty, .loop .empty,
       lg 2, .memorySize, i32c 16, .i32Bin .shl, .i32Rel .leU, .brIf 1,
       i32c 1, .memoryGrow, i32ci (-1), .i32Rel .eq] ++ guardTrap [cx.c .oom] ++
      [.br 0, .end_, .end_,
       lg 2, .globalSet gHp, lg 1]⟩
  | .oom => ⟨tv, [], [i32c fkOom, .globalSet gKind, .unreachable]⟩
  | .failWith => ⟨tIv, [], [i32c fkFail, .globalSet gKind, lg 0, .globalSet gMsg, .unreachable]⟩
  | .rangeTrap => ⟨tv, [], [i32c fkRange, .globalSet gKind, .unreachable]⟩
  | .cons => ⟨tIII, [.i32], [i32c 8, cx.c .alloc, lt 2, lg 0, st 0, lg 2, lg 1, st 4, lg 2]⟩
  | .boxInt => boxI64 cx kInt
  | .boxU64 => boxI64 cx kU64
  | .boxBool => ⟨tII, [], [i32c trueAddr, i32c falseAddr, lg 0, .select]⟩
  | .mkClo => ⟨tIII, [.i32], [i32c 12, cx.c .alloc, lt 2, i32c kClo, st 0, lg 2, lg 0, st 4, lg 2, lg 1, st 8, lg 2]⟩
  | .apply =>
    ⟨tIII, [], [lg 1, lg 0, lg 0, ld 8, cx.c .cons, cx.c .cons, lg 0, ld 4, .callIndirect tII]⟩
  | .bindFields =>
    -- locals: 2 = index, 3 = field count
    ⟨tIII, [.i32, .i32],
      [lg 0, ld 12, ls 3,
       .block .empty, .loop .empty,
       lg 2, lg 3, .i32Rel .geU, .brIf 1,
       lg 0, lg 2, i32c 4, .i32Bin .mul, .i32Bin .add, ld 16, lg 1, cx.c .cons, ls 1,
       lg 2, i32c 1, .i32Bin .add, ls 2, .br 0,
       .end_, .end_, lg 1]⟩
  | .memcpy =>
    -- (src, dst, len); local 3 = index
    ⟨tIIIv, [.i32],
      [.block .empty, .loop .empty,
       lg 3, lg 2, .i32Rel .geU, .brIf 1,
       lg 1, lg 3, .i32Bin .add, lg 0, lg 3, .i32Bin .add, .i32Load8u 0, .i32Store8 0,
       lg 3, i32c 1, .i32Bin .add, ls 3, .br 0,
       .end_, .end_]⟩
  | .addChk =>
    ⟨tLLL, [.i64],
      [lg 0, lg 1, .i64Bin .add, lt 2, lg 0, .i64Bin .xor, lg 2, lg 1, .i64Bin .xor, .i64Bin .and,
       i64c 0, .i64Rel .ltS] ++ guardTrap cx.range ++ [lg 2]⟩
  | .subChk =>
    ⟨tLLL, [.i64],
      [lg 0, lg 1, .i64Bin .sub, ls 2, lg 0, lg 1, .i64Bin .xor, lg 0, lg 2, .i64Bin .xor, .i64Bin .and,
       i64c 0, .i64Rel .ltS] ++ guardTrap cx.range ++ [lg 2]⟩
  | .mulChk =>
    ⟨tLLL, [.i64],
      [lg 0, lg 1, .i64Bin .mul, ls 2,
       lg 0, i64c (-1), .i64Rel .eq, lg 1, i64c minI64, .i64Rel .eq, .i32Bin .and,
       lg 1, i64c (-1), .i64Rel .eq, lg 0, i64c minI64, .i64Rel .eq, .i32Bin .and,
       .i32Bin .or] ++ guardTrap cx.range ++
      [lg 0, .i64Eqz, .if_ (.val .i64), i64c 0, .else_,
       lg 2, lg 0, .i64Bin .divS, lg 1, .i64Rel .ne] ++ guardTrap cx.range ++ [lg 2, .end_]⟩
  | .negChk =>
    ⟨tLL, [], [lg 0, i64c minI64, .i64Rel .eq] ++ guardTrap cx.range ++ [i64c 0, lg 0, .i64Bin .sub]⟩
  | .ediv =>
    -- locals: 2 = truncated quotient, 3 = truncated remainder
    ⟨tLLL, [.i64, .i64],
      [lg 1, .i64Eqz] ++ guardTrap (cx.failMsg msgDiv0) ++
      [lg 0, i64c minI64, .i64Rel .eq, lg 1, i64c (-1), .i64Rel .eq, .i32Bin .and] ++ guardTrap cx.range ++
      [lg 0, lg 1, .i64Bin .divS, ls 2, lg 0, lg 1, .i64Bin .remS, ls 3,
       lg 3, i64c 0, .i64Rel .ltS, .if_ (.val .i64),
       lg 1, i64c 0, .i64Rel .gtS, .if_ (.val .i64), lg 2, i64c 1, .i64Bin .sub, .else_,
       lg 2, i64c 1, .i64Bin .add, .end_,
       .else_, lg 2, .end_]⟩
  | .emod =>
    ⟨tLLL, [.i64],
      [lg 1, .i64Eqz] ++ guardTrap (cx.failMsg msgDiv0) ++
      [lg 0, lg 1, .i64Bin .remS, ls 2,
       lg 2, i64c 0, .i64Rel .ltS, .if_ (.val .i64),
       lg 1, i64c 0, .i64Rel .gtS, .if_ (.val .i64), lg 2, lg 1, .i64Bin .add, .else_,
       lg 2, lg 1, .i64Bin .sub, .end_,
       .else_, lg 2, .end_]⟩
  | .prim p => primFunc cx p

/-! ## Expressions -/

abbrev GenM := StateM Nat

def fresh : GenM Nat := modifyGet fun n => (n, n + 1)

def genLit (cx : Cx) : Lit → List Instr
  | .int v => if minI64 ≤ v ∧ v ≤ maxI64 then [i64c v, cx.c .boxInt] else cx.range ++ [.unreachable]
  | .bool b => [i32c (if b then trueAddr else falseAddr)]
  | .unit => [i32c unitAddr]
  | .str s => [i32c (cx.str s)]
  | .u64 v => [.i64Const v, cx.c .boxU64]
  | _ => cx.failMsg msgUnsupported ++ [.unreachable]

def primArity (p : Prim) : Nat := p.sig.1.length

mutual
/-- Code leaving a pointer to the boxed value of the expression on the stack. -/
def genE (cx : Cx) : IRExpr → GenM (List Instr)
  | .var i => pure ([lg 0] ++ List.replicate i (ld 4) ++ [ld 0])
  | .lit l => pure (genLit cx l)
  | .mkClo f => pure [i32c f, lg 0, cx.c .mkClo]
  | .app f a => do
    let cf ← genE cx f
    let ca ← genE cx a
    pure (cf ++ ca ++ [cx.c .apply])
  | .letE v b => do
    let cv ← genE cx v
    let cb ← genE cx b
    pure (cv ++ [lg 0, cx.c .cons, ls 0] ++ cb ++ [lg 0, ld 4, ls 0])
  | .global g => pure [.call (cx.globBase + g)]
  | .con t tag args => do
    let b ← fresh
    let cs ← genFields cx b 0 args
    pure ([i32c (16 + 4 * args.length), cx.c .alloc, lt b, i32c kCon, st 0,
           lg b, i32c (cx.ty t), st 4, lg b, i32c tag, st 8, lg b, i32c args.length, st 12] ++
          cs ++ [lg b])
  | .case s alts => do
    let sv ← fresh
    let saved ← fresh
    let tg ← fresh
    let cs ← genE cx s
    let ca ← genAlts cx tg 0 alts
    pure (cs ++ [ls sv, lg 0, ls saved, lg sv, lg 0, cx.c .bindFields, ls 0, lg sv, ld 8, ls tg] ++
          ca ++ [lg saved, ls 0])
  | .prim p args => do
    let cs ← genEs cx args
    if !allPrims.contains p then
      pure (cs ++ List.replicate args.length .drop ++ cx.failMsg msgUnsupported ++ [.unreachable])
    else if args.length = primArity p then pure (cs ++ [cx.c (.prim p)])
    else pure (cs ++ List.replicate args.length .drop ++ cx.failMsg illTypedPrim ++ [.unreachable])
  | .ite c t e => do
    let cc ← genE cx c
    let ct ← genE cx t
    let ce ← genE cx e
    pure (cc ++ [ld 4, .if_ (.val .i32)] ++ ct ++ [.else_] ++ ce ++ [.end_])
  | .perform op a => do
    let ca ← genE cx a
    pure (ca ++ [.call (cx.op op)])
  | .fail msg => pure (cx.failMsg msg ++ [.unreachable])
def genEs (cx : Cx) : List IRExpr → GenM (List Instr)
  | [] => pure []
  | e :: es => do
    let c ← genE cx e
    let cs ← genEs cx es
    pure (c ++ cs)
/-- Evaluate field `j` and store it into the box held in local `b`. -/
def genFields (cx : Cx) (b : Nat) : Nat → List IRExpr → GenM (List Instr)
  | _, [] => pure []
  | j, e :: es => do
    let c ← genE cx e
    let cs ← genFields cx b (j + 1) es
    pure ([lg b] ++ c ++ [st (16 + 4 * j)] ++ cs)
/-- Dispatch on the tag in local `tg`; alternative `k` first. -/
def genAlts (cx : Cx) (tg : Nat) : Nat → List IRExpr → GenM (List Instr)
  | _, [] => pure [.unreachable]
  | k, a :: rest => do
    let ca ← genE cx a
    let cr ← genAlts cx tg (k + 1) rest
    pure ([lg tg, i32c k, .i32Rel .eq, .if_ (.val .i32)] ++ ca ++ [.else_] ++ cr ++ [.end_])
end

/-! ## Collecting strings, type names and effect operations -/

structure Acc where
  strs : List String
  tys : List TypeId
  ops : List EffId

def addU (x : String) (xs : List String) : List String := if x ∈ xs then xs else xs ++ [x]

mutual
def collectE : IRExpr → Acc → Acc
  | .lit (.str s), a => { a with strs := addU s a.strs }
  | .lit _, a => a
  | .var _, a => a
  | .mkClo _, a => a
  | .global _, a => a
  | .app f x, a => collectE x (collectE f a)
  | .letE v b, a => collectE b (collectE v a)
  | .con t _ args, a => collectEs args { a with tys := addU t a.tys }
  | .case s alts, a => collectEs alts (collectE s a)
  | .prim _ args, a => collectEs args a
  | .ite c t e, a => collectE e (collectE t (collectE c a))
  | .perform op x, a => collectE x { a with ops := addU op a.ops }
  | .fail m, a => { a with strs := addU m a.strs }
def collectEs : List IRExpr → Acc → Acc
  | [], a => a
  | e :: es, a => collectEs es (collectE e a)
end

/-! ## Data layout -/

def le32 (n : Nat) : List UInt8 :=
  [(n % 256).toUInt8, (n / 256 % 256).toUInt8, (n / 65536 % 256).toUInt8, (n / 16777216 % 256).toUInt8]

def align8 (n : Nat) : Nat := (n + 7) / 8 * 8

/-- The box of a string literal (padded to 8 bytes). -/
def strBox (s : String) : List UInt8 :=
  let bs := s.toUTF8.data.toList
  let raw := le32 kStr ++ le32 bs.length ++ le32 s.length ++ bs
  raw ++ List.replicate (align8 raw.length - raw.length) 0

/-- Addresses and bytes of the string boxes, starting at `addr`. -/
def layoutStrs : List String → Nat → List (String × Nat) × List UInt8 × Nat
  | [], addr => ([], [], addr)
  | s :: ss, addr =>
    let b := strBox s
    let (tab, bytes, next) := layoutStrs ss (addr + b.length)
    ((s, addr) :: tab, b ++ bytes, next)

def constBoxes : List UInt8 :=
  List.replicate 8 0 ++ le32 kUnit ++ le32 0 ++ le32 kBool ++ le32 0 ++ le32 kBool ++ le32 1

/-! ## Modules -/

/-- What the host side needs to know about a generated module. -/
structure Info where
  /-- Interned constructor type names (type id = position). -/
  tys : List TypeId
  /-- Effect operations; import `i` is `noema.perform.<ops[i]>`. -/
  ops : List EffId
  heapStart : Nat
  deriving Inhabited

def mkBody (cx : Cx) (firstTemp : Nat) (baseLocals : List ValType) (ty : Nat) (e : IRExpr) : Func :=
  let (code, n) := (genE cx e).run firstTemp
  ⟨ty, baseLocals ++ List.replicate (n - firstTemp) .i32, code⟩

def genWasmInfo (prog : IRProgram) : Module × Info :=
  let acc0 : Acc := ⟨fixedMsgs, [], []⟩
  let acc1 := prog.funs.foldl (fun a (f : IRFun) => collectE f.body a) acc0
  let acc2 := prog.globals.foldl (fun a (g : IRGlobal) => collectE g.body a) acc1
  let acc := collectE prog.entry acc2
  let (strTab, strBytes, strEnd) := layoutStrs acc.strs strBase
  let heapStart := align8 strEnd
  let cx : Cx := ⟨acc.ops.length, acc.ops, strTab, acc.tys, prog.funs.length, prog.globals.length⟩
  let imports := acc.ops.map fun op => (⟨importModule, importName op, tII⟩ : Import)
  let rtFuncs := rtAll.map (rtFunc cx)
  let funFuncs := prog.funs.map fun (f : IRFun) => mkBody cx 1 [] tII f.body
  let globFuncs := prog.globals.map fun (g : IRGlobal) => mkBody cx 1 [.i32] tI g.body
  let mainF := mkBody cx 1 [.i32] tI prog.entry
  let nFuns := prog.funs.length
  let m : Module := {
    types := typeTable
    imports
    funcs := rtFuncs ++ funFuncs ++ globFuncs ++ [mainF]
    table := some ⟨nFuns, some nFuns⟩
    mem := some ⟨heapStart / pageSize + 1, none⟩
    globals := [⟨.i32, true, .i32 (UInt32.ofNat heapStart)⟩, ⟨.i32, true, .i32 0⟩, ⟨.i32, true, .i32 0⟩]
    exports := [⟨"main", .func, cx.mainIdx⟩, ⟨"memory", .mem, 0⟩]
    elems := if nFuns = 0 then [] else [⟨0, (List.range nFuns).map (cx.funBase + ·)⟩]
    datas := [⟨0, constBoxes ++ strBytes⟩] }
  (m, ⟨acc.tys, acc.ops, heapStart⟩)

/-- The Wasm module of an IR program; its export `main : () → i32` evaluates the
entry expression and returns a pointer to the boxed result. -/
def genWasm (prog : IRProgram) : Module := (genWasmInfo prog).1

/-- Literals the backend represents (fixed-width integers other than `u64`, floats
and byte buffers have no box layout yet). -/
def litSupported : Lit → Bool
  | .int _ | .bool _ | .str _ | .unit | .u64 _ => true
  | _ => false

mutual
/-- Constructs of an IR expression outside the backend's subset. -/
def unsupportedE : IRExpr → List String
  | .lit l => if litSupported l then [] else [s!"literal of type {l.ty.fmt}"]
  | .prim p args =>
    (if allPrims.contains p then [] else [s!"primitive {reprStr p}"]) ++ unsupportedEs args
  | .app f x | .letE f x => unsupportedE f ++ unsupportedE x
  | .con _ _ args => unsupportedEs args
  | .case s alts => unsupportedE s ++ unsupportedEs alts
  | .ite c t e => unsupportedE c ++ unsupportedE t ++ unsupportedE e
  | .perform _ x => unsupportedE x
  | .var _ | .mkClo _ | .global _ | .fail _ => []
def unsupportedEs : List IRExpr → List String
  | [] => []
  | e :: es => unsupportedE e ++ unsupportedEs es
end

/-- Every construct of a program the backend does not support. -/
def unsupported (prog : IRProgram) : List String :=
  prog.funs.flatMap (fun f => unsupportedE f.body) ++
  prog.globals.flatMap (fun g => unsupportedE g.body) ++ unsupportedE prog.entry

/-- Code generation that refuses (structured error, at generation time) programs
using constructs outside the backend's subset: fixed-width integers other than
`u64`, floating point, byte buffers and foreign calls. -/
def genWasmChecked (prog : IRProgram) : Except String (Module × Info) :=
  match unsupported prog with
  | [] => .ok (genWasmInfo prog)
  | u :: _ => .error s!"unsupported in the wasm backend: {u}"

/-- The import names a generated module needs granted (one per effect operation). -/
def requiredImports (prog : IRProgram) : List String :=
  (genWasmInfo prog).2.ops.map fun op => importModule ++ "." ++ importName op

end Noema.Wasm.Gen

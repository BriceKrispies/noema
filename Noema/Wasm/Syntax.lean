/-!
# WebAssembly module syntax (the subset used by the Noema backend)

A WebAssembly 1.0 (MVP) module restricted to what `Noema.Wasm.Gen` emits:

* value types `i32`, `i64`, `f32`, `f64` (no reference types, no SIMD);
* function types with at most one result (no multi-value);
* function imports only (no imported tables, memories or globals);
* at most one table (`funcref`, filled by active element segments) and at most one
  memory, both defined in the module; mutable and immutable `i32`/`i64` globals;
* function/memory/global exports; active data segments with constant offsets.

**Instructions are flat.**  Structured control (`block`, `loop`, `if`) appears exactly
as in the binary format: a `block bt` / `loop bt` / `if_ bt` opener, an optional
`else_`, and an `end_`.  A function body is the instruction sequence *without* its
final `end` (the encoder appends it, the decoder strips it).  Keeping `Instr` a flat,
non-recursive inductive gives derived (non-`partial`) `DecidableEq`/`Repr`; matching
of openers and `end_`s is checked by `Noema.Wasm.Valid` and precomputed by
`Noema.Wasm.Interp`.

Memory instructions keep only their static `offset`; the alignment hint is fixed to
the natural alignment by the encoder and ignored by the decoder (it has no semantic
effect in Wasm).
-/
namespace Noema.Wasm

inductive ValType where
  | i32
  | i64
  | f32
  | f64
  deriving DecidableEq, Repr, Inhabited

structure FuncType where
  params : List ValType
  results : List ValType
  deriving DecidableEq, Repr, Inhabited

/-- Block types: no result or a single value result. -/
inductive BlockType where
  | empty
  | val (t : ValType)
  deriving DecidableEq, Repr, Inhabited

def BlockType.results : BlockType → List ValType
  | .empty => []
  | .val t => [t]

/-- Integer binary operators (shared by `i32` and `i64`). -/
inductive IBinOp where
  | add | sub | mul | divS | divU | remS | remU | and | or | xor | shl | shrS | shrU
  deriving DecidableEq, Repr, Inhabited

/-- Integer comparison operators (shared by `i32` and `i64`). -/
inductive IRelOp where
  | eq | ne | ltS | ltU | gtS | gtU | leS | leU | geS | geU
  deriving DecidableEq, Repr, Inhabited

/-- Float binary operators (`add sub mul div`; `min`/`max`/`copysign` are not used). -/
inductive FBinOp where
  | add | sub | mul | div
  deriving DecidableEq, Repr, Inhabited

/-- Float unary operators. -/
inductive FUnOp where
  | abs | neg | sqrt
  deriving DecidableEq, Repr, Inhabited

/-- Float comparison operators. -/
inductive FRelOp where
  | eq | ne | lt | gt | le | ge
  deriving DecidableEq, Repr, Inhabited

inductive Instr where
  | unreachable
  | nop
  | block (bt : BlockType)
  | loop (bt : BlockType)
  | if_ (bt : BlockType)
  | else_
  | end_
  | br (l : Nat)
  | brIf (l : Nat)
  | return_
  | call (f : Nat)
  /-- `call_indirect` through table 0 with expected type index `ty`. -/
  | callIndirect (ty : Nat)
  | drop
  | select
  | localGet (i : Nat)
  | localSet (i : Nat)
  | localTee (i : Nat)
  | globalGet (i : Nat)
  | globalSet (i : Nat)
  | i32Load (off : Nat)
  | i64Load (off : Nat)
  | i32Load8u (off : Nat)
  | i32Load16u (off : Nat)
  | i32Store (off : Nat)
  | i64Store (off : Nat)
  | i32Store8 (off : Nat)
  | i32Store16 (off : Nat)
  | memorySize
  | memoryGrow
  | i32Const (v : UInt32)
  | i64Const (v : UInt64)
  | i32Eqz
  | i32Rel (op : IRelOp)
  | i32Bin (op : IBinOp)
  | i64Eqz
  | i64Rel (op : IRelOp)
  | i64Bin (op : IBinOp)
  | i32WrapI64
  | i64ExtendI32s
  | i64ExtendI32u
  /-- Constants are IEEE bit patterns. -/
  | f32Const (v : UInt32)
  | f64Const (v : UInt64)
  | f32Rel (op : FRelOp)
  | f64Rel (op : FRelOp)
  | f32Un (op : FUnOp)
  | f64Un (op : FUnOp)
  | f32Bin (op : FBinOp)
  | f64Bin (op : FBinOp)
  /-- `f32.convert_i64_s`, `f64.convert_i64_s`. -/
  | f32ConvertI64s
  | f64ConvertI64s
  | f32DemoteF64
  | f64PromoteF32
  | i32ReinterpretF32
  | i64ReinterpretF64
  | f32ReinterpretI32
  | f64ReinterpretI64
  /-- Non-trapping float-to-int conversions (`0xFC 2/3/6/7`; saturating, NaN gives 0). -/
  | i32TruncSatF64 (signed : Bool)
  | i64TruncSatF64 (signed : Bool)
  deriving DecidableEq, Repr, Inhabited

/-- Runtime values (also used for constant global initialisers). -/
inductive Val where
  | i32 (v : UInt32)
  | i64 (v : UInt64)
  /-- IEEE-754 bit patterns. -/
  | f32 (v : UInt32)
  | f64 (v : UInt64)
  deriving DecidableEq, Repr, Inhabited

def Val.type : Val → ValType
  | .i32 _ => .i32
  | .i64 _ => .i64
  | .f32 _ => .f32
  | .f64 _ => .f64

def Val.zero : ValType → Val
  | .i32 => .i32 0
  | .i64 => .i64 0
  | .f32 => .f32 0
  | .f64 => .f64 0

structure Limits where
  min : Nat
  max : Option Nat
  deriving DecidableEq, Repr, Inhabited

/-- A function import `module.name` of type `types[typeIdx]`. -/
structure Import where
  module : String
  name : String
  typeIdx : Nat
  deriving DecidableEq, Repr, Inhabited

/-- The name an import is granted under: `module.name`. -/
def Import.fullName (i : Import) : String := i.module ++ "." ++ i.name

structure Func where
  typeIdx : Nat
  /-- Declared locals (after the parameters), expanded one entry per local. -/
  locals : List ValType
  body : List Instr
  deriving DecidableEq, Repr, Inhabited

structure Global where
  ty : ValType
  mutable : Bool
  init : Val
  deriving DecidableEq, Repr, Inhabited

inductive ExportKind where
  | func | table | mem | global
  deriving DecidableEq, Repr, Inhabited

structure Export where
  name : String
  kind : ExportKind
  idx : Nat
  deriving DecidableEq, Repr, Inhabited

/-- Active element segment for table 0 at constant offset. -/
structure Elem where
  offset : Nat
  funcs : List Nat
  deriving DecidableEq, Repr, Inhabited

/-- Active data segment for memory 0 at constant offset. -/
structure Data where
  offset : Nat
  bytes : List UInt8
  deriving DecidableEq, Repr, Inhabited

structure Module where
  types : List FuncType := []
  imports : List Import := []
  funcs : List Func := []
  table : Option Limits := none
  mem : Option Limits := none
  globals : List Global := []
  exports : List Export := []
  elems : List Elem := []
  datas : List Data := []
  deriving DecidableEq, Repr, Inhabited

/-- Type of function index `f` in the function index space (imports first). -/
def Module.funcType? (m : Module) (f : Nat) : Option FuncType :=
  if f < m.imports.length then
    match m.imports[f]? with
    | some i => m.types[i.typeIdx]?
    | none => none
  else
    match m.funcs[f - m.imports.length]? with
    | some fn => m.types[fn.typeIdx]?
    | none => none

def Module.numFuncs (m : Module) : Nat := m.imports.length + m.funcs.length

/-- Wasm page size in bytes. -/
def pageSize : Nat := 65536

end Noema.Wasm

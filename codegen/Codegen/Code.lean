import Codegen.Text
/-!
# `Codegen.Code`: a target-neutral model of emitted programs

The structured form every emitter produces and every target printer consumes (C now;
TypeScript, Rust and others later: `docs/design/c-emitter.md` §3).  It is a first-order,
explicitly typed, control-flow-graph program:

* **types** `Ty`: fixed-width signed/unsigned integers, IEEE binary32/64, one byte-addressed
  pointer type, `void`; and (WG-6274) `agg name`, a named aggregate declared by a
  `Decl.aggregate`, and `fn params ret`, a function value (a code address, as `ptr` in memory);
* **expressions** `Ex` are pure except `call` and `load`; every operation names the type it
  works at, so no printer has to infer types, and each operator's meaning is fixed here, not by
  a target (integer arithmetic wraps; `div`/`rem` truncate and are never applied to a zero divisor
  or to `MIN / -1` by a well-formed program; `shl`/`shr` amounts are below the width; `shr` is
  arithmetic exactly when the type is signed; float operations are IEEE round-to-nearest with
  no contraction; `conv` converts a value; `bitcast` reinterprets bits; `sat` is truncating,
  saturating float-to-integer with NaN to 0; comparisons give 0/1 at `uint 8`, `ne` on floats is
  unordered-or-unequal and the orderings are ordered);
* **statements** `St` and **blocks**: a function is a list of labelled blocks, each ending in a
  jump, a branch, a switch, a return or `unreachable`.  A target with `goto` prints labels; a
  target without it (TypeScript, Rust) prints a dispatch loop over the labels or structures the
  graph first (design note §3.3).
* **structured control flow** (WG-6274): `ite`, `sw` (a switch with per-arm statement lists and a
  default) and `loop` with `brk` / `cont`, which name their loop by its label.  Structured
  statements may mix with labelled blocks.
* **aggregates and function values** (WG-6274): `mkAgg` builds an aggregate from its fields in
  declaration order, `field` selects one by name, `load` / `store` at an aggregate type move its
  bytes, `funcRef` takes the address of a module function and `callInd` calls a function value.
* **sums, records and arrays** (WG-6501): value types with no address and no layout.  A record is an aggregate
  (`agg`, `mkAgg`, `field`); `sum name` is declared by `Decl.sum` and built by `mkSum`; `cases` is its only
  elimination.  `array t` is built by `mkArr`, measured by `arrLen`, read by `arrGet` and updated by `arrSet` and
  `arrPush`, which return a new array.  A target that has only byte-addressed memory (C) lists none of them
  and refuses them as `unlisted`.
* **declarations** `Decl`: function definitions, external functions and data, byte data.

Names (`String`) are target identifiers chosen by the producer; `link` names are the symbol
names the object file must carry, which a printer emits verbatim where its target allows
(C: `__asm__` labels).
-/
namespace Codegen

inductive Ty where
  | sint : Nat → Ty
  | uint : Nat → Ty
  | float : Nat → Ty
  | ptr : Ty
  | void : Ty
  /-- A named aggregate, declared by `Decl.aggregate` before its first use. -/
  | agg : String → Ty
  /-- A function value: parameter types and result. -/
  | fn : List Ty → Ty → Ty
  /-- A named sum type (WG-6501): one of several constructors, each with positional fields, declared by
  `Decl.sum` before its first use.  A value type: no address, no layout. -/
  | sum : String → Ty
  /-- An array of `t` (WG-6501): a value of any length; copied on update, indexed from 0.  No address, no layout. -/
  | array : Ty → Ty
  /-- Text (WG-6697): a sequence of Unicode scalar values, held as UTF-8; immutable, no address, no layout. -/
  | str : Ty
  /-- The unbounded integer of the kernel (WG-6697), see `BigOp`. -/
  | big : Ty
  /-- A closure (WG-6697): a function value that carries captured values, built by `mkClo` and called by
  `callClo`; parameter types and result.  Unlike `fn` it is not a code address. -/
  | clo : List Ty → Ty → Ty

inductive BinOp where
  | add | sub | mul | div | rem | band | bor | bxor | shl | shr

/-- Operations on text (WG-6697).  Offsets and lengths are bytes of the UTF-8 encoding, as `uint 64`.
`cat a b`; `eq a b` and `lt a b` (the order of the UTF-8 bytes, which is the order of the code points) give
0/1 at `uint 8`; `len a` is the number of Unicode scalar values and `byteLen a` the number of bytes (`uint 64`);
`byteAt a i` is a byte (`uint 8`, traps when `i` is not below the length); `boundary a i` is 1 when `i` is at most
the length and on a character boundary; `slice a off len` is the text of those bytes (traps unless the range is
inside and both ends are boundaries); `ofSint e` and `ofUint e` are the decimal text of a `sint 128` / `uint 128`;
`quote a` is the JSON string literal of `a` (quotes, backslash, newline, return, tab, other controls as `\u00XX`). -/
inductive StrOp where
  | cat | eq | lt | len | byteLen | byteAt | boundary | slice | ofSint | ofUint | quote
  /-- Whether an array of `uint 8` is valid UTF-8, as 0 or 1 at `uint 8`. -/
  | validUtf8
  /-- Decode an array of `uint 8` as UTF-8. The caller checks `validUtf8` before decoding. -/
  | ofBytes
  /-- Two lowercase hexadecimal digits per byte, in array order, without quotes. -/
  | hexBytes

/-- Operations on `Ty.big` values.  `lit s` is the integer of the decimal text `s`; `add sub mul neg`; `ediv` and `emod`
are Euclidean (the remainder is never negative; a zero divisor is the caller's check); `lt le eq` give a `uint 8`;
`ofS` and `ofU` embed a `sint 128` / `uint 128`; `toS` is the low 128 bits as a `sint 128` (exact when the value fits);
`dec` is the decimal text; `ofFloat` truncates a finite `float 64` toward zero; `toF32` and `toF64` round to nearest even. -/
inductive BigOp where
  | lit | add | sub | mul | neg | ediv | emod | lt | le | eq | ofS | ofU | toS | dec | ofFloat | toF32 | toF64

inductive CmpOp where
  | eq | ne | lt | le | gt | ge | ord | uno

inductive Ex where
  | var : String → Ex
  /-- An integer of type `ty` given by its bit pattern (below `2^bits`). -/
  | int : Ty → Nat → Ex
  /-- A float of `bits` width given by its IEEE bit pattern. -/
  | floatBits : Nat → Nat → Ex
  | bin : BinOp → Ty → Ex → Ex → Ex
  | cmp : CmpOp → Ty → Ex → Ex → Ex
  | bnot : Ty → Ex → Ex
  /-- `conv to from e`: the value of `e` (of type `from`) converted to `to`. -/
  | conv : Ty → Ty → Ex → Ex
  | bitcast : Ty → Ty → Ex → Ex
  | sat : Ty → Ty → Ex → Ex
  | sqrt : Ty → Ex → Ex
  | load : Ty → Ex → Ex
  /-- `offset base bytes`: address arithmetic that wraps (no object bounds). -/
  | offset : Ex → Ex → Ex
  | addr : String → Ex
  | call : String → List Ex → Ex
  | select : Ex → Ex → Ex → Ex
  /-- The address of a module function, by its C name (a value of type `fn`). -/
  | funcRef : String → Ex
  /-- `callInd fty f args`: a call of the function value `f` at its signature `fty` (a `Ty.fn`). -/
  | callInd : Ty → Ex → List Ex → Ex
  /-- An aggregate value of type `agg name`, from its fields in declaration order. -/
  | mkAgg : String → List Ex → Ex
  /-- Field `name` of an aggregate value. -/
  | field : Ex → String → Ex
  /-- `mkSum ty ctor fields` (WG-6501): the value of the sum type `ty` built by constructor `ctor` from its fields
  in declaration order. -/
  | mkSum : String → String → List Ex → Ex
  /-- `mkArr t elems` (WG-6501): the array of element type `t` with these elements. -/
  | mkArr : Ty → List Ex → Ex
  /-- The length of an array, as `uint 64`. -/
  | arrLen : Ex → Ex
  /-- `arrGet t a i` (WG-6501): element `i` (a `uint 64`) of the array `a` of `t`; an index at or past the length
  traps. -/
  | arrGet : Ty → Ex → Ex → Ex
  /-- `arrSet t a i v`: the array `a` with element `i` replaced by `v`; `a` itself is unchanged.  An index at or
  past the length traps. -/
  | arrSet : Ty → Ex → Ex → Ex → Ex
  /-- `arrPush t a v`: the array `a` with `v` appended; `a` itself is unchanged. -/
  | arrPush : Ty → Ex → Ex → Ex
  /-- `arrMake t n v` fills an array with `n` copies of `v`. Counts and offsets are uint 64. -/
  | arrMake : Ty → Ex → Ex → Ex
  /-- `arrSlice t a off n` copies `n` elements starting at `off`. An invalid range traps. -/
  | arrSlice : Ty → Ex → Ex → Ex → Ex
  /-- `arrConcat t a b` appends all of `b` to `a`, preserving both input values. -/
  | arrConcat : Ty → Ex → Ex → Ex
  /-- A text literal (WG-6697). -/
  | strLit : String → Ex
  /-- An operation on text (WG-6697), see `StrOp`. -/
  | strOp : StrOp → List Ex → Ex
  /-- An operation on unbounded integers (WG-6697), see `BigOp`. -/
  | bigOp : BigOp → List Ex → Ex
  /-- `recUpd name base fields` (WG-6697): the record `base` of the aggregate `name` with the named fields
  replaced; the other fields keep `base`'s values and `base` itself is unchanged. -/
  | recUpd : String → Ex → List (String × Ex) → Ex
  /-- `mkClo cty f caps` (WG-6697): the closure of type `cty` (a `Ty.clo`) that calls the module function `f` with
  the values `caps` (evaluated now) followed by its own arguments. -/
  | mkClo : Ty → String → List Ex → Ex
  /-- `callClo cty f args` (WG-6697): call of the closure `f` of type `cty` (a `Ty.clo`). -/
  | callClo : Ty → Ex → List Ex → Ex

/-- A switch arm: the case's bit pattern at the scrutinee's type, and its target. -/
inductive Arm where
  | mk : Nat → String → Arm

inductive St where
  | set : String → Ex → St
  | store : Ty → Ex → Ex → St
  | eval : Ex → St
  | copyBytes : Ex → Ex → Nat → St
  | zeroBytes : Ex → Nat → St
  /-- `trap c e`: when `c` is non-zero, evaluate `e`, which does not return. -/
  | trap : Ex → Ex → St
  | goto : String → St
  | branch : Ex → String → String → St
  | switch : Ty → Ex → List Arm → String → St
  | ret : Ex → St
  | retVoid : St
  | unreachable : St
  /-- `ite c t e`: `t` when `c` is non-zero, else `e`. -/
  | ite : Ex → List St → List St → St
  /-- `sw ty e arms default`: a structured switch on the bit pattern of `e` at `ty`; each arm is
  its case's bit pattern and its statements (nested through `Prod`, which the ingest subset takes). -/
  | sw : Ty → Ex → List (Nat × List St) → List St → St
  /-- `loop label body`: repeats `body` until `brk label`; `cont label` starts the next round. -/
  | loop : String → List St → St
  | brk : String → St
  | cont : String → St
  /-- `cases ty e arms default` (WG-6501): inspect the sum value `e` of the sum type `ty`.  The arm whose constructor
  built it runs after its fields are assigned, in order, to the arm's local variables (`""` ignores a field); when no
  arm matches, `default` runs. -/
  | cases : String → Ex → List (String × List String × List St) → List St → St
  /-- `fail msg` (WG-6697): the program ends with the structured failure `msg` (a `str`): it writes its outcome
  line and exits with the failure's exit code.  Not a trap: the message is the program's observable answer. -/
  | fail : Ex → St

inductive Block where
  | mk : String → List St → Block

inductive Var where
  | mk : String → Ty → Var

/-- A stack object: name, size and alignment in bytes. -/
inductive Slot where
  | mk : String → Nat → Nat → Slot

inductive Func where
  /-- name, link name, result, parameters, locals, stack objects, entry label, blocks. -/
  | mk : String → String → Ty → List Var → List Var → List Slot → String → List Block → Func

inductive Decl where
  | func : Func → Decl
  /-- name, link name, result, parameter types. -/
  | externFunc : String → String → Ty → List Ty → Decl
  /-- name, link name. -/
  | externData : String → String → Decl
  /-- name, link name, bytes, alignment, mutable. -/
  | data : String → String → List Nat → Nat → Bool → Decl
  /-- A note for the reader of the output (a refusal, a provenance line). -/
  | note : String → Decl
  /-- A named aggregate type: its name and its fields (name, type) in order; declared before use. -/
  | aggregate : String → List (String × Ty) → Decl
  /-- A named sum type (WG-6501): its name and its constructors (name, field types) in order; declared before use. -/
  | sum : String → List (String × List Ty) → Decl

/-- A unit of output: what one file holds. -/
inductive Module where
  | mk : List Decl → Module

/-- The number of bits of an integer or float type (pointers: 64). -/
def Ty.bits : Ty → Nat
  | .sint b => b
  | .uint b => b
  | .float b => b
  | .ptr => 64
  | .void => 0
  | .agg _ => 0
  | .fn _ _ => 64
  | .sum _ => 0
  | .array _ => 0
  | .str => 0
  | .big => 0
  | .clo _ _ => 0

/-- `2^n`, by repeated doubling (the subset has no `Nat.pow` primitive). -/
def pow2 : Nat → Nat
  | 0 => 1
  | n + 1 => 2 * pow2 n

/-- An integer's bit pattern at `bits` width (two's complement for negative values). -/
def wrapInt (bits : Nat) (v : Int) : Nat := Int.toNat (Int.emod v (Int.ofNat (pow2 bits)))

end Codegen

import Codegen.Text
/-!
# `Codegen.Code`: a target-neutral model of emitted programs

The structured form every emitter produces and every target printer consumes (C now;
TypeScript, Rust and others later: `docs/design/c-emitter.md` §3).  It is a first-order,
explicitly typed, control-flow-graph program:

* **types** `Ty`: fixed-width signed/unsigned integers, IEEE binary32/64, one byte-addressed
  pointer type, `void`;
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

inductive BinOp where
  | add | sub | mul | div | rem | band | bor | bxor | shl | shr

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

/-- `2^n`, by repeated doubling (the subset has no `Nat.pow` primitive). -/
def pow2 : Nat → Nat
  | 0 => 1
  | n + 1 => 2 * pow2 n

/-- An integer's bit pattern at `bits` width (two's complement for negative values). -/
def wrapInt (bits : Nat) (v : Int) : Nat := Int.toNat (Int.emod v (Int.ofNat (pow2 bits)))

end Codegen

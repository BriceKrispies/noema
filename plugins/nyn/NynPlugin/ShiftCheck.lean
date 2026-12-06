import NynPlugin.Lower
import Noema.Core.Num

/-!
# Differential check: nyn's shift lowering against the kernel's shift (WG-6273)

`NynPlugin.Lower.shift` and `NynPlugin.Lower.runtimeCheck` produce `Codegen` statements.  This
module evaluates those statements, with a small evaluator over the subset they use, on sampled
(value, count) pairs, and compares the outcome with the kernel's `IntWidth.binop` on the same
amount.  It runs at build time (`#guard`); a disagreement fails `lake build`.

What is compared, and why it is the right comparison:

* nyn's guard (`nyn-lowering/src/guards.rs`, spec §14 and §96) judges the count **as written**: at
  its own width, as an unsigned word, against the value's bit width.  So the lowered program traps
  exactly when the count, read unsigned at its own width, is at or above the value's width.
* the kernel (`Noema.IntWidth.binop`, `.shl`/`.shr`) traps exactly when the amount is outside
  `[0, bits)`.  The kernel has no mixed-width amounts: an amount that does not fit the value's width
  is out of range by definition, so it is compared as a trap.
* where neither traps, the lowered value must equal the kernel's value.

Counts are `uint` registers in `Lower` (nyn's emitters hold integers unsigned, `clsTy`), so the
signed reading of a count never reaches the guard; the check covers both the count widths
(8, 16, 32, 64) and the value widths of the kernel's `u8`, `u32`, `u64` (logical and left shifts)
and `i32`, `i64` (arithmetic right shifts, lowered as a signed shift of the same pattern).
-/
namespace NynPlugin.ShiftCheck

open Codegen


/-- The value of a `b`-bit pattern, read as two's complement when `signed`. -/
def sgn (signed : Bool) (b n : Nat) : Int :=
  if signed && 2 ^ (b - 1) ≤ n then (n : Int) - ((2 ^ b : Nat) : Int) else (n : Int)

/-- The `b`-bit pattern of an integer (wrapping). -/
def pat (b : Nat) (i : Int) : Nat := (i % ((2 ^ b : Nat) : Int)).toNat

def isSignedTy : Codegen.Ty → Bool
  | .sint _ => true
  | _ => false

abbrev Env := List (String × Nat)

/-- Evaluates a lowered expression over the subset `Lower` uses.  `none`: outside the subset, or a
shift at or above its width (undefined in the statement model). -/
def ev (env : Env) : Ex → Option Nat
  | .var n => env.lookup n
  | .int t v => some (pat t.bits v)
  | .bin op t a b =>
    match ev env a, ev env b with
    | some x, some y =>
      let bits := t.bits
      match op with
      | .add => some (pat bits ((x : Int) + (y : Int)))
      | .sub => some (pat bits ((x : Int) - (y : Int)))
      | .mul => some (pat bits ((x : Int) * (y : Int)))
      | .band => some (x &&& y)
      | .bor => some (x ||| y)
      | .bxor => some (x ^^^ y)
      | .shl => if y < bits then some (pat bits ((x : Int) * ((2 ^ y : Nat) : Int))) else none
      | .shr =>
        if y < bits then some (pat bits (Int.fdiv (sgn (isSignedTy t) bits x) ((2 ^ y : Nat) : Int)))
        else none
      | .div => none
      | .rem => none
    | _, _ => none
  | .cmp op t a b =>
    match ev env a, ev env b with
    | some x, some y =>
      let xi := sgn (isSignedTy t) t.bits x
      let yi := sgn (isSignedTy t) t.bits y
      match op with
      | .eq => some (if xi = yi then 1 else 0)
      | .ne => some (if xi = yi then 0 else 1)
      | .lt => some (if xi < yi then 1 else 0)
      | .le => some (if xi ≤ yi then 1 else 0)
      | .gt => some (if yi < xi then 1 else 0)
      | .ge => some (if yi ≤ xi then 1 else 0)
      | .ord => none
      | .uno => none
    | _, _ => none
  | .conv to fr e =>
    match ev env e with
    | some x => some (pat to.bits (sgn (isSignedTy fr) fr.bits x))
    | none => none
  | _ => none

/-- A statement's outcome: the environment it leaves, a trap, or outside the model. -/
inductive Res where
  | ok (env : Env)
  | trap
  | bad

def exec (env : Env) : St → Res
  | .set n e =>
    match ev env e with
    | some v => .ok ((n, v) :: env)
    | none => .bad
  | .trap c _ =>
    match ev env c with
    | some 0 => .ok env
    | some _ => .trap
    | none => .bad
  | _ => .bad

/-- Registers: `r0` the value (`wV` bits), `r1` the count (`cb` bits), `r2` the bound, `r3` the
destination (`wV` bits).  Every integer register is `uint`, as `Lower` declares them. -/
def ctxFor (wV cb : Nat) : Ctx :=
  .mk 0 #[.mk .int wV, .mk .int cb, .mk .int cb, .mk .int wV] #[] #[] #[] .none

/-- What one (value, count) pair does: a value, a trap, or outside the model. -/
inductive Outcome where
  | value (n : Nat)
  | trap
  deriving DecidableEq

/-- The lowered shift: guard first, then the shift, as `Lower` emits them. -/
def lowered (aux wV cb v n : Nat) : Option Outcome :=
  let c := ctxFor wV cb
  let env0 : Env := [("r0", v), ("r1", n), ("r2", wV)]
  match exec env0 (runtimeCheck c 2 none (some 1) (some 2)) with
  | .trap => some .trap
  | .bad => none
  | .ok _ =>
    match exec env0 (shift c aux 3 0 1) with
    | .ok env => (env.lookup "r3").map Outcome.value
    | .trap => some .trap
    | .bad => none

/-- The kernel's shift on the same amount.  An amount at or above the value's modulus has no
pattern at the value's width; it is out of range for the kernel, so it traps. -/
def kernel (kw : Noema.IntWidth) (op : Noema.IntOp) (v n : Nat) : Option Outcome :=
  if n < kw.modulus then
    match kw.binop op v n with
    | .ok r => some (.value r)
    | .error _ => some .trap
  else some .trap

/-- One pair: the lowered statements and the kernel agree, both defined. -/
def agrees (aux wV cb v n : Nat) (kw : Noema.IntWidth) (op : Noema.IntOp) : Bool :=
  decide (lowered aux wV cb v n = kernel kw op v n) && (lowered aux wV cb v n).isSome

def countSamples (cb : Nat) : List Nat :=
  let sampled := [0, 1, 2, 7, 8, 9, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 255, 256, 65535,
    65536, 2 ^ 31 - 1, 2 ^ 31, 2 ^ 32 - 1, 2 ^ 32, 2 ^ 32 + 1, 2 ^ 63, 2 ^ 64 - 1]
  if cb = 8 then List.range 256 else sampled.filter (· < 2 ^ cb)

def valueSamples (wV : Nat) : List Nat := [0, 1, 2 ^ (wV - 1), 2 ^ wV - 1, 2 ^ wV / 3]

/-- Every (value, count) pair of one lowering against one kernel width. -/
def sweep (aux wV : Nat) (kw : Noema.IntWidth) (op : Noema.IntOp) : Bool :=
  [8, 16, 32, 64].all fun cb =>
    (countSamples cb).all fun n =>
      (valueSamples wV).all fun v => agrees aux wV cb v n kw op

/-- The value widths the kernel has, each with its shift: logical and left shifts on unsigned
patterns, arithmetic right shifts on signed ones. -/
def allAgree : Bool :=
  sweep 0 8 .u8 .shl && sweep 0 32 .u32 .shl && sweep 0 64 .u64 .shl &&
  sweep 1 8 .u8 .shr && sweep 1 32 .u32 .shr && sweep 1 64 .u64 .shr &&
  sweep 2 32 .i32 .shr && sweep 2 64 .i64 .shr

#guard allAgree

end NynPlugin.ShiftCheck

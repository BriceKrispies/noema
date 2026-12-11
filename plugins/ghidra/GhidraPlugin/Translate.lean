import GhidraPlugin.Export
import Noema.Core.Check
import Noema.Core.Machine
import Std.Data.HashSet
import Std.Data.HashMap
/-!
# Raw P-code to kernel definitions (WG-6578)

The translation of the dialect `ghidra-pcode` to layer 3. Every rule is mechanical, per P-code operation; a shape
the rules do not cover is a named refusal for the whole function, never an approximation.

**State.** One kernel value: a `bytes` buffer `S`. It holds the register file at the offsets Ghidra's language gives
(`R<offset>.<size>` is bytes `[offset, offset+size)` of `S`, so a write to `EAX` changes the low half of `RAX`, as in
SLEIGH) followed by the memory regions of the `Layout`. Flags, registers and memory are explicit; a function is a
state transition `bytes -> bytes`. A `unique` varnode is an instruction-local temporary, a kernel `let`.

**Memory model.** `ghidra.off : u64 -> int` maps a virtual address to an offset in `S` through the layout's regions
(address, size, state offset); an address in no region is the structured failure `unmapped address`. A read or write
that crosses the end of a region is not detected (the next region's bytes are read); this is a stated limit.

**Definitions.** One definition per instruction, `ghidra.insn:<address>`: it runs the instruction's operations and
continues with the next instruction (`app (ref ghidra.insn:<next>) S`), a branch target, or ends with `S` at a
`RETURN`. `CALL` applies the callee's definition `ghidra.fn:<entry>` to the state and continues; the return address
pushed and popped by the instruction's own P-code. An unconditional `BRANCH` to the entry of another function in
the export is a tail call: it applies that function's definition to the state and returns the result as this
function's result, with no continuation; in the second pass a target whose function was not translated is the
effect `ghidra.call` in tail position, named `effect:<target>` like a `CALL`. A branch to any other address
outside this function is refused (`branch-out-of-function:<target>`). A function `ghidra.fn:<entry>` is its first
instruction.

**Rules** (`ghidra-pcode.<rule>`): `copy`, `int`, `bool`, `compare`, `shift`, `carry`, `convert` (zext, sext, piece,
subpiece), `popcount`, `float`, `memory` (load, store), `flow` (branch, cbranch, call, return).
-/
namespace GhidraPlugin.Translate

open Noema GhidraPlugin.Export

abbrev Env := List String

/-- A memory region: virtual base, size in bytes, offset of its first byte in the state buffer. -/
structure Region where
  base : Nat
  size : Nat
  stOff : Nat
  deriving Repr

structure Layout where
  /-- bytes of the register file: every register varnode ends at or before this offset -/
  regs : Nat
  regions : List Region
  deriving Repr

/-- The state size in bytes. -/
def Layout.total (l : Layout) : Nat := l.regions.foldl (fun m r => max m (r.stOff + r.size)) l.regs

def hex (n : Nat) : String := hexStr n

def insnId (a : Nat) : DefId := "ghidra.insn:" ++ hex a
def fnId (a : Nat) : DefId := "ghidra.fn:" ++ hex a
def offId : DefId := "ghidra.off"

/-- The one effect of the translation: control passes to code the translation does not hold (an import, a refused
function, an indirect call target). Its argument is the state with `RIP` set to the target; its result is the state
after the call returns. -/
def callEff : EffId := "ghidra.call"
def fx : List EffId := [callEff]
def ripOff : Nat := 0x288
def callEffDecl : EffDecl := { arg := .bytes, res := .bytes }
def fnTy : Ty := .arrow .bytes fx .bytes

/-- `perform ghidra.call (S with RIP := target)`. -/
def effectCall (s target : Expr) : Expr :=
  .perform callEff (.prim (.bytesSet (.int .u64)) [s, .lit (.int ripOff), target])

abbrev R := Except String

/-! ## Widths -/

def wOf (size : Nat) : R IntWidth :=
  match size with
  | 1 => .ok .u8 | 2 => .ok .u16 | 4 => .ok .u32 | 8 => .ok .u64 | 16 => .ok .u128
  | n => .error s!"varnode-size:{n}"

def sg : IntWidth → IntWidth
  | .u8 => .i8 | .u16 => .i16 | .u32 => .i32 | .u64 => .i64 | .u128 => .i128
  | w => w

def bitsOf (w : IntWidth) : Nat := w.bits

def fwOf (size : Nat) : R FloatWidth :=
  match size with
  | 4 => .ok .f32 | 8 => .ok .f64 | n => .error s!"float-size:{n}"

/-! ## Expression helpers -/

def lit (w : IntWidth) (n : Nat) : Expr := .lit (w.lit n)
def bin (op : IntOp) (w : IntWidth) (a b : Expr) : Expr := .prim (.iBin op w) [a, b]
def conv (s d : IntWidth) (a : Expr) : Expr := if s == d then a else .prim (.iConv s d) [a]
def cmp (op : NumCmp) (w : IntWidth) (a b : Expr) : Expr := .prim (.iCmp op w) [a, b]
def b2 (e : Expr) : Expr := .ite e (lit .u8 1) (lit .u8 0)

/-- Zero-extend or truncate between unsigned widths. -/
def resize (s d : IntWidth) (a : Expr) : Expr := conv s d a
/-- Sign-extend `a` of width `s` to `d` (both unsigned in the state). -/
def sext (s d : IntWidth) (a : Expr) : Expr := conv (sg d) d (conv (sg s) (sg d) (conv s (sg s) a))
def toS (w : IntWidth) (a : Expr) : Expr := conv w (sg w) a
def fromS (w : IntWidth) (a : Expr) : Expr := conv (sg w) w a

/-! ## The environment -/

def lookup (env : Env) (n : String) : R Nat :=
  match env.findIdx? (· == n) with
  | some i => .ok i
  | none => .error s!"unbound:{n}"

def stateVar (env : Env) : R Expr := do .ok (.var (← lookup env "S"))

def uname (v : Vn) : String := "u" ++ hex v.off ++ "." ++ toString v.size

/-- Address of a `LOAD`/`STORE` pointer to a state offset. -/
def addrOff (a : Expr) : Expr := .app (.ref offId []) a

/-- `u<hex>.<size>` back to its offset and size. -/
def parseU (n : String) : Option (Nat × Nat) :=
  match (n.drop 1).toString.splitOn "." with
  | [o, z] => match parseHex o, parseDec z with
    | some a, some b => some (a, b)
    | _, _ => none
  | _ => none

/-- The newest binding of the environment that overlaps the temporary: it must hold all of it (a temporary is
read through the value written last, its low or inner bytes when the read is narrower). -/
def readUnique (env : Env) (v : Vn) : R Expr := do
  let w ← wOf v.size
  let mut i := 0
  for n in env do
    if n.startsWith "u" then
      match parseU n with
      | some (bo, bs) =>
        if bo < v.off + v.size && v.off < bo + bs then
          if bo ≤ v.off && v.off + v.size ≤ bo + bs then
            if bo == v.off && bs == v.size then return .var i
            let w' ← wOf bs
            let sh := if v.off == bo then .var i else bin .shr w' (.var i) (lit w' (8 * (v.off - bo)))
            return resize w' w sh
          else throw "partial-unique-overlap"
      | none => pure ()
    i := i + 1
  throw s!"unbound:{uname v}"

/-- A read of an input varnode. -/
def readVn (env : Env) (v : Vn) : R Expr := do
  let w ← wOf v.size
  match v.space with
  | .const => .ok (lit w v.off)
  | .uniq => readUnique env v
  | .reg => .ok (.prim (.bytesGet (.int w)) [← stateVar env, .lit (.int v.off)])
  | .ram => .ok (.prim (.bytesGet (.int w)) [← stateVar env, addrOff (lit .u64 v.off)])
  | .other n => .error s!"space:{n}"

/-- The translation of a sequence: the expression, the call targets, the rules used. -/
abbrev Tr := Expr × List Nat × List String

/-- Bind the value of an output varnode and continue. -/
def writeVn (env : Env) (v : Vn) (val : Expr) (k : Env → R Tr) : R Tr := do
  let w ← wOf v.size
  match v.space with
  | .uniq =>
    let (b, cs, rs) ← k (uname v :: env)
    .ok (.letE val b, cs, rs)
  | .reg =>
    let st : Expr := .prim (.bytesSet (.int w)) [← stateVar env, .lit (.int v.off), val]
    let (b, cs, rs) ← k ("S" :: env)
    .ok (.letE st b, cs, rs)
  | .const => .error "write-to-const"
  | .ram =>
    let st : Expr := .prim (.bytesSet (.int w)) [← stateVar env, addrOff (lit .u64 v.off), val]
    let (b, cs, rs) ← k ("S" :: env)
    .ok (.letE st b, cs, rs)
  | .other n => .error s!"space:{n}"

/-- Where the regions of the layout sit: the address-to-offset definition. -/
def offDecl (l : Layout) : DefDecl :=
  let rec go : List Region → Expr
    | [] => .fail .int "unmapped address"
    | r :: rest =>
      let d := bin .sub .u64 (.var 0) (lit .u64 r.base)
      .ite (cmp .lt .u64 d (lit .u64 r.size))
        (.prim .intAdd [.prim (.iToInt .u64) [bin .sub .u64 (.var 0) (lit .u64 r.base)], .lit (.int r.stOff)])
        (go rest)
  { params := 0, ty := .arrow .u64 [] .int, body := .fn .u64 [] .int (go l.regions) }

/-! ## Operations -/

/-- A float-to-u8 flag from a bool expression. -/
def flag (e : Expr) : Expr := b2 e

/-- The kernel expression of a pure value operation on already-read inputs (`es`, `vs` the input varnodes), for an
output of `osize` bytes. -/
def valueOp (name : String) (vs : Array Vn) (es : Array Expr) (osize : Nat) : R (Expr × String) := do
  let a0 := es[0]?
  let a1 := es[1]?
  let s0 := vs[0]?.map (·.size)
  let s1 := vs[1]?.map (·.size)
  let wo ← wOf osize
  let two (f : IntWidth → Expr → Expr → Expr) (rule : String) : R (Expr × String) := do
    match a0, a1, s0, s1 with
    | some x, some y, some n0, some n1 =>
      let w ← wOf n0
      if n0 != n1 then .error s!"size-mismatch:{name}" else .ok (f w x y, rule)
    | _, _, _, _ => .error s!"arity:{name}"
  let one (f : IntWidth → Expr → Expr) (rule : String) : R (Expr × String) := do
    match a0, s0 with
    | some x, some n0 => .ok (f (← wOf n0) x, rule)
    | _, _ => .error s!"arity:{name}"
  match name with
  | "COPY" => one (fun _ x => x) "copy"
  | "INT_ADD" => two (fun w x y => bin .add w x y) "int"
  | "INT_SUB" => two (fun w x y => bin .sub w x y) "int"
  | "INT_MULT" => two (fun w x y => bin .mul w x y) "int"
  | "INT_AND" => two (fun w x y => bin .and w x y) "int"
  | "INT_OR" => two (fun w x y => bin .or w x y) "int"
  | "INT_XOR" => two (fun w x y => bin .xor w x y) "int"
  | "INT_DIV" => two (fun w x y => bin .div w x y) "int"
  | "INT_REM" => two (fun w x y => bin .rem w x y) "int"
  | "INT_SDIV" => two (fun w x y => fromS w (bin .div (sg w) (toS w x) (toS w y))) "int"
  | "INT_SREM" => two (fun w x y => fromS w (bin .rem (sg w) (toS w x) (toS w y))) "int"
  | "INT_NEGATE" => one (fun w x => .prim (.iUn .not w) [x]) "int"
  | "INT_2COMP" => one (fun w x => .prim (.iUn .neg w) [x]) "int"
  | "INT_EQUAL" => two (fun w x y => flag (cmp .eq w x y)) "compare"
  | "INT_NOTEQUAL" => two (fun w x y => flag (cmp .ne w x y)) "compare"
  | "INT_LESS" => two (fun w x y => flag (cmp .lt w x y)) "compare"
  | "INT_LESSEQUAL" => two (fun w x y => flag (cmp .le w x y)) "compare"
  | "INT_SLESS" => two (fun w x y => flag (cmp .lt (sg w) (toS w x) (toS w y))) "compare"
  | "INT_SLESSEQUAL" => two (fun w x y => flag (cmp .le (sg w) (toS w x) (toS w y))) "compare"
  | "INT_CARRY" => two (fun w x y => flag (cmp .lt w (bin .add w x y) x)) "carry"
  | "INT_SCARRY" => two (fun w x y =>
      let s := bin .add w x y
      let t := bin .and w (.prim (.iUn .not w) [bin .xor w x y]) (bin .xor w x s)
      flag (cmp .ne w (bin .shr w t (lit w (bitsOf w - 1))) (lit w 0))) "carry"
  | "INT_SBORROW" => two (fun w x y =>
      let d := bin .sub w x y
      let t := bin .and w (bin .xor w x y) (bin .xor w x d)
      flag (cmp .ne w (bin .shr w t (lit w (bitsOf w - 1))) (lit w 0))) "carry"
  | "BOOL_NEGATE" => one (fun w x => bin .xor w x (lit w 1)) "bool"
  | "BOOL_AND" => two (fun w x y => bin .and w x y) "bool"
  | "BOOL_OR" => two (fun w x y => bin .or w x y) "bool"
  | "BOOL_XOR" => two (fun w x y => bin .xor w x y) "bool"
  | "INT_ZEXT" =>
    match a0, s0 with
    | some x, some n0 => .ok (resize (← wOf n0) wo x, "convert")
    | _, _ => .error "arity:INT_ZEXT"
  | "INT_SEXT" =>
    match a0, s0 with
    | some x, some n0 => .ok (sext (← wOf n0) wo x, "convert")
    | _, _ => .error "arity:INT_SEXT"
  | "INT_LEFT" | "INT_RIGHT" | "INT_SRIGHT" =>
    match a0, a1, s0, s1 with
    | some x, some y, some n0, some n1 =>
      let w ← wOf n0
      if n1 > 8 then .error "shift-amount-size:16" else
      let wa ← wOf n1
      let amt := resize wa .u64 y
      let big := cmp .ge .u64 amt (lit .u64 (bitsOf w))
      let amtW := resize .u64 w amt
      let (body, over) :=
        match name with
        | "INT_LEFT" => (bin .shl w x amtW, lit w 0)
        | "INT_RIGHT" => (bin .shr w x amtW, lit w 0)
        | _ => (fromS w (bin .shr (sg w) (toS w x) (conv .u64 (sg w) amt)),
                fromS w (bin .shr (sg w) (toS w x) (lit (sg w) (bitsOf w - 1))))
      .ok (.ite big over body, "shift")
    | _, _, _, _ => .error s!"arity:{name}"
  | "PIECE" =>
    match a0, a1, s0, s1 with
    | some hi, some lo, some nh, some nl =>
      let wh ← wOf nh
      let wl ← wOf nl
      .ok (bin .or wo (bin .shl wo (resize wh wo hi) (lit wo (8 * nl))) (resize wl wo lo), "convert")
    | _, _, _, _ => .error "arity:PIECE"
  | "SUBPIECE" =>
    match a0, vs[1]?, s0 with
    | some x, some c, some n0 =>
      if c.space != .const then .error "subpiece-offset-not-constant" else
      let w ← wOf n0
      let sh := if c.off == 0 then x else bin .shr w x (lit w (8 * c.off))
      .ok (resize w wo sh, "convert")
    | _, _, _ => .error "arity:SUBPIECE"
  | "POPCOUNT" =>
    match a0, s0 with
    | some x, some n0 =>
      let w ← wOf n0
      if n0 > 8 then .error "popcount-size:16" else
      let k (c : Nat) := lit w c
      let m (pat : Nat) := k (pat % (2 ^ bitsOf w))
      let x1 := bin .sub w x (bin .and w (bin .shr w x (k 1)) (m 0x5555555555555555))
      let x2 := bin .add w (bin .and w x1 (m 0x3333333333333333)) (bin .and w (bin .shr w x1 (k 2)) (m 0x3333333333333333))
      let x3 := bin .and w (bin .add w x2 (bin .shr w x2 (k 4))) (m 0x0f0f0f0f0f0f0f0f)
      let r := if bitsOf w == 8 then x3 else bin .shr w (bin .mul w x3 (m 0x0101010101010101)) (k (bitsOf w - 8))
      .ok (resize w wo r, "popcount")
    | _, _ => .error "arity:POPCOUNT"
  | "FLOAT_ADD" | "FLOAT_SUB" | "FLOAT_MULT" | "FLOAT_DIV" =>
    match a0, a1, s0 with
    | some x, some y, some n0 =>
      let fw ← fwOf n0
      let op : FloatOp := match name with | "FLOAT_ADD" => .add | "FLOAT_SUB" => .sub | "FLOAT_MULT" => .mul | _ => .div
      .ok (.prim (.fToBits fw) [.prim (.fBin op fw) [.prim (.fOfBits fw) [x], .prim (.fOfBits fw) [y]]], "float")
    | _, _, _ => .error s!"arity:{name}"
  | "FLOAT_NEG" | "FLOAT_ABS" | "FLOAT_SQRT" =>
    match a0, s0 with
    | some x, some n0 =>
      let fw ← fwOf n0
      let op : FloatUnOp := match name with | "FLOAT_NEG" => .neg | "FLOAT_ABS" => .abs | _ => .sqrt
      .ok (.prim (.fToBits fw) [.prim (.fUn op fw) [.prim (.fOfBits fw) [x]]], "float")
    | _, _ => .error s!"arity:{name}"
  | "FLOAT_EQUAL" | "FLOAT_NOTEQUAL" | "FLOAT_LESS" | "FLOAT_LESSEQUAL" =>
    match a0, a1, s0 with
    | some x, some y, some n0 =>
      let fw ← fwOf n0
      let op : NumCmp := match name with | "FLOAT_EQUAL" => .eq | "FLOAT_NOTEQUAL" => .ne | "FLOAT_LESS" => .lt | _ => .le
      .ok (flag (.prim (.fCmp op fw) [.prim (.fOfBits fw) [x], .prim (.fOfBits fw) [y]]), "float")
    | _, _, _ => .error s!"arity:{name}"
  | "FLOAT_NAN" =>
    match a0, s0 with
    | some x, some n0 =>
      let fw ← fwOf n0
      .ok (flag (.prim (.fUno fw) [.prim (.fOfBits fw) [x], .prim (.fOfBits fw) [x]]), "float")
    | _, _ => .error "arity:FLOAT_NAN"
  | "FLOAT2FLOAT" =>
    match a0, s0 with
    | some x, some n0 =>
      if n0 == 4 && osize == 8 then .ok (.prim (.fToBits .f64) [.prim .fExt [.prim (.fOfBits .f32) [x]]], "float")
      else if n0 == 8 && osize == 4 then .ok (.prim (.fToBits .f32) [.prim .fTrunc [.prim (.fOfBits .f64) [x]]], "float")
      else if n0 == osize then .ok (x, "float")
      else .error s!"float-size:{n0}-{osize}"
    | _, _ => .error "arity:FLOAT2FLOAT"
  | "INT2FLOAT" =>
    match a0, s0 with
    | some x, some n0 =>
      let w ← wOf n0
      let fw ← fwOf osize
      if n0 > 8 then .error "int2float-size:16" else
      .ok (.prim (.fToBits fw) [.prim (.fOfInt fw) [.prim (.iToInt (sg w)) [toS w x]]], "float")
    | _, _ => .error "arity:INT2FLOAT"
  | "TRUNC" =>
    match a0, s0 with
    | some x, some n0 =>
      let fw ← fwOf n0
      if osize > 8 then .error "trunc-size:16" else
      .ok (conv (sg wo) wo (.prim (.iOfInt (sg wo)) [.prim (.fToInt fw) [.prim (.fOfBits fw) [x]]]), "float")
    | _, _ => .error "arity:TRUNC"
  | other => .error s!"unknown-op:{other}"

/-- The tail of an instruction's translation. -/
structure Ctx where
  /-- address of the instruction after this one, if it is an instruction of the function -/
  next : Option Nat
  /-- the instruction addresses of the function -/
  insns : Std.HashSet Nat
  /-- the function entries of the image (claims) -/
  entries : Std.HashSet Nat
  /-- the entries whose functions are translated: a call to any other target is the effect `ghidra.call` -/
  callable : Std.HashSet Nat
  userops : Array (Nat × String)

/-- Continue at an address: the next instruction of the function (an `app` of its definition to the state), a tail
call to another function's entry, or a refusal. The third component names the jump's rules: `effect:<target>` when
the target is a function entry whose translation is not available, so an unconditional branch mirrors `CALL`. -/
def jumpTo (ctx : Ctx) (env : Env) (a : Nat) : R (Expr × List Nat × List String) := do
  let s ← stateVar env
  if ctx.insns.contains a then .ok (.app (.ref (insnId a) []) s, [], [])
  else if ctx.callable.contains a then .ok (.app (.ref (fnId a) []) s, [a], [])
  else if ctx.entries.contains a then .ok (effectCall s (lit .u64 a), [], ["effect:" ++ hex a])
  else .error s!"branch-out-of-function:{hex a}"

def fallthrough (ctx : Ctx) (env : Env) : R (Expr × List Nat × List String) := do
  match ctx.next with
  | some a => jumpTo ctx env a
  | none => .ok (.fail .bytes "control falls off the function", [], [])

/-- Translate `ops` from index `i`; `fuel` bounds the intra-instruction branches. -/
def lowerFrom (ctx : Ctx) (ops : Array Op) : Nat → Nat → Env → R Tr
  | 0, _, _ => .error "intra-instruction-loop"
  | fuel + 1, i, env =>
    match ops[i]? with
    | none => do
      let (e, cs, _) ← fallthrough ctx env
      .ok (e, cs, [])
    | some op => do
      let ins := op.ins
      match op.name with
      | "RETURN" => .ok (← stateVar env, [], ["flow"])
      | "BRANCH" =>
        match ins[0]? with
        | some t =>
          if t.space == .ram then do
            let (e, cs, rs) ← jumpTo ctx env t.off
            .ok (e, cs, "flow" :: rs)
          else if t.space == .const then
            -- a p-code relative branch inside the instruction: the signed operation offset
            let target := (i : Int) + (if t.off ≥ 2 ^ (8 * t.size - 1) then (t.off : Int) - 2 ^ (8 * t.size) else t.off)
            if target ≤ (i : Int) then .error "intra-instruction-backward-branch" else
            lowerFrom ctx ops fuel target.toNat env
          else .error "branch-target-space"
        | none => .error "arity:BRANCH"
      | "CBRANCH" =>
        match ins[0]?, ins[1]? with
        | some t, some c => do
          let cond ← readVn env c
          let (thenE, c1, _) ←
            if t.space == .ram then jumpTo ctx env t.off
            else if t.space == .const then do
              let target := (i : Int) + (if t.off ≥ 2 ^ (8 * t.size - 1) then (t.off : Int) - 2 ^ (8 * t.size) else t.off)
              if target ≤ (i : Int) then throw "intra-instruction-backward-branch"
              let (e, cs, _) ← lowerFrom ctx ops fuel target.toNat env
              pure (e, cs, [])
            else throw "branch-target-space"
          let (elseE, c2, r2) ← lowerFrom ctx ops fuel (i + 1) env
          let w ← wOf c.size
          .ok (.ite (cmp .ne w cond (lit w 0)) thenE elseE, c1 ++ c2, "flow" :: r2)
        | _, _ => .error "arity:CBRANCH"
      | "CALL" =>
        match ins[0]? with
        | some t =>
          if t.space != .ram then .error "call-target-space" else
          let s ← stateVar env
          let (rest, cs, rs) ← lowerFrom ctx ops fuel (i + 1) ("S" :: env)
          if ctx.callable.contains t.off then
            .ok (.letE (.app (.ref (fnId t.off) []) s) rest, t.off :: cs, "flow" :: rs)
          else
            .ok (.letE (effectCall s (lit .u64 t.off)) rest, cs, "flow" :: ("effect:" ++ hex t.off) :: rs)
        | none => .error "arity:CALL"
      | "BRANCHIND" => .error "indirect-jump"
      | "CALLIND" =>
        match ins[0]? with
        | some t => do
          if t.size != 8 then throw "call-target-size" else
          let s ← stateVar env
          let tv ← readVn env t
          let (rest, cs, rs) ← lowerFrom ctx ops fuel (i + 1) ("S" :: env)
          .ok (.letE (effectCall s tv) rest, cs, "flow" :: "effect:indirect" :: rs)
        | none => .error "arity:CALLIND"
      | "CALLOTHER" =>
        let nm := match ins[0]? with
          | some v => (ctx.userops.find? (fun (p : Nat × String) => p.1 == v.off)).map (fun (p : Nat × String) => p.2) |>.getD ("#" ++ hex v.off)
          | none => "?"
        .error s!"callother:{nm}"
      | "LOAD" =>
        match op.out, ins[1]? with
        | some o, some p => do
          let w ← wOf o.size
          let a ← readVn env p
          let s ← stateVar env
          let v : Expr := .prim (.bytesGet (.int w)) [s, addrOff a]
          let (e, cs, rs) ← writeVn env o v fun env' => lowerFrom ctx ops fuel (i + 1) env'
          .ok (e, cs, "memory" :: rs)
        | _, _ => .error "arity:LOAD"
      | "STORE" =>
        match ins[1]?, ins[2]? with
        | some p, some v => do
          let w ← wOf v.size
          let a ← readVn env p
          let x ← readVn env v
          let s ← stateVar env
          let st : Expr := .prim (.bytesSet (.int w)) [s, addrOff a, x]
          let (rest, cs, rs) ← lowerFrom ctx ops fuel (i + 1) ("S" :: env)
          .ok (.letE st rest, cs, "memory" :: rs)
        | _, _ => .error "arity:STORE"
      | name => do
        match op.out with
        | none => .error s!"no-output:{name}"
        | some o =>
          let es ← ins.mapM (readVn env)
          let (val, rule) ← valueOp name ins es o.size
          let (e, cs, rs) ← writeVn env o val fun env' => lowerFrom ctx ops fuel (i + 1) env'
          .ok (e, cs, rule :: rs)

/-- The definition of one instruction. -/
def insnDecl (ctx : Ctx) (i : Insn) : R (DefDecl × List Nat × List String) := do
  let env0 : Env := ["S", "self"]
  let (body, calls, rules) ← lowerFrom ctx i.ops (i.ops.size + 2) 0 env0
  .ok ({ params := 0, ty := fnTy, body := .fn .bytes fx .bytes body }, calls, rules)

/-- The translation of one function: its definitions and the call targets, or a refusal reason. -/
def translateFn (entries callable : Std.HashSet Nat) (userops : Array (Nat × String)) (f : Func) :
    R (List (DefId × DefDecl) × List Nat × List String) := do
  let insns : Std.HashSet Nat := f.insns.foldl (fun s i => s.insert i.addr) {}
  if f.insns.isEmpty then throw "empty-function"
  let mut defs : List (DefId × DefDecl) := []
  let mut calls : List Nat := []
  let mut rules : List String := []
  for idx in [0:f.insns.size] do
    match f.insns[idx]? with
    | none => pure ()
    | some i =>
      let next := match f.insns[idx + 1]? with
        | some n => if n.addr == i.addr + i.len then some n.addr else none
        | none => none
      let ctx : Ctx := { next := next, insns := insns, entries := entries, callable := callable, userops := userops }
      let (d, cs, rs) ← insnDecl ctx i
      defs := (insnId i.addr, d) :: defs
      calls := cs ++ calls
      rules := rs ++ rules
  let entryDecl : DefDecl := { params := 0, ty := fnTy, body := .ref (insnId f.entry) [] }
  unless insns.contains f.entry do throw "entry-is-not-an-instruction"
  .ok ((fnId f.entry, entryDecl) :: defs.reverse, calls.eraseDups, rules.eraseDups)

/-- A program over the given definitions and the layout. -/
def program (l : Layout) (defs : List (DefId × DefDecl)) : Program :=
  let m : Std.HashMap DefId DefDecl :=
    defs.foldl (fun (acc : Std.HashMap DefId DefDecl) p => acc.insert p.1 p.2) ({} : Std.HashMap DefId DefDecl) |>.insert offId (offDecl l)
  { type? := fun _ => none, eff? := fun e => if e == callEff then some callEffDecl else none, def? := fun d => m.get? d }

/-- Whether a definition's body has exactly its declared type under the program (the kernel's own checker). -/
def typeChecks (P : Program) (d : DefDecl) : Bool :=
  match Noema.Check.infer P [] [] d.body with
  | .ok τ => Ty.beq τ d.ty
  | .error _ => false

end GhidraPlugin.Translate

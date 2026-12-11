import GhidraPlugin.Export
import Noema.Core.Machine
import Noema.Rewrite.Subst
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# Shared state of the P-code translation (WG-6658)

The definitions shared by every rule family of the dialect `ghidra-pcode` and by the dispatch in
`GhidraPlugin.Translate`: the layout of the state buffer and the address-to-offset definition
`ghidra.off`, the state type of a function (`bytes -> bytes` under the one effect `ghidra.call`),
the widths and expression helpers, the environment mapping varnode temporaries and the state to
expression variables, the varnode read and write helpers, the instruction tail context with
`jumpTo` and `fallthrough`, and the `flag` helper shared by the integer and float families.

This module is the shared base the split of WG-6658 required: the rule-family modules
(`TranslateInt`, `TranslateFloat`, `TranslateMemory`, `TranslateFlow`) import it and
`GhidraPlugin.Translate` imports both it and them, which Lean's acyclic module imports require.
Since WG-6660 the instruction tail context (`Ctx`) also carries the `GPX2` section metadata and section bytes
(meaning) with the by-address lookups `Ctx.bytesAt` and `Ctx.entryAt`, and the enumerated switch-dispatch targets
for this instruction (`switchTargets`), computed by `translateFn` from those bytes; the switch dispatch of
`GhidraPlugin.Translate.Flow` is the rule that reads them. Since WG-6664 `Ctx` also carries the addresses of the
`GPX3` orphan-block instructions (`orphans`, default empty): an instruction boundary of the image that is no
function's instruction, which `jumpTo` and (`Ctx.hasInsn`, for the switch enumeration) accept exactly as they
accept this function's own instructions. `translateFn` threads that set (WG-6664 phase 2), and the callers
supply only orphan instructions whose blocks translated successfully (see `jointSucc` in
`GhidraPlugin.Translate`), so a dispatch or branch lands only where a definition is in the program built over
the translation; for an orphan block translated as a pseudo-function the caller supplies the successfully
translated instructions outside the block (orphan and function instructions alike) in the same field.
The namespace is the same one the definitions had in `Translate.lean`, so every public name
(`GhidraPlugin.Translate.Layout`, `GhidraPlugin.Translate.fnTy`, and the rest) is unchanged;
`Translate.lean` re-exports them by importing this module.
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
  | 1 => .ok .u8 | 2 => .ok .u16 | 4 => .ok .u32 | 8 => .ok .u64 | 10 => .ok .u128 | 16 => .ok .u128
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

/-- A 10-byte value at `off` (an x87 tbyte), composed as a `u128` from its low 8 bytes and the next 2. -/
def read10 (env : Env) (off : Expr) : R Expr := do
  let s ← stateVar env
  let lo := .prim (.bytesGet (MemScalar.int .u64)) [s, off]
  let hi := .prim (.bytesGet (MemScalar.int .u16)) [s, .prim .intAdd [off, .lit (.int 8)]]
  .ok (bin .or .u128 (resize .u64 .u128 lo) (bin .shl .u128 (resize .u16 .u128 hi) (lit .u128 64)))

/-- A read of an input varnode. -/
def readVn (env : Env) (v : Vn) : R Expr := do
  let w ← wOf v.size
  match v.space with
  | .const => .ok (lit w v.off)
  | .uniq => readUnique env v
  | .reg =>
    if v.size == 10 then read10 env (.lit (.int v.off))
    else .ok (.prim (.bytesGet (.int w)) [← stateVar env, .lit (.int v.off)])
  | .ram =>
    if v.size == 10 then read10 env (addrOff (lit .u64 v.off))
    else .ok (.prim (.bytesGet (.int w)) [← stateVar env, addrOff (lit .u64 v.off)])
  | .other n => .error s!"space:{n}"

/-- The translation of a sequence: the expression, the call targets, the rules used. -/
abbrev Tr := Expr × List Nat × List String

/-- Store a 10-byte value at `off`: the low 8 bytes, then the next 2. Both `off` and the value are
bound first, so the stores read them at known indices in their scopes. -/
def write10 (env : Env) (off val : Expr) (k : Env → R Tr) : R Tr := do
  -- `val` sits inside the offset's binder, so its free variables shift up by one
  let valS ← match Rewrite.shift 0 1 val with
    | some v => .ok v
    | none => .error "write10-shift"
  let envO := "off" :: env
  let envV := "val" :: envO
  let sV ← stateVar envV
  let offV ← lookup envV "off"
  let st1 : Expr := .prim (.bytesSet (MemScalar.int .u64)) [sV, .var offV, resize .u128 .u64 (.var 0)]
  let env1 := "S" :: envV
  let s1 ← stateVar env1
  let offV1 ← lookup env1 "off"
  let valV1 ← lookup env1 "val"
  let st2 : Expr := .prim (.bytesSet (MemScalar.int .u16)) [s1, .prim .intAdd [.var offV1, .lit (.int 8)],
    resize .u128 .u16 (bin .shr .u128 (.var valV1) (lit .u128 64))]
  let (e, cs, rs) ← k ("S" :: env1)
  .ok (.letE off (.letE valS (.letE st1 (.letE st2 e))), cs, rs)

/-- Bind the value of an output varnode and continue. -/
def writeVn (env : Env) (v : Vn) (val : Expr) (k : Env → R Tr) : R Tr := do
  let w ← wOf v.size
  match v.space with
  | .uniq =>
    let (b, cs, rs) ← k (uname v :: env)
    .ok (.letE val b, cs, rs)
  | .reg =>
    if v.size == 10 then write10 env (.lit (.int v.off)) val k
    else do
      let st : Expr := .prim (.bytesSet (.int w)) [← stateVar env, .lit (.int v.off), val]
      let (b, cs, rs) ← k ("S" :: env)
      .ok (.letE st b, cs, rs)
  | .const => .error "write-to-const"
  | .ram =>
    if v.size == 10 then write10 env (addrOff (lit .u64 v.off)) val k
    else do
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

/-- The checked address-to-offset expression used by `LOAD` and `STORE` (WG-6590): the offset of `a` in the state
buffer, provided the whole access `[a, a + sz)` lies within the single region that contains `a`; otherwise the
structured failure `region-crossing`. `sz` is the access size in bytes (the varnode size, already validated by
`wOf`, so `1 ≤ sz`). The check probes `ghidra.off` at both ends of the access: `ghidra.off a` fails with the
existing `unmapped address` when `a` is in no region, and when both probes succeed the access is accepted only
when their offsets differ by `sz - 1`, as they do when the access lies in one region. The kernel's `fail` carries
a static message, so the failure is the constant string `region-crossing` with no address. A last byte in no
region fails through the second probe
as `unmapped address`, and two regions adjacent in both address and state offset are indistinguishable by the
probes; both limits are stated in `GhidraPlugin.Translate`. The address expression is bound first (`letE a`):
embedding it verbatim under the first probe's binder would shift its free variables by one. -/
def addrOffC (a : Expr) (sz : Nat) : Expr :=
  .letE a
    (.letE (addrOff (.var 0))
      (.letE (addrOff (bin .add .u64 (.var 1) (lit .u64 (sz - 1))))
        (.ite (.prim .intEq [.prim .intSub [.var 0, .var 1], .lit (.int (Int.ofNat (sz - 1)))])
          (.var 1)
          (.fail .int "region-crossing"))))

/-- A float-to-u8 flag from a bool expression. -/
def flag (e : Expr) : Expr := b2 e

/-- The tail of an instruction's translation. -/
structure Ctx where
  /-- address of the instruction after this one, if it is an instruction of the function -/
  next : Option Nat
  /-- the instruction addresses of the function -/
  insns : Std.HashSet Nat
  /-- the instruction addresses outside this unit that a branch or switch dispatch may land on (`GPX3` meaning,
  WG-6664): for a function, the image's orphan-block instructions whose blocks translated successfully; for an
  orphan block translated as a pseudo-function, the successfully translated orphan and function instructions
  outside the block. Empty for a `GPX1`/`GPX2` document and for every caller that does not supply it (the
  default keeps the existing `Ctx` constructions compiling unchanged). -/
  orphans : Std.HashSet Nat := {}
  /-- the function entries of the image (claims) -/
  entries : Std.HashSet Nat
  /-- the entries whose functions are translated: a call to any other target is the effect `ghidra.call` -/
  callable : Std.HashSet Nat
  userops : Array (Nat × String)
  /-- the sections of the image (their addresses locate the section bytes below) -/
  sections : Array Section
  /-- the `GPX2` section bytes, parallel to `sections` (lowercase hex, `""` for none): meaning; the switch
  dispatch reads jump-table entries from it through `Ctx.entryAt`, and it is empty for a `GPX1` document -/
  sectionBytes : Array String
  /-- the enumerated targets of a switch-table `BRANCHIND` in this instruction (WG-6660), computed by
  `translateFn` from the carried section bytes: the sequential prefix of table entries whose computed target is
  a landable instruction (`Ctx.hasInsn`: this unit's own, or a successfully translated orphan outside it).
  Empty when this instruction has no such dispatch (in particular always on `GPX1` input), and then a
  non-constant `BRANCHIND` keeps the refusal `indirect-jump`. -/
  switchTargets : List Nat
  /-- the loop headers of this instruction: a header's op index to its loop definition and the temporaries
  that definition takes (a backward intra-instruction branch applies it), built by `insnDecls` -/
  loops : Std.HashMap Nat (DefId × List Vn) := {}

/-- A lowercase hex digit byte to its value. -/
def hexDig (c : UInt8) : Option Nat :=
  if 48 ≤ c.toNat ∧ c.toNat ≤ 57 then some (c.toNat - 48)
  else if 97 ≤ c.toNat ∧ c.toNat ≤ 102 then some (c.toNat - 87)
  else none

/-- The carried section bytes covering `[va, va + n)`, as lowercase hex, when a section's carried bytes cover the
whole range; `none` when no section does (in particular always for a `GPX1` document, which carries none). -/
def Ctx.bytesAt (ctx : Ctx) (va n : Nat) : Option String := Id.run do
  for i in [0:ctx.sections.size] do
    match ctx.sections[i]?, ctx.sectionBytes[i]? with
    | some s, some b =>
      if s.addr ≤ va && va + n ≤ s.addr + b.length / 2 then return some b
      else pure ()
    | _, _ => pure ()
  return none

/-- The unsigned little-endian integer of the `n` carried section bytes at `va`, when a section's carried bytes
cover `[va, va + n)` and those bytes are lowercase hex; `none` when no section does (in particular always for a
`GPX1` document, which carries none), or on a non-hex byte. This is the entry read of the switch dispatch. -/
def Ctx.entryAt (ctx : Ctx) (va n : Nat) : Option Nat := Id.run do
  for i in [0:ctx.sections.size] do
    match ctx.sections[i]?, ctx.sectionBytes[i]? with
    | some s, some b =>
      if s.addr ≤ va && va + n ≤ s.addr + b.length / 2 then
        let arr := b.toUTF8.data
        let mut v : Nat := 0
        let mut mult : Nat := 1
        let mut pos : Nat := 2 * (va - s.addr)
        for _ in [0:n] do
          match arr[pos]?, arr[pos + 1]? with
          | some hi, some lo =>
            match hexDig hi, hexDig lo with
            | some h, some l =>
              v := v + (h * 16 + l) * mult
              mult := mult * 256
              pos := pos + 2
            | _, _ => return none
          | _, _ => return none
        return some v
      else pure ()
    | _, _ => pure ()
  return none

/-- Whether `a` is an instruction address this context may land on: an instruction of the function, or an
orphan-block instruction when the context carries them (WG-6664). -/
def Ctx.hasInsn (ctx : Ctx) (a : Nat) : Bool := ctx.insns.contains a || ctx.orphans.contains a

/-- The instruction addresses of a document's orphan blocks (`GPX3`, WG-6664): the set `Ctx.orphans` carries. -/
def orphanAddrs (d : Doc) : Std.HashSet Nat :=
  d.orphans.foldl (fun s b => b.insns.foldl (fun s i => s.insert i.addr) s) {}

/-- Continue at an address: the next instruction of the function (an `app` of its definition to the state), a tail
call to another function's entry, or a refusal. The third component names the jump's rules: `effect:<target>` when
the target is a function entry whose translation is not available, so an unconditional branch mirrors `CALL`.
An orphan-block instruction address continues at its definition exactly as a function instruction does. -/
def jumpTo (ctx : Ctx) (env : Env) (a : Nat) : R (Expr × List Nat × List String) := do
  let s ← stateVar env
  if ctx.hasInsn a then .ok (.app (.ref (insnId a) []) s, [], [])
  else if ctx.callable.contains a then .ok (.app (.ref (fnId a) []) s, [a], [])
  else if ctx.entries.contains a then .ok (effectCall s (lit .u64 a), [], ["effect:" ++ hex a])
  else .error s!"branch-out-of-function:{hex a}"

def fallthrough (ctx : Ctx) (env : Env) : R (Expr × List Nat × List String) := do
  match ctx.next with
  | some a => jumpTo ctx env a
  | none => .ok (.fail .bytes "control falls off the function", [], [])

end GhidraPlugin.Translate

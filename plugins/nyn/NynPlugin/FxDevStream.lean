import NynPlugin.FxDevTables
/-!
# `NynPlugin.FxDevStream`: stream records, readback windows and replies of the device family (WG-6397)

`nyn_dv_count_records`, the record walk `nyn_dv_execute` makes before it runs anything
(`nyn_dv_check_range`), the opcode classes `nyn_dv_exec` answers `bad_opcode` and `unsupported_opcode`
for, `nyn_dv_subresource_bytes`, `nyn_dv_window`, and the little-endian words of `DS_FAILED`,
`DS_BYTES` and the other replies.  Ingestible Lean over `Array Nat` byte strings.
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

/-! ## Records -/

structure RecScan where
  count : Nat
  err : Option Err
  ops : Array Nat

/-- Walks the record headers of a stream (`u16 opcode, u16 0, u32 body length, body`), as
`nyn_dv_count_records`: a header or body past the end is `truncated_file` with the record index. -/
def scanLoop (b : Array Nat) : Nat → Nat → Array Nat → RecScan
  | 0, _, ops => { count := ops.size, err := none, ops := ops }
  | f + 1, pos, ops =>
    if pos ≥ b.size then { count := ops.size, err := none, ops := ops }
    else if b.size - pos < 8 then { count := ops.size, err := some (errOf phRun rTruncated ops.size), ops := ops }
    else
      let body := le b (pos + 4) 4
      if body > b.size - pos - 8 then
        { count := ops.size, err := some (errOf phRun rTruncated ops.size), ops := ops }
      else scanLoop b f (pos + 8 + body) (ops.push (le b pos 2))

def scanStream (b : Array Nat) : RecScan := scanLoop b (b.size + 1) 0 #[]

/-- A pass left open at the end of the range (`nyn_dv_check_range`). -/
def openAtEnd (ops : Array Nat) (open_ : Bool) : Nat → Bool
  | 0 => open_
  | n + 1 =>
    let i := ops.size - (n + 1)
    let op := ops.getD i 0
    let o := if op = 32 || op = 34 then true else if op = 33 || op = 35 then false else open_
    openAtEnd ops o n

/-- The refusal `nyn_dv_execute` gives before running a stream, if any. -/
def streamRefusal (s : RecScan) : Option Err :=
  match s.err with
  | some e => some e
  | none => if openAtEnd s.ops false s.ops.size then some (errOf phRun rBadState s.count) else none

/-- What `nyn_dv_exec` answers for an opcode no handler takes: `unsupported_opcode` for the reserved
ones, `bad_opcode` for the rest; 0 when the opcode has a handler. -/
def opcodeClass (op : Nat) : Nat :=
  if op = 1 || op = 2 || (op ≥ 16 && op ≤ 21) || (op ≥ 32 && op ≤ 35) || op = 48 || op = 49 || op = 50
      || op = 54 || op = 64 || op = 65 || (op ≥ 80 && op ≤ 83) || op = 96 || op = 97 then 0
  else if op = 51 || op = 52 || op = 53 || op = 55 || op = 56 || (op ≥ 84 && op ≤ 87) then rUnsupportedOpcode
  else rBadOpcode

/-! ## Readback -/

/-- `nyn_dv_subresource_bytes`: the bytes of a subresource, or the refusal. -/
def subresourceBytes (t : Tables) (resource aspect mip layer : Nat) : Nat × Option Err :=
  match bufOf t resource with
  | some b => (b.size, none)
  | none =>
    match texOf t resource with
    | none => (0, some (errOf phReadback rUnknownResource resource))
    | some x =>
      if aspect > 1 || (aspect = 1 && x.aspect ≠ 2) then (0, some (errOf phReadback rUnsupportedFormat resource))
      else if mip ≥ x.mips || layer ≥ layersOf x then (0, some (errOf phReadback rRange resource))
      else
        let e := mipExtent x mip
        (e.1 * e.2.1 * e.2.2 * x.bytes, none)

/-- `nyn_dv_window`: `[from, to)` of a subresource of `total` bytes, from the offset and length words. -/
def window (offset length total resource : Nat) : (Nat × Nat) × Option Err :=
  if offset > total then ((0, 0), some (errOf phReadback rRange resource))
  else
    let len := if length = 0 then total - offset else length
    if len > total - offset then ((0, 0), some (errOf phReadback rRange resource))
    else ((offset, offset + len), none)

/-! ## Replies -/

/-- `DS_FAILED` (kind 18): phase, category, reason, native code, session, index, as `u64` words (the native
code is a 32-bit signed value, sign extended: `e.native` holds its 32 bits). -/
def failedWords (e : Err) (session : Nat) : Array Nat :=
  let lo := e.native % 4294967296
  let hi := if lo ≥ 2147483648 then 4294967295 else 0
  put64 (put64 (put32 (put32 (put64 (put64 (put64 #[] e.phase) (reasonCategory e.reason)) e.reason) lo) hi) session) e.index

end NynPlugin.FxDev

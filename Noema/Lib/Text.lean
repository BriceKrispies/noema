import Noema.Lib.StrBytes
/-!
# Text builder: a rope with O(1) append and O(bytes) render (WG-6260)

`Text` is a rope: `nil`, a string leaf, or the concatenation of two texts.

* Append (`cat`): O(1). A builder never copies its pieces.
* `byteLen`: O(number of leaves); it does not build the string.
* `render`: O(bytes + leaves). It allocates one byte buffer of `byteLen` bytes, copies every leaf
  into it byte by byte (`str.byteAt` reads, `bytes.set` writes, both O(1)), and reads the buffer back
  as a string (`str.ofBytes`).  Each byte is written once, so the cost is linear in the output
  whatever the number of leaves.  The linear bound relies on the buffer being updated in place,
  which the native backend does when the buffer is not shared.
* `flat`: the specification, the concatenation of the leaves.

The ingest subset translates `render` (`Noema.Lib.Text`, `Codegen.Text`), so the reference machine
runs the same code as the compiled Lean.  The copy loops are written without proofs (`fillFuel`
takes its length as fuel; out-of-range writes leave the buffer unchanged, which the callers rule
out), because the ingest refuses proof-carrying branches.

Proven: `byteLen_flat` (the rope's byte count is the byte count of its meaning).  That `render`
equals `flat` is checked by the code generator's probe (`lake exe noemacemitprobe`, the reference
machine's output against the compiled Lean) and by `NoemaTests/TextBench.lean`, not proven here.
-/
namespace Noema.Lib

inductive Text where
  | nil : Text
  | str : String → Text
  | cat : Text → Text → Text

namespace Text

/-- The bytes of the rope: the sum of the byte counts of its leaves. -/
def byteLen : Text → Nat
  | .nil => 0
  | .str s => (strByteLen s).toNat
  | .cat a b => byteLen a + byteLen b

/-- The meaning of the rope: its leaves concatenated. -/
def flat : Text → String
  | .nil => ""
  | .str s => s
  | .cat a b => flat a ++ flat b

theorem byteLen_flat (t : Text) : (flat t).utf8ByteSize = byteLen t := by
  induction t with
  | nil => rfl
  | str s => simp [byteLen, strByteLen, flat]
  | cat a b iha ihb =>
    simp only [flat, byteLen, String.utf8ByteSize_append, iha, ihb]

/-- Copy up to `k` bytes of `s`, from byte `i` on, into `buf` at `off + i`.  Out of range the
buffer is returned unchanged. -/
def fillFuel (s : String) (off : Nat) : Nat → Nat → ByteArray → ByteArray
  | 0, _, buf => buf
  | k + 1, i, buf =>
    if Int.ofNat i < strByteLen s then
      if Int.ofNat (off + i) < bytesLen buf then
        fillFuel s off k (i + 1) (bytesSet buf (Int.ofNat (off + i)) (strByteAt s (Int.ofNat i)))
      else buf
    else buf

/-- Copy the bytes of `s` into `buf` at `off`. -/
def fillStr (s : String) (off : Nat) (buf : ByteArray) : ByteArray :=
  fillFuel s off (strByteLen s).toNat 0 buf

/-- Copy every leaf of `t` into `buf`, the first leaf at `off`.  Returns the offset after the last
byte written and the buffer; the offset is threaded through, so no subtree is measured twice. -/
def fillText : Text → Nat → ByteArray → Prod Nat ByteArray
  | .nil, off, buf => Prod.mk off buf
  | .str s, off, buf => Prod.mk (off + (strByteLen s).toNat) (fillStr s off buf)
  | .cat a b, off, buf =>
    match fillText a off buf with
    | Prod.mk off1 buf1 => fillText b off1 buf1

/-- The UTF-8 encoding of the rope, in a buffer of exactly `byteLen t` bytes. -/
def renderBytes (t : Text) : ByteArray :=
  match fillText t 0 (bytesZeros (Int.ofNat (byteLen t))) with
  | Prod.mk _ buf => buf

/-- Render: one buffer, every byte written once.  `flat` is the meaning. -/
def render (t : Text) : String :=
  strOfBytes (renderBytes t)

end Text

end Noema.Lib

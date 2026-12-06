import Noema.Core.Syntax
/-!
# Byte access to strings: agreement of the primitives with their meaning (WG-6260)

`Noema.Core.StrBytes` gives the meaning of `str.byteAt`, `str.ofBytes` and `str.slice` as functions
returning `Except`.  This module shows that the primitives compute exactly those functions
(`Prim.eval_*`), and gives the ingest-subset wrappers `strByteLen`, `strByteAt`, `strSlice`,
`strOfBytes`, `bytesZeros`, `bytesLen` and `bytesSet`, which the ingest maps to the primitives
(`NoemaShell.Ingest.primOf`, `Noema.Ingest.trPrim`).  Where a primitive fails, its wrapper returns a
default (`0`, `""`); a program that uses them must establish the range itself.
-/
namespace Noema.Lib

open Noema

/-- The primitive `str.byteLen` is the byte count of the UTF-8 encoding. -/
theorem eval_strByteLen (s : String) :
    Prim.eval .strByteLen [.str s] = .ok (.int (s.utf8ByteSize : Int)) := rfl

theorem eval_strByteAt (s : String) (i : Int) :
    Prim.eval .strByteAt [.str s, .int i] = (strByteAtSpec s i).map Lit.u8 := rfl

theorem eval_strOfBytes (b : ByteArray) :
    Prim.eval .strOfBytes [.bytes b] = (strOfBytesSpec b).map Lit.str := rfl

theorem eval_strSlice (s : String) (off len : Int) :
    Prim.eval .strSlice [.str s, .int off, .int len] = (strSliceSpec s off len).map Lit.str := rfl

/-! The wrappers below are the ingest-facing names: `NoemaShell.Ingest.primOf` maps each to the
primitive of the same meaning.  Where a primitive fails, the Lean body returns a default (`0`, `""`),
so the ingested program must establish the range itself. -/

/-- `str.byteLen`: the byte count. -/
def strByteLen (s : String) : Int := (s.utf8ByteSize : Int)

/-- `str.byteAt`; `0` where the primitive fails. -/
def strByteAt (s : String) (i : Int) : UInt8 :=
  match strByteAtSpec s i with
  | .ok b => b
  | .error _ => 0

/-- `str.slice`; `""` where the primitive fails. -/
def strSlice (s : String) (off len : Int) : String :=
  match strSliceSpec s off len with
  | .ok r => r
  | .error _ => ""

/-- `str.ofBytes`.  The Lean body decodes leniently; the primitive fails on invalid UTF-8. -/
def strOfBytes (b : ByteArray) : String := String.fromUTF8Lossy b

/-- `bytes.zeros n`: a buffer of `n` zero bytes (`bytesMake n 0`). -/
def bytesZeros (n : Int) : ByteArray := ByteArray.mk (Array.replicate n.toNat 0)

/-- `bytes.len`: the number of bytes. -/
def bytesLen (b : ByteArray) : Int := (b.size : Int)

/-- `bytes.set b i x`: the buffer with byte `i` replaced; the Lean body leaves `b` unchanged out of
range, the primitive fails there. -/
def bytesSet (b : ByteArray) (i : Int) (x : UInt8) : ByteArray :=
  if h : 0 ≤ i ∧ i.toNat < b.size then b.set i.toNat x h.2 else b

theorem strByteAt_of_ok {s : String} {i : Int} {b : UInt8} (h : strByteAtSpec s i = .ok b) :
    strByteAt s i = b := by
  simp [strByteAt, h]

theorem strSlice_of_ok {s : String} {off len : Int} {r : String} (h : strSliceSpec s off len = .ok r) :
    strSlice s off len = r := by
  simp [strSlice, h]

end Noema.Lib

/-!
# Byte access to strings (WG-6260): the reference meaning of the four string primitives

The kernel primitives `str.byteLen`, `str.byteAt`, `str.ofBytes` and `str.slice` (`Prim`,
`Noema.Core.Syntax`) work on the UTF-8 encoding of a string, with byte offsets:

* `str.byteLen s`: the number of bytes of `s`;
* `str.byteAt s i`: the byte at index `i`; outside `[0, byteLen s)` it fails;
* `str.ofBytes b`: the string whose encoding is `b`; it fails if `b` is not valid UTF-8;
* `str.slice s off len`: the bytes `[off, off + len)` of `s` as a string; it fails if the range is
  outside `s`, or if an end is not a character boundary (then the slice is not valid UTF-8).

Failures are the structured `.error` of `Prim.eval`.  The definitions below are the meaning; the
primitives compute them directly (`str.byteAt` by `String.getUTF8Byte`, in constant time).
-/
namespace Noema

/-- `str.byteAt`: the byte at index `i` of the UTF-8 encoding of `s`. -/
def strByteAtSpec (s : String) (i : Int) : Except String UInt8 :=
  if h : 0 ≤ i ∧ i.toNat < s.utf8ByteSize then
    .ok (s.getUTF8Byte ⟨i.toNat⟩ h.2)
  else .error "str.byteAt: index out of range"

/-- `str.ofBytes`: the string whose UTF-8 encoding is `b`. -/
def strOfBytesSpec (b : ByteArray) : Except String String :=
  match String.fromUTF8? b with
  | some s => .ok s
  | none => .error "str.ofBytes: not valid UTF-8"

/-- `str.slice`: the bytes `[off, off + len)` of `s`, which must be a valid UTF-8 string. -/
def strSliceSpec (s : String) (off len : Int) : Except String String :=
  if 0 ≤ off ∧ 0 ≤ len ∧ off.toNat + len.toNat ≤ s.utf8ByteSize then
    match String.fromUTF8? (s.toUTF8.extract off.toNat (off.toNat + len.toNat)) with
    | some r => .ok r
    | none => .error "str.slice: not on character boundaries"
  else .error "str.slice: range out of bounds"

end Noema

/-!
# Bounds-checked reads over a file's bytes (WG-6428)

Every read of an executable's bytes by the PE checker goes through `rd8`, so a read can never leave the
file: a position at or past the end gives `none`, never a default byte.  The multi-byte readers are built
from it and are `none` as soon as one byte is out of range, so a truncated file is refused where it is
read, not later.

* `rdLE_bound`: a successful read of `n` bytes at `i` lies inside the file (`i + n ≤ size`).
* `rdLE_truncated`: a read that would pass the end of the file is `none`.
-/
namespace Noema.Pe

/-- The byte at `i`, or `none` past the end of the file. -/
def rd8 (b : ByteArray) (i : Nat) : Option Nat :=
  if h : i < b.size then some (b.get i h).toNat else none

/-- The `n` bytes at `i` as a little-endian number.  `none` unless all of them lie in the file. -/
def rdLE (b : ByteArray) (i : Nat) : Nat → Option Nat
  | 0 => if i ≤ b.size then some 0 else none
  | n + 1 =>
    match rd8 b i with
    | none => none
    | some lo =>
      match rdLE b (i + 1) n with
      | none => none
      | some hi => some (lo + 256 * hi)

def rd16 (b : ByteArray) (i : Nat) : Option Nat := rdLE b i 2
def rd32 (b : ByteArray) (i : Nat) : Option Nat := rdLE b i 4
def rd64 (b : ByteArray) (i : Nat) : Option Nat := rdLE b i 8

theorem rd8_bound {b : ByteArray} {i v : Nat} (h : rd8 b i = some v) : i < b.size := by
  unfold rd8 at h
  split at h
  · assumption
  · simp at h

/-- A successful read lies inside the file. -/
theorem rdLE_bound (b : ByteArray) : ∀ (n i v : Nat), rdLE b i n = some v → i + n ≤ b.size := by
  intro n
  induction n with
  | zero =>
    intro i v h
    unfold rdLE at h
    split at h
    · omega
    · simp at h
  | succ n ih =>
    intro i v h
    unfold rdLE at h
    split at h
    · simp at h
    · rename_i lo hlo
      split at h
      · simp at h
      · rename_i hi hhi
        have h1 := rd8_bound hlo
        have h2 := ih (i + 1) hi hhi
        omega

/-- A read that would pass the end of the file is refused. -/
theorem rdLE_truncated (b : ByteArray) (i n : Nat) (h : b.size < i + n) : rdLE b i n = none := by
  cases hr : rdLE b i n with
  | none => rfl
  | some v =>
    have := rdLE_bound b n i v hr
    omega

theorem rd16_truncated (b : ByteArray) (i : Nat) (h : b.size < i + 2) : rd16 b i = none :=
  rdLE_truncated b i 2 h

theorem rd32_truncated (b : ByteArray) (i : Nat) (h : b.size < i + 4) : rd32 b i = none :=
  rdLE_truncated b i 4 h

/-- A NUL-terminated ASCII string at `i`: at most `fuel` bytes, `none` when the file ends first,
no terminator is found or a byte is not printable ASCII. -/
def rdCStrAux (b : ByteArray) (i : Nat) (acc : List Char) : Nat → Option String
  | 0 => none
  | fuel + 1 =>
    match rd8 b i with
    | none => none
    | some 0 => some (String.ofList acc.reverse)
    | some c => if 32 ≤ c ∧ c < 127 then rdCStrAux b (i + 1) (Char.ofNat c :: acc) fuel else none

def rdCStr (b : ByteArray) (i : Nat) (fuel : Nat := 512) : Option String := rdCStrAux b i [] fuel

end Noema.Pe

import Noema.Graph.Canon
/-!
# Hexadecimal text for byte columns

The store keeps canonical encodings as lower-case hexadecimal text.  `unhex`
is strict (lower case only, even length), so a byte string has exactly one
text form: `unhex_hexStr`.
-/
namespace Noema.Persist
open Noema.Canon

def hexVal (c : Char) : Option Nat :=
  if 48 ≤ c.toNat ∧ c.toNat ≤ 57 then some (c.toNat - 48)
  else if 97 ≤ c.toNat ∧ c.toNat ≤ 102 then some (c.toNat - 87)
  else none

def hexBytes : Bytes → List Char
  | [] => []
  | b :: bs => hexDigit (b.toNat / 16) :: hexDigit (b.toNat % 16) :: hexBytes bs

/-- Lower-case hexadecimal text of a byte string. -/
def hexStr (bs : Bytes) : String := String.ofList (hexBytes bs)

def unhexL : List Char → Option Bytes
  | [] => some []
  | a :: b :: cs => do
    let x ← hexVal a
    let y ← hexVal b
    let r ← unhexL cs
    some (UInt8.ofNat (x * 16 + y) :: r)
  | [_] => none

/-- Parse hexadecimal text; `none` when it is not exactly the text of some byte string. -/
def unhex (s : String) : Option Bytes := unhexL s.toList

theorem hexVal_hexDigit : ∀ n, n < 16 → hexVal (hexDigit n) = some n := by decide

theorem unhexL_hexBytes : ∀ bs : Bytes, unhexL (hexBytes bs) = some bs
  | [] => rfl
  | b :: bs => by
    have h1 : b.toNat / 16 < 16 := by have := b.toNat_lt; omega
    have h2 : b.toNat % 16 < 16 := Nat.mod_lt _ (by omega)
    have h3 : (b.toNat / 16) * 16 + b.toNat % 16 = b.toNat := by omega
    simp only [hexBytes, unhexL, hexVal_hexDigit _ h1, hexVal_hexDigit _ h2, unhexL_hexBytes bs]
    show some (UInt8.ofNat ((b.toNat / 16) * 16 + b.toNat % 16) :: bs) = some (b :: bs)
    rw [h3]; simp

theorem unhex_hexStr (bs : Bytes) : unhex (hexStr bs) = some bs := by
  simp [unhex, hexStr, String.toList_ofList, unhexL_hexBytes]

end Noema.Persist

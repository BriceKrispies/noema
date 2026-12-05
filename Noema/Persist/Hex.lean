import Noema.Graph.Canon
/-!
# Hexadecimal text for byte columns

The store keeps canonical encodings as lower-case hexadecimal text.  `unhex`
is strict (lower case only, even length), so a byte string has exactly one
text form: `unhex_hexStr`.

`hexBytes` and `unhexL` recurse once per byte, which overflows the stack on multi-megabyte
byte strings (large value objects, WG-6261).  Accumulator versions, proven equal, replace them
in compiled code (`@[csimp]`, declared before `hexStr` and `unhex` so that their compiled code
uses them); the definitions and theorems are unchanged.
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

def hexBytesAux : Bytes → List Char → List Char
  | [], acc => acc.reverse
  | b :: bs, acc => hexBytesAux bs (hexDigit (b.toNat % 16) :: hexDigit (b.toNat / 16) :: acc)

theorem hexBytesAux_eq : (bs : Bytes) → (acc : List Char) → hexBytesAux bs acc = acc.reverse ++ hexBytes bs
  | [], acc => by simp [hexBytesAux, hexBytes]
  | b :: bs, acc => by simp [hexBytesAux, hexBytes, hexBytesAux_eq bs]

def hexBytesTR (bs : Bytes) : List Char := hexBytesAux bs []

@[csimp] theorem hexBytes_eq_hexBytesTR : @hexBytes = @hexBytesTR := by
  funext bs; simp [hexBytesTR, hexBytesAux_eq]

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

def unhexAux : List Char → Bytes → Option Bytes
  | [], acc => some acc.reverse
  | a :: b :: cs, acc =>
    match hexVal a, hexVal b with
    | some x, some y => unhexAux cs (UInt8.ofNat (x * 16 + y) :: acc)
    | _, _ => none
  | [_], _ => none

theorem unhexAux_eq : (cs : List Char) → (acc : Bytes) → unhexAux cs acc = (unhexL cs).map (acc.reverse ++ ·)
  | [], acc => by simp [unhexAux, unhexL]
  | [_], acc => by simp [unhexAux, unhexL]
  | a :: b :: cs, acc => by
    simp only [unhexAux, unhexL]
    cases hexVal a <;> cases hexVal b <;> simp [unhexAux_eq cs]
    cases unhexL cs <;> simp

def unhexLTR (cs : List Char) : Option Bytes := unhexAux cs []

@[csimp] theorem unhexL_eq_unhexLTR : @unhexL = @unhexLTR := by
  funext cs; simp [unhexLTR, unhexAux_eq]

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

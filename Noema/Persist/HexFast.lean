import Noema.Persist.Hex
import Noema.Graph.Hash
/-!
# Hexadecimal text of byte arrays (WG-6436)

`hexStr` and `unhex` (`Noema.Persist.Hex`) are the specification on lists of bytes and lists of characters.
A 65 MB store is 130 million characters: as lists that is gigabytes of cells and a pointer chase per
character.  Here the same functions are computed on a `ByteArray` and a `String`:

* `hexStrBA b` is `hexStr b.bytes` (`hexStrBA_eq`): a loop that pushes two characters per byte onto one
  string.
* `unhexBA s` is `unhex s` (`unhexBA_eq`).  Parsing is a loop over the string's UTF-8 bytes
  (`unhexCandidate`) and needs no proof of its own: its answer is accepted only when printing it back gives
  exactly `s`, because then `unhex_hexStr` says `unhex s` is that answer.  When the candidate is refused the
  specification's `unhex` runs, so every input (malformed or not) gets the specification's answer.

`unhex` itself is compiled as `unhexBA` followed by the list of its bytes (`@[csimp]`), so every caller,
including the JSON codec, gets the fast parse.
-/
namespace Noema.Persist
open Noema.Canon

/-- `hexStrBA`'s loop: the hexadecimal text of the bytes of `b` from index `i`, appended to `s`. -/
def hexLoop (b : ByteArray) (i : Nat) (s : String) : String :=
  if h : i < b.size then
    let x := (b[i]).toNat
    hexLoop b (i + 1) ((s.push (hexDigit (x / 16))).push (hexDigit (x % 16)))
  else s
termination_by b.size - i

/-- Lower-case hexadecimal text of a byte array. -/
def hexStrBA (b : ByteArray) : String := hexLoop b 0 ""

theorem hexLoop_toList (b : ByteArray) : (n i : Nat) → (s : String) → b.size - i = n →
    (hexLoop b i s).toList = s.toList ++ hexBytes (b.bytes.drop i)
  | 0, i, s, hn => by
    rw [hexLoop]
    have : ¬ i < b.size := by omega
    have hd : b.bytes.drop i = [] := by
      apply List.drop_eq_nil_of_le
      simp [ByteArray.bytes, ByteArray.size_data] at *
      omega
    simp [this, hd, hexBytes]
  | n + 1, i, s, hn => by
    have hi : i < b.size := by omega
    rw [hexLoop]
    simp only [hi, ↓reduceDIte]
    rw [hexLoop_toList b n (i + 1) _ (by omega)]
    have hlen : i < b.bytes.length := by simpa [ByteArray.bytes, ByteArray.size_data] using hi
    have hd : b.bytes.drop i = b.bytes[i] :: b.bytes.drop (i + 1) := List.drop_eq_getElem_cons hlen
    have hget : b.bytes[i] = b[i] := by simp [ByteArray.bytes, ByteArray.getElem_eq_getElem_data]
    rw [hd, hget, hexBytes]
    simp [String.toList_push]

theorem hexStrBA_eq (b : ByteArray) : hexStrBA b = hexStr b.bytes := by
  apply String.toList_inj.1
  rw [hexStr, String.toList_ofList, hexStrBA, hexLoop_toList b (b.size - 0) 0 "" rfl]
  simp

/-- The value of a hexadecimal digit byte; `255` for anything else. -/
@[inline] def nibble (x : UInt8) : UInt8 :=
  if 48 ≤ x ∧ x ≤ 57 then x - 48 else if 97 ≤ x ∧ x ≤ 102 then x - 87 else 255

/-- `unhexCandidate`'s loop: the bytes spelled by the digits of `b` from index `i`, appended to `acc`. -/
def unhexLoop (b : ByteArray) (i : Nat) (acc : ByteArray) : Option ByteArray :=
  if h : i + 1 < b.size then
    let x := nibble b[i]
    let y := nibble b[i + 1]
    if x < 16 && y < 16 then unhexLoop b (i + 2) (acc.push (x * 16 + y)) else none
  else if i = b.size then some acc else none
termination_by b.size - i

/-- The bytes spelled by hexadecimal text, if the text is even-length lower-case hex (a candidate: see
`unhexBA`). -/
def unhexCandidate (s : String) : Option ByteArray :=
  unhexLoop s.toUTF8 0 (ByteArray.emptyWithCapacity (s.utf8ByteSize / 2))

/-- Parse hexadecimal text: `unhex s` as a byte array. -/
def unhexBA (s : String) : Option ByteArray :=
  match unhexCandidate s with
  | some c => if hexStrBA c == s then some c else (unhex s).map fun l => ⟨⟨l⟩⟩
  | none => (unhex s).map fun l => ⟨⟨l⟩⟩

theorem unhexBA_eq (s : String) : (unhexBA s).map ByteArray.bytes = unhex s := by
  have slow : ((unhex s).map fun l => (⟨⟨l⟩⟩ : ByteArray)).map ByteArray.bytes = unhex s := by
    cases unhex s <;> simp [ByteArray.bytes]
  unfold unhexBA
  cases hc : unhexCandidate s with
  | none => exact slow
  | some c =>
    simp only
    split
    · next h =>
      have hs : hexStrBA c = s := by simpa using h
      rw [hexStrBA_eq] at hs
      simp only [Option.map_some]
      rw [← hs, hexStr]
      show some c.bytes = unhex (hexStr c.bytes)
      rw [unhex_hexStr]
    · exact slow

/-- `unhex`, from the array parser (the compiled code of every caller). -/
def unhexViaBA (s : String) : Option Bytes := (unhexBA s).map ByteArray.bytes

@[csimp] theorem unhex_eq_unhexViaBA : @unhex = @unhexViaBA := by
  funext s; exact (unhexBA_eq s).symm

end Noema.Persist

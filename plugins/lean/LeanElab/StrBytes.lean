import Noema.Lib.StrBytes
import Noema.Core.Machine
import Noema.Core.Check

namespace LeanElab.StrBytes
open Noema

private def name (short : String) := "lean.Noema.Lib." ++ short

-- The named lowering rules rely on these complete source contracts.
example (s : String) : Lib.strByteLen s = (s.utf8ByteSize : Int) := rfl
example (s : String) (i : Int) : Lib.strByteAt s i =
    (match strByteAtSpec s i with | .ok x => x | .error _ => 0) := rfl
example (s : String) (i n : Int) : Lib.strSlice s i n =
    (match strSliceSpec s i n with | .ok x => x | .error _ => "") := rfl
example (b : ByteArray) : Lib.strOfBytes b = String.fromUTF8Lossy b := rfl
example (n : Int) : Lib.bytesZeros n = ByteArray.mk (Array.replicate n.toNat 0) := rfl
example (b : ByteArray) : Lib.bytesLen b = (b.size : Int) := rfl
example (b : ByteArray) (i : Int) (x : UInt8) : Lib.bytesSet b i x =
    (if h : 0 ≤ i ∧ i.toNat < b.size then b.set i.toNat x h.2 else b) := rfl

private def checkCall (prog : Program) (short : String) (args : List Lit) (expected : Lit) : Except String Unit := do
  let expr := args.foldl (fun f a => Expr.app f (.lit a)) (Expr.ref (name short) [])
  match (run prog 25000 (Config.start expr)).1 with
  | .value (.lit got) => unless got == expected do throw s!"{short}: result differs from Lean"
  | _ => throw s!"{short}: kernel produced no literal result"

/-- Exercise the actual stored kernel definitions against the linked Lean module. -/
def agreement (snap : Snapshot) : Except String Nat := do
  let compare := checkCall snap.toProgram
  let mut count := 0
  for s in ["", "abc", "héλ", "🌍a", String.singleton (Char.ofNat 0)] do
    compare "strByteLen" [.str s] (.int (Lib.strByteLen s))
    count := count + 1
    for j in [:s.utf8ByteSize+3] do
      let i : Int := (j : Int) - 1
      compare "strByteAt" [.str s,.int i] (.u8 (Lib.strByteAt s i))
      count := count + 1
      for m in [:s.utf8ByteSize+3] do
        let k : Int := (m : Int) - 1
        compare "strSlice" [.str s,.int i,.int k] (.str (Lib.strSlice s i k))
        count := count + 1
  let samples : List (List UInt8) :=
    [[], [0], [0x7f], [0xc2,0x80], [0xe0,0xa0,0x80], [0xed,0x9f,0xbf],
     [0xf0,0x90,0x80,0x80], [0xf4,0x8f,0xbf,0xbf], [0x80,0x80,0x61],
     [0xff,0xff], [0xe2,0x88,0x62], [0xed,0xa0,0x80], [0xc0,0xaf],
     [0xe0,0x9f,0xbf], [0xf0,0x8f,0xbf,0xbf], [0xf4,0x90,0x80,0x80],
     [0xf0,0x90], [0xc2,0x61], [0xf5,0x80,0x80,0x80,0x62]]
  for xs in samples do
    let b := xs.toByteArray
    compare "strOfBytes" [.bytes b] (.str (Lib.strOfBytes b))
    compare "bytesLen" [.bytes b] (.int (Lib.bytesLen b))
    count := count + 2
    for j in [:b.size+3] do
      let i : Int := (j : Int) - 1
      compare "bytesSet" [.bytes b,.int i,.u8 42] (.bytes (Lib.bytesSet b i 42))
      count := count + 1
  for i in ([-3,0,1,9] : List Int) do
    compare "bytesZeros" [.int i] (.bytes (Lib.bytesZeros i))
    count := count + 1
  return count

end LeanElab.StrBytes

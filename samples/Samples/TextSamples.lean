import Noema.Lib.Text
/-!
# Text-builder samples for the measurement (WG-6260)

`mkRope f n` is a balanced rope of `n` leaves, each the same 20-byte string; `f` bounds the depth
(`log₂ n ≤ 64`).  `renderSize n` renders it with `Noema.Lib.Text.render` and returns the byte count
of the result.  `noema-text-bench` ingests these and runs them on both backends.
-/
namespace Samples.Text

open Noema.Lib

def leaf : String := "abcdefghijklmnopqrst"

def mkRope : Nat → Nat → Text
  | 0, _ => .nil
  | f + 1, n =>
    if n < 2 then (if n < 1 then .nil else .str leaf)
    else .cat (mkRope f (n / 2)) (mkRope f (n - n / 2))

def renderSize (n : Nat) : Int := strByteLen (Text.render (mkRope 64 n))

/-- Building the rope and reading its byte count, without rendering: the cost of the input. -/
def buildOnly (n : Nat) : Nat := Text.byteLen (mkRope 64 n)

end Samples.Text

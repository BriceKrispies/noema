/-!
# `NynPlugin.FxGpuWire`: the wire helpers of nyn's GPU executor, as Noema definitions (WG-6309, G1)

nyn's GPU executor (`executors/effect/nyn_effects.c` and its headers) reads little-endian `u64` words
and `u32` fields out of byte payloads and tests their bit fields.  The definitions here are the
shared vocabulary of the pure validators and decoders ported from it (`FxGpuRender`, `FxGpuGraph`,
`FxGpuDevice`): reading a word, shifting, masking, and the closed constants of the wire.

They are written in the subset the ingest accepts (`Nat`, `Bool`, `String`, `List`, `Array`, plain
structural recursion), so the C backend compiles them as they are.  A byte payload is an
`Array Nat` of values below 256; an out-of-range read gives 0 (`Array.getD`), and every caller
checks lengths first, as nyn's C does.
-/
namespace NynPlugin.FxGpu

/-- `2 ^ n`. -/
def pow2 : Nat → Nat
  | 0 => 1
  | n + 1 => 2 * pow2 n

/-- `w >> k`. -/
def shr (w k : Nat) : Nat := w / pow2 k

/-- The low `n` bits of `w`. -/
def low (w n : Nat) : Nat := w % pow2 n

/-- Bit `k` of `w`. -/
def bitOf (w k : Nat) : Nat := (w / pow2 k) % 2

/-- The bits of `a` that `b` does not have, as a number: `a & ~b`, over `fuel` bits. -/
def andNot : Nat → Nat → Nat → Nat
  | 0, _, _ => 0
  | f + 1, a, b =>
    if a = 0 then 0
    else (if a % 2 = 1 && b % 2 = 0 then 1 else 0) + 2 * andNot f (a / 2) (b / 2)

/-- `a & b` over `fuel` bits. -/
def band : Nat → Nat → Nat → Nat
  | 0, _, _ => 0
  | f + 1, a, b =>
    if a = 0 || b = 0 then 0
    else (if a % 2 = 1 && b % 2 = 1 then 1 else 0) + 2 * band f (a / 2) (b / 2)

/-- `a | b` over `fuel` bits. -/
def bor : Nat → Nat → Nat → Nat
  | 0, _, _ => 0
  | f + 1, a, b =>
    if a = 0 && b = 0 then 0
    else (if a % 2 = 1 || b % 2 = 1 then 1 else 0) + 2 * bor f (a / 2) (b / 2)

/-- Whether every bit of `a` is a bit of `b` (`(a & ~b) == 0`, 64 bits). -/
def subsetOf (a b : Nat) : Bool := andNot 64 a b = 0

/-- `2 ^ 64`, `2 ^ 32`: the word and half-word bounds. -/
def two64 : Nat := pow2 64
def two32 : Nat := 4294967296

/-- A little-endian number of `n` bytes at `off`. -/
def leAcc (b : Array Nat) (off : Nat) : Nat → Nat → Nat
  | 0, acc => acc
  | n + 1, acc => leAcc b off n (256 * acc + b.getD (off + n) 0)

def le (b : Array Nat) (off n : Nat) : Nat := leAcc b off n 0

/-- The `u64` word at byte offset `off` (`nyn_gpu_word`). -/
def word (b : Array Nat) (off : Nat) : Nat := le b off 8

/-- Word number `i` of a payload of words. -/
def wd (b : Array Nat) (i : Nat) : Nat := le b (8 * i) 8

def u32at (b : Array Nat) (off : Nat) : Nat := le b off 4
def u16at (b : Array Nat) (off : Nat) : Nat := le b off 2

/-- The bytes `[off, off + n)` of `b`. -/
def slice (b : Array Nat) (off n : Nat) : List Nat :=
  (List.range n).map (fun i => b.getD (off + i) 0)

/-- `a < b` as a Bool, for readability. -/
def lt (a b : Nat) : Bool := decide (a < b)

/-- Whether `n` words from byte offset `off` are all zero. -/
def zeroRun (b : Array Nat) (off : Nat) : Nat → Bool
  | 0 => true
  | n + 1 => word b off = 0 && zeroRun b (off + 8) n

/-- Whether words `[from_, to_)` of the record at byte offset `base` are all zero
(`nyn_graph_zero_words`). -/
def zeroWords (b : Array Nat) (base from_ to_ : Nat) : Bool :=
  if from_ < to_ then zeroRun b (base + 8 * from_) (to_ - from_) else true

end NynPlugin.FxGpu

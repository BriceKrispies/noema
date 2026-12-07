import RustStd.Load
/-!
# Running a model on the reference machine, and the canonical text of its answer (WG-6442)

The agreement evidence compares the text of an answer, so the text is fixed here and written the same way by
the Rust harness (`harness/rs/src/enc.rs`):

* integers in decimal (signed types by their value), `true` / `false`, `()` for unit;
* a `char` as `c` and its code point in decimal; a float as `f` and its bit pattern in hexadecimal;
* a string in double quotes, every byte outside printable ASCII (and `"` and `\`) written `\u{hex}` per scalar;
* a byte buffer as `b[` and hexadecimal bytes `]`;
* an array as `[a b c]`; a constructor as `(k a b)` with `k` its index in the declaration (so `None` is `(0)`,
  `Some x` is `(1 x)`, `Ok x` is `(0 x)`, `Err e` is `(1 e)`, `Ordering::Less` is `(0)`);
* a refused or failed run as `PANIC`; fuel exhaustion as `FUEL`.
-/
namespace RustStd
open Noema

def hexStr (n : Nat) : String := String.ofList (Nat.toDigits 16 n)

def escStr (s : String) : String :=
  let body := s.toList.foldl (fun acc c =>
    let n := c.toNat
    if c == '"' || c == '\\' || n < 0x20 || n ≥ 0x7f then acc ++ "\\u{" ++ hexStr n ++ "}"
    else acc.push c) ""
  "\"" ++ body ++ "\""

def fmtLit : Lit → String
  | .int v => toString v
  | .bool b => toString b
  | .str s => escStr s
  | .unit => "()"
  | .u64 v => toString v.toNat
  | .u8 v => toString v.toNat
  | .u16 v => toString v.toNat
  | .u32 v => toString v.toNat
  | .i32 v => toString (IntWidth.i32.toInt v.toNat)
  | .i64 v => toString (IntWidth.i64.toInt v.toNat)
  | .i8 v => toString (IntWidth.i8.toInt v.toNat)
  | .i16 v => toString (IntWidth.i16.toInt v.toNat)
  | .u128 lo hi => toString (lo.toNat + 2 ^ 64 * hi.toNat)
  | .i128 lo hi => toString (IntWidth.i128.toInt (lo.toNat + 2 ^ 64 * hi.toNat))
  | .char c => "c" ++ toString c.toNat
  | .f32 v => "f" ++ hexStr v.toNat
  | .f64 v => "f" ++ hexStr v.toNat
  | .bytes b => "b[" ++ String.intercalate "" (b.bytes.map fun x => (if x.toNat < 16 then "0" else "") ++ hexStr x.toNat) ++ "]"

mutual
def fmtValue : Nat → Value → String
  | 0, _ => "..."
  | _ + 1, .lit l => fmtLit l
  | _ + 1, .clo _ _ => "#closure"
  | f + 1, .con _ k args => "(" ++ String.intercalate " " (toString k :: fmtValues f args) ++ ")"
  | f + 1, .arr ⟨vs⟩ => "[" ++ String.intercalate " " (fmtValues f vs) ++ "]"
def fmtValues : Nat → List Value → List String
  | 0, _ => []
  | _, [] => []
  | f + 1, v :: vs => fmtValue f v :: fmtValues f vs
end

/-- Runs a closed expression on the reference machine; the canonical text of the answer, and the step count. -/
def runText (P : Program) (fuel : Nat) (e : Expr) : String × Nat :=
  match runFast P fuel (Config.start e) with
  | (.value v, n) => (fmtValue 5000000 v, n)
  | (.failed _, n) => ("PANIC", n)
  | (.exhausted _, n) => ("FUEL", n)
  | (.stuck why, n) => (s!"STUCK {why}", n)
  | (.request op _ _, n) => (s!"EFFECT {op}", n)

end RustStd

import RustTranslate.Corpus
/-!
# Rule-level evidence for the integer rules (WG-6441)

`rules-run FILE` reads the expected lines Rust wrote (`plugins/rust/translate/harness/rules.rs`), builds the rule
expression of `IntRules` for each case, runs it on the reference machine, and prints the same line with its own result.
Identical output files mean every rule agrees with Rust at every width on every edge case.
-/
namespace RustTranslate
open Noema

def widthOf? := StandIn.intW?

def renderRule (v : Value) : String :=
  match v with
  | Value.con t k args =>
    if t.startsWith "rust.tuple." then ",".intercalate (args.map valueStr)
    else toString ((k : Int) - 1)
  | v => valueStr v

def ruleFloatW : String → Option FloatWidth
  | "f32" => some .f32 | "f64" => some .f64 | _ => none

/-- The expression of one rule case, from the tokens of an expected line (before `=>`). -/
def ruleExpr (toks : List String) : Option Expr := do
  let lit := fun (n : String) (s : String) => parseLit n s
  match toks with
  | ["cast", s, d, a] =>
    let sw ← widthOf? s
    let dw ← widthOf? d
    let x ← (lit s a).map Expr.lit
    some (IntRules.intToInt sw dw x)
  | ["b2i", d, a] =>
    let dw ← widthOf? d
    some (IntRules.boolToInt dw (IntRules.bool (a == "1")))
  | ["c2i", d, cp] =>
    let dw ← widthOf? d
    let c ← (lit "char" cp).map Expr.lit
    some (IntRules.charToInt dw c)
  | ["u82c", a] => some (IntRules.u8ToChar (← (lit "u8" a).map Expr.lit))
  | ["f2i", f, d, bits] =>
    let fw ← ruleFloatW f
    let dw ← widthOf? d
    let x ← (lit f bits).map Expr.lit
    some (IntRules.floatToInt fw dw x)
  | ["i2f", s, f, a] =>
    let sw ← widthOf? s
    let fw ← ruleFloatW f
    let x ← (lit s a).map Expr.lit
    some (IntRules.intToFloat sw fw x)
  | [r, t, a, b] =>
    let w ← widthOf? t
    let x ← (lit t a).map Expr.lit
    let y ← (lit t b).map Expr.lit
    match r with
    | "add" => some (IntRules.wrapping .add w x y)
    | "sub" => some (IntRules.wrapping .sub w x y)
    | "mul" => some (IntRules.wrapping .mul w x y)
    | "addo" => some (IntRules.withOverflow .add w x y)
    | "subo" => some (IntRules.withOverflow .sub w x y)
    | "mulo" => some (IntRules.withOverflow .mul w x y)
    | "addu" => some (IntRules.unchecked .add w x y)
    | "subu" => some (IntRules.unchecked .sub w x y)
    | "mulu" => some (IntRules.unchecked .mul w x y)
    | "shl" => some (IntRules.shift .shl w w x y)
    | "shr" => some (IntRules.shift .shr w w x y)
    | "shlu" => some (IntRules.shiftUnchecked .shl w w x y)
    | "div" => some (IntRules.bin .div w x y)
    | "rem" => some (IntRules.bin .rem w x y)
    | "cmp" => some (IntRules.ordering (IntRules.cmp .lt w x y) (IntRules.cmp .eq w x y))
    | "lt" => some (IntRules.cmp .lt w x y)
    | "le" => some (IntRules.cmp .le w x y)
    | _ => none
  | _ => none

def emptyProgram (w : World) (lib : Lib) : Program := lib.program w

def rulesRun (file : String) : IO UInt32 := do
  let text ← IO.FS.readFile file
  let P : Program := { type? := fun t => synthType t |>.orElse fun _ =>
      (StandIn.types.find? (·.1 == t)).map (·.2), eff? := fun _ => none, def? := fun _ => none }
  let mut out : Array String := #[]
  for line in text.splitOn "\n" do
    match line.splitOn " => " with
    | [lhs, _] =>
      let toks := lhs.splitOn " "
      let res :=
        match ruleExpr toks with
        | none => "NORULE"
        | some e =>
          match (run P 1000000 (Config.start e)).1 with
          | Outcome.value v => renderRule v
          | Outcome.failed _ => "PANIC"
          | _ => "STUCK"
      out := out.push s!"{lhs} => {res}"
    | _ => pure ()
  IO.print ("\n".intercalate out.toList ++ "\n")
  return 0

end RustTranslate

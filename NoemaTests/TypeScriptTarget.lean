import Codegen.TypeScript
import Noema.Core.Num
import Lean.Data.Json

/-! Exercise the shared target entry point, including refusals before printing.
The coordinator compiles the emitted module and compares its actual results with
the core's fixed-width arithmetic (WG-7276). -/
namespace NoemaTests.TypeScriptTarget
open Codegen

private def fn (n : String) (t : Ty) (e : Ex) (x := "x") (y := "y") : Decl :=
  .func (.mk n n t [.mk x t, .mk y t] [] [] "entry" [.mk "entry" [.ret e]])

private def chain (count : Nat) : Ex :=
  (List.range count).foldl (fun e _ => .bin .mul (.sint 8) e (.var "x")) (.var "x")

private def widths : List Noema.IntWidth := [.u8, .i8, .u16, .i16, .u32, .i32]
private def ops : List (String × BinOp × Noema.IntOp) :=
  [("add", .add, .add), ("sub", .sub, .sub), ("mul", .mul, .mul)]

private def program : Codegen.Module :=
  .mk (widths.flatMap (fun w =>
    let t := if w.signed then Ty.sint w.bits else Ty.uint w.bits
    ops.map fun (n, op, _) =>
      fn (n ++ w.name) t (.bin op t (.var "x") (.var "y"))) ++
    [fn "nested" (.sint 8) (chain TypeScript.maxExpressionDepth),
     fn "number" (.sint 8) (.bin .add (.sint 8) (.var "then") (.int (.sint 8) 255)) "then"])

def checks : List (String × Bool) :=
  let t := Ty.uint 8
  let x := Ex.var "x"
  let f := fn "f" t x
  let bad := fun n e => fn n t e
  let valid := match TypeScript.emit program with
    | .ok src => !(Text.render src).isEmpty
    | _ => false
  let invalid : List (String × List Decl) := [
    ("name.then-export", [f, bad "then" x]),
    ("name.invalid", [bad "x-y" x]),
    ("name.reserved", [bad "Math" x]),
    ("name.collision", [f, f]),
    ("name.collision", [fn "dup" t x "x" "x"]),
    ("integer.range", [bad "tooBig" (.int t 256)]),
    ("var.unbound", [bad "missing" (.var "z")]),
    ("integer.type", [bad "mixed" (.bin .add t x (.int (.sint 8) 1))]),
    ("ty.uint.64", [fn "wide" (.uint 64) x]),
    ("func.shape", [.func (.mk "g" "g" t [] [] [] "noEntry" [])]),
    ("ex.bin.div", [bad "div" (.bin .div t x x)]),
    ("expr.depth", [fn "deep" (.sint 8) (chain 256)]),
    ("lowering.refused.ECG_REFUSED_x", [bad "lower" (.var "ECG_REFUSED_x")])]
  ("accept typed functions", valid) :: invalid.map fun (key, ds) =>
    (key, match TypeScript.target.emit (.mk ds) with
          | .ok _ => false
          | .refused rs => rs.any fun r => r.construct == key && !r.site.isEmpty && !r.reason.isEmpty)

def fixture : IO UInt32 := do
  let .ok text := TypeScript.emit program | throw (IO.userError "TypeScript fixture refused")
  let mut cases := #[]
  for w in widths do
    let values := [w.minInt, w.minInt + 1, 0, 1, (w.maxInt / 2), w.maxInt - 1, w.maxInt]
    for (n, _, op) in ops do
      for x in values.eraseDups do
        for y in values.eraseDups do
          let z ← IO.ofExcept (w.binop op (w.wrap x) (w.wrap y))
          cases := cases.push (Lean.toJson (n ++ w.name, x, y, w.toInt z))
  IO.println (Lean.Json.mkObj [("source", .str (Text.render text)), ("cases", .arr cases)]).compress
  return 0

end NoemaTests.TypeScriptTarget

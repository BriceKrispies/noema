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

private def block (name : String) (ret : Ty) (params locals : List Var) (body : List St) : Decl :=
  .func (.mk name name ret params locals [] "entry" [.mk "entry" body])

/-- Forward references, a uint 8 predicate over signed operands, a nullary helper and
a local assigned in every branch. Only the requested entry points should be visible on import. -/
private def branches : Codegen.Module :=
  let i := Ty.sint 8
  let u := Ty.uint 32
  let x := Ex.var "x"
  let y := Ex.var "y"
  let bit := fun op n => Ex.select (.cmp op u x y) (.int (.uint 8) n) (.int (.uint 8) 0)
  let bits := fun a b => Ex.bin .bor (.uint 8) a b
  .mk [
    block "route" i [.mk "x" i, .mk "y" i] [.mk "r" i, .mk "flag" (.uint 8)]
      [.set "flag" (.call "less" [x, y]),
       .ite (.var "flag")
         [.ite (.call "less" [x, .call "zero" []])
           [.set "r" (.bin .bxor i x y)]
           [.set "r" (.bin .add i y (.int i 1))]]
         [.set "r" (.select (.cmp .eq i x y) (.bin .band i x (.int i 15)) (.bin .bor i x y))],
       .ret (.var "r")],
    block "less" (.uint 8) [.mk "a" i, .mk "b" i] [] [.ret (.cmp .lt i (.var "a") (.var "b"))],
    block "zero" i [] [] [.ret (.int i 0)],
    block "ordering" (.uint 8) [.mk "x" u, .mk "y" u] []
      [.ret (bits (bits (bit .ne 1) (bit .le 2)) (bits (bit .gt 4) (bit .ge 8)))],
    fn "mask" u (.bin .bor u x (.bin .bxor u y (.int u 4294967295)))]

private def refusal (key : String) : Target.Emission → Bool
  | .ok _ => false
  | .refused rs => rs.any fun r => r.construct == key && !r.site.isEmpty && !r.reason.isEmpty

private def repeatedCalls : List Decl :=
  let name := fun n => "f" ++ Nat.repr n
  let t := Ty.uint 8
  let x := Ex.var "x"
  fn (name 0) t x :: (List.range 20).map fun n =>
    let call := Ex.call (name n) [x, x]
    fn (name (n + 1)) t (.bin .add t call call)

def checks : List (String × Bool) :=
  let t := Ty.uint 8
  let x := Ex.var "x"
  let f := fn "f" t x
  let bad := fun n e => fn n t e
  let body := fun (stmts : List St) => block "g" t [.mk "x" t] [.mk "r" t] stmts
  let call := Ex.call "f" [x, x]
  let large := (List.range 12).foldl (fun e _ => Ex.bin .add t e e) x
  let deep := (List.range (TypeScript.maxBranchDepth + 1)).foldl
    (fun sts _ => [St.ite x sts []]) []
  let valid := match TypeScript.emit program with
    | .ok src => !(Text.render src).isEmpty
    | _ => false
  let invalid : List (String × List Decl) := [
    ("name.then-export", [f, bad "then" x]),
    ("name.invalid", [bad "x-y" x]),
    ("name.reserved", [bad "Math" x]),
    ("name.collision", [f, f]),
    ("name.collision", [fn "dup" t x "x" "x"]),
    ("name.shadow", [f, fn "g" t call "x" "f"]),
    ("name.shadow", [f, block "g" t [.mk "x" t] [.mk "f" t] [.ret call]]),
    ("name.collision", [block "g" t [.mk "x" t] [.mk "x" t] [.ret x]]),
    ("call.missing", [bad "g" call]),
    ("call.arity", [f, bad "g" (.call "f" [x])]),
    ("call.cycle", [bad "f" call]),
    ("call.cycle", [bad "f" (.call "g" [x, x]), bad "g" (.select x x call)]),
    ("call.budget", repeatedCalls),
    ("integer.type", [f, bad "g" (.call "f" [x, .int (.sint 8) 0])]),
    ("integer.type", [f, block "g" (.uint 16) [.mk "x" t] [] [.ret call]]),
    ("integer.type", [bad "g" (.select (.int (.sint 8) 1) x x)]),
    ("integer.type", [fn "g" (.sint 8) (.cmp .eq (.sint 8) x x)]),
    ("local.uninitialized", [body [.ite x [.set "r" x] [], .ret (.var "r")]]),
    ("local.uninitialized", [body [.ite x [.set "r" x] [.set "r" (.var "r")], .ret x]]),
    ("local.target", [body [.set "x" x, .ret x]]),
    ("func.shape", [body [.ret x, .ret x]]),
    ("func.size", [bad "g" large]),
    ("module.size", List.replicate (TypeScript.maxFunctions + 1) f),
    ("decl.externFunc", [.externFunc "extern" "extern" t []]),
    ("ex.callInd", [bad "g" (.callInd (.fn [t] t) (.funcRef "g") [x])]),
    ("branch.depth", [body (deep ++ [.ret x])]),
    ("ex.cmp.uno", [bad "g" (.cmp .uno t x x)]),
    ("integer.range", [bad "tooBig" (.int t 256)]),
    ("var.unbound", [bad "missing" (.var "z")]),
    ("integer.type", [bad "mixed" (.bin .add t x (.int (.sint 8) 1))]),
    ("ty.uint.64", [fn "wide" (.uint 64) x]),
    ("func.shape", [.func (.mk "g" "g" t [] [] [] "noEntry" [])]),
    ("ex.bin.div", [bad "div" (.bin .div t x x)]),
    ("expr.depth", [fn "deep" (.sint 8) (chain 256)]),
    ("lowering.refused.ECG_REFUSED_x", [bad "lower" (.var "ECG_REFUSED_x")])]
  let selected := match TypeScript.emitExports branches ["route", "mask", "ordering"] with
    | .ok text =>
      let src := Text.render text
      src.contains "export function route(" && src.contains "function less(" &&
        !src.contains "export function less(" && !src.contains "export function zero("
    | .refused _ => false
  [("accept typed functions", valid), ("private forward calls and branches", selected),
   ("export.missing", refusal "export.missing" (TypeScript.emitExports branches ["absent"])),
   ("duplicate export", refusal "name.collision" (TypeScript.emitExports branches ["mask", "mask"])),
   ("invalid private callee", refusal "call.missing" (TypeScript.emitExports (.mk [bad "g" call]) []))] ++
    invalid.map fun (key, ds) => (key, refusal key (TypeScript.target.emit (.mk ds)))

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
  let .ok branchText := TypeScript.emitExports branches ["route", "mask", "ordering"]
    | throw (IO.userError "TypeScript branch fixture refused")
  let mut controls := #[]
  let i := Noema.IntWidth.i8
  for (x, y) in [(-128, -1), (-1, 127), (0, 127), (127, 127), (127, -128), (-1, -128)] do
    let a := i.wrap x
    let b := i.wrap y
    let z ← IO.ofExcept (if i.cmp .lt a b then
      if i.cmp .lt a 0 then i.binop .xor a b else i.binop .add b 1
      else if i.cmp .eq a b then i.binop .and a 15 else i.binop .or a b)
    controls := controls.push (Lean.toJson ("route", x, y, i.toInt z))
  let u := Noema.IntWidth.u32
  for (a, b) in [(2147483648, 4294967295), (4294967295, 1), (0, 0)] do
    let inv ← IO.ofExcept (u.binop .xor b 4294967295)
    let z ← IO.ofExcept (u.binop .or a inv)
    controls := controls.push (Lean.toJson ("mask", a, b, u.toInt z))
    let bit := fun op (n : Nat) => if u.cmp op a b then n else 0
    let order := bit .ne 1 + bit .le 2 + bit .gt 4 + bit .ge 8
    controls := controls.push (Lean.toJson ("ordering", a, b, order))
  IO.println (Lean.Json.mkObj [("source", .str (Text.render text)), ("cases", .arr cases),
    ("branches", .str (Text.render branchText)), ("controls", .arr controls)]).compress
  return 0

end NoemaTests.TypeScriptTarget

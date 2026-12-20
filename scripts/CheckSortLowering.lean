import Noema.Core.Check
import Noema.Core.Machine
import NoemaShell.Ingest

/-! WG-7179. Check executable consumers of local sorts and static dictionaries.
Run with Lean against the combined build. -/
namespace CheckSortLowering
open Noema Noema.Ingest

def aliases (n : Nat) : Bool :=
  let T : Type := Nat
  let x : T := n
  let p : Prop := x = 7
  let q : Prop := p ∨ x = 9
  decide q

def explicitTest (n : Nat) : Bool :=
  let x := n
  decide (x = 7 ∨ x = 9)

opaque hidden (n : Nat) : Nat := n
def hiddenTest (n : Nat) : Bool :=
  let p : Prop := hidden n = 0
  decide p

opaque hiddenDecision (p : Prop) [d : Decidable p] : Decidable p := d
def hiddenInstance (n : Nat) : Bool :=
  let p : Prop := n = 0
  @decide p (hiddenDecision p)

def compareWith {α : Type} [BEq α] (x y : α) : Bool := !(x == y)

section
local instance : BEq Bool := ⟨fun x _ => x⟩
def shadowed (x y : Bool) : Bool := compareWith x y
end

def dynamic (flag x y : Bool) : Bool := @compareWith Bool ⟨fun _ _ => flag⟩ x y
def nested (x y : Bool) : Bool := @compareWith Bool ⟨fun a b => compareWith a b⟩ x y
def recur {α : Type} [BEq α] (x y : α) : Nat → Bool
  | 0 => x == y
  | n+1 => !(recur x y n)
def recursiveUse (x y : Bool) : Bool := recur x y 3

private def checkRefusals : Lean.MetaM Unit := do
  let bad ← NoemaShell.Ingest.ingest
    [``hiddenTest, ``hiddenInstance, ``dynamic, ``nested, ``recursiveUse, ``compareWith]
  for (name, reason) in [(``hiddenTest, "opaque constant"), (``hiddenInstance, "non-canonical"),
      (``dynamic, "typeclass-polymorphic"), (``nested, "typeclass-polymorphic"),
      (``recursiveUse, "typeclass-polymorphic"), (``compareWith, "typeclass parameter")] do
    unless bad.unsupported.any (fun u => u.name == name.toString && u.reason.startsWith reason) do
      throwError "missing {reason} refusal for {name}"

private def checkConsumers : Lean.MetaM Unit := do
  let ir ← NoemaShell.Ingest.ingest [``aliases, ``explicitTest, ``shadowed,
    ``FFmt.quiet, ``FFmt.neg, ``IntWidth.binop]
  for u in ir.unsupported do
    throwError "unexpected refusal of {u.name} at {u.head}: {u.reason}"
  let .ok entries := translate "fixture" ir.decls | throwError "consumer translation failed"
  let s := Snapshot.ofList entries
  unless (Check.wfSnapshot s).isEmpty && (Check.checkSnapshot s).isOk do
    throwError "ill-typed consumer snapshot"
  let p := s.toProgram
  let id := fun (n : Lean.Name) => objId "fixture" n.toString
  let some direct := p.def? (id ``explicitTest) | throwError "lost explicit test"
  unless p.def? (id ``aliases) = some direct do
    throwError "substitution changed the lowered decision or ordinary let"
  let call := fun (n : Lean.Name) (args : List Expr) =>
    (runFast p 50000 (.eval (args.foldl Expr.app (.ref (id n) [])) [] [])).1
  for (x,y) in [(false, false), (false, true), (true, false), (true, true)] do
    let .value (.lit (.bool b)) := call ``shadowed [.lit (.bool x), .lit (.bool y)]
      | throwError "shadowed comparison did not execute"
    unless b == !x do throwError "lost the actual comparison instance"
  let nat := fun (n : Nat) => Expr.lit (.int n)
  let format := Expr.con (id ``FFmt) [] 0 [nat 3, nat 4]
  for x in [0, 1, 8, 127, 128, 255] do
    for (name, expected) in [(``FFmt.quiet, x ||| 8), (``FFmt.neg, x ^^^ 128)] do
      let .value (.lit (.int got)) := call name [format, nat x]
        | throwError "{name} did not execute at {x}"
      unless got == Int.ofNat expected do throwError "wrong result at {name} {x}"
  let w := Expr.con (id ``IntWidth) [] 0 []
  let op := Expr.con (id ``IntOp) [] 10 []
  let .value (.con t 1 [.lit (.int 165)]) := call ``IntWidth.binop [w, op, nat 255, nat 90]
    | throwError "byte xor did not return the expected success payload"
  unless t == id ``Except do throwError "wrong result family"

run_meta do
  checkRefusals
  checkConsumers

end CheckSortLowering

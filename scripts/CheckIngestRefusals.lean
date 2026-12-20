import Noema.Ingest.Refusals
import Noema.Wasm.Interp
import NoemaShell.Ingest

/-! WG-7179. Diagnostic reachability and exact lowering checks for the
compiled frontend. Run against the built library on the combined stack. -/
namespace CheckIngestRefusals
open Noema Noema.Ingest

-- Only the reference graph matters in this fixture. Both members of the
-- bad cycle reach both failures, including the second edge lost by close.
private def node (name : String) (edges : List String) : IngestDecl :=
  .type name [] [⟨name, edges.map fun n => .adt n []⟩]

private def checkRanking : Lean.MetaM Unit := do
  let decls := [node "left" ["right", "first", "first"], node "right" ["left", "second"],
    node "both" ["left", "right", "third"], node "only" ["third"],
    node "safe" ["loop"], node "loop" ["safe"], node "dangling" ["absent"]]
  let errors : List Unsupported := [⟨"first", "A", "typeclass parameter"⟩,
    ⟨"second", "B", "typeclass-polymorphic function"⟩,
    ⟨"third", "rec", "recursor (structural recursion was not recovered)"⟩,
    ⟨"unrelated", "f", "unsupported type"⟩]
  let roots := ["both", "only", "left", "right", "both", "safe", "dangling"]
  for raw in [Ingested.mk decls errors, Ingested.mk decls.reverse errors.reverse] do
    let [classes, recursion, missing] := Refusals.rank raw roots
      | throwError "lost a blocker or counted an unrelated refusal"
    unless classes.capability == "typeclass specialization" &&
        classes.roots == ["both", "left", "right"] &&
        classes.causes.map (·.refusal.name) == ["first", "second"] &&
        classes.causes.all (·.roots == classes.roots) &&
        recursion.capability == "recursion recovery" && recursion.roots == ["both", "only"] &&
        missing.capability == "missing declaration" && missing.roots == ["dangling"] do
      throwError "incorrect dependency ranking"
    unless (raw.close.decls.map (·.name)).mergeSort == ["loop", "safe"] do
      throwError "closure disagrees with diagnostic graph"

-- Agreement at zero is insufficient. The actual dictionary must agree.
def changed : Int := @Nat.cast Int ⟨fun n => Int.ofNat (n + n)⟩ 0

section
local instance : NatCast Int := ⟨fun n => Int.ofNat (n + 1)⟩
def shadowed (n : Nat) : Int := Nat.cast n
end

opaque hidden (n : Nat) : Nat := n
def callsHidden (n : Nat) : Int := (hidden n : Int)

private def checkNegative : Lean.MetaM Unit := do
  let bad ← NoemaShell.Ingest.ingest [``changed, ``shadowed, ``callsHidden]
  for name in [``changed, ``shadowed] do
    unless bad.unsupported.any (fun u => u.name == name.toString &&
        u.head == "Nat.cast" && u.reason == "non-canonical natural-to-integer cast") do
      throwError "accepted a different cast instance in {name}"
  unless bad.unsupported.any (fun u => u.name == (``callsHidden).toString &&
      u.head == (``hidden).toString && u.reason.startsWith "opaque constant") do
    throwError "lost an opaque dependency behind a cast"

-- Check actual lowered bodies, including argument order, de Bruijn indices,
-- natural-to-integer inclusion, zero-divisor handling and result conversion.
private def wrapIntBody : Expr :=
  let z : Expr := .lit (.int 0)
  let modulus : Expr := .app (.app (.ref "fixture.Nat.pow" []) (.lit (.int 2))) (.var 3)
  let remainder : Expr := .letE (.var 0) (.letE modulus
    (.ite (.prim .intEq [.var 0, z]) (.var 1) (.prim .intMod [.var 1, .var 0])))
  .fn .int [] (.arrow .int [] .int) (.fn .int [] .int
    (.letE remainder (.ite (.prim .intLt [.var 0, z]) z (.var 0))))

private def checkLowering : Lean.MetaM Unit := do
  let ir ← NoemaShell.Ingest.ingest [``FFmt.emin, ``Wasm.wrapInt]
  for u in ir.unsupported do
    throwError "unexpected refusal in {u.name} at {u.head}: {u.reason}"
  let .ok entries := translate "fixture" ir.decls | throwError "cast lowering failed"
  let p := (Snapshot.ofList entries).toProgram
  let fmt : Ty := .adt "fixture.Noema.FFmt" []
  let emin : Expr := .fn fmt [] .int
    (.prim .intSub [.lit (.int 1), .app (.ref "fixture.Noema.FFmt.bias" []) (.var 0)])
  unless p.def? "fixture.Noema.FFmt.emin" = some ⟨0, .arrow fmt [] .int, emin⟩ do
    throwError "unexpected lowering of FFmt.emin"
  unless p.def? "fixture.Noema.Wasm.wrapInt" =
      some ⟨0, .arrow .int [] (.arrow .int [] .int), wrapIntBody⟩ do
    throwError "unexpected lowering of Wasm.wrapInt"

run_meta do
  checkRanking
  checkNegative
  checkLowering

end CheckIngestRefusals

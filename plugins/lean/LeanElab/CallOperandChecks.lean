import LeanElab.CallOperands
import LeanElab.ExtractNat

/-! Compiler-side controls for direct operands (WG-7203). -/
namespace LeanElab.CallOperandChecks
open Noema.Ingest LeanElab.CallOperands

-- Reversing these two uses leaves the sum and both targets unchanged.
def bump (x : Nat) := Nat.succ x
def repeated : Nat := Nat.add (bump 1) (bump 2)
def selectLeft (x _y : Nat) := x
def lexical (x : Nat) := let y := selectLeft x 1; selectLeft y x
def compound (x : Nat) := selectLeft (Nat.add x 1) x
def nested (x : Nat) := selectLeft (selectLeft x 1) x
def unusual (x : Nat) := selectLeft x (@OfNat.ofNat Nat 1 ⟨2⟩)

private def original : List IngestDecl := extract_nat% repeated
private def uses : Compiler := compiler_uses% repeated
private def observed : Observations := compiler_operands% repeated
private def target := (``selectLeft).toString
private def pair (a b : Nat) : List IngestDecl := original.map fun d =>
  if d.name == (``repeated).toString then
    .func d.name [] [] .nat (.prim "Nat.add"
      [.call (``bump).toString [] [.natLit a], .call (``bump).toString [] [.natLit b]])
  else d

set_option maxRecDepth 4000 in
example : Agrees original uses observed := check_sound (by decide)
#guard check (pair 1 2) uses observed
#guard !check (pair 2 1) uses observed
#guard !check (pair 1 1) uses observed
#guard !check original uses observed.tail
#guard !check original (uses.map fun (n, sites) => (n, sites.reverse)) observed

-- A report with the old target routes still reconciles after changing the
-- bodies and lowering them together. The independent operands reject that IR.
private def rows (ds : List IngestDecl) : Option (List Noema.Ingest.CallOccurrences.Row) := do
  let os ← (translate "test" ds).toOption
  Noema.Ingest.CallOccurrences.inventory "test" ds uses (Noema.Snapshot.ofList os)
#guard (rows original).isSome && decide (rows original = rows (pair 2 1))

private def localIR : List IngestDecl := extract_nat% lexical
private def localUses : Compiler := compiler_uses% lexical
private def localObs : Observations := compiler_operands% lexical
private def localCall (a b : String) : List IngestDecl := localIR.map fun d =>
  if d.name == (``lexical).toString then
    .func d.name [] [("p", .nat)] .nat
      (.letE "q" (.call target [] [.var "p", .natLit 1]) (.call target [] [.var a, .var b]))
  else d

#guard check localIR localUses localObs
#guard check (localCall "q" "p") localUses localObs
#guard !check (localCall "p" "q") localUses localObs
#guard !check (localCall "q" "q") localUses localObs
#guard !check (localCall "missing" "p") localUses localObs

open Lean in
run_meta do
  let env ← getEnv
  for n in [``compound, ``nested, ``unusual] do
    if (observe env [n, ``selectLeft] n).isSome then
      throwError "unexpected compiler operand accepted in {n}"

end LeanElab.CallOperandChecks

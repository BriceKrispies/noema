import Noema.Ingest.PairedLedger

/- Run with lake env lean -DwarningAsError=true scripts/CheckPairedLedger.lean.
   The intent below is literal, separate from the snapshots and the submitted ledger. -/
open Noema Noema.Ingest.FormalCoverage Noema.Ingest.PairedLedger

namespace PairedControls

private def decl (e : Expr) : SemObject := .defn ⟨0, .bool, e⟩
private def yes := Expr.lit (.bool true)
private def no := Expr.lit (.bool false)
private def helper := decl yes
private def edited := decl (.ite no no yes)
private def aliasObj := decl (.ref "helper" [])
private def oldCall := decl (.ref "a" [])
private def newCall := decl (.ref "merged" [])
private def consumer := decl (.ref "caller" [])
private def inv := Expr.fn .bool [] .bool (.var 0)
private def machine := SemObject.machine ⟨.bool, yes, [], [inv, inv]⟩
private def claim := SemObject.prop ⟨.contract, .holds (.ref "caller" [])⟩
private def evidence := SemObject.evidence ⟨"statement", .decide 100⟩

private def table (s : Snapshot) : Graph.Table :=
  ⟨⟨(Hash.snapshotId s).hex, "tools", "imports-by-content", "env", "target",
    "observer", "models", "checker", "no-assumptions"⟩, s, OMap.empty, []⟩

private def old := table (Snapshot.ofList [
  ("a", aliasObj), ("b", aliasObj), ("caller", oldCall), ("dead", consumer),
  ("helper", helper), ("machine", machine), ("proof", evidence), ("statement", claim)])
private def new := table (Snapshot.ofList [
  ("caller", newCall), ("helper", edited), ("machine", machine), ("merged", aliasObj),
  ("newConsumer", consumer), ("proof", evidence), ("statement", claim)])

private def plan : Approval := ⟨old.pins, [
  ⟨"a", some aliasObj, none⟩, ⟨"b", some aliasObj, none⟩,
  ⟨"caller", some oldCall, some newCall⟩, ⟨"dead", some consumer, none⟩,
  ⟨"helper", some helper, some edited⟩, ⟨"merged", none, some aliasObj⟩,
  ⟨"newConsumer", none, some consumer⟩],
  [("a", "merged"), ("b", "merged")], [], 100⟩

private def ledger := derive plan old new
private def verify (l : Ledger) := check plan old new l [] []
private def regenerate (a : Approval) (s t : Graph.Table) :=
  check a s t (derive a s t) [] []

#guard verify ledger
#guard ledger.original.callers.contains "dead" && ledger.original.callers.contains "proof"
#guard ledger.candidate.callers.contains "newConsumer" && ledger.candidate.closure.contains "helper"
#guard ledger.original.invariants = [("machine", inv, 0), ("machine", inv, 1)]
#guard (ledger.candidate.objects.find? fun r => r.key == "merged").map (·.counterparts) =
  some ["a", "b"]
#guard (ledger.original.objects.find? fun r => r.key == "dead").map (·.counterparts) = some []
#guard (ledger.candidate.objects.find? fun r => r.key == "newConsumer").map (·.counterparts) = some []

-- Omission on either side, even when the corresponding verdict would be true.
private def withoutKey (s : Side) (k : ObjId) := {s with objects := s.objects.filter fun r => r.key != k}
#guard ["dead", "proof", "statement", "a", "b", "helper"].all fun k =>
  !verify {ledger with original := withoutKey ledger.original k}
#guard !verify {ledger with candidate := withoutKey ledger.candidate "newConsumer"}
#guard !verify {ledger with candidate := {ledger.candidate with invariants := [("machine", inv, 0)]}}
#guard !verify {ledger with original := ledger.candidate}
#guard !verify {ledger with candidate := {ledger.candidate with callers := []}}

-- Even an exactly regenerated ledger cannot authorize a different edit or policy.
#guard !regenerate {plan with changes := plan.changes.tail} old new
#guard !regenerate {plan with objects := ("a", "merged") :: plan.objects} old new
#guard !regenerate {plan with objects := [("a", "caller")]} old new
#guard !regenerate {plan with objects := ("dead", "merged") :: plan.objects} old new
#guard !regenerate {plan with roles := [("x", "z"), ("y", "z")]} old new
#guard !regenerate plan old {new with pins := {new.pins with imports := "same-name/different-content"}}
#guard !regenerate plan old {new with pins := {new.pins with checker := "other"}}
#guard !regenerate plan old {new with pins := {new.pins with assumptions := "extra"}}

-- Keep the exact delta fixed while corrupting evidence on *both* sides.
private def proofPair (o : SemObject) :=
  let s := table (old.snapshot.insert "proof" o)
  let t := table (new.snapshot.insert "proof" o)
  regenerate {plan with trust := s.pins} s t
#guard !proofPair (.evidence ⟨"statement", .assume "trusted"⟩)
#guard !proofPair (.evidence ⟨"statement", .decide 0⟩)
#guard !proofPair (.evidence ⟨"statement", .bounded [[]] 100⟩)
#guard !regenerate {plan with fuel := 0} old new

-- Approving a structural removal still cannot retire a proof or a proposition.
private def dropped := table ((new.snapshot.erase "proof").erase "statement")
private def removal : Approval := {plan with changes := plan.changes.take 5 ++
  [⟨"proof", some evidence, none⟩, ⟨"statement", some claim, none⟩] ++ plan.changes.drop 5}
#guard !regenerate removal old dropped

-- A newly required, unproved obligation cannot disappear behind an empty graph.
private def extra := table (new.snapshot.insert "unproved" claim)
#guard !regenerate {plan with changes := plan.changes ++ [⟨"unproved", none, some claim⟩]} old extra

-- The original is evaluated under its own program. A constant candidate
-- cannot conceal a changed inherited caller or a false original proof.
private def wrong := table (old.snapshot.insert "helper" (decl no))
private def wrongPlan : Approval :=
  {plan with trust := wrong.pins, changes := plan.changes.map fun c =>
    if c.key = "helper" then {c with original := some (decl no)} else c}
#guard !regenerate wrongPlan wrong new

-- Explicit external roles need actual witnesses, even when all native rows replay.
private def external (t : Graph.Table) : Graph.Table := {t with rows :=
  [("writer", ⟨"helper", ⟨"x", "write x", .writer "grammar" "pin", []⟩, []⟩)]}
#guard !regenerate plan (external old) new
#guard !regenerate plan (external old) (external new)

end PairedControls

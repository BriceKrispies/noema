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
-- Leave the full object inventory and every other impacted caller intact.
#guard !verify {ledger with original := {ledger.original with
  callers := ledger.original.callers.erase "dead"}}
#guard !verify {ledger with candidate := {ledger.candidate with
  callers := ledger.candidate.callers.erase "newConsumer"}}
#guard !ledger.original.callers.contains "newConsumer" && !ledger.candidate.callers.contains "dead"

-- Even an exactly regenerated ledger cannot authorize a different edit or policy.
#guard !regenerate {plan with changes := plan.changes.tail} old new
#guard !regenerate {plan with objects := ("a", "merged") :: plan.objects} old new
#guard !regenerate {plan with objects := [("a", "caller")]} old new
#guard !regenerate {plan with objects := ("dead", "merged") :: plan.objects} old new
#guard !regenerate {plan with roles := [("x", "z"), ("y", "z")]} old new
#guard !regenerate plan old {new with pins := {new.pins with imports := "same-name/different-content"}}
#guard !regenerate plan old {new with pins := {new.pins with checker := "other"}}
#guard !regenerate plan old {new with pins := {new.pins with assumptions := "extra"}}

-- The file table is independent of the import pin. An uncovered input
-- cannot hide in either table, even when the submitted ledger is exact.
private def withImport (t : Graph.Table) (content : String) : Graph.Table :=
  let src := Noema.Ingest.sourceOf "repo"
    ⟨"Lib.lean", "100644", Layer1.blobIdOf content.toUTF8, content.toUTF8.toList⟩
  {t with files := t.files.insert src.path src}
private def originalImport := withImport old "def answer := 1"
private def changedImport := withImport new "def answer := 2"
#guard derive plan originalImport changedImport = ledger
#guard !regenerate plan originalImport new
#guard !regenerate plan old changedImport
#guard !regenerate plan originalImport changedImport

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

-- The same valid decision proof under a fresh name needs an approved
-- move. Even two identical proofs must not collapse onto one destination.
private def renamed := table ((new.snapshot.erase "proof").insert "renamed" evidence)
private def renamePlan : Approval := {plan with
  changes := plan.changes.take 5 ++ [⟨"proof", some evidence, none⟩] ++
    plan.changes.drop 5 ++ [⟨"renamed", none, some evidence⟩]
  objects := ("proof", "renamed") :: plan.objects}
#guard regenerate renamePlan old renamed
#guard !regenerate {renamePlan with objects := plan.objects} old renamed
private def twoProofs := table (old.snapshot.insert "proof2" evidence)
private def mergeProofs : Approval := {renamePlan with
  trust := twoProofs.pins
  changes := renamePlan.changes.take 6 ++ [⟨"proof2", some evidence, none⟩] ++
    renamePlan.changes.drop 6
  objects := ("proof2", "renamed") :: renamePlan.objects}
#guard !regenerate mergeProofs twoProofs renamed
#guard !regenerate {mergeProofs with objects := renamePlan.objects} twoProofs renamed

-- Compiler source receipts are ordinary data. A string naming a proof
-- is invisible to SemObject.deps, even with a well-typed receipt schema.
private def receiptType := "lean.proof.Source"
private def receiptKey := "lean.proof.source:sha:Example.lean"
private def proofKey := "lean.proof.checked:module"
private def receipt (key : String) : SemObject :=
  .value ⟨.adt receiptType [], .con receiptType 0
    (["Example.lean", "sha", key, "graph", "digest"].map fun x => .lit (.str x))⟩
private def storedText (x : String) : SemObject := .value ⟨.str, .lit (.str x)⟩
private def receipts := table (Snapshot.ofList [
  (receiptType, .type ⟨0, [⟨"Source", [.str, .str, .str, .str, .str]⟩]⟩),
  (receiptKey, receipt proofKey), (proofKey, storedText "archive"), ("helper", helper)])
private def replace (k : ObjId) (obj : SemObject) :=
  regenerate ⟨receipts.pins, [⟨k, receipts.snapshot.get? k, some obj⟩], [], [], 100⟩
    receipts (table (receipts.snapshot.insert k obj))
#guard replace "helper" edited
#guard !replace receiptKey (receipt "missing")
#guard !replace receiptKey (storedText "replacement")
#guard !replace proofKey (storedText "other archive")
#guard !replace "lean.proof.checked:extra" (storedText "extra archive")
private def movedReceipt := table
  ((receipts.snapshot.erase receiptKey).insert "newReceipt" (receipt proofKey))
#guard !regenerate ⟨receipts.pins,
    [⟨receiptKey, some (receipt proofKey), none⟩, ⟨"newReceipt", none, some (receipt proofKey)⟩],
    [(receiptKey, "newReceipt")], [], 100⟩ receipts movedReceipt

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

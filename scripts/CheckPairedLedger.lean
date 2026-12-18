import Noema.Ingest.PairedLedger
import Noema.Graph.SnapshotFacts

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
private def verify (l : Ledger) :=
  checkWithModels plan old new (by intro k b h; cases h) l [] []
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

-- The exact authorized object changes, observations, and decision proof
-- agree in all these cases. The live caller must preserve every reference,
-- including two references whose approved destinations coincide.
private def callerPair (x y : SemObject) : Bool :=
  let s := table (old.snapshot.insert "caller" x)
  let t := table (new.snapshot.insert "caller" y)
  let changes := plan.changes.map fun c =>
    if c.key == "caller" then Change.mk "caller" (some x) (some y) else c
  regenerate {plan with trust := s.pins, changes} s t

private def twice (a b : String) := decl (.ite yes (.ref a []) (.ref b []))
#guard callerPair (twice "a" "b") (twice "merged" "merged")
#guard !callerPair (twice "a" "b") newCall
#guard !callerPair (twice "a" "a") newCall
#guard !callerPair (twice "a" "caller") newCall
#guard !callerPair oldCall helper

-- Explicit and subject links may both hide a deleted live reference in
-- the expanded inventory. Neither table needs to be trusted to show this.
private def masked (obj : SemObject) : Graph.Table :=
  {table ((Snapshot.empty.insert "helper" helper).insert "f" obj) with rows := [
    ("f.role", ⟨"f", ⟨"fixture", "entry", .unsupported, ["helper"]⟩, ["h.role"]⟩),
    ("h.role", ⟨"helper", ⟨"fixture", "helper", .unsupported, []⟩, []⟩)]}
#guard (masked aliasObj).inventory = (masked helper).inventory
example : ¬ EdgeContinuity plan (masked aliasObj) (masked helper) := by
  intro edges
  have gone := edges.live "f" aliasObj helper (Snapshot.get?_insert_self ..)
    (Snapshot.get?_insert_self ..)
  exact (by decide : ([] : List String) ≠ ["helper"]) gone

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

/- A one-token language reads a byte as an integer. Both interpretations
are proved at each live table. The owner separately approves 7 → 8. -/
namespace SourcePairControls

open Noema.Ingest Noema.Layer1

private def bytes (n : UInt8) : ByteArray := ⟨#[n]⟩
private def source (path : String) (n : UInt8) :=
  sourceOf "fixture" ⟨path, "100644", blobIdOf (bytes n), [n]⟩
private def src := source "byte"
private def lib := source "lib" 4
private def syntaxId := fileId "fixture" "byte"
private def libId := fileId "fixture" "lib"
private def head (s : SourceDecl) : FileHead := ⟨"byte", "v1", 1, 1, 0, 1, sourceKey s, s.path⟩
private def tree (s : SourceDecl) (n : UInt8) := fileD (head s) (tokenD 0 (bytes n))
private def syntaxObj (s : SourceDecl) (n : UInt8) : SemObject := .value ⟨.adt tFile [], tree s n⟩
private def number (n : UInt8) : ValueDecl := ⟨.int, natD n.toNat⟩

private def readNumber (s : SourceDecl) : Option ValueDecl := do
  let [n] := s.bytes | none
  return number n

private def schema? (k : String) : Option TypeDecl := do
  let .type d ← typeObjects.lookup k | none
  return d

private def schema (k : String) (h : (schema? k).isSome := by decide) : TypeDecl :=
  (schema? k).get h

-- Keep the interpreted value separate from the file byte. Every candidate
-- must supply actual evidence for its own reader and stored value.
private structure Interpretation where
  read : SourceDecl → Option ValueDecl
  output : UInt8 → UInt8
  agrees : ∀ n, read (src n) = some (number (output n))
  base : Snapshot := Snapshot.empty

private def faithful : Interpretation := {read := readNumber, output := id, agrees := fun _ => rfl}

private def snapshot (n : UInt8) (v : Interpretation := faithful) : Snapshot :=
  v.base
    |>.insert tFile (.type (schema tFile))
    |>.insert tNode (.type (schema tNode))
    |>.insert tNodes (.type (schema tNodes))
    |>.insert syntaxId (syntaxObj (src n) n)
    |>.insert "number" (.value (number (v.output n)))
    |>.insert libId (syntaxObj lib 4)
    |>.insert "libNumber" (.value (number 4))
    |>.insert (sourceKey lib) (.source lib)
    |>.insert (sourceKey (src n)) (.source (src n))

private theorem neSource (s : SourceDecl) (k : String) (h : k.toList.take 2 ≠ ['s', 'o']) :
    k ≠ sourceKey s := by
  intro eq
  apply h
  rw [eq]
  simp [sourceKey, sourceId, String.toList_append, List.append_assoc]
  rfl

private def localRead (candidate : Bool) := if candidate then "read.new" else "read.old"
private def libRead (candidate : Bool) := if candidate then "lib.new" else "lib.old"
private abbrev Links := List String × List ObjId
private def normal (candidate : Bool) : Links := ([libRead candidate, "lib.write"], [])

private def reader (candidate : Bool) (read : SourceDecl → Option ValueDecl)
    (links : Links := normal candidate) : Graph.Binding :=
  ⟨"number", ⟨"byte", "read number", .data read, links.2⟩, links.1⟩

private def rows (candidate : Bool) (read : SourceDecl → Option ValueDecl := readNumber)
    (links : Links := normal candidate) : Graph.Rows := [
  ("file", ⟨tFile, ⟨"byte", "file schema", .schema (schema tFile), []⟩, []⟩),
  (libRead candidate, ⟨"libNumber", ⟨"lib", "read number", .data readNumber, []⟩, []⟩),
  ("lib.write", ⟨libId, ⟨"lib", "print token", .writer "byte" "v1", []⟩, []⟩),
  ("node", ⟨tNode, ⟨"byte", "node schema", .schema (schema tNode), []⟩, []⟩),
  ("nodes", ⟨tNodes, ⟨"byte", "list schema", .schema (schema tNodes), []⟩, []⟩),
  (localRead candidate, reader candidate read links),
  ("write", ⟨syntaxId, ⟨"byte", "print token", .writer "byte" "v1", []⟩, []⟩)]

private def table (n : UInt8) (imports : String) (candidate : Bool)
    (links : Links := normal candidate) (v : Interpretation := faithful) : Graph.Table :=
  ⟨⟨(Hash.snapshotId (snapshot n v)).hex, "fixture", imports, "pure", "byte", "fixture",
    "byte-v1", "kernel", "none"⟩, snapshot n v,
    (OMap.empty.insert "lib" lib).insert "byte" (src n), rows candidate v.read links⟩

private theorem original (path : String) (n : UInt8) :
    sourceObject "fixture" "100644" path (bytes n) = .source (source path n) := by
  have same : (bytes n).toList = [n] := by
    rw [ByteArray.toList, ByteArray.toList.loop, ite_eq_left (by change 0 < 1; decide),
      ByteArray.toList.loop, ite_eq_right (by change ¬ 1 < 1; decide)]
    rfl
  unfold sourceObject
  rw [same]
  rfl

private theorem checked (n : UInt8) (imports : String) (candidate : Bool) (links : Links)
    (v : Interpretation) (k : String)
    (b : Graph.Binding) (mem : (k, b) ∈ (table n imports candidate links v).rows) :
    Accurate (table n imports candidate links v).reference b.objectId b.subject := by
  have file : (table n imports candidate links v).reference.files.get? "byte" = some (src n) := by
    simp only [Graph.Table.reference, table, OMap.get?_eq_lookup, OMap.toList_insert,
      lookup_insertL_self]
  have imported : (table n imports candidate links v).reference.files.get? "lib" = some lib := by
    simp only [Graph.Table.reference, table, OMap.get?_eq_lookup, OMap.toList_insert]
    rw [lookup_insertL_ne _ (by decide), lookup_insertL_self]
  have live : (snapshot n v).get? (sourceKey (src n)) = some (.source (src n)) :=
    Snapshot.get?_insert_self ..
  have pinned : (snapshot n v).get? (sourceKey lib) = some (.source lib) := by
    have ne : sourceKey lib ≠ sourceKey (src n) := by
      intro h
      have last := congrArg (fun s => s.toList.reverse.head?) h
      simp only [sourceKey, sourceId, String.toList_append, List.reverse_append] at last
      have left : (toString lib.path).toList.reverse = ['b', 'i', 'l'] := by decide
      have right : (toString (src n).path).toList.reverse = ['e', 't', 'y', 'b'] := by
        change "byte".toList.reverse = _
        decide
      rw [left, right] at last
      exact (by decide : some 'b' ≠ some 'e') last
    rw [snapshot, Snapshot.get?_insert_ne _ _ ne, Snapshot.get?_insert_self]
  simp only [table, rows, List.mem_cons, List.not_mem_nil, or_false, Prod.mk.injEq] at mem
  rcases mem with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩
  all_goals
    first
    | refine' ⟨src n, _, file, rfl, original "byte" n, live, _, _⟩
    | refine' ⟨lib, _, imported, rfl, original "lib" 4, pinned, _, _⟩
    rotate_left
    · simp only [Graph.Table.reference, table, snapshot, reader]
      rw [Snapshot.get?_insert_ne _ _ (neSource (src n) _ (by decide)),
        Snapshot.get?_insert_ne _ _ (neSource lib _ (by decide))]
      repeat' first | exact Snapshot.get?_insert_self .. | rw [Snapshot.get?_insert_ne _ _ (by decide)]
  · exact rfl
  · exact ⟨number 4, rfl, rfl, rfl⟩
  · exact ⟨rfl, by decide, by decide, tree lib 4, ⟨head lib, tokenD 0 (bytes 4)⟩,
      rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩
  · exact rfl
  · exact rfl
  · exact ⟨number (v.output n), v.agrees n, rfl, rfl⟩
  · exact ⟨rfl, by decide, by decide, tree (src n) n, ⟨head (src n), tokenD 0 (bytes n)⟩,
      rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩

private def proofs (n : UInt8) (imports : String) (candidate : Bool)
    (links : Links := normal candidate) (v : Interpretation := faithful) :
    Proofs (table n imports candidate links v) :=
  (table n imports candidate links v).rows.attach.filterMap fun row => do
    let k := row.val.1
    let claim ← (table n imports candidate links v).inventory.lookup k
    let obj ← (snapshot n v).get? row.val.2.objectId
    let w : Graph.Witness (table n imports candidate links v) :=
      ⟨k, ⟨row.val.2, row.property⟩, checked n imports candidate links v k⟩
    return (k, ⟨(table n imports candidate links v).pins, claim, obj, w⟩)

private def old := table 7 "fixed" false
private def new := table 8 "fixed" true
private def plan : Approval := ⟨old.pins, [
  ⟨"number", some (.value (number 7)), some (.value (number 8))⟩,
  ⟨sourceKey (src 7), some (.source (src 7)), none⟩,
  ⟨syntaxId, some (syntaxObj (src 7) 7), some (syntaxObj (src 8) 8)⟩,
  ⟨sourceKey (src 8), none, some (.source (src 8))⟩],
  [(sourceKey (src 7), sourceKey (src 8))],
  [("lib.old", "lib.new"), ("read.old", "read.new")], 100⟩
private def crossed := [("lib.old", "read.new"), ("read.old", "lib.new")]
private def permit : SourceApproval := ⟨[lib], [(src 7, src 8)]⟩
private def before := proofs 7 "fixed" false
private def after := proofs 8 "fixed" true

-- Both readers use the same model, even under the deliberately crossed
-- relation. Owner and target object identity must independently rule it out.
private theorem modelsAt (a : Approval) (t : Graph.Table) (links : Links)
    (moves : a.roles = plan.roles ∨ a.roles = crossed)
    (ht : t.rows = rows true readNumber links) : SameModels a old t := by
  intro k b mem
  rw [ht]
  simp only [old, table, rows, List.mem_cons, List.not_mem_nil, or_false, Prod.mk.injEq] at mem
  rcases mem with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ |
    ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  all_goals rcases moves with h | h <;> rw [h] <;> exact ⟨_, rfl, rfl⟩

private theorem models (a : Approval) (imports : String)
    (moves : a.roles = plan.roles ∨ a.roles = crossed) (links : Links := normal true) :
    SameModels a old (table 8 imports true links) :=
  modelsAt a _ links moves rfl

private def replay (a : Approval) (p : SourceApproval) (same : a.roles = plan.roles := by rfl) :=
  checkSourcePairs a p old new (models a "fixed" (.inl same)) (derive a old new) before after

#guard replay plan permit

-- Change the candidate graph itself. Every row has fresh, valid evidence
-- and the submitted ledger exactly describes the changed graph. Neither
-- fact authorizes a change to the inherited reader's dependencies.
private def changedLinks (links : Links) : Bool :=
  let t := table 8 "fixed" true links
  let ps := proofs 8 "fixed" true links
  Graph.score t "byte" ps && Graph.score t "lib" ps &&
    !checkSourcePairs plan permit old t (models plan "fixed" (.inl rfl) links)
      (derive plan old t) before ps

#guard changedLinks (["lib.write"], [])
#guard changedLinks (["lib.write", "lib.new"], [])
#guard changedLinks (["lib.new", "node"], [])
-- These two replacements even leave the expanded inventory identical.
-- One makes a formerly explicit role link implicit through the writer's
-- object. The other hides a new object dependency behind a listed role.
private def implicitWriter : Links := (["lib.new"], [libId])
private def extraObject : Links := ((normal true).1, ["libNumber"])
#guard [implicitWriter, extraObject].all fun links =>
  decide ((table 8 "fixed" true links).inventory = new.inventory) && changedLinks links

#guard !check plan old new (derive plan old new) before after
#guard !replay {plan with objects := []} permit
#guard !replay {plan with changes := plan.changes.tail} permit
#guard !replay plan ⟨[], permit.edits⟩
#guard !replay plan ⟨[lib, lib], permit.edits⟩
#guard !replay plan ⟨[lib, source "extra" 4], permit.edits⟩
#guard !replay plan ⟨[source "lib" 5], permit.edits⟩
#guard !replay plan ⟨[lib, src 7], permit.edits⟩
#guard !replay plan ⟨[lib], [(src 8, src 7)]⟩
#guard !replay plan ⟨[lib], permit.edits ++ permit.edits⟩
#guard !replay plan ⟨[lib], [(src 7, {src 8 with gitBlob := (src 7).gitBlob})]⟩
#guard !replay plan ⟨[lib], [(src 7, {src 8 with bytes := [9]})]⟩
#guard !replay plan ⟨[lib], [({src 7 with bytes := [6]}, src 8)]⟩
private def wrongPlan := {plan with roles := crossed}
#guard !checkSourcePairs wrongPlan permit old new (models wrongPlan "fixed" (.inr rfl))
  (derive wrongPlan old new) before after
private def submit := checkSourcePairs plan permit old new (models plan "fixed" (.inl rfl))
  (derive plan old new)
#guard !submit (before.filter fun e => e.1 != "write") after
#guard !submit before (after.filter fun e => e.1 != "read.new")
#guard !submit before (after.filter fun e => e.1 != "lib.new")
#guard !submit (before ++ before.take 1) after
#guard !submit before (after ++ after.take 1)

-- Keep the exact derived ledger, every key, and each live proof payload.
-- Even an unchanged library writer belongs to the candidate context.
private def amend (key : String)
    (f : Certificate (Graph.Witness new) → Certificate (Graph.Witness new)) : Proofs new :=
  after.map fun (k, c) => (k, if k == key then f c else c)
#guard !submit before (amend "lib.write" fun c => {c with pins := old.pins})
#guard !submit before (amend "read.new" fun c =>
  {c with pins := {c.pins with checker := "other"}})
#guard !submit before (amend "read.new" fun c =>
  {c with pins := {c.pins with assumptions := "extra"}})
#guard !submit before (amend "read.new" fun c => {c with stored := .value (number 7)})
-- Both library proofs remain present. Removing one edge from the submitted
-- claim must fail even if every remaining edge has a current certificate.
#guard !submit before (amend "read.new" fun c =>
  {c with obligation := {c.obligation with deps := ["lib.write"]}})

-- Preserve the entire key list, claims, pins and stored values. Only the
-- witness at the local reader is taken from another valid role on this side.
private def substitute {t : Graph.Table} (ps : Proofs t) (k other : String) : Proofs t :=
  ps.map fun (id, c) => match ps.lookup other with
    | some alt => (id, if id == k then {c with payload := alt.payload} else c)
    | none => (id, c)
#guard !submit (substitute before "read.old" "lib.old") after
#guard !submit before (substitute after "read.new" "lib.new")
-- The candidate even has valid witnesses under the changed import pin.
#guard !checkSourcePairs plan permit old (table 8 "rebound" true) (models plan "rebound" (.inl rfl))
  (derive plan old (table 8 "rebound" true)) before (proofs 8 "rebound" true)

-- A constant reader agrees on the candidate and preserves all public
-- obligation fields. It cannot supply the kernel equality at the mapped key.
private def constantReader (_ : SourceDecl) := some (number 8)
private def substituted := {new with rows := rows true constantReader}
#guard substituted.inventory = new.inventory
private theorem substituted_model (a : Approval) (t : Graph.Table)
    (lookup : t.rows.lookup ((a.roles.lookup "read.old").getD "read.old") =
      some (reader true constantReader)) : ¬ SameModels a old t := by
  intro h
  obtain ⟨c, atKey, eq⟩ := h "read.old" (reader false readNumber)
    (by simp [old, table, rows, localRead, faithful])
  rw [lookup] at atKey
  cases Option.some.inj atKey
  have different := congrArg (fun r => match r with
    | Role.data read => read (src 7)
    | _ => none) eq
  exact (by decide : some (number 8) ≠ some (number 7)) different

example : ¬ SameModels plan old substituted := substituted_model plan substituted rfl

-- Ordinary edits keep both sources fixed and still recheck all seven
-- inherited roles, including the two approved key changes.
private def extraDef := SemObject.defn ⟨0, .bool, .lit (.bool true)⟩
private def extended := {faithful with base := Snapshot.empty.insert "added" extraDef}
private def ordinary := table 7 "fixed" true (normal true) extended
private def addition := {plan with objects := [], changes := [⟨"added", none, some extraDef⟩]}
private def ordinaryCheck :=
  checkWithModels addition old ordinary (modelsAt addition ordinary (normal true) (.inl rfl) rfl)
    (derive addition old ordinary) before
private def ordinaryProofs := proofs 7 "fixed" true (normal true) extended
#guard ordinaryCheck ordinaryProofs
#guard !ordinaryCheck (ordinaryProofs.filter fun e => e.1 != "read.new")

-- Same bytes, trust pins and role descriptions. Only the integer changes.
-- The replacement reader has genuine witnesses under its own semantics.
-- The lower-level replay succeeds, yet no proof can authorize the stronger call.
private def forced : Interpretation :=
  {read := constantReader, output := fun _ => 8, agrees := fun _ => rfl}
private def rebound := table 7 "fixed" true (normal true) forced
private def reboundProofs := proofs 7 "fixed" true (normal true) forced
private def valueOnly := {plan with objects := [], changes := plan.changes.take 1}
private def valueLedger := derive valueOnly old rebound
#guard rebound.inventory = ordinary.inventory
#guard check valueOnly old rebound valueLedger before reboundProofs
example : ¬ ∃ m : SameModels valueOnly old rebound,
    checkWithModels valueOnly old rebound m valueLedger before reboundProofs = true := by
  rintro ⟨m, _⟩
  exact substituted_model valueOnly rebound rfl m

end SourcePairControls

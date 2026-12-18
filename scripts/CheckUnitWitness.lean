import Noema.Ingest.UnitCensus
import Noema.Graph.SnapshotFacts

/-!
WG-7225. A one-digit grammar has one token and reads the digit as an integer.
The source and the expected obligations are fixed separately from the graph.
The witnesses are proofs at the actual snapshot. The report checks below are
pointwise evaluations, with no claim about an external enumerator.
-/

open Noema Noema.Ingest Noema.Layer1 Noema.Ingest.FormalCoverage
open Noema.Ingest.FormalCoverage.Census

namespace UnitWitness

private def bytes : ByteArray := ⟨#[55]⟩
private def src := sourceOf "fixture" ⟨"digit", "100644", blobIdOf bytes, [55]⟩
private def provenance := sourceId src.repo src.mode src.gitBlob src.path
private def syntaxId := fileId "fixture" "digit"
private def head : FileHead := ⟨"digit", "v1", 1, 1, 0, 1, provenance, "digit"⟩
private def root := tokenD 0 ⟨#[48 + 7]⟩
private def tree := fileD head root
private def syntaxObj : SemObject := .value ⟨.adt tFile [], tree⟩
private def digit (n : Nat) : ValueDecl := ⟨.int, natD n⟩

private def readDigit (s : SourceDecl) : Option ValueDecl := do
  let [b] := s.bytes | none
  guard (48 ≤ b.toNat ∧ b.toNat ≤ 57)
  return digit (b.toNat - 48)

private def schema? (k : String) : Option TypeDecl := do
  let .type d ← typeObjects.lookup k | none
  return d

private def schema (k : String) (h : (schema? k).isSome := by decide) : TypeDecl :=
  (schema? k).get h

private def snapshot : Snapshot :=
  Snapshot.empty
    |>.insert tFile (.type (schema tFile))
    |>.insert tNode (.type (schema tNode))
    |>.insert tNodes (.type (schema tNodes))
    |>.insert syntaxId syntaxObj
    |>.insert "number" (.value (digit 7))
    |>.insert provenance (.source src)

-- Avoid reducing Git's hash inside a key comparison.
private theorem neProvenance (k : String) (h : k.toList.take 2 ≠ ['s', 'o']) :
    k ≠ provenance := by
  intro eq
  apply h
  rw [eq]
  simp [provenance, sourceId, String.toList_append, List.append_assoc]
  rfl

private def pins : Pins :=
  ⟨(Hash.snapshotId snapshot).hex, "fixture", "none", "pure", "digit", "fixture",
    "digit-v1", "kernel", "none"⟩

-- The expected census spells out both the explicit and inferred edges.
private def key (role : String) (n := 0) : String :=
  "4:test5:digit" ++ toString role.utf8ByteSize ++ ":" ++ role ++ toString n

private def scope : Scope := ⟨"test", pins, [
  ⟨"digit", "file", 0, ⟨"digit", .source, "file schema", tFile, [key "node"]⟩⟩,
  ⟨"digit", "node", 0, ⟨"digit", .source, "node schema", tNode, [key "nodes"]⟩⟩,
  ⟨"digit", "read", 0, ⟨"digit", .semantics, "read digit", "number", []⟩⟩,
  ⟨"digit", "read", 1, ⟨"digit", .semantics, "read digit", "number", []⟩⟩,
  ⟨"digit", "nodes", 0, ⟨"digit", .source, "list schema", tNodes, [key "node", key "nodes"]⟩⟩,
  ⟨"digit", "write", 0, ⟨"digit", .reconstruction, "print digit", syntaxId, [key "file"]⟩⟩,
  ⟨"digit", "number", 0, ⟨"digit", .semantics, "decimal value", "number",
    [key "read", key "read" 1]⟩⟩]⟩

private def rows : Graph.Rows := [
  (key "file", ⟨tFile, ⟨"digit", "file schema", .schema (schema tFile), []⟩, []⟩),
  (key "node", ⟨tNode, ⟨"digit", "node schema", .schema (schema tNode), []⟩, []⟩),
  (key "read", ⟨"number", ⟨"digit", "read digit", .data readDigit, []⟩, []⟩),
  (key "read" 1, ⟨"number", ⟨"digit", "read digit", .data readDigit, []⟩, []⟩),
  (key "nodes", ⟨tNodes, ⟨"digit", "list schema", .schema (schema tNodes), []⟩, []⟩),
  (key "write", ⟨syntaxId, ⟨"digit", "print digit", .writer "digit" "v1", []⟩, []⟩),
  (key "number", ⟨"number", ⟨"digit", "decimal value", .data readDigit, []⟩,
    [key "read", key "read" 1]⟩)]

private def table : Graph.Table :=
  ⟨pins, snapshot, OMap.empty.insert "digit" src, rows⟩

private theorem checked (k : String) (b : Graph.Binding) (mem : (k, b) ∈ table.rows) :
    Accurate table.reference b.objectId b.subject := by
  have file : table.reference.files.get? "digit" = some src := by
    change (OMap.empty.insert "digit" src).get? "digit" = _
    rw [OMap.get?_eq_lookup, OMap.toList_insert, lookup_insertL_self]
  have original : sourceObject src.repo src.mode src.path ⟨src.bytes.toArray⟩ = .source src := by
    change sourceObject "fixture" "100644" "digit" bytes = _
    have same : bytes.toList = [55] := by
      rw [ByteArray.toList, ByteArray.toList.loop, ite_eq_left (by decide),
        ByteArray.toList.loop, ite_eq_right (by decide)]
      rfl
    unfold sourceObject
    rw [same]
    rfl
  have live : snapshot.get? provenance = some (.source src) := Snapshot.get?_insert_self ..
  simp only [table, rows, List.mem_cons, List.not_mem_nil, or_false, Prod.mk.injEq] at mem
  rcases mem with ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩ | ⟨_, rfl⟩
  all_goals
    refine' ⟨src, _, file, rfl, original, live, _, _⟩
    rotate_left
    · simp only [Graph.Table.reference, table, snapshot]
      rw [Snapshot.get?_insert_ne _ _ (neProvenance _ (by decide))]
      repeat' first | exact Snapshot.get?_insert_self .. | rw [Snapshot.get?_insert_ne _ _ (by decide)]
  · exact rfl
  · exact rfl
  · exact ⟨digit 7, rfl, rfl, rfl⟩
  · exact ⟨digit 7, rfl, rfl, rfl⟩
  · exact rfl
  · exact ⟨rfl, by decide, by decide, tree, ⟨head, root⟩,
      rfl, rfl, rfl, rfl, rfl, rfl, rfl, rfl⟩
  · exact ⟨digit 7, rfl, rfl, rfl⟩

private def certificates : Certificates (Graph.Witness table) :=
  table.rows.attach.filterMap fun row => do
    let k := row.val.1
    let claim ← scope.inventory.lookup k
    let obj ← snapshot.get? row.val.2.objectId
    let witness : Graph.Witness table := ⟨k, ⟨row.val.2, row.property⟩, checked k⟩
    return (k, ⟨pins, claim, obj, witness⟩)

private def report (cs : Certificates (Graph.Witness table)) :=
  summarize [scope] [⟨"test", table, cs⟩]

private def expected (covered : List String) : Option Census.Report :=
  some ⟨[⟨"test", ["digit"], covered⟩], ["digit"], ["digit"]⟩

#guard report certificates = expected ["digit"]
-- The two reads share a live object and a statement, yet each key needs a proof.
-- Removing any schema in the cycle must also lose the unit.
#guard certificates.all fun e =>
  decide (report (certificates.filter fun c => c.1 != e.1) = expected [])

-- Keep the pins, obligation and proof intact while substituting stored data.
#guard report (certificates.map fun (k, c) =>
  (k, if k == key "read" 1 then {c with stored := .value (digit 8)} else c)) = expected []

-- A valid proof for the other occurrence cannot be replayed here.
#guard (do
  let first ← certificates.lookup (key "read")
  report (certificates.map fun (k, c) =>
    (k, if k == key "read" 1 then {c with payload := first.payload} else c))) = expected []

end UnitWitness

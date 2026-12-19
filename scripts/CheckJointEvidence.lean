import Noema.Ingest.JointEvidence
import Noema.Graph.SnapshotFacts

/-!
WG-7226. Two schemas refer to each other. The first also references C,
with two distinct roles, names D as a subject dependency, and explicitly
requires the E role. Only the four outside witnesses may be supplied.
-/
open Noema Noema.Ingest Noema.Layer1 Noema.Ingest.FormalCoverage
open Noema.Ingest.FormalCoverage.Graph.Joint

namespace CheckJointEvidence

private def bytes : ByteArray := ⟨#[]⟩
private def src := sourceOf "fixture" ⟨"types", "100644", blobIdOf bytes, []⟩
private def provenance := sourceId src.repo src.mode src.gitBlob src.path
private def a : TypeDecl := ⟨0, [⟨"A", [.adt "B" [], .adt "C" []]⟩]⟩
private def b : TypeDecl := ⟨0, [⟨"B", [.adt "A" []]⟩]⟩
private def leaf : TypeDecl := ⟨0, []⟩

private def snapshot : Snapshot :=
  Snapshot.empty
    |>.insert "A" (.type a)
    |>.insert "B" (.type b)
    |>.insert "C" (.type leaf)
    |>.insert "D" (.type leaf)
    |>.insert "E" (.type leaf)
    |>.insert provenance (.source src)

private def pins : Pins :=
  ⟨(Hash.snapshotId snapshot).hex, "fixture", "none", "pure", "types", "fixture",
    "schema", "kernel", "none"⟩

private def rows : Graph.Rows := [
  ("a", ⟨"A", ⟨"types", "first", .schema a, ["D"]⟩, ["e"]⟩),
  ("b", ⟨"B", ⟨"types", "second", .schema b, []⟩, []⟩),
  ("c1", ⟨"C", ⟨"types", "first role", .schema leaf, []⟩, []⟩),
  ("c2", ⟨"C", ⟨"types", "second role", .schema leaf, []⟩, []⟩),
  ("d", ⟨"D", ⟨"types", "subject", .schema leaf, []⟩, []⟩),
  ("e", ⟨"E", ⟨"types", "explicit", .schema leaf, []⟩, []⟩)]

private def table : Graph.Table := ⟨pins, snapshot, OMap.empty.insert "types" src, rows⟩
private def members := ["a", "b"]
private def outside := ["c1", "c2", "d", "e"]

-- Compare the prefix without normalizing the Git hash.
private theorem neProvenance (k : String) (h : k.toList.take 2 ≠ ['s', 'o']) :
    k ≠ provenance := by
  intro eq
  apply h
  rw [eq]
  simp [provenance, sourceId, String.toList_append, List.append_assoc]
  rfl

private theorem checkedOutside (k : String) (hk : k ∈ outside)
    (r : Graph.Binding) (row : (k, r) ∈ table.rows) :
    Accurate table.reference r.objectId r.subject := by
  have file : table.reference.files.get? "types" = some src := by
    change (OMap.empty.insert "types" src).get? "types" = _
    rw [OMap.get?_eq_lookup, OMap.toList_insert, lookup_insertL_self]
  have original : sourceObject src.repo src.mode src.path ⟨src.bytes.toArray⟩ = .source src := by
    change sourceObject "fixture" "100644" "types" bytes = _
    unfold sourceObject
    rw [show bytes.toList = [] from by rw [ByteArray.toList, ByteArray.toList.loop,
      ite_eq_right (by decide), List.reverse_nil]]
    rfl
  have live : snapshot.get? provenance = some (.source src) := Snapshot.get?_insert_self ..
  simp only [table, rows, List.mem_cons, List.not_mem_nil, or_false, Prod.mk.injEq] at row
  rcases row with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · exact absurd hk (by decide)
  · exact absurd hk (by decide)
  all_goals
    refine ⟨src, .type leaf, file, rfl, original, live, ?_, rfl⟩
    simp only [Graph.Table.reference, table, snapshot]
    rw [Snapshot.get?_insert_ne _ _ (neProvenance _ (by decide))]
    repeat' first | exact Snapshot.get?_insert_self .. | rw [Snapshot.get?_insert_ne _ _ (by decide)]

private def ground : List (Graph.Witness table) :=
  outside.attach.map fun (k : {k // k ∈ outside}) =>
    have present : ∃ r, (k.val, r) ∈ table.rows := by
      have hk : k.val ∈ table.rows.map Prod.fst := by
        have sub : ∀ x ∈ outside, x ∈ rows.map Prod.fst := by decide
        exact sub _ k.property
      obtain ⟨⟨key, r⟩, row, eq⟩ := List.mem_map.mp hk
      exact ⟨r, (show key = k.val from eq) ▸ row⟩
    ⟨k.val, present, checkedOutside k.val k.property⟩

-- Obtain the common source and its provenance from the external E role.
-- Both live members must still be proved against their separate declarations.
private theorem joint : Simultaneous table members := by
  intro inputs k member r row
  have required : External table members "e" :=
    ⟨by decide, ("a", ⟨"A", ⟨"types", "first", .schema a, ["D"]⟩, ["e"]⟩),
      .head _, by decide, .inl (.head _)⟩
  obtain ⟨w, eq⟩ := inputs "e" required
  have premise := w.checked
  rw [eq] at premise
  obtain ⟨s, _, file, path, original, live, _, _⟩ :=
    premise ⟨"E", ⟨"types", "explicit", .schema leaf, []⟩, []⟩ (by simp [table, rows])
  simp only [table, rows, List.mem_cons, List.not_mem_nil, or_false, Prod.mk.injEq] at row
  rcases row with ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩ | ⟨rfl, rfl⟩
  · refine ⟨s, .type a, file, path, original, live, ?_, rfl⟩
    simp only [Graph.Table.reference, table, snapshot]
    rw [Snapshot.get?_insert_ne _ _ (neProvenance _ (by decide))]
    repeat' first | exact Snapshot.get?_insert_self .. | rw [Snapshot.get?_insert_ne _ _ (by decide)]
  · refine ⟨s, .type b, file, path, original, live, ?_, rfl⟩
    simp only [Graph.Table.reference, table, snapshot]
    rw [Snapshot.get?_insert_ne _ _ (neProvenance _ (by decide))]
    repeat' first | exact Snapshot.get?_insert_self .. | rw [Snapshot.get?_insert_ne _ _ (by decide)]
  all_goals exact absurd member (by decide)

private def project (ws : List (Graph.Witness table)) :=
  (derive table members ws joint).map (List.map Graph.Witness.key)

#guard project ground = some members
#guard project ground.reverse = some members
#guard ground.all fun w => (project (ground.filter fun v => v.key != w.key)).isNone
#guard (project (ground ++ ground)).isNone
#guard (derive table members ground joint).any fun ws => (project (ws ++ ground)).isNone
#guard !(decide (Valid table ["a"] outside))
#guard !(decide (Valid table ["a", "a", "b"] outside))
#guard !(decide (Valid table ["a", "b", "unknown"] outside))
#guard !(decide (Valid table [] []))

-- Removing both C roles must not make the live reference to C disappear.
private def unbound : Graph.Table := {table with rows := rows.filter fun e => e.2.objectId != "C"}
#guard !(decide (Valid unbound members ["d", "e"]))

-- A closed cycle can pass the structural check with no premises.
-- Even so, two unsupported roles cannot prove one another.
private def cycle : Graph.Table := {table with
  snapshot := Snapshot.empty.insert "P" (.type leaf)
  rows := [
    ("x", ⟨"P", ⟨"types", "left", .unsupported, []⟩, ["y"]⟩),
    ("y", ⟨"P", ⟨"types", "right", .unsupported, []⟩, ["x"]⟩)]}

#guard decide (Valid cycle ["x", "y"] [])

example : ¬ Simultaneous cycle ["x", "y"] := by
  intro proof
  have empty : Valid cycle ["x", "y"] [] := by decide
  have noInputs : ∀ d, External cycle ["x", "y"] d → ∃ w : Graph.Witness cycle, w.key = d :=
    fun d ext => False.elim (List.not_mem_nil ((boundary_exact empty d).mpr ext))
  obtain ⟨_, _, _, _, _, _, _, impossible⟩ :=
    proof noInputs "x" (.head _) ⟨"P", ⟨"types", "left", .unsupported, []⟩, ["y"]⟩ (.head _)
  exact impossible

#print axioms Noema.Ingest.FormalCoverage.Graph.Joint.boundary_exact
#print axioms Noema.Ingest.FormalCoverage.Graph.Joint.derive_exact
#print axioms ground
#print axioms joint

end CheckJointEvidence

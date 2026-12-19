import Noema.Core.Arr
import Noema.Ingest.IR
import Noema.Graph.SnapshotFacts

/-! Preserve every lowered declaration through linking and snapshot construction.
The declaration ids must be distinct from each other. Helpers are inserted first,
so even a helper with a colliding id cannot mask a declaration. -/
namespace Noema.Ingest

private theorem entries_fold (xs : List (ObjId × SemObject)) :
    xs.foldl (fun acc e => Snapshot.insertSorted e.1 e.2 acc) [] =
      (Snapshot.ofList xs).entries := by
  exact List.foldl_hom (fun m : DepMap SemObject SemObject.deps => m.toList)
    (l := xs) (init := DepMap.empty) (g₁ := fun m e => m.insert e.1 e.2)
    (g₂ := fun acc e => Snapshot.insertSorted e.1 e.2 acc)
    (fun m e => (DepMap.toList_insert m e.1 e.2).symm)

private theorem lookup_fold_other {id : ObjId} {xs : List (ObjId × SemObject)}
    (absent : id ∉ xs.map Prod.fst) (acc : List (ObjId × SemObject)) :
    (xs.foldl (fun ys e => Snapshot.insertSorted e.1 e.2 ys) acc).lookup id =
      acc.lookup id := by
  induction xs generalizing acc with
  | nil => rfl
  | cons e xs ih =>
    simp only [List.map_cons, List.mem_cons, not_or] at absent
    rw [List.foldl_cons, ih absent.2, lookup_insertSorted_ne _ absent.1]

private theorem lookup_fold_mem {xs : List (ObjId × SemObject)}
    (distinct : (xs.map Prod.fst).Nodup) {id : ObjId} {o : SemObject}
    (mem : (id, o) ∈ xs) (acc : List (ObjId × SemObject)) :
    (xs.foldl (fun ys e => Snapshot.insertSorted e.1 e.2 ys) acc).lookup id =
      some o := by
  induction xs generalizing acc with
  | nil => cases mem
  | cons e xs ih =>
    rw [List.map_cons, List.nodup_cons] at distinct
    rw [List.foldl_cons]
    rcases List.mem_cons.mp mem with rfl | tail
    · rw [lookup_fold_other distinct.1, lookup_insertSorted_self]
    · exact ih distinct.2 tail _

/-- A snapshot built directly from distinct objects resolves each one, in any order. -/
theorem get?_of_objects {objects : List (ObjId × SemObject)}
    (distinct : (objects.map Prod.fst).Nodup) {id : ObjId} {o : SemObject}
    (mem : (id, o) ∈ objects) : (Snapshot.ofList objects).get? id = some o := by
  rw [Snapshot.get?_eq_lookup, ← entries_fold]
  exact lookup_fold_mem distinct mem []

private theorem translated_rows {pre : String} {sg : Sig} {ds : List IngestDecl}
    {objects : List (ObjId × SemObject)}
    (lowered : Forall2 (fun (d : IngestDecl) o => d.toObject pre sg = .ok o) ds objects) :
    let rs := ds.map fun d => (d.name, d.toObject pre sg)
    (rs.filterMap fun row => match row.2 with
      | .error m => some ({ decl := row.1, msg := m } : Diag)
      | .ok _ => none) = [] ∧
    (rs.filterMap fun (_, r) => r.toOption) = objects := by
  induction lowered with
  | nil => exact ⟨rfl, rfl⟩
  | cons h _ ih =>
    simp only [List.map_cons, h, List.filterMap_cons, Except.toOption]
    exact ⟨ih.1, congrArg _ ih.2⟩

/-- The sorted translator output is precisely the listing of the linked rows.
This identity avoids evaluating an entire balanced snapshot in a certificate. -/
theorem translate_entries {pre : String} {ds : List IngestDecl}
    {objects : List (ObjId × SemObject)}
    (lowered : Forall2 (fun (d : IngestDecl) o => d.toObject pre (Sig.ofDecls ds) = .ok o) ds objects) :
    translate pre ds = .ok (Snapshot.ofList (StrBytes.link objects ++ objects)).entries := by
  obtain ⟨noErrors, results⟩ := translated_rows lowered
  unfold translate
  simp only [results]
  refine (ite_eq_left ?_).trans (congrArg Except.ok (entries_fold _))
  exact congrArg List.isEmpty noErrors

/-- Successful lowering against the whole program signature gives a single
linked snapshot containing every declaration at its original id. -/
theorem translate_program {pre : String} {ds : List IngestDecl}
    {objects : List (ObjId × SemObject)}
    (lowered : Forall2 (fun (d : IngestDecl) o => d.toObject pre (Sig.ofDecls ds) = .ok o) ds objects)
    (distinct : (objects.map Prod.fst).Nodup) :
    ∃ entries, translate pre ds = .ok entries ∧
      ∀ {id o}, (id, o) ∈ objects → (Snapshot.ofList entries).get? id = some o := by
  refine ⟨(Snapshot.ofList (StrBytes.link objects ++ objects)).entries, ?_, ?_⟩
  · exact translate_entries lowered
  · intro id o mem
    rw [Snapshot.ofList_entries_self, Snapshot.get?_eq_lookup, ← entries_fold, List.foldl_append]
    exact lookup_fold_mem distinct mem _

end Noema.Ingest

import Noema.Ingest.IR
import Noema.Ingest.NatFunction
import Noema.Graph.SnapshotFacts

/-! The linker prepends any required runtime declarations. The translated
declaration is inserted last, so its identity still resolves to the actual
object produced by lowering, regardless of which helpers were linked. -/
namespace Noema.Ingest

private theorem sorted_fold (xs : List (ObjId × SemObject)) :
    ∀ acc : List (ObjId × SemObject), (acc.map Prod.fst).Pairwise (· < ·) →
      ((xs.foldl (fun ys e => Snapshot.insertSorted e.1 e.2 ys) acc).map Prod.fst).Pairwise (· < ·) := by
  induction xs with
  | nil => exact fun _ h => h
  | cons x xs ih => exact fun _ h => ih _ (insertSorted_wf h)

/-- A successful one-declaration lowering is preserved through the real linker,
ordering, and snapshot lookup. No assumptions about the linked helpers. -/
theorem translate_singleton {pre : String} {src : IngestDecl} {id : ObjId} {o : SemObject}
    (h : src.toObject pre (Sig.ofDecls [src]) = .ok (id, o)) :
    ∃ entries, translate pre [src] = .ok entries ∧ (Snapshot.ofList entries).get? id = some o := by
  let helpers := StrBytes.link [(id, o)]
  let before := helpers.foldl (fun ys e => Snapshot.insertSorted e.1 e.2 ys) []
  refine ⟨Snapshot.insertSorted id o before, ?_, ?_⟩
  · unfold translate
    simp only [List.map, h]
    change Except.ok ((helpers ++ [(id, o)]).foldl
      (fun ys e => Snapshot.insertSorted e.1 e.2 ys) []) = _
    rw [List.foldl_append]
    rfl
  · have hs := insertSorted_wf (id := id) (o := o) (sorted_fold helpers [] (by simp))
    rw [Snapshot.get?_eq_lookup, Snapshot.ofList_entries hs]
    exact lookup_insertSorted_self id o before

/-- End-to-end correctness for unary functions in the natural arithmetic
fragment. Neither translation success nor a particular compiled shape is
assumed. The same linked snapshot handles every argument, including inputs
on which subtraction saturates or a divisor vanishes. -/
theorem translate_nat_unary (pre name x : String) (term : IngestTerm) (f : Nat → Nat)
    (h : ∀ n, NatMeaning (fun y => if y = x then some n else none) term (f n)) :
    ∃ entries,
      translate pre [.func name [] [(x, .nat)] .nat term] = .ok entries ∧
      ∀ n, ∃ fuel, (run (Snapshot.ofList entries).toProgram fuel
        (callConfig (objId pre name) [natValue n])).1 = .value (natValue (f n)) := by
  let src := IngestDecl.func name [] [(x, .nat)] .nat term
  obtain ⟨d, hd, correct⟩ := nat_unary_translation pre name x (Sig.ofDecls [src]) term f h
  obtain ⟨entries, translated, found⟩ := translate_singleton (src := src) hd
  refine ⟨entries, translated, correct _ ?_⟩
  simp only [Snapshot.toProgram, found]

/-- The corresponding result for curried binary arithmetic functions. -/
theorem translate_nat_binary (pre name x y : String) (term : IngestTerm) (f : Nat → Nat → Nat)
    (hx : x ≠ "$self")
    (h : ∀ n m, NatMeaning (fun z => if z = y then some m else if z = x then some n else none)
      term (f n m)) :
    ∃ entries,
      translate pre [.func name [] [(x, .nat), (y, .nat)] .nat term] = .ok entries ∧
      ∀ n m, ∃ fuel, (run (Snapshot.ofList entries).toProgram fuel
        (callConfig (objId pre name) [natValue n, natValue m])).1 = .value (natValue (f n m)) := by
  let src := IngestDecl.func name [] [(x, .nat), (y, .nat)] .nat term
  obtain ⟨d, hd, correct⟩ := nat_binary_translation pre name x y (Sig.ofDecls [src]) term f hx h
  obtain ⟨entries, translated, found⟩ := translate_singleton (src := src) hd
  refine ⟨entries, translated, correct _ ?_⟩
  simp only [Snapshot.toProgram, found]

end Noema.Ingest

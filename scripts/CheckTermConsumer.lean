import CheckTermTraversal
import Noema.Graph.Deps

/-! WG-7203. A caller can distinguish lists containing exactly the same
names if their order changes. Use the original closure operation as the
observer. This is a source-side consumer, not a translation of closeAux. -/
namespace TermTraversal
open Noema Noema.Ingest
open Traversal (out)

-- The actual extracted set remains closed under dependencies when
-- embedded in a larger snapshot with the same entries at these keys.
set_option maxHeartbeats 1200000 in
theorem closed : Closed snapshot (entries.map Prod.fst) :=
  isClosedB_sound (by decide +kernel)

theorem closed_in_store (s : Snapshot)
    (live : ∀ row ∈ entries, s.get? row.1 = some row.2) :
    Closed s (entries.map Prod.fst) := by
  intro k hk dep h
  apply closed k hk
  obtain ⟨row, present, rfl⟩ := List.mem_map.mp hk
  have found : snapshot.get? row.1 = some row.2 := by
    rw [Snapshot.get?_eq_lookup]
    have listing : snapshot.entries = entries := rfl
    exact (lookup_eq_some_iff_mem snapshot.wf).2 (by rw [listing]; exact present)
  rw [Snapshot.depsOf, live _ present] at h
  rw [Snapshot.depsOf, found]
  exact h

private theorem keeps_prior (self : String → Bool) (fuel : Nat)
    (ds : List IngestDecl) (us : List Unsupported) :
    ∃ tail, (closeAux self fuel ds us).2 = us ++ tail := by
  induction fuel generalizing ds us with
  | zero => exact ⟨[], (List.append_nil _).symm⟩
  | succ fuel ih =>
    rw [closeAux]
    dsimp only
    split
    · exact ⟨[], (List.append_nil _).symm⟩
    · generalize h : closeAux self fuel _ _ = z
      obtain ⟨tail, eq⟩ := ih _ _
      rw [h] at eq
      exact ⟨_, eq.trans (List.append_assoc _ _ _)⟩

/-- For an arbitrary function at the front of a batch, if the caller finds
a missing reference using the observed ordered result, its exact diagnostic
is the first new one even when later passes discover additional failures. -/
theorem first_missing (s : Snapshot) (live : ∀ row ∈ entries, s.get? row.1 = some row.2)
    (name : String) (params : List String) (args : List (String × IngestTy)) (result : IngestTy)
    (b : IngestTerm) (ds : List IngestDecl) (us : List Unsupported) (self : String → Bool)
    (fuel gas : Nat) (xs : List String) (r : String)
    (ran : (run s.toProgram gas (callConfig (target (.term b)) [arg (.term b)])).1 =
      .value (out xs))
    (found : (IngestTy.refsList (args.map (·.2)) ++ result.refs ++ xs).find?
      (fun k => !((name :: ds.map (·.name)).contains k) && !self k) = some r) :
    ∃ tail, (closeAux self (fuel + 1) (.func name params args result b :: ds) us).2 =
      us ++ ({ name, head := r, reason := s!"refers to unsupported or missing declaration {r}" } :: tail) := by
  have eq : xs = b.refs := Traversal.uniqueOutput ((inLargerStore s live (.term b)).2 gas _ ran)
  subst xs
  have hn : (IngestDecl.func name params args result b).name = name := rfl
  rw [closeAux]
  simp only [List.map_cons, hn, List.filterMap_cons, IngestDecl.refs, found,
    List.isEmpty_cons, Bool.false_eq_true, ite_false]
  generalize h : closeAux self fuel _ _ = z
  obtain ⟨tail, more⟩ := keeps_prior self fuel _ _
  rw [h] at more
  rw [more, List.append_assoc]
  exact ⟨_, rfl⟩

-- Replace only term-body traversal. Parameter and result references are
-- prepended in exactly the order of the source declaration consumer.
def withBodies (observe : IngestTerm → List String) : IngestDecl → List String
  | .func _ _ ps r b => IngestTy.refsList (ps.map (·.2)) ++ r.refs ++ observe b
  | .type _ _ cs => cs.flatMap fun c => IngestTy.refsList c.fields

def missing (observe : IngestTerm → List String) (self : String → Bool)
    (ds : List IngestDecl) : List (String × String) :=
  ds.filterMap fun d =>
    match (withBodies observe d).find? (fun r => !(ds.map (·.name)).contains r && !self r) with
    | some r => some (d.name, r)
    | none => none

/-- Any total reader of successful encoded calls yields the exact first
diagnostics in batch order. A clean pass stops with no extra diagnostics. -/
theorem first_pass (s : Snapshot) (live : ∀ row ∈ entries, s.get? row.1 = some row.2)
    (observe : IngestTerm → List String)
    (ran : ∀ b, ∃ gas, (run s.toProgram gas
      (callConfig (target (.term b)) [arg (.term b)])).1 = .value (out (observe b)))
    (self : String → Bool) (fuel : Nat) (ds : List IngestDecl) (us : List Unsupported) :
    let bad := missing observe self ds
    ∃ tail, (closeAux self (fuel + 1) ds us).2 =
        us ++ (bad.map fun (n, r) =>
          { name := n, head := r, reason := s!"refers to unsupported or missing declaration {r}" }) ++ tail ∧
        (bad = [] → tail = []) := by
  have same : withBodies observe = IngestDecl.refs := by
    funext d
    cases d with
    | type => rfl
    | func _ _ _ _ b =>
      obtain ⟨gas, runEq⟩ := ran b
      have eq : observe b = b.refs :=
        Traversal.uniqueOutput ((inLargerStore s live (.term b)).2 gas _ runEq)
      simp only [withBodies, IngestDecl.refs, eq]
  dsimp only [missing]
  rw [same, closeAux]
  dsimp only
  split
  · rename_i clean
    have h := List.isEmpty_iff.mp clean
    exact ⟨[], by erw [h]; simp, fun _ => rfl⟩
  · rename_i dirty
    generalize h : closeAux self fuel _ _ = z
    obtain ⟨tail, more⟩ := keeps_prior self fuel _ _
    rw [h] at more
    exact ⟨tail, more, fun eq => False.elim (dirty (List.isEmpty_iff.mpr eq))⟩

#print axioms closed_in_store
#print axioms first_pass
#print axioms first_missing
end TermTraversal

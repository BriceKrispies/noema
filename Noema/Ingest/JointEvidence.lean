import Noema.Ingest.ObligationGraph

/-!
# Joint evidence for a verifier-chosen group (WG-7226)

The verifier fixes both the table and the nonempty group of obligation keys.
A single theorem must prove every member from actual witnesses at the direct
external boundary. Internal edges give no hypotheses. In particular an
implication from the members back to themselves cannot discharge a cycle.

This rule constructs ordinary Graph.Witness payloads. File roots, pins,
transitive closure and replay are still checked by Graph.score.
-/
namespace Noema.Ingest.FormalCoverage.Graph.Joint

/-- Both sources of object edges matter even if an explicit edge already
mentions one of the roles on an object. -/
def objects (t : Table) (b : Binding) : List ObjId :=
  b.subject.deps ++ ((t.snapshot.get? b.objectId).map SemObject.deps).getD []

/-- Direct external premises range over obligation keys. Two roles on a
single live object are two distinct premises. -/
def External (t : Table) (members : List String) (d : String) : Prop :=
  d ∉ members ∧ ∃ e ∈ t.rows, e.1 ∈ members ∧
    (d ∈ e.2.edges ∨ ∃ r ∈ t.rows, r.1 = d ∧ r.2.objectId ∈ objects t e.2)

instance (t members d) : Decidable (External t members d) := by
  unfold External
  infer_instance

private def bound (t : Table) (members supplied : List String) (e : String × Binding) : Prop :=
  e.1 ∈ members →
    (t.snapshot.get? e.2.objectId).isSome = true ∧
    (∀ d ∈ e.2.edges, d ∈ members ∨ d ∈ supplied) ∧
    (∀ obj ∈ objects t e.2, (∃ r ∈ t.rows, r.2.objectId = obj) ∧
      ∀ r ∈ t.rows, r.2.objectId = obj → r.1 ∈ members ∨ r.1 ∈ supplied)

private instance (t members supplied e) : Decidable (bound t members supplied e) := by
  unfold bound
  infer_instance

/-- Besides checking both directions of the boundary, require that each
referenced object has a role. Quantifying over its roles alone would let
an unrepresented live reference disappear. -/
def Valid (t : Table) (members supplied : List String) : Prop :=
  members ≠ [] ∧ members.Nodup ∧ (t.rows.map Prod.fst).Nodup ∧
  (∀ k ∈ members, k ∈ t.rows.map Prod.fst) ∧
  (∀ e ∈ t.rows, bound t members supplied e) ∧
  supplied.Nodup ∧ ∀ d ∈ supplied, d ∈ t.rows.map Prod.fst ∧ External t members d

instance (t members supplied) : Decidable (Valid t members supplied) := by
  unfold Valid
  infer_instance

theorem boundary_exact {t : Table} {members supplied : List String}
    (h : Valid t members supplied) (d : String) :
    d ∈ supplied ↔ External t members d := by
  obtain ⟨_, _, _, _, edges, _, only⟩ := h
  refine ⟨fun mem => (only d mem).2, ?_⟩
  rintro ⟨outside, e, row, member, direct | ⟨r, target, rfl, obj⟩⟩
  · exact ((edges e row member).2.1 d direct).resolve_left outside
  · exact (((edges e row member).2.2 _ obj).2 r target rfl).resolve_left outside

/-- The only semantic input is an already proved payload at each external
key in the very same table. The conclusion is the scorer's exact relation. -/
def Simultaneous (t : Table) (members : List String) : Prop :=
  (∀ d, External t members d → ∃ w : Witness t, w.key = d) →
  ∀ k ∈ members, ∀ b, (k, b) ∈ t.rows → Accurate t.reference b.objectId b.subject

/-- The group is an index of the theorem. There is no second list of
members for the proof producer to truncate, augment or substitute. -/
def derive (t : Table) (members : List String) (ground : List (Witness t))
    (joint : Simultaneous t members) : Option (List (Witness t)) :=
  if h : Valid t members (ground.map Witness.key) then
    have inputs : ∀ d, External t members d → ∃ w : Witness t, w.key = d := by
      intro d ext
      obtain ⟨w, _, eq⟩ := List.mem_map.mp ((boundary_exact h d).mpr ext)
      exact ⟨w, eq⟩
    some (members.attach.map fun (k : {k // k ∈ members}) =>
      have present : ∃ b, (k.val, b) ∈ t.rows := by
        obtain ⟨⟨key, b⟩, row, eq⟩ := List.mem_map.mp (h.2.2.2.1 k.val k.property)
        exact ⟨b, (show key = k.val from eq) ▸ row⟩
      ⟨k.val, present, joint inputs k.val k.property⟩)
  else none

/-- Failure yields no payloads. Success produces exactly the requested
keys in order, each with its independently specified proof obligation. -/
theorem derive_exact (t : Table) (members : List String) (ground : List (Witness t))
    (joint : Simultaneous t members) :
    (derive t members ground joint).map (List.map Witness.key) =
      if Valid t members (ground.map Witness.key) then some members else none := by
  unfold derive
  split <;> simp [List.map_map, Function.comp_def]

end Noema.Ingest.FormalCoverage.Graph.Joint

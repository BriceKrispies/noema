import Noema.Ingest.ObligationGraph

/-!
# Coverage across supported configurations

A verifier fixes the supported configurations and enumerates the required
occurrences independently of the submitted evidence. An occurrence identifies
one role of a unit in a configuration, even when a repeated call or a second
role concerns the same live object. The object and all dependency bindings
are checked separately. A score remains conditional on the independent
enumeration and the source interpretations supplied to Graph.Table.
-/
namespace Noema.Ingest.FormalCoverage.Census

structure Occurrence where
  unit : String
  role : String
  ordinal : Nat
  claim : Obligation
  deriving DecidableEq

structure Scope where
  configuration : String
  pins : Pins
  required : List Occurrence

private def frame (s : String) : String := toString s.utf8ByteSize ++ ":" ++ s

def Occurrence.key (o : Occurrence) (configuration : String) : String :=
  frame configuration ++ frame o.unit ++ frame o.role ++ toString o.ordinal

def Scope.inventory (s : Scope) : Inventory :=
  s.required.map fun o => (o.key s.configuration, o.claim)

/-- A configuration is never inferred from a partial certificate set. -/
def Scope.matchesTable (s : Scope) (pins : Pins) (items : Inventory) : Bool :=
  !s.configuration.isEmpty && s.pins.present && decide (s.pins = pins) &&
  !s.required.isEmpty && s.required.all (fun o => !o.unit.isEmpty && !o.role.isEmpty) &&
  decide (SortedL items) && decide (s.inventory = items)

def unitCovered (s : Scope) (t : Graph.Table) (certs : Certificates (Graph.Witness t)) :
    String → Bool :=
  let matched := s.matchesTable t.pins t.inventory
  let verdict := Graph.batch t certs
  fun unit => matched && s.required.any (fun o => o.unit == unit) &&
    s.required.all fun o => o.unit != unit || verdict o.claim.owner

/-- Every role occurrence of a credited unit is replayed on its actual
object. The covered closure also includes explicit and inferred edges. -/
theorem unitCovered_sound {s : Scope} {t : Graph.Table} {certs : Certificates (Graph.Witness t)}
    {unit : String} (ok : unitCovered s t certs unit = true) :
    s.pins = t.pins ∧ s.inventory = t.inventory ∧
    (∃ o ∈ s.required, o.unit = unit) ∧
    ∀ o ∈ s.required, o.unit = unit →
      Graph.Covered t o.claim.owner certs (o.key s.configuration) := by
  simp only [unitCovered, Bool.and_eq_true, List.any_eq_true, beq_iff_eq, List.all_eq_true] at ok
  obtain ⟨⟨matchTable, existsRole⟩, scores⟩ := ok
  simp only [Scope.matchesTable, Bool.and_eq_true, decide_eq_true_eq] at matchTable
  have same := matchTable.2
  refine ⟨matchTable.1.1.1.1.2, same, existsRole, ?_⟩
  intro o member owner
  have pass : Graph.score t o.claim.owner certs = true := by
    simpa [owner, Graph.score] using scores o member
  have item : (o.key s.configuration, o.claim) ∈ t.inventory := by
    rw [← same]
    exact List.mem_map.mpr ⟨o, member, rfl⟩
  obtain ⟨_, _, _, _, _, _, closure⟩ := Graph.score_sound pass
  exact closure _ (.root item rfl)

structure Replayed where
  configuration : String
  table : Graph.Table
  certs : Certificates (Graph.Witness table)

structure Counts where
  configuration : String
  units : List String
  covered : List String
  deriving DecidableEq

structure Report where
  configurations : List Counts
  unionUnits : List String
  commonUnits : List String
  deriving DecidableEq

/-- Validate exact configuration membership, in the verifier's order. The
union counts each unit once. Common units occur in every configuration. -/
def summarize (expected : List Scope) (runs : List Replayed) : Option Report := do
  guard (!expected.isEmpty && decide (expected.map Scope.configuration).Nodup &&
    decide (expected.map Scope.configuration = runs.map Replayed.configuration))
  let rows ← (expected.zip runs).mapM fun (s, r) => do
    guard (s.matchesTable r.table.pins r.table.inventory)
    let units := (s.required.map Occurrence.unit).eraseDups
    let covered := units.filter (unitCovered s r.table r.certs)
    pure (Counts.mk s.configuration units covered)
  let units := (rows.flatMap Counts.units).eraseDups
  pure ⟨rows, units, units.filter fun u => rows.all fun row => row.units.contains u⟩

end Noema.Ingest.FormalCoverage.Census

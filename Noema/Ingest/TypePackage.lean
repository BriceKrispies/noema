import Noema.Ingest.LiveBytes
import Noema.Core.Check

/-!
# Live packages rooted at type declarations (WG-6452)

The verifier fixes the expected snapshot and roots independently of the live
store. Follow constructor field dependencies, including cycles. Compare every
reached declaration in full. This check is for pure data layouts, so an arrow
with latent effects is outside its domain. No callable entry is required.
-/
namespace Noema.Ingest.TypePackage

mutual
private def pureTy : Ty → Bool
  | .arrow a es b => es.isEmpty && pureTy a && pureTy b
  | .array a => pureTy a
  | .adt _ ts => pureArgs ts
  | _ => true
private def pureArgs : List Ty → Bool
  | [] => true
  | t :: ts => pureTy t && pureArgs ts
end

private def row (expected live : Snapshot) (key : ObjId) : Bool :=
  match expected.get? key with
  | some (.type td) =>
    td.ctors.all (fun c => pureArgs c.fields) &&
      (Check.wfObject expected.toProgram (.type td)).isEmpty &&
      decide (live.get? key = some (.type td))
  | _ => false

/-- The expected slice may have unrelated objects. Only the rooted dependency
closure is required. Empty and repeated root requests fail closed. -/
def check (expected live : Snapshot) (roots : List TypeId) : Bool :=
  !roots.isEmpty && decide roots.Nodup &&
    (expected.closure roots).all (row expected live)

variable {expected live : Snapshot} {roots : List TypeId} {key root : TypeId}

private theorem row_ok (ok : check expected live roots = true)
    (hk : key ∈ expected.closure roots) : row expected live key = true :=
  List.all_eq_true.mp (Bool.and_eq_true_iff.mp ok).2 _ hk

/-- Every reached object is a type with the very same arity, constructor
names, order and fields in both snapshots. Missing on both sides fails. -/
theorem resolved (ok : check expected live roots = true)
    (hk : key ∈ expected.closure roots) :
    ∃ td, expected.get? key = some (.type td) ∧ live.get? key = some (.type td) ∧
      Check.wfObject expected.toProgram (.type td) = [] := by
  have h := row_ok ok hk
  unfold row at h
  split at h
  · next td found =>
    simp only [Bool.and_eq_true, decide_eq_true_eq, List.isEmpty_iff] at h
    exact ⟨td, found, h.2, h.1.2⟩
  · contradiction

private theorem transport {s t : Snapshot} {keys : List ObjId}
    (closed : Closed s keys) (same : ∀ i ∈ keys, s.depsOf i = t.depsOf i)
    {a b : ObjId} (ha : a ∈ keys) (path : Reach s a b) : Reach t a b := by
  induction path with
  | refl => exact .refl
  | step edge _ ih => exact .step (same _ ha ▸ edge) (ih (closed _ ha _ edge))

/-- Reachability agrees in both directions, including paths introduced by
a change in the live store. Unrelated live declarations are unconstrained. -/
theorem reach_iff (ok : check expected live roots = true) (hr : root ∈ roots) :
    Reach expected root key ↔ Reach live root key := by
  have same : ∀ i ∈ expected.closure roots, expected.depsOf i = live.depsOf i := by
    intro i hi
    obtain ⟨_, a, b, _⟩ := resolved ok hi
    simp only [Snapshot.depsOf, a, b]
  have closed := expected.closure_closed roots
  have closed' : Closed live (expected.closure roots) := by
    intro a ha b hb
    exact closed a ha b (by rwa [same a ha])
  have start := expected.closure_complete roots hr .refl
  exact ⟨transport closed same start, transport closed' (fun i hi => (same i hi).symm) start⟩

/-- Recover the verifier's type lookup in the program actually run. -/
theorem type_lookup (ok : check expected live roots = true) (hr : root ∈ roots)
    (path : Reach expected root key) {td : TypeDecl}
    (found : expected.get? key = some (.type td)) :
    live.toProgram.type? key = some td := by
  obtain ⟨_, a, b, _⟩ := resolved ok (expected.closure_complete roots hr path)
  rw [found] at a
  cases a
  simp only [Snapshot.toProgram, b]

/-- An authenticated canonical byte lookup at every expected key suffices
to transport a closed package check, with no hash injectivity assumption. -/
theorem of_pins (ok : check expected expected roots = true)
    (pins : LiveBytes.Pins live expected.entries) : check expected live roots = true := by
  refine Bool.and_eq_true_iff.mpr ⟨(Bool.and_eq_true_iff.mp ok).1, List.all_eq_true.mpr ?_⟩
  intro k hk
  have h := row_ok ok hk
  obtain ⟨_, found, _, _⟩ := resolved ok hk
  simp only [row, found, pins.lookup found] at h ⊢
  exact h

/-- A decoder may first translate to a different representation. Admit only
original data whose entire tree is recovered by the encoder. -/
def decode {α : Type} (encode : α → DataVal) (read : DataVal → Option α)
    (d : DataVal) : Option α := do
  let x ← read d
  if encode x = d then some x else none

/-- A left inverse suffices to make the checked decoder a two-way inverse
on the encoder's image, even if the underlying reader accepts aliases. -/
theorem decode_iff {α : Type} {encode : α → DataVal} {read : DataVal → Option α}
    (left : ∀ x, read (encode x) = some x) (d : DataVal) (x : α) :
    decode encode read d = some x ↔ encode x = d := by
  constructor
  · intro h
    cases hx : read d with
    | none => simp [decode, hx] at h
    | some y =>
      by_cases hy : encode y = d
      · simp [decode, hx, hy] at h
        exact h ▸ hy
      · simp [decode, hx, hy] at h
  · rintro rfl
    simp [decode, left]

end Noema.Ingest.TypePackage

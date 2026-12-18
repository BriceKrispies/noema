import NlSource.Writer
import Noema.Proof.GuardedInt
import Noema.Ingest.LinkedProgram

/-!
# Replay of isolated native programs (WG-7170)

A native program lives in a checked value under its source digest. The
host snapshot need not expose any of its definitions as top-level keys.
Compare the entire decoded payload with fresh elaboration and run the
decoded program in its own namespace.
-/
namespace NlSource.ProgramProof
open Noema

abbrev Claim := String × Int × Int × String × String
abbrev Rows := List (ObjId × SemObject)

/-- Fresh source interpretation in the same library as the native frontend. -/
def elaborate (bytes : ByteArray) : Option Rows := do
  let text ← String.fromUTF8? bytes
  let p ← (Lang.elabFile {store := some Noema.Stdlib.snapshot} text).toOption
  return p.objs.toList

/-- The admitted object set includes the binder note, with its exact key and target. -/
def entries (q : Claim) (names : String) : Rows :=
  let (id, lo, hi, below, above) := q
  [(id, .defn (GuardedInt.decl lo hi below above)), (id ++ "#names", .note id names)]

/-- The source digest selects objects. Structural comparison checks their
contents, including every shared schema and the original order of the outputs. -/
def Bound (snap : Snapshot) (path : String) (bytes : ByteArray) (outputs : List ObjId)
    (q : Claim) (model payload : ValueDecl) (names : String) : Prop :=
  let sha := Hash.sha256HexBA bytes
  let expected := programObjects sha model payload
  outputs = expected.map Prod.fst ∧
  (∀ e ∈ expected, snap.get? e.1 = some e.2) ∧
  snap.get? (Analysis.key sha) = none ∧
  (format.read bytes).toOption = some model ∧
  (program.writer snap path sha).bind Except.toOption = some bytes ∧
  (checked bytes).toOption = some (payload, 1) ∧
  snap.get? (programKey sha) = some (.value payload) ∧
  (objectsOf payload).toOption = some (entries q names) ∧
  elaborate bytes = some (entries q names)

private instance (s : Snapshot) (p : String) (b : ByteArray) (os : List ObjId)
    (q : Claim) (m v : ValueDecl) (names : String) : Decidable (Bound s p b os q m v names) := by
  unfold Bound
  infer_instance

/-- Recover parameters only. The comparison against `entries` checks all the
other fields, including argument order, primitives and de Bruijn indices. -/
private def candidate (snap : Snapshot) (sha : String) :
    Option (Claim × ValueDecl × ValueDecl × String) := do
  let some (.value model) := snap.get? (sourceKey sha) | none
  let some (.value payload) := snap.get? (programKey sha) | none
  let [(id, .defn d), (_, .note _ names)] ← (objectsOf payload).toOption | none
  let .fn _ _ _ (.ite (.prim _ [_, .lit (.int lo)]) (.fail _ below)
    (.ite (.prim _ [.lit (.int hi), _]) (.fail _ above) _)) := d.body | none
  return ((id, lo, hi, below, above), model, payload, names)

/-- Select the exact object set before invoking the machine theorem. -/
def check (snap : Snapshot) (path : String) (bytes : ByteArray) (outputs : List ObjId) :
    Option (String × Int × Int × String × String) :=
  match candidate snap (Hash.sha256HexBA bytes) with
  | none => none
  | some (q, model, payload, names) =>
    if Bound snap path bytes outputs q model payload names then some q
    else none

/-- On success, the fresh declaration and the decoded live program are the
same two objects. Running that program gives the specified string or exact
failure for every signed input, including both boundary points. -/
theorem check_sound {snap : Snapshot} {path : String} {bytes : ByteArray} {outputs : List ObjId}
    {id : String} {lo hi : Int} {below above : String}
    (h : check snap path bytes outputs = some (id, lo, hi, below, above)) :
    ∃ model payload names, Bound snap path bytes outputs (id, lo, hi, below, above) model payload names ∧
      ∃ rows, (objectsOf payload).toOption = some rows ∧
        elaborate bytes = some rows ∧
        ∀ (n : Int) (fuel : Nat), 23 ≤ fuel →
          (run (Snapshot.ofList rows).toProgram fuel (Ingest.callConfig id [.lit (.int n)])).1 =
            if n < lo then .failed below else if hi < n then .failed above
            else .value (.lit (.str (toString n))) := by
  unfold check at h
  split at h
  · contradiction
  · rename_i q model payload names _
    split at h
    · rename_i ok
      cases h
      refine ⟨model, payload, names, ok, ?_⟩
      obtain ⟨_, _, _, _, _, _, _, actual, fresh⟩ := ok
      refine ⟨_, actual, fresh, GuardedInt.stored_call_eq _ _ _ _ _ _
        (Ingest.get?_of_objects ?_ (by simp [entries]))⟩
      have distinct : id ≠ id ++ "#names" := by
        intro eq
        have := congrArg String.length eq
        simp at this
      simp [entries, distinct]
    · contradiction

end NlSource.ProgramProof

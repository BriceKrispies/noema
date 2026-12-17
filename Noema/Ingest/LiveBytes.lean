import Noema.Graph.Canon
import Noema.Ingest.LiveLink

/-!
# Live translation checks from canonical bytes (WG-7157)

The verifier supplies the authenticated byte lookup at each key. Generated
proofs compute the corresponding slice encoding and the two checks on the
slice alone. No assumption about unrelated live objects or hashes is needed.
-/
namespace Noema.Ingest.LiveBytes

open LiveLink

/-- Every row is present at its own key with its full canonical encoding. -/
def Pins (live : Snapshot) (rows : List (ObjId × SemObject)) : Prop :=
  ∀ key o, (key, o) ∈ rows → (live.get? key).map Canon.encObject = some (Canon.encObject o)

variable {slice live : Snapshot}

theorem Pins.nil : Pins live [] := by
  simp [Pins]

/-- Compose a concrete encoding equation with a lookup of the same bytes.
Build the chain in the order of the slice's sorted entries. -/
theorem Pins.cons {key : ObjId} {o : SemObject} {bs : Canon.Bytes}
    {rest : List (ObjId × SemObject)} (enc : Canon.encObject o = bs)
    (atKey : (live.get? key).map Canon.encObject = some bs) (tail : Pins live rest) :
    Pins live ((key, o) :: rest) := by
  intro k obj h
  rcases List.mem_cons.mp h with h | h
  · cases h
    rwa [enc]
  · exact tail k obj h

/-- A concrete decoder equation also suffices. The live lookup supplies
canonicality even if the decoder accepts other representations. -/
theorem Pins.cons_decode {key : ObjId} {o : SemObject} {bs : Canon.Bytes}
    {rest : List (ObjId × SemObject)} (dec : Canon.decodeObject bs = some o)
    (atKey : (live.get? key).map Canon.encObject = some bs) (tail : Pins live rest) :
    Pins live ((key, o) :: rest) := by
  refine Pins.cons ?_ atKey tail
  obtain ⟨obj, _, enc⟩ := Option.map_eq_some_iff.mp atKey
  rw [← enc, Canon.decodeObject_encObject] at dec
  exact (congrArg Canon.encObject (Option.some.inj dec).symm).trans enc

/-- Equality of the full encoding recovers the very object used by the slice. -/
theorem Pins.lookup (pins : Pins live slice.entries) {key : ObjId} {o : SemObject}
    (h : slice.get? key = some o) : live.get? key = some o := by
  obtain ⟨obj, found, enc⟩ := Option.map_eq_some_iff.mp (pins key o (Snapshot.mem_of_get? h))
  exact found.trans (congrArg some (Canon.encObject_injective enc))

/-- Reuse both closed checks on the authenticated snapshot, including every
injected helper and every dependency of the entry, type arguments and roots. -/
theorem checks {id : ObjId} {targs : List Ty} {extra : List ObjId}
    {pre : String} {ds : List IngestDecl}
    (hc : checkContext slice slice id targs extra = true)
    (hl : checkLowering pre ds slice slice id = true)
    (pins : Pins live slice.entries) :
    checkContext slice live id targs extra = true ∧ checkLowering pre ds slice live id = true := by
  constructor
  · refine Bool.and_eq_true_iff.mpr ⟨(Bool.and_eq_true_iff.mp hc).1, List.all_eq_true.mpr ?_⟩
    intro key hk
    obtain ⟨o, found, _⟩ := resolved hc hk
    exact Bool.and_eq_true_iff.mpr ⟨Option.isSome_iff_exists.mpr ⟨o, found⟩,
      decide_eq_true (found.trans (pins.lookup found).symm)⟩
  · unfold checkLowering at hl ⊢
    split
    · next rows entries hrows hentries =>
      rw [hrows, hentries] at hl
      simp only [Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at hl ⊢
      exact ⟨hl.1, fun row h => pins.lookup (hl.2 row h)⟩
    · next hfail =>
      split at hl
      · next rows entries hrows hentries => exact False.elim (hfail rows entries hrows hentries)
      · contradiction

end Noema.Ingest.LiveBytes

import Noema.Rev.Cids

/-! # Sharing the canonical revision listing

The entry count comes first, so insertions and deletions usually preclude
reusing a digest prefix. The encoded rows are independent of both the count
and block alignment. Persist them in key order and update only changed keys.
The index, checkpoint and digest are all uniquely determined by the content
map. Nothing on disk is treated as a certificate.
-/
namespace Noema.Listing

private def row (k : String) (c : Hash.ContentId) :=
  Fast.pStrBA c.hex (Fast.pStrBA k ByteArray.empty)

private def rows (cm : CidMap) := cm.toList.map fun p => (p.1, row p.1 p.2)

private theorem sorted (cm : CidMap) : SortedL (rows cm) := by
  unfold SortedL rows
  rw [List.map_map]
  exact cm.sorted

private theorem lookup (cm : CidMap) (k : String) :
    (rows cm).lookup k = (cm.get? k).map (row k) := by
  rw [OMap.get?_eq_lookup]
  unfold rows
  induction cm.toList with
  | nil => rfl
  | cons p ps ih =>
    cases p with
    | mk i v =>
      by_cases h : i = k
      · subst i; simp [List.lookup]
      · have hn : (k == i) = false := by simp [Ne.symm h]
        simp [List.lookup, hn, ih]

abbrev Rows (cm : CidMap) := { m : OMap ByteArray // m.toList = rows cm }

private def fresh (cm : CidMap) : Rows cm :=
  ⟨OMap.ofList (rows cm), OMap.toList_ofList (sorted cm)⟩

private def update (cm : CidMap) (keys : List ObjId) (m : OMap ByteArray) :=
  keys.foldl (fun acc k => match cm.get? k with
    | some c => acc.insert k (row k c)
    | none => acc.erase k) m

private theorem updated (cm : CidMap) (k : ObjId) :
    ∀ (keys : List ObjId) (m : OMap ByteArray),
      (update cm keys m).get? k = if k ∈ keys then (cm.get? k).map (row k) else m.get? k
  | [], m => by simp [update]
  | i :: is, m => by
    have ih := updated cm k is
    simp only [update, List.foldl_cons] at ih ⊢
    rw [ih]
    by_cases hk : k ∈ is
    · simp [hk]
    · simp only [hk, ↓reduceIte, List.mem_cons, or_false]
      by_cases he : k = i
      · subst i
        cases cm.get? k <;> simp [OMap.get?_insert, OMap.get?_erase]
      · cases cm.get? i <;> simp [OMap.get?_insert, OMap.get?_erase, he]

private def refresh {old : CidMap} (prior : Rows old) (next : CidMap) (keys : List ObjId)
    (frame : ∀ k, k ∉ keys → old.get? k = next.get? k) : Rows next :=
  ⟨update next keys prior.val, by
    apply OMap.entries_ext (OMap.sorted _) (sorted next)
    intro k
    rw [← OMap.get?_eq_lookup, updated, OMap.get?_eq_lookup prior.val, prior.property, lookup, lookup]
    split
    · rfl
    · next h => rw [frame k h]⟩

private def stream (m : OMap ByteArray) : ByteArray :=
  Quotient.lift (fun t : OTree ByteArray =>
      t.foldl (fun b _ chunk => b ++ chunk) (Fast.pVarBA t.size ByteArray.empty))
    (fun a b (h : a.toList = b.toList) => by
      rw [Std.TreeMap.foldl_eq_foldl_toList, Std.TreeMap.foldl_eq_foldl_toList,
        ← Std.TreeMap.length_toList, ← Std.TreeMap.length_toList, h]) m

private theorem stream_eq (m : OMap ByteArray) :
    stream m = m.toList.foldl (fun b p => b ++ p.2) (Fast.pVarBA m.toList.length ByteArray.empty) := by
  induction m using Quotient.inductionOn with
  | _ t =>
    change t.foldl (fun b _ chunk => b ++ chunk) (Fast.pVarBA t.size ByteArray.empty) =
      t.toList.foldl _ (Fast.pVarBA t.toList.length ByteArray.empty)
    rw [Std.TreeMap.foldl_eq_foldl_toList, Std.TreeMap.length_toList]

private def canonical (cm : CidMap) :=
  let pairs := cm.toList.map (fun p => (p.1, p.2.hex))
  Hash.pairsBA pairs (Fast.pVarBA pairs.length ByteArray.empty)

/-- The complete listing is byte-for-byte identical to writing both
length-prefixed strings directly, including the current entry count. -/
private theorem exactBytes {cm : CidMap} (r : Rows cm) : stream r.val = canonical cm := by
  have append (k : String) (c : Hash.ContentId) (b : ByteArray) :
      b ++ row k c = Fast.pStrBA c.hex (Fast.pStrBA k b) := by
    apply ByteArray.bytes_inj
    simp only [row, Fast.append_bytes, Fast.pStrBA_bytes, List.append_assoc]
    simp [ByteArray.bytes]
  have fold (l : List (String × Hash.ContentId)) (b : ByteArray) :
      (l.map fun p => (p.1, row p.1 p.2)).foldl (fun acc p => acc ++ p.2) b =
        Hash.pairsBA (l.map fun p => (p.1, p.2.hex)) b := by
    induction l generalizing b with
    | nil => rfl
    | cons p ps ih => simp only [List.map_cons, List.foldl_cons, append, ih, Hash.pairsBA]
  rw [stream_eq, r.property]
  simp only [rows, canonical, List.length_map, fold]

/-- The count plus a bounded leading sample is enough to offer the same
checkpoint as the full message. The fold stops before any more rows can be
materialized, even when one key alone is larger than the budget. -/
private def sample (m : OMap ByteArray) : ByteArray :=
  let step (b : ByteArray) (_ : String) (chunk : ByteArray) : Except ByteArray ByteArray :=
    let left := 32768 - b.size
    if chunk.size < left then .ok (b ++ chunk)
    else .error (b ++ chunk.extract 0 left)
  let takeHead (t : OTree ByteArray) :=
    t.foldlM step (Fast.pVarBA t.size ByteArray.empty)
  let result : Except ByteArray ByteArray :=
    Quotient.lift takeHead (fun a b (h : a.toList = b.toList) => by
      unfold takeHead
      rw [Std.TreeMap.foldlM_eq_foldlM_toList, Std.TreeMap.foldlM_eq_foldlM_toList,
        ← Std.TreeMap.length_toList, ← Std.TreeMap.length_toList, h]) m
  match result with
  | .ok buf | .error buf => buf

/-- A receipt references neither ancestor digests nor a full listing buffer.
Even a long chain of unobserved revisions can demand just one hash state,
computed from at most 16 KiB. -/
structure Receipt (cm : CidMap) where
  entries : Rows cm
  hint : { q : Hash.Checkpoint // q = Hash.checkpoint (sample entries.val) }

theorem unique {cm : CidMap} (a b : Receipt cm) : a = b := by
  rcases a with ⟨ea, da⟩
  rcases b with ⟨eb, db⟩
  have he : ea = eb := Subtype.ext (OMap.ext (ea.property.trans eb.property.symm))
  subst he
  have hd : da = db := Subtype.ext (da.property.trans db.property.symm)
  subst hd
  rfl

private def prepare {cm : CidMap} (r : Rows cm) (old : Option Hash.Checkpoint) : Receipt cm :=
  ⟨r, Hash.remember (sample r.val) old⟩

def initial (cm : CidMap) : Receipt cm := prepare (fresh cm) none

/-- Refresh only touched rows. Count equality is a performance hint.
Hash.resume still checks the complete prefix before resuming. -/
def advance {old : CidMap} (prev : Receipt old) (next : CidMap) (keys : List ObjId)
    (frame : ∀ k, k ∉ keys → old.get? k = next.get? k) (sameCount : Bool) : Receipt next :=
  prepare (refresh prev.entries next keys frame) (if sameCount then some prev.hint.val else none)

def identity {cm : CidMap} (r : Receipt cm) : Hash.ContentId :=
  ⟨Canon.toHex (Hash.resume (stream r.entries.val) (some r.hint.val)).1.bytes⟩

theorem identity_eq {cm : CidMap} (r : Receipt cm) :
    identity r = Hash.snapshotIdOfSortedBA (cm.toList.map fun p => (p.1, p.2.hex)) := by
  unfold identity
  rw [Hash.resume_eq, exactBytes]
  rfl

end Noema.Listing

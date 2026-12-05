import Noema.Incr.Cache
import Std.Data.HashMap
/-!
# Indexed refresh of the type-check cache

`Snapshot.get?` is an association-list lookup, linear in the position of the key.
A refresh looks up every object and every reference once, so on a snapshot of `n`
objects its cost is quadratic in `n`.  This module builds a hash index of a
snapshot once per refresh and runs the same refresh against that index.

* `SnapIndex.of s` answers every lookup exactly as `Snapshot.get?` does, first
  occurrence first (`SnapIndex.get?_of`).  Hence the indexed kernel view is the
  snapshot's own (`SnapIndex.toProgram_of`), and the indexed object key and
  per-object check are the specification's (`objectKeyIdx_of`, `checkDefIdx_of`).
* `checkCacheFast` is the indexed refresh.  `checkCacheFast_eq` shows that it
  equals the specification `checkCache`, so `checkCache_values` applies to it
  (`checkCacheFast_values`).  The `@[csimp]` attribute makes compiled code call the
  indexed refresh in place of the specification.
-/
namespace Noema.Incr

open Noema.Hash

/-- Hash index of a snapshot: each key maps to the value of its first entry. -/
abbrev SnapIndex := Std.HashMap ObjId SemObject

/-- Insert the entries back to front, so that the first occurrence of a key is the one left. -/
def SnapIndex.of (s : Snapshot) : SnapIndex :=
  s.entries.foldr (fun p m => m.insert p.1 p.2) ∅

theorem SnapIndex.get?_foldr : ∀ (l : List (ObjId × SemObject)) (k : ObjId),
    (l.foldr (fun p m => m.insert p.1 p.2) (∅ : SnapIndex))[k]? = l.lookup k
  | [], k => by simp
  | (a, o) :: l, k => by
    rw [List.foldr_cons, Std.HashMap.getElem?_insert, SnapIndex.get?_foldr l k]
    simp only [List.lookup]
    by_cases h : a = k
    · subst h; simp
    · have hb : (k == a) = false := by simp [Ne.symm h]
      simp [h, hb]

theorem SnapIndex.get?_of (s : Snapshot) (k : ObjId) : (SnapIndex.of s)[k]? = s.get? k :=
  SnapIndex.get?_foldr s.entries k

/-- The kernel view through the index: the same declarations as `Snapshot.toProgram`. -/
def SnapIndex.toProgram (idx : SnapIndex) : Program where
  type? id := match idx[id]? with | some (.type d) => some d | _ => none
  eff? id := match idx[id]? with | some (.effect d) => some d | _ => none
  def? id := match idx[id]? with | some (.defn d) => some d | some (.primitive p) => some p.ref | _ => none
  foreign? id := match idx[id]? with | some (.foreign d) => some (d.params, d.res) | _ => none

theorem SnapIndex.toProgram_of (s : Snapshot) : (SnapIndex.of s).toProgram = s.toProgram := by
  simp only [SnapIndex.toProgram, Snapshot.toProgram, SnapIndex.get?_of]
  rfl

/-- `objectKey` through the index. -/
def objectKeyIdx (idx : SnapIndex) (id : ObjId) : String :=
  match idx[id]? with
  | some o => (contentIdOf o).hex
  | none => ""

theorem objectKeyIdx_of (s : Snapshot) (id : ObjId) :
    objectKeyIdx (SnapIndex.of s) id = objectKey s id := by
  simp only [objectKeyIdx, objectKey, SnapIndex.get?_of]
  rfl

/-- `checkDef` through the index. -/
def checkDefIdx (idx : SnapIndex) (id : ObjId) : Option (Except Check.Diag Unit) :=
  match idx[id]? with
  | some o => some (Check.checkObject idx.toProgram id o)
  | none => none

theorem checkDefIdx_of (s : Snapshot) (id : ObjId) :
    checkDefIdx (SnapIndex.of s) id = checkDef s id := by
  simp only [checkDefIdx, checkDef, SnapIndex.get?_of, SnapIndex.toProgram_of]
  cases s.get? id <;> rfl

/-- One step of the type-check refresh, reading the index instead of the list. -/
def checkOneIdx (idx : SnapIndex) (c : Cache (Option (Except Check.Diag Unit))) (s : Snapshot)
    (id : ObjId) : CacheEntry (Option (Except Check.Diag Unit)) × Bool :=
  let key := objectKeyIdx idx id
  match c.find? "check" id key with
  | some en =>
    if en.bytes.get == closureBytes s id then ({ kind := "check", id, key, bytes := en.bytes, val := en.val }, false)
    else ({ kind := "check", id, key, bytes := Thunk.mk fun _ => closureBytes s id, val := checkDefIdx idx id }, true)
  | none => ({ kind := "check", id, key, bytes := Thunk.mk fun _ => closureBytes s id, val := checkDefIdx idx id }, true)

theorem checkOneIdx_of (c : Cache (Option (Except Check.Diag Unit))) (s : Snapshot) (id : ObjId) :
    checkOneIdx (SnapIndex.of s) c s id = refreshOne "check" checkDef c s id := by
  unfold checkOneIdx refreshOne
  simp only [objectKeyIdx_of, checkDefIdx_of]
  cases c.find? "check" id (objectKey s id) with
  | none => rfl
  | some en => by_cases hb : (en.bytes.get == closureBytes s id) = true <;> simp [hb]

/-- The type-check refresh over the index (built once per refresh). -/
def checkCacheFast (c : Cache (Option (Except Check.Diag Unit))) (s : Snapshot) :
    Refresh (Option (Except Check.Diag Unit)) :=
  refreshWith "check" c s (checkOneIdx (SnapIndex.of s) c s)

/-- The indexed refresh is the specification `checkCache`. -/
theorem checkCacheFast_eq (c : Cache (Option (Except Check.Diag Unit))) (s : Snapshot) :
    checkCacheFast c s = checkCache c s := by
  have h : checkOneIdx (SnapIndex.of s) c s = refreshOne "check" checkDef c s :=
    funext fun id => checkOneIdx_of c s id
  simp only [checkCacheFast, checkCache, refresh, h]

/-- Incremental type checking through the index equals clean checking. -/
theorem checkCacheFast_values {c : Cache (Option (Except Check.Diag Unit))}
    (hv : Cache.Valid "check" checkDef c) (s : Snapshot) :
    (checkCacheFast c s).values = s.keys.map fun id => (id, checkDef s id) := by
  rw [checkCacheFast_eq]
  exact checkCache_values hv s

/-- Compiled code runs the indexed refresh wherever the specification is called. -/
@[csimp] theorem checkCache_csimp : @checkCache = @checkCacheFast := by
  funext c s
  exact (checkCacheFast_eq c s).symm

end Noema.Incr

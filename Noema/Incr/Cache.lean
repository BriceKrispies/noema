import Noema.Incr.Local
import Noema.Incr.Dirty
import Noema.Rev.Snap
/-!
# Incremental derivation cache

A derived artifact of an object (type-check result, IR, compiled code, docs…) is a
function `f s id` of the snapshot.  A cache remembers the snapshot `base` it was last
refreshed against, with one entry per object: the value of `f` on `base`.

**Reuse is decided by what the object depends on, not by hashes or bytes.**  On a new
snapshot `s`, an entry is reused when nothing the object depends on differs between
`base` and `s`: every identity reachable from it (itself included) has the same object
in both snapshots.  `Noema.Incr.dirtyOf` marks, for the whole snapshot at once, the
identities for which this fails (a worklist over the reverse dependency index, linear
in the number of objects and references, cycles included), and `certOk` checks the
result.  A passing certificate gives a dependency-closed set of unchanged identities
containing the object, so for a derivation `f` that is local to dependency-closed sets
(`LocalOn`) the old value is the new value (`reuseDirty_sound`).  Correctness
(`refresh_values`, `refresh_valid`) therefore holds **unconditionally**: no hash is
involved and nothing is assumed about the worklist, which is only checked.

A clean run has no entries, so it computes no dirty set at all.
-/
namespace Noema.Incr

/-! ## Restricted snapshots -/

/-- The entries of `s` whose ids are in `ids` (in `s`'s order, hence sorted
when `s` is well formed). -/
def restrict (s : Snapshot) (ids : List ObjId) : Snapshot :=
  Snapshot.ofList (s.entries.filter fun p => ids.contains p.1)

/-- The part of `s` that `id` depends on: its dependency closure. -/
def restrictedOf (s : Snapshot) (id : ObjId) : Snapshot := restrict s (s.closure [id])

theorem lookup_filter_key (ids : List ObjId) (x : ObjId) : ∀ (l : List (ObjId × SemObject)),
    (l.filter fun p => ids.contains p.1).lookup x = if x ∈ ids then l.lookup x else none
  | [] => by simp [List.lookup]
  | (k, v) :: rest => by
    have ih := lookup_filter_key ids x rest
    by_cases hk : k ∈ ids
    · rw [List.filter_cons_of_pos (by simpa using hk)]
      by_cases hx : x = k
      · subst hx; simp [List.lookup, hk]
      · have hb : (x == k) = false := by simp [hx]
        simp only [List.lookup, hb, ih]
    · rw [List.filter_cons_of_neg (by simpa using hk), ih]
      by_cases hx : x ∈ ids
      · have hne : x ≠ k := fun h => hk (h ▸ hx)
        have hb : (x == k) = false := by simp [hne]
        simp [List.lookup, hb, hx]
      · simp [hx]

theorem restrict_get (s : Snapshot) (ids : List ObjId) (x : ObjId) :
    (restrict s ids).get? x = if x ∈ ids then s.get? x else none :=
  by
    have hs : SortedL (s.entries.filter fun p => ids.contains p.1) := by
      have := s.wf
      unfold Snapshot.WF at this
      unfold SortedL
      exact List.Pairwise.sublist (List.filter_sublist.map Prod.fst) this
    rw [Snapshot.get?_eq_lookup, restrict, Snapshot.ofList_entries hs, Snapshot.get?_eq_lookup]
    exact lookup_filter_key ids x s.entries

/-! ## Locality of derivations -/

/-- `f` is local: its value for `id` depends only on the restricted snapshot. -/
def Local {α : Type} (f : Snapshot → ObjId → α) : Prop :=
  ∀ s t id, restrictedOf s id = restrictedOf t id → f s id = f t id

/-- `f` is local to dependency-closed sets: its value for `id` is the same in
any two snapshots that agree on some dependency-closed set containing `id`.
This is the form the kernel locality theorems (`Noema.Incr.Local`) give. -/
def LocalOn {α : Type} (f : Snapshot → ObjId → α) : Prop :=
  ∀ s t id (S : List ObjId), Closed s S → id ∈ S → (∀ x ∈ S, s.get? x = t.get? x) → f s id = f t id

/-- Equal restricted snapshots agree on the common part of both closures,
which is dependency closed and contains `id`. -/
theorem LocalOn.toLocal {α : Type} {f : Snapshot → ObjId → α} (hf : LocalOn f) : Local f := by
  intro s t id h
  let Cs := s.closure [id]
  let Ct := t.closure [id]
  have hget : ∀ x, x ∈ Cs → x ∈ Ct → s.get? x = t.get? x := by
    intro x hs ht
    have := congrArg (fun r => Snapshot.get? r x) h
    simp only [restrictedOf, restrict_get] at this
    simp only [Cs, Ct] at hs ht
    simpa only [hs, ht, ite_true] using this
  let S := Cs.filter fun x => Ct.contains x
  have hmem : ∀ x, x ∈ S ↔ x ∈ Cs ∧ x ∈ Ct := by
    intro x; simp [S]
  apply hf s t id S
  · intro a ha b hb
    rw [hmem] at ha ⊢
    refine ⟨s.closure_closed [id] a ha.1 b hb, ?_⟩
    have hdeps : s.depsOf a = t.depsOf a := by
      simp only [Snapshot.depsOf, hget a ha.1 ha.2]
    rw [hdeps] at hb
    exact t.closure_closed [id] a ha.2 b hb
  · rw [hmem]
    exact ⟨s.closure_complete [id] (by simp) .refl, t.closure_complete [id] (by simp) .refl⟩
  · intro x hx
    rw [hmem] at hx
    exact hget x hx.1 hx.2

/-! ## The cache -/

/-- One cache entry: the value of a derivation of kind `kind` for `id`. -/
structure CacheEntry (α : Type) where
  kind : String
  id : ObjId
  val : α

/-- A cache: the snapshot `base` it was computed against, and its entries.  Every entry
holds the derivation's value *on `base`* (`Cache.Valid`).  Entries are reused for a new
snapshot `s` when nothing the object depends on differs between `base` and `s`
(`Noema.Incr.dirtyOf`), so no dependency closure and no hash is ever computed. -/
structure Cache (α : Type) where
  base : Snapshot
  entries : List (CacheEntry α)

/-- The empty cache: nothing is reused. -/
def Cache.empty {α : Type} : Cache α := ⟨Snapshot.empty, []⟩

/-- Every entry of kind `kind` holds `f` of the cache's base snapshot. -/
def Cache.Valid {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α) : Prop :=
  ∀ en ∈ c.entries, en.kind = kind → en.val = f c.base en.id

theorem Cache.valid_empty {α : Type} (kind : String) (f : Snapshot → ObjId → α) :
    Cache.Valid kind f (Cache.empty : Cache α) := by
  intro en h; simp [Cache.empty] at h

/-- Hash index of the entries of kind `kind`, by id (the first such entry of an id). -/
def Cache.index {α : Type} (c : Cache α) (kind : String) : Std.HashMap ObjId (CacheEntry α) :=
  c.entries.foldr (fun en m => if en.kind == kind then m.insert en.id en else m) ∅

theorem Cache.index_spec {α : Type} (kind : String) (k : ObjId) (en : CacheEntry α) :
    ∀ l : List (CacheEntry α),
      (l.foldr (fun en m => if en.kind == kind then m.insert en.id en else m)
        (∅ : Std.HashMap ObjId (CacheEntry α)))[k]? = some en →
      en ∈ l ∧ en.kind = kind ∧ en.id = k
  | [], h => by simp at h
  | e :: l, h => by
    rw [List.foldr_cons] at h
    by_cases hk : (e.kind == kind) = true
    · simp only [hk, ↓reduceIte, Std.HashMap.getElem?_insert] at h
      by_cases hid : (e.id == k) = true
      · simp only [hid, ↓reduceIte] at h
        have : e = en := Option.some.inj h
        subst this
        exact ⟨List.mem_cons_self .., by simpa using hk, by simpa using hid⟩
      · simp only [hid] at h
        obtain ⟨h1, h2, h3⟩ := Cache.index_spec kind k en l h
        exact ⟨List.mem_cons_of_mem _ h1, h2, h3⟩
    · simp only [hk] at h
      obtain ⟨h1, h2, h3⟩ := Cache.index_spec kind k en l h
      exact ⟨List.mem_cons_of_mem _ h1, h2, h3⟩

/-- Compute (or reuse) the entry for `id`; the flag says whether the value was computed.
`find` looks up the old entry, `reuse` says whether the object is unchanged since the old
snapshot, `fnew` computes the value on the new snapshot. -/
def refreshOne {α : Type} (kind : String) (find : ObjId → Option (CacheEntry α))
    (reuse : ObjId → Bool) (fnew : ObjId → α) (id : ObjId) : CacheEntry α × Bool :=
  match find id with
  | some en => if reuse id then ({ kind, id, val := en.val }, false) else ({ kind, id, val := fnew id }, true)
  | none => ({ kind, id, val := fnew id }, true)

/-- Result of a refresh: values for every object, the new cache, and the ids
for which the derivation was actually run. -/
structure Refresh (α : Type) where
  values : List (ObjId × α)
  cache : Cache α
  recomputed : List ObjId

/-- Assemble a refresh from one step per object of `s` (`step id` gives the entry for
`id` and whether it was computed).  The new cache is based on `s`. -/
def refreshWith {α : Type} (s : Snapshot) (step : ObjId → CacheEntry α × Bool) : Refresh α :=
  let rs := s.keys.map step
  { values := rs.map fun r => (r.1.id, r.1.val)
    cache := ⟨s, rs.map Prod.fst⟩
    recomputed := (rs.filter Prod.snd).map fun r => r.1.id }

/-- The reuse decision of a refresh: nothing is reused when the cache has no entries. -/
def reuseOf {α : Type} (c : Cache α) (s : Snapshot) (idx : SnapIndex) : Option (Std.HashSet ObjId) :=
  if c.entries.isEmpty then none else reuseDirty c.base s idx

/-- The refresh over a prebuilt index `idx` of `s` and a derivation `fnew` on `s`. -/
def refreshIdx {α : Type} (kind : String) (c : Cache α) (s : Snapshot) (idx : SnapIndex)
    (fnew : ObjId → α) : Refresh α :=
  let ix := c.index kind
  let ru := reuseOf c s idx
  refreshWith s (refreshOne kind (fun id => ix[id]?) (reusable ru) fnew)

/-- Recompute `f` for every object of `s`, reusing cache entries of objects whose
dependencies are unchanged since the cache's base snapshot. -/
def refresh {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α) (s : Snapshot) :
    Refresh α :=
  refreshIdx kind c s (SnapIndex.of s) (f s)

/-- A reusable object has the same derivation value on the base snapshot and on `s`. -/
theorem reuseDirty_sound {α : Type} {f : Snapshot → ObjId → α} (hf : LocalOn f)
    {O s : Snapshot} {x : ObjId} (hx : x ∈ s.keys)
    (h : reusable (reuseDirty O s (SnapIndex.of s)) x = true) : f s x = f O x := by
  simp only [reuseDirty] at h
  split at h
  · next hc =>
    simp only [reusable, Bool.not_eq_true'] at h
    obtain ⟨h1, h2⟩ := certOk_sound hc
    -- the unchanged identities of the universe form a dependency-closed set
    let S := s.universe.filter fun y => !(dirtyOf (SnapIndex.of O) (SnapIndex.of s) s).contains y
    have hS : ∀ y, y ∈ S ↔ y ∈ s.universe ∧ (dirtyOf (SnapIndex.of O) (SnapIndex.of s) s).contains y = false := by
      intro y; simp [S]
    have hxu : x ∈ s.universe := by
      simp only [Snapshot.universe, List.mem_append]; exact .inl hx
    apply hf s O x S
    · intro a ha b hb
      rw [hS] at ha ⊢
      refine ⟨mem_universe_of_dep hb, ?_⟩
      cases hbD : (dirtyOf (SnapIndex.of O) (SnapIndex.of s) s).contains b
      · rfl
      · have := h2 a b hb hbD
        rw [ha.2] at this; exact absurd this (by simp)
    · rw [hS]; exact ⟨hxu, h⟩
    · intro y hy
      rw [hS] at hy
      exact (h1 y hy.1 hy.2).symm
  · simp [reusable] at h

theorem reuseOf_sound {α : Type} {f : Snapshot → ObjId → α} (hf : LocalOn f)
    {c : Cache α} {s : Snapshot} {x : ObjId} (hx : x ∈ s.keys)
    (h : reusable (reuseOf c s (SnapIndex.of s)) x = true) : f s x = f c.base x := by
  unfold reuseOf at h
  split at h
  · simp [reusable] at h
  · exact reuseDirty_sound hf hx h

theorem refreshOne_id {α : Type} (kind : String) (find : ObjId → Option (CacheEntry α))
    (reuse : ObjId → Bool) (fnew : ObjId → α) (id : ObjId) :
    (refreshOne kind find reuse fnew id).1.id = id := by
  simp only [refreshOne]; split
  · split <;> rfl
  · rfl

/-- **A reused value is the clean value.** -/
theorem refreshOne_val {α : Type} {kind : String} {f : Snapshot → ObjId → α} {c : Cache α}
    (hv : Cache.Valid kind f c) {s : Snapshot} {fnew : ObjId → α} (hfn : ∀ x, fnew x = f s x)
    {reuse : ObjId → Bool} {x : ObjId} (hr : reuse x = true → f s x = f c.base x) :
    (refreshOne kind (fun id => (c.index kind)[id]?) reuse fnew x).1.val = f s x := by
  simp only [refreshOne]
  split
  · next en hfind =>
    obtain ⟨hmem, hk, hid⟩ := Cache.index_spec kind x en c.entries hfind
    split
    · next hb =>
      simp only
      rw [hv en hmem hk, hid]
      exact (hr hb).symm
    · exact hfn x
  · exact hfn x

/-- **Incremental = clean**: for a derivation `f` that is local to dependency-closed
sets and any valid cache (in particular none), the refreshed values are exactly those of
recomputing `f` for every object from scratch.  No hash is involved. -/
theorem refreshIdx_values {α : Type} {kind : String} {f : Snapshot → ObjId → α} (hf : LocalOn f)
    {c : Cache α} (hv : Cache.Valid kind f c) {s : Snapshot} {idx : SnapIndex}
    (hidx : idx = SnapIndex.of s) {fnew : ObjId → α} (hfn : ∀ x, fnew x = f s x) :
    (refreshIdx kind c s idx fnew).values = s.keys.map fun id => (id, f s id) := by
  subst hidx
  simp only [refreshIdx, refreshWith, List.map_map]
  apply List.map_congr_left
  intro id hid
  simp only [Function.comp, refreshOne_id]
  rw [refreshOne_val hv hfn (fun h => reuseOf_sound hf hid h)]

theorem refresh_values {α : Type} {kind : String} {f : Snapshot → ObjId → α} {c : Cache α}
    (hv : Cache.Valid kind f c) (hf : LocalOn f) (s : Snapshot) :
    (refresh kind f c s).values = s.keys.map fun id => (id, f s id) :=
  refreshIdx_values hf hv rfl (fun _ => rfl)

/-- The refreshed cache is valid again (so refreshes can be chained). -/
theorem refreshIdx_valid {α : Type} {kind : String} {f : Snapshot → ObjId → α} (hf : LocalOn f)
    {c : Cache α} (hv : Cache.Valid kind f c) {s : Snapshot} {idx : SnapIndex}
    (hidx : idx = SnapIndex.of s) {fnew : ObjId → α} (hfn : ∀ x, fnew x = f s x) :
    Cache.Valid kind f (refreshIdx kind c s idx fnew).cache := by
  subst hidx
  intro en hen _
  simp only [refreshIdx, refreshWith, List.mem_map] at hen
  obtain ⟨r, ⟨id, hid, rfl⟩, rfl⟩ := hen
  simp only [refreshOne_id]
  exact refreshOne_val hv hfn (fun h => reuseOf_sound hf hid h)

theorem refresh_valid {α : Type} {kind : String} {f : Snapshot → ObjId → α} {c : Cache α}
    (hv : Cache.Valid kind f c) (hf : LocalOn f) (s : Snapshot) :
    Cache.Valid kind f (refresh kind f c s).cache :=
  refreshIdx_valid hf hv rfl (fun _ => rfl)

/-- Chained refreshes from an empty cache always give clean values. -/
theorem refresh_chain_values {α : Type} {kind : String} {f : Snapshot → ObjId → α}
    (hf : LocalOn f) (s₁ s₂ : Snapshot) :
    (refresh kind f (refresh kind f Cache.empty s₁).cache s₂).values = s₂.keys.map fun id => (id, f s₂ id) :=
  refresh_values (refresh_valid (Cache.valid_empty kind f) hf s₁) hf s₂

/-- With an empty cache every object is recomputed. -/
theorem refresh_nil_recomputed {α : Type} (kind : String) (f : Snapshot → ObjId → α) (s : Snapshot) :
    (refresh kind f Cache.empty s).recomputed = s.keys := by
  simp only [refresh, refreshIdx, refreshWith]
  have h1 : ∀ id, (refreshOne kind (fun id => ((Cache.empty : Cache α).index kind)[id]?)
      (reusable (reuseOf (Cache.empty : Cache α) s (SnapIndex.of s))) (f s) id).2 = true := by
    intro id; simp [refreshOne, Cache.index, Cache.empty]
  rw [List.filter_eq_self.2 (fun r hr => by
    obtain ⟨id, _, rfl⟩ := List.mem_map.1 hr; exact h1 id), List.map_map]
  conv => rhs; rw [← List.map_id s.keys]
  apply List.map_congr_left
  intro id _
  simp [refreshOne_id]

/-! ## Instances -/

/-- Type-check result of one object (`Check.checkObject`, the per-object part
of `Check.checkSnapshot`); `none` for absent ids. -/
def checkDef (s : Snapshot) (id : ObjId) : Option (Except Check.Diag Unit) :=
  (s.get? id).map (Check.checkObject s.toProgram id)

theorem checkDef_localOn : LocalOn checkDef := by
  intro s t id S hS hid hag
  unfold checkDef
  rw [← hag id hid]
  cases hget : s.get? id with
  | none => rfl
  | some o => simp only [Option.map_some, checkObject_local hS hag hid hget]

theorem checkDef_local : Local checkDef := checkDef_localOn.toLocal

/-- Inferred type of a definition's body (with no variables and no effects). -/
def inferDef (s : Snapshot) (id : ObjId) : Option (Except Check.Diag Ty) :=
  match s.get? id with
  | some (.defn dd) => some (Check.infer s.toProgram [] [] dd.body)
  | _ => none

theorem inferDef_localOn : LocalOn inferDef := by
  intro s t id S hS hid hag
  unfold inferDef
  rw [← hag id hid]
  cases hget : s.get? id with
  | none => rfl
  | some o =>
    cases o with
    | defn dd =>
      have hb : Expr.refs dd.body ⊆ S := fun x hx =>
        hS id hid x (by simp [Snapshot.depsOf, hget, SemObject.deps, hx])
      simp only [infer_local_snapshot hS hag hb (by simp [Ty.refsList] : Ty.refsList [] ⊆ S)]
    | _ => rfl

/-- Fuel-bounded evaluation of a definition's body by the reference machine. -/
def evalDef (fuel : Nat) (s : Snapshot) (id : ObjId) : Option (Outcome × Nat) :=
  match s.get? id with
  | some (.defn dd) => some (run s.toProgram fuel (Config.start dd.body))
  | _ => none

theorem evalDef_localOn (fuel : Nat) : LocalOn (evalDef fuel) := by
  intro s t id S hS hid hag
  unfold evalDef
  rw [← hag id hid]
  cases hget : s.get? id with
  | none => rfl
  | some o =>
    cases o with
    | defn dd =>
      have hb : Expr.refs dd.body ⊆ S := fun x hx =>
        hS id hid x (by simp [Snapshot.depsOf, hget, SemObject.deps, hx])
      have hc : Config.refs (Config.start dd.body) ⊆ S := by
        simpa [Config.start, Config.refs, Value.refsList, Frame.refsK] using hb
      simp only [run_local_snapshot hS hag hc fuel]
    | _ => rfl

/-- `checkDef` through the snapshot index. -/
def checkDefIdx (idx : SnapIndex) (id : ObjId) : Option (Except Check.Diag Unit) :=
  match idx[id]? with
  | some o => some (Check.checkObject idx.toProgram id o)
  | none => none

theorem checkDefIdx_of (s : Snapshot) (id : ObjId) :
    checkDefIdx (SnapIndex.of s) id = checkDef s id := by
  simp only [checkDefIdx, checkDef, SnapIndex.get?_of, SnapIndex.toProgram_of]
  cases s.get? id <;> rfl

/-- The type-check cache: the refresh runs the checker through a hash index of the snapshot. -/
def checkCache (c : Cache (Option (Except Check.Diag Unit))) (s : Snapshot) :
    Refresh (Option (Except Check.Diag Unit)) :=
  let idx := SnapIndex.of s
  refreshIdx "check" c s idx (checkDefIdx idx)

/-- Incremental type checking equals clean per-object checking. -/
theorem checkCache_values {c : Cache (Option (Except Check.Diag Unit))}
    (hv : Cache.Valid "check" checkDef c) (s : Snapshot) :
    (checkCache c s).values = s.keys.map fun id => (id, checkDef s id) :=
  refreshIdx_values checkDef_localOn hv rfl (fun x => checkDefIdx_of s x)

/-- Generic artifact caches (IR, compiled code, documentation, …): any
derivation proven `LocalOn` gets incremental = clean. -/
theorem artifactCache_values {α : Type} (kind : String) {f : Snapshot → ObjId → α}
    (hf : LocalOn f) {c : Cache α} (hv : Cache.Valid kind f c) (s : Snapshot) :
    (refresh kind f c s).values = s.keys.map fun id => (id, f s id) :=
  refresh_values hv hf s

end Noema.Incr

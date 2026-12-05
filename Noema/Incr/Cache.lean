import Noema.Incr.Local
import Noema.Graph.Hash
import Noema.Rev.Snap
/-!
# Content-addressed derivation cache

A derived artifact of an object (type-check result, IR, compiled code, docs…)
is computed from the *restricted snapshot* of the object: the entries of `s`
whose ids lie in the dependency closure of `id` (`restrictedOf`).  A cache
entry records the canonical encoding of that restricted snapshot
(`closureBytes`) next to the value.

**The index is not the authority.**  An entry is looked up by
`(kind, id, objectKey s id)`, where `objectKey` is the content id of the object
itself (it does not depend on the closure, so it costs time linear in one
object).  A hit is accepted only if the entry's stored bytes equal the current
restricted snapshot's bytes (`refreshOne`); a clean run has no entries, so it
never computes a closure.  Because the canonical encoding is injective
(`Canon.encSnapshot_injective`), the correctness theorem `refresh_values` holds
**unconditionally** for every key function: no collision-freedom of SHA-256 is
assumed, and the key never enters the proofs.  The reuse predicate is exactly
"the stored closure bytes equal the current closure bytes", the same predicate
as before the index changed.  Stored closure bytes are a `Thunk`, so they are
computed only when a later run compares them.

For a *local* derivation `f` (its value for `id` depends only on the
restricted snapshot; `Local`, or the more convenient `LocalOn`), refreshing a
valid cache yields exactly the values of clean recomputation, whatever entries
the cache held (`refresh_values`), and leaves a valid cache (`refresh_valid`).
-/
namespace Noema.Incr

open Noema.Canon Noema.Hash

/-! ## Restricted snapshots and closure keys -/

/-- The entries of `s` whose ids are in `ids` (in `s`'s order, hence sorted
when `s` is well formed). -/
def restrict (s : Snapshot) (ids : List ObjId) : Snapshot :=
  ⟨s.entries.filter fun p => ids.contains p.1⟩

/-- The part of `s` that `id` depends on: its dependency closure. -/
def restrictedOf (s : Snapshot) (id : ObjId) : Snapshot := restrict s (s.closure [id])

/-- Canonical bytes of the restricted snapshot. -/
def closureBytes (s : Snapshot) (id : ObjId) : List UInt8 := encSnapshot (restrictedOf s id)

/-- Index of `id` in `s`: the content id (SHA-256 hex) of the object itself, or
`""` when `id` is absent.  It selects candidate entries only; reuse is decided
by `closureBytes` (`refreshOne`), so the index plays no part in correctness. -/
def objectKey (s : Snapshot) (id : ObjId) : String :=
  match s.get? id with
  | some o => (contentIdOf o).hex
  | none => ""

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
  lookup_filter_key ids x s.entries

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

/-- One cache entry: the key is an index; `bytes` (the canonical encoding of
the restricted snapshot the value was computed from) is the authority.  The
bytes are lazy: they are computed only when a later run compares them. -/
structure CacheEntry (α : Type) where
  kind : String
  id : ObjId
  key : String
  bytes : Thunk (List UInt8)
  val : α

/-- A cache: a map from `(kind, id, key)` to values. -/
abbrev Cache (α : Type) := List (CacheEntry α)

def Cache.find? {α : Type} (c : Cache α) (kind : String) (id : ObjId) (key : String) :
    Option (CacheEntry α) :=
  List.find? (fun en => en.kind == kind && en.id == id && en.key == key) c

/-- Every entry of kind `kind` holds `f` of some snapshot whose restricted
snapshot for the entry's id has exactly the entry's bytes. -/
def Cache.Valid {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α) : Prop :=
  ∀ en ∈ c, en.kind = kind → ∃ s', en.bytes.get = closureBytes s' en.id ∧ en.val = f s' en.id

theorem Cache.valid_nil {α : Type} (kind : String) (f : Snapshot → ObjId → α) :
    Cache.Valid kind f ([] : Cache α) := by
  intro en h; simp at h

/-- Compute (or reuse) the entry for `id`; the flag says whether `f` ran. -/
def refreshOne {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α) (s : Snapshot)
    (id : ObjId) : CacheEntry α × Bool :=
  let key := objectKey s id
  match c.find? kind id key with
  | some en =>
    if en.bytes.get == closureBytes s id then ({ kind, id, key, bytes := en.bytes, val := en.val }, false)
    else ({ kind, id, key, bytes := Thunk.mk fun _ => closureBytes s id, val := f s id }, true)
  | none => ({ kind, id, key, bytes := Thunk.mk fun _ => closureBytes s id, val := f s id }, true)

/-- Result of a refresh: values for every object, the new cache, and the ids
for which `f` was actually run. -/
structure Refresh (α : Type) where
  values : List (ObjId × α)
  cache : Cache α
  recomputed : List ObjId

/-- Assemble a refresh of kind `kind` from one step per object of `s` (`step id`
gives the entry for `id` and whether it was computed). -/
def refreshWith {α : Type} (kind : String) (c : Cache α) (s : Snapshot)
    (step : ObjId → CacheEntry α × Bool) : Refresh α :=
  let rs := s.keys.map step
  { values := rs.map fun r => (r.1.id, r.1.val)
    cache := rs.map Prod.fst ++ c.filter fun en => en.kind != kind
    recomputed := (rs.filter Prod.snd).map fun r => r.1.id }

/-- Recompute `f` for every object of `s`, reusing cache entries whose key
matches *and* whose stored bytes equal the current restricted snapshot. -/
def refresh {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α) (s : Snapshot) :
    Refresh α :=
  refreshWith kind c s (refreshOne kind f c s)

theorem refreshOne_id {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α)
    (s : Snapshot) (id : ObjId) : (refreshOne kind f c s id).1.id = id := by
  simp only [refreshOne]; split
  · split <;> rfl
  · rfl

theorem refreshOne_kind {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α)
    (s : Snapshot) (id : ObjId) : (refreshOne kind f c s id).1.kind = kind := by
  simp only [refreshOne]; split
  · split <;> rfl
  · rfl

theorem refreshOne_bytes {α : Type} (kind : String) (f : Snapshot → ObjId → α) (c : Cache α)
    (s : Snapshot) (id : ObjId) : (refreshOne kind f c s id).1.bytes.get = closureBytes s id := by
  simp only [refreshOne]; split
  · split
    · next hb => exact beq_iff_eq.mp hb
    · rfl
  · rfl

/-- **A reused value is the clean value.**  No hash property is used: a hit
is confirmed by comparing canonical bytes. -/
theorem refreshOne_val {α : Type} {kind : String} {f : Snapshot → ObjId → α} {c : Cache α}
    (hv : Cache.Valid kind f c) (hl : Local f) (s : Snapshot) (id : ObjId) :
    (refreshOne kind f c s id).1.val = f s id := by
  simp only [refreshOne]
  split
  · next en hfind =>
    split
    · next hb =>
      simp only
      have hmem : en ∈ c := List.mem_of_find?_eq_some hfind
      have hp := List.find?_some hfind
      simp only [Bool.and_eq_true, beq_iff_eq] at hp
      obtain ⟨⟨hk, hid⟩, _⟩ := hp
      obtain ⟨s', hbytes, hval⟩ := hv en hmem hk
      rw [hid] at hbytes hval
      have heq : closureBytes s' id = closureBytes s id := by
        rw [← hbytes]; exact beq_iff_eq.mp hb
      have hr : restrictedOf s' id = restrictedOf s id := encSnapshot_injective heq
      rw [hval, hl s' s id hr]
    · rfl
  · rfl

/-- **Incremental = clean**: for a local `f` and any valid cache (in
particular any set of previously computed entries, or none), the refreshed
values are exactly those of recomputing `f` for every object from scratch.
Holds without assuming SHA-256 is collision free. -/
theorem refresh_values {α : Type} {kind : String} {f : Snapshot → ObjId → α} {c : Cache α}
    (hv : Cache.Valid kind f c) (hl : Local f) (s : Snapshot) :
    (refresh kind f c s).values = s.keys.map fun id => (id, f s id) := by
  simp only [refresh, refreshWith, List.map_map]
  apply List.map_congr_left
  intro id _
  simp [refreshOne_id, refreshOne_val hv hl]

/-- The refreshed cache is valid again (so refreshes can be chained). -/
theorem refresh_valid {α : Type} {kind : String} {f : Snapshot → ObjId → α} {c : Cache α}
    (hv : Cache.Valid kind f c) (hl : Local f) (s : Snapshot) :
    Cache.Valid kind f (refresh kind f c s).cache := by
  intro en hen hk
  simp only [refresh, refreshWith, List.mem_append, List.mem_map, List.mem_filter] at hen
  rcases hen with ⟨r, ⟨id, _, rfl⟩, rfl⟩ | ⟨_, hne⟩
  · refine ⟨s, ?_, ?_⟩
    · rw [refreshOne_bytes, refreshOne_id]
    · rw [refreshOne_val hv hl, refreshOne_id]
  · simp [hk] at hne

/-- Chained refreshes from an empty cache always give clean values. -/
theorem refresh_chain_values {α : Type} {kind : String} {f : Snapshot → ObjId → α}
    (hl : Local f) (s₁ s₂ : Snapshot) :
    (refresh kind f (refresh kind f [] s₁).cache s₂).values = s₂.keys.map fun id => (id, f s₂ id) :=
  refresh_values (refresh_valid (Cache.valid_nil kind f) hl s₁) hl s₂

/-- With an empty cache every object is recomputed. -/
theorem refresh_nil_recomputed {α : Type} (kind : String) (f : Snapshot → ObjId → α) (s : Snapshot) :
    (refresh kind f [] s).recomputed = s.keys := by
  simp only [refresh, refreshWith]
  have h1 : ∀ id, (refreshOne kind f [] s id).2 = true := by
    intro id; simp [refreshOne, Cache.find?]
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

/-- The type-check cache. -/
def checkCache (c : Cache (Option (Except Check.Diag Unit))) (s : Snapshot) :
    Refresh (Option (Except Check.Diag Unit)) :=
  refresh "check" checkDef c s

/-- Incremental type checking equals clean per-object checking. -/
theorem checkCache_values {c : Cache (Option (Except Check.Diag Unit))}
    (hv : Cache.Valid "check" checkDef c) (s : Snapshot) :
    (checkCache c s).values = s.keys.map fun id => (id, checkDef s id) :=
  refresh_values hv checkDef_local s

/-- Generic artifact caches (IR, compiled code, documentation, …): any
derivation proven `LocalOn` gets incremental = clean. -/
theorem artifactCache_values {α : Type} (kind : String) {f : Snapshot → ObjId → α}
    (hf : LocalOn f) {c : Cache α} (hv : Cache.Valid kind f c) (s : Snapshot) :
    (refresh kind f c s).values = s.keys.map fun id => (id, f s id) :=
  refresh_values hv hf.toLocal s

end Noema.Incr

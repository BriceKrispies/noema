import Noema.Graph.Object
import Std.Data.HashSet
/-!
# Dependencies and impact analysis

Dependencies are *derived* from semantic objects: the identities an object
mentions.  Transitive closure and reverse (impact) analysis are computed by a
bounded fixpoint iteration.  Both results are proven to contain every
reachable identity (no unsound underestimation); if the iteration bound is hit
without reaching a fixpoint the analysis falls back to "everything", which is
a conservative overestimate.
-/
namespace Noema

/-- Direct dependencies of an identity in a snapshot (none if absent). -/
def Snapshot.depsOf (s : Snapshot) (id : ObjId) : List ObjId :=
  match s.get? id with
  | some o => o.deps
  | none => []

/-- `Reach s a b`: `b` is reachable from `a` through zero or more dependency edges. -/
inductive Reach (s : Snapshot) : ObjId → ObjId → Prop
  | refl : Reach s a a
  | step : b ∈ s.depsOf a → Reach s b c → Reach s a c

theorem Reach.trans {s : Snapshot} : Reach s a b → Reach s b c → Reach s a c := by
  intro h1 h2
  induction h1 with
  | refl => exact h2
  | step hb _ ih => exact .step hb (ih h2)

/-- Every identity mentioned anywhere in the snapshot, plus its keys. -/
def Snapshot.universe (s : Snapshot) : List ObjId :=
  s.entries.map Prod.fst ++ (s.entries.map fun p => p.2.deps).flatten

/-- One expansion round: add the direct dependencies of every member. -/
def expand (s : Snapshot) (S : List ObjId) : List ObjId :=
  (S ++ (S.map s.depsOf).flatten).eraseDups

/-- `S` is closed: every dependency of a member is a member. -/
def Closed (s : Snapshot) (S : List ObjId) : Prop := ∀ a ∈ S, ∀ b ∈ s.depsOf a, b ∈ S

def isClosedB (s : Snapshot) (S : List ObjId) : Bool := S.all fun a => (s.depsOf a).all fun b => S.contains b

theorem isClosedB_sound {s : Snapshot} {S : List ObjId} (h : isClosedB s S = true) : Closed s S := by
  intro a ha b hb
  simp [isClosedB, List.all_eq_true] at h
  exact h a ha b hb

/-- Bounded fixpoint iteration starting from `S`.  If the bound is reached
the result is `S ++ universe`, a closed superset (conservative). -/
def closureIter (s : Snapshot) : Nat → List ObjId → List ObjId
  | 0, S => S ++ s.universe
  | n + 1, S => if isClosedB s S then S else closureIter s n (expand s S)

/-- Transitive dependency closure of `roots` (roots included). -/
def Snapshot.closure (s : Snapshot) (roots : List ObjId) : List ObjId :=
  closureIter s (s.universe.length + 2) roots.eraseDups

theorem mem_expand_self {s : Snapshot} {S : List ObjId} {a : ObjId} (h : a ∈ S) : a ∈ expand s S := by
  simp [expand, List.mem_eraseDups, h]

theorem mem_of_lookup_eq_some {a : ObjId} {o : SemObject} :
    ∀ {l : List (ObjId × SemObject)}, l.lookup a = some o → (a, o) ∈ l
  | [], h => by simp [List.lookup] at h
  | (k, v) :: rest, h => by
    by_cases hk : a = k
    · subst hk; simp [List.lookup] at h; subst h; simp
    · have : (a == k) = false := by simp [hk]
      rw [List.lookup, this] at h
      exact List.mem_cons_of_mem _ (mem_of_lookup_eq_some h)

theorem mem_universe_of_dep {s : Snapshot} {a b : ObjId} (h : b ∈ s.depsOf a) : b ∈ s.universe := by
  unfold Snapshot.depsOf at h
  split at h
  · next o ho =>
    have hmem : (a, o) ∈ s.entries := Snapshot.mem_of_get? ho
    simp only [Snapshot.universe, List.mem_append, List.mem_flatten, List.mem_map]
    exact .inr ⟨o.deps, ⟨(a, o), hmem, rfl⟩, h⟩
  · simp at h

theorem closureIter_closed {s : Snapshot} : ∀ (n : Nat) (S : List ObjId), Closed s (closureIter s n S)
  | 0, S => fun _ _ _ hb => List.mem_append_right _ (mem_universe_of_dep hb)
  | n + 1, S => by
    simp only [closureIter]
    split
    · next h => exact isClosedB_sound h
    · exact closureIter_closed n _

theorem closureIter_superset {s : Snapshot} : ∀ (n : Nat) (S : List ObjId) (a : ObjId),
    a ∈ S → a ∈ closureIter s n S
  | 0, _, _, h => List.mem_append_left _ h
  | n + 1, S, a, h => by
    simp only [closureIter]
    split
    · exact h
    · exact closureIter_superset n _ a (mem_expand_self h)

/-- A closed set containing `a` contains everything reachable from `a`. -/
theorem Closed.reach {s : Snapshot} {S : List ObjId} (hS : Closed s S) {a b : ObjId}
    (ha : a ∈ S) (h : Reach s a b) : b ∈ S := by
  induction h with
  | refl => exact ha
  | step hb _ ih => exact ih (hS _ ha _ hb)

/-- **Dependency analysis soundness** (transitive closure correctness, no
underestimation): the closure of `roots` contains every identity reachable from
any root, including through cycles. -/
theorem Snapshot.closure_complete (s : Snapshot) (roots : List ObjId) {r b : ObjId}
    (hr : r ∈ roots) (h : Reach s r b) : b ∈ s.closure roots :=
  (closureIter_closed _ _).reach (closureIter_superset _ _ _ (by simp [List.mem_eraseDups, hr])) h

/-- The closure is closed under dependency. -/
theorem Snapshot.closure_closed (s : Snapshot) (roots : List ObjId) : Closed s (s.closure roots) :=
  closureIter_closed _ _

/-! ### Impact analysis: reverse reachability (WG-6436, WG-6473)

The impact of a change is the set of objects that reach a changed identity.  It is found from the snapshot's
reverse-dependency index (`Snapshot.dependents`): a worklist starts at the changed identities and adds, for
each identity taken from it, the objects that mention it.  The cost is the size of the impact set and its
edges, not the size of the snapshot.  If the worklist outlasts its budget (one step per object and per
changed identity, which every run fits), every identity of the snapshot is reported (a conservative
overestimate, as for `closureIter`).  A set with nothing changed is empty without any step. -/

/-- Take `a` into the set; if it was not in it, it joins the worklist. -/
def affIns (r : Std.HashSet ObjId × List ObjId) (a : ObjId) : Std.HashSet ObjId × List ObjId :=
  if r.1.contains a then r else (r.1.insert a, a :: r.2)

/-- Take the dependents of `y` into the set; the ones that were not in it join the worklist. -/
def affAdd (s : Snapshot) (y : ObjId) (st : Std.HashSet ObjId × List ObjId) : Std.HashSet ObjId × List ObjId :=
  (s.dependents y).foldl affIns st

/-- The worklist: take an identity, add its dependents; the set it stops with, or `none` out of budget. -/
def affProp (s : Snapshot) : Nat → List ObjId → Std.HashSet ObjId → Option (Std.HashSet ObjId)
  | _, [], A => some A
  | 0, _ :: _, _ => none
  | n + 1, y :: ws, A =>
    let r := affAdd s y (A, ws)
    affProp s n r.2 r.1

theorem affIns_spec (r : Std.HashSet ObjId × List ObjId) (a : ObjId) :
    (∀ x, r.1.contains x = true → (affIns r a).1.contains x = true) ∧
    (∀ x, x ∈ r.2 → x ∈ (affIns r a).2) ∧
    (affIns r a).1.contains a = true ∧
    (∀ x, (affIns r a).1.contains x = true → r.1.contains x = true ∨ x ∈ (affIns r a).2) := by
  unfold affIns
  by_cases h : r.1.contains a = true
  · have e : (if r.1.contains a then r else (r.1.insert a, a :: r.2)) = r := by simp [h]
    rw [e]
    exact ⟨fun x hx => hx, fun x hx => hx, h, fun x hx => Or.inl hx⟩
  · have e : (if r.1.contains a then r else (r.1.insert a, a :: r.2)) = (r.1.insert a, a :: r.2) := by simp [h]
    rw [e]
    refine ⟨?_, ?_, ?_, ?_⟩
    · intro x hx; simp [Std.HashSet.contains_insert, hx]
    · intro x hx; simp [hx]
    · simp [Std.HashSet.contains_insert]
    · intro x hx
      simp only [Std.HashSet.contains_insert, Bool.or_eq_true, beq_iff_eq] at hx
      rcases hx with rfl | hx
      · exact Or.inr (by simp)
      · exact Or.inl hx

theorem affFold_spec : ∀ (l : List ObjId) (st : Std.HashSet ObjId × List ObjId),
    (∀ x, st.1.contains x = true → (l.foldl affIns st).1.contains x = true) ∧
    (∀ x, x ∈ st.2 → x ∈ (l.foldl affIns st).2) ∧
    (∀ a ∈ l, (l.foldl affIns st).1.contains a = true) ∧
    (∀ x, (l.foldl affIns st).1.contains x = true → st.1.contains x = true ∨ x ∈ (l.foldl affIns st).2)
  | [], st => ⟨fun x h => h, fun x h => h, fun a h => by simp at h, fun x h => Or.inl h⟩
  | a :: l, st => by
    simp only [List.foldl_cons]
    obtain ⟨i1, i2, i3, i4⟩ := affIns_spec st a
    obtain ⟨f1, f2, f3, f4⟩ := affFold_spec l (affIns st a)
    refine ⟨fun x h => f1 x (i1 x h), fun x h => f2 x (i2 x h), ?_, ?_⟩
    · intro b hb
      rcases List.mem_cons.1 hb with rfl | hb
      · exact f1 _ i3
      · exact f3 b hb
    · intro x hx
      rcases f4 x hx with h | h
      · rcases i4 x h with h | h
        · exact Or.inl h
        · exact Or.inr (f2 x h)
      · exact Or.inr h

/-- The loop invariant: every member of the set is still on the worklist or has all its dependents in the
set. -/
def AffInv (s : Snapshot) (A : Std.HashSet ObjId) (ws : List ObjId) : Prop :=
  ∀ y, A.contains y = true → y ∈ ws ∨ ∀ a ∈ s.dependents y, A.contains a = true

theorem affProp_spec (s : Snapshot) : ∀ (n : Nat) (ws : List ObjId) (A B : Std.HashSet ObjId),
    AffInv s A ws → affProp s n ws A = some B →
    (∀ x, A.contains x = true → B.contains x = true) ∧ ∀ y, B.contains y = true → ∀ a ∈ s.dependents y, B.contains a = true
  | _, [], A, B, hinv, h => by
    simp only [affProp, Option.some.injEq] at h
    subst h
    exact ⟨fun x hx => hx, fun y hy => (hinv y hy).resolve_left (by simp)⟩
  | 0, _ :: _, A, B, _, h => by simp [affProp] at h
  | n + 1, y :: ws, A, B, hinv, h => by
    simp only [affProp] at h
    obtain ⟨f1, f2, f3, f4⟩ := affFold_spec (s.dependents y) (A, ws)
    have hinv' : AffInv s (affAdd s y (A, ws)).1 (affAdd s y (A, ws)).2 := by
      intro x hx
      rcases f4 x hx with h0 | h0
      · rcases hinv x h0 with h1 | h1
        · rcases List.mem_cons.1 h1 with rfl | h1
          · exact Or.inr (fun a ha => f3 a ha)
          · exact Or.inl (f2 x h1)
        · exact Or.inr (fun a ha => f1 a (h1 a ha))
      · exact Or.inl h0
    obtain ⟨g1, g2⟩ := affProp_spec s n _ _ B hinv' h
    exact ⟨fun x hx => g1 x (f1 x hx), g2⟩

/-- Reverse dependencies: objects in the snapshot that reach `changed` (this includes `changed` itself).
These are exactly the objects whose meaning may differ after changing `changed` (impact analysis).  They are
listed in identity order. -/
def Snapshot.affected (s : Snapshot) (changed : List ObjId) : List ObjId :=
  match changed with
  | [] => []
  | _ =>
    match affProp s (s.size + changed.length + 1) changed (Std.HashSet.ofList changed) with
    | some A => (A.toList.filter fun x => (s.get? x).isSome).mergeSort (fun a b => !decide (b < a))
    | none => s.entries.map Prod.fst

/-- **Impact analysis soundness**: if an object of the snapshot reaches a
changed identity, it is reported as affected. -/
theorem Snapshot.affected_complete (s : Snapshot) (changed : List ObjId) {id c : ObjId}
    (hid : id ∈ s.entries.map Prod.fst) (hc : c ∈ changed) (h : Reach s id c) :
    id ∈ s.affected changed := by
  unfold Snapshot.affected
  cases changed with
  | nil => simp at hc
  | cons c0 cs =>
    simp only
    split
    · next A hA =>
      have hinv : AffInv s (Std.HashSet.ofList (c0 :: cs)) (c0 :: cs) := by
        intro y hy
        left; simpa [Std.HashSet.contains_ofList] using hy
      obtain ⟨h1, h2⟩ := affProp_spec s _ _ _ A hinv hA
      have hcA : A.contains c = true := h1 c (by simpa [Std.HashSet.contains_ofList] using hc)
      have key : ∀ a b, Reach s a b → A.contains b = true → A.contains a = true := by
        intro a b hr
        induction hr with
        | refl => exact fun h => h
        | step hb _ ih =>
          intro hcb
          have hbA := ih hcb
          unfold Snapshot.depsOf at hb
          split at hb
          · next o ho =>
            exact h2 _ hbA _ ((s.mem_dependents _ _).2 ⟨o, ho, hb⟩)
          · simp at hb
      have hidA := key id c h hcA
      rw [List.mem_mergeSort]
      rw [List.mem_filter]
      refine ⟨?_, ?_⟩
      · exact Std.HashSet.mem_toList.2 (Std.HashSet.mem_iff_contains.2 hidA)
      · obtain ⟨⟨k, o⟩, hm, rfl⟩ := List.mem_map.1 hid
        simp only [Snapshot.get?_eq_lookup]
        simp
        exact ⟨o, hm⟩
    · exact hid

/-- Whether `op` is an object of the snapshot or mentioned by one (answered from the dependents index). -/
def Snapshot.hasRef (s : Snapshot) (op : ObjId) : Bool := (s.get? op).isSome || !(s.dependents op).isEmpty

theorem Snapshot.hasRef_iff (s : Snapshot) (op : ObjId) :
    s.hasRef op = true ↔ (∃ o, s.get? op = some o) ∨ ∃ k o, s.get? k = some o ∧ op ∈ o.deps := by
  unfold Snapshot.hasRef
  simp only [Bool.or_eq_true, Option.isSome_iff_ne_none, ne_eq, Bool.not_eq_true', List.isEmpty_eq_false_iff]
  constructor
  · rintro (h | h)
    · left; cases hg : s.get? op with
      | none => exact absurd hg h
      | some o => exact ⟨o, rfl⟩
    · right
      obtain ⟨k, hk⟩ := List.exists_mem_of_ne_nil _ h
      obtain ⟨o, ho, hd⟩ := (s.mem_dependents op k).1 hk
      exact ⟨k, o, ho, hd⟩
  · rintro (⟨o, ho⟩ | ⟨k, o, ho, hd⟩)
    · left; simp [ho]
    · right
      intro hn
      have := (s.mem_dependents op k).2 ⟨o, ho, hd⟩
      rw [hn] at this; simp at this

end Noema

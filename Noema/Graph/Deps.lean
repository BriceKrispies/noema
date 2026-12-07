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

mutual
/-- Identities referenced by a type. -/
def Ty.refs : Ty → List ObjId
  | .arrow a e b => Ty.refs a ++ e ++ Ty.refs b
  | .adt n args => n :: Ty.refsList args
  | .array t => Ty.refs t
  | _ => []
def Ty.refsList : List Ty → List ObjId
  | [] => []
  | t :: ts => Ty.refs t ++ Ty.refsList ts
end

/-- Identities a primitive refers to: the foreign object a foreign call names, and
the types an array primitive's element types mention. -/
def Prim.refs : Prim → List ObjId
  | .callForeign id _ _ => [id]
  | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t => Ty.refs t
  | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => Ty.refs t ++ Ty.refs s
  | .arrEmpty t => Ty.refs t
  | _ => []

mutual
/-- Identities referenced by an expression (definitions, types, effects,
foreign functions). -/
def Expr.refs : Expr → List ObjId
  | .var _ | .lit _ => []
  | .fn a e c b => Ty.refs a ++ e ++ Ty.refs c ++ Expr.refs b
  | .app f a => Expr.refs f ++ Expr.refs a
  | .letE v b => Expr.refs v ++ Expr.refs b
  | .ref d ts => d :: Ty.refsList ts
  | .con t ts _ args => t :: Ty.refsList ts ++ Expr.refsList args
  | .case s alts => Expr.refs s ++ Expr.refsList alts
  | .prim p args => Prim.refs p ++ Expr.refsList args
  | .ite c t e => Expr.refs c ++ Expr.refs t ++ Expr.refs e
  | .perform op a => op :: Expr.refs a
  | .fail ty _ => Ty.refs ty
def Expr.refsList : List Expr → List ObjId
  | [] => []
  | e :: es => Expr.refs e ++ Expr.refsList es
end

mutual
def PropExpr.refs : PropExpr → List ObjId
  | .holds e => Expr.refs e
  | .all ty b => Ty.refs ty ++ PropExpr.refs b
  | .obsEq a b => Expr.refs a ++ Expr.refs b
  | .imp a b => PropExpr.refs a ++ PropExpr.refs b
  | .and a b => PropExpr.refs a ++ PropExpr.refs b
end

def TransitionDecl.refs (t : TransitionDecl) : List ObjId :=
  Ty.refs t.param ++ t.eff ++ Expr.refs t.guard ++ Expr.refs t.update

/-- Direct dependencies of a semantic object. -/
def SemObject.deps : SemObject → List ObjId
  | .type d => (d.ctors.map fun c => Ty.refsList c.fields).flatten
  | .effect d => Ty.refs d.arg ++ Ty.refs d.res
  | .defn d => Ty.refs d.ty ++ Expr.refs d.body
  | .machine m => Ty.refs m.state ++ Expr.refs m.init ++ (m.transitions.map TransitionDecl.refs).flatten ++
      (m.invariants.map Expr.refs).flatten
  | .prop p => (match p.role with | .invariant m => [m] | _ => []) ++ PropExpr.refs p.stmt
  | .evidence e => [e.prop]
  | .resource r => [r.target]
  | .note t _ => [t]
  | .primitive d => Ty.refs d.ref.ty ++ Expr.refs d.ref.body ++
      (match d.fast with | some (.foreign id) => [id] | _ => [])
  -- a value depends on its declared type; the types of its constructors are reached through it
  -- (a value is used only after `DataVal.check` against that type), so the data is never scanned
  | .value d => Ty.refs d.ty
  | .foreign _ | .mir _ _ | .spirv _ | .tool _ | .cmdschema _ => []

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
    have hmem : (a, o) ∈ s.entries := mem_of_lookup_eq_some ho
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

/-! ### Impact analysis: reverse reachability (WG-6436)

The impact of a change is the set of objects that reach a changed identity.  It is found by growing the
set of affected identities from `changed`: one pass over the (identity, dependencies) pairs of the snapshot
adds every identity that has a dependency in the set, and passes repeat until one adds nothing.  A pass is
linear in the size of the dependency table, so the whole analysis costs one pass per level of dependency
depth, not (as the closure of every object would) a closure computation per object.  If the pass budget is
spent without reaching a fixpoint, every identity of the snapshot is reported (a conservative overestimate,
as for `closureIter`).  A set with nothing changed is empty without any pass. -/

/-- The direct dependencies of every entry. -/
def Snapshot.depTable (s : Snapshot) : List (ObjId × List ObjId) := s.entries.map fun e => (e.1, e.2.deps)

/-- One step of a pass: add `id` when one of its dependencies is in the set; the flag records growth. -/
def affStep (st : Std.HashSet ObjId × Bool) (e : ObjId × List ObjId) : Std.HashSet ObjId × Bool :=
  if !st.1.contains e.1 && e.2.any st.1.contains then (st.1.insert e.1, true) else st

/-- One pass over the dependency table. -/
def affPass (tbl : List (ObjId × List ObjId)) (A : Std.HashSet ObjId) : Std.HashSet ObjId × Bool :=
  tbl.foldl affStep (A, false)

/-- Passes until a fixpoint; with no budget left, every identity of the table. -/
def affIter (tbl : List (ObjId × List ObjId)) : Nat → Std.HashSet ObjId → Std.HashSet ObjId
  | 0, A => tbl.foldl (fun acc e => acc.insert e.1) A
  | n + 1, A =>
    let (A', grew) := affPass tbl A
    if grew then affIter tbl n A' else A'

theorem affStep_grew (e : ObjId × List ObjId) (A : Std.HashSet ObjId) :
    (affStep (A, true) e).2 = true := by
  unfold affStep; split <;> simp_all

theorem affStep_contains (st : Std.HashSet ObjId × Bool) (e : ObjId × List ObjId) (x : ObjId)
    (h : st.1.contains x = true) : (affStep st e).1.contains x = true := by
  unfold affStep
  split
  · simp [Std.HashSet.contains_insert, h]
  · exact h

theorem affFold_true : ∀ (tbl : List (ObjId × List ObjId)) (A : Std.HashSet ObjId),
    (tbl.foldl affStep (A, true)).2 = true
  | [], A => rfl
  | e :: tbl, A => by
    simp only [List.foldl_cons]
    have : affStep (A, true) e = ((affStep (A, true) e).1, true) := by
      refine Prod.ext rfl ?_
      exact affStep_grew e A
    rw [this]; exact affFold_true tbl _

theorem affFold_mono : ∀ (tbl : List (ObjId × List ObjId)) (A : Std.HashSet ObjId) (b : Bool) (x : ObjId),
    A.contains x = true → (tbl.foldl affStep (A, b)).1.contains x = true
  | [], A, b, x, h => h
  | e :: tbl, A, b, x, h => by
    simp only [List.foldl_cons]
    exact affFold_mono tbl _ _ x (affStep_contains (A, b) e x h)

/-- A pass that grows nothing leaves the set closed under "an entry with a dependency in the set is in it". -/
theorem affFold_closed : ∀ (tbl : List (ObjId × List ObjId)) (A : Std.HashSet ObjId),
    (tbl.foldl affStep (A, false)).2 = false → ∀ e ∈ tbl, e.2.any A.contains = true → A.contains e.1 = true
  | [], A, _, e, he, _ => by simp at he
  | e :: tbl, A, h, e', he', hany => by
    simp only [List.foldl_cons] at h
    by_cases hc : (!A.contains e.1 && e.2.any A.contains) = true
    · exfalso
      have : affStep (A, false) e = (A.insert e.1, true) := by simp [affStep, hc]
      rw [this] at h
      have := affFold_true tbl (A.insert e.1)
      simp [this] at h
    · have hs : affStep (A, false) e = (A, false) := by simp [affStep, hc]
      rw [hs] at h
      rcases List.mem_cons.1 he' with rfl | hm
      · by_cases hx : A.contains e'.1 = true
        · exact hx
        · exfalso; apply hc; simp [hx, hany]
      · exact affFold_closed tbl A h e' hm hany

/-- A pass that grows nothing returns its starting set. -/
theorem affFold_same : ∀ (tbl : List (ObjId × List ObjId)) (A : Std.HashSet ObjId),
    (tbl.foldl affStep (A, false)).2 = false → (tbl.foldl affStep (A, false)).1 = A
  | [], A, _ => rfl
  | e :: tbl, A, h => by
    simp only [List.foldl_cons] at h ⊢
    by_cases hc : (!A.contains e.1 && e.2.any A.contains) = true
    · exfalso
      have : affStep (A, false) e = (A.insert e.1, true) := by simp [affStep, hc]
      rw [this] at h
      have := affFold_true tbl (A.insert e.1)
      simp [this] at h
    · have hs : affStep (A, false) e = (A, false) := by simp [affStep, hc]
      rw [hs] at h ⊢
      exact affFold_same tbl A h

/-- What a fixpoint run returns: it contains the starting set and is closed under "an entry with a
dependency in the set is in the set". -/
theorem affIter_spec (tbl : List (ObjId × List ObjId)) : ∀ (n : Nat) (A : Std.HashSet ObjId),
    (∀ x, A.contains x = true → (affIter tbl n A).contains x = true) ∧
    (∀ e ∈ tbl, e.2.any (affIter tbl n A).contains = true → (affIter tbl n A).contains e.1 = true)
  | 0, A => by
    have h1 : ∀ (l : List (ObjId × List ObjId)) (B : Std.HashSet ObjId), ∀ x, B.contains x = true →
        (l.foldl (fun acc e => acc.insert e.1) B).contains x = true := by
      intro l; induction l with
      | nil => intro B x h; exact h
      | cons e l ih => intro B x h; exact ih _ x (by simp [Std.HashSet.contains_insert, h])
    have h2 : ∀ (l : List (ObjId × List ObjId)) (B : Std.HashSet ObjId), ∀ e ∈ l,
        (l.foldl (fun acc e => acc.insert e.1) B).contains e.1 = true := by
      intro l; induction l with
      | nil => intro B e he; simp at he
      | cons e l ih =>
        intro B e' he'
        simp only [List.foldl_cons]
        rcases List.mem_cons.1 he' with rfl | hm
        · exact h1 l _ _ (by simp [Std.HashSet.contains_insert])
        · exact ih _ e' hm
    exact ⟨fun x h => h1 tbl A x h, fun e he _ => h2 tbl A e he⟩
  | n + 1, A => by
    unfold affIter
    generalize hp : affPass tbl A = p
    obtain ⟨A', grew⟩ := p
    have hpp : tbl.foldl affStep (A, false) = (A', grew) := hp
    have hmono : ∀ x, A.contains x = true → A'.contains x = true := by
      intro x hx
      have := affFold_mono tbl A false x hx
      rw [hpp] at this; exact this
    cases grew with
    | true =>
      simp only [↓reduceIte]
      obtain ⟨ih1, ih2⟩ := affIter_spec tbl n A'
      exact ⟨fun x h => ih1 x (hmono x h), ih2⟩
    | false =>
      simp only [Bool.false_eq_true, ↓reduceIte]
      have hsame := affFold_same tbl A (by rw [hpp])
      rw [hpp] at hsame
      simp only at hsame
      subst hsame
      refine ⟨hmono, ?_⟩
      exact affFold_closed tbl A' (by rw [hpp])

/-- Reverse dependencies: objects in the snapshot that reach `changed` (this includes `changed` itself).
These are exactly the objects whose meaning may differ after changing `changed` (impact analysis). -/
def Snapshot.affected (s : Snapshot) (changed : List ObjId) : List ObjId :=
  match changed with
  | [] => []
  | _ =>
    let tbl := s.depTable
    let A := affIter tbl (tbl.length + 1) (Std.HashSet.ofList changed)
    (s.entries.map Prod.fst).filter A.contains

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
    rw [List.mem_filter]
    refine ⟨hid, ?_⟩
    obtain ⟨h1, h2⟩ := affIter_spec s.depTable (s.depTable.length + 1) (Std.HashSet.ofList (c0 :: cs))
    have hcA : (Std.HashSet.ofList (c0 :: cs)).contains c = true := by
      simpa [Std.HashSet.contains_ofList] using hc
    have key : ∀ a b, Reach s a b → (affIter s.depTable (s.depTable.length + 1)
        (Std.HashSet.ofList (c0 :: cs))).contains b = true → (affIter s.depTable (s.depTable.length + 1)
        (Std.HashSet.ofList (c0 :: cs))).contains a = true := by
      intro a b hr
      induction hr with
      | refl => exact fun h => h
      | step hb _ ih =>
        intro hcb
        have hbA := ih hcb
        unfold Snapshot.depsOf at hb
        split at hb
        · next o ho =>
          have hmem : (_, o) ∈ s.entries := mem_of_lookup_eq_some ho
          apply h2 (_, o.deps) (by simp only [Snapshot.depTable, List.mem_map]; exact ⟨_, hmem, rfl⟩)
          rw [List.any_eq_true]
          exact ⟨_, hb, hbA⟩
        · simp at hb
    simpa using key id c h (h1 c hcA)

end Noema

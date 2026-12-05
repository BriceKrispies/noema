import Noema.Graph.Object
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

/-- Reverse dependencies: objects in the snapshot whose closure meets `changed`.
These are exactly the objects whose meaning may differ after changing
`changed` (impact analysis). -/
def Snapshot.affected (s : Snapshot) (changed : List ObjId) : List ObjId :=
  (s.entries.map Prod.fst).filter fun id => (s.closure [id]).any fun x => changed.contains x

/-- **Impact analysis soundness**: if an object of the snapshot reaches a
changed identity, it is reported as affected. -/
theorem Snapshot.affected_complete (s : Snapshot) (changed : List ObjId) {id c : ObjId}
    (hid : id ∈ s.entries.map Prod.fst) (hc : c ∈ changed) (h : Reach s id c) :
    id ∈ s.affected changed := by
  unfold Snapshot.affected
  rw [List.mem_filter]
  refine ⟨hid, ?_⟩
  rw [List.any_eq_true]
  exact ⟨c, s.closure_complete [id] (by simp) h, by simp [hc]⟩

end Noema

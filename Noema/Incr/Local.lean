import Noema.Core.Check
import Noema.Core.Machine
import Noema.Graph.Deps
/-!
# Dependency-local semantics

The incremental engine (`Noema.Incr.Cache`, `Noema.Incr.Plan`) reuses results
computed for an object as long as the part of the snapshot the object depends
on is unchanged.  This module proves that this is sound for the kernel's two
meanings of an expression:

* **type checking** (`Check.infer`): `infer_local` — if two programs agree on a
  set `S` of identities that contains the references of the expression and of
  the context, and `S` is closed under the *type-level* dependencies of the
  first program (`Program.TyClosed`), inference gives the same result.
  Note the closure condition is genuinely needed: `case (ref d []) alts` looks
  up the algebraic type named in `d`'s declared type, which is not among the
  expression's own references.
* **execution** (`run`): `run_local` — if two programs agree on the
  definitions in `S`, `S` is closed under definition bodies of the first
  program (`Program.BodyClosed`) and the configuration mentions only
  identities in `S` (`Config.refs`), fuel-bounded execution is identical for
  every fuel.  `run_refs` shows execution stays inside `S` (including the
  continuation of an effect request), so resumption is local too.

Snapshot-level corollaries use `Snapshot.closure`, which is closed
(`Snapshot.closure_closed`) and contains its roots (`closure_complete`):
`infer_closure_local`, `run_start_local`, `checkObject_local`.
-/
namespace Noema

namespace Incr

theorem flatMap_subset {α β : Type} {f : α → List β} {l : List α} {S : List β} :
    l.flatMap f ⊆ S ↔ ∀ x ∈ l, f x ⊆ S := by
  induction l with
  | nil => simp
  | cons a l ih => simp [List.flatMap_cons, List.append_subset, ih]

end Incr

open Incr

/-! ## Reference lists as flat maps -/

theorem Ty.refsList_eq : (ts : List Ty) → Ty.refsList ts = ts.flatMap Ty.refs
  | [] => rfl
  | t :: ts => by simp [Ty.refsList, Ty.refsList_eq ts]

theorem Expr.refsList_eq : (es : List Expr) → Expr.refsList es = es.flatMap Expr.refs
  | [] => rfl
  | e :: es => by simp [Expr.refsList, Expr.refsList_eq es]

/-! ## References under type substitution -/

mutual
/-- Substituting types whose references lie in `S` into a type whose
references lie in `S` stays in `S`. -/
theorem Ty.refs_subst_sub {S : List ObjId} {σ : List Ty} (hσ : Ty.refsList σ ⊆ S) :
    (t : Ty) → Ty.refs t ⊆ S → Ty.refs (t.subst σ) ⊆ S
  | .int, _ | .bool, _ | .str, _ | .unit, _ | .u64, _ | .u8, _ | .u16, _ | .u32, _ | .i32, _
  | .i64, _ | .i8, _ | .i16, _ | .u128, _ | .i128, _ | .char, _
  | .f32, _ | .f64, _ | .bytes, _ => by simp [Ty.subst, Ty.refs]
  | .tvar i, _ => by
      simp only [Ty.subst, List.getD_eq_getElem?_getD]
      cases h : σ[i]? with
      | none => simp [Ty.refs]
      | some t =>
        rw [Ty.refsList_eq, flatMap_subset] at hσ
        simpa using hσ t (List.mem_of_getElem? h)
  | .array a, h => by
      simp only [Ty.refs] at h
      simp only [Ty.subst, Ty.refs]
      exact Ty.refs_subst_sub hσ a h
  | .arrow a e b, h => by
      simp only [Ty.refs, List.append_subset] at h
      simp only [Ty.subst, Ty.refs, List.append_subset]
      exact ⟨⟨Ty.refs_subst_sub hσ a h.1.1, h.1.2⟩, Ty.refs_subst_sub hσ b h.2⟩
  | .adt n args, h => by
      simp only [Ty.refs, List.cons_subset] at h
      simp only [Ty.subst, Ty.refs, List.cons_subset]
      exact ⟨h.1, Ty.refsList_substList_sub hσ args h.2⟩
theorem Ty.refsList_substList_sub {S : List ObjId} {σ : List Ty} (hσ : Ty.refsList σ ⊆ S) :
    (ts : List Ty) → Ty.refsList ts ⊆ S → Ty.refsList (Ty.substList σ ts) ⊆ S
  | [], _ => by simp [Ty.substList, Ty.refsList]
  | t :: ts, h => by
      simp only [Ty.refsList, List.append_subset] at h
      simp only [Ty.substList, Ty.refsList, List.append_subset]
      exact ⟨Ty.refs_subst_sub hσ t h.1, Ty.refsList_substList_sub hσ ts h.2⟩
end

/-- `Ty.refs (t.subst σ) ⊆ Ty.refs t ++ Ty.refsList σ`. -/
theorem Ty.refs_subst (σ : List Ty) (t : Ty) : Ty.refs (t.subst σ) ⊆ Ty.refs t ++ Ty.refsList σ :=
  Ty.refs_subst_sub (List.subset_append_right _ _) t (List.subset_append_left _ _)

theorem Prim.refs_substTy_sub {S : List ObjId} {σ : List Ty} (hσ : Ty.refsList σ ⊆ S) (p : Prim)
    (h : Prim.refs p ⊆ S) : Prim.refs (p.substTy σ) ⊆ S := by
  cases p <;> simp only [Prim.refs, Prim.substTy, List.append_subset] at h ⊢ <;>
    first | exact h | exact ⟨Ty.refs_subst_sub hσ _ h.1, Ty.refs_subst_sub hσ _ h.2⟩ | exact Ty.refs_subst_sub hσ _ h

mutual
theorem Expr.refs_substTy_sub {S : List ObjId} {σ : List Ty} (hσ : Ty.refsList σ ⊆ S) :
    (e : Expr) → Expr.refs e ⊆ S → Expr.refs (e.substTy σ) ⊆ S
  | .var _, _ | .lit _, _ => by simp [Expr.substTy, Expr.refs]
  | .fn a l c b, h => by
      simp only [Expr.refs, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.append_subset]
      exact ⟨⟨⟨Ty.refs_subst_sub hσ a h.1.1.1, h.1.1.2⟩, Ty.refs_subst_sub hσ c h.1.2⟩,
        Expr.refs_substTy_sub hσ b h.2⟩
  | .app f a, h => by
      simp only [Expr.refs, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.append_subset]
      exact ⟨Expr.refs_substTy_sub hσ f h.1, Expr.refs_substTy_sub hσ a h.2⟩
  | .letE v b, h => by
      simp only [Expr.refs, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.append_subset]
      exact ⟨Expr.refs_substTy_sub hσ v h.1, Expr.refs_substTy_sub hσ b h.2⟩
  | .ref d ts, h => by
      simp only [Expr.refs, List.cons_subset] at h
      simp only [Expr.substTy, Expr.refs, List.cons_subset]
      exact ⟨h.1, Ty.refsList_substList_sub hσ ts h.2⟩
  | .con t ts k args, h => by
      simp only [Expr.refs, List.cons_subset, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.cons_subset, List.append_subset]
      exact ⟨⟨h.1.1, Ty.refsList_substList_sub hσ ts h.1.2⟩, Expr.refsList_substTyList_sub hσ args h.2⟩
  | .case s alts, h => by
      simp only [Expr.refs, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.append_subset]
      exact ⟨Expr.refs_substTy_sub hσ s h.1, Expr.refsList_substTyList_sub hσ alts h.2⟩
  | .prim p args, h => by
      simp only [Expr.refs, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.append_subset]
      exact ⟨Prim.refs_substTy_sub hσ p h.1, Expr.refsList_substTyList_sub hσ args h.2⟩
  | .ite c t e, h => by
      simp only [Expr.refs, List.append_subset] at h
      simp only [Expr.substTy, Expr.refs, List.append_subset]
      exact ⟨⟨Expr.refs_substTy_sub hσ c h.1.1, Expr.refs_substTy_sub hσ t h.1.2⟩,
        Expr.refs_substTy_sub hσ e h.2⟩
  | .perform op a, h => by
      simp only [Expr.refs, List.cons_subset] at h
      simp only [Expr.substTy, Expr.refs, List.cons_subset]
      exact ⟨h.1, Expr.refs_substTy_sub hσ a h.2⟩
  | .fail ty _, h => by
      simp only [Expr.refs] at h
      simp only [Expr.substTy, Expr.refs]
      exact Ty.refs_subst_sub hσ ty h
theorem Expr.refsList_substTyList_sub {S : List ObjId} {σ : List Ty} (hσ : Ty.refsList σ ⊆ S) :
    (es : List Expr) → Expr.refsList es ⊆ S → Expr.refsList (Expr.substTyList σ es) ⊆ S
  | [], _ => by simp [Expr.substTyList, Expr.refsList]
  | e :: es, h => by
      simp only [Expr.refsList, List.append_subset] at h
      simp only [Expr.substTyList, Expr.refsList, List.append_subset]
      exact ⟨Expr.refs_substTy_sub hσ e h.1, Expr.refsList_substTyList_sub hσ es h.2⟩
end

/-- **Type instantiation adds only the references of the type arguments**:
`Expr.refs (e.substTy σ) ⊆ Expr.refs e ++ Ty.refsList σ`. -/
theorem Expr.refs_substTy (σ : List Ty) (e : Expr) :
    Expr.refs (e.substTy σ) ⊆ Expr.refs e ++ Ty.refsList σ :=
  Expr.refs_substTy_sub (List.subset_append_right _ _) e (List.subset_append_left _ _)

/-! ## Agreement and closedness of programs -/

/-- `P` and `Q` have the same declarations for every identity in `S`. -/
def Program.agreeOn (P Q : Program) (S : List ObjId) : Prop :=
  ∀ id ∈ S, P.def? id = Q.def? id ∧ P.type? id = Q.type? id ∧ P.eff? id = Q.eff? id

/-- `S` is closed under the type-level dependencies of `P`: declared types of
definitions, constructor field types and effect signatures of members only
mention members. -/
structure Program.TyClosed (P : Program) (S : List ObjId) : Prop where
  def_ty : ∀ d ∈ S, ∀ dd, P.def? d = some dd → Ty.refs dd.ty ⊆ S
  type_fields : ∀ t ∈ S, ∀ td, P.type? t = some td → ∀ c ∈ td.ctors, Ty.refsList c.fields ⊆ S
  eff_sig : ∀ op ∈ S, ∀ sig, P.eff? op = some sig → Ty.refs sig.arg ⊆ S ∧ Ty.refs sig.res ⊆ S

/-- `S` is closed under the bodies of the definitions of `P` it contains. -/
def Program.BodyClosed (P : Program) (S : List ObjId) : Prop :=
  ∀ d ∈ S, ∀ dd, P.def? d = some dd → Expr.refs dd.body ⊆ S

theorem Snapshot.toProgram_def? {s : Snapshot} {d : DefId} {dd : DefDecl}
    (h : s.toProgram.def? d = some dd) : ∃ o, s.get? d = some o ∧ o.asDef = .defn dd := by
  simp only [Snapshot.toProgram] at h
  split at h
  · rename_i dd' hg; simp only [Option.some.injEq] at h; subst h; exact ⟨_, hg, rfl⟩
  · rename_i p hg; simp only [Option.some.injEq] at h; subst h; exact ⟨_, hg, rfl⟩
  · simp at h

/-- The references of a definition seen through an object lie in the object's dependencies. -/
theorem Snapshot.def?_deps {s : Snapshot} {d : DefId} {dd : DefDecl}
    (h : s.toProgram.def? d = some dd) : Ty.refs dd.ty ++ Expr.refs dd.body ⊆ s.depsOf d := by
  obtain ⟨o, hg, ho⟩ := Snapshot.toProgram_def? h
  intro x hx
  simp only [Snapshot.depsOf, hg]
  cases o <;> simp only [SemObject.asDef, reduceCtorEq] at ho
  · simp only [SemObject.defn.injEq] at ho; subst ho; simpa [SemObject.deps] using hx
  · simp only [SemObject.defn.injEq] at ho; subst ho; simp [SemObject.deps] at hx ⊢; rcases hx with hx | hx <;> simp [hx]

theorem Snapshot.toProgram_type? {s : Snapshot} {t : TypeId} {td : TypeDecl}
    (h : s.toProgram.type? t = some td) : s.get? t = some (.type td) := by
  simp only [Snapshot.toProgram] at h
  split at h <;> simp_all

theorem Snapshot.toProgram_eff? {s : Snapshot} {op : EffId} {sig : EffDecl}
    (h : s.toProgram.eff? op = some sig) : s.get? op = some (.effect sig) := by
  simp only [Snapshot.toProgram] at h
  split at h <;> simp_all

/-- A dependency-closed set of a snapshot is type-closed for its program. -/
theorem Closed.tyClosed {s : Snapshot} {S : List ObjId} (hS : Closed s S) : s.toProgram.TyClosed S where
  def_ty d hd dd hdd := by
    intro x hx
    exact hS d hd x (Snapshot.def?_deps hdd (by simp [hx]))
  type_fields t ht td htd c hc := by
    intro x hx
    apply hS t ht x
    simp only [Snapshot.depsOf, Snapshot.toProgram_type? htd, SemObject.deps]
    exact List.mem_flatten.2 ⟨_, List.mem_map.2 ⟨c, hc, rfl⟩, hx⟩
  eff_sig op hop sig hsig := by
    constructor
    · intro x hx
      exact hS op hop x (by simp [Snapshot.depsOf, Snapshot.toProgram_eff? hsig, SemObject.deps, hx])
    · intro x hx
      exact hS op hop x (by simp [Snapshot.depsOf, Snapshot.toProgram_eff? hsig, SemObject.deps, hx])

/-- A dependency-closed set of a snapshot is body-closed for its program. -/
theorem Closed.bodyClosed {s : Snapshot} {S : List ObjId} (hS : Closed s S) : s.toProgram.BodyClosed S := by
  intro d hd dd hdd x hx
  exact hS d hd x (Snapshot.def?_deps hdd (by simp [hx]))

/-- Snapshots with the same objects on `S` give programs agreeing on `S`. -/
theorem Snapshot.agreeOn_of_get {s t : Snapshot} {S : List ObjId}
    (h : ∀ x ∈ S, s.get? x = t.get? x) : s.toProgram.agreeOn t.toProgram S := by
  intro x hx
  simp [Snapshot.toProgram, h x hx]

/-! ## Type checking is local -/

theorem Lit.ty_refs (l : Lit) : Ty.refs l.ty = [] := by cases l <;> rfl

theorem Ty.refs_of_isBase (t : Ty) (h : t.isBase = true) : Ty.refs t = [] := by
  cases t <;> simp_all [Ty.isBase, Ty.refs]

theorem Prim.sig_res_refs (p : Prim) : Ty.refs p.sig.2 ⊆ Prim.refs p := by
  cases p with
  | callForeign id ps r =>
    simp only [Prim.sig]; split
    · next h => simp only [Bool.and_eq_true] at h; simp [Ty.refs_of_isBase _ h.2]
    · simp [Ty.refs]
  | _ => simp [Prim.sig, Prim.refs, Ty.refs, Ty.refs_of_isBase]

theorem Prim.sig_refs (p : Prim) (hp : p.arrOp? = none) : Ty.refs p.sig.2 = [] :=
  Ty.refs_of_isBase _ (Prim.sig_res_base p hp)

theorem refsList_cons_sub {S : List ObjId} {A : Ty} {Γ : List Ty} (hA : Ty.refs A ⊆ S)
    (hΓ : Ty.refsList Γ ⊆ S) : Ty.refsList (A :: Γ) ⊆ S := by
  simp only [Ty.refsList, List.append_subset]; exact ⟨hA, hΓ⟩

theorem refsList_append_rev_sub {S : List ObjId} {fs Γ : List Ty} (hfs : Ty.refsList fs ⊆ S)
    (hΓ : Ty.refsList Γ ⊆ S) : Ty.refsList (fs.reverse ++ Γ) ⊆ S := by
  rw [Ty.refsList_eq, flatMap_subset]
  rw [Ty.refsList_eq, flatMap_subset] at hfs hΓ
  intro x hx
  rcases List.mem_append.1 hx with h | h
  · exact hfs x (List.mem_reverse.1 h)
  · exact hΓ x h

theorem inst_refs_sub {S : List ObjId} {P : Program} (hc : P.TyClosed S) {t : TypeId} {td : TypeDecl}
    (ht : t ∈ S) (htd : P.type? t = some td) {targs : List Ty} (hta : Ty.refsList targs ⊆ S) :
    ∀ fs ∈ td.ctors.map (·.inst targs), Ty.refsList fs ⊆ S := by
  intro fs hfs
  rcases List.mem_map.1 hfs with ⟨c, hc', rfl⟩
  exact Ty.refsList_substList_sub hta c.fields (hc.type_fields t ht td htd c hc')

section
variable {P Q : Program} {S : List ObjId}

mutual
/-- Every type `infer` returns only mentions identities in a type-closed `S`
containing the references of the expression and of the context. -/
theorem infer_refs (hc : P.TyClosed S) : (e : Expr) → ∀ {Γ E τ},
    Expr.refs e ⊆ S → Ty.refsList Γ ⊆ S → Check.infer P Γ E e = .ok τ → Ty.refs τ ⊆ S
  | .var i, Γ, E, τ, _, hΓ, h => by
    simp only [Check.infer] at h
    split at h
    · next t ht =>
      simp only [Except.ok.injEq] at h; subst h
      rw [Ty.refsList_eq, flatMap_subset] at hΓ
      exact hΓ _ (List.mem_of_getElem? ht)
    · simp at h
  | .lit l, Γ, E, τ, _, _, h => by
    simp only [Check.infer, Except.ok.injEq] at h; subst h; simp [Lit.ty_refs]
  | .fn dom L cod body, Γ, E, τ, he, _, h => by
    simp only [Check.infer] at h
    split at h
    · simp at h
    · split at h
      · simp only [Except.ok.injEq] at h; subst h
        simp only [Expr.refs, List.append_subset] at he
        simp only [Ty.refs, List.append_subset]
        exact ⟨⟨he.1.1.1, he.1.1.2⟩, he.1.2⟩
      · simp at h
  | .app f a, Γ, E, τ, he, hΓ, h => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · rename_i A L B hf
      split at h
      · simp at h
      · split at h
        · split at h
          · simp only [Except.ok.injEq] at h; subst h
            have := infer_refs hc f he.1 hΓ hf
            simp only [Ty.refs, List.append_subset] at this
            exact this.2
          · simp at h
        · simp at h
    · simp at h
  | .letE v b, Γ, E, τ, he, hΓ, h => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · rename_i A hv
      exact infer_refs hc b he.2 (refsList_cons_sub (infer_refs hc v he.1 hΓ hv) hΓ) h
  | .ref d targs, Γ, E, τ, he, _, h => by
    simp only [Expr.refs, List.cons_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · rename_i dd hd
      split at h
      · simp only [Except.ok.injEq] at h; subst h
        exact Ty.refs_subst_sub he.2 dd.ty (hc.def_ty d he.1 dd hd)
      · simp at h
  | .con t targs k args, Γ, E, τ, he, _, h => by
    simp only [Expr.refs, List.cons_subset, List.append_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · split at h
      · split at h
        · simp at h
        · split at h
          · split at h
            · simp at h
            · simp only [Except.ok.injEq] at h; subst h
              simp only [Ty.refs, List.cons_subset]
              exact he.1
          · simp at h
      · simp at h
  | .case s alts, Γ, E, τ, he, hΓ, h => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · rename_i t targs hs
      have hts := infer_refs hc s he.1 hΓ hs
      simp only [Ty.refs, List.cons_subset] at hts
      split at h
      · simp at h
      · rename_i td htd
        exact inferAlts_refs hc alts he.2 hΓ (inst_refs_sub hc hts.1 htd hts.2) h
    · simp at h
  | .prim p args, Γ, E, τ, he, _, h => by
    simp only [Check.infer] at h
    split at h
    · split at h
      · simp at h
      · simp only [Except.ok.injEq] at h; subst h
        simp only [Expr.refs, List.append_subset] at he
        exact List.Subset.trans (Prim.sig_res_refs p) he.1
    · simp at h
  | .ite c t e, Γ, E, τ, he, hΓ, h => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · split at h
      · split at h
        · simp at h
        · rename_i τt ht
          split at h
          · simp at h
          · split at h
            · simp only [Except.ok.injEq] at h; subst h
              exact infer_refs hc t he.1.2 hΓ ht
            · simp at h
      · simp at h
  | .perform op a, Γ, E, τ, he, _, h => by
    simp only [Expr.refs, List.cons_subset] at he
    simp only [Check.infer] at h
    split at h
    · simp at h
    · rename_i sig hsig
      split at h
      · split at h
        · simp at h
        · split at h
          · simp only [Except.ok.injEq] at h; subst h
            exact (hc.eff_sig op he.1 sig hsig).2
          · simp at h
      · simp at h
  | .fail ty m, Γ, E, τ, he, _, h => by
    simp only [Check.infer, Except.ok.injEq] at h; subst h
    simpa [Expr.refs] using he
theorem inferAlts_refs (hc : P.TyClosed S) : (as : List Expr) → ∀ {Γ E k fss τ},
    Expr.refsList as ⊆ S → Ty.refsList Γ ⊆ S → (∀ fs ∈ fss, Ty.refsList fs ⊆ S) →
    Check.inferAlts P Γ E k fss as = .ok τ → Ty.refs τ ⊆ S
  | [], Γ, E, k, fss, τ, _, _, _, h => by
    cases fss <;> simp [Check.inferAlts] at h
  | a :: as, Γ, E, k, fss, τ, he, hΓ, hfss, h => by
    cases fss with
    | nil => simp [Check.inferAlts] at h
    | cons fs fss =>
      simp only [Expr.refsList, List.append_subset] at he
      simp only [Check.inferAlts] at h
      split at h
      · simp at h
      · rename_i τ' ha
        split at h
        · simp at h
        · simp only [Except.ok.injEq] at h; subst h
          exact infer_refs hc a he.1
            (refsList_append_rev_sub (hfss fs (List.mem_cons_self ..)) hΓ) ha
end

mutual
/-- **Type checking is local**: programs agreeing on a type-closed set
containing the references of the expression and of the context infer the same
result (type or diagnostic). -/
theorem infer_local (hc : P.TyClosed S) (hag : P.agreeOn Q S) : (e : Expr) → ∀ {Γ E},
    Expr.refs e ⊆ S → Ty.refsList Γ ⊆ S → Check.infer P Γ E e = Check.infer Q Γ E e
  | .var i, Γ, E, _, _ => by simp only [Check.infer]
  | .lit l, Γ, E, _, _ => by simp only [Check.infer]
  | .fn dom L cod body, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.append_subset] at he
    have hΓ' : Ty.refsList (dom :: Ty.arrow dom L cod :: Γ) ⊆ S := by
      refine refsList_cons_sub he.1.1.1 (refsList_cons_sub ?_ hΓ)
      simp only [Ty.refs, List.append_subset]; exact ⟨⟨he.1.1.1, he.1.1.2⟩, he.1.2⟩
    simp only [Check.infer, infer_local hc hag body he.2 hΓ']
  | .app f a, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer, infer_local hc hag f he.1 hΓ, infer_local hc hag a he.2 hΓ]
  | .letE v b, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.append_subset] at he
    have hv := infer_local hc hag v (E := E) he.1 hΓ
    simp only [Check.infer]
    rw [← hv]
    cases h : Check.infer P Γ E v with
    | error d => rfl
    | ok A =>
      exact infer_local hc hag b he.2 (refsList_cons_sub (infer_refs hc v he.1 hΓ h) hΓ)
  | .ref d targs, Γ, E, he, _ => by
    simp only [Expr.refs, List.cons_subset] at he
    simp only [Check.infer, (hag d he.1).1]
  | .con t targs k args, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.cons_subset, List.append_subset] at he
    simp only [Check.infer, (hag t he.1.1).2.1, checkArgs_local hc hag args (E := E) he.2 hΓ]
  | .case s alts, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.append_subset] at he
    have hs := infer_local hc hag s (E := E) he.1 hΓ
    simp only [Check.infer]
    rw [← hs]
    cases h : Check.infer P Γ E s with
    | error d => rfl
    | ok τ =>
      cases τ with
      | adt t targs =>
        have hts := infer_refs hc s he.1 hΓ h
        simp only [Ty.refs, List.cons_subset] at hts
        simp only
        rw [← (hag t hts.1).2.1]
        cases htd : P.type? t with
        | none => rfl
        | some td =>
          exact inferAlts_local hc hag alts he.2 hΓ (inst_refs_sub hc hts.1 htd hts.2) _
      | _ => rfl
  | .prim p args, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer, checkArgs_local hc hag args he.2 hΓ]
  | .ite c t e, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.append_subset] at he
    simp only [Check.infer, infer_local hc hag c he.1.1 hΓ, infer_local hc hag t he.1.2 hΓ,
      infer_local hc hag e he.2 hΓ]
  | .perform op a, Γ, E, he, hΓ => by
    simp only [Expr.refs, List.cons_subset] at he
    simp only [Check.infer, (hag op he.1).2.2, infer_local hc hag a he.2 hΓ]
  | .fail ty m, Γ, E, _, _ => by simp only [Check.infer]
theorem checkArgs_local (hc : P.TyClosed S) (hag : P.agreeOn Q S) : (es : List Expr) → ∀ {Γ E},
    Expr.refsList es ⊆ S → Ty.refsList Γ ⊆ S →
    ∀ k ts, Check.checkArgs P Γ E k es ts = Check.checkArgs Q Γ E k es ts
  | [], Γ, E, _, _, k, ts => by cases ts <;> simp only [Check.checkArgs]
  | e :: es, Γ, E, he, hΓ, k, ts => by
    simp only [Expr.refsList, List.append_subset] at he
    cases ts with
    | nil => simp only [Check.checkArgs]
    | cons t ts =>
      simp only [Check.checkArgs, infer_local hc hag e he.1 hΓ, checkArgs_local hc hag es he.2 hΓ]
theorem inferAlts_local (hc : P.TyClosed S) (hag : P.agreeOn Q S) : (as : List Expr) → ∀ {Γ E fss},
    Expr.refsList as ⊆ S → Ty.refsList Γ ⊆ S → (∀ fs ∈ fss, Ty.refsList fs ⊆ S) →
    ∀ k, Check.inferAlts P Γ E k fss as = Check.inferAlts Q Γ E k fss as
  | [], Γ, E, fss, _, _, _, k => by cases fss <;> simp only [Check.inferAlts]
  | a :: as, Γ, E, fss, he, hΓ, hfss, k => by
    simp only [Expr.refsList, List.append_subset] at he
    cases fss with
    | nil => simp only [Check.inferAlts]
    | cons fs fss =>
      have hfs := hfss fs (List.mem_cons_self ..)
      have hfss' : ∀ fs' ∈ fss, Ty.refsList fs' ⊆ S := fun fs' h => hfss fs' (List.mem_cons_of_mem _ h)
      simp only [Check.inferAlts, infer_local hc hag a he.1 (refsList_append_rev_sub hfs hΓ),
        checkAlts_local hc hag as he.2 hΓ hfss']
theorem checkAlts_local (hc : P.TyClosed S) (hag : P.agreeOn Q S) : (as : List Expr) → ∀ {Γ E fss},
    Expr.refsList as ⊆ S → Ty.refsList Γ ⊆ S → (∀ fs ∈ fss, Ty.refsList fs ⊆ S) →
    ∀ k τ, Check.checkAlts P Γ E k fss as τ = Check.checkAlts Q Γ E k fss as τ
  | [], Γ, E, fss, _, _, _, k, τ => by cases fss <;> simp only [Check.checkAlts]
  | a :: as, Γ, E, fss, he, hΓ, hfss, k, τ => by
    simp only [Expr.refsList, List.append_subset] at he
    cases fss with
    | nil => simp only [Check.checkAlts]
    | cons fs fss =>
      have hfs := hfss fs (List.mem_cons_self ..)
      have hfss' : ∀ fs' ∈ fss, Ty.refsList fs' ⊆ S := fun fs' h => hfss fs' (List.mem_cons_of_mem _ h)
      simp only [Check.checkAlts, infer_local hc hag a he.1 (refsList_append_rev_sub hfs hΓ),
        checkAlts_local hc hag as he.2 hΓ hfss']
end

end

/-- Snapshot form: snapshots with the same objects on a dependency-closed `S`
containing the references of `e` and `Γ` infer the same result for `e`. -/
theorem infer_local_snapshot {s t : Snapshot} {S : List ObjId} (hS : Closed s S)
    (hag : ∀ x ∈ S, s.get? x = t.get? x) {e : Expr} {Γ : List Ty} {E : List EffId}
    (he : Expr.refs e ⊆ S) (hΓ : Ty.refsList Γ ⊆ S) :
    Check.infer s.toProgram Γ E e = Check.infer t.toProgram Γ E e :=
  infer_local hS.tyClosed (Snapshot.agreeOn_of_get hag) e he hΓ

theorem subset_closure (s : Snapshot) (roots : List ObjId) : roots ⊆ s.closure roots :=
  fun _ h => s.closure_complete roots h .refl

/-- **Type checking a closed expression depends only on the dependency
closure of its references.** -/
theorem infer_closure_local {s t : Snapshot} {e : Expr} {E : List EffId}
    (h : ∀ x ∈ s.closure (Expr.refs e), s.get? x = t.get? x) :
    Check.infer s.toProgram [] E e = Check.infer t.toProgram [] E e :=
  infer_local_snapshot (s.closure_closed _) h (subset_closure s _) (by simp [Ty.refsList])

theorem checkPrimitiveShape_congr {P Q : Program} {id : ObjId} {d : PrimitiveDecl}
    (h : ∀ f, d.fast = some (.foreign f) → P.foreign? f = Q.foreign? f) :
    Check.checkPrimitiveShape P id d = Check.checkPrimitiveShape Q id d := by
  unfold Check.checkPrimitiveShape
  split <;> try rfl
  split <;> try rfl
  cases hf : d.fast with
  | none => rfl
  | some fi =>
    cases fi with
    | prim q => rfl
    | foreign f => simp [h f hf]
    | intrinsic n => rfl

/-- Checking one object (`Check.checkObject`, the per-object part of
`checkSnapshot`) is local to any dependency-closed set containing it. -/
theorem checkObject_local {s t : Snapshot} {S : List ObjId} (hS : Closed s S)
    (hag : ∀ x ∈ S, s.get? x = t.get? x) {id : ObjId} (hid : id ∈ S) {o : SemObject}
    (hget : s.get? id = some o) :
    Check.checkObject s.toProgram id o = Check.checkObject t.toProgram id o := by
  cases o with
  | defn dd =>
    have hb : Expr.refs dd.body ⊆ S := fun x hx =>
      hS id hid x (by simp [Snapshot.depsOf, hget, SemObject.deps, hx])
    simp only [Check.checkObject, infer_local_snapshot hS hag hb (by simp [Ty.refsList] : Ty.refsList [] ⊆ S)]
  | primitive pd =>
    have hb : Expr.refs pd.ref.body ⊆ S := fun x hx =>
      hS id hid x (by simp [Snapshot.depsOf, hget, SemObject.deps, hx])
    have hf : ∀ f, pd.fast = some (.foreign f) → f ∈ S := fun f hf =>
      hS id hid f (by simp [Snapshot.depsOf, hget, SemObject.deps, hf])
    have hfo : ∀ f, pd.fast = some (.foreign f) → s.toProgram.foreign? f = t.toProgram.foreign? f := by
      intro f hf'
      simp only [Snapshot.toProgram, hag f (hf f hf')]
    simp only [Check.checkObject, checkPrimitiveShape_congr hfo,
      infer_local_snapshot hS hag hb (by simp [Ty.refsList] : Ty.refsList [] ⊆ S)]
  | _ => rfl

/-! ## Execution is local -/

mutual
/-- Identities mentioned by a runtime value (through closure bodies). -/
def Value.refs : Value → List ObjId
  | .lit _ => []
  | .clo env b => Value.refsList env ++ Expr.refs b
  | .con _ _ args => Value.refsList args
  | .arr ⟨args⟩ => Value.refsList args
def Value.refsList : List Value → List ObjId
  | [] => []
  | v :: vs => Value.refs v ++ Value.refsList vs
end

theorem Value.refsList_eq : (vs : List Value) → Value.refsList vs = vs.flatMap Value.refs
  | [] => rfl
  | v :: vs => by simp [Value.refsList, Value.refsList_eq vs]

/-- Identities mentioned by a continuation frame. -/
def Frame.refs : Frame → List ObjId
  | .appArg env a => Value.refsList env ++ Expr.refs a
  | .appFun f => Value.refs f
  | .letBody env b => Value.refsList env ++ Expr.refs b
  | .conArgs _ _ done env rest => Value.refsList done ++ Value.refsList env ++ Expr.refsList rest
  | .caseAlts env alts => Value.refsList env ++ Expr.refsList alts
  | .primArgs _ done env rest => Value.refsList done ++ Value.refsList env ++ Expr.refsList rest
  | .iteBranch env t e => Value.refsList env ++ Expr.refs t ++ Expr.refs e
  | .performArg _ => []

def Frame.refsK (k : List Frame) : List ObjId := k.flatMap Frame.refs

theorem Frame.refsK_cons (f : Frame) (k : List Frame) :
    Frame.refsK (f :: k) = Frame.refs f ++ Frame.refsK k := by
  simp [Frame.refsK]

/-- Identities mentioned by a machine configuration. -/
def Config.refs : Config → List ObjId
  | .eval e env k => Expr.refs e ++ Value.refsList env ++ Frame.refsK k
  | .ret v k => Value.refs v ++ Frame.refsK k

/-- Identities mentioned by a step result. -/
def Step.refs : Step → List ObjId
  | .next c => Config.refs c
  | .done v => Value.refs v
  | .request _ v k => Value.refs v ++ Frame.refsK k
  | .failed _ | .stuck _ => []

/-- Identities mentioned by an execution outcome. -/
def Outcome.refs : Outcome → List ObjId
  | .value v => Value.refs v
  | .request _ v k => Value.refs v ++ Frame.refsK k
  | .failed _ | .stuck _ => []
  | .exhausted c => Config.refs c

/-- Array primitives build their results from their arguments and literals only. -/
theorem arrStep_refs {S : List ObjId} (op : ArrOp) {vs : List Value} (hv : ∀ v ∈ vs, Value.refs v ⊆ S) :
    ArrActRel (fun v w => v = w ∧ Value.refs v ⊆ S) (arrStep Value.ops op vs) (arrStep Value.ops op vs) := by
  apply arrStep_rel
  · refine ⟨fun l => ⟨rfl, by simp [Value.ops, Value.refs]⟩, fun h => by rw [h.1], fun {v w} h => ?_,
      fun {xs ys} h => ?_⟩
    · obtain ⟨rfl, hr⟩ := h
      cases v with
      | arr xs =>
        refine .some ?_
        rcases xs with ⟨l⟩
        simp only [Value.refs, Value.refsList_eq, flatMap_subset] at hr
        simp only
        clear hv
        induction l with
        | nil => exact .nil
        | cons x l ih => exact .cons ⟨rfl, hr x (by simp)⟩ (ih (fun y hy => hr y (by simp [hy])))
      | _ => exact .none
    · rcases xs with ⟨l⟩; rcases ys with ⟨l'⟩
      simp only at h
      have : l = l' ∧ Value.refsList l ⊆ S := by
        clear hv
        induction h with
        | nil => exact ⟨rfl, by simp [Value.refsList]⟩
        | cons h1 _ ih =>
          obtain ⟨rfl, h1⟩ := h1
          obtain ⟨rfl, ih⟩ := ih
          exact ⟨rfl, by simp only [Value.refsList, List.append_subset]; exact ⟨h1, ih⟩⟩
      obtain ⟨rfl, hr⟩ := this
      exact ⟨rfl, by simpa [Value.ops, Value.refs] using hr⟩
  · induction vs with
    | nil => exact .nil
    | cons v vs ih => exact .cons ⟨rfl, hv v (by simp)⟩ (ih (fun w hw => hv w (by simp [hw])))

theorem refsList_of_forall2 {S : List ObjId} : ∀ {d d' : List Value},
    Forall2 (fun v w => v = w ∧ Value.refs v ⊆ S) d d' → Value.refsList d ⊆ S
  | _, _, .nil => by simp [Value.refsList]
  | _, _, .cons h1 h => by
    simp only [Value.refsList, List.append_subset]; exact ⟨h1.2, refsList_of_forall2 h⟩

theorem primFinish_refs {S : List ObjId} (p : Prim) (vs : List Value) {k : List Frame}
    (hv : ∀ v ∈ vs, Value.refs v ⊆ S) (hk : Frame.refsK k ⊆ S) : Step.refs (primFinish p vs k) ⊆ S := by
  unfold primFinish
  split
  · next op _ =>
    have h := arrStep_refs (S := S) op hv
    revert h
    generalize arrStep Value.ops op vs = a
    intro h
    cases h with
    | ret h => obtain ⟨-, h⟩ := h; simp [ArrAct.toStep, Step.refs, Config.refs, h, hk]
    | fail => simp [ArrAct.toStep, Step.refs]
    | stuck => simp [ArrAct.toStep, Step.refs]
    | call1 hf hx hd =>
      obtain ⟨-, hf⟩ := hf; obtain ⟨-, hx⟩ := hx
      have hd' := refsList_of_forall2 hd
      simp [ArrAct.toStep, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs, Value.refsList,
        Expr.refsList, hf, hx, hk, hd']
    | call2 hf ha hb hd =>
      obtain ⟨-, hf⟩ := hf; obtain ⟨-, ha⟩ := ha; obtain ⟨-, hb⟩ := hb
      have hd' := refsList_of_forall2 hd
      simp [ArrAct.toStep, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs, Value.refsList,
        Expr.refsList, Expr.refs, hf, ha, hb, hk, hd']
  · split
    · simp [Step.refs]
    · split
      · simp [Step.refs, Config.refs, Value.refs, hk]
      · simp [Step.refs]

/-- **Execution stays inside a body-closed set**: one step from a
configuration mentioning only identities of `S` yields a result mentioning
only identities of `S`. -/
theorem step_refs {P : Program} {S : List ObjId} (hb : P.BodyClosed S) (c : Config)
    (hc : Config.refs c ⊆ S) : Step.refs (step P c) ⊆ S := by
  cases c with
  | eval e env k =>
    simp only [Config.refs, List.append_subset, Value.refsList_eq, flatMap_subset] at hc
    obtain ⟨⟨he, henv⟩, hk⟩ := hc
    cases e with
    | var i =>
      simp only [step]
      split
      · next v hv =>
        simp only [Step.refs, Config.refs, List.append_subset]
        exact ⟨henv v (List.mem_of_getElem? hv), hk⟩
      · simp [Step.refs]
    | lit l => simp [step, Step.refs, Config.refs, Value.refs, hk]
    | fn dom L cod b =>
      simp only [Expr.refs, List.append_subset] at he
      simp only [step, Step.refs, Config.refs, Value.refs, List.append_subset, Value.refsList_eq,
        flatMap_subset]
      exact ⟨⟨henv, he.2⟩, hk⟩
    | app f a =>
      simp only [Expr.refs, List.append_subset] at he
      simp only [step, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
        List.append_subset, Value.refsList_eq, flatMap_subset]
      exact ⟨⟨he.1, henv⟩, ⟨henv, he.2⟩, hk⟩
    | letE v b =>
      simp only [Expr.refs, List.append_subset] at he
      simp only [step, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
        List.append_subset, Value.refsList_eq, flatMap_subset]
      exact ⟨⟨he.1, henv⟩, ⟨henv, he.2⟩, hk⟩
    | ref d targs =>
      simp only [Expr.refs, List.cons_subset] at he
      simp only [step]
      split
      · next dd hdd =>
        simp only [Step.refs, Config.refs, List.append_subset]
        exact ⟨⟨Expr.refs_substTy_sub he.2 dd.body (hb d he.1 dd hdd), by simp [Value.refsList]⟩, hk⟩
      · simp [Step.refs]
    | con t targs ctor args =>
      simp only [Expr.refs, List.cons_subset, List.append_subset, Expr.refsList_eq,
        flatMap_subset] at he
      simp only [step]
      split
      · simp [Step.refs, Config.refs, Value.refs, Value.refsList, hk]
      · next a rest =>
        simp only [List.forall_mem_cons] at he
        simp only [Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
          List.append_subset, Value.refsList_eq, Expr.refsList_eq, flatMap_subset]
        exact ⟨⟨he.2.1, henv⟩, ⟨⟨by simp, henv⟩, he.2.2⟩, hk⟩
    | case s alts =>
      simp only [Expr.refs, List.append_subset] at he
      simp only [step, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
        List.append_subset, Value.refsList_eq, flatMap_subset]
      exact ⟨⟨he.1, henv⟩, ⟨henv, he.2⟩, hk⟩
    | prim p args =>
      simp only [Expr.refs, List.append_subset, Expr.refsList_eq, flatMap_subset] at he
      replace he := he.2
      simp only [step]
      split
      · exact primFinish_refs p [] (by simp) hk
      · next a rest =>
        simp only [List.forall_mem_cons] at he
        simp only [Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
          List.append_subset, Value.refsList_eq, Expr.refsList_eq, flatMap_subset]
        exact ⟨⟨he.1, henv⟩, ⟨⟨by simp, henv⟩, he.2⟩, hk⟩
    | ite c t e =>
      simp only [Expr.refs, List.append_subset] at he
      simp only [step, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
        List.append_subset, Value.refsList_eq, flatMap_subset]
      exact ⟨⟨he.1.1, henv⟩, ⟨⟨henv, he.1.2⟩, he.2⟩, hk⟩
    | perform op a =>
      simp only [Expr.refs, List.cons_subset] at he
      simp only [step, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
        List.append_subset, Value.refsList_eq, flatMap_subset, List.nil_append]
      exact ⟨⟨he.2, henv⟩, hk⟩
    | fail ty msg => simp [step, Step.refs]
  | ret v k =>
    simp only [Config.refs, List.append_subset] at hc
    obtain ⟨hv, hk⟩ := hc
    cases k with
    | nil => simpa [step, Step.refs] using hv
    | cons f k =>
      simp only [Frame.refsK_cons, List.append_subset] at hk
      obtain ⟨hf, hk⟩ := hk
      have hk' : Frame.refsK k ⊆ S := hk
      cases f with
      | appArg env a =>
        simp only [Frame.refs, List.append_subset] at hf
        simp only [step, Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
          List.append_subset]
        exact ⟨⟨hf.2, hf.1⟩, hv, hk⟩
      | appFun g =>
        simp only [Frame.refs] at hf
        simp only [step]
        split
        · next cenv b =>
          simp only [Value.refs, List.append_subset] at hf
          simp only [Step.refs, Config.refs, Value.refsList, List.append_subset]
          exact ⟨⟨hf.2, hv, (by simp only [Value.refs, List.append_subset]; exact hf), hf.1⟩, hk'⟩
        · simp [Step.refs]
      | letBody env b =>
        simp only [Frame.refs, List.append_subset] at hf
        simp only [step, Step.refs, Config.refs, Value.refsList, List.append_subset]
        exact ⟨⟨hf.2, hv, hf.1⟩, hk'⟩
      | conArgs t c done env rest =>
        simp only [Frame.refs, List.append_subset, Value.refsList_eq, Expr.refsList_eq,
          flatMap_subset] at hf
        simp only [step]
        split
        · simp only [Step.refs, Config.refs, Value.refs, List.append_subset, Value.refsList_eq,
            flatMap_subset, List.mem_reverse, List.forall_mem_cons]
          exact ⟨⟨hv, hf.1.1⟩, hk'⟩
        · next a rest' =>
          simp only [List.forall_mem_cons] at hf
          simp only [Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
            List.append_subset, Value.refsList_eq, Expr.refsList_eq, flatMap_subset,
            List.forall_mem_cons]
          exact ⟨⟨hf.2.1, hf.1.2⟩, ⟨⟨⟨hv, hf.1.1⟩, hf.1.2⟩, hf.2.2⟩, hk'⟩
      | caseAlts env alts =>
        simp only [Frame.refs, List.append_subset, Expr.refsList_eq, flatMap_subset] at hf
        simp only [step]
        split
        · next t c vs =>
          split
          · next alt halt =>
            simp only [Value.refs, Value.refsList_eq, flatMap_subset] at hv
            simp only [Step.refs, Config.refs, List.append_subset, Value.refsList_eq, flatMap_subset,
              List.mem_append, List.mem_reverse]
            refine ⟨⟨hf.2 alt (List.mem_of_getElem? halt), ?_⟩, hk'⟩
            rw [Value.refsList_eq, flatMap_subset] at hf
            intro x hx
            rcases hx with hx | hx
            · exact hv x hx
            · exact hf.1 x hx
          · simp [Step.refs]
        · simp [Step.refs]
      | primArgs p done env rest =>
        simp only [Frame.refs, List.append_subset, Value.refsList_eq, Expr.refsList_eq,
          flatMap_subset] at hf
        simp only [step]
        split
        · refine primFinish_refs p _ (fun x hx => ?_) hk'
          simp only [List.reverse_cons, List.mem_append, List.mem_reverse, List.mem_singleton] at hx
          rcases hx with hx | hx
          · exact hf.1.1 x hx
          · rw [hx]; exact hv
        · next a rest' =>
          simp only [List.forall_mem_cons] at hf
          simp only [Step.refs, Config.refs, Frame.refsK_cons, Frame.refs,
            List.append_subset, Value.refsList_eq, Expr.refsList_eq, flatMap_subset,
            List.forall_mem_cons]
          exact ⟨⟨hf.2.1, hf.1.2⟩, ⟨⟨⟨hv, hf.1.1⟩, hf.1.2⟩, hf.2.2⟩, hk'⟩
      | iteBranch env t e =>
        simp only [Frame.refs, List.append_subset] at hf
        simp only [step]
        split
        · next b =>
          simp only [Step.refs, Config.refs, List.append_subset]
          refine ⟨⟨?_, hf.1.1⟩, hk'⟩
          cases b
          · exact hf.2
          · exact hf.1.2
        · simp [Step.refs]
      | performArg op =>
        simp only [step, Step.refs, List.append_subset]
        exact ⟨hv, hk'⟩

/-- **One step is local**: programs agreeing on the definitions of `S` take the
same step from a configuration mentioning only identities of `S`. -/
theorem step_local {P Q : Program} {S : List ObjId} (hag : ∀ d ∈ S, P.def? d = Q.def? d)
    (c : Config) (hc : Config.refs c ⊆ S) : step P c = step Q c := by
  cases c with
  | eval e env k =>
    cases e with
    | ref d targs =>
      simp only [Config.refs, Expr.refs, List.append_subset, List.cons_subset] at hc
      simp only [step, hag d hc.1.1.1]
    | _ => rfl
  | ret v k =>
    cases k with
    | nil => rfl
    | cons f k => cases f <;> rfl

/-- **Execution is local**: for every fuel, programs agreeing on the
definitions of a body-closed `S` run identically from any configuration that
mentions only identities of `S`. -/
theorem run_local {P Q : Program} {S : List ObjId} (hb : P.BodyClosed S)
    (hag : ∀ d ∈ S, P.def? d = Q.def? d) : (n : Nat) → (c : Config) → Config.refs c ⊆ S →
    run P n c = run Q n c
  | 0, c, _ => rfl
  | n + 1, c, hc => by
    have hs := step_refs hb c hc
    simp only [run]
    rw [← step_local hag c hc]
    cases h : step P c with
    | next c' =>
      rw [h] at hs
      simp only
      rw [run_local hb hag n c' hs]
    | _ => rfl

/-- **Outcomes stay inside `S`**: values, effect requests with their
continuations, and exhausted configurations mention only identities of a
body-closed `S`.  Hence resuming (`resume k response`) with a response that
mentions only `S` is again local (`run_local`). -/
theorem run_refs {P : Program} {S : List ObjId} (hb : P.BodyClosed S) :
    (n : Nat) → (c : Config) → Config.refs c ⊆ S → Outcome.refs (run P n c).1 ⊆ S
  | 0, c, hc => by simpa [run, Outcome.refs] using hc
  | n + 1, c, hc => by
    have hs := step_refs hb c hc
    simp only [run]
    cases h : step P c with
    | next c' => rw [h] at hs; exact run_refs hb n c' hs
    | done v => rw [h] at hs; simpa [Step.refs, Outcome.refs] using hs
    | request op v k => rw [h] at hs; simpa [Step.refs, Outcome.refs] using hs
    | failed m => simp [Outcome.refs]
    | stuck w => simp [Outcome.refs]

theorem Config.refs_resume {S : List ObjId} {k : List Frame} {r : Value}
    (hk : Frame.refsK k ⊆ S) (hr : Value.refs r ⊆ S) : Config.refs (resume k r) ⊆ S := by
  simp only [resume, Config.refs, List.append_subset]; exact ⟨hr, hk⟩

/-- Snapshot form of `run_local`. -/
theorem run_local_snapshot {s t : Snapshot} {S : List ObjId} (hS : Closed s S)
    (hag : ∀ x ∈ S, s.get? x = t.get? x) {c : Config} (hc : Config.refs c ⊆ S) (n : Nat) :
    run s.toProgram n c = run t.toProgram n c :=
  run_local hS.bodyClosed (fun d hd => (Snapshot.agreeOn_of_get hag d hd).1) n c hc

/-- **Running an expression depends only on the dependency closure of its
references**, for every fuel. -/
theorem run_start_local {s t : Snapshot} {e : Expr}
    (h : ∀ x ∈ s.closure (Expr.refs e), s.get? x = t.get? x) (n : Nat) :
    run s.toProgram n (Config.start e) = run t.toProgram n (Config.start e) :=
  run_local_snapshot (s.closure_closed _) h
    (by simpa [Config.start, Config.refs, Value.refsList, Frame.refsK] using subset_closure s (Expr.refs e)) n

end Noema

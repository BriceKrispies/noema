import Noema.Core.Syntax
/-! # Facts about type substitution -/
namespace Noema

mutual
theorem Ty.substList_eq_map (σ : List Ty) : (ts : List Ty) → Ty.substList σ ts = ts.map (Ty.subst σ)
  | [] => rfl
  | t :: ts => by simp [Ty.substList, Ty.substList_eq_map σ ts]
end

theorem Ty.substList_length (σ ts : List Ty) : (Ty.substList σ ts).length = ts.length := by
  simp [Ty.substList_eq_map]

mutual
/-- Composition of parallel substitutions. -/
theorem Ty.subst_subst (σ τs : List Ty) : (t : Ty) →
    Ty.subst σ (Ty.subst τs t) = Ty.subst (Ty.substList σ τs) t
  | .int | .bool | .str | .unit | .u64 => rfl
  | .tvar i => by
      simp only [Ty.subst, Ty.substList_eq_map]
      by_cases h : i < τs.length
      · simp [List.getD_eq_getElem?_getD, List.getElem?_eq_getElem h, List.getElem?_map]
      · have h' : τs.length ≤ i := Nat.le_of_not_lt h
        simp [List.getD_eq_getElem?_getD, List.getElem?_eq_none h', Ty.subst]
  | .arrow a e b => by simp [Ty.subst, Ty.subst_subst σ τs a, Ty.subst_subst σ τs b]
  | .adt n args => by simp [Ty.subst, Ty.substList_subst σ τs args]
theorem Ty.substList_subst (σ τs : List Ty) : (ts : List Ty) →
    Ty.substList σ (Ty.substList τs ts) = Ty.substList (Ty.substList σ τs) ts
  | [] => rfl
  | t :: ts => by simp [Ty.substList, Ty.subst_subst σ τs t, Ty.substList_subst σ τs ts]
end

mutual
theorem Ty.subst_closed (σ : List Ty) : (t : Ty) → t.closed = true → Ty.subst σ t = t
  | .int, _ | .bool, _ | .str, _ | .unit, _ | .u64, _ => rfl
  | .tvar _, h => by simp [Ty.closed] at h
  | .arrow a e b, h => by
      simp [Ty.closed] at h
      simp [Ty.subst, Ty.subst_closed σ a h.1, Ty.subst_closed σ b h.2]
  | .adt n args, h => by
      simp [Ty.closed] at h
      simp [Ty.subst, Ty.substList_closed σ args h]
theorem Ty.substList_closed (σ : List Ty) : (ts : List Ty) → Ty.closedList ts = true → Ty.substList σ ts = ts
  | [], _ => rfl
  | t :: ts, h => by
      simp [Ty.closedList] at h
      simp [Ty.substList, Ty.subst_closed σ t h.1, Ty.substList_closed σ ts h.2]
end

theorem Lit.ty_closed (l : Lit) : l.ty.closed = true := by cases l <;> rfl

theorem Lit.ty_subst (σ : List Ty) (l : Lit) : Ty.subst σ l.ty = l.ty :=
  Ty.subst_closed σ _ (Lit.ty_closed l)

theorem Prim.sig_closed (p : Prim) : Ty.closedList p.sig.1 = true ∧ p.sig.2.closed = true := by
  cases p <;> decide

theorem CtorDecl.inst_subst (σ targs : List Ty) (c : CtorDecl) :
    Ty.substList σ (c.inst targs) = c.inst (Ty.substList σ targs) := by
  simp [CtorDecl.inst, Ty.substList_subst]

end Noema

import Noema.Core.TySubst
/-!
# Static semantics

`HasType P Γ E e τ`: in program `P`, under variable context `Γ` (index 0
first) and with effect operations `E` permitted, expression `e` has type `τ`.
The relation is syntax directed; `Noema.Core.Check` decides it.

Type parameters need no context: they are opaque `tvar`s, and type safety does
not depend on their well-formedness (which the checker still enforces, for
diagnostics, in `Noema.Core.Check.wfTy`).
-/
namespace Noema

mutual
inductive HasType (P : Program) : List Ty → List EffId → Expr → Ty → Prop
  | var : Γ[i]? = some τ → HasType P Γ E (.var i) τ
  | lit : HasType P Γ E (.lit l) l.ty
  | fn : HasType P (dom :: .arrow dom L cod :: Γ) L body cod →
      HasType P Γ E (.fn dom L cod body) (.arrow dom L cod)
  | app : HasType P Γ E f (.arrow A L B) → HasType P Γ E a A → L ⊆ E →
      HasType P Γ E (.app f a) B
  | letE : HasType P Γ E v A → HasType P (A :: Γ) E b B → HasType P Γ E (.letE v b) B
  | ref : P.def? d = some dd → targs.length = dd.params →
      HasType P Γ E (.ref d targs) (dd.ty.subst targs)
  | con : P.type? t = some td → targs.length = td.arity → td.ctors[k]? = some c →
      HasTypes P Γ E args (c.inst targs) →
      HasType P Γ E (.con t targs k args) (.adt t targs)
  | case : HasType P Γ E s (.adt t targs) → P.type? t = some td →
      AltsTy P Γ E (td.ctors.map (·.inst targs)) alts τ →
      HasType P Γ E (.case s alts) τ
  | prim : HasTypes P Γ E args p.sig.1 → HasType P Γ E (.prim p args) p.sig.2
  | ite : HasType P Γ E c .bool → HasType P Γ E t τ → HasType P Γ E e τ →
      HasType P Γ E (.ite c t e) τ
  | perform : op ∈ E → P.eff? op = some sig → HasType P Γ E a sig.arg →
      HasType P Γ E (.perform op a) sig.res
  | fail : HasType P Γ E (.fail τ msg) τ
inductive HasTypes (P : Program) : List Ty → List EffId → List Expr → List Ty → Prop
  | nil : HasTypes P Γ E [] []
  | cons : HasType P Γ E e τ → HasTypes P Γ E es τs → HasTypes P Γ E (e :: es) (τ :: τs)
/-- Alternative `k` is typed with constructor `k`'s fields bound, last field innermost. -/
inductive AltsTy (P : Program) : List Ty → List EffId → List (List Ty) → List Expr → Ty → Prop
  | nil : AltsTy P Γ E [] [] τ
  | cons : HasType P (fs.reverse ++ Γ) E a τ → AltsTy P Γ E fss as τ →
      AltsTy P Γ E (fs :: fss) (a :: as) τ
end

/-- A program is well typed when every effect signature is closed and every
definition body has its declared type, evaluated with no effects. -/
structure Program.WellTyped (P : Program) : Prop where
  eff_closed : ∀ op sig, P.eff? op = some sig → sig.arg.closed = true ∧ sig.res.closed = true
  def_typed : ∀ d dd, P.def? d = some dd → HasType P [] [] dd.body dd.ty

/-! ## Effect weakening -/

mutual
theorem HasType.weaken {E E' : List EffId} (hE : E ⊆ E') :
    HasType P Γ E e τ → HasType P Γ E' e τ
  | .var h => .var h
  | .lit => .lit
  | .fn h => .fn h
  | .app hf ha hL => .app (hf.weaken hE) (ha.weaken hE) (List.Subset.trans hL hE)
  | .letE hv hb => .letE (hv.weaken hE) (hb.weaken hE)
  | .ref h1 h2 => .ref h1 h2
  | .con h1 h2 h3 h4 => .con h1 h2 h3 (h4.weaken hE)
  | .case hs ht ha => .case (hs.weaken hE) ht (ha.weaken hE)
  | .prim h => .prim (h.weaken hE)
  | .ite hc ht he => .ite (hc.weaken hE) (ht.weaken hE) (he.weaken hE)
  | .perform hop hsig ha => .perform (hE hop) hsig (ha.weaken hE)
  | .fail => .fail
theorem HasTypes.weaken {E E' : List EffId} (hE : E ⊆ E') :
    HasTypes P Γ E es τs → HasTypes P Γ E' es τs
  | .nil => .nil
  | .cons h hs => .cons (h.weaken hE) (hs.weaken hE)
theorem AltsTy.weaken {E E' : List EffId} (hE : E ⊆ E') :
    AltsTy P Γ E fss as τ → AltsTy P Γ E' fss as τ
  | .nil => .nil
  | .cons h hs => .cons (h.weaken hE) (hs.weaken hE)
end

/-! ## Type substitution preserves typing -/

theorem List.getElem?_map_subst (σ Γ : List Ty) (i : Nat) :
    (Γ.map (Ty.subst σ))[i]? = (Γ[i]?).map (Ty.subst σ) := by simp

mutual
theorem HasType.substTy (hP : P.WellTyped) (σ : List Ty) :
    HasType P Γ E e τ → HasType P (Γ.map (Ty.subst σ)) E (e.substTy σ) (τ.subst σ)
  | .var h => .var (by simp [h])
  | .lit (l := l) => by rw [Expr.substTy, Lit.ty_subst]; exact .lit
  | .fn h => by
      have := h.substTy hP σ
      simp only [List.map_cons, Ty.subst] at this
      simp only [Expr.substTy, Ty.subst]; exact .fn this
  | .app hf ha hL => by
      have hf' := hf.substTy hP σ
      simp only [Ty.subst] at hf'
      exact .app hf' (ha.substTy hP σ) hL
  | .letE hv hb => by
      have hb' := hb.substTy hP σ
      simp only [List.map_cons] at hb'
      exact .letE (hv.substTy hP σ) hb'
  | .ref (dd := dd) (targs := targs) h1 h2 => by
      rw [Expr.substTy, Ty.subst_subst]
      exact .ref h1 (by rw [Ty.substList_length]; exact h2)
  | .con (targs := targs) h1 h2 h3 h4 => by
      have h4' := h4.substTy hP σ
      rw [CtorDecl.inst_subst] at h4'
      simp only [Expr.substTy, Ty.subst]
      exact .con h1 (by rw [Ty.substList_length]; exact h2) h3 h4'
  | .case (td := td) (targs := targs) hs ht ha => by
      have hs' := hs.substTy hP σ
      have ha' := ha.substTy hP σ
      simp only [Ty.subst] at hs'
      simp only [List.map_map] at ha'
      have : (Ty.substList σ ∘ fun c : CtorDecl => c.inst targs) = (fun c => c.inst (Ty.substList σ targs)) := by
        funext c; simp [CtorDecl.inst_subst]
      rw [this] at ha'
      exact .case hs' ht ha'
  | .prim (p := p) h => by
      have h' := h.substTy hP σ
      have hs := Prim.sig_substTy σ p
      rw [Expr.substTy]
      have : (p.substTy σ).sig.2 = Ty.subst σ p.sig.2 := by rw [hs]
      rw [← this]
      exact .prim (by rw [hs]; exact h')
  | .ite hc ht he => by
      have hc' := hc.substTy hP σ
      exact .ite hc' (ht.substTy hP σ) (he.substTy hP σ)
  | .perform (sig := sig) hop hsig ha => by
      have hc := hP.eff_closed _ _ hsig
      have ha' := ha.substTy hP σ
      rw [Ty.subst_closed σ _ hc.1] at ha'
      rw [Expr.substTy, Ty.subst_closed σ _ hc.2]
      exact .perform hop hsig ha'
  | .fail => .fail
theorem HasTypes.substTy (hP : P.WellTyped) (σ : List Ty) :
    HasTypes P Γ E es τs → HasTypes P (Γ.map (Ty.subst σ)) E (Expr.substTyList σ es) (Ty.substList σ τs)
  | .nil => .nil
  | .cons h hs => .cons (h.substTy hP σ) (hs.substTy hP σ)
theorem AltsTy.substTy (hP : P.WellTyped) (σ : List Ty) :
    AltsTy P Γ E fss as τ →
    AltsTy P (Γ.map (Ty.subst σ)) E (fss.map (Ty.substList σ)) (Expr.substTyList σ as) (τ.subst σ)
  | .nil => .nil
  | .cons (fs := fs) h hs => by
      have h' := h.substTy hP σ
      simp only [List.map_append, List.map_reverse] at h'
      rw [← Ty.substList_eq_map] at h'
      exact .cons h' (hs.substTy hP σ)
end

end Noema

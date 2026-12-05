import Noema.Rewrite.Subst
import Noema.Semantics.Equiv
/-!
# The rewriting relation and the relation it induces on machine states

`ER r e e'` says: `e'` is obtained from `e` by renaming variables with `r`
and by contracting any number of base-rule redexes at any positions,
including under `fn` bodies, in `case` alternatives and in argument lists.
It is the *parallel* compatible closure of the base rules, generalised by a
renaming because the `let`-elimination, beta and case-of-constructor rules
move a body to an environment with one variable fewer or more.

* `case` alternatives bind a number of variables known only at run time, so
  alternatives are related for *every* number `m` of bound fields.
* The base rules appear with their contractum related by `ER` again
  (`iteT`, `letElim`, ...), so redexes inside contracta are covered too.

From `ER` the relation is lifted to runtime values (`VR`: closures are
related when their environments are related along some renaming and their
bodies by `ER`), environments (`EnvR`: every lookup that the renaming allows
gives related results, or fails on both sides), continuation frames (`FR`)
and configurations (`CR`).  Related values have equal observations
(`VR.observe_eq`), because observations treat closures as opaque.
-/
namespace Noema.Rewrite

mutual
/-- Renaming + parallel contraction of base redexes, closed under all contexts. -/
inductive ER : Ren → Expr → Expr → Prop
  | var : r i = some j → ER r (.var i) (.var j)
  | lit : ER r (.lit l) (.lit l)
  | fn : ER r.lift.lift b b' → ER r (.fn d L c b) (.fn d L c b')
  | app : ER r f f' → ER r a a' → ER r (.app f a) (.app f' a')
  | letE : ER r v v' → ER r.lift b b' → ER r (.letE v b) (.letE v' b')
  | ref : ER r (.ref d ts) (.ref d ts)
  | con : ERL r as as' → ER r (.con t ts k as) (.con t ts k as')
  | case : ER r s s' → ERA r alts alts' → ER r (.case s alts) (.case s' alts')
  | prim : ERL r as as' → ER r (.prim p as) (.prim p as')
  | ite : ER r c c' → ER r t t' → ER r e e' → ER r (.ite c t e) (.ite c' t' e')
  | perform : ER r a a' → ER r (.perform op a) (.perform op a')
  | fail : ER r (.fail ty m) (.fail ty m)
  /-- Constant folding of a primitive on literals that does not fail. -/
  | fold : p.eval ls = .ok l → ER r (.prim p (ls.map .lit)) (.lit l)
  | iteT : ER r a a' → ER r (.ite (.lit (.bool true)) a b) a'
  | iteF : ER r b b' → ER r (.ite (.lit (.bool false)) a b) b'
  /-- `let v in b → b` (shifted down) when `v` is a total value form and `b`
  does not mention the bound variable (it is deleted by `Ren.drop`). -/
  | letElim : isTotalValue v = true → ER r.drop b b' → ER r (.letE v b) b'
  /-- `(fn b) v → let v in b` (index 1 deleted) for a non-recursive function
  applied to a value form. -/
  | beta : isValueForm v = true → ER r v v' → ER r.drop.lift b b' →
      ER r (.app (.fn d L c b) v) (.letE v' b')
  /-- `case (con t ts k vs) alts → let vs in alt_k` for value-form fields. -/
  | caseCon : alts[k]? = some alt → CC r 0 vs alt e' → ER r (.case (.con t ts k vs) alts) e'
inductive ERL : Ren → List Expr → List Expr → Prop
  | nil : ERL r [] []
  | cons : ER r e e' → ERL r es es' → ERL r (e :: es) (e' :: es')
/-- Alternatives: related under every number of bound fields. -/
inductive ERA : Ren → List Expr → List Expr → Prop
  | nil : ERA r [] []
  | cons : (∀ m, ER (Ren.liftN m r) a a') → ERA r as as' → ERA r (a :: as) (a' :: as')
/-- The `let` chain of the case-of-constructor rule: `m` fields are already
bound on the contractum side only. -/
inductive CC : Ren → Nat → List Expr → Expr → Expr → Prop
  | nil : ER (Ren.liftN m r) alt e' → CC r m [] alt e'
  | cons : isValueForm v = true → ER (Ren.addRN m r) v v' → CC r (m + 1) vs alt rest →
      CC r m (v :: vs) alt (.letE v' rest)
end

/-! ## Reflexivity -/

mutual
theorem ER.refl : ∀ e : Expr, ER some e e
  | .var i => .var rfl
  | .lit _ => .lit
  | .fn _ _ _ b => .fn (by rw [Ren.lift_some, Ren.lift_some]; exact ER.refl b)
  | .app f a => .app (ER.refl f) (ER.refl a)
  | .letE v b => .letE (ER.refl v) (by rw [Ren.lift_some]; exact ER.refl b)
  | .ref _ _ => .ref
  | .con _ _ _ as => .con (ERL.refl as)
  | .case s alts => .case (ER.refl s) (ERA.refl alts)
  | .prim _ as => .prim (ERL.refl as)
  | .ite c t e => .ite (ER.refl c) (ER.refl t) (ER.refl e)
  | .perform _ a => .perform (ER.refl a)
  | .fail _ _ => .fail
theorem ERL.refl : ∀ es : List Expr, ERL some es es
  | [] => .nil
  | e :: es => .cons (ER.refl e) (ERL.refl es)
theorem ERA.refl : ∀ es : List Expr, ERA some es es
  | [] => .nil
  | e :: es => .cons (fun m => by rw [Ren.liftN_some]; exact ER.refl e) (ERA.refl es)
end

mutual
/-- A term closed below `k` is related to itself by any renaming that is the
identity below `k`. -/
theorem ER.of_closed : ∀ (k : Nat) (r : Ren) (e : Expr), closedAt k e = true →
    (∀ i, i < k → r i = some i) → ER r e e
  | k, r, .var i, h, hr => by
    simp [closedAt] at h; exact .var (hr i h)
  | _, _, .lit _, _, _ => .lit
  | _, _, .ref _ _, _, _ => .ref
  | _, _, .fail _ _, _, _ => .fail
  | k, r, .fn _ _ _ b, h, hr => by
    simp only [closedAt] at h
    refine .fn (ER.of_closed (k + 2) _ b h fun i hi => ?_)
    cases i with
    | zero => rfl
    | succ i =>
      cases i with
      | zero => rfl
      | succ i => show ((r i).map (· + 1)).map (· + 1) = _; rw [hr i (by omega)]; rfl
  | k, r, .app f a, h, hr => by
    simp only [closedAt, Bool.and_eq_true] at h
    exact .app (ER.of_closed k r f h.1 hr) (ER.of_closed k r a h.2 hr)
  | k, r, .letE v b, h, hr => by
    simp only [closedAt, Bool.and_eq_true] at h
    refine .letE (ER.of_closed k r v h.1 hr) (ER.of_closed (k + 1) _ b h.2 fun i hi => ?_)
    cases i with
    | zero => rfl
    | succ i => show (r i).map (· + 1) = _; rw [hr i (by omega)]; rfl
  | k, r, .con _ _ _ as, h, hr => by
    simp only [closedAt] at h; exact .con (ERL.of_closed k r as h hr)
  | k, r, .case s alts, h, hr => by
    simp only [closedAt, Bool.and_eq_true] at h
    exact .case (ER.of_closed k r s h.1 hr) (ERA.of_closed k r alts h.2 hr)
  | k, r, .prim _ as, h, hr => by
    simp only [closedAt] at h; exact .prim (ERL.of_closed k r as h hr)
  | k, r, .ite c t e, h, hr => by
    simp only [closedAt, Bool.and_eq_true] at h
    exact .ite (ER.of_closed k r c h.1.1 hr) (ER.of_closed k r t h.1.2 hr) (ER.of_closed k r e h.2 hr)
  | k, r, .perform _ a, h, hr => by
    simp only [closedAt] at h; exact .perform (ER.of_closed k r a h hr)
theorem ERL.of_closed : ∀ (k : Nat) (r : Ren) (es : List Expr), closedAtList k es = true →
    (∀ i, i < k → r i = some i) → ERL r es es
  | _, _, [], _, _ => .nil
  | k, r, e :: es, h, hr => by
    simp only [closedAtList, Bool.and_eq_true] at h
    exact .cons (ER.of_closed k r e h.1 hr) (ERL.of_closed k r es h.2 hr)
theorem ERA.of_closed : ∀ (k : Nat) (r : Ren) (es : List Expr), closedAtList k es = true →
    (∀ i, i < k → r i = some i) → ERA r es es
  | _, _, [], _, _ => .nil
  | k, r, e :: es, h, hr => by
    simp only [closedAtList, Bool.and_eq_true] at h
    exact .cons (fun m => ER.of_closed k _ e h.1 (Ren.liftN_id_below hr m))
      (ERA.of_closed k r es h.2 hr)
end

/-! ## Binding correctness: `rename` produces `ER`-related terms -/

mutual
/-- **Binding correctness.**  A successful renaming relates the term to its
image by the renaming `Ren.liftN c f`. -/
theorem rename_spec (f : Ren) : ∀ (c : Nat) (e e' : Expr), rename f c e = some e' →
    ER (Ren.liftN c f) e e'
  | c, .var i, e', h => by
    simp only [rename] at h
    split at h
    · simp at h; subst h; exact .var (Ren.liftN_lt c f i (by assumption))
    · rename_i hi
      cases hf : f (i - c) with
      | none => simp [hf] at h
      | some j =>
        simp [hf] at h; subst h
        refine .var ?_
        rw [liftN_apply]; simp [hi, hf]
  | _, .lit _, e', h => by simp [rename] at h; subst h; exact .lit
  | _, .ref _ _, e', h => by simp [rename] at h; subst h; exact .ref
  | _, .fail _ _, e', h => by simp [rename] at h; subst h; exact .fail
  | c, .fn d L t b, e', h => by
    simp only [rename] at h
    cases hb : rename f (c + 2) b with
    | none => simp [hb] at h
    | some b' => simp [hb] at h; subst h; exact .fn (rename_spec f (c + 2) b b' hb)
  | c, .app g a, e', h => by
    simp only [rename] at h
    cases hg : rename f c g <;> cases ha : rename f c a <;> simp [hg, ha] at h
    subst h; exact .app (rename_spec f c g _ hg) (rename_spec f c a _ ha)
  | c, .letE v b, e', h => by
    simp only [rename] at h
    cases hv : rename f c v <;> cases hb : rename f (c + 1) b <;> simp [hv, hb] at h
    subst h; exact .letE (rename_spec f c v _ hv) (rename_spec f (c + 1) b _ hb)
  | c, .con t ts k as, e', h => by
    simp only [rename] at h
    cases has : renameList f c as with
    | none => simp [has] at h
    | some as' => simp [has] at h; subst h; exact .con (renameList_spec f c as as' has)
  | c, .case s alts, e', h => by
    simp only [rename] at h
    cases hs : rename f c s with
    | none => simp [hs] at h
    | some s' =>
      simp only [hs] at h
      split at h
      · simp at h; subst h
        exact .case (rename_spec f c s s' hs)
          (ERA.of_closed c _ alts (by assumption) fun i hi => Ren.liftN_lt c f i hi)
      · simp at h
  | c, .prim p as, e', h => by
    simp only [rename] at h
    cases has : renameList f c as with
    | none => simp [has] at h
    | some as' => simp [has] at h; subst h; exact .prim (renameList_spec f c as as' has)
  | c, .ite a b e, e', h => by
    simp only [rename] at h
    cases ha : rename f c a <;> cases hb : rename f c b <;> cases he : rename f c e <;>
      simp [ha, hb, he] at h
    subst h
    exact .ite (rename_spec f c a _ ha) (rename_spec f c b _ hb) (rename_spec f c e _ he)
  | c, .perform op a, e', h => by
    simp only [rename] at h
    cases ha : rename f c a with
    | none => simp [ha] at h
    | some a' => simp [ha] at h; subst h; exact .perform (rename_spec f c a a' ha)
theorem renameList_spec (f : Ren) : ∀ (c : Nat) (es es' : List Expr),
    renameList f c es = some es' → ERL (Ren.liftN c f) es es'
  | _, [], es', h => by simp [renameList] at h; subst h; exact .nil
  | c, e :: es, es', h => by
    simp only [renameList] at h
    cases he : rename f c e <;> cases hes : renameList f c es <;> simp [he, hes] at h
    subst h; exact .cons (rename_spec f c e _ he) (renameList_spec f c es _ hes)
end

/-- Shifting relates a term to its shift by `Ren.addRN d some`. -/
theorem shift_spec {d : Nat} {e e' : Expr} (h : shift 0 d e = some e') : ER (Ren.addRN d some) e e' := by
  unfold shift at h
  split at h
  · rename_i hd; subst hd; simp at h; subst h; exact ER.refl e
  · have := rename_spec (shiftF d) 0 e e' h
    rwa [Ren.liftN, shiftF_eq] at this

/-- Unshifting at cutoff `c` relates a term to its image by `liftN c (drop some)`. -/
theorem unshift_spec {c : Nat} {e e' : Expr} (h : unshift c e = some e') :
    ER (Ren.liftN c (Ren.drop some)) e e' := by
  have := rename_spec unshiftF c e e' h
  rwa [unshiftF_eq] at this

/-! ## Stability under type instantiation -/

theorem substTyList_lits (σ : List Ty) : ∀ ls : List Lit, Expr.substTyList σ (ls.map .lit) = ls.map .lit
  | [] => rfl
  | l :: ls => by simp [Expr.substTyList, Expr.substTy, substTyList_lits σ ls]

theorem substTyList_getElem? (σ : List Ty) : ∀ (es : List Expr) (k : Nat),
    (Expr.substTyList σ es)[k]? = (es[k]?).map (Expr.substTy σ)
  | [], _ => rfl
  | _ :: _, 0 => rfl
  | _ :: es, k + 1 => by simp [Expr.substTyList, substTyList_getElem? σ es k]

theorem isValueForm_substTy (σ : List Ty) (e : Expr) : isValueForm (e.substTy σ) = isValueForm e := by
  cases e <;> rfl

theorem isTotalValue_substTy (σ : List Ty) (e : Expr) : isTotalValue (e.substTy σ) = isTotalValue e := by
  cases e <;> rfl

mutual
theorem ER.substTy (σ : List Ty) : ER r e e' → ER r (e.substTy σ) (e'.substTy σ)
  | .var h => .var h
  | .lit => .lit
  | .fn h => .fn (h.substTy σ)
  | .app h1 h2 => .app (h1.substTy σ) (h2.substTy σ)
  | .letE h1 h2 => .letE (h1.substTy σ) (h2.substTy σ)
  | .ref => .ref
  | .con h => .con (h.substTy σ)
  | .case h1 h2 => .case (h1.substTy σ) (h2.substTy σ)
  | .prim h => .prim (h.substTy σ)
  | .ite h1 h2 h3 => .ite (h1.substTy σ) (h2.substTy σ) (h3.substTy σ)
  | .perform h => .perform (h.substTy σ)
  | .fail => .fail
  | .fold (ls := ls) h => by
    simp only [Expr.substTy, substTyList_lits]
    rw [Prim.substTy_of_arrOp?_none σ (Prim.arrOp?_of_eval_ok h)]; exact .fold h
  | .iteT h => .iteT (h.substTy σ)
  | .iteF h => .iteF (h.substTy σ)
  | .letElim (v := v) hv h => .letElim (by rw [isTotalValue_substTy]; exact hv) (h.substTy σ)
  | .beta (v := v) hv h1 h2 =>
    .beta (by rw [isValueForm_substTy]; exact hv) (h1.substTy σ) (h2.substTy σ)
  | .caseCon (alts := alts) (k := k) halt hc => by
    simp only [Expr.substTy]
    exact .caseCon (by rw [substTyList_getElem?, halt]; rfl) (hc.substTy σ)
theorem ERL.substTy (σ : List Ty) : ERL r es es' → ERL r (Expr.substTyList σ es) (Expr.substTyList σ es')
  | .nil => .nil
  | .cons h hs => .cons (h.substTy σ) (hs.substTy σ)
theorem ERA.substTy (σ : List Ty) : ERA r es es' → ERA r (Expr.substTyList σ es) (Expr.substTyList σ es')
  | .nil => .nil
  | .cons h hs => .cons (fun m => (h m).substTy σ) (hs.substTy σ)
theorem CC.substTy (σ : List Ty) : CC r m vs alt e' →
    CC r m (Expr.substTyList σ vs) (alt.substTy σ) (e'.substTy σ)
  | .nil h => .nil (h.substTy σ)
  | .cons (v := v) hv h hs => .cons (by rw [isValueForm_substTy]; exact hv) (h.substTy σ) (hs.substTy σ)
end

/-! ## Lookups in related alternatives -/

theorem ERA.get : ∀ {alts alts' : List Expr} (k : Nat), ERA r alts alts' →
    (alts[k]? = none ∧ alts'[k]? = none) ∨
      ∃ alt alt', alts[k]? = some alt ∧ alts'[k]? = some alt' ∧ ∀ m, ER (Ren.liftN m r) alt alt'
  | _, _, _, .nil => .inl ⟨rfl, rfl⟩
  | _, _, 0, .cons h _ => .inr ⟨_, _, rfl, rfl, h⟩
  | _, _, k + 1, .cons _ hs => by simpa using ERA.get k hs

/-! ## Values, environments, frames, configurations -/

mutual
/-- Related runtime values. -/
inductive VR : Value → Value → Prop
  | lit : VR (.lit l) (.lit l)
  | clo {r : Ren} : (∀ i j, r i = some j → OVR env[i]? env'[j]?) → ER r.lift.lift b b' →
      VR (.clo env b) (.clo env' b')
  | con : Forall2 VR vs vs' → VR (.con t k vs) (.con t k vs')
  | arr : Forall2 VR vs vs' → VR (.arr ⟨vs⟩) (.arr ⟨vs'⟩)
/-- Related lookup results. -/
inductive OVR : Option Value → Option Value → Prop
  | none : OVR none none
  | some : VR w w' → OVR (some w) (some w')
end

/-- Environments related along a renaming: every lookup the renaming allows
gives related results or fails on both sides. -/
def EnvR (r : Ren) (env env' : List Value) : Prop := ∀ i j, r i = some j → OVR env[i]? env'[j]?

theorem VR.clo' (h : EnvR r env env') (hb : ER r.lift.lift b b') : VR (.clo env b) (.clo env' b') :=
  .clo h hb

mutual
/-- **Related values are observationally equal** (closures are opaque). -/
theorem VR.observe_eq : ∀ {v v' : Value}, VR v v' → v.observe = v'.observe
  | .lit _, _, h => by cases h; rfl
  | .clo _ _, _, h => by cases h; rfl
  | .con _ _ _, _, h => by
    cases h with
    | con h2 => simp only [Value.observe, VR.observeList_eq h2]
  | .arr ⟨_⟩, _, h => by
    cases h with
    | arr h2 => simp only [Value.observe, VR.observeList_eq h2]
theorem VR.observeList_eq : ∀ {vs vs' : List Value}, Forall2 VR vs vs' →
    Value.observeList vs = Value.observeList vs'
  | [], _, h => by cases h; rfl
  | _ :: _, _, h => by
    cases h with
    | cons h1 h2 => simp only [Value.observeList, VR.observe_eq h1, VR.observeList_eq h2]
end

mutual
theorem VR.refl : ∀ v : Value, VR v v
  | .lit _ => .lit
  | .clo env b => .clo (r := some) (fun i j h => by
      cases h; exact OVR.refl_get env i)
      (by rw [Ren.lift_some, Ren.lift_some]; exact ER.refl b)
  | .con _ _ vs => .con (VR.reflList vs)
  | .arr ⟨vs⟩ => .arr (VR.reflList vs)
theorem VR.reflList : ∀ vs : List Value, Forall2 VR vs vs
  | [] => .nil
  | v :: vs => .cons (VR.refl v) (VR.reflList vs)
theorem OVR.refl_get : ∀ (env : List Value) (i : Nat), OVR env[i]? env[i]?
  | [], _ => .none
  | v :: _, 0 => .some (VR.refl v)
  | _ :: env, i + 1 => by simpa using OVR.refl_get env i
end

theorem OVR.cases' {a b : Option Value} (h : OVR a b) :
    (a = Option.none ∧ b = Option.none) ∨ ∃ w w', a = Option.some w ∧ b = Option.some w' ∧ VR w w' := by
  cases h with
  | none => exact .inl ⟨rfl, rfl⟩
  | some h => exact .inr ⟨_, _, rfl, rfl, h⟩

theorem EnvR.nil (r : Ren) : EnvR r [] [] := fun _ _ _ => by simpa using OVR.none

theorem EnvR.lift (hw : VR w w') (h : EnvR r env env') : EnvR r.lift (w :: env) (w' :: env') := by
  intro i j hij
  cases i with
  | zero => simp [Ren.lift] at hij; subst hij; exact .some hw
  | succ i =>
    simp only [Ren.lift] at hij
    cases hr : r i with
    | none => simp [hr] at hij
    | some j₀ => simp [hr] at hij; subst hij; simpa using h i j₀ hr

theorem EnvR.drop (h : EnvR r env env') : EnvR r.drop (w :: env) env' := by
  intro i j hij
  cases i with
  | zero => simp [Ren.drop] at hij
  | succ i => simpa using h i j hij

theorem EnvR.addR (h : EnvR r env env') : EnvR r.addR env (w' :: env') := by
  intro i j hij
  simp only [Ren.addR] at hij
  cases hr : r i with
  | none => simp [hr] at hij
  | some j₀ => simp [hr] at hij; subst hij; simpa using h i j₀ hr

theorem EnvR.addRN (h : EnvR r env env') : ∀ ws : List Value, EnvR (Ren.addRN ws.length r) env (ws ++ env')
  | [] => h
  | _ :: ws => by simpa [Ren.addRN] using (EnvR.addRN h ws).addR

theorem EnvR.liftN (h : EnvR r env env') : ∀ {ws ws' : List Value}, Forall2 VR ws ws' →
    EnvR (Ren.liftN ws.length r) (ws ++ env) (ws' ++ env')
  | _, _, .nil => h
  | _, _, .cons hw hs => by simpa [Ren.liftN] using (EnvR.liftN h hs).lift hw

theorem Forall2.length_eq {R : α → β → Prop} : ∀ {as : List α} {bs : List β}, Forall2 R as bs →
    as.length = bs.length
  | _, _, .nil => rfl
  | _, _, .cons _ h => by simp [Forall2.length_eq h]

/-- Related continuation frames. -/
inductive FR : Frame → Frame → Prop
  | appArg : EnvR r env env' → ER r a a' → FR (.appArg env a) (.appArg env' a')
  | appFun : VR f f' → FR (.appFun f) (.appFun f')
  | letBody : EnvR r env env' → ER r.lift b b' → FR (.letBody env b) (.letBody env' b')
  | conArgs : Forall2 VR done done' → EnvR r env env' → ERL r rest rest' →
      FR (.conArgs t k done env rest) (.conArgs t k done' env' rest')
  | caseAlts : EnvR r env env' → ERA r alts alts' → FR (.caseAlts env alts) (.caseAlts env' alts')
  | primArgs : Forall2 VR done done' → EnvR r env env' → ERL r rest rest' →
      FR (.primArgs p done env rest) (.primArgs p done' env' rest')
  | iteBranch : EnvR r env env' → ER r t t' → ER r e e' →
      FR (.iteBranch env t e) (.iteBranch env' t' e')
  | performArg : FR (.performArg op) (.performArg op)

/-- Related machine configurations. -/
inductive CR : Config → Config → Prop
  | eval : EnvR r env env' → ER r e e' → Forall2 FR k k' → CR (.eval e env k) (.eval e' env' k')
  | ret : VR v v' → Forall2 FR k k' → CR (.ret v k) (.ret v' k')

end Noema.Rewrite

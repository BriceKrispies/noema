import Noema.Rewrite.Sound
/-!
# A normalisation and canonicalisation system

The designated system `NStep` rewrites, at any position, with

* constant folding of a primitive applied to literals when the primitive
  does *not* fail (`int.div 1 0` is left alone, preserving the failure), and
* `if true then a else b → a`, `if false then a else b → b`.

Results:

* **Termination** (`nstep_size_lt`, `nstep_wf`): every step strictly
  decreases `size` (literals count 1, primitive nodes 2), so there is no
  infinite rewrite sequence.
* **Canonical forms** (`norm`): a structural function with
  `norm_reach` (every expression rewrites to `norm e`), `norm_normal`
  (`norm e` admits no step) and `nstep_norm` (a step does not change `norm`).
* **Confluence** (`nstep_confluent`): any two rewrite sequences from the same
  expression can be joined; normal forms are unique (`normal_form_unique`).
  The proof is direct: `norm` is invariant under steps, so both ends rewrite
  to the same `norm e`.
* **Soundness** (`norm_obsEq`): `ObsEq P e (norm e)`, since `NStep ⊆ Rw`.
-/
namespace Noema.Rewrite

/-- The base rules of the normalisation system. -/
inductive NBase : Expr → Expr → Prop
  | fold : p.eval ls = .ok l → NBase (.prim p (ls.map .lit)) (.lit l)
  | iteTrue : NBase (.ite (.lit (.bool true)) a b) a
  | iteFalse : NBase (.ite (.lit (.bool false)) a b) b

abbrev NStep := Ctx NBase

theorem NBase.toBaseRw : NBase e e' → BaseRw e e'
  | .fold h => .fold h
  | .iteTrue => .iteTrue
  | .iteFalse => .iteFalse

theorem NStep.toRw (h : NStep e e') : Rw e e' := h.mono fun _ _ => NBase.toBaseRw

/-- Reflexive-transitive closure. -/
inductive Star (R : α → α → Prop) : α → α → Prop
  | refl : Star R a a
  | step : R a b → Star R b c → Star R a c

theorem Star.trans {R : α → α → Prop} : Star R a b → Star R b c → Star R a c
  | .refl, h => h
  | .step h1 h2, h => .step h1 (h2.trans h)

theorem Star.eq_or_step {R : α → α → Prop} : Star R a b → a = b ∨ ∃ c, R a c
  | .refl => .inl rfl
  | .step h _ => .inr ⟨_, h⟩

theorem Star.single {R : α → α → Prop} (h : R a b) : Star R a b := .step h .refl

theorem Star.lift {R : α → α → Prop} {S : β → β → Prop} (f : α → β) (hf : ∀ x y, R x y → S (f x) (f y)) :
    Star R a b → Star S (f a) (f b)
  | .refl => .refl
  | .step h1 h2 => .step (hf _ _ h1) (h2.lift f hf)

/-! ## Size and termination -/

mutual
def size : Expr → Nat
  | .var _ | .lit _ | .ref _ _ | .fail _ _ => 1
  | .fn _ _ _ b => 1 + size b
  | .app f a => 1 + size f + size a
  | .letE v b => 1 + size v + size b
  | .con _ _ _ as => 1 + sizeList as
  | .case s alts => 1 + size s + sizeList alts
  | .prim _ as => 2 + sizeList as
  | .ite c t e => 1 + size c + size t + size e
  | .perform _ a => 1 + size a
def sizeList : List Expr → Nat
  | [] => 0
  | e :: es => size e + sizeList es
end

mutual
/-- **Termination measure**: every normalisation step decreases `size`. -/
theorem nstep_size_lt : NStep e e' → size e' < size e
  | .base (.fold _) => by simp [size]; omega
  | .base .iteTrue => by simp [size]; omega
  | .base .iteFalse => by simp [size]; omega
  | .fn h => by have := nstep_size_lt h; simp [size]; omega
  | .appF h => by have := nstep_size_lt h; simp [size]; omega
  | .appA h => by have := nstep_size_lt h; simp [size]; omega
  | .letV h => by have := nstep_size_lt h; simp [size]; omega
  | .letB h => by have := nstep_size_lt h; simp [size]; omega
  | .con h => by have := nstepList_size_lt h; simp [size]; omega
  | .caseS h => by have := nstep_size_lt h; simp [size]; omega
  | .caseA h => by have := nstepList_size_lt h; simp [size]; omega
  | .prim h => by have := nstepList_size_lt h; simp [size]; omega
  | .iteC h => by have := nstep_size_lt h; simp [size]; omega
  | .iteT h => by have := nstep_size_lt h; simp [size]; omega
  | .iteE h => by have := nstep_size_lt h; simp [size]; omega
  | .perform h => by have := nstep_size_lt h; simp [size]; omega
theorem nstepList_size_lt : CtxList NBase es es' → sizeList es' < sizeList es
  | .head h => by have := nstep_size_lt h; simp [sizeList]; omega
  | .tail h => by have := nstepList_size_lt h; simp [sizeList]; omega
end

/-- **Termination**: there is no infinite sequence of normalisation steps. -/
theorem nstep_wf : WellFounded (fun e' e : Expr => NStep e e') :=
  Subrelation.wf (fun h => nstep_size_lt h) (measure size).wf

theorem star_size_le : Star NStep e e' → size e' ≤ size e
  | .refl => Nat.le_refl _
  | .step h hs => Nat.le_trans (star_size_le hs) (Nat.le_of_lt (nstep_size_lt h))

/-! ## Canonical forms -/

/-- The literals of a list of literal expressions. -/
def litsOf : List Expr → Option (List Lit)
  | [] => some []
  | .lit l :: es => (litsOf es).map (l :: ·)
  | _ :: _ => none

theorem litsOf_spec : ∀ {es : List Expr} {ls : List Lit}, litsOf es = some ls → es = ls.map .lit
  | [], ls, h => by simp [litsOf] at h; subst h; rfl
  | .lit l :: es, ls, h => by
    simp only [litsOf] at h
    cases he : litsOf es with
    | none => simp [he] at h
    | some ls' => simp [he] at h; subst h; simp [litsOf_spec he]
  | .var _ :: _, _, h | .fn _ _ _ _ :: _, _, h | .app _ _ :: _, _, h | .letE _ _ :: _, _, h
  | .ref _ _ :: _, _, h | .con _ _ _ _ :: _, _, h | .case _ _ :: _, _, h | .prim _ _ :: _, _, h
  | .ite _ _ _ :: _, _, h | .perform _ _ :: _, _, h | .fail _ _ :: _, _, h => by simp [litsOf] at h

theorem litsOf_lits : ∀ ls : List Lit, litsOf (ls.map .lit) = some ls
  | [] => rfl
  | l :: ls => by simp [litsOf, litsOf_lits ls]

def foldPrim (p : Prim) (as : List Expr) : Expr :=
  match litsOf as with
  | some ls =>
    match p.eval ls with
    | .ok l => .lit l
    | .error _ => .prim p as
  | none => .prim p as

def normIte (c t e : Expr) : Expr :=
  match c with
  | .lit (.bool true) => t
  | .lit (.bool false) => e
  | _ => .ite c t e

mutual
/-- The canonical form: normalise children, then fold / select. -/
def norm : Expr → Expr
  | .var i => .var i
  | .lit l => .lit l
  | .fn d L c b => .fn d L c (norm b)
  | .app f a => .app (norm f) (norm a)
  | .letE v b => .letE (norm v) (norm b)
  | .ref d ts => .ref d ts
  | .con t ts k as => .con t ts k (normList as)
  | .case s alts => .case (norm s) (normList alts)
  | .prim p as => foldPrim p (normList as)
  | .ite c t e => normIte (norm c) (norm t) (norm e)
  | .perform op a => .perform op (norm a)
  | .fail ty m => .fail ty m
def normList : List Expr → List Expr
  | [] => []
  | e :: es => norm e :: normList es
end

theorem normList_lits : ∀ ls : List Lit, normList (ls.map .lit) = ls.map .lit
  | [] => rfl
  | l :: ls => by simp [normList, norm, normList_lits ls]

/-! ### Invariance under steps -/

mutual
theorem nstep_norm : NStep e e' → norm e = norm e'
  | .base (.fold (ls := ls) h) => by
    simp [norm, normList_lits, foldPrim, litsOf_lits, h]
  | .base .iteTrue => by simp [norm, normIte]
  | .base .iteFalse => by simp [norm, normIte]
  | .fn h => by simp [norm, nstep_norm h]
  | .appF h => by simp [norm, nstep_norm h]
  | .appA h => by simp [norm, nstep_norm h]
  | .letV h => by simp [norm, nstep_norm h]
  | .letB h => by simp [norm, nstep_norm h]
  | .con h => by simp [norm, nstepList_norm h]
  | .caseS h => by simp [norm, nstep_norm h]
  | .caseA h => by simp [norm, nstepList_norm h]
  | .prim h => by simp [norm, nstepList_norm h]
  | .iteC h => by simp [norm, nstep_norm h]
  | .iteT h => by simp [norm, nstep_norm h]
  | .iteE h => by simp [norm, nstep_norm h]
  | .perform h => by simp [norm, nstep_norm h]
theorem nstepList_norm : CtxList NBase es es' → normList es = normList es'
  | .head h => by simp [normList, nstep_norm h]
  | .tail h => by simp [normList, nstepList_norm h]
end

theorem star_norm : Star NStep e e' → norm e = norm e'
  | .refl => rfl
  | .step h hs => (nstep_norm h).trans (star_norm hs)

/-! ### Reaching the canonical form -/

theorem starList_cons {e e' : Expr} {es es' : List Expr} (h1 : Star NStep e e')
    (h2 : Star (CtxList NBase) es es') : Star (CtxList NBase) (e :: es) (e' :: es') :=
  (h1.lift (· :: es) fun _ _ h => CtxList.head h).trans (h2.lift (e' :: ·) fun _ _ h => CtxList.tail h)

theorem foldPrim_reach (p : Prim) (as : List Expr) : Star NStep (.prim p as) (foldPrim p as) := by
  unfold foldPrim
  split
  · rename_i ls hl
    split
    · rename_i l he; rw [litsOf_spec hl]; exact .single (.base (.fold he))
    · exact .refl
  · exact .refl

theorem normIte_reach (c t e : Expr) : Star NStep (.ite c t e) (normIte c t e) := by
  unfold normIte
  split
  · exact .single (.base .iteTrue)
  · exact .single (.base .iteFalse)
  · exact .refl

mutual
/-- Every expression rewrites to its canonical form. -/
theorem norm_reach : ∀ e : Expr, Star NStep e (norm e)
  | .var _ | .lit _ | .ref _ _ | .fail _ _ => .refl
  | .fn d L c b => (norm_reach b).lift (Expr.fn d L c) fun _ _ h => Ctx.fn h
  | .app f a =>
    ((norm_reach f).lift (Expr.app · a) fun _ _ h => Ctx.appF h).trans
      ((norm_reach a).lift (Expr.app (norm f) ·) fun _ _ h => Ctx.appA h)
  | .letE v b =>
    ((norm_reach v).lift (Expr.letE · b) fun _ _ h => Ctx.letV h).trans
      ((norm_reach b).lift (Expr.letE (norm v) ·) fun _ _ h => Ctx.letB h)
  | .con t ts k as => (normList_reach as).lift (Expr.con t ts k) fun _ _ h => Ctx.con h
  | .case s alts =>
    ((norm_reach s).lift (Expr.case · alts) fun _ _ h => Ctx.caseS h).trans
      ((normList_reach alts).lift (Expr.case (norm s)) fun _ _ h => Ctx.caseA h)
  | .prim p as => ((normList_reach as).lift (Expr.prim p) fun _ _ h => Ctx.prim h).trans (foldPrim_reach p _)
  | .ite c t e =>
    (((norm_reach c).lift (Expr.ite · t e) fun _ _ h => Ctx.iteC h).trans
      (((norm_reach t).lift (Expr.ite (norm c) · e) fun _ _ h => Ctx.iteT h).trans
        ((norm_reach e).lift (Expr.ite (norm c) (norm t) ·) fun _ _ h => Ctx.iteE h))).trans
      (normIte_reach _ _ _)
  | .perform op a => (norm_reach a).lift (Expr.perform op) fun _ _ h => Ctx.perform h
theorem normList_reach : ∀ es : List Expr, Star (CtxList NBase) es (normList es)
  | [] => .refl
  | e :: es => starList_cons (norm_reach e) (normList_reach es)
end

theorem norm_idem (e : Expr) : norm (norm e) = norm e := (star_norm (norm_reach e)).symm

/-- **Canonical forms are normal**: no step applies to `norm e`. -/
theorem norm_normal (e x : Expr) : ¬ NStep (norm e) x := by
  intro h
  have h1 := nstep_size_lt h
  have h2 : norm x = norm e := by rw [← nstep_norm h, norm_idem]
  have h3 := star_size_le (norm_reach x)
  rw [h2] at h3
  omega

/-- **Normal forms are unique**: any normal form reachable from `e` is `norm e`. -/
theorem normal_form_unique {e n : Expr} (h : Star NStep e n) (hn : ∀ x, ¬ NStep n x) : n = norm e := by
  rw [star_norm h]
  rcases (norm_reach n).eq_or_step with h1 | ⟨_, h1⟩
  · exact h1
  · exact absurd h1 (hn _)

/-- **Confluence** of the normalisation system. -/
theorem nstep_confluent {e a b : Expr} (ha : Star NStep e a) (hb : Star NStep e b) :
    ∃ d, Star NStep a d ∧ Star NStep b d :=
  ⟨norm e, by rw [star_norm ha]; exact norm_reach a, by rw [star_norm hb]; exact norm_reach b⟩

theorem Star.toRwStar : Star NStep e e' → RwStar e e'
  | .refl => .refl
  | .step h hs => .step h.toRw hs.toRwStar

/-- **Soundness of normalisation.** -/
theorem norm_obsEq (P : Program) (e : Expr) : ObsEq P e (norm e) :=
  RwStar.obsEq (norm_reach e).toRwStar

/-- Normalisation never introduces new references. -/
theorem norm_refs_subset (e : Expr) : ∀ x ∈ (norm e).refs, x ∈ e.refs :=
  RwStar.refs_subset (norm_reach e).toRwStar

end Noema.Rewrite

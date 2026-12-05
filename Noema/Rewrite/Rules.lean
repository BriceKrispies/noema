import Noema.Rewrite.Normal
/-!
# Rewrite rules as data

* `Pat`: expressions with metavariables `mv n`; in a *replacement* a pattern
  may also apply a template operation (`TmplOp`: unshift, beta body, case
  of constructor, constant folding), which never matches in a pattern.
* `Pat.matchE p e σ`: first-order matching extending a substitution `σ`
  (a metavariable that occurs twice must match equal subterms).
  **Verified matcher** (`Pat.matchE_sound`): if matching succeeds with `σ'`,
  instantiating the pattern with `σ'` gives back exactly the term.
  Instantiation `Pat.inst` is a (total, deterministic) function into
  `Option Expr`.
* `Side`: side conditions on metavariables (value form, total value form,
  integer literal), decided by `Side.check`.
* `RewriteRule`: name, pattern, replacement, side conditions and the name of
  its soundness theorem; `RewriteRule.apply` matches, checks the side
  conditions and instantiates the replacement.
* `registry`: the proven rules.  `registry_sound`: every application of a
  registered rule is a `BaseRw` instance, hence (`registry_apply_obsEq`) an
  observational equivalence.
* `applyAt path f e`: apply `f` at the position `path` (child indices) of
  `e`; `applyAt_rw`: a successful application of a sound rule at any
  position is a `Rw` step (`RewriteRule.applyAt_obsEq`).
-/
namespace Noema.Rewrite

/-- Template operations, usable only in replacements. -/
inductive TmplOp where
  /-- `unshift 0` of the argument (fails if index 0 occurs). -/
  | unshift0
  /-- The body of a `fn` argument, unshifted at index 1 (fails if the
  function refers to itself). -/
  | betaBody
  /-- `case (con t ts k vs) alts ↦ let vs in alts[k]` (value-form fields). -/
  | caseCon
  /-- Constant folding of `prim p lits` when the primitive does not fail. -/
  | fold
  deriving Repr, DecidableEq

def asFn : Expr → Option Expr
  | .fn _ _ _ b => some b
  | _ => none

def asCase : Expr → Option (Expr × List Expr)
  | .case s alts => some (s, alts)
  | _ => none

def asCon : Expr → Option (TypeId × List Ty × Nat × List Expr)
  | .con t ts k vs => some (t, ts, k, vs)
  | _ => none

def asPrim : Expr → Option (Prim × List Expr)
  | .prim p as => some (p, as)
  | _ => none

theorem asFn_spec {e b : Expr} (h : asFn e = some b) : ∃ d L c, e = .fn d L c b := by
  cases e <;> simp [asFn] at h; subst h; exact ⟨_, _, _, rfl⟩

theorem asCase_spec {e s : Expr} {alts : List Expr} (h : asCase e = some (s, alts)) : e = .case s alts := by
  cases e <;> simp [asCase] at h; obtain ⟨rfl, rfl⟩ := h; rfl

theorem asCon_spec {e : Expr} {t : TypeId} {ts : List Ty} {k : Nat} {vs : List Expr}
    (h : asCon e = some (t, ts, k, vs)) : e = .con t ts k vs := by
  cases e <;> simp [asCon] at h; obtain ⟨rfl, rfl, rfl, rfl⟩ := h; rfl

theorem asPrim_spec {e : Expr} {p : Prim} {as : List Expr} (h : asPrim e = some (p, as)) : e = .prim p as := by
  cases e <;> simp [asPrim] at h; obtain ⟨rfl, rfl⟩ := h; rfl

def opBetaBody (f : Expr) : Option Expr :=
  match asFn f with
  | some b => unshift 1 b
  | none => none

def opCaseCon (e : Expr) : Option Expr :=
  match asCase e with
  | some (s, alts) =>
    match asCon s with
    | some (_, _, k, vs) =>
      match alts[k]? with
      | some alt => caseLets 0 vs alt
      | none => none
    | none => none
  | none => none

def opFold (e : Expr) : Option Expr :=
  match asPrim e with
  | some (p, as) =>
    match litsOf as with
    | some ls =>
      match p.eval ls with
      | .ok l => some (.lit l)
      | .error _ => none
    | none => none
  | none => none

theorem opCaseCon_spec {e e' : Expr} (h : opCaseCon e = some e') : BaseRw e e' := by
  unfold opCaseCon at h
  cases h1 : asCase e with
  | none => simp [h1] at h
  | some sa =>
    obtain ⟨s, alts⟩ := sa
    simp only [h1] at h
    cases h2 : asCon s with
    | none => simp [h2] at h
    | some x =>
      obtain ⟨t, ts, k, vs⟩ := x
      simp only [h2] at h
      cases h3 : alts[k]? with
      | none => simp [h3] at h
      | some alt =>
        simp only [h3] at h
        rw [asCase_spec h1, asCon_spec h2]
        exact .caseCon h3 h

theorem opFold_spec {e e' : Expr} (h : opFold e = some e') : BaseRw e e' := by
  unfold opFold at h
  cases h1 : asPrim e with
  | none => simp [h1] at h
  | some pa =>
    obtain ⟨p, as⟩ := pa
    simp only [h1] at h
    cases h2 : litsOf as with
    | none => simp [h2] at h
    | some ls =>
      simp only [h2] at h
      cases h3 : p.eval ls with
      | error _ => simp [h3] at h
      | ok l =>
        simp [h3] at h; subst h
        rw [asPrim_spec h1, litsOf_spec h2]
        exact .fold h3

def TmplOp.eval : TmplOp → List Expr → Option Expr
  | .unshift0, [b] => unshift 0 b
  | .betaBody, [f] => opBetaBody f
  | .caseCon, [e] => opCaseCon e
  | .fold, [e] => opFold e
  | _, _ => none

/-- Patterns (and replacement templates). -/
inductive Pat where
  | mv (n : Nat)
  | var (i : Nat)
  | lit (l : Lit)
  | fn (dom : Ty) (eff : List EffId) (cod : Ty) (body : Pat)
  | app (f a : Pat)
  | letE (v b : Pat)
  | ref (d : DefId) (targs : List Ty)
  | con (t : TypeId) (targs : List Ty) (ctor : Nat) (args : List Pat)
  | case (scrut : Pat) (alts : List Pat)
  | prim (p : Prim) (args : List Pat)
  | ite (c t e : Pat)
  | perform (op : EffId) (arg : Pat)
  | fail (ty : Ty) (msg : String)
  | tmpl (o : TmplOp) (args : List Pat)

/-- Substitutions: metavariable bindings, most recent first. -/
abbrev PSubst := List (Nat × Expr)

def PSubst.find (σ : PSubst) (n : Nat) : Option Expr := (σ.find? (·.1 == n)).map (·.2)

/-- `σ'` extends `σ`. -/
def PSubst.Ext (σ σ' : PSubst) : Prop := ∀ n e, σ.find n = some e → σ'.find n = some e

theorem PSubst.Ext.refl (σ : PSubst) : σ.Ext σ := fun _ _ h => h
theorem PSubst.Ext.trans {σ₁ σ₂ σ₃ : PSubst} (h₁ : σ₁.Ext σ₂) (h₂ : σ₂.Ext σ₃) : σ₁.Ext σ₃ :=
  fun n e h => h₂ n e (h₁ n e h)

theorem PSubst.find_cons_self (σ : PSubst) (n : Nat) (e : Expr) : PSubst.find ((n, e) :: σ) n = some e := by
  simp [PSubst.find]

theorem PSubst.ext_cons {σ : PSubst} {n : Nat} {e : Expr} (h : σ.find n = none) : σ.Ext ((n, e) :: σ) := by
  intro m e' hm
  by_cases hnm : n = m
  · subst hnm; rw [h] at hm; cases hm
  · simp only [PSubst.find, List.find?_cons] at hm ⊢
    have : (n == m) = false := by simp [hnm]
    simp only [this]; exact hm

/-- Bind a metavariable (or check a previous binding). -/
def PSubst.bind (σ : PSubst) (n : Nat) (e : Expr) : Option PSubst :=
  match σ.find n with
  | some e' => if e' = e then some σ else none
  | none => some ((n, e) :: σ)

theorem PSubst.bind_spec {σ σ' : PSubst} {n : Nat} {e : Expr} (h : σ.bind n e = some σ') :
    σ.Ext σ' ∧ σ'.find n = some e := by
  unfold PSubst.bind at h
  cases hf : σ.find n with
  | some e' =>
    simp only [hf] at h
    split at h
    · rename_i he; cases h; subst he; exact ⟨PSubst.Ext.refl _, hf⟩
    · cases h
  | none =>
    simp only [hf] at h; cases h
    exact ⟨PSubst.ext_cons hf, PSubst.find_cons_self _ _ _⟩

mutual
/-- First-order matching of a pattern against an expression. -/
def Pat.matchE : Pat → Expr → PSubst → Option PSubst
  | .mv n, e, σ => σ.bind n e
  | .var i, .var j, σ => if i = j then some σ else none
  | .lit l, .lit l', σ => if l = l' then some σ else none
  | .fn d L c b, .fn d' L' c' b', σ =>
    if d = d' ∧ L = L' ∧ c = c' then Pat.matchE b b' σ else none
  | .app f a, .app f' a', σ =>
    match Pat.matchE f f' σ with
    | some σ₁ => Pat.matchE a a' σ₁
    | none => none
  | .letE v b, .letE v' b', σ =>
    match Pat.matchE v v' σ with
    | some σ₁ => Pat.matchE b b' σ₁
    | none => none
  | .ref d ts, .ref d' ts', σ => if d = d' ∧ ts = ts' then some σ else none
  | .con t ts k as, .con t' ts' k' as', σ =>
    if t = t' ∧ ts = ts' ∧ k = k' then Pat.matchL as as' σ else none
  | .case s alts, .case s' alts', σ =>
    match Pat.matchE s s' σ with
    | some σ₁ => Pat.matchL alts alts' σ₁
    | none => none
  | .prim p as, .prim p' as', σ => if p = p' then Pat.matchL as as' σ else none
  | .ite c t e, .ite c' t' e', σ =>
    match Pat.matchE c c' σ with
    | some σ₁ =>
      match Pat.matchE t t' σ₁ with
      | some σ₂ => Pat.matchE e e' σ₂
      | none => none
    | none => none
  | .perform op a, .perform op' a', σ => if op = op' then Pat.matchE a a' σ else none
  | .fail ty m, .fail ty' m', σ => if ty = ty' ∧ m = m' then some σ else none
  | _, _, _ => none
def Pat.matchL : List Pat → List Expr → PSubst → Option PSubst
  | [], [], σ => some σ
  | p :: ps, e :: es, σ =>
    match Pat.matchE p e σ with
    | some σ₁ => Pat.matchL ps es σ₁
    | none => none
  | _, _, _ => none
end

mutual
/-- Instantiate a pattern / replacement. -/
def Pat.inst (σ : PSubst) : Pat → Option Expr
  | .mv n => σ.find n
  | .var i => some (.var i)
  | .lit l => some (.lit l)
  | .fn d L c b => (Pat.inst σ b).map (.fn d L c)
  | .app f a =>
    match Pat.inst σ f, Pat.inst σ a with
    | some f', some a' => some (.app f' a')
    | _, _ => none
  | .letE v b =>
    match Pat.inst σ v, Pat.inst σ b with
    | some v', some b' => some (.letE v' b')
    | _, _ => none
  | .ref d ts => some (.ref d ts)
  | .con t ts k as => (Pat.instL σ as).map (.con t ts k)
  | .case s alts =>
    match Pat.inst σ s, Pat.instL σ alts with
    | some s', some alts' => some (.case s' alts')
    | _, _ => none
  | .prim p as => (Pat.instL σ as).map (.prim p)
  | .ite c t e =>
    match Pat.inst σ c, Pat.inst σ t, Pat.inst σ e with
    | some c', some t', some e' => some (.ite c' t' e')
    | _, _, _ => none
  | .perform op a => (Pat.inst σ a).map (.perform op)
  | .fail ty m => some (.fail ty m)
  | .tmpl o as =>
    match Pat.instL σ as with
    | some es => o.eval es
    | none => none
def Pat.instL (σ : PSubst) : List Pat → Option (List Expr)
  | [] => some []
  | p :: ps =>
    match Pat.inst σ p, Pat.instL σ ps with
    | some e, some es => some (e :: es)
    | _, _ => none
end

mutual
/-- Instantiation is monotone in the substitution. -/
theorem Pat.inst_ext {σ σ' : PSubst} (hx : σ.Ext σ') : ∀ (p : Pat) (e : Expr),
    p.inst σ = some e → p.inst σ' = some e
  | .mv n, e, h => hx n e h
  | .var _, _, h | .lit _, _, h | .ref _ _, _, h | .fail _ _, _, h => h
  | .fn d L c b, e, h => by
    simp only [Pat.inst] at h ⊢
    cases hb : b.inst σ with
    | none => simp [hb] at h
    | some b' => rw [Pat.inst_ext hx b b' hb]; simpa [hb] using h
  | .app f a, e, h => by
    simp only [Pat.inst] at h ⊢
    cases hf : f.inst σ <;> cases ha : a.inst σ <;> simp [hf, ha] at h
    rw [Pat.inst_ext hx f _ hf, Pat.inst_ext hx a _ ha]; simpa using h
  | .letE v b, e, h => by
    simp only [Pat.inst] at h ⊢
    cases hv : v.inst σ <;> cases hb : b.inst σ <;> simp [hv, hb] at h
    rw [Pat.inst_ext hx v _ hv, Pat.inst_ext hx b _ hb]; simpa using h
  | .con t ts k as, e, h => by
    simp only [Pat.inst] at h ⊢
    cases has : Pat.instL σ as with
    | none => simp [has] at h
    | some as' => rw [Pat.instL_ext hx as as' has]; simpa [has] using h
  | .case s alts, e, h => by
    simp only [Pat.inst] at h ⊢
    cases hs : s.inst σ <;> cases ha : Pat.instL σ alts <;> simp [hs, ha] at h
    rw [Pat.inst_ext hx s _ hs, Pat.instL_ext hx alts _ ha]; simpa using h
  | .prim p as, e, h => by
    simp only [Pat.inst] at h ⊢
    cases has : Pat.instL σ as with
    | none => simp [has] at h
    | some as' => rw [Pat.instL_ext hx as as' has]; simpa [has] using h
  | .ite c t f, e, h => by
    simp only [Pat.inst] at h ⊢
    cases hc : c.inst σ <;> cases ht : t.inst σ <;> cases hf : f.inst σ <;> simp [hc, ht, hf] at h
    rw [Pat.inst_ext hx c _ hc, Pat.inst_ext hx t _ ht, Pat.inst_ext hx f _ hf]; simpa using h
  | .perform op a, e, h => by
    simp only [Pat.inst] at h ⊢
    cases ha : a.inst σ with
    | none => simp [ha] at h
    | some a' => rw [Pat.inst_ext hx a a' ha]; simpa [ha] using h
  | .tmpl o as, e, h => by
    simp only [Pat.inst] at h ⊢
    cases has : Pat.instL σ as with
    | none => simp [has] at h
    | some as' => rw [Pat.instL_ext hx as as' has]; simpa [has] using h
theorem Pat.instL_ext {σ σ' : PSubst} (hx : σ.Ext σ') : ∀ (ps : List Pat) (es : List Expr),
    Pat.instL σ ps = some es → Pat.instL σ' ps = some es
  | [], _, h => h
  | p :: ps, es, h => by
    simp only [Pat.instL] at h ⊢
    cases hp : p.inst σ <;> cases hps : Pat.instL σ ps <;> simp [hp, hps] at h
    rw [Pat.inst_ext hx p _ hp, Pat.instL_ext hx ps _ hps]; simpa using h
end

mutual
/-- Matching only extends the substitution. -/
theorem Pat.matchE_ext : ∀ (p : Pat) (e : Expr) (σ σ' : PSubst), p.matchE e σ = some σ' → σ.Ext σ'
  | .mv n, e, σ, σ', h => (PSubst.bind_spec h).1
  | .var _, e, σ, σ', h | .lit _, e, σ, σ', h | .ref _ _, e, σ, σ', h | .fail _ _, e, σ, σ', h => by
    cases e <;> simp [Pat.matchE] at h <;> (try (obtain ⟨_, rfl⟩ := h)) <;> (try subst h) <;>
      exact PSubst.Ext.refl _
  | .fn d L c b, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · exact Pat.matchE_ext b _ σ σ' h
    · cases h
  | .app f a, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i f' a'
    cases h1 : f.matchE f' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      exact (Pat.matchE_ext f f' σ σ₁ h1).trans (Pat.matchE_ext a a' σ₁ σ' h)
  | .letE v b, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i v' b'
    cases h1 : v.matchE v' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      exact (Pat.matchE_ext v v' σ σ₁ h1).trans (Pat.matchE_ext b b' σ₁ σ' h)
  | .con t ts k as, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · exact Pat.matchL_ext as _ σ σ' h
    · cases h
  | .case s alts, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i s' alts'
    cases h1 : s.matchE s' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      exact (Pat.matchE_ext s s' σ σ₁ h1).trans (Pat.matchL_ext alts alts' σ₁ σ' h)
  | .prim p as, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · exact Pat.matchL_ext as _ σ σ' h
    · cases h
  | .ite c t f, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i c' t' f'
    cases h1 : c.matchE c' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      cases h2 : t.matchE t' σ₁ with
      | none => simp [h2] at h
      | some σ₂ =>
        simp only [h2] at h
        exact ((Pat.matchE_ext c c' σ σ₁ h1).trans (Pat.matchE_ext t t' σ₁ σ₂ h2)).trans
          (Pat.matchE_ext f f' σ₂ σ' h)
  | .perform op a, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · exact Pat.matchE_ext a _ σ σ' h
    · cases h
  | .tmpl _ _, e, σ, σ', h => by cases e <;> simp [Pat.matchE] at h
theorem Pat.matchL_ext : ∀ (ps : List Pat) (es : List Expr) (σ σ' : PSubst),
    Pat.matchL ps es σ = some σ' → σ.Ext σ'
  | [], [], σ, σ', h => by simp [Pat.matchL] at h; subst h; exact PSubst.Ext.refl _
  | [], _ :: _, _, _, h => by simp [Pat.matchL] at h
  | _ :: _, [], _, _, h => by simp [Pat.matchL] at h
  | p :: ps, e :: es, σ, σ', h => by
    simp only [Pat.matchL] at h
    cases h1 : p.matchE e σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      exact (Pat.matchE_ext p e σ σ₁ h1).trans (Pat.matchL_ext ps es σ₁ σ' h)
end

mutual
/-- **Verified matcher.**  If matching succeeds, instantiating the pattern
with the resulting substitution gives back the matched term. -/
theorem Pat.matchE_sound : ∀ (p : Pat) (e : Expr) (σ σ' : PSubst), p.matchE e σ = some σ' →
    p.inst σ' = some e
  | .mv n, e, σ, σ', h => (PSubst.bind_spec h).2
  | .var i, e, σ, σ', h => by
    cases e <;> simp [Pat.matchE] at h
    obtain ⟨rfl, rfl⟩ := h; rfl
  | .lit l, e, σ, σ', h => by
    cases e <;> simp [Pat.matchE] at h
    obtain ⟨rfl, rfl⟩ := h; rfl
  | .ref d ts, e, σ, σ', h => by
    cases e <;> simp [Pat.matchE] at h
    obtain ⟨⟨rfl, rfl⟩, rfl⟩ := h; rfl
  | .fail ty m, e, σ, σ', h => by
    cases e <;> simp [Pat.matchE] at h
    obtain ⟨⟨rfl, rfl⟩, rfl⟩ := h; rfl
  | .fn d L c b, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · rename_i hc; obtain ⟨rfl, rfl, rfl⟩ := hc
      simp [Pat.inst, Pat.matchE_sound b _ σ σ' h]
    · cases h
  | .app f a, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i f' a'
    cases h1 : f.matchE f' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      have hf := Pat.inst_ext (Pat.matchE_ext a a' σ₁ σ' h) f f' (Pat.matchE_sound f f' σ σ₁ h1)
      simp [Pat.inst, hf, Pat.matchE_sound a a' σ₁ σ' h]
  | .letE v b, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i v' b'
    cases h1 : v.matchE v' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      have hv := Pat.inst_ext (Pat.matchE_ext b b' σ₁ σ' h) v v' (Pat.matchE_sound v v' σ σ₁ h1)
      simp [Pat.inst, hv, Pat.matchE_sound b b' σ₁ σ' h]
  | .con t ts k as, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · rename_i hc; obtain ⟨rfl, rfl, rfl⟩ := hc
      simp [Pat.inst, Pat.matchL_sound as _ σ σ' h]
    · cases h
  | .case s alts, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i s' alts'
    cases h1 : s.matchE s' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      have hs := Pat.inst_ext (Pat.matchL_ext alts alts' σ₁ σ' h) s s' (Pat.matchE_sound s s' σ σ₁ h1)
      simp [Pat.inst, hs, Pat.matchL_sound alts alts' σ₁ σ' h]
  | .prim p as, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · rename_i hc; subst hc
      simp [Pat.inst, Pat.matchL_sound as _ σ σ' h]
    · cases h
  | .ite c t f, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    rename_i c' t' f'
    cases h1 : c.matchE c' σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      cases h2 : t.matchE t' σ₁ with
      | none => simp [h2] at h
      | some σ₂ =>
        simp only [h2] at h
        have x2 := Pat.matchE_ext f f' σ₂ σ' h
        have x1 := Pat.matchE_ext t t' σ₁ σ₂ h2
        have hc := Pat.inst_ext (x1.trans x2) c c' (Pat.matchE_sound c c' σ σ₁ h1)
        have ht := Pat.inst_ext x2 t t' (Pat.matchE_sound t t' σ₁ σ₂ h2)
        simp [Pat.inst, hc, ht, Pat.matchE_sound f f' σ₂ σ' h]
  | .perform op a, e, σ, σ', h => by
    cases e <;> simp only [Pat.matchE] at h <;> try (cases h)
    split at h
    · rename_i hc; subst hc
      simp [Pat.inst, Pat.matchE_sound a _ σ σ' h]
    · cases h
  | .tmpl _ _, e, σ, σ', h => by cases e <;> simp [Pat.matchE] at h
theorem Pat.matchL_sound : ∀ (ps : List Pat) (es : List Expr) (σ σ' : PSubst),
    Pat.matchL ps es σ = some σ' → Pat.instL σ' ps = some es
  | [], [], σ, σ', h => rfl
  | [], _ :: _, _, _, h => by simp [Pat.matchL] at h
  | _ :: _, [], _, _, h => by simp [Pat.matchL] at h
  | p :: ps, e :: es, σ, σ', h => by
    simp only [Pat.matchL] at h
    cases h1 : p.matchE e σ with
    | none => simp [h1] at h
    | some σ₁ =>
      simp only [h1] at h
      have hp := Pat.inst_ext (Pat.matchL_ext ps es σ₁ σ' h) p e (Pat.matchE_sound p e σ σ₁ h1)
      simp [Pat.instL, hp, Pat.matchL_sound ps es σ₁ σ' h]
end

/-! ## Side conditions and rules -/

/-- Side conditions on metavariables. -/
inductive Side where
  /-- Bound to a literal, variable or `fn`. -/
  | valueForm (n : Nat)
  /-- Bound to a literal or `fn` (evaluation cannot fail or get stuck). -/
  | totalValue (n : Nat)
  /-- Bound to an integer literal. -/
  | intLit (n : Nat)
  deriving Repr, DecidableEq

def isIntLit : Expr → Bool
  | .lit (.int _) => true
  | _ => false

def Side.check (σ : PSubst) : Side → Bool
  | .valueForm n => (σ.find n).any isValueForm
  | .totalValue n => (σ.find n).any isTotalValue
  | .intLit n => (σ.find n).any isIntLit

/-- A rewrite rule as data. -/
structure RewriteRule where
  name : String
  pattern : Pat
  replacement : Pat
  sides : List Side
  /-- Fully qualified name of the theorem proving every application sound. -/
  soundness : String

def RewriteRule.apply (rule : RewriteRule) (e : Expr) : Option Expr :=
  match rule.pattern.matchE e [] with
  | some σ => if rule.sides.all (Side.check σ) then rule.replacement.inst σ else none
  | none => none

/-- A rule is sound when every application is a base-rule instance. -/
def RewriteRule.Sound (rule : RewriteRule) : Prop := ∀ e e', rule.apply e = some e' → BaseRw e e'

theorem RewriteRule.apply_spec {rule : RewriteRule} {e e' : Expr} (h : rule.apply e = some e') :
    ∃ σ, rule.pattern.inst σ = some e ∧ rule.sides.all (Side.check σ) = true ∧
      rule.replacement.inst σ = some e' := by
  unfold RewriteRule.apply at h
  cases hm : rule.pattern.matchE e [] with
  | none => simp [hm] at h
  | some σ =>
    simp only [hm] at h
    split at h
    · exact ⟨σ, Pat.matchE_sound _ _ _ _ hm, by assumption, h⟩
    · cases h

/-! ### The rules -/

def ruleIteTrue : RewriteRule where
  name := "if-true"
  pattern := .ite (.lit (.bool true)) (.mv 0) (.mv 1)
  replacement := .mv 0
  sides := []
  soundness := "Noema.Rewrite.ruleIteTrue_sound"

def ruleIteFalse : RewriteRule where
  name := "if-false"
  pattern := .ite (.lit (.bool false)) (.mv 0) (.mv 1)
  replacement := .mv 1
  sides := []
  soundness := "Noema.Rewrite.ruleIteFalse_sound"

def ruleLetElim : RewriteRule where
  name := "let-elim"
  pattern := .letE (.mv 0) (.mv 1)
  replacement := .tmpl .unshift0 [.mv 1]
  sides := [.totalValue 0]
  soundness := "Noema.Rewrite.ruleLetElim_sound"

def ruleBeta : RewriteRule where
  name := "beta-let"
  pattern := .app (.mv 0) (.mv 1)
  replacement := .letE (.mv 1) (.tmpl .betaBody [.mv 0])
  sides := [.valueForm 1]
  soundness := "Noema.Rewrite.ruleBeta_sound"

def ruleCaseCon : RewriteRule where
  name := "case-of-constructor"
  pattern := .mv 0
  replacement := .tmpl .caseCon [.mv 0]
  sides := []
  soundness := "Noema.Rewrite.ruleCaseCon_sound"

def ruleFold : RewriteRule where
  name := "constant-fold"
  pattern := .mv 0
  replacement := .tmpl .fold [.mv 0]
  sides := []
  soundness := "Noema.Rewrite.ruleFold_sound"

def ruleAddZeroR : RewriteRule where
  name := "int.add-x-0"
  pattern := .prim .intAdd [.mv 0, .lit (.int 0)]
  replacement := .mv 0
  sides := [.intLit 0]
  soundness := "Noema.Rewrite.ruleAddZeroR_sound"

def ruleAddZeroL : RewriteRule where
  name := "int.add-0-x"
  pattern := .prim .intAdd [.lit (.int 0), .mv 0]
  replacement := .mv 0
  sides := [.intLit 0]
  soundness := "Noema.Rewrite.ruleAddZeroL_sound"

def ruleMulOneR : RewriteRule where
  name := "int.mul-x-1"
  pattern := .prim .intMul [.mv 0, .lit (.int 1)]
  replacement := .mv 0
  sides := [.intLit 0]
  soundness := "Noema.Rewrite.ruleMulOneR_sound"

def ruleMulOneL : RewriteRule where
  name := "int.mul-1-x"
  pattern := .prim .intMul [.lit (.int 1), .mv 0]
  replacement := .mv 0
  sides := [.intLit 0]
  soundness := "Noema.Rewrite.ruleMulOneL_sound"

/-- The registry of proven rules. -/
def registry : List RewriteRule :=
  [ruleIteTrue, ruleIteFalse, ruleLetElim, ruleBeta, ruleCaseCon, ruleFold,
   ruleAddZeroR, ruleAddZeroL, ruleMulOneR, ruleMulOneL]

def findRule? (name : String) : Option RewriteRule := registry.find? (·.name == name)

/-! ### Soundness of each rule -/

theorem ruleIteTrue_sound : ruleIteTrue.Sound := by
  intro e e' h
  obtain ⟨σ, hp, _, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleIteTrue, Pat.inst] at hp hr
  cases h0 : σ.find 0 <;> cases h1 : σ.find 1 <;> simp [h0, h1] at hp hr
  subst hp; subst hr; exact .iteTrue

theorem ruleIteFalse_sound : ruleIteFalse.Sound := by
  intro e e' h
  obtain ⟨σ, hp, _, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleIteFalse, Pat.inst] at hp hr
  cases h0 : σ.find 0 <;> cases h1 : σ.find 1 <;> simp [h0, h1] at hp hr
  subst hp; subst hr; exact .iteFalse

theorem ruleLetElim_sound : ruleLetElim.Sound := by
  intro e e' h
  obtain ⟨σ, hp, hs, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleLetElim, Pat.inst, Pat.instL, TmplOp.eval] at hp hr hs
  cases h0 : σ.find 0 <;> cases h1 : σ.find 1 <;> simp [h0, h1, Side.check] at hp hr hs
  subst hp; exact .letElim hs hr

theorem ruleBeta_sound : ruleBeta.Sound := by
  intro e e' h
  obtain ⟨σ, hp, hs, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleBeta, Pat.inst, Pat.instL] at hp hr hs
  cases h0 : σ.find 0 <;> cases h1 : σ.find 1 <;> simp [h0, h1, Side.check] at hp hr hs
  subst hp
  rename_i f v
  simp only [TmplOp.eval, opBetaBody] at hr
  cases hf : asFn f with
  | none => simp [hf] at hr
  | some b =>
    simp only [hf] at hr
    cases hb : unshift 1 b with
    | none => simp [hb] at hr
    | some b' =>
      simp [hb] at hr; subst hr
      obtain ⟨d, L, c, rfl⟩ := asFn_spec hf
      exact .beta hs hb

theorem ruleCaseCon_sound : ruleCaseCon.Sound := by
  intro e e' h
  obtain ⟨σ, hp, _, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleCaseCon, Pat.inst, Pat.instL] at hp hr
  simp only [hp, TmplOp.eval] at hr
  exact opCaseCon_spec hr

theorem ruleFold_sound : ruleFold.Sound := by
  intro e e' h
  obtain ⟨σ, hp, _, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleFold, Pat.inst, Pat.instL] at hp hr
  simp only [hp, TmplOp.eval] at hr
  exact opFold_spec hr

theorem intLit_inv {e : Expr} (h : isIntLit e = true) : ∃ n, e = .lit (.int n) := by
  cases e with
  | lit l => cases l <;> simp [isIntLit] at h ⊢
  | _ => simp [isIntLit] at h

theorem ruleAddZeroR_sound : ruleAddZeroR.Sound := by
  intro e e' h
  obtain ⟨σ, hp, hs, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleAddZeroR, Pat.inst, Pat.instL] at hp hr hs
  cases h0 : σ.find 0 <;> simp [h0, Side.check] at hp hr hs
  obtain ⟨n, rfl⟩ := intLit_inv hs
  subst hp; subst hr
  have := BaseRw.fold (p := .intAdd) (ls := [.int n, .int 0]) (l := .int n) (by simp [Prim.eval, litBin, Lit.getInt, Except.map])
  simpa using this

theorem ruleAddZeroL_sound : ruleAddZeroL.Sound := by
  intro e e' h
  obtain ⟨σ, hp, hs, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleAddZeroL, Pat.inst, Pat.instL] at hp hr hs
  cases h0 : σ.find 0 <;> simp [h0, Side.check] at hp hr hs
  obtain ⟨n, rfl⟩ := intLit_inv hs
  subst hp; subst hr
  have := BaseRw.fold (p := .intAdd) (ls := [.int 0, .int n]) (l := .int n) (by simp [Prim.eval, litBin, Lit.getInt, Except.map])
  simpa using this

theorem ruleMulOneR_sound : ruleMulOneR.Sound := by
  intro e e' h
  obtain ⟨σ, hp, hs, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleMulOneR, Pat.inst, Pat.instL] at hp hr hs
  cases h0 : σ.find 0 <;> simp [h0, Side.check] at hp hr hs
  obtain ⟨n, rfl⟩ := intLit_inv hs
  subst hp; subst hr
  have := BaseRw.fold (p := .intMul) (ls := [.int n, .int 1]) (l := .int n) (by simp [Prim.eval, litBin, Lit.getInt, Except.map])
  simpa using this

theorem ruleMulOneL_sound : ruleMulOneL.Sound := by
  intro e e' h
  obtain ⟨σ, hp, hs, hr⟩ := RewriteRule.apply_spec h
  simp only [ruleMulOneL, Pat.inst, Pat.instL] at hp hr hs
  cases h0 : σ.find 0 <;> simp [h0, Side.check] at hp hr hs
  obtain ⟨n, rfl⟩ := intLit_inv hs
  subst hp; subst hr
  have := BaseRw.fold (p := .intMul) (ls := [.int 1, .int n]) (l := .int n) (by simp [Prim.eval, litBin, Lit.getInt, Except.map])
  simpa using this

/-- **Every registered rule is sound.** -/
theorem registry_sound : ∀ rule ∈ registry, rule.Sound := by
  intro rule h
  simp only [registry, List.mem_cons, List.not_mem_nil, or_false] at h
  rcases h with rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  · exact ruleIteTrue_sound
  · exact ruleIteFalse_sound
  · exact ruleLetElim_sound
  · exact ruleBeta_sound
  · exact ruleCaseCon_sound
  · exact ruleFold_sound
  · exact ruleAddZeroR_sound
  · exact ruleAddZeroL_sound
  · exact ruleMulOneR_sound
  · exact ruleMulOneL_sound

theorem registry_apply_obsEq {P : Program} {rule : RewriteRule} (hr : rule ∈ registry) {e e' : Expr}
    (h : rule.apply e = some e') : ObsEq P e e' :=
  BaseRw.obsEq (registry_sound rule hr e e' h)

/-! ## Application at a position -/

/-- Apply `g` to the element at index `i` of a list. -/
def updAt (g : Expr → Option Expr) : Nat → List Expr → Option (List Expr)
  | _, [] => none
  | 0, e :: es => (g e).map (· :: es)
  | i + 1, e :: es => (updAt g i es).map (e :: ·)

/-- Apply `f` at the position `path` (child indices: `fn` body 0; `app`
function 0, argument 1; `let` value 0, body 1; `con`/`prim` argument `i`;
`case` scrutinee 0, alternative `i` at `i + 1`; `if` condition 0, branches 1
and 2; `perform` argument 0). -/
def applyAt (f : Expr → Option Expr) : List Nat → Expr → Option Expr
  | [], e => f e
  | i :: path, e =>
    match e, i with
    | .fn d L c b, 0 => (applyAt f path b).map (.fn d L c)
    | .app g a, 0 => (applyAt f path g).map (.app · a)
    | .app g a, 1 => (applyAt f path a).map (.app g ·)
    | .letE v b, 0 => (applyAt f path v).map (.letE · b)
    | .letE v b, 1 => (applyAt f path b).map (.letE v ·)
    | .con t ts k as, i => (updAt (applyAt f path) i as).map (.con t ts k)
    | .case s alts, 0 => (applyAt f path s).map (.case · alts)
    | .case s alts, i + 1 => (updAt (applyAt f path) i alts).map (.case s)
    | .prim p as, i => (updAt (applyAt f path) i as).map (.prim p)
    | .ite c t e, 0 => (applyAt f path c).map (.ite · t e)
    | .ite c t e, 1 => (applyAt f path t).map (.ite c · e)
    | .ite c t e, 2 => (applyAt f path e).map (.ite c t ·)
    | .perform op a, 0 => (applyAt f path a).map (.perform op)
    | _, _ => none

theorem updAt_rw {g : Expr → Option Expr} (hg : ∀ e e', g e = some e' → Rw e e') :
    ∀ (i : Nat) (es es' : List Expr), updAt g i es = some es' → RwList es es'
  | _, [], _, h => by simp [updAt] at h
  | 0, e :: es, es', h => by
    simp only [updAt] at h
    cases he : g e with
    | none => simp [he] at h
    | some e' => simp [he] at h; subst h; exact .head (hg e e' he)
  | i + 1, e :: es, es', h => by
    simp only [updAt] at h
    cases he : updAt g i es with
    | none => simp [he] at h
    | some es'' => simp [he] at h; subst h; exact .tail (updAt_rw hg i es es'' he)

/-- **Application at a position is contextual rewriting**: if `f` only
produces base-rule instances, a successful `applyAt` is a `Rw` step. -/
theorem applyAt_rw {f : Expr → Option Expr} (hf : ∀ e e', f e = some e' → BaseRw e e') :
    ∀ (path : List Nat) (e e' : Expr), applyAt f path e = some e' → Rw e e'
  | [], e, e', h => .base (hf e e' h)
  | i :: path, e, e', h => by
    have ih := applyAt_rw hf path
    unfold applyAt at h
    split at h <;> (try simp only [Option.map_eq_some_iff] at h) <;> (try obtain ⟨x, hx, rfl⟩ := h)
    all_goals first
      | exact .fn (ih _ _ hx) | exact .appF (ih _ _ hx) | exact .appA (ih _ _ hx)
      | exact .letV (ih _ _ hx) | exact .letB (ih _ _ hx) | exact .caseS (ih _ _ hx)
      | exact .iteC (ih _ _ hx) | exact .iteT (ih _ _ hx) | exact .iteE (ih _ _ hx)
      | exact .perform (ih _ _ hx)
      | exact .con (updAt_rw ih _ _ _ hx) | exact .caseA (updAt_rw ih _ _ _ hx)
      | exact .prim (updAt_rw ih _ _ _ hx)
      | cases h

/-- Apply a rule at a position. -/
def RewriteRule.applyAt (rule : RewriteRule) (path : List Nat) (e : Expr) : Option Expr :=
  Noema.Rewrite.applyAt rule.apply path e

theorem RewriteRule.applyAt_rw {rule : RewriteRule} (hs : rule.Sound) {path : List Nat} {e e' : Expr}
    (h : rule.applyAt path e = some e') : Rw e e' :=
  Noema.Rewrite.applyAt_rw hs path e e' h

/-- **Applying a registered rule at any position is an observational
equivalence**, and introduces no new references. -/
theorem RewriteRule.applyAt_obsEq {P : Program} {rule : RewriteRule} (hr : rule ∈ registry)
    {path : List Nat} {e e' : Expr} (h : rule.applyAt path e = some e') :
    ObsEq P e e' ∧ ∀ x ∈ e'.refs, x ∈ e.refs :=
  let hw := RewriteRule.applyAt_rw (registry_sound rule hr) h
  ⟨Rw.obsEq hw, Rw.refs_subset hw⟩

end Noema.Rewrite

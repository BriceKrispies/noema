import Noema.Rewrite.Bisim
/-!
# Verified semantic rewriting: base rules, contextual closure, soundness

* `BaseRw e e'`: the instances of the proven base rules (constant folding of
  primitives on literals that do not fail, `if true`/`if false`,
  `let`-elimination of a total value form whose variable is unused, beta of a
  non-recursive function applied to a value form, case of a known
  constructor with value-form fields).
* `Rw`: the closure of `BaseRw` under *all* expression contexts (every
  constructor position, including `fn` bodies, `case` alternatives and
  argument lists), one rewrite at a time; `RwStar` its reflexive-transitive
  closure.

Main results:

* `Rw.obsEq`: `Rw e e' → ObsEq P e e'` for every program `P` and every
  expression `e` (closed or not; an open expression gets stuck the same way
  on both sides).
* `Rw.obsEq_defBody`: rewriting the body of one definition of `P` gives a
  program `P'` with `XObsEq P P' (start e) (start e)` for *every* expression
  `e` run against them.
* `RwStar.obsEq`: sequences of rewrites are sound (composition).
* `rename_xobsEq` ("substitution correctness"): a renamed expression evaluated
  in a correspondingly renamed environment behaves the same.
* `BaseRw.refs_subset`, `Rw.refs_subset`: rewriting never introduces a new
  definition, type or effect operation (`Expr.refs e' ⊆ Expr.refs e`).

## Why the side conditions are what they are

Observational equivalence compares stuck, failed and returned outcomes, the
machine is untyped, and effect environments may answer requests with values
of any shape.  Hence:

* `int.add x 0 → x` (and `0 + x`, `x * 1`) is sound only for `x` an integer
  literal (where it is an instance of constant folding).  For `x` a variable it
  is *not* an observational equivalence: in
  `let x = perform op () in int.add x 0` an environment that answers with a
  boolean makes the left side fail (`ill-typed primitive application`) and the
  right side return the boolean; a closure makes the left side stuck.  The
  same holds for `x` a `fn`.
* `let v in b → b` requires `v` total (literal or `fn`): a variable may be
  unbound, which the left side would observe as stuck.
* `case` alternatives inside a renamed body must not mention variables bound
  outside themselves (see `Noema.Rewrite.Subst`): their binder count is not
  syntactic.
-/
namespace Noema.Rewrite

/-- The `let` chain for case-of-constructor: field `i` (0-based) is shifted
over the `i` fields bound before it. -/
def caseLets : Nat → List Expr → Expr → Option Expr
  | _, [], alt => some alt
  | m, v :: vs, alt =>
    if isValueForm v then
      match shift 0 m v, caseLets (m + 1) vs alt with
      | some v', some rest => some (.letE v' rest)
      | _, _ => none
    else none

/-- Instances of the proven base rules. -/
inductive BaseRw : Expr → Expr → Prop
  /-- Constant folding: a primitive on literals that evaluates without failure. -/
  | fold : p.eval ls = .ok l → BaseRw (.prim p (ls.map .lit)) (.lit l)
  | iteTrue : BaseRw (.ite (.lit (.bool true)) a b) a
  | iteFalse : BaseRw (.ite (.lit (.bool false)) a b) b
  /-- `let v in b → b↓` for a total value form `v` and `b` not mentioning index 0. -/
  | letElim : isTotalValue v = true → unshift 0 b = some b' → BaseRw (.letE v b) b'
  /-- `(fn b) v → let v in b↓₁` for a value form `v` and `b` not mentioning
  index 1 (the function itself: the function is not recursive). -/
  | beta : isValueForm v = true → unshift 1 b = some b' →
      BaseRw (.app (.fn d L c b) v) (.letE v b')
  /-- `case (con t ts k vs) alts → let vs in alts[k]` for value-form fields. -/
  | caseCon : alts[k]? = some alt → caseLets 0 vs alt = some e' →
      BaseRw (.case (.con t ts k vs) alts) e'

mutual
/-- Closure of a base relation `B` under all expression contexts (one
rewrite at one position). -/
inductive Ctx (B : Expr → Expr → Prop) : Expr → Expr → Prop
  | base : B e e' → Ctx B e e'
  | fn : Ctx B b b' → Ctx B (.fn d L c b) (.fn d L c b')
  | appF : Ctx B f f' → Ctx B (.app f a) (.app f' a)
  | appA : Ctx B a a' → Ctx B (.app f a) (.app f a')
  | letV : Ctx B v v' → Ctx B (.letE v b) (.letE v' b)
  | letB : Ctx B b b' → Ctx B (.letE v b) (.letE v b')
  | con : CtxList B as as' → Ctx B (.con t ts k as) (.con t ts k as')
  | caseS : Ctx B s s' → Ctx B (.case s alts) (.case s' alts)
  | caseA : CtxList B alts alts' → Ctx B (.case s alts) (.case s alts')
  | prim : CtxList B as as' → Ctx B (.prim p as) (.prim p as')
  | iteC : Ctx B c c' → Ctx B (.ite c t e) (.ite c' t e)
  | iteT : Ctx B t t' → Ctx B (.ite c t e) (.ite c t' e)
  | iteE : Ctx B e e' → Ctx B (.ite c t e) (.ite c t e')
  | perform : Ctx B a a' → Ctx B (.perform op a) (.perform op a')
/-- One rewrite in one element of a list. -/
inductive CtxList (B : Expr → Expr → Prop) : List Expr → List Expr → Prop
  | head : Ctx B e e' → CtxList B (e :: es) (e' :: es)
  | tail : CtxList B es es' → CtxList B (e :: es) (e :: es')
end

mutual
theorem Ctx.mono {B B' : Expr → Expr → Prop} (hB : ∀ e e', B e e' → B' e e') : Ctx B e e' → Ctx B' e e'
  | .base h => .base (hB _ _ h)
  | .fn h => .fn (h.mono hB)
  | .appF h => .appF (h.mono hB)
  | .appA h => .appA (h.mono hB)
  | .letV h => .letV (h.mono hB)
  | .letB h => .letB (h.mono hB)
  | .con h => .con (h.mono hB)
  | .caseS h => .caseS (h.mono hB)
  | .caseA h => .caseA (h.mono hB)
  | .prim h => .prim (h.mono hB)
  | .iteC h => .iteC (h.mono hB)
  | .iteT h => .iteT (h.mono hB)
  | .iteE h => .iteE (h.mono hB)
  | .perform h => .perform (h.mono hB)
theorem CtxList.mono {B B' : Expr → Expr → Prop} (hB : ∀ e e', B e e' → B' e e') :
    CtxList B es es' → CtxList B' es es'
  | .head h => .head (h.mono hB)
  | .tail h => .tail (h.mono hB)
end

/-- Rewriting: the base rules closed under all expression contexts. -/
abbrev Rw := Ctx BaseRw
abbrev RwList := CtxList BaseRw

/-- Sequences of rewrites. -/
inductive RwStar : Expr → Expr → Prop
  | refl : RwStar e e
  | step : Rw e₁ e₂ → RwStar e₂ e₃ → RwStar e₁ e₃

/-! ## From rewrites to the simulation relation -/

theorem caseLets_spec : ∀ (m : Nat) (vs : List Expr) (alt e' : Expr), caseLets m vs alt = some e' →
    CC some m vs alt e'
  | m, [], alt, e', h => by
    simp [caseLets] at h; subst h
    exact .nil (by rw [Ren.liftN_some]; exact ER.refl _)
  | m, v :: vs, alt, e', h => by
    simp only [caseLets] at h
    split at h
    · rename_i hv
      cases hs : shift 0 m v <;> cases hr : caseLets (m + 1) vs alt <;> simp [hs, hr] at h
      subst h
      exact .cons hv (shift_spec hs) (caseLets_spec (m + 1) vs alt _ hr)
    · simp at h

/-- A base rule instance is `ER`-related (identity renaming). -/
theorem BaseRw.toER : BaseRw e e' → ER some e e'
  | .fold h => .fold h
  | .iteTrue => .iteT (ER.refl _)
  | .iteFalse => .iteF (ER.refl _)
  | .letElim hv hb => .letElim hv (by have := unshift_spec hb; simpa [Ren.liftN] using this)
  | .beta hv hb => .beta hv (ER.refl _) (by have := unshift_spec hb; simpa [Ren.liftN] using this)
  | .caseCon halt hc => .caseCon halt (caseLets_spec 0 _ _ _ hc)

mutual
theorem Rw.toER : Rw e e' → ER some e e'
  | .base h => BaseRw.toER h
  | .fn h => .fn (by rw [Ren.lift_some, Ren.lift_some]; exact Rw.toER h)
  | .appF h => .app (Rw.toER h) (ER.refl _)
  | .appA h => .app (ER.refl _) (Rw.toER h)
  | .letV h => .letE (Rw.toER h) (by rw [Ren.lift_some]; exact ER.refl _)
  | .letB h => .letE (ER.refl _) (by rw [Ren.lift_some]; exact Rw.toER h)
  | .con h => .con (RwList.toERL h)
  | .caseS h => .case (Rw.toER h) (ERA.refl _)
  | .caseA h => .case (ER.refl _) (RwList.toERA h)
  | .prim h => .prim (RwList.toERL h)
  | .iteC h => .ite (Rw.toER h) (ER.refl _) (ER.refl _)
  | .iteT h => .ite (ER.refl _) (Rw.toER h) (ER.refl _)
  | .iteE h => .ite (ER.refl _) (ER.refl _) (Rw.toER h)
  | .perform h => .perform (Rw.toER h)
theorem RwList.toERL : RwList es es' → ERL some es es'
  | .head h => .cons (Rw.toER h) (ERL.refl _)
  | .tail h => .cons (ER.refl _) (RwList.toERL h)
theorem RwList.toERA : RwList es es' → ERA some es es'
  | .head h => .cons (fun m => by rw [Ren.liftN_some]; exact Rw.toER h) (ERA.refl _)
  | .tail h => .cons (fun m => by rw [Ren.liftN_some]; exact ER.refl _) (RwList.toERA h)
end

/-! ## Soundness -/

/-- **Contextual soundness.**  A rewrite at any position of any expression
is an observational equivalence, in every program. -/
theorem Rw.obsEq {P : Program} {e e' : Expr} (h : Rw e e') : ObsEq P e e' :=
  er_xobsEq (ProgR.refl P) (Rw.toER h) (EnvR.nil some)

/-- Base rules are sound (a special case of `Rw.obsEq`). -/
theorem BaseRw.obsEq {P : Program} {e e' : Expr} (h : BaseRw e e') : ObsEq P e e' :=
  Rw.obsEq (Ctx.base h)

/-- **Composition.**  A sequence of sound rewrites is sound. -/
theorem RwStar.obsEq {P : Program} {e e' : Expr} : RwStar e e' → ObsEq P e e'
  | .refl => ObsEq.refl P _
  | .step h hs => ObsEq.trans (Rw.obsEq h) (RwStar.obsEq hs)

theorem RwStar.trans {e₁ e₂ e₃ : Expr} : RwStar e₁ e₂ → RwStar e₂ e₃ → RwStar e₁ e₃
  | .refl, h => h
  | .step h hs, h' => .step h (hs.trans h')

theorem RwStar.single {e e' : Expr} (h : Rw e e') : RwStar e e' := .step h .refl

private theorem atArguments (P : Program) (args : List Value) {e f : Expr}
    (h : RwStar e f) :
    XObsEq P P (.eval e [] (args.map fun v => .appArg [v] (.var 0)))
      (.eval f [] (args.map fun v => .appArg [v] (.var 0))) := by
  have frames : Forall2 FR (args.map fun v => .appArg [v] (.var 0))
      (args.map fun v => .appArg [v] (.var 0)) := by
    induction args with
    | nil => exact .nil
    | cons x _ ih => exact .cons (.appArg (envR_single (VR.refl x)) (.var rfl)) ih
  induction h with
  | refl => exact CObsEq.refl P _
  | step h _ ih =>
    exact (cr_xobsEq (ProgR.refl P) (.eval (EnvR.nil some) h.toER frames)).trans ih

/-- Rewrites of the two callers compose with a separately proved relation
on their applied heads. Each caller runs in its own program, retaining the
ordered application frames and all captures in those argument values. -/
theorem RwStar.applied {P Q : Program} {e f x y : Expr} {xs ys : List Value}
    (left : RwStar e x) (right : RwStar f y)
    (heads : XObsEq P Q (.eval x [] (xs.map fun v => .appArg [v] (.var 0)))
      (.eval y [] (ys.map fun v => .appArg [v] (.var 0)))) :
    XObsEq P Q (.eval e [] (xs.map fun v => .appArg [v] (.var 0)))
      (.eval f [] (ys.map fun v => .appArg [v] (.var 0))) :=
  (atArguments P xs left).trans (heads.trans (atArguments Q ys right).symm)

/-- `P` with the body of definition `d` replaced by `b`. -/
def setDefBody (P : Program) (d : DefId) (b : Expr) : Program :=
  { P with def? := fun x => if x = d then (P.def? d).map ({ · with body := b }) else P.def? x }

/-- **Rewriting inside a definition body.**  Rewriting the body of one
definition gives a program under which every expression behaves exactly as
under the original program. -/
theorem Rw.obsEq_defBody {P : Program} {d : DefId} {dd : DefDecl} {b' : Expr}
    (hd : P.def? d = some dd) (h : Rw dd.body b') (e : Expr) :
    XObsEq P (setDefBody P d b') (.start e) (.start e) := by
  refine er_xobsEq (r := some) ?_ (ER.refl e) (EnvR.nil some)
  intro x
  by_cases hx : x = d
  · subst hx
    exact .inr ⟨dd, { dd with body := b' }, hd, by simp [setDefBody, hd],
      fun ts => (Rw.toER h).substTy ts⟩
  · have : (setDefBody P d b').def? x = P.def? x := by simp [setDefBody, hx]
    rw [this]
    exact ProgR.refl P x

/-- **Substitution (renaming) correctness.**  A renamed expression evaluated
in an environment related along the renaming behaves exactly as the
original. -/
theorem rename_xobsEq {P : Program} {f : Ren} {c : Nat} {e e' : Expr} {env env' : List Value}
    (h : rename f c e = some e') (he : EnvR (Ren.liftN c f) env env') :
    XObsEq P P (.eval e env []) (.eval e' env' []) :=
  er_xobsEq (ProgR.refl P) (rename_spec f c e e' h) he

/-- Unshifting correctness: dropping an unused variable from the environment. -/
theorem unshift_xobsEq {P : Program} {e e' : Expr} {w : Value} {env : List Value}
    (h : unshift 0 e = some e') : XObsEq P P (.eval e (w :: env) []) (.eval e' env []) := by
  have h' := unshift_spec h
  simp only [Ren.liftN] at h'
  exact er_xobsEq (ProgR.refl P) h' (EnvR.drop (fun i j hij => by
    simp at hij; subst hij; exact OVR.refl_get env i))

/-! ## Effect and authority preservation -/

theorem refsList_lits : ∀ ls : List Lit, Expr.refsList (ls.map .lit) = []
  | [] => rfl
  | _ :: ls => by simp [Expr.refsList, Expr.refs, refsList_lits ls]

theorem refs_mem_refsList {x : ObjId} : ∀ {es : List Expr} {e : Expr}, e ∈ es → x ∈ e.refs →
    x ∈ Expr.refsList es
  | _ :: _, _, .head _, h => by simp [Expr.refsList, h]
  | _ :: _, _, .tail _ hm, h => by simp [Expr.refsList, refs_mem_refsList hm h]

theorem shift_refs {c d : Nat} {e e' : Expr} (h : shift c d e = some e') : e'.refs = e.refs := by
  unfold shift at h
  split at h
  · simp at h; subst h; rfl
  · exact rename_refs _ _ _ _ h

theorem caseLets_refs : ∀ (m : Nat) (vs : List Expr) (alt e' : Expr), caseLets m vs alt = some e' →
    ∀ x ∈ e'.refs, x ∈ Expr.refsList vs ∨ x ∈ alt.refs
  | m, [], alt, e', h, x, hx => by simp [caseLets] at h; subst h; exact .inr hx
  | m, v :: vs, alt, e', h, x, hx => by
    simp only [caseLets] at h
    split at h
    · cases hs : shift 0 m v <;> cases hr : caseLets (m + 1) vs alt <;> simp [hs, hr] at h
      subst h
      simp only [Expr.refs, List.mem_append] at hx
      rcases hx with hx | hx
      · rw [shift_refs hs] at hx; simp [Expr.refsList, hx]
      · rcases caseLets_refs (m + 1) vs alt _ hr x hx with h1 | h1
        · simp [Expr.refsList, h1]
        · exact .inr h1
    · simp at h

/-- **Authority preservation for base rules**: the contractum references no
definition, type or effect that the redex does not. -/
theorem BaseRw.refs_subset {e e' : Expr} : BaseRw e e' → ∀ x ∈ e'.refs, x ∈ e.refs
  | .fold _, x, hx => by simp [Expr.refs] at hx
  | .iteTrue, x, hx => by simp [Expr.refs, hx]
  | .iteFalse, x, hx => by simp [Expr.refs, hx]
  | .letElim _ hb, x, hx => by
    rw [rename_refs _ _ _ _ hb] at hx; simp [Expr.refs, hx]
  | .beta _ hb, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx
    rcases hx with hx | hx
    · simp [Expr.refs, hx]
    · rw [rename_refs _ _ _ _ hb] at hx; simp [Expr.refs, hx]
  | .caseCon halt hc, x, hx => by
    rcases caseLets_refs 0 _ _ _ hc x hx with h1 | h1
    · simp [Expr.refs, h1]
    · simp [Expr.refs, refs_mem_refsList (List.mem_of_getElem? halt) h1]

mutual
/-- **Authority preservation for rewriting in context.** -/
theorem Rw.refs_subset {e e' : Expr} : Rw e e' → ∀ x ∈ e'.refs, x ∈ e.refs
  | .base h, x, hx => BaseRw.refs_subset h x hx
  | .fn h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (Rw.refs_subset h x hx)
  | .appF h, x, hx | .letV h, x, hx | .caseS h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl (Rw.refs_subset h x hx)
    · exact .inr hx
  | .appA h, x, hx | .letB h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (Rw.refs_subset h x hx)
  | .con h, x, hx => by
    simp only [Expr.refs, List.mem_cons, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (RwList.refs_subset h x hx)
  | .caseA h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (RwList.refs_subset h x hx)
  | .prim h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (RwList.refs_subset h x hx)
  | .iteC h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with (hx | hx) | hx
    · exact .inl (.inl (Rw.refs_subset h x hx))
    · exact .inl (.inr hx)
    · exact .inr hx
  | .iteT h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with (hx | hx) | hx
    · exact .inl (.inl hx)
    · exact .inl (.inr (Rw.refs_subset h x hx))
    · exact .inr hx
  | .iteE h, x, hx => by
    simp only [Expr.refs, List.mem_append] at hx ⊢
    rcases hx with (hx | hx) | hx
    · exact .inl (.inl hx)
    · exact .inl (.inr hx)
    · exact .inr (Rw.refs_subset h x hx)
  | .perform h, x, hx => by
    simp only [Expr.refs, List.mem_cons] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (Rw.refs_subset h x hx)
theorem RwList.refs_subset {es es' : List Expr} : RwList es es' →
    ∀ x ∈ Expr.refsList es', x ∈ Expr.refsList es
  | .head h, x, hx => by
    simp only [Expr.refsList, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl (Rw.refs_subset h x hx)
    · exact .inr hx
  | .tail h, x, hx => by
    simp only [Expr.refsList, List.mem_append] at hx ⊢
    rcases hx with hx | hx
    · exact .inl hx
    · exact .inr (RwList.refs_subset h x hx)
end

theorem RwStar.refs_subset {e e' : Expr} : RwStar e e' → ∀ x ∈ e'.refs, x ∈ e.refs
  | .refl, _, hx => hx
  | .step h hs, x, hx => Rw.refs_subset h x (RwStar.refs_subset hs x hx)

end Noema.Rewrite

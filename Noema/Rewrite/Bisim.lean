import Noema.Rewrite.Rel
import Noema.Rewrite.Sim
import Noema.Parallel.Context
/-!
# `CR` is a stuttering bisimulation

The core of contextual soundness: configurations related by `CR` (built
from `ER`, the parallel compatible closure of the base rules with renaming)
are related by a stuttering bisimulation, for two programs whose definitions
are related by `ER` (`ProgR`; the same program for plain expression
rewriting).

* Away from a contracted redex the two machines run in lock step: every step
  of one is matched by the corresponding step of the other and the result is
  again related (`joint_ret`, the congruence cases of `joint_eval`).
* At a contracted redex each base rule has a local lemma (`joint_fold`,
  `joint_iteT`, `joint_letElim`, `joint_beta`, `joint_chain`, ...): both sides
  take a bounded number of silent steps to related configurations, or reach
  matching terminal steps (an unbound variable gets both sides stuck).  When
  the contractum side takes no step (`if true then a else b → a`,
  `let`-elimination, a `case` of a constructor without fields) the proof
  recurses on the contractum, which is a strict subterm of the redex.
-/
namespace Noema.Rewrite

private theorem silent_value {P : Program} {c : Config} {v : Value}
    (h : Parallel.Halts P c (.value v)) :
    ∃ n d, Silent P n c d ∧ step P d = .done v := by
  generalize hr : Parallel.Res.value v = result at h
  induction h with
  | done hs => cases hr; exact ⟨0, _, rfl, hs⟩
  | failed | stuck => contradiction
  | next hs _ ih =>
    obtain ⟨n, d, steps, done⟩ := ih hr
    exact ⟨n + 1, d, .cons hs steps, done⟩

/-- Terminal observations of pure calls may be compared after different
numbers of silent steps in different programs. This conclusion alone says
nothing about the behavior of a returned function when applied. -/
theorem halts_xobsEq {P Q : Program} {c d : Config} {v w : Value}
    (left : Parallel.Halts P c (.value v)) (right : Parallel.Halts Q d (.value w))
    (same : v.observe = w.observe) : XObsEq P Q c d := by
  apply xobsEq_of_isSim (R := fun a b => a = c ∧ b = d) _ ⟨rfl, rfl⟩
  rintro _ _ ⟨rfl, rfl⟩
  obtain ⟨i, a, ha, ea⟩ := silent_value left
  obtain ⟨j, b, hb, eb⟩ := silent_value right
  exact ⟨i, j, a, b, ha, hb, .inr (by rw [ea, eb]; exact same)⟩

/-- Programs whose definitions are pairwise related by `ER` (at every type
instantiation). -/
def ProgR (P₁ P₂ : Program) : Prop :=
  ∀ d, (P₁.def? d = none ∧ P₂.def? d = none) ∨
    ∃ dd dd', P₁.def? d = some dd ∧ P₂.def? d = some dd' ∧
      ∀ ts, ER some (dd.body.substTy ts) (dd'.body.substTy ts)

theorem ProgR.refl (P : Program) : ProgR P P := fun d => by
  cases P.def? d with
  | none => exact .inl ⟨rfl, rfl⟩
  | some dd => exact .inr ⟨dd, dd, rfl, rfl, fun _ => ER.refl _⟩

section
variable {P₁ P₂ : Program}

theorem mapM_asLit_eq : ∀ {vs vs' : List Value}, Forall2 VR vs vs' →
    vs.mapM Value.asLit = vs'.mapM Value.asLit
  | _, _, .nil => rfl
  | _, _, .cons h hs => by
    cases h with
    | lit => simp [List.mapM_cons, Value.asLit, mapM_asLit_eq hs]
    | clo _ _ => simp [List.mapM_cons, Value.asLit]
    | con _ => simp [List.mapM_cons, Value.asLit]
    | arr _ => simp [List.mapM_cons, Value.asLit]

/-- `VR` respects literals and arrays, so the array primitives preserve it. -/
theorem vr_ops : ValOps.Rel Value.ops Value.ops VR where
  lit _ := .lit
  asLit h := by cases h <;> rfl
  asArr h := by cases h <;> first | exact .none | exact .some (by assumption)
  arr {xs ys} h := by cases xs; cases ys; exact .arr h

theorem envR_single {b b' : Value} (h : VR b b') : EnvR some [b] [b'] := by
  intro i j hij
  cases hij
  cases i with
  | zero => exact .some h
  | succ i => simpa using OVR.none

theorem mapM_lits : ∀ ls : List Lit, (ls.map Value.lit).mapM Value.asLit = some ls
  | [] => rfl
  | l :: ls => by simp [List.mapM_cons, Value.asLit, mapM_lits ls]

theorem joint_primFinish {p : Prim} {vs vs' : List Value} {k k' : List Frame} {c₁ c₂ : Config}
    (hvs : Forall2 VR vs vs') (hk : Forall2 FR k k')
    (h1 : step P₁ c₁ = primFinish p vs k) (h2 : step P₂ c₂ = primFinish p vs' k') :
    Joint P₁ P₂ CR c₁ c₂ := by
  unfold primFinish at h1 h2
  cases hop : p.arrOp? with
  | some op =>
    simp only [hop] at h1 h2
    have h := arrStep_rel vr_ops op hvs
    revert h h1 h2
    generalize arrStep Value.ops op vs = a
    generalize arrStep Value.ops op vs' = b
    intro h1 h2 h
    cases h with
    | ret h => exact Joint.step h1 h2 (.ret h hk)
    | fail => exact Joint.term (by rw [h1, h2]; simp [ArrAct.toStep, TM])
    | stuck => exact Joint.term (by rw [h1, h2]; simp [ArrAct.toStep, TM])
    | call1 hf hx hd =>
      exact Joint.step h1 h2 (.ret hx (.cons (.appFun hf) (.cons (.primArgs hd (EnvR.nil some) .nil) hk)))
    | call2 hf ha hb hd =>
      exact Joint.step h1 h2 (.ret ha (.cons (.appFun hf) (.cons (.appArg (envR_single hb) (.var rfl))
        (.cons (.primArgs hd (EnvR.nil some) .nil) hk))))
  | none =>
    simp only [hop] at h1 h2
    rw [← mapM_asLit_eq hvs] at h2
    cases hm : vs.mapM Value.asLit with
    | none => simp only [hm] at h1 h2; exact Joint.term (by rw [h1, h2]; trivial)
    | some ls =>
      simp only [hm] at h1 h2
      cases he : p.eval ls with
      | ok l => simp only [he] at h1 h2; exact Joint.step h1 h2 (.ret .lit hk)
      | error m => simp only [he] at h1 h2; exact Joint.term (by rw [h1, h2]; simp [TM])

/-- One step from a related return configuration. -/
theorem joint_ret {v v' : Value} {k k' : List Frame} (hv : VR v v') (hk : Forall2 FR k k') :
    Joint P₁ P₂ CR (.ret v k) (.ret v' k') := by
  cases hk with
  | nil => exact Joint.term (by simp only [step, TM]; exact hv.observe_eq)
  | cons hf hk =>
    cases hf with
    | appArg he ha => exact Joint.step rfl rfl (.eval he ha (.cons (.appFun hv) hk))
    | appFun hf =>
      cases hf with
      | lit => exact Joint.term (by simp [step, TM])
      | clo he hb => exact Joint.step rfl rfl (.eval ((EnvR.lift (VR.clo he hb) he).lift hv) hb hk)
      | con _ => exact Joint.term (by simp [step, TM])
      | arr _ => exact Joint.term (by simp [step, TM])
    | letBody he hb => exact Joint.step rfl rfl (.eval (he.lift hv) hb hk)
    | conArgs hd he hrest =>
      cases hrest with
      | nil => exact Joint.step rfl rfl (.ret (.con (forall2_reverse (.cons hv hd))) hk)
      | cons ha hrest => exact Joint.step rfl rfl (.eval he ha (.cons (.conArgs (.cons hv hd) he hrest) hk))
    | caseAlts he halts =>
      cases hv with
      | lit => exact Joint.term (by simp [step, TM])
      | clo _ _ => exact Joint.term (by simp [step, TM])
      | arr _ => exact Joint.term (by simp [step, TM])
      | @con vs vs' t c hvs =>
        rcases halts.get c with ⟨h1, h2⟩ | ⟨alt, alt', h1, h2, hall⟩
        · exact Joint.term (by simp [step, h1, h2, TM])
        · refine Joint.step (by simp [step, h1]) (by simp [step, h2])
            (.eval (EnvR.liftN he (forall2_reverse hvs)) (hall _) hk)
    | primArgs hd he hrest =>
      cases hrest with
      | nil => exact joint_primFinish (forall2_reverse (.cons hv hd)) hk rfl rfl
      | cons ha hrest =>
        exact Joint.step rfl rfl (.eval he ha (.cons (.primArgs (.cons hv hd) he hrest) hk))
    | iteBranch he ht hf =>
      cases hv with
      | @lit l =>
        cases l with
        | bool b =>
          cases b
          · exact Joint.step rfl rfl (.eval he hf hk)
          · exact Joint.step rfl rfl (.eval he ht hk)
        | _ => exact Joint.term (by simp [step, TM])
      | clo _ _ => exact Joint.term (by simp [step, TM])
      | con _ => exact Joint.term (by simp [step, TM])
      | arr _ => exact Joint.term (by simp [step, TM])
    | performArg =>
      exact Joint.term (by
        show TM CR (.request _ v _) (.request _ v' _)
        exact ⟨rfl, hv.observe_eq, fun r => .ret (VR.refl r) hk⟩)

/-- Evaluating related value forms: one step each to related values, or both stuck. -/
theorem vf_step {v v' : Expr} {r : Ren} {env env' : List Value} (hv : isValueForm v = true)
    (h : ER r v v') (he : EnvR r env env') (K K' : List Frame) :
    (∃ w w', step P₁ (.eval v env K) = .next (.ret w K) ∧ step P₂ (.eval v' env' K') = .next (.ret w' K') ∧
      VR w w') ∨ TM CR (step P₁ (.eval v env K)) (step P₂ (.eval v' env' K')) := by
  cases v <;> simp [isValueForm] at hv
  case var i =>
    cases h with
    | var hr =>
      rcases (he _ _ hr).cases' with ⟨h1, h2⟩ | ⟨w, w', h1, h2, hw⟩
      · exact .inr (by simp [step, h1, h2, TM])
      · exact .inl ⟨w, w', by simp [step, h1], by simp [step, h2], hw⟩
  case lit l => cases h with | lit => exact .inl ⟨_, _, rfl, rfl, .lit⟩
  case fn => cases h with | fn hb => exact .inl ⟨_, _, rfl, rfl, .clo he hb⟩

theorem primLits (p : Prim) (env : List Value) (k : List Frame) :
    ∀ (rest : List Lit) (a : Lit) (done : List Value), ∃ c,
      Silent P₁ (2 * rest.length) (.ret (.lit a) (.primArgs p done env (rest.map Expr.lit) :: k)) c ∧
      step P₁ c = primFinish p (done.reverse ++ (a :: rest).map Value.lit) k
  | [], a, done => ⟨_, .refl _ _, by simp [step]⟩
  | b :: rest, a, done => by
    obtain ⟨c, hc, hsc⟩ := primLits p env k rest b (.lit a :: done)
    refine ⟨c, ?_, by rw [hsc]; simp⟩
    have h : Silent P₁ (1 + 1 + 2 * rest.length)
        (.ret (.lit a) (.primArgs p done env ((b :: rest).map Expr.lit) :: k)) c :=
      (Silent.cons rfl (Silent.one rfl)).trans hc
    rw [show 1 + 1 + 2 * rest.length = 2 * (b :: rest).length by simp; omega] at h
    exact h

theorem joint_fold {p : Prim} {ls : List Lit} {l : Lit} {env env' : List Value} {k k' : List Frame}
    (hl : p.eval ls = .ok l) (hk : Forall2 FR k k') :
    Joint P₁ P₂ CR (.eval (.prim p (ls.map Expr.lit)) env k) (.eval (.lit l) env' k') := by
  cases ls with
  | nil =>
    exact ⟨1, 1, .ret (.lit l) k, .ret (.lit l) k', .one (by simp [step, primFinish, hl, Prim.arrOp?_of_eval_ok hl]), .one rfl,
      .inl ⟨by omega, by omega, .ret .lit hk⟩⟩
  | cons a rest =>
    obtain ⟨c, hc, hsc⟩ := primLits (P₁ := P₁) p env k rest a []
    have hfin : primFinish p ((a :: rest).map Value.lit) k = .next (.ret (.lit l) k) := by
      unfold primFinish; rw [Prim.arrOp?_of_eval_ok hl]; simp only; rw [mapM_lits]; simp [hl]
    refine ⟨1 + 1 + 2 * rest.length + 1, 1, .ret (.lit l) k, .ret (.lit l) k', ?_, .one rfl,
      .inl ⟨by omega, by omega, .ret .lit hk⟩⟩
    exact ((Silent.cons rfl (Silent.one rfl)).trans hc).trans (.one (by rw [hsc]; simpa using hfin))

theorem joint_iteT {a a' b : Expr} {env env' : List Value} {k k' : List Frame}
    (ih : Joint P₁ P₂ CR (.eval a env k) (.eval a' env' k')) :
    Joint P₁ P₂ CR (.eval (.ite (.lit (.bool true)) a b) env k) (.eval a' env' k') :=
  Joint.prefix (.cons rfl (.cons rfl (.cons rfl (.refl _ _)))) (.refl _ _) ih

theorem joint_iteF {a b b' : Expr} {env env' : List Value} {k k' : List Frame}
    (ih : Joint P₁ P₂ CR (.eval b env k) (.eval b' env' k')) :
    Joint P₁ P₂ CR (.eval (.ite (.lit (.bool false)) a b) env k) (.eval b' env' k') :=
  Joint.prefix (.cons rfl (.cons rfl (.cons rfl (.refl _ _)))) (.refl _ _) ih

theorem joint_letElim {v b b' : Expr} {env env' : List Value} {k k' : List Frame}
    (hv : isTotalValue v = true)
    (ih : ∀ w, Joint P₁ P₂ CR (.eval b (w :: env) k) (.eval b' env' k')) :
    Joint P₁ P₂ CR (.eval (.letE v b) env k) (.eval b' env' k') := by
  cases v <;> simp [isTotalValue] at hv
  case lit l => exact Joint.prefix (.cons rfl (.cons rfl (.cons rfl (.refl _ _)))) (.refl _ _) (ih _)
  case fn => exact Joint.prefix (.cons rfl (.cons rfl (.cons rfl (.refl _ _)))) (.refl _ _) (ih _)

theorem joint_beta {v v' b b' : Expr} {d c : Ty} {L : List EffId} {r : Ren} {env env' : List Value}
    {k k' : List Frame} (hv : isValueForm v = true) (hvv : ER r v v') (hb : ER r.drop.lift b b')
    (he : EnvR r env env') (hk : Forall2 FR k k') :
    Joint P₁ P₂ CR (.eval (.app (.fn d L c b) v) env k) (.eval (.letE v' b') env' k') := by
  rcases vf_step (P₁ := P₁) (P₂ := P₂) hv hvv he (.appFun (.clo env b) :: k) (.letBody env' b' :: k') with
    ⟨w, w', h1, h2, hw⟩ | htm
  · exact ⟨5, 3, _, _, .cons rfl (.cons rfl (.cons rfl (.cons h1 (.cons rfl (.refl _ _))))),
      .cons rfl (.cons h2 (.cons rfl (.refl _ _))),
      .inl ⟨by omega, by omega, .eval (EnvR.lift hw (EnvR.drop he)) hb hk⟩⟩
  · exact Joint.prefix (.cons rfl (.cons rfl (.cons rfl (.refl _ _)))) (.one rfl) (Joint.term htm)

theorem CC.cons_inv {r : Ren} {m : Nat} {v : Expr} {vs : List Expr} {alt e' : Expr}
    (h : CC r m (v :: vs) alt e') :
    ∃ v' rest, e' = .letE v' rest ∧ isValueForm v = true ∧ ER (Ren.addRN m r) v v' ∧
      CC r (m + 1) vs alt rest := by
  cases h with
  | cons h1 h2 h3 => exact ⟨_, _, rfl, h1, h2, h3⟩

/-- The case-of-constructor rule: the fields are evaluated on both sides in
the same order (on the contractum side by the nested `let`s), then the
selected alternative runs in related environments. -/
theorem joint_chain {r : Ren} {t : TypeId} {c : Nat} {alts : List Expr} {alt : Expr}
    {env env' : List Value} {k k' : List Frame}
    (halt : alts[c]? = some alt) (he : EnvR r env env') (hk : Forall2 FR k k') :
    ∀ (vs : List Expr) (v : Expr) (m : Nat) (done done' : List Value) (e'm : Expr),
      CC r m (v :: vs) alt e'm → done'.length = m → Forall2 VR done done' →
      Joint P₁ P₂ CR (.eval v env (.conArgs t c done env vs :: .caseAlts env alts :: k))
        (.eval e'm (done' ++ env') k')
  | vs, v, m, done, done', e'm, hcc, hlen, hd => by
    obtain ⟨v', rest, rfl, hvf, hvv, hrest⟩ := hcc.cons_inv
    have he' : EnvR (Ren.addRN m r) env (done' ++ env') := hlen ▸ EnvR.addRN he done'
    rcases vf_step (P₁ := P₁) (P₂ := P₂) hvf hvv he' (.conArgs t c done env vs :: .caseAlts env alts :: k)
        (.letBody (done' ++ env') rest :: k') with ⟨w, w', h1, h2, hw⟩ | htm
    · cases vs with
      | nil =>
        cases hrest with
        | nil hn =>
          have hl : (w :: done).length = m + 1 := by simp [Forall2.length_eq hd, hlen]
          have henv := EnvR.liftN he (.cons hw hd)
          rw [hl] at henv
          refine ⟨3, 3, .eval alt ((w :: done) ++ env) k, .eval rest ((w' :: done') ++ env') k',
            .cons h1 (.cons rfl (.cons (by simp [step, halt]) (.refl _ _))),
            .cons rfl (.cons h2 (.cons rfl (.refl _ _))), .inl ⟨by omega, by omega, .eval henv hn hk⟩⟩
      | cons v₂ vs₂ =>
        have ih := joint_chain (t := t) halt he hk vs₂ v₂ (m + 1) (w :: done) (w' :: done') rest hrest
          (by simp [hlen]) (.cons hw hd)
        exact Joint.prefix (.cons h1 (.cons rfl (.refl _ _))) (.cons rfl (.cons h2 (.cons rfl (.refl _ _)))) ih
    · exact Joint.prefix (.refl _ _) (.one rfl) (Joint.term htm)

theorem sizeOf_lt_of_getElem? {alts : List Expr} {c : Nat} {alt : Expr} (h : alts[c]? = some alt) :
    sizeOf alt < sizeOf alts :=
  List.sizeOf_lt_of_mem (List.mem_of_getElem? h)

/-- One round from a related evaluation configuration (strong induction on
the size of the redex side's expression). -/
theorem joint_eval (hP : ProgR P₁ P₂) : ∀ (n : Nat) {e e' : Expr} {r : Ren} {env env' : List Value}
    {k k' : List Frame}, sizeOf e < n → ER r e e' → EnvR r env env' → Forall2 FR k k' →
    Joint P₁ P₂ CR (.eval e env k) (.eval e' env' k')
  | 0, _, _, _, _, _, _, _, hn, _, _, _ => absurd hn (Nat.not_lt_zero _)
  | n + 1, _, _, _, env, env', k, k', hn, h, he, hk => by
    cases h with
    | var hr =>
      rcases (he _ _ hr).cases' with ⟨h1, h2⟩ | ⟨w, w', h1, h2, hw⟩
      · exact Joint.term (by simp [step, h1, h2, TM])
      · exact Joint.step (by simp [step, h1]) (by simp [step, h2]) (.ret hw hk)
    | lit => exact Joint.step rfl rfl (.ret .lit hk)
    | fn hb => exact Joint.step rfl rfl (.ret (.clo he hb) hk)
    | app hf ha => exact Joint.step rfl rfl (.eval he hf (.cons (.appArg he ha) hk))
    | letE hv hb => exact Joint.step rfl rfl (.eval he hv (.cons (.letBody he hb) hk))
    | @ref _ d ts =>
      rcases hP d with ⟨h1, h2⟩ | ⟨dd, dd', h1, h2, hb⟩
      · exact Joint.term (by simp [step, h1, h2, TM])
      · exact Joint.step (by simp [step, h1]) (by simp [step, h2]) (.eval (EnvR.nil some) (hb ts) hk)
    | con hargs =>
      cases hargs with
      | nil => exact Joint.step rfl rfl (.ret (.con .nil) hk)
      | cons ha hrest => exact Joint.step rfl rfl (.eval he ha (.cons (.conArgs .nil he hrest) hk))
    | case hs halts => exact Joint.step rfl rfl (.eval he hs (.cons (.caseAlts he halts) hk))
    | prim hargs =>
      cases hargs with
      | nil => exact joint_primFinish .nil hk rfl rfl
      | cons ha hrest => exact Joint.step rfl rfl (.eval he ha (.cons (.primArgs .nil he hrest) hk))
    | ite hc ht hf => exact Joint.step rfl rfl (.eval he hc (.cons (.iteBranch he ht hf) hk))
    | perform ha => exact Joint.step rfl rfl (.eval he ha (.cons .performArg hk))
    | fail => exact Joint.term (by simp [step, TM])
    | fold hl => exact joint_fold hl hk
    | iteT ha => exact joint_iteT (joint_eval hP n (by simp at hn; omega) ha he hk)
    | iteF hb => exact joint_iteF (joint_eval hP n (by simp at hn; omega) hb he hk)
    | letElim hv hb => exact joint_letElim hv fun _ => joint_eval hP n (by simp at hn; omega) hb he.drop hk
    | beta hv hvv hb => exact joint_beta hv hvv hb he hk
    | caseCon halt hcc =>
      cases hcc with
      | nil hn' =>
        have hs := sizeOf_lt_of_getElem? halt
        exact Joint.prefix (.cons rfl (.cons rfl (.cons (by simp [step, halt]) (.refl _ _)))) (.refl _ _)
          (joint_eval hP n (by simp at hn; omega) hn' he hk)
      | cons hvf hvv hrest =>
        exact Joint.prefix (.cons rfl (.cons rfl (.refl _ _))) (.refl _ _)
          (joint_chain halt he hk _ _ 0 [] [] _ (.cons hvf hvv hrest) rfl .nil)

/-- **`CR` is a stuttering bisimulation** for programs with related definitions. -/
theorem cr_isSim (hP : ProgR P₁ P₂) : IsSim P₁ P₂ CR := by
  intro c₁ c₂ h
  cases h with
  | eval he hr hk => exact joint_eval hP _ (Nat.lt_succ_self _) hr he hk
  | ret hv hk => exact joint_ret hv hk

/-- Related configurations are observationally equivalent. -/
theorem cr_xobsEq (hP : ProgR P₁ P₂) {c₁ c₂ : Config} (h : CR c₁ c₂) : XObsEq P₁ P₂ c₁ c₂ :=
  xobsEq_of_isSim (cr_isSim hP) h

/-- `ER`-related expressions, evaluated in related environments, are
observationally equivalent. -/
theorem er_xobsEq (hP : ProgR P₁ P₂) {r : Ren} {e e' : Expr} {env env' : List Value}
    (h : ER r e e') (he : EnvR r env env') : XObsEq P₁ P₂ (.eval e env []) (.eval e' env' []) :=
  cr_xobsEq hP (.eval he h .nil)

end

end Noema.Rewrite

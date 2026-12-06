import Noema.Compile.IRLive
import Noema.Compile.IRLiveRun
import Noema.Compile.IRSim
/-!
# The trimmed machine computes what the reference IR machine computes (WG-6279)

`LRel prog lp` says the annotated program `lp` is an annotation of the IR program `prog`.
`LCR` relates an IR configuration to a trimmed one: the same code (`LExpr.erase`), related
continuations, and environments that *agree on the slots the code reads* (`LAgree`): the trimmed
machine's environments hold `dummyV` in slots nothing will read again, so values are related by `LVR`,
which is equality up to such slots (closures' captured environments are related on the slots their
code reads).  `lstep_sim` shows one IR step and one trimmed step give related results (or the
trimmed step is `bail`); `lrun_sim` gives the same for any number of steps, with equal step counts.
`liveRun_correct` composes this with `lower_correct`: the trimmed machine on a lowered program
computes what `Noema.run` computes on the kernel program.
-/
namespace Noema.Compile

open Noema

/-! ## Which slots an annotated expression reads, and its erasure -/

mutual
/-- `e.uses j`: evaluating `e` may read slot `j` of its environment (as annotated). -/
def LExpr.uses : LExpr → Nat → Prop
  | .var i, j => j = i
  | .lit _, _ => False
  | .mkClo _ keep, j => keep.testBit j = true
  | .app f a _ _, j => f.uses j ∨ a.uses j
  | .letE v b _ _, j => v.uses j ∨ b.uses (j + 1)
  | .global _, _ => False
  | .con _ _ args, j => args.uses j
  | .case s _ _ alts, j => s.uses j ∨ alts.uses j
  | .prim _ args, j => args.uses j
  | .ite c t e _ _ _ _, j => c.uses j ∨ t.uses j ∨ e.uses j
  | .perform _ a, j => a.uses j
  | .fail _, _ => False
def LArgs.uses : LArgs → Nat → Prop
  | .nil, _ => False
  | .cons e _ _ rest, j => e.uses j ∨ rest.uses j
/-- An alternative entered with `n` fields (`n` in its arity set) reads slot `j + n` of its own
environment for slot `j` of the outer one. -/
def LAlts.uses : LAlts → Nat → Prop
  | .nil, _ => False
  | .cons e ar _ rest, j => (∃ n, ar.testBit n = true ∧ e.uses (j + n)) ∨ rest.uses j
end

mutual
def LExpr.erase : LExpr → IRExpr
  | .var i => .var i
  | .lit l => .lit l
  | .mkClo f _ => .mkClo f
  | .app f a _ _ => .app f.erase a.erase
  | .letE v b _ _ => .letE v.erase b.erase
  | .global g => .global g
  | .con t k args => .con t k args.erase
  | .case s _ _ alts => .case s.erase alts.erase
  | .prim p args => .prim p args.erase
  | .ite c t e _ _ _ _ => .ite c.erase t.erase e.erase
  | .perform op a => .perform op a.erase
  | .fail m => .fail m
def LArgs.erase : LArgs → List IRExpr
  | .nil => []
  | .cons e _ _ rest => e.erase :: rest.erase
def LAlts.erase : LAlts → List IRExpr
  | .nil => []
  | .cons e _ _ rest => e.erase :: rest.erase
end

/-! ## Well-formed annotations -/

mutual
/-- The annotation facts the simulation needs: every cleared slot is one the code that keeps
running does not read, and closure captures cover what the closure body reads. -/
inductive LWf (lp : LProgram) : LExpr → Prop
  | var : LWf lp (.var i)
  | lit : LWf lp (.lit l)
  | mkClo : (∀ lf : LFun, lp.funs[f]? = some lf → ∀ j, lf.body.uses (j + 2) → keep.testBit j = true) →
      LWf lp (.mkClo f keep)
  | app : LWf lp f → LWf lp a → (∀ j, cf.testBit j = true → ¬ f.uses j) →
      (∀ j, ca.testBit j = true → ¬ a.uses j) → LWf lp (.app f a cf ca)
  | letE : LWf lp v → LWf lp b → (∀ j, cv.testBit j = true → ¬ v.uses j) →
      (∀ j, cb.testBit j = true → ¬ b.uses (j + 1)) → LWf lp (.letE v b cv cb)
  | global : LWf lp (.global g)
  | con : LWfA lp args → LWf lp (.con t k args)
  | case : LWf lp s → LWfAl lp alts → (∀ j, cs.testBit j = true → ¬ s.uses j) →
      (∀ j, cf.testBit j = true → ¬ alts.uses j) → LWf lp (.case s cs cf alts)
  | prim : LWfA lp args → LWf lp (.prim p args)
  | ite : LWf lp c → LWf lp t → LWf lp e → (∀ j, cc.testBit j = true → ¬ c.uses j) →
      (∀ j, cf.testBit j = true → ¬ (t.uses j ∨ e.uses j)) →
      (∀ j, ct.testBit j = true → ¬ t.uses j) → (∀ j, ce.testBit j = true → ¬ e.uses j) →
      LWf lp (.ite c t e cc cf ct ce)
  | perform : LWf lp a → LWf lp (.perform op a)
  | fail : LWf lp (.fail m)
inductive LWfA (lp : LProgram) : LArgs → Prop
  | nil : LWfA lp .nil
  | cons : LWf lp e → (∀ j, cur.testBit j = true → ¬ e.uses j) →
      (∀ j, frame.testBit j = true → ¬ rest.uses j) → LWfA lp rest → LWfA lp (.cons e cur frame rest)
inductive LWfAl (lp : LProgram) : LAlts → Prop
  | nil : LWfAl lp .nil
  | cons : LWf lp e → (∀ j, clr.testBit j = true → ¬ ∃ n, ar.testBit n = true ∧ e.uses (j + n)) →
      LWfAl lp rest → LWfAl lp (.cons e ar clr rest)
end

/-- `lp` is an annotation of the IR program `prog`. -/
structure LRel (prog : IRProgram) (lp : LProgram) : Prop where
  funs_none : ∀ f : Nat, prog.funs[f]? = none → lp.funs[f]? = none
  funs_some : ∀ (f : Nat) (fn : IRFun), prog.funs[f]? = some fn →
    ∃ lf : LFun, lp.funs[f]? = some lf ∧ lf.body.erase = fn.body ∧ LWf lp lf.body ∧
      (lf.selfLive = false → ¬ lf.body.uses 1)
  globals_none : ∀ g : Nat, prog.globals[g]? = none → lp.globals[g]? = none
  globals_some : ∀ (g : Nat) (gl : IRGlobal), prog.globals[g]? = some gl →
    ∃ le : LExpr, lp.globals[g]? = some le ∧ le.erase = gl.body ∧ LWf lp le
  entry : lp.entry.erase = prog.entry ∧ LWf lp lp.entry

/-! ## Related values, environments, frames and configurations -/

/-- Values agree up to slots nothing reads: literals, constructors and arrays exactly; a closure's
captured environment on the slots its code reads. -/
inductive LVR (lp : LProgram) : IRValue → IRValue → Prop
  | lit : LVR lp (.lit l) (.lit l)
  | con : Forall2 (LVR lp) vs ws → LVR lp (.con t k vs) (.con t k ws)
  | arr : Forall2 (LVR lp) xs.toList ys.toList → LVR lp (.arr xs) (.arr ys)
  | clo : env.length = env'.length →
      (∀ lf : LFun, lp.funs[f]? = some lf → ∀ j, lf.body.uses (j + 2) →
        ∀ a b, env[j]? = some a → env'[j]? = some b → LVR lp a b) →
      LVR lp (.clo f env) (.clo f env')

/-- Environments of equal length that are related on the slots `S`. -/
def LAgree (lp : LProgram) (S : Nat → Prop) (env env' : List IRValue) : Prop :=
  env.length = env'.length ∧ ∀ j, S j → ∀ a b, env[j]? = some a → env'[j]? = some b → LVR lp a b

/-- The environment kept in the frame of an argument list is irrelevant after the last argument. -/
def LAgreeA (lp : LProgram) (rest : LArgs) (env env' : List IRValue) : Prop :=
  rest.isNil = true ∨ LAgree lp rest.uses env env'

inductive LFR (lp : LProgram) : IRFrame → LFrame → Prop
  | appArg : e'.erase = a → LWf lp e' → LAgree lp e'.uses env env' →
      LFR lp (.appArg env a) (.appArg env' e')
  | appFun : LVR lp f f' → LFR lp (.appFun f) (.appFun f')
  | letBody : b'.erase = b → LWf lp b' → LAgree lp (fun j => b'.uses (j + 1)) env env' →
      LFR lp (.letBody env b) (.letBody env' b')
  | conArgs : Forall2 (LVR lp) done done' → rest'.erase = rest → LWfA lp rest' →
      LAgreeA lp rest' env env' → LFR lp (.conArgs t k done env rest) (.conArgs t k done' env' rest')
  | caseAlts : alts'.erase = alts → LWfAl lp alts' → LAgree lp alts'.uses env env' →
      LFR lp (.caseAlts env alts) (.caseAlts env' alts')
  | primArgs : Forall2 (LVR lp) done done' → rest'.erase = rest → LWfA lp rest' →
      LAgreeA lp rest' env env' → LFR lp (.primArgs p done env rest) (.primArgs p done' env' rest')
  | iteBranch : t'.erase = t → e'.erase = e → LWf lp t' → LWf lp e' →
      (∀ j, ct.testBit j = true → ¬ t'.uses j) → (∀ j, ce.testBit j = true → ¬ e'.uses j) →
      LAgree lp (fun j => t'.uses j ∨ e'.uses j) env env' →
      LFR lp (.iteBranch env t e) (.iteBranch env' t' e' ct ce)
  | performArg : LFR lp (.performArg op) (.performArg op)

abbrev LSR (lp : LProgram) := Forall2 (LFR lp)

inductive LCR (lp : LProgram) : IRConfig → LConfig → Prop
  | eval : e'.erase = e → LWf lp e' → LAgree lp e'.uses env env' → LSR lp k k' →
      LCR lp (.eval e env k) (.eval e' env' k')
  | ret : LVR lp v w → LSR lp k k' → LCR lp (.ret v k) (.ret w k')

/-- Related step results; a `bail` of the trimmed machine relates to anything. -/
inductive LStepR (lp : LProgram) : IRStep → LStep → Prop
  | next : LCR lp c c' → LStepR lp (.next c) (.next c')
  | done : LVR lp v w → LStepR lp (.done v) (.done w)
  | request : LVR lp v w → LSR lp k k' → LStepR lp (.request op v k) (.request op w k')
  | failed : LStepR lp (.failed m) (.failed m)
  | stuck : LStepR lp (.stuck why) (.stuck why')
  | bail : LStepR lp s .bail

inductive LOutR (lp : LProgram) : IROutcome → LOutcome → Prop
  | value : LVR lp v w → LOutR lp (.value v) (.value w)
  | request : LVR lp v w → LSR lp k k' → LOutR lp (.request op v k) (.request op w k')
  | failed : LOutR lp (.failed m) (.failed m)
  | stuck : LOutR lp (.stuck why) (.stuck why')
  | exhausted : LCR lp c c' → LOutR lp (.exhausted c) (.exhausted c')

/-! ## Facts about `clearMask` and `LAgree` -/

theorem clearMask_length : ∀ (env : List IRValue) (m : Nat), (clearMask env m).length = env.length
  | [], m => by simp [clearMask]
  | v :: vs, m => by
    unfold clearMask
    split
    · rfl
    · simp [clearMask_length vs]

theorem clearMask_getElem? : ∀ (env : List IRValue) (m j : Nat),
    (clearMask env m)[j]? = (env[j]?).map (fun v => if m.testBit j = true then dummyV else v)
  | [], m, j => by simp [clearMask]
  | v :: vs, m, j => by
    unfold clearMask
    split
    · next h =>
      subst h
      simp
    · next h =>
      cases j with
      | zero =>
        simp only [List.getElem?_cons_zero, Option.map_some, Nat.testBit_zero]
        by_cases h2 : m % 2 = 1 <;> simp [h2]
      | succ j =>
        simp only [List.getElem?_cons_succ, Nat.testBit_succ]
        exact clearMask_getElem? vs (m / 2) j

theorem LAgree.mono {S S' : Nat → Prop} (h : LAgree lp S env env') (hs : ∀ j, S' j → S j) :
    LAgree lp S' env env' := ⟨h.1, fun j hj => h.2 j (hs j hj)⟩

theorem LAgree.clear {S S' : Nat → Prop} (h : LAgree lp S env env') (hs : ∀ j, S' j → S j)
    (hm : ∀ j, m.testBit j = true → ¬ S' j) : LAgree lp S' env (clearMask env' m) := by
  refine ⟨by rw [clearMask_length]; exact h.1, fun j hj a b ha hb => ?_⟩
  rw [clearMask_getElem?] at hb
  cases hq : env'[j]? with
  | none => rw [hq] at hb; simp at hb
  | some q =>
    rw [hq] at hb
    simp only [Option.map_some, Option.some.injEq] at hb
    have : m.testBit j = false := by
      cases hh : m.testBit j
      · rfl
      · exact absurd hj (hm j hh)
    rw [this] at hb
    simp only [Bool.false_eq_true, ite_false] at hb
    subst hb
    exact h.2 j (hs j hj) a q ha hq

theorem LAgree.cons {S : Nat → Prop} (h : LAgree lp (fun j => S (j + 1)) env env') (hv : LVR lp v w) :
    LAgree lp S (v :: env) (w :: env') := by
  refine ⟨by simp [h.1], fun j hj a b ha hb => ?_⟩
  cases j with
  | zero =>
    simp at ha hb
    subst ha; subst hb; exact hv
  | succ j =>
    simp at ha hb
    exact h.2 j hj a b ha hb


theorem LAgree.getElem? {S : Nat → Prop} (h : LAgree lp S env env') (hi : S i) :
    (env[i]? = none ∧ env'[i]? = none) ∨ ∃ a b, env[i]? = some a ∧ env'[i]? = some b ∧ LVR lp a b := by
  cases ha : env[i]? with
  | none =>
    left
    refine ⟨rfl, ?_⟩
    have h1 : env.length ≤ i := by
      false_or_by_contra
      rename_i hn
      have := List.getElem?_eq_getElem (l := env) (i := i) (by omega)
      rw [ha] at this; cases this
    exact List.getElem?_eq_none (by rw [← h.1]; exact h1)
  | some a =>
    right
    have h1 : i < env.length := getElem?_some_lt ha
    have h2 : i < env'.length := by rw [← h.1]; exact h1
    obtain ⟨b, hb⟩ : ∃ b, env'[i]? = some b := ⟨env'[i], List.getElem?_eq_getElem h2⟩
    exact ⟨a, b, rfl, hb, h.2 i hi a b ha hb⟩

theorem mapM_asLit_vr : ∀ {vs ws : List IRValue}, Forall2 (LVR lp) vs ws →
    vs.mapM IRValue.asLit = ws.mapM IRValue.asLit
  | _, _, .nil => rfl
  | _, _, .cons h hs => by
    have ih := mapM_asLit_vr hs
    cases h <;> simp [List.mapM_cons, IRValue.asLit, ih]

theorem valOps_vr : ValOps.Rel IRValue.ops IRValue.ops (LVR lp) where
  lit _ := .lit
  asLit h := by cases h <;> rfl
  asArr h := by cases h <;> first | exact .none | exact .some (by assumption)
  arr h := .arr h

theorem lPrimFinish_rel {vs ws : List IRValue} (hv : Forall2 (LVR lp) vs ws) (hk : LSR lp k k') :
    LStepR lp (irPrimFinish p vs k) (lPrimFinish p ws k') := by
  unfold irPrimFinish lPrimFinish
  cases hop : p.arrOp? with
  | some op =>
    simp only
    have h := arrStep_rel valOps_vr op hv
    revert h
    generalize arrStep IRValue.ops op vs = a
    generalize arrStep IRValue.ops op ws = b
    intro h
    cases h with
    | ret h => exact .next (.ret h hk)
    | fail => exact .failed
    | stuck => exact .stuck
    | call1 hf hx hd =>
      simp only [lArrToStep, irArrToStep]
      exact .next (.ret hx (.cons (.appFun hf) (.cons (.primArgs hd rfl .nil (.inl rfl)) hk)))
    | call2 hf ha hb hd =>
      simp only [lArrToStep, irArrToStep]
      refine .next (.ret ha (.cons (.appFun hf) (.cons (.appArg (e' := .var 0) rfl .var ?_) (.cons
        (.primArgs hd rfl .nil (.inl rfl)) hk))))
      refine ⟨by simp, fun j hj a b h1 h2 => ?_⟩
      have hj0 : j = 0 := hj
      subst hj0
      simp at h1 h2
      subst h1; subst h2; exact hb
  | none =>
    simp only
    rw [mapM_asLit_vr hv]
    cases ws.mapM IRValue.asLit with
    | none => exact .stuck
    | some ls =>
      dsimp only
      cases p.eval ls with
      | ok l => exact .next (.ret .lit hk)
      | error m => exact .failed

theorem LAlts.get?_spec {lp : LProgram} : ∀ {alts : LAlts}, LWfAl lp alts → ∀ (c : Nat),
    (alts.erase[c]? = none ∧ alts.get? c = none) ∨
    ∃ e ar clr, alts.erase[c]? = some e.erase ∧ alts.get? c = some (e, ar, clr) ∧ LWf lp e ∧
      (∀ j, clr.testBit j = true → ¬ ∃ n, ar.testBit n = true ∧ e.uses (j + n)) ∧
      (∀ j n, ar.testBit n = true → e.uses (j + n) → alts.uses j)
  | .nil, _, _ => by left; simp [LAlts.erase, LAlts.get?]
  | .cons e ar clr rest, .cons hw hc hr, c => by
    cases c with
    | zero =>
      right
      exact ⟨e, ar, clr, by simp [LAlts.erase], by simp [LAlts.get?], hw, hc,
        fun j n hn hu => Or.inl ⟨n, hn, hu⟩⟩
    | succ c =>
      rcases LAlts.get?_spec hr c with ⟨h1, h2⟩ | ⟨e2, ar2, clr2, h1, h2, h3, h4, h5⟩
      · left; simp [LAlts.erase, LAlts.get?, h1, h2]
      · right
        exact ⟨e2, ar2, clr2, by simp [LAlts.erase, h1], by simp [LAlts.get?, h2], h3, h4,
          fun j n hn hu => Or.inr (h5 j n hn hu)⟩


theorem agreeA_frameEnv {rest : LArgs} {S : Nat → Prop} {fr : Nat} (h : LAgree lp S env env')
    (hs : ∀ j, rest.uses j → S j) (hm : ∀ j, fr.testBit j = true → ¬ rest.uses j) :
    LAgreeA lp rest env (frameEnv rest env' fr) := by
  cases rest with
  | nil => exact .inl rfl
  | cons _ _ _ _ => exact .inr (h.clear hs hm)

theorem agree_call {lf : LFun} (hself : lf.selfLive = false → ¬ lf.body.uses 1) (hv : LVR lp v w)
    (hf : LVR lp f f') (hlen : cenv.length = cenv'.length)
    (hcl : ∀ j, lf.body.uses (j + 2) → ∀ a b, cenv[j]? = some a → cenv'[j]? = some b → LVR lp a b) :
    LAgree lp lf.body.uses (v :: f :: cenv) (w :: (if lf.selfLive then f' else dummyV) :: cenv') := by
  refine ⟨by simp [hlen], fun j hj a b ha hb => ?_⟩
  match j, ha, hb with
  | 0, ha, hb =>
    simp at ha hb; subst ha; subst hb; exact hv
  | 1, ha, hb =>
    simp at ha hb; subst ha
    cases hs : lf.selfLive with
    | true => simp [hs] at hb; subst hb; exact hf
    | false => exact absurd hj (hself hs)
  | j + 2, ha, hb =>
    simp at ha hb; exact hcl j hj a b ha hb

theorem agree_alt {vs ws : List IRValue} {alts : LAlts} {e : LExpr} {ar clr : Nat}
    (hvs : Forall2 (LVR lp) vs ws) (hag : LAgree lp alts.uses env env')
    (hsub : ∀ j n, ar.testBit n = true → e.uses (j + n) → alts.uses j)
    (hn : ar.testBit vs.length = true)
    (hclr : ∀ j, clr.testBit j = true → ¬ ∃ n, ar.testBit n = true ∧ e.uses (j + n)) :
    LAgree lp e.uses (vs.reverse ++ env) (ws.reverse ++ clearMask env' clr) := by
  have hrev := forall2_reverse hvs
  have hl := forall2_length hvs
  refine ⟨by simp [clearMask_length, hag.1, hl], fun j hj a b ha hb => ?_⟩
  by_cases hjn : j < vs.length
  · have h1 : j < vs.reverse.length := by simpa using hjn
    have h2 : j < ws.reverse.length := by simp; omega
    rw [List.getElem?_append_left h1] at ha
    rw [List.getElem?_append_left h2] at hb
    rcases forall2_getElem?_rel (i := j) hrev with ⟨h3, _⟩ | ⟨a', b', h3, h4, hr⟩
    · rw [h3] at ha; cases ha
    · rw [h3] at ha; rw [h4] at hb; cases ha; cases hb; exact hr
  · have h1 : vs.reverse.length ≤ j := by simp; omega
    have h2 : ws.reverse.length ≤ j := by simp; omega
    rw [List.getElem?_append_right h1] at ha
    rw [List.getElem?_append_right h2] at hb
    simp only [List.length_reverse] at ha hb
    rw [← hl, clearMask_getElem?] at hb
    cases hq : env'[j - vs.length]? with
    | none => rw [hq] at hb; simp at hb
    | some q =>
      rw [hq] at hb
      simp only [Option.map_some, Option.some.injEq] at hb
      have hbit : clr.testBit (j - vs.length) = false := by
        cases hh : clr.testBit (j - vs.length)
        · rfl
        · exact absurd ⟨vs.length, hn, by rw [Nat.sub_add_cancel (by omega)]; exact hj⟩ (hclr _ hh)
      rw [hbit] at hb
      simp only [Bool.false_eq_true, ite_false] at hb
      subst hb
      refine hag.2 (j - vs.length) (hsub _ vs.length hn ?_) a q ha hq
      rw [Nat.sub_add_cancel (by omega)]; exact hj

/-- **One-step simulation.**  Related configurations step to related results (or the trimmed
machine bails out). -/
theorem lstep_sim {prog : IRProgram} {lp : LProgram} (hR : LRel prog lp) :
    LCR lp c c' → LStepR lp (irStep prog c) (lstep lp c')
  | .eval he hw ha hk => by
    subst he
    cases hw with
    | var =>
      rename_i i
      rcases ha.getElem? (i := i) (by simp [LExpr.uses]) with ⟨h1, h2⟩ | ⟨a, b, h1, h2, hab⟩
      · simp only [LExpr.erase, irStep, lstep, h1, h2]; exact .stuck
      · simp only [LExpr.erase, irStep, lstep, h1, h2]; exact .next (.ret hab hk)
    | lit => exact .next (.ret .lit hk)
    | mkClo hkeep =>
      refine .next (.ret (.clo ha.1 ?_) hk)
      intro lf hlf j hj a b h1 h2
      exact ha.2 j (hkeep lf hlf j hj) a b h1 h2
    | app hf hA hcf hca =>
      exact .next (.eval rfl hf (ha.clear (fun j hj => Or.inl hj) hcf)
        (.cons (.appArg rfl hA (ha.clear (fun j hj => Or.inr hj) hca)) hk))
    | letE hv hb hcv hcb =>
      exact .next (.eval rfl hv (ha.clear (fun j hj => Or.inl hj) hcv)
        (.cons (.letBody rfl hb (ha.clear (fun j hj => Or.inr hj) hcb)) hk))
    | global =>
      rename_i g
      simp only [LExpr.erase, irStep, lstep]
      cases hg : prog.globals[g]? with
      | none => rw [hR.globals_none g hg]; exact .stuck
      | some gl =>
        obtain ⟨le, hle, he, hwf⟩ := hR.globals_some g gl hg
        rw [hle]
        exact .next (.eval he hwf ⟨rfl, fun j _ a b h => by simp at h⟩ hk)
    | con hA =>
      cases hA with
      | nil => exact .next (.ret (.con .nil) hk)
      | cons hwa hcur hfr hrest =>
        exact .next (.eval rfl hwa (ha.clear (fun j hj => Or.inl hj) hcur)
          (.cons (.conArgs .nil rfl hrest (agreeA_frameEnv ha (fun j hj => Or.inr hj) hfr)) hk))
    | case hs hAl hcs hcf =>
      exact .next (.eval rfl hs (ha.clear (fun j hj => Or.inl hj) hcs)
        (.cons (.caseAlts rfl hAl (ha.clear (fun j hj => Or.inr hj) hcf)) hk))
    | prim hA =>
      cases hA with
      | nil => exact lPrimFinish_rel .nil hk
      | cons hwa hcur hfr hrest =>
        exact .next (.eval rfl hwa (ha.clear (fun j hj => Or.inl hj) hcur)
          (.cons (.primArgs .nil rfl hrest (agreeA_frameEnv ha (fun j hj => Or.inr hj) hfr)) hk))
    | ite hc ht he hcc hcf hct hce =>
      exact .next (.eval rfl hc (ha.clear (fun j hj => Or.inl hj) hcc)
        (.cons (.iteBranch rfl rfl ht he hct hce (ha.clear (fun j hj => Or.inr hj) hcf)) hk))
    | perform hw => exact .next (.eval rfl hw ha (.cons .performArg hk))
    | fail => exact .failed
  | .ret hv hk => by
    cases hk with
    | nil => exact .done hv
    | cons hf hk =>
      cases hf with
      | appArg he hw ha => subst he; exact .next (.eval rfl hw ha (.cons (.appFun hv) hk))
      | appFun hfv =>
        cases hfv with
        | lit => exact .stuck
        | con _ => exact .stuck
        | arr _ => exact .stuck
        | clo hlen hcl =>
          rename_i fi cenv cenv'
          simp only [irStep, lstep]
          cases hfn : prog.funs[fi]? with
          | none => rw [hR.funs_none fi hfn]; exact .stuck
          | some fn =>
            obtain ⟨lf, hlf, he, hwf, hself⟩ := hR.funs_some fi fn hfn
            rw [hlf]
            exact .next (.eval he hwf (agree_call hself hv (.clo hlen hcl) hlen (hcl lf hlf)) hk)
      | letBody he hw ha => subst he; exact .next (.eval rfl hw (ha.cons hv) hk)
      | conArgs hdone he hw hag =>
        cases hw with
        | nil => subst he; exact .next (.ret (.con (forall2_reverse (.cons hv hdone))) hk)
        | cons hwa hcur hfr hrest2 =>
          subst he
          have hag' := hag.resolve_left (by simp [LArgs.isNil])
          exact .next (.eval rfl hwa (hag'.clear (fun j hj => Or.inl hj) hcur)
            (.cons (.conArgs (.cons hv hdone) rfl hrest2
              (agreeA_frameEnv hag' (fun j hj => Or.inr hj) hfr)) hk))
      | caseAlts he hw hag =>
        subst he
        cases hv with
        | lit => exact .stuck
        | clo _ _ => exact .stuck
        | arr _ => exact .stuck
        | @con vs ws t c hvs =>
          simp only [irStep, lstep]
          rcases LAlts.get?_spec hw c with ⟨h1, h2⟩ | ⟨alt, ar, clr, h1, h2, hwa, hclr, hsub⟩
          · rw [h1, h2]; exact .stuck
          · rw [h1, h2]
            have hl := forall2_length hvs
            by_cases hn : ar.testBit vs.length = true
            · have hn' : ar.testBit ws.length = true := by rw [← hl]; exact hn
              simp only [hn', ite_true]
              exact .next (.eval rfl hwa (agree_alt hvs hag hsub hn hclr) hk)
            · have hn' : ¬ ar.testBit ws.length = true := by rw [← hl]; exact hn
              simp only [hn']
              exact .bail
      | primArgs hdone he hw hag =>
        cases hw with
        | nil => subst he; exact lPrimFinish_rel (forall2_reverse (.cons hv hdone)) hk
        | cons hwa hcur hfr hrest2 =>
          subst he
          have hag' := hag.resolve_left (by simp [LArgs.isNil])
          exact .next (.eval rfl hwa (hag'.clear (fun j hj => Or.inl hj) hcur)
            (.cons (.primArgs (.cons hv hdone) rfl hrest2
              (agreeA_frameEnv hag' (fun j hj => Or.inr hj) hfr)) hk))
      | iteBranch he1 he2 hwt hwe hct hce hag =>
        subst he1; subst he2
        cases hv with
        | lit =>
          rename_i l
          cases l with
          | bool b =>
            cases b
            · exact .next (.eval rfl hwe (hag.clear (fun j hj => Or.inr hj) hce) hk)
            · exact .next (.eval rfl hwt (hag.clear (fun j hj => Or.inl hj) hct) hk)
          | _ => exact .stuck
        | clo _ _ => exact .stuck
        | con _ => exact .stuck
        | arr _ => exact .stuck
      | performArg => exact .request hv hk

/-- **Fuel-bounded simulation.**  For every fuel, related configurations run to related outcomes in
the same number of steps, unless the trimmed machine bails out. -/
theorem lrun_sim {prog : IRProgram} {lp : LProgram} (hR : LRel prog lp) : ∀ (n : Nat) {c : IRConfig}
    {c' : LConfig}, LCR lp c c' →
    (lrun lp n c').1 = .bail ∨
      (LOutR lp (irRun prog n c).1 (lrun lp n c').1 ∧ (irRun prog n c).2 = (lrun lp n c').2)
  | 0, _, _, h => Or.inr ⟨.exhausted h, rfl⟩
  | n + 1, c, c', h => by
    have hs := lstep_sim hR h
    simp only [irRun, lrun]
    generalize irStep prog c = s at hs ⊢
    generalize lstep lp c' = s' at hs ⊢
    cases hs with
    | next hc =>
      dsimp only
      rcases lrun_sim hR n hc with h1 | ⟨h1, h2⟩
      · exact Or.inl h1
      · exact Or.inr ⟨h1, by omega⟩
    | done hv => exact Or.inr ⟨.value hv, rfl⟩
    | request hv hk => exact Or.inr ⟨.request hv hk, rfl⟩
    | failed => exact Or.inr ⟨.failed, rfl⟩
    | stuck => exact Or.inr ⟨.stuck, rfl⟩
    | bail => exact Or.inl rfl


/-! ## The annotation is sound -/

theorem mdiff_spec {x y j : Nat} (h : (mdiff x y).testBit j = true) :
    x.testBit j = true ∧ y.testBit j = false := by
  simp only [mdiff, Nat.testBit_xor, Nat.testBit_and] at h
  cases hx : x.testBit j <;> cases hy : y.testBit j <;> simp [hx, hy] at h ⊢

theorem or_testBit_left {x y j : Nat} (h : x.testBit j = true) : (x ||| y).testBit j = true := by
  simp [Nat.testBit_or, h]

theorem or_testBit_right {x y j : Nat} (h : y.testBit j = true) : (x ||| y).testBit j = true := by
  simp [Nat.testBit_or, h]

/-- A slot in a difference with `m` is not read by code whose reads are within `m`. -/
theorem live_disj {P : Nat → Prop} {x m j : Nat} (hu : ∀ j, P j → m.testBit j = true)
    (hd : (mdiff x m).testBit j = true) : ¬ P j := fun h => by
  have := (mdiff_spec hd).2
  rw [hu j h] at this; cases this

theorem shiftWin_mem : ∀ (n j m ar : Nat), ar.testBit n = true → m.testBit (j + n) = true →
    (shiftWin m ar).testBit j = true
  | 0, j, m, ar, h1, h2 => by
    have hne : ar ≠ 0 := by
      intro h0; subst h0; simp at h1
    have hodd : ar % 2 = 1 := by
      simpa [Nat.testBit_zero] using h1
    rw [shiftWin]
    simp only [hne, hodd, ite_true, ite_false]
    exact or_testBit_left (by simpa using h2)
  | n + 1, j, m, ar, h1, h2 => by
    have hne : ar ≠ 0 := by
      intro h0; subst h0; simp at h1
    rw [shiftWin]
    simp only [hne, ite_false]
    refine or_testBit_right (shiftWin_mem n j (m >>> 1) (ar / 2) ?_ ?_)
    · simpa [Nat.testBit_succ] using h1
    · rw [Nat.testBit_shiftRight]; rw [← h2]; congr 1; omega


mutual
theorem annotE_spec {tbl : List (List Nat)} {fm : Array Nat} {lp : LProgram}
    (hfm : ∀ (g m : Nat), fm[g]? = some m → ∀ lf : LFun, lp.funs[g]? = some lf →
      ∀ j, lf.body.uses j → m.testBit j = true) :
    ∀ (e : IRExpr) (e' : LExpr) (m : Nat), annotE tbl fm e = some (e', m) →
      e'.erase = e ∧ (∀ j, e'.uses j → m.testBit j = true) ∧ LWf lp e'
  | .var i, e', m, h => by
    simp only [annotE, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    refine ⟨rfl, fun j hj => ?_, .var⟩
    have : j = i := hj
    subst this
    simp [Nat.testBit_shiftLeft]
  | .lit l, e', m, h => by
    simp only [annotE, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨rfl, fun j hj => hj.elim, .lit⟩
  | .mkClo f, e', m, h => by
    simp only [annotE] at h
    cases hf : fm[f]? with
    | none => rw [hf] at h; simp at h
    | some mf =>
      rw [hf] at h
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      refine ⟨rfl, fun j hj => hj, .mkClo fun lf hlf j hj => ?_⟩
      have := hfm f mf hf lf hlf (j + 2) hj
      rw [Nat.testBit_shiftRight, Nat.add_comm]; exact this
  | .app f a, e', m, h => by
    simp only [annotE] at h
    cases hf : annotE tbl fm f with
    | none => rw [hf] at h; simp at h
    | some rf =>
      obtain ⟨f', mf⟩ := rf
      cases ha : annotE tbl fm a with
      | none => rw [hf, ha] at h; simp at h
      | some ra =>
        obtain ⟨a', ma⟩ := ra
        rw [hf, ha] at h
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hf1, hf2, hf3⟩ := annotE_spec hfm f f' mf hf
        obtain ⟨ha1, ha2, ha3⟩ := annotE_spec hfm a a' ma ha
        refine ⟨by simp [LExpr.erase, hf1, ha1], fun j hj => ?_, .app hf3 ha3
          (fun j hj => live_disj hf2 hj) (fun j hj => live_disj ha2 hj)⟩
        rcases hj with hj | hj
        · exact or_testBit_left (hf2 j hj)
        · exact or_testBit_right (ha2 j hj)
  | .letE v b, e', m, h => by
    simp only [annotE] at h
    cases hv : annotE tbl fm v with
    | none => rw [hv] at h; simp at h
    | some rv =>
      obtain ⟨v', mv⟩ := rv
      cases hb : annotE tbl fm b with
      | none => rw [hv, hb] at h; simp at h
      | some rb =>
        obtain ⟨b', mb⟩ := rb
        rw [hv, hb] at h
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hv1, hv2, hv3⟩ := annotE_spec hfm v v' mv hv
        obtain ⟨hb1, hb2, hb3⟩ := annotE_spec hfm b b' mb hb
        have hb1' : ∀ j, b'.uses (j + 1) → (mb >>> 1).testBit j = true := fun j hj => by
          rw [Nat.testBit_shiftRight, Nat.add_comm]; exact hb2 _ hj
        refine ⟨by simp [LExpr.erase, hv1, hb1], fun j hj => ?_, .letE hv3 hb3
          (fun j hj => live_disj hv2 hj) (fun j hj => ?_)⟩
        · rcases hj with hj | hj
          · exact or_testBit_left (hv2 j hj)
          · exact or_testBit_right (hb1' j hj)
        · intro hu
          have := (mdiff_spec hj).2
          rw [hb1' j hu] at this; cases this
  | .global g, e', m, h => by
    simp only [annotE, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨rfl, fun j hj => hj.elim, .global⟩
  | .con t k args, e', m, h => by
    simp only [annotE] at h
    cases hA : annotArgs tbl fm args with
    | none => rw [hA] at h; simp at h
    | some rA =>
      obtain ⟨as, ma⟩ := rA
      rw [hA] at h
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      obtain ⟨h1, h2, h3⟩ := annotArgs_spec hfm args as ma hA
      exact ⟨by simp [LExpr.erase, h1], h2, .con h3⟩
  | .case s alts, e', m, h => by
    simp only [annotE] at h
    cases hs : annotE tbl fm s with
    | none => rw [hs] at h; simp at h
    | some rs =>
      obtain ⟨s', ms⟩ := rs
      cases hA : annotAlts tbl fm alts.length 0 alts with
      | none => rw [hs, hA] at h; simp at h
      | some l =>
        rw [hs, hA] at h
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨hs1, hs2, hs3⟩ := annotE_spec hfm s s' ms hs
        obtain ⟨hA1, hA2, hA3⟩ := annotAlts_spec hfm alts _ _ l hA (altsMask l) (fun j hj => hj)
        refine ⟨by simp [LExpr.erase, hs1, hA1], fun j hj => ?_, .case hs3 hA3
          (fun j hj => live_disj hs2 hj) (fun j hj hu => ?_)⟩
        · rcases hj with hj | hj
          · exact or_testBit_left (hs2 j hj)
          · exact or_testBit_right (hA2 j hj)
        · have := (mdiff_spec hj).2
          rw [hA2 j hu] at this; cases this
  | .prim p args, e', m, h => by
    simp only [annotE] at h
    cases hA : annotArgs tbl fm args with
    | none => rw [hA] at h; simp at h
    | some rA =>
      obtain ⟨as, ma⟩ := rA
      rw [hA] at h
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      obtain ⟨h1, h2, h3⟩ := annotArgs_spec hfm args as ma hA
      exact ⟨by simp [LExpr.erase, h1], h2, .prim h3⟩
  | .ite c t e, e', m, h => by
    simp only [annotE] at h
    cases hc : annotE tbl fm c with
    | none => rw [hc] at h; simp at h
    | some rc =>
      obtain ⟨c', mc⟩ := rc
      cases ht : annotE tbl fm t with
      | none => rw [hc, ht] at h; simp at h
      | some rt =>
        obtain ⟨t', mt⟩ := rt
        cases he : annotE tbl fm e with
        | none => rw [hc, ht, he] at h; simp at h
        | some re =>
          obtain ⟨e'', me⟩ := re
          rw [hc, ht, he] at h
          simp only [Option.some.injEq, Prod.mk.injEq] at h
          obtain ⟨rfl, rfl⟩ := h
          obtain ⟨hc1, hc2, hc3⟩ := annotE_spec hfm c c' mc hc
          obtain ⟨ht1, ht2, ht3⟩ := annotE_spec hfm t t' mt ht
          obtain ⟨he1, he2, he3⟩ := annotE_spec hfm e e'' me he
          refine ⟨by simp [LExpr.erase, hc1, ht1, he1], fun j hj => ?_, .ite hc3 ht3 he3
            (fun j hj => live_disj hc2 hj) (fun j hj hu => ?_) (fun j hj => live_disj ht2 hj)
            (fun j hj => live_disj he2 hj)⟩
          · rcases hj with hj | hj | hj
            · exact or_testBit_left (hc2 j hj)
            · exact or_testBit_right (or_testBit_left (ht2 j hj))
            · exact or_testBit_right (or_testBit_right (he2 j hj))
          · have := (mdiff_spec hj).2
            rcases hu with hu | hu
            · rw [or_testBit_left (ht2 j hu)] at this; cases this
            · rw [or_testBit_right (he2 j hu)] at this; cases this
  | .perform op a, e', m, h => by
    simp only [annotE] at h
    cases ha : annotE tbl fm a with
    | none => rw [ha] at h; simp at h
    | some ra =>
      obtain ⟨a', ma⟩ := ra
      rw [ha] at h
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      obtain ⟨h1, h2, h3⟩ := annotE_spec hfm a a' ma ha
      exact ⟨by simp [LExpr.erase, h1], h2, .perform h3⟩
  | .fail msg, e', m, h => by
    simp only [annotE, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨rfl, fun j hj => hj.elim, .fail⟩
theorem annotArgs_spec {tbl : List (List Nat)} {fm : Array Nat} {lp : LProgram}
    (hfm : ∀ (g m : Nat), fm[g]? = some m → ∀ lf : LFun, lp.funs[g]? = some lf →
      ∀ j, lf.body.uses j → m.testBit j = true) :
    ∀ (es : List IRExpr) (as : LArgs) (m : Nat), annotArgs tbl fm es = some (as, m) →
      as.erase = es ∧ (∀ j, as.uses j → m.testBit j = true) ∧ LWfA lp as
  | [], as, m, h => by
    simp only [annotArgs, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨rfl, fun j hj => hj.elim, .nil⟩
  | e :: es, as, m, h => by
    simp only [annotArgs] at h
    cases he : annotE tbl fm e with
    | none => rw [he] at h; simp at h
    | some re =>
      obtain ⟨e', me⟩ := re
      cases hr : annotArgs tbl fm es with
      | none => rw [he, hr] at h; simp at h
      | some rr =>
        obtain ⟨es', mr⟩ := rr
        rw [he, hr] at h
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        obtain ⟨h1, h2, h3⟩ := annotE_spec hfm e e' me he
        obtain ⟨g1, g2, g3⟩ := annotArgs_spec hfm es es' mr hr
        refine ⟨by simp [LArgs.erase, h1, g1], fun j hj => ?_, .cons h3
          (fun j hj => live_disj h2 hj) (fun j hj => live_disj g2 hj) g3⟩
        rcases hj with hj | hj
        · exact or_testBit_left (h2 j hj)
        · exact or_testBit_right (g2 j hj)
theorem annotAlts_spec {tbl : List (List Nat)} {fm : Array Nat} {lp : LProgram}
    (hfm : ∀ (g m : Nat), fm[g]? = some m → ∀ lf : LFun, lp.funs[g]? = some lf →
      ∀ j, lf.body.uses j → m.testBit j = true) :
    ∀ (es : List IRExpr) (n i : Nat) (l : List (LExpr × Nat × Nat)), annotAlts tbl fm n i es = some l →
      ∀ all, (∀ j, (altsMask l).testBit j = true → all.testBit j = true) →
      (mkAlts all l).erase = es ∧ (∀ j, (mkAlts all l).uses j → all.testBit j = true) ∧
        LWfAl lp (mkAlts all l)
  | [], n, i, l, h, all, hall => by
    simp only [annotAlts, Option.some.injEq] at h
    subst h
    exact ⟨rfl, fun j hj => hj.elim, .nil⟩
  | e :: es, n, i, l, h, all, hall => by
    simp only [annotAlts] at h
    cases he : annotE tbl fm e with
    | none => rw [he] at h; simp at h
    | some re =>
      obtain ⟨e', me⟩ := re
      cases hr : annotAlts tbl fm n (i + 1) es with
      | none => rw [he, hr] at h; simp at h
      | some es' =>
        rw [he, hr] at h
        simp only [Option.some.injEq] at h
        subst h
        obtain ⟨h1, h2, h3⟩ := annotE_spec hfm e e' me he
        have hw : ∀ j, (shiftWin me (arityMask tbl n i)).testBit j = true → all.testBit j = true :=
          fun j hj => hall j (or_testBit_left hj)
        have hrest : ∀ j, (altsMask es').testBit j = true → all.testBit j = true :=
          fun j hj => hall j (or_testBit_right hj)
        obtain ⟨g1, g2, g3⟩ := annotAlts_spec hfm es n (i + 1) es' hr all hrest
        refine ⟨by simp [mkAlts, LAlts.erase, h1, g1], fun j hj => ?_, .cons h3 (fun j hj hn => ?_) g3⟩
        · rcases hj with ⟨k, hk, hu⟩ | hj
          · exact hw j (shiftWin_mem k j me _ hk (h2 _ hu))
          · exact g2 j hj
        · obtain ⟨k, hk, hu⟩ := hn
          have := (mdiff_spec hj).2
          rw [shiftWin_mem k j me _ hk (h2 _ hu)] at this
          cases this
end


/-- The bit sets `fm` of the functions annotated so far describe `funs`. -/
def LFmOk (fm : Array Nat) (funs : List LFun) : Prop :=
  ∀ (g m : Nat), fm[g]? = some m → ∃ lf : LFun, funs[g]? = some lf ∧ ∀ j, lf.body.uses j → m.testBit j = true

/-- A dummy program, for facts that do not depend on the function table. -/
def LProgram.empty : LProgram := ⟨#[], #[], .fail ""⟩

theorem annotE_uses {tbl : List (List Nat)} {fm : Array Nat} {e : IRExpr} {e' : LExpr} {m : Nat}
    (h : annotE tbl fm e = some (e', m)) : ∀ j, e'.uses j → m.testBit j = true :=
  (annotE_spec (lp := LProgram.empty) (fun _ _ _ lf hlf => by simp [LProgram.empty] at hlf) e e' m h).2.1

theorem annotFuns_spec {tbl : List (List Nat)} : ∀ (fs : List IRFun) (acc : List LFun) (fm : Array Nat)
    (lfs : List LFun) (fm' : Array Nat), annotFuns tbl fs acc fm = some (lfs, fm') →
    fm.size = acc.length → LFmOk fm acc.reverse →
    lfs.length = acc.length + fs.length ∧ (∃ suf, lfs = acc.reverse ++ suf) ∧ fm'.size = lfs.length ∧
    LFmOk fm' lfs ∧
    (∀ (lp : LProgram), lp.funs.toList = lfs → ∀ (k : Nat) (f : IRFun) (lf : LFun), fs[k]? = some f →
      lfs[acc.length + k]? = some lf →
      lf.body.erase = f.body ∧ LWf lp lf.body ∧ (lf.selfLive = false → ¬ lf.body.uses 1))
  | [], acc, fm, lfs, fm', h, hsz, hinv => by
    simp only [annotFuns, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨by simp, ⟨[], by simp⟩, by simp [hsz], hinv, fun _ _ k f lf hk _ => by simp at hk⟩
  | f :: fs, acc, fm, lfs, fm', h, hsz, hinv => by
    simp only [annotFuns] at h
    cases hb : annotE tbl fm f.body with
    | none => rw [hb] at h; simp at h
    | some r =>
      obtain ⟨b, m⟩ := r
      rw [hb] at h
      simp only at h
      have hbm := annotE_uses hb
      have hsz' : (fm.push m).size = (({ body := b, selfLive := m.testBit 1 } : LFun) :: acc).length := by
        simp [hsz]
      have hinv' : LFmOk (fm.push m) (({ body := b, selfLive := m.testBit 1 } : LFun) :: acc).reverse := by
        intro g m' hg
        rw [Array.getElem?_push] at hg
        by_cases hgs : g = fm.size
        · simp only [hgs, ite_true, Option.some.injEq] at hg
          subst hg
          refine ⟨{ body := b, selfLive := m.testBit 1 }, ?_, hbm⟩
          rw [List.reverse_cons, hgs, hsz, List.getElem?_append_right (by simp)]
          simp
        · simp only [hgs, ite_false] at hg
          obtain ⟨lf, hlf, hu⟩ := hinv g m' hg
          refine ⟨lf, ?_, hu⟩
          rw [List.reverse_cons, List.getElem?_append_left (by
            exact getElem?_some_lt hlf)]
          exact hlf
      obtain ⟨c1, ⟨suf, c2⟩, c3, c4, c5⟩ := annotFuns_spec fs _ _ lfs fm' h hsz' hinv'
      refine ⟨by simp at c1 ⊢; omega, ⟨{ body := b, selfLive := m.testBit 1 } :: suf, ?_⟩, c3, c4, ?_⟩
      · rw [c2]; simp
      · intro lp hlp k f' lf hk hlf
        cases k with
        | zero =>
          simp only [List.getElem?_cons_zero, Option.some.injEq] at hk
          subst hk
          have hx : lfs[acc.length]? = some { body := b, selfLive := m.testBit 1 } := by
            rw [c2, List.reverse_cons, List.append_assoc, List.getElem?_append_right (by simp)]
            simp
          rw [Nat.add_zero, hx] at hlf
          simp only [Option.some.injEq] at hlf
          subst hlf
          have hfm : ∀ (g m' : Nat), fm[g]? = some m' → ∀ lf' : LFun, lp.funs[g]? = some lf' →
              ∀ j, lf'.body.uses j → m'.testBit j = true := by
            intro g m' hg lf' hlf' j hj
            obtain ⟨lf0, hlf0, hu⟩ := hinv g m' hg
            have hlt : g < acc.reverse.length := getElem?_some_lt hlf0
            have : lfs[g]? = some lf0 := by
              rw [c2, List.reverse_cons, List.append_assoc,
                List.getElem?_append_left (by simpa using hlt)]
              exact hlf0
            rw [← hlp, Array.getElem?_toList, hlf'] at this
            simp only [Option.some.injEq] at this
            subst this
            exact hu j hj
          obtain ⟨d1, d2, d3⟩ := annotE_spec hfm f.body b m hb
          refine ⟨d1, d3, fun hs hu => ?_⟩
          have h1 := hbm 1 hu
          have hs' : m.testBit 1 = false := hs
          rw [hs'] at h1
          cases h1
        | succ k =>
          simp only [List.getElem?_cons_succ] at hk
          refine c5 lp hlp k f' lf hk ?_
          rw [show (({ body := b, selfLive := m.testBit 1 } : LFun) :: acc).length + k = acc.length + (k + 1) by
            simp; omega]
          exact hlf


theorem annotGlobals_spec {tbl : List (List Nat)} {fm : Array Nat} {lp : LProgram}
    (hfm : ∀ (g m : Nat), fm[g]? = some m → ∀ lf : LFun, lp.funs[g]? = some lf →
      ∀ j, lf.body.uses j → m.testBit j = true) :
    ∀ (gs : List IRGlobal) (bs : List LExpr), annotGlobals tbl fm gs = some bs →
      bs.length = gs.length ∧ ∀ (k : Nat) (g : IRGlobal) (b : LExpr), gs[k]? = some g → bs[k]? = some b →
        b.erase = g.body ∧ LWf lp b
  | [], bs, h => by
    simp only [annotGlobals, Option.some.injEq] at h
    subst h
    exact ⟨rfl, fun k g b hk _ => by simp at hk⟩
  | g :: gs, bs, h => by
    simp only [annotGlobals] at h
    cases hb : annotE tbl fm g.body with
    | none => rw [hb] at h; simp at h
    | some r =>
      obtain ⟨b, m⟩ := r
      cases hr : annotGlobals tbl fm gs with
      | none => rw [hb, hr] at h; simp at h
      | some bs' =>
        rw [hb, hr] at h
        simp only [Option.some.injEq] at h
        subst h
        obtain ⟨d1, _, d3⟩ := annotE_spec hfm g.body b m hb
        obtain ⟨c1, c2⟩ := annotGlobals_spec hfm gs bs' hr
        refine ⟨by simp [c1], fun k g' b' hk hb' => ?_⟩
        cases k with
        | zero =>
          simp only [List.getElem?_cons_zero, Option.some.injEq] at hk hb'
          subst hk; subst hb'; exact ⟨d1, d3⟩
        | succ k =>
          simp only [List.getElem?_cons_succ] at hk hb'
          exact c2 k g' b' hk hb'

/-- **The annotation is an annotation.**  `annotProgram` produces programs related to their source. -/
theorem annotProgram_rel {tbl : List (List Nat)} {prog : IRProgram} {lp : LProgram}
    (h : annotProgram tbl prog = some lp) : LRel prog lp := by
  unfold annotProgram at h
  cases hf : annotFuns tbl prog.funs [] #[] with
  | none => rw [hf] at h; simp at h
  | some r =>
    obtain ⟨lfs, fm⟩ := r
    rw [hf] at h
    simp only at h
    cases hg : annotGlobals tbl fm prog.globals with
    | none => rw [hg] at h; simp at h
    | some gs =>
      cases he : annotE tbl fm prog.entry with
      | none => rw [hg, he] at h; simp at h
      | some re =>
        obtain ⟨e, me⟩ := re
        rw [hg, he] at h
        simp only [Option.some.injEq] at h
        subst h
        obtain ⟨c1, _, c3, c4, c5⟩ := annotFuns_spec prog.funs [] #[] lfs fm hf (by simp)
          (by intro g m hg; simp at hg)
        have hfm : ∀ (g m : Nat), fm[g]? = some m →
            ∀ lf : LFun, (LProgram.mk lfs.toArray gs.toArray e).funs[g]? = some lf →
              ∀ j, lf.body.uses j → m.testBit j = true := by
          intro g m hg lf hlf j hj
          obtain ⟨lf0, h0, hu⟩ := c4 g m hg
          simp only [List.getElem?_toArray] at hlf
          rw [h0] at hlf
          cases hlf
          exact hu j hj
        obtain ⟨g1, g2⟩ := annotGlobals_spec hfm prog.globals gs hg
        obtain ⟨e1, e2, e3⟩ := annotE_spec hfm prog.entry e me he
        refine ⟨?_, ?_, ?_, ?_, e1, e3⟩
        · intro f hf'
          simp only [List.getElem?_toArray]
          apply List.getElem?_eq_none
          have := List.getElem?_eq_none_iff.mp hf'
          simp at c1; omega
        · intro f fn hfn
          have hlt : f < prog.funs.length := getElem?_some_lt hfn
          have hlt2 : f < lfs.length := by simp at c1; omega
          have hlf0 : lfs[f]? = some lfs[f] := List.getElem?_eq_getElem hlt2
          obtain ⟨d1, d2, d3⟩ := c5 (LProgram.mk lfs.toArray gs.toArray e) (by simp) f fn lfs[f] hfn
            (by simp)
          exact ⟨lfs[f], by simp, d1, d2, d3⟩
        · intro g hg'
          simp only [List.getElem?_toArray]
          apply List.getElem?_eq_none
          have := List.getElem?_eq_none_iff.mp hg'
          omega
        · intro g gl hgl
          have hlt : g < prog.globals.length := getElem?_some_lt hgl
          have hlt2 : g < gs.length := by omega
          have hb0 : gs[g]? = some gs[g] := List.getElem?_eq_getElem hlt2
          obtain ⟨d1, d2⟩ := g2 g gl gs[g] hgl hb0
          exact ⟨gs[g], by simp, d1, d2⟩

theorem start_cr {prog : IRProgram} {lp : LProgram} (hR : LRel prog lp) :
    LCR lp prog.start lp.start :=
  .eval hR.entry.1 hR.entry.2 ⟨rfl, fun j _ a b h => by simp at h⟩ .nil

/-- **The trimmed machine simulates the IR machine.**  On an annotated program, for every fuel,
the trimmed machine either bails out or reaches an outcome related to the IR machine's, in the same
number of steps. -/
theorem liveRun_sim {tbl : List (List Nat)} {prog : IRProgram} {lp : LProgram}
    (h : annotProgram tbl prog = some lp) (n : Nat) :
    (lrun lp n lp.start).1 = .bail ∨
      (LOutR lp (irRun prog n prog.start).1 (lrun lp n lp.start).1 ∧
        (irRun prog n prog.start).2 = (lrun lp n lp.start).2) :=
  lrun_sim (annotProgram_rel h) n (start_cr (annotProgram_rel h))

/-! ## The trimmed machine computes what `Noema.run` computes -/

/-- A literal result of the trimmed machine is the kernel machine's result, with the same number of
steps. -/
theorem liveRun_lit {s : Snapshot} {e : Expr} {prog : IRProgram} {lp : LProgram}
    (hl : lower s e = .ok prog) (ha : annotProgram (typeTable s) prog = some lp) {n : Nat} {l : Lit}
    {k : Nat} (h : liveRun lp n = (.value (.lit l), k)) :
    run s.toProgram n (Config.start e) = (.value (.lit l), k) := by
  have hsim := liveRun_sim ha n
  obtain ⟨hk1, hk2⟩ := lower_correct hl n
  unfold liveRun at h
  have h1 : (lrun lp n lp.start).1 = .value (.lit l) := by rw [h]
  have h2 : (lrun lp n lp.start).2 = k := by rw [h]
  rcases hsim with hb | ⟨hout, hst⟩
  · rw [h1] at hb; cases hb
  · rw [h1] at hout
    have hv : (run s.toProgram n (Config.start e)).1 = .value (.lit l) := by
      revert hk1
      generalize (run s.toProgram n (Config.start e)).1 = o2
      generalize (irRun prog n prog.start).1 = o at hout
      cases hout with
      | value hv =>
        cases hv
        intro hk1
        cases hk1 with
        | value hv2 => cases hv2; rfl
    exact Prod.ext hv (by rw [hk2, hst, h2])

/-- A failure of the trimmed machine is the kernel machine's failure, in the same number of steps. -/
theorem liveRun_failed {s : Snapshot} {e : Expr} {prog : IRProgram} {lp : LProgram}
    (hl : lower s e = .ok prog) (ha : annotProgram (typeTable s) prog = some lp) {n : Nat} {m : String}
    {k : Nat} (h : liveRun lp n = (.failed m, k)) :
    run s.toProgram n (Config.start e) = (.failed m, k) := by
  have hsim := liveRun_sim ha n
  obtain ⟨hk1, hk2⟩ := lower_correct hl n
  unfold liveRun at h
  have h1 : (lrun lp n lp.start).1 = .failed m := by rw [h]
  have h2 : (lrun lp n lp.start).2 = k := by rw [h]
  rcases hsim with hb | ⟨hout, hst⟩
  · rw [h1] at hb; cases hb
  · rw [h1] at hout
    have hv : (run s.toProgram n (Config.start e)).1 = .failed m := by
      revert hk1
      generalize (run s.toProgram n (Config.start e)).1 = o2
      generalize (irRun prog n prog.start).1 = o at hout
      cases hout with
      | failed =>
        intro hk1
        cases hk1 with
        | failed => rfl
    exact Prod.ext hv (by rw [hk2, hst, h2])

/-- The trimmed machine is stuck only where the kernel machine is, in the same number of steps. -/
theorem liveRun_stuck {s : Snapshot} {e : Expr} {prog : IRProgram} {lp : LProgram}
    (hl : lower s e = .ok prog) (ha : annotProgram (typeTable s) prog = some lp) {n : Nat} {w : String}
    {k : Nat} (h : liveRun lp n = (.stuck w, k)) :
    ∃ w', run s.toProgram n (Config.start e) = (.stuck w', k) := by
  have hsim := liveRun_sim ha n
  obtain ⟨hk1, hk2⟩ := lower_correct hl n
  unfold liveRun at h
  have h1 : (lrun lp n lp.start).1 = .stuck w := by rw [h]
  have h2 : (lrun lp n lp.start).2 = k := by rw [h]
  rcases hsim with hb | ⟨hout, hst⟩
  · rw [h1] at hb; cases hb
  · rw [h1] at hout
    have hv : ∃ w', (run s.toProgram n (Config.start e)).1 = .stuck w' := by
      revert hk1
      generalize (run s.toProgram n (Config.start e)).1 = o2
      generalize (irRun prog n prog.start).1 = o at hout
      cases hout with
      | stuck =>
        intro hk1
        cases hk1 with
        | stuck => exact ⟨_, rfl⟩
    obtain ⟨w', hw'⟩ := hv
    exact ⟨w', Prod.ext hw' (by rw [hk2, hst, h2])⟩


/-! ## `fastRun`: `Noema.run` on the trimmed machine -/

/-- `Noema.run s.toProgram fuel (Config.start e)` computed on the liveness-trimmed machine.  Literal
results and failures come from the trimmed machine; everything else (a closure, constructor, array or
effect request as the result, stuck states, fuel exhaustion, lowering failure, a `case` the arity sets
did not cover) is recomputed on the reference machine, so the result is always the reference
machine's own (`fastRun_eq`). -/
def fastRun (s : Snapshot) (fuel : Nat) (e : Expr) : Outcome × Nat :=
  match liveProgram s e with
  | none => run s.toProgram fuel (Config.start e)
  | some lp =>
    match liveRun lp fuel with
    | (.value (.lit l), k) => (.value (.lit l), k)
    | (.failed m, k) => (.failed m, k)
    | _ => run s.toProgram fuel (Config.start e)

/-- **`fastRun` is `Noema.run`.**  Same outcome, same step count, for every snapshot, entry and fuel. -/
theorem fastRun_eq (s : Snapshot) (fuel : Nat) (e : Expr) :
    fastRun s fuel e = run s.toProgram fuel (Config.start e) := by
  unfold fastRun
  cases hp : liveProgram s e with
  | none => rfl
  | some lp =>
    simp only
    unfold liveProgram at hp
    cases hl : lower s e with
    | error d => rw [hl] at hp; simp at hp
    | ok prog =>
      rw [hl] at hp
      simp only at hp
      cases hr : liveRun lp fuel with
      | mk o k =>
        cases o with
        | value v =>
          cases v with
          | lit l => exact (liveRun_lit hl hp hr).symm
          | _ => rfl
        | failed m => exact (liveRun_failed hl hp hr).symm
        | _ => rfl

end Noema.Compile

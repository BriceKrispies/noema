import Noema.Compile.IRLower
import Noema.Core.Safety
/-!
# Correctness of lowering: lock-step simulation of the kernel machine by the IR machine

`CfgRel prog c c'` relates a kernel configuration to an IR configuration: environments
are related pointwise by `ValRel`, expressions by `LowE`, continuation stacks frame by
frame.  `irStep_sim` shows that one kernel step and one IR step always produce related
results (next configurations, final values, effect requests, failures, or both stuck),
so `irRun_sim` relates the outcomes of the two machines *for every fuel*, with equal
step counts.  Because the relation holds in both directions, this is at once the
forward simulation (every kernel observation has a related IR observation) and the
backward one (the IR machine produces no observation the kernel does not).
-/
namespace Noema.Compile

open Noema

/-- Value correspondence.  Literals and constructor values correspond exactly (same
type name, tag and related fields); a kernel closure `clo env body` corresponds to an IR
closure record `clo f env'` whose code `funs[f]` is a lowering of `body` and whose
captured environment is related to `env`. -/
inductive ValRel (prog : IRProgram) : Value → IRValue → Prop
  | lit : ValRel prog (.lit l) (.lit l)
  | clo : Forall2 (ValRel prog) env env' → prog.funs[f]? = some fn → LowE prog b fn.body →
      ValRel prog (.clo env b) (.clo f env')
  | con : Forall2 (ValRel prog) vs ws → ValRel prog (.con t k vs) (.con t k ws)
  | arr : Forall2 (ValRel prog) xs.toList ys.toList → ValRel prog (.arr xs) (.arr ys)

abbrev EnvRel (prog : IRProgram) := Forall2 (ValRel prog)

inductive FrameRel (prog : IRProgram) : Frame → IRFrame → Prop
  | appArg : EnvRel prog env env' → LowE prog a a' → FrameRel prog (.appArg env a) (.appArg env' a')
  | appFun : ValRel prog f f' → FrameRel prog (.appFun f) (.appFun f')
  | letBody : EnvRel prog env env' → LowE prog b b' → FrameRel prog (.letBody env b) (.letBody env' b')
  | conArgs : EnvRel prog done done' → EnvRel prog env env' → LowEs prog rest rest' →
      FrameRel prog (.conArgs t k done env rest) (.conArgs t k done' env' rest')
  | caseAlts : EnvRel prog env env' → LowEs prog alts alts' →
      FrameRel prog (.caseAlts env alts) (.caseAlts env' alts')
  | primArgs : EnvRel prog done done' → EnvRel prog env env' → LowEs prog rest rest' →
      FrameRel prog (.primArgs p done env rest) (.primArgs p.erase done' env' rest')
  | iteBranch : EnvRel prog env env' → LowE prog t t' → LowE prog e e' →
      FrameRel prog (.iteBranch env t e) (.iteBranch env' t' e')
  | performArg : FrameRel prog (.performArg op) (.performArg op)

abbrev StackRel (prog : IRProgram) := Forall2 (FrameRel prog)

inductive CfgRel (prog : IRProgram) : Config → IRConfig → Prop
  | eval : EnvRel prog env env' → LowE prog e e' → StackRel prog k k' →
      CfgRel prog (.eval e env k) (.eval e' env' k')
  | ret : ValRel prog v w → StackRel prog k k' → CfgRel prog (.ret v k) (.ret w k')

/-- Related step results. -/
inductive StepRel (prog : IRProgram) : Step → IRStep → Prop
  | next : CfgRel prog c c' → StepRel prog (.next c) (.next c')
  | done : ValRel prog v w → StepRel prog (.done v) (.done w)
  | request : ValRel prog v w → StackRel prog k k' → StepRel prog (.request op v k) (.request op w k')
  | failed : StepRel prog (.failed m) (.failed m)
  | stuck : StepRel prog (.stuck why) (.stuck why')

/-- Related outcomes: same kind, same effect operation, same failure message, related
values, continuations and (on exhaustion) configurations. -/
inductive OutRel (prog : IRProgram) : Outcome → IROutcome → Prop
  | value : ValRel prog v w → OutRel prog (.value v) (.value w)
  | request : ValRel prog v w → StackRel prog k k' → OutRel prog (.request op v k) (.request op w k')
  | failed : OutRel prog (.failed m) (.failed m)
  | stuck : OutRel prog (.stuck why) (.stuck why')
  | exhausted : CfgRel prog c c' → OutRel prog (.exhausted c) (.exhausted c')

/-! ## Auxiliary facts -/

theorem forall2_getElem?_rel {R : α → β → Prop} : ∀ {l : List α} {l' : List β} {i : Nat}, Forall2 R l l' →
    (l[i]? = none ∧ l'[i]? = none) ∨ ∃ a b, l[i]? = some a ∧ l'[i]? = some b ∧ R a b
  | _, _, _, .nil => by simp
  | _, _, 0, .cons h _ => by simp; exact h
  | _, _, i + 1, .cons _ hs => by simpa using forall2_getElem?_rel (i := i) hs

theorem mapM_asLit_rel : ∀ {vs : List Value} {ws : List IRValue}, EnvRel prog vs ws →
    vs.mapM Value.asLit = ws.mapM IRValue.asLit
  | _, _, .nil => rfl
  | _, _, .cons h hs => by
    have ih := mapM_asLit_rel hs
    cases h <;> simp [List.mapM_cons, Value.asLit, IRValue.asLit, ih]

/-- `ValRel` respects literals and arrays, so the array primitives preserve it. -/
theorem valOps_rel : ValOps.Rel Value.ops IRValue.ops (ValRel prog) where
  lit _ := .lit
  asLit h := by cases h <;> rfl
  asArr h := by cases h <;> first | exact .none | exact .some (by assumption)
  arr h := .arr h

theorem primFinish_rel {vs : List Value} {ws : List IRValue} (hv : EnvRel prog vs ws)
    (hk : StackRel prog k k') : StepRel prog (primFinish p vs k) (irPrimFinish p.erase ws k') := by
  unfold primFinish irPrimFinish
  rw [Prim.arrOp?_erase]
  cases hop : p.arrOp? with
  | some op =>
    simp only
    have h := arrStep_rel valOps_rel op hv
    revert h
    generalize arrStep Value.ops op vs = a
    generalize arrStep IRValue.ops op ws = b
    intro h
    cases h with
    | ret h => exact .next (.ret h hk)
    | fail => exact .failed
    | stuck => exact .stuck
    | call1 hf hx hd =>
      simp only [ArrAct.toStep, irArrToStep, Prim.arrK_erase]
      exact .next (.ret hx (.cons (.appFun hf) (.cons (.primArgs hd .nil .nil) hk)))
    | call2 hf ha hb hd =>
      simp only [ArrAct.toStep, irArrToStep, Prim.arrK_erase]
      exact .next (.ret ha (.cons (.appFun hf) (.cons (.appArg (.cons hb .nil) .var)
        (.cons (.primArgs hd .nil .nil) hk))))
  | none =>
    simp only
    rw [Prim.erase_of_arrOp?_none hop, mapM_asLit_rel hv]
    cases ws.mapM IRValue.asLit with
    | none => exact .stuck
    | some ls =>
      dsimp only
      cases p.eval ls with
      | ok l => exact .next (.ret .lit hk)
      | error m => exact .failed

/-! ## The step simulation -/

/-- **One-step simulation.**  Related configurations step to related results. -/
theorem irStep_sim {P : Program} {prog : IRProgram} (hR : ProgRel P prog) :
    CfgRel prog c c' → StepRel prog (step P c) (irStep prog c')
  | .eval henv he hk => by
    cases he with
    | var =>
      rename_i i
      rcases forall2_getElem?_rel (i := i) henv with ⟨h1, h2⟩ | ⟨v, w, h1, h2, hvw⟩
      · simp only [step, irStep, h1, h2]; exact .stuck
      · simp only [step, irStep, h1, h2]; exact .next (.ret hvw hk)
    | lit => exact .next (.ret .lit hk)
    | fn hf hb => exact .next (.ret (.clo henv hf hb) hk)
    | app hf ha => exact .next (.eval henv hf (.cons (.appArg henv ha) hk))
    | letE hv hb => exact .next (.eval henv hv (.cons (.letBody henv hb) hk))
    | ref hg hn =>
      obtain ⟨dd, hdd, hl⟩ := hR _ _ hg
      subst hn
      simp only [step, irStep, hdd, hg]
      exact .next (.eval .nil (hl.substTy _) hk)
    | con ha =>
      cases ha with
      | nil => exact .next (.ret (.con .nil) hk)
      | cons h hs => exact .next (.eval henv h (.cons (.conArgs .nil henv hs) hk))
    | case hs ha => exact .next (.eval henv hs (.cons (.caseAlts henv ha) hk))
    | prim ha =>
      cases ha with
      | nil => exact primFinish_rel .nil hk
      | cons h hs => exact .next (.eval henv h (.cons (.primArgs .nil henv hs) hk))
    | ite hc ht he => exact .next (.eval henv hc (.cons (.iteBranch henv ht he) hk))
    | perform ha => exact .next (.eval henv ha (.cons .performArg hk))
    | fail => exact .failed
  | .ret hv hk => by
    cases hk with
    | nil => exact .done hv
    | cons hf hk =>
      cases hf with
      | appArg henv ha => exact .next (.eval henv ha (.cons (.appFun hv) hk))
      | appFun hf =>
        cases hf with
        | lit => exact .stuck
        | con _ => exact .stuck
        | arr _ => exact .stuck
        | clo hcenv hfn hb =>
          simp only [step, irStep, hfn]
          exact .next (.eval (.cons hv (.cons (.clo hcenv hfn hb) hcenv)) hb hk)
      | letBody henv hb => exact .next (.eval (.cons hv henv) hb hk)
      | conArgs hdone henv hrest =>
        cases hrest with
        | nil => exact .next (.ret (.con (forall2_reverse (.cons hv hdone))) hk)
        | cons h hs => exact .next (.eval henv h (.cons (.conArgs (.cons hv hdone) henv hs) hk))
      | caseAlts henv ha =>
        cases hv with
        | lit => exact .stuck
        | clo _ _ _ => exact .stuck
        | arr _ => exact .stuck
        | @con vs ws t c hvs =>
          rcases ha.getElem? (i := c) with ⟨h1, h2⟩ | ⟨alt, alt', h1, h2, hl⟩
          · simp only [step, irStep, h1, h2]; exact .stuck
          · simp only [step, irStep, h1, h2]
            exact .next (.eval (forall2_append (forall2_reverse hvs) henv) hl hk)
      | primArgs hdone henv hrest =>
        cases hrest with
        | nil => exact primFinish_rel (forall2_reverse (.cons hv hdone)) hk
        | cons h hs => exact .next (.eval henv h (.cons (.primArgs (.cons hv hdone) henv hs) hk))
      | iteBranch henv ht he =>
        cases hv with
        | lit =>
          rename_i l
          cases l with
          | bool b =>
            cases b
            · exact .next (.eval henv he hk)
            · exact .next (.eval henv ht hk)
          | _ => exact .stuck
        | clo _ _ _ => exact .stuck
        | con _ => exact .stuck
        | arr _ => exact .stuck
      | performArg => exact .request hv hk

/-- **Fuel-bounded simulation.**  For every fuel, related configurations run to related
outcomes in the same number of steps. -/
theorem irRun_sim {P : Program} {prog : IRProgram} (hR : ProgRel P prog) : ∀ (n : Nat) {c : Config}
    {c' : IRConfig}, CfgRel prog c c' →
    OutRel prog (run P n c).1 (irRun prog n c').1 ∧ (run P n c).2 = (irRun prog n c').2
  | 0, _, _, h => ⟨.exhausted h, rfl⟩
  | n + 1, c, c', h => by
    have hs := irStep_sim hR h
    simp only [run, irRun]
    generalize step P c = s at hs ⊢
    generalize irStep prog c' = s' at hs ⊢
    cases hs with
    | next hc =>
      dsimp only
      obtain ⟨h1, h2⟩ := irRun_sim hR n hc
      exact ⟨h1, by omega⟩
    | done hv => exact ⟨.value hv, rfl⟩
    | request hv hk => exact ⟨.request hv hk, rfl⟩
    | failed => exact ⟨.failed, rfl⟩
    | stuck => exact ⟨.stuck, rfl⟩

/-- Resuming related suspended machines with related responses gives related
configurations, so the simulation continues across effect requests. -/
theorem irResume_sim (hk : StackRel prog k k') (hr : ValRel prog r r') :
    CfgRel prog (resume k r) (irResume k' r') := .ret hr hk

theorem start_sim (h : LowE prog e e') : CfgRel prog (Config.start e) (IRConfig.start e') :=
  .eval .nil h .nil

/-! ## Correctness of `lower` -/

/-- **Lowering correctness.**  If `lower s e = .ok prog` then for every fuel the kernel
machine on `e` and the IR machine on `prog` produce related outcomes (value ↔ value with
`ValRel`, request ↔ request with the same operation, related argument and related
continuation, failed m ↔ failed m, stuck ↔ stuck, exhausted ↔ exhausted with related
configurations) in exactly the same number of steps. -/
theorem lower_correct {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog) (n : Nat) :
    OutRel prog (run s.toProgram n (Config.start e)).1 (irRun prog n prog.start).1 ∧
      (run s.toProgram n (Config.start e)).2 = (irRun prog n prog.start).2 := by
  obtain ⟨hR, he, _, _⟩ := lower_sound h
  exact irRun_sim hR n (start_sim he)

/-- Forward direction, value case. -/
theorem lower_value_forward {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog)
    {n : Nat} {v : Value} (hv : (run s.toProgram n (Config.start e)).1 = .value v) :
    ∃ w, (irRun prog n prog.start).1 = .value w ∧ ValRel prog v w := by
  have := (lower_correct h n).1
  rw [hv] at this
  generalize (irRun prog n prog.start).1 = o at this
  cases this with
  | value hw => exact ⟨_, rfl, hw⟩

/-- Backward direction, value case: every IR value is the image of a kernel value. -/
theorem lower_value_backward {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog)
    {n : Nat} {w : IRValue} (hw : (irRun prog n prog.start).1 = .value w) :
    ∃ v, (run s.toProgram n (Config.start e)).1 = .value v ∧ ValRel prog v w := by
  have := (lower_correct h n).1
  rw [hw] at this
  generalize (run s.toProgram n (Config.start e)).1 = o at this
  cases this with
  | value hv => exact ⟨_, rfl, hv⟩

/-- Forward direction, request case. -/
theorem lower_request_forward {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog)
    {n : Nat} {op : EffId} {v : Value} {k : List Frame}
    (hv : (run s.toProgram n (Config.start e)).1 = .request op v k) :
    ∃ w k', (irRun prog n prog.start).1 = .request op w k' ∧ ValRel prog v w ∧ StackRel prog k k' := by
  have := (lower_correct h n).1
  rw [hv] at this
  generalize (irRun prog n prog.start).1 = o at this
  cases this with
  | request hw hk => exact ⟨_, _, rfl, hw, hk⟩

/-- Backward direction, request case. -/
theorem lower_request_backward {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog)
    {n : Nat} {op : EffId} {w : IRValue} {k' : List IRFrame}
    (hw : (irRun prog n prog.start).1 = .request op w k') :
    ∃ v k, (run s.toProgram n (Config.start e)).1 = .request op v k ∧ ValRel prog v w ∧ StackRel prog k k' := by
  have := (lower_correct h n).1
  rw [hw] at this
  generalize (run s.toProgram n (Config.start e)).1 = o at this
  cases this with
  | request hv hk => exact ⟨_, _, rfl, hv, hk⟩

/-- Failures correspond exactly, in both directions. -/
theorem lower_failed_iff {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog)
    (n : Nat) (m : String) :
    (run s.toProgram n (Config.start e)).1 = .failed m ↔ (irRun prog n prog.start).1 = .failed m := by
  have := (lower_correct h n).1
  generalize (run s.toProgram n (Config.start e)).1 = o at this
  generalize (irRun prog n prog.start).1 = o' at this
  cases this <;> simp

/-- Continuing after an effect request: resuming related continuations with related
responses runs to related outcomes for every fuel. -/
theorem lower_resume_sim {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog)
    {k : List Frame} {k' : List IRFrame} {r : Value} {r' : IRValue}
    (hk : StackRel prog k k') (hr : ValRel prog r r') (n : Nat) :
    OutRel prog (run s.toProgram n (resume k r)).1 (irRun prog n (irResume k' r')).1 ∧
      (run s.toProgram n (resume k r)).2 = (irRun prog n (irResume k' r')).2 :=
  irRun_sim (lower_sound h).1 n (irResume_sim hk hr)

/-! ## The IR machine is never stuck on programs lowered from well-typed ones -/

/-- From any IR configuration related to a well-typed kernel configuration, the IR machine
never gets stuck, under any fuel. -/
theorem irRun_not_stuck {P : Program} {prog : IRProgram} {E : List EffId} {R : Ty} (hP : P.WellTyped)
    (hR : ProgRel P prog) {c : Config} {c' : IRConfig} (hc : CfgRel prog c c') (ht : ConfigTy P E c R)
    (n : Nat) (why : String) : (irRun prog n c').1 ≠ .stuck why := by
  intro hst
  have hrel := (irRun_sim hR n hc).1
  have hok := run_safe hP n ht
  rw [hst] at hrel
  revert hok
  generalize (run P n c).1 = o at hrel
  cases hrel with
  | stuck => intro hok; exact hok

/-- **Never stuck.**  The IR program lowered from a well-typed snapshot and a well-typed
entry expression never gets stuck, under any fuel. -/
theorem lower_not_stuck {s : Snapshot} {e : Expr} {prog : IRProgram} {E : List EffId} {τ : Ty}
    (hP : s.toProgram.WellTyped) (he : HasType s.toProgram [] E e τ) (h : lower s e = .ok prog)
    (n : Nat) (why : String) : (irRun prog n prog.start).1 ≠ .stuck why :=
  irRun_not_stuck hP (lower_sound h).1 (start_sim (lower_sound h).2.1) (start_safe he) n why

/-! ## Well-formedness of IR programs -/

mutual
/-- Every closure code index and global index is in range. -/
def IRExpr.wf (prog : IRProgram) : IRExpr → Bool
  | .var _ | .lit _ | .fail _ => true
  | .mkClo f => decide (f < prog.funs.length)
  | .global g => decide (g < prog.globals.length)
  | .app f a => IRExpr.wf prog f && IRExpr.wf prog a
  | .letE v b => IRExpr.wf prog v && IRExpr.wf prog b
  | .con _ _ args => IRExpr.wfList prog args
  | .case s alts => IRExpr.wf prog s && IRExpr.wfList prog alts
  | .prim _ args => IRExpr.wfList prog args
  | .ite c t e => IRExpr.wf prog c && IRExpr.wf prog t && IRExpr.wf prog e
  | .perform _ a => IRExpr.wf prog a
def IRExpr.wfList (prog : IRProgram) : List IRExpr → Bool
  | [] => true
  | e :: es => IRExpr.wf prog e && IRExpr.wfList prog es
end

/-- A well-formed IR program: all code and global indices in range everywhere.  Every
function is unary (environment `arg :: self :: captured`), as every kernel function is,
so call arities match by construction. -/
def IRProgram.wf (prog : IRProgram) : Bool :=
  prog.entry.wf prog && prog.funs.all (fun fn => fn.body.wf prog) &&
    prog.globals.all (fun gl => gl.body.wf prog)

theorem getElem?_some_lt {l : List α} {i : Nat} {x : α} (h : l[i]? = some x) : i < l.length := by
  false_or_by_contra
  rw [List.getElem?_eq_none (by omega)] at h; cases h

mutual
theorem LowE.wf : LowE prog e e' → e'.wf prog = true
  | .var => rfl
  | .lit => rfl
  | .fail => rfl
  | .fn h _ => by simp [IRExpr.wf, getElem?_some_lt h]
  | .ref h _ => by simp [IRExpr.wf, getElem?_some_lt h]
  | .app hf ha => by simp [IRExpr.wf, hf.wf, ha.wf]
  | .letE hv hb => by simp [IRExpr.wf, hv.wf, hb.wf]
  | .con h => by simp [IRExpr.wf, h.wf]
  | .case hs ha => by simp [IRExpr.wf, hs.wf, ha.wf]
  | .prim h => by simp [IRExpr.wf, h.wf]
  | .ite hc ht he => by simp [IRExpr.wf, hc.wf, ht.wf, he.wf]
  | .perform h => by simp [IRExpr.wf, h.wf]
theorem LowEs.wf : LowEs prog es es' → IRExpr.wfList prog es' = true
  | .nil => rfl
  | .cons h hs => by simp [IRExpr.wfList, h.wf, hs.wf]
end

/-- **Lowered programs are well formed.** -/
theorem lower_wf {s : Snapshot} {e : Expr} {prog : IRProgram} (h : lower s e = .ok prog) :
    prog.wf = true := by
  obtain ⟨hR, he, _, ht⟩ := lower_sound h
  simp only [IRProgram.wf, Bool.and_eq_true, List.all_eq_true]
  refine ⟨⟨he.wf, fun fn hfn => ?_⟩, fun gl hgl => ?_⟩
  · obtain ⟨_, hl⟩ := ht fn hfn
    exact hl.wf
  · obtain ⟨i, hi⟩ := List.getElem?_of_mem hgl
    obtain ⟨_, _, hl⟩ := hR i gl hi
    exact hl.wf

end Noema.Compile

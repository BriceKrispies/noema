import Noema.Compile.IROptSim
import Noema.Core.Safety
/-!
# Constant folding of primitive applications

`IRExpr.cfold` replaces `prim p args` by the literal `l` when, after folding, every
argument is a literal and `Prim.eval p` *succeeds* with `l`.  A failing evaluation
(division by zero, checked overflow, ill-typed arguments) is left in place, so the
failure still happens at run time with the same message.

`IRProgram.cfold` folds every function body, global body and the entry.
`cfold_forward` / `cfold_backward` prove it preserves behaviour: same values, same
effect requests, same failures, stuck exactly when the original is.
-/
namespace Noema.Compile

open Noema

/-- The literals of a list of literal expressions. -/
def litsOf : List IRExpr → Option (List Lit)
  | [] => some []
  | .lit l :: es => (litsOf es).map (l :: ·)
  | _ :: _ => none

mutual
def IRExpr.cfold : IRExpr → IRExpr
  | .var i => .var i
  | .lit l => .lit l
  | .mkClo f => .mkClo f
  | .global g => .global g
  | .fail m => .fail m
  | .app f a => .app f.cfold a.cfold
  | .letE v b => .letE v.cfold b.cfold
  | .con t k args => .con t k (IRExpr.cfoldList args)
  | .case s alts => .case s.cfold (IRExpr.cfoldList alts)
  | .prim p args =>
    match litsOf (IRExpr.cfoldList args) with
    | some ls =>
      match p.eval ls with
      | .ok l => .lit l
      | .error _ => .prim p (IRExpr.cfoldList args)
    | none => .prim p (IRExpr.cfoldList args)
  | .ite c t e => .ite c.cfold t.cfold e.cfold
  | .perform op a => .perform op a.cfold
def IRExpr.cfoldList : List IRExpr → List IRExpr
  | [] => []
  | e :: es => e.cfold :: IRExpr.cfoldList es
end

def IRProgram.cfold (prog : IRProgram) : IRProgram where
  funs := prog.funs.map fun f => ⟨f.body.cfold⟩
  globals := prog.globals.map fun g => ⟨g.name, g.body.cfold⟩
  entry := prog.entry.cfold

/-! ## The folding relation -/

mutual
/-- `FoldsTo e l`: `e` is a tree of successful primitive applications over literals
whose value is `l`. -/
inductive FoldsTo : IRExpr → Lit → Prop
  | lit : FoldsTo (.lit l) l
  | prim : FoldsToL args ls → p.eval ls = .ok l → FoldsTo (.prim p args) l
inductive FoldsToL : List IRExpr → List Lit → Prop
  | nil : FoldsToL [] []
  | cons : FoldsTo e l → FoldsToL es ls → FoldsToL (e :: es) (l :: ls)
end

mutual
/-- `FR e e'`: `e'` is `e` with some successful constant subtrees replaced by their value. -/
inductive FR : IRExpr → IRExpr → Prop
  | var : FR (.var i) (.var i)
  | lit : FR (.lit l) (.lit l)
  | mkClo : FR (.mkClo f) (.mkClo f)
  | global : FR (.global g) (.global g)
  | fail : FR (.fail m) (.fail m)
  | app : FR f f' → FR a a' → FR (.app f a) (.app f' a')
  | letE : FR v v' → FR b b' → FR (.letE v b) (.letE v' b')
  | con : FRs args args' → FR (.con t k args) (.con t k args')
  | case : FR s s' → FRs alts alts' → FR (.case s alts) (.case s' alts')
  | prim : FRs args args' → FR (.prim p args) (.prim p args')
  | ite : FR c c' → FR t t' → FR e e' → FR (.ite c t e) (.ite c' t' e')
  | perform : FR a a' → FR (.perform op a) (.perform op a')
  | fold : FoldsTo e l → FR e (.lit l)
inductive FRs : List IRExpr → List IRExpr → Prop
  | nil : FRs [] []
  | cons : FR e e' → FRs es es' → FRs (e :: es) (e' :: es')
end

theorem FR.lit_inv : FR e (.lit l) → FoldsTo e l := by
  intro h
  generalize he : IRExpr.lit l = e' at h
  cases h with
  | lit => cases he; exact .lit
  | fold h => cases he; exact h
  | _ => cases he

theorem litsOf_eq : ∀ {es : List IRExpr} {ls : List Lit}, litsOf es = some ls → es = ls.map .lit
  | [], ls, h => by simp [litsOf] at h; subst h; rfl
  | .lit l :: es, ls, h => by
    simp only [litsOf] at h
    cases h1 : litsOf es with
    | none => rw [h1] at h; cases h
    | some ls' => rw [h1] at h; cases h; simp [litsOf_eq h1]
  | .var _ :: _, _, h | .mkClo _ :: _, _, h | .app _ _ :: _, _, h | .letE _ _ :: _, _, h
  | .global _ :: _, _, h | .con _ _ _ :: _, _, h | .case _ _ :: _, _, h | .prim _ _ :: _, _, h
  | .ite _ _ _ :: _, _, h | .perform _ _ :: _, _, h | .fail _ :: _, _, h => by simp [litsOf] at h

theorem FRs.foldsToL : ∀ {es : List IRExpr} {ls : List Lit}, FRs es (ls.map .lit) → FoldsToL es ls
  | [], [], _ => .nil
  | _ :: _, [], h => by cases h
  | [], _ :: _, h => by cases h
  | _ :: _, _ :: _, .cons h hs => .cons h.lit_inv (FRs.foldsToL hs)

mutual
theorem cfold_FR : (e : IRExpr) → FR e e.cfold
  | .var _ => .var
  | .lit _ => .lit
  | .mkClo _ => .mkClo
  | .global _ => .global
  | .fail _ => .fail
  | .app f a => .app (cfold_FR f) (cfold_FR a)
  | .letE v b => .letE (cfold_FR v) (cfold_FR b)
  | .con _ _ args => .con (cfoldList_FR args)
  | .case s alts => .case (cfold_FR s) (cfoldList_FR alts)
  | .prim p args => by
    have hargs := cfoldList_FR args
    simp only [IRExpr.cfold]
    split
    · next ls hls =>
      split
      · next l hl =>
        rw [litsOf_eq hls] at hargs
        exact .fold (.prim hargs.foldsToL hl)
      · exact .prim hargs
    · exact .prim hargs
  | .ite c t e => .ite (cfold_FR c) (cfold_FR t) (cfold_FR e)
  | .perform _ a => .perform (cfold_FR a)
theorem cfoldList_FR : (es : List IRExpr) → FRs es (IRExpr.cfoldList es)
  | [] => .nil
  | e :: es => .cons (cfold_FR e) (cfoldList_FR es)
end

theorem FRs.getElem? : ∀ {es es' : List IRExpr} {i : Nat}, FRs es es' →
    (es[i]? = none ∧ es'[i]? = none) ∨ ∃ e e', es[i]? = some e ∧ es'[i]? = some e' ∧ FR e e'
  | _, _, _, .nil => by simp
  | _, _, 0, .cons h _ => by simp; exact h
  | _, _, i + 1, .cons _ hs => by simpa using FRs.getElem? (i := i) hs

/-! ## Simulation -/

inductive FFrame : IRFrame → IRFrame → Prop
  | appArg : FR a a' → FFrame (.appArg env a) (.appArg env a')
  | appFun : FFrame (.appFun f) (.appFun f)
  | letBody : FR b b' → FFrame (.letBody env b) (.letBody env b')
  | conArgs : FRs rest rest' → FFrame (.conArgs t k done env rest) (.conArgs t k done env rest')
  | caseAlts : FRs alts alts' → FFrame (.caseAlts env alts) (.caseAlts env alts')
  | primArgs : FRs rest rest' → FFrame (.primArgs p done env rest) (.primArgs p done env rest')
  | iteBranch : FR t t' → FR e e' → FFrame (.iteBranch env t e) (.iteBranch env t' e')
  | performArg : FFrame (.performArg op) (.performArg op)

abbrev FStack := Forall2 FFrame

inductive FCfg : IRConfig → IRConfig → Prop
  | eval : FR e e' → FStack k k' → FCfg (.eval e env k) (.eval e' env k')
  | ret : FStack k k' → FCfg (.ret v k) (.ret v k')

/-- The optimised program's tables are the folded tables of the original. -/
structure FProg (prog prog' : IRProgram) : Prop where
  funs : ∀ i : Nat, (prog.funs[i]? = none ∧ prog'.funs[i]? = none) ∨
    ∃ (f f' : IRFun), prog.funs[i]? = some f ∧ prog'.funs[i]? = some f' ∧ FR f.body f'.body
  globals : ∀ i : Nat, (prog.globals[i]? = none ∧ prog'.globals[i]? = none) ∨
    ∃ (g g' : IRGlobal), prog.globals[i]? = some g ∧ prog'.globals[i]? = some g' ∧ FR g.body g'.body

theorem FProg.cfold (prog : IRProgram) : FProg prog prog.cfold where
  funs i := by
    simp only [IRProgram.cfold, List.getElem?_map]
    cases prog.funs[i]? with
    | none => exact .inl ⟨rfl, rfl⟩
    | some f => exact .inr ⟨f, _, rfl, rfl, cfold_FR f.body⟩
  globals i := by
    simp only [IRProgram.cfold, List.getElem?_map]
    cases prog.globals[i]? with
    | none => exact .inl ⟨rfl, rfl⟩
    | some g => exact .inr ⟨g, _, rfl, rfl, cfold_FR g.body⟩

/-! Silent evaluation of a constant tree, and of the remaining arguments of a primitive
application whose arguments are all constant trees. -/
mutual
theorem FoldsTo.steps (prog : IRProgram) : FoldsTo e l → ∀ env k,
    ∃ n, Steps prog (n + 1) (.eval e env k) (.ret (.lit l) k)
  | .lit, env, k => ⟨0, .single rfl⟩
  | .prim (args := args) (p := p) (ls := ls) hargs hl, env, k => by
    cases hargs with
    | nil => exact ⟨0, .single (by simp [irStep, irPrimFinish, List.mapM_nil, hl, Prim.arrOp?_of_eval_ok hl])⟩
    | @cons a la rest ls' ha hrest =>
      obtain ⟨n1, h1⟩ := ha.steps prog env (.primArgs p [] env rest :: k)
      obtain ⟨n2, h2⟩ := FoldsToL.steps prog hrest p env k (.lit la) [] [la] (by simp [IRValue.asLit])
        (by simpa using hl)
      exact ⟨1 + n1 + 1 + n2, ((Steps.single rfl).trans h1).trans h2⟩
theorem FoldsToL.steps (prog : IRProgram) : FoldsToL rest ls → ∀ p env k (v : IRValue) done lsd,
    (v :: done).reverse.mapM IRValue.asLit = some lsd → p.eval (lsd ++ ls) = .ok l →
    ∃ n, Steps prog (n + 1) (.ret v (.primArgs p done env rest :: k)) (.ret (.lit l) k)
  | .nil, p, env, k, v, done, lsd, hm, hl => by
    refine ⟨0, .single ?_⟩
    simp at hl
    simp only [irStep, irPrimFinish, hm, Prim.arrOp?_of_eval_ok hl]
    simp [hl]
  | @FoldsToL.cons a la rest' ls' ha hrest, p, env, k, v, done, lsd, hm, hl => by
    obtain ⟨n1, h1⟩ := ha.steps prog env (.primArgs p (v :: done) env rest' :: k)
    have hm' : (IRValue.lit la :: v :: done).reverse.mapM IRValue.asLit = some (lsd ++ [la]) := by
      rw [List.reverse_cons, List.mapM_append, hm]
      simp [IRValue.asLit]
    obtain ⟨n2, h2⟩ := FoldsToL.steps prog hrest p env k (.lit la) (v :: done) (lsd ++ [la]) hm'
      (by simpa using hl)
    exact ⟨1 + n1 + 1 + n2, ((Steps.single rfl).trans h1).trans h2⟩
end

/-- Lock-step helper: both machines step to related configurations in one step. -/
theorem lock {prog prog' : IRProgram} {c c' c2 c2' : IRConfig} (h1 : irStep prog c = .next c2)
    (h2 : irStep prog' c' = .next c2') (h : FCfg c2 c2') :
    ∃ n c1, Steps prog n c c1 ∧ (TermRel FStack (irStep prog c1) (irStep prog' c') ∨
      ∃ c2 c2', irStep prog c1 = .next c2 ∧ irStep prog' c' = .next c2' ∧ FCfg c2 c2') :=
  ⟨0, c, .refl, .inr ⟨c2, c2', h1, h2, h⟩⟩

theorem term {prog prog' : IRProgram} {c c' : IRConfig} (h : TermRel FStack (irStep prog c) (irStep prog' c')) :
    ∃ n c1, Steps prog n c c1 ∧ (TermRel FStack (irStep prog c1) (irStep prog' c') ∨
      ∃ c2 c2', irStep prog c1 = .next c2 ∧ irStep prog' c' = .next c2' ∧ FCfg c2 c2') :=
  ⟨0, c, .refl, .inl h⟩

theorem primFinish_sim {prog prog' : IRProgram} {c c' : IRConfig} (hk : FStack k k') (vs : List IRValue)
    (h1 : irStep prog c = irPrimFinish p vs k) (h2 : irStep prog' c' = irPrimFinish p vs k') :
    ∃ n c1, Steps prog n c c1 ∧ (TermRel FStack (irStep prog c1) (irStep prog' c') ∨
      ∃ c2 c2', irStep prog c1 = .next c2 ∧ irStep prog' c' = .next c2' ∧ FCfg c2 c2') := by
  refine ⟨0, c, .refl, ?_⟩
  rw [h1, h2]
  unfold irPrimFinish
  cases p.arrOp? with
  | some op =>
    simp only
    cases arrStep IRValue.ops op vs with
    | ret v => exact .inr ⟨_, _, rfl, rfl, .ret hk⟩
    | fail m => exact .inl .failed
    | stuck w => exact .inl .stuck
    | call1 f x d => exact .inr ⟨_, _, rfl, rfl, .ret (.cons .appFun (.cons (.primArgs .nil) hk))⟩
    | call2 f a b d =>
      exact .inr ⟨_, _, rfl, rfl, .ret (.cons .appFun (.cons (.appArg .var) (.cons (.primArgs .nil) hk)))⟩
  | none =>
    simp only
    cases vs.mapM IRValue.asLit with
    | none => exact .inl .stuck
    | some ls =>
      dsimp only
      cases p.eval ls with
      | ok l => exact .inr ⟨_, _, rfl, rfl, .ret hk⟩
      | error m => exact .inl .failed

/-- **Step simulation for constant folding.** -/
theorem cfold_plusSim {prog prog' : IRProgram} (hP : FProg prog prog') : PlusSim prog prog' FCfg FStack := by
  intro c c' h
  cases h with
  | eval he hk =>
    rename_i env
    cases he with
    | fold hf =>
      rename_i e l
      obtain ⟨n, hs⟩ := hf.steps prog env _
      obtain ⟨c1, hs1, hlast⟩ := hs.last
      exact ⟨n, c1, hs1, .inr ⟨_, _, hlast, rfl, .ret hk⟩⟩
    | var =>
      rename_i i
      cases hi : env[i]? with
      | none => exact term (by simp only [irStep, hi]; exact .stuck)
      | some v => exact lock (by simp only [irStep, hi]) (by simp only [irStep, hi]) (.ret (v := v) hk)
    | lit => exact lock rfl rfl (.ret hk)
    | mkClo => exact lock rfl rfl (.ret hk)
    | global =>
      rename_i g
      rcases hP.globals g with ⟨h1, h2⟩ | ⟨gl, gl', h1, h2, hr⟩
      · exact term (by simp only [irStep, h1, h2]; exact .stuck)
      · exact lock (by simp only [irStep, h1]) (by simp only [irStep, h2]) (.eval (env := []) hr hk)
    | fail => exact term .failed
    | app hf ha => exact lock rfl rfl (.eval hf (.cons (.appArg ha) hk))
    | letE hv hb => exact lock rfl rfl (.eval hv (.cons (.letBody hb) hk))
    | con ha =>
      cases ha with
      | nil => exact lock rfl rfl (.ret hk)
      | cons h hs => exact lock rfl rfl (.eval h (.cons (.conArgs hs) hk))
    | case hs ha => exact lock rfl rfl (.eval hs (.cons (.caseAlts ha) hk))
    | prim ha =>
      cases ha with
      | nil => exact primFinish_sim hk [] rfl rfl
      | cons h hs => exact lock rfl rfl (.eval h (.cons (.primArgs hs) hk))
    | ite hc ht he => exact lock rfl rfl (.eval hc (.cons (.iteBranch ht he) hk))
    | perform ha => exact lock rfl rfl (.eval ha (.cons .performArg hk))
  | ret hk =>
    rename_i v
    cases hk with
    | nil => exact term .done
    | cons hf hk =>
      cases hf with
      | appArg ha => exact lock rfl rfl (.eval ha (.cons .appFun hk))
      | appFun =>
        rename_i f
        cases f with
        | lit => exact term .stuck
        | con => exact term .stuck
        | arr => exact term .stuck
        | clo fi cenv =>
          rcases hP.funs fi with ⟨h1, h2⟩ | ⟨fn, fn', h1, h2, hr⟩
          · exact term (by simp only [irStep, h1, h2]; exact .stuck)
          · exact lock (by simp only [irStep, h1]) (by simp only [irStep, h2]) (.eval (env := v :: IRValue.clo fi cenv :: cenv) hr hk)
      | letBody hb => exact lock rfl rfl (.eval hb hk)
      | conArgs hrest =>
        cases hrest with
        | nil => exact lock rfl rfl (.ret hk)
        | cons h hs => exact lock rfl rfl (.eval h (.cons (.conArgs hs) hk))
      | caseAlts ha =>
        cases v with
        | lit => exact term .stuck
        | clo => exact term .stuck
        | arr => exact term .stuck
        | con t c vs =>
          rcases ha.getElem? (i := c) with ⟨h1, h2⟩ | ⟨alt, alt', h1, h2, hr⟩
          · exact term (by simp only [irStep, h1, h2]; exact .stuck)
          · exact lock (by simp only [irStep, h1]; rfl) (by simp only [irStep, h2]) (.eval hr hk)
      | primArgs hrest =>
        cases hrest with
        | nil => exact primFinish_sim hk _ rfl rfl
        | cons h hs => exact lock rfl rfl (.eval h (.cons (.primArgs hs) hk))
      | iteBranch ht he =>
        cases v with
        | lit l =>
          cases l with
          | bool b =>
            cases b
            · exact lock rfl rfl (.eval he hk)
            · exact lock rfl rfl (.eval ht hk)
          | _ => exact term .stuck
        | clo => exact term .stuck
        | con => exact term .stuck
        | arr => exact term .stuck
      | performArg => exact term (.request hk)

/-- **Constant folding preserves behaviour (forward).**  Any non-exhausted outcome of the
original program within `n` steps is matched, within `m ≤ n` steps, by the folded
program: the same value, the same effect request (same operation and argument, related
continuation), the same failure, or stuck. -/
theorem cfold_forward (prog : IRProgram) (n : Nat) (hne : ∀ c0, (irRun prog n prog.start).1 ≠ .exhausted c0) :
    ∃ m, m ≤ n ∧ OptOut FStack (irRun prog n prog.start).1 (irRun prog.cfold m prog.cfold.start).1 :=
  plusSim_forward (cfold_plusSim (FProg.cfold prog)) n _ _ (.eval (cfold_FR _) .nil) hne

/-- **Constant folding preserves behaviour (backward).**  The folded program has no
observation the original lacks. -/
theorem cfold_backward (prog : IRProgram) (m : Nat)
    (hne : ∀ c0, (irRun prog.cfold m prog.cfold.start).1 ≠ .exhausted c0) :
    ∃ n, OptOut FStack (irRun prog n prog.start).1 (irRun prog.cfold m prog.cfold.start).1 :=
  plusSim_backward (cfold_plusSim (FProg.cfold prog)) m _ _ (.eval (cfold_FR _) .nil) hne

/-- After an effect request, resuming related continuations with the same response
continues the simulation (for every fuel, in both directions as above). -/
theorem cfold_resume (prog : IRProgram) (hk : FStack k k') (r : IRValue) (n : Nat)
    (hne : ∀ c0, (irRun prog n (irResume k r)).1 ≠ .exhausted c0) :
    ∃ m, m ≤ n ∧ OptOut FStack (irRun prog n (irResume k r)).1 (irRun prog.cfold m (irResume k' r)).1 :=
  plusSim_forward (cfold_plusSim (FProg.cfold prog)) n _ _ (.ret hk) hne

end Noema.Compile

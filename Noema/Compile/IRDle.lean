import Noema.Compile.IROptSim
import Noema.Core.Safety
/-!
# Dead-`let` elimination

`let v in b` is replaced by `b` with the binding's slot removed when

* `v` is *pure and terminating*: a literal or a closure record (`mkClo`).  Evaluating
  either always succeeds in one step with no effect, so dropping it can neither remove a
  failure, an effect request nor a divergence;
* `b` never reads the bound slot, and removing the slot is expressible statically:
  `b` builds no closure (a closure captures the whole environment, whose shape would
  change) and every `case` alternative inside `b` is environment-free (an alternative
  binds a runtime-determined number of fields, so variable indices in it cannot be
  shifted statically).  This is `canDrop 0 b`.

The transformation is `dleM m e`, where the mask `m` records, for the enclosing binders
of the original program, which slots are kept (`true`) or dropped (`false`); variables
are renumbered accordingly.  `IRProgram.dle` applies it to every body with the empty
mask.  `dle_forward` / `dle_backward` prove behaviour preservation: equal values, equal
effect requests, equal failures, stuck exactly when the original is.
-/
namespace Noema.Compile

open Noema

/-! ## Masks and environments -/

/-- Position of original slot `i` in the optimised environment (`none` if dropped). -/
def maskIdx : List Bool → Nat → Option Nat
  | [], i => some i
  | true :: _, 0 => some 0
  | false :: _, 0 => none
  | b :: m, i + 1 => (maskIdx m i).map fun j => if b then j + 1 else j

abbrev AllTrue (m : List Bool) : Prop := ∀ b ∈ m, b = true

theorem maskIdx_allTrue : ∀ {m : List Bool} {i : Nat}, AllTrue m → maskIdx m i = some i
  | [], _, _ => rfl
  | b :: m, 0, h => by
    have : b = true := h b (by simp)
    subst this; rfl
  | b :: m, i + 1, h => by
    have hb : b = true := h b (by simp)
    subst hb
    simp [maskIdx, maskIdx_allTrue (m := m) (i := i) (fun b hb => h b (by simp [hb]))]

theorem allTrue_replicate_append {m : List Bool} (h : AllTrue m) (n : Nat) :
    AllTrue (List.replicate n true ++ m) := by
  intro b hb
  rcases List.mem_append.mp hb with hb | hb
  · exact (List.mem_replicate.mp hb).2
  · exact h b hb

theorem maskIdx_isSome_drop : ∀ (ms : List Bool) (m : List Bool) (i : Nat),
    (maskIdx (ms ++ false :: m) i).isSome = ((maskIdx (ms ++ true :: m) i).isSome && i != ms.length)
  | [], m, 0 => rfl
  | [], m, i + 1 => by simp [maskIdx]
  | c :: ms, m, 0 => by cases c <;> simp [maskIdx]
  | c :: ms, m, i + 1 => by
    simp only [List.cons_append, maskIdx, Option.isSome_map, List.length_cons]
    rw [maskIdx_isSome_drop ms m i]
    simp

/-- The optimised environment is the original one with the masked-out slots removed. -/
def EnvDel : List Bool → List IRValue → List IRValue → Prop
  | [], env, env' => env = env'
  | true :: m, v :: env, v' :: env' => v = v' ∧ EnvDel m env env'
  | false :: m, _ :: env, env' => EnvDel m env env'
  | _, _, _ => False

theorem EnvDel.lookup : ∀ {m : List Bool} {env env' : List IRValue} {i j : Nat},
    EnvDel m env env' → maskIdx m i = some j → env[i]? = env'[j]?
  | [], env, env', i, j, h, hi => by
    simp only [EnvDel] at h; simp only [maskIdx, Option.some.injEq] at hi; subst h hi; rfl
  | true :: m, v :: env, v' :: env', 0, j, h, hi => by
    simp only [EnvDel] at h; simp only [maskIdx, Option.some.injEq] at hi; subst hi; simp [h.1]
  | true :: m, v :: env, v' :: env', i + 1, j, h, hi => by
    simp only [EnvDel] at h
    simp only [maskIdx, Option.map_eq_some_iff, ite_true] at hi
    obtain ⟨j', hj', rfl⟩ := hi
    simpa using EnvDel.lookup h.2 hj'
  | false :: m, v :: env, env', 0, j, h, hi => by simp [maskIdx] at hi
  | false :: m, v :: env, env', i + 1, j, h, hi => by
    simp only [EnvDel] at h
    simp only [maskIdx, Option.map_eq_some_iff] at hi
    obtain ⟨j', hj', rfl⟩ := hi
    simpa using EnvDel.lookup h hj'
  | true :: m, [], _, _, _, h, _ | false :: m, [], _, _, _, h, _ | true :: m, _ :: _, [], _, _, h, _ => by
    simp [EnvDel] at h

theorem EnvDel.eq_of_allTrue : ∀ {m : List Bool} {env env' : List IRValue}, AllTrue m →
    EnvDel m env env' → env = env'
  | [], _, _, _, h => h
  | true :: m, v :: env, v' :: env', hm, h => by
    simp only [EnvDel] at h
    rw [h.1, EnvDel.eq_of_allTrue (fun b hb => hm b (by simp [hb])) h.2]
  | false :: m, _, _, hm, _ => absurd (hm false (by simp)) (by simp)
  | true :: m, [], _, _, h | true :: m, _ :: _, [], _, h => by simp [EnvDel] at h

theorem EnvDel.push_true {m : List Bool} {env env' : List IRValue} (h : EnvDel m env env') (v : IRValue) :
    EnvDel (true :: m) (v :: env) (v :: env') := ⟨rfl, h⟩

theorem EnvDel.append {m : List Bool} {env env' : List IRValue} (h : EnvDel m env env') :
    ∀ (vs : List IRValue), EnvDel (List.replicate vs.length true ++ m) (vs ++ env) (vs ++ env')
  | [] => h
  | v :: vs => by
    simp only [List.length_cons, List.replicate_succ, List.cons_append, EnvDel, true_and]
    exact EnvDel.append h vs

/-! ## The transformation -/

/-- Pure, terminating, effect-free in one step: a literal or a closure record. -/
def IRExpr.pureB : IRExpr → Bool
  | .lit _ | .mkClo _ => true
  | _ => false

mutual
/-- Reads no variable and captures no environment. -/
def IRExpr.envFree : IRExpr → Bool
  | .var _ | .mkClo _ => false
  | .lit _ | .global _ | .fail _ => true
  | .app f a => f.envFree && a.envFree
  | .letE v b => v.envFree && b.envFree
  | .con _ _ args => IRExpr.envFreeList args
  | .case s alts => s.envFree && IRExpr.envFreeList alts
  | .prim _ args => IRExpr.envFreeList args
  | .ite c t e => c.envFree && t.envFree && e.envFree
  | .perform _ a => a.envFree
def IRExpr.envFreeList : List IRExpr → Bool
  | [] => true
  | e :: es => e.envFree && IRExpr.envFreeList es
end

mutual
/-- Slot `d` can be removed from `e`: it is not read, no closure is built, and every case
alternative is environment-free. -/
def IRExpr.canDrop (d : Nat) : IRExpr → Bool
  | .var i => i != d
  | .mkClo _ => false
  | .lit _ | .global _ | .fail _ => true
  | .app f a => f.canDrop d && a.canDrop d
  | .letE v b => v.canDrop d && b.canDrop (d + 1)
  | .con _ _ args => IRExpr.canDropList d args
  | .case s alts => s.canDrop d && IRExpr.envFreeList alts
  | .prim _ args => IRExpr.canDropList d args
  | .ite c t e => c.canDrop d && t.canDrop d && e.canDrop d
  | .perform _ a => a.canDrop d
def IRExpr.canDropList (d : Nat) : List IRExpr → Bool
  | [] => true
  | e :: es => e.canDrop d && IRExpr.canDropList d es
end

mutual
/-- Dead-let elimination under mask `m`. -/
def IRExpr.dleM (m : List Bool) : IRExpr → IRExpr
  | .var i => .var ((maskIdx m i).getD i)
  | .lit l => .lit l
  | .mkClo f => .mkClo f
  | .global g => .global g
  | .fail s => .fail s
  | .app f a => .app (f.dleM m) (a.dleM m)
  | .letE v b =>
    if v.pureB && b.canDrop 0 then b.dleM (false :: m) else .letE (v.dleM m) (b.dleM (true :: m))
  | .con t k args => .con t k (IRExpr.dleMList m args)
  | .case s alts => .case (s.dleM m) (IRExpr.dleMList m alts)
  | .prim p args => .prim p (IRExpr.dleMList m args)
  | .ite c t e => .ite (c.dleM m) (t.dleM m) (e.dleM m)
  | .perform op a => .perform op (a.dleM m)
def IRExpr.dleMList (m : List Bool) : List IRExpr → List IRExpr
  | [] => []
  | e :: es => e.dleM m :: IRExpr.dleMList m es
end

def IRExpr.dle (e : IRExpr) : IRExpr := e.dleM []

def IRProgram.dle (prog : IRProgram) : IRProgram where
  funs := prog.funs.map fun f => ⟨f.body.dle⟩
  globals := prog.globals.map fun g => ⟨g.name, g.body.dle⟩
  entry := prog.entry.dle

/-! ## The relation established by the transformation -/

mutual
/-- `DR m e e'`: `e'` computes like `e` in an environment with the `false` slots of `m`
removed. -/
inductive DR : List Bool → IRExpr → IRExpr → Prop
  | var : maskIdx m i = some j → DR m (.var i) (.var j)
  | lit : DR m (.lit l) (.lit l)
  | mkClo : AllTrue m → DR m (.mkClo f) (.mkClo f)
  | global : DR m (.global g) (.global g)
  | fail : DR m (.fail s) (.fail s)
  | app : DR m f f' → DR m a a' → DR m (.app f a) (.app f' a')
  | letE : DR m v v' → DR (true :: m) b b' → DR m (.letE v b) (.letE v' b')
  | drop : v.pureB = true → DR (false :: m) b b' → DR m (.letE v b) b'
  | con : DRs m args args' → DR m (.con t k args) (.con t k args')
  | case : DR m s s' → DRAlts m alts alts' → DR m (.case s alts) (.case s' alts')
  | prim : DRs m args args' → DR m (.prim p args) (.prim p args')
  | ite : DR m c c' → DR m t t' → DR m e e' → DR m (.ite c t e) (.ite c' t' e')
  | perform : DR m a a' → DR m (.perform op a) (.perform op a')
inductive DRs : List Bool → List IRExpr → List IRExpr → Prop
  | nil : DRs m [] []
  | cons : DR m e e' → DRs m es es' → DRs m (e :: es) (e' :: es')
/-- Alternatives bind any number of fields (all kept). -/
inductive DRAlts : List Bool → List IRExpr → List IRExpr → Prop
  | nil : DRAlts m [] []
  | cons : (∀ n, DR (List.replicate n true ++ m) a a') → DRAlts m as as' → DRAlts m (a :: as) (a' :: as')
end

mutual
/-- Admissibility of `e` under mask `m`: every variable read is kept, closures are built
only where nothing is dropped, and below a dropped slot case alternatives are
environment-free. -/
def Adm : List Bool → IRExpr → Prop
  | m, .var i => (maskIdx m i).isSome = true
  | m, .mkClo _ => AllTrue m
  | _, .lit _ | _, .global _ | _, .fail _ => True
  | m, .app f a => Adm m f ∧ Adm m a
  | m, .letE v b => if v.pureB && b.canDrop 0 then Adm (false :: m) b else Adm m v ∧ Adm (true :: m) b
  | m, .con _ _ args => AdmList m args
  | m, .case s alts => Adm m s ∧ (AllTrue m ∨ IRExpr.envFreeList alts = true) ∧ AdmAlts m alts
  | m, .prim _ args => AdmList m args
  | m, .ite c t e => Adm m c ∧ Adm m t ∧ Adm m e
  | m, .perform _ a => Adm m a
def AdmList : List Bool → List IRExpr → Prop
  | _, [] => True
  | m, e :: es => Adm m e ∧ AdmList m es
def AdmAlts : List Bool → List IRExpr → Prop
  | _, [] => True
  | m, e :: es => (∀ n, Adm (List.replicate n true ++ m) e) ∧ AdmAlts m es
end

/-! ### The mask only matters through `maskIdx`, and not at all for environment-free code -/

mutual
theorem dleM_congr : (e : IRExpr) → ∀ {m₁ m₂ : List Bool}, (∀ i, maskIdx m₁ i = maskIdx m₂ i) →
    e.dleM m₁ = e.dleM m₂
  | .var i, _, _, h => by simp [IRExpr.dleM, h i]
  | .lit _, _, _, _ | .mkClo _, _, _, _ | .global _, _, _, _ | .fail _, _, _, _ => rfl
  | .app f a, _, _, h => by simp [IRExpr.dleM, dleM_congr f h, dleM_congr a h]
  | .letE v b, m₁, m₂, h => by
    have hf : ∀ c i, maskIdx (c :: m₁) i = maskIdx (c :: m₂) i := by
      intro c i; cases c <;> cases i <;> simp [maskIdx, h]
    simp only [IRExpr.dleM, dleM_congr v h, dleM_congr b (hf false), dleM_congr b (hf true)]
  | .con _ _ args, _, _, h => by simp [IRExpr.dleM, dleMList_congr args h]
  | .case s alts, _, _, h => by simp [IRExpr.dleM, dleM_congr s h, dleMList_congr alts h]
  | .prim _ args, _, _, h => by simp [IRExpr.dleM, dleMList_congr args h]
  | .ite c t e, _, _, h => by simp [IRExpr.dleM, dleM_congr c h, dleM_congr t h, dleM_congr e h]
  | .perform _ a, _, _, h => by simp [IRExpr.dleM, dleM_congr a h]
theorem dleMList_congr : (es : List IRExpr) → ∀ {m₁ m₂ : List Bool}, (∀ i, maskIdx m₁ i = maskIdx m₂ i) →
    IRExpr.dleMList m₁ es = IRExpr.dleMList m₂ es
  | [], _, _, _ => rfl
  | e :: es, _, _, h => by simp [IRExpr.dleMList, dleM_congr e h, dleMList_congr es h]
end

mutual
theorem dleM_envFree : (e : IRExpr) → e.envFree = true → ∀ (m₁ m₂ : List Bool), e.dleM m₁ = e.dleM m₂
  | .var _, h, _, _ | .mkClo _, h, _, _ => by simp [IRExpr.envFree] at h
  | .lit _, _, _, _ | .global _, _, _, _ | .fail _, _, _, _ => rfl
  | .app f a, h, m₁, m₂ => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    simp [IRExpr.dleM, dleM_envFree f h.1 m₁ m₂, dleM_envFree a h.2 m₁ m₂]
  | .letE v b, h, m₁, m₂ => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    simp only [IRExpr.dleM, dleM_envFree v h.1 m₁ m₂, dleM_envFree b h.2 (false :: m₁) (false :: m₂),
      dleM_envFree b h.2 (true :: m₁) (true :: m₂)]
  | .con _ _ args, h, m₁, m₂ => by
    simp only [IRExpr.envFree] at h
    simp [IRExpr.dleM, dleMList_envFree args h m₁ m₂]
  | .case s alts, h, m₁, m₂ => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    simp [IRExpr.dleM, dleM_envFree s h.1 m₁ m₂, dleMList_envFree alts h.2 m₁ m₂]
  | .prim _ args, h, m₁, m₂ => by
    simp only [IRExpr.envFree] at h
    simp [IRExpr.dleM, dleMList_envFree args h m₁ m₂]
  | .ite c t e, h, m₁, m₂ => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    simp [IRExpr.dleM, dleM_envFree c h.1.1 m₁ m₂, dleM_envFree t h.1.2 m₁ m₂, dleM_envFree e h.2 m₁ m₂]
  | .perform _ a, h, m₁, m₂ => by
    simp only [IRExpr.envFree] at h
    simp [IRExpr.dleM, dleM_envFree a h m₁ m₂]
theorem dleMList_envFree : (es : List IRExpr) → IRExpr.envFreeList es = true → ∀ (m₁ m₂ : List Bool),
    IRExpr.dleMList m₁ es = IRExpr.dleMList m₂ es
  | [], _, _, _ => rfl
  | e :: es, h, m₁, m₂ => by
    simp only [IRExpr.envFreeList, Bool.and_eq_true] at h
    simp [IRExpr.dleMList, dleM_envFree e h.1 m₁ m₂, dleMList_envFree es h.2 m₁ m₂]
end

/-! ### Admissibility -/

mutual
theorem adm_envFree : (e : IRExpr) → e.envFree = true → ∀ m, Adm m e
  | .var _, h, _ | .mkClo _, h, _ => by simp [IRExpr.envFree] at h
  | .lit _, _, _ | .global _, _, _ | .fail _, _, _ => trivial
  | .app f a, h, m => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    exact ⟨adm_envFree f h.1 m, adm_envFree a h.2 m⟩
  | .letE v b, h, m => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    simp only [Adm]
    split
    · exact adm_envFree b h.2 _
    · exact ⟨adm_envFree v h.1 m, adm_envFree b h.2 _⟩
  | .con _ _ args, h, m => by
    simp only [IRExpr.envFree] at h
    exact admList_envFree args h m
  | .case s alts, h, m => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    exact ⟨adm_envFree s h.1 m, .inr h.2, admAlts_envFree alts h.2 m⟩
  | .prim _ args, h, m => by
    simp only [IRExpr.envFree] at h
    exact admList_envFree args h m
  | .ite c t e, h, m => by
    simp only [IRExpr.envFree, Bool.and_eq_true] at h
    exact ⟨adm_envFree c h.1.1 m, adm_envFree t h.1.2 m, adm_envFree e h.2 m⟩
  | .perform _ a, h, m => by
    simp only [IRExpr.envFree] at h
    exact adm_envFree a h m
theorem admList_envFree : (es : List IRExpr) → IRExpr.envFreeList es = true → ∀ m, AdmList m es
  | [], _, _ => trivial
  | e :: es, h, m => by
    simp only [IRExpr.envFreeList, Bool.and_eq_true] at h
    exact ⟨adm_envFree e h.1 m, admList_envFree es h.2 m⟩
theorem admAlts_envFree : (es : List IRExpr) → IRExpr.envFreeList es = true → ∀ m, AdmAlts m es
  | [], _, _ => trivial
  | e :: es, h, m => by
    simp only [IRExpr.envFreeList, Bool.and_eq_true] at h
    exact ⟨fun n => adm_envFree e h.1 _, admAlts_envFree es h.2 m⟩
end

mutual
/-- Dropping a slot that `canDrop` allows keeps admissibility. -/
theorem adm_drop : (e : IRExpr) → ∀ (ms m : List Bool), Adm (ms ++ true :: m) e →
    e.canDrop ms.length = true → Adm (ms ++ false :: m) e
  | .var i, ms, m, ha, hc => by
    simp only [Adm] at ha ⊢
    simp only [IRExpr.canDrop] at hc
    rw [maskIdx_isSome_drop, ha, hc]; rfl
  | .mkClo _, _, _, _, hc => by simp [IRExpr.canDrop] at hc
  | .lit _, _, _, _, _ | .global _, _, _, _, _ | .fail _, _, _, _, _ => trivial
  | .app f a, ms, m, ha, hc => by
    simp only [IRExpr.canDrop, Bool.and_eq_true] at hc
    exact ⟨adm_drop f ms m ha.1 hc.1, adm_drop a ms m ha.2 hc.2⟩
  | .letE v b, ms, m, ha, hc => by
    simp only [IRExpr.canDrop, Bool.and_eq_true] at hc
    simp only [Adm] at ha ⊢
    split
    · next hd =>
      simp only [hd, ite_true] at ha
      exact adm_drop b (false :: ms) m ha (by simpa using hc.2)
    · next hd =>
      simp only [hd] at ha
      exact ⟨adm_drop v ms m ha.1 hc.1, adm_drop b (true :: ms) m ha.2 (by simpa using hc.2)⟩
  | .con _ _ args, ms, m, ha, hc => by
    simp only [IRExpr.canDrop] at hc
    exact admList_drop args ms m ha hc
  | .case s alts, ms, m, ha, hc => by
    simp only [IRExpr.canDrop, Bool.and_eq_true] at hc
    exact ⟨adm_drop s ms m ha.1 hc.1, .inr hc.2, admAlts_envFree alts hc.2 _⟩
  | .prim _ args, ms, m, ha, hc => by
    simp only [IRExpr.canDrop] at hc
    exact admList_drop args ms m ha hc
  | .ite c t e, ms, m, ha, hc => by
    simp only [IRExpr.canDrop, Bool.and_eq_true] at hc
    exact ⟨adm_drop c ms m ha.1 hc.1.1, adm_drop t ms m ha.2.1 hc.1.2, adm_drop e ms m ha.2.2 hc.2⟩
  | .perform _ a, ms, m, ha, hc => by
    simp only [IRExpr.canDrop] at hc
    exact adm_drop a ms m ha hc
theorem admList_drop : (es : List IRExpr) → ∀ (ms m : List Bool), AdmList (ms ++ true :: m) es →
    IRExpr.canDropList ms.length es = true → AdmList (ms ++ false :: m) es
  | [], _, _, _, _ => trivial
  | e :: es, ms, m, ha, hc => by
    simp only [IRExpr.canDropList, Bool.and_eq_true] at hc
    exact ⟨adm_drop e ms m ha.1 hc.1, admList_drop es ms m ha.2 hc.2⟩
end

mutual
/-- Under a mask that drops nothing, every expression is admissible. -/
theorem adm_allTrue : (e : IRExpr) → ∀ m, AllTrue m → Adm m e
  | .var i, m, h => by simp [Adm, maskIdx_allTrue h]
  | .mkClo _, _, h => h
  | .lit _, _, _ | .global _, _, _ | .fail _, _, _ => trivial
  | .app f a, m, h => ⟨adm_allTrue f m h, adm_allTrue a m h⟩
  | .letE v b, m, h => by
    have ht : AllTrue (true :: m) := by intro c hc; simp at hc; rcases hc with hc | hc; exact hc; exact h c hc
    simp only [Adm]
    split
    · next hd =>
      simp only [Bool.and_eq_true] at hd
      exact adm_drop b [] m (adm_allTrue b _ ht) hd.2
    · exact ⟨adm_allTrue v m h, adm_allTrue b _ ht⟩
  | .con _ _ args, m, h => admList_allTrue args m h
  | .case s alts, m, h => ⟨adm_allTrue s m h, .inl h, admAlts_allTrue alts m h⟩
  | .prim _ args, m, h => admList_allTrue args m h
  | .ite c t e, m, h => ⟨adm_allTrue c m h, adm_allTrue t m h, adm_allTrue e m h⟩
  | .perform _ a, m, h => adm_allTrue a m h
theorem admList_allTrue : (es : List IRExpr) → ∀ m, AllTrue m → AdmList m es
  | [], _, _ => trivial
  | e :: es, m, h => ⟨adm_allTrue e m h, admList_allTrue es m h⟩
theorem admAlts_allTrue : (es : List IRExpr) → ∀ m, AllTrue m → AdmAlts m es
  | [], _, _ => trivial
  | e :: es, m, h => ⟨fun n => adm_allTrue e _ (allTrue_replicate_append h n), admAlts_allTrue es m h⟩
end

/-! ### Soundness of the transformation -/

mutual
theorem dleM_DR : (e : IRExpr) → ∀ m, Adm m e → DR m e (e.dleM m)
  | .var i, m, h => by
    simp only [Adm] at h
    obtain ⟨j, hj⟩ := Option.isSome_iff_exists.mp h
    simp only [IRExpr.dleM, hj, Option.getD_some]
    exact .var hj
  | .mkClo _, _, h => .mkClo h
  | .lit _, _, _ => .lit
  | .global _, _, _ => .global
  | .fail _, _, _ => .fail
  | .app f a, m, h => .app (dleM_DR f m h.1) (dleM_DR a m h.2)
  | .letE v b, m, h => by
    simp only [Adm] at h
    simp only [IRExpr.dleM]
    split
    · next hd =>
      simp only [hd, ite_true] at h
      simp only [Bool.and_eq_true] at hd
      exact .drop hd.1 (dleM_DR b _ h)
    · next hd =>
      simp only [hd] at h
      exact .letE (dleM_DR v m h.1) (dleM_DR b _ h.2)
  | .con _ _ args, m, h => .con (dleMList_DR args m h)
  | .case s alts, m, h => .case (dleM_DR s m h.1) (dleMAlts_DR alts m h.2.1 h.2.2)
  | .prim _ args, m, h => .prim (dleMList_DR args m h)
  | .ite c t e, m, h => .ite (dleM_DR c m h.1) (dleM_DR t m h.2.1) (dleM_DR e m h.2.2)
  | .perform _ a, m, h => .perform (dleM_DR a m h)
theorem dleMList_DR : (es : List IRExpr) → ∀ m, AdmList m es → DRs m es (IRExpr.dleMList m es)
  | [], _, _ => .nil
  | e :: es, m, h => .cons (dleM_DR e m h.1) (dleMList_DR es m h.2)
theorem dleMAlts_DR : (es : List IRExpr) → ∀ m, (AllTrue m ∨ IRExpr.envFreeList es = true) →
    AdmAlts m es → DRAlts m es (IRExpr.dleMList m es)
  | [], _, _, _ => .nil
  | e :: es, m, hm, h => by
    refine .cons (fun n => ?_) (dleMAlts_DR es m ?_ h.2)
    · have hd := dleM_DR e _ (h.1 n)
      rcases hm with hm | hm
      · rwa [dleM_congr e (m₁ := List.replicate n true ++ m) (m₂ := m)
          (fun i => by rw [maskIdx_allTrue (allTrue_replicate_append hm n), maskIdx_allTrue hm])] at hd
      · simp only [IRExpr.envFreeList, Bool.and_eq_true] at hm
        rwa [dleM_envFree e hm.1 (List.replicate n true ++ m) m] at hd
    · rcases hm with hm | hm
      · exact .inl hm
      · simp only [IRExpr.envFreeList, Bool.and_eq_true] at hm
        exact .inr hm.2
end

theorem dle_DR (e : IRExpr) : DR [] e e.dle :=
  dleM_DR e [] (adm_allTrue e [] (by simp))

/-! ## Simulation -/

theorem DRs.getElem? : ∀ {es es' : List IRExpr} {i : Nat}, DRs m es es' →
    (es[i]? = none ∧ es'[i]? = none) ∨ ∃ e e', es[i]? = some e ∧ es'[i]? = some e' ∧ DR m e e'
  | _, _, _, .nil => by simp
  | _, _, 0, .cons h _ => by simp; exact h
  | _, _, i + 1, .cons _ hs => by simpa using DRs.getElem? (i := i) hs

theorem DRAlts.getElem? : ∀ {es es' : List IRExpr} {i : Nat}, DRAlts m es es' →
    (es[i]? = none ∧ es'[i]? = none) ∨
      ∃ e e', es[i]? = some e ∧ es'[i]? = some e' ∧ ∀ n, DR (List.replicate n true ++ m) e e'
  | _, _, _, .nil => by simp
  | _, _, 0, .cons h _ => by simp; exact h
  | _, _, i + 1, .cons _ hs => by simpa using DRAlts.getElem? (i := i) hs

inductive DFrame : IRFrame → IRFrame → Prop
  | appArg : EnvDel m env env' → DR m a a' → DFrame (.appArg env a) (.appArg env' a')
  | appFun : DFrame (.appFun f) (.appFun f)
  | letBody : EnvDel m env env' → DR (true :: m) b b' → DFrame (.letBody env b) (.letBody env' b')
  | conArgs : EnvDel m env env' → DRs m rest rest' →
      DFrame (.conArgs t k done env rest) (.conArgs t k done env' rest')
  | caseAlts : EnvDel m env env' → DRAlts m alts alts' → DFrame (.caseAlts env alts) (.caseAlts env' alts')
  | primArgs : EnvDel m env env' → DRs m rest rest' →
      DFrame (.primArgs p done env rest) (.primArgs p done env' rest')
  | iteBranch : EnvDel m env env' → DR m t t' → DR m e e' →
      DFrame (.iteBranch env t e) (.iteBranch env' t' e')
  | performArg : DFrame (.performArg op) (.performArg op)

abbrev DStack := Forall2 DFrame

inductive DCfg : IRConfig → IRConfig → Prop
  | eval : EnvDel m env env' → DR m e e' → DStack k k' → DCfg (.eval e env k) (.eval e' env' k')
  | ret : DStack k k' → DCfg (.ret v k) (.ret v k')

/-- The optimised program's tables are related to the original's under the empty mask. -/
structure DProg (prog prog' : IRProgram) : Prop where
  funs : ∀ i : Nat, (prog.funs[i]? = none ∧ prog'.funs[i]? = none) ∨
    ∃ (f f' : IRFun), prog.funs[i]? = some f ∧ prog'.funs[i]? = some f' ∧ DR [] f.body f'.body
  globals : ∀ i : Nat, (prog.globals[i]? = none ∧ prog'.globals[i]? = none) ∨
    ∃ (g g' : IRGlobal), prog.globals[i]? = some g ∧ prog'.globals[i]? = some g' ∧ DR [] g.body g'.body

theorem DProg.dle (prog : IRProgram) : DProg prog prog.dle where
  funs i := by
    simp only [IRProgram.dle, List.getElem?_map]
    cases prog.funs[i]? with
    | none => exact .inl ⟨rfl, rfl⟩
    | some f => exact .inr ⟨f, _, rfl, rfl, dle_DR f.body⟩
  globals i := by
    simp only [IRProgram.dle, List.getElem?_map]
    cases prog.globals[i]? with
    | none => exact .inl ⟨rfl, rfl⟩
    | some g => exact .inr ⟨g, _, rfl, rfl, dle_DR g.body⟩

abbrev DRes (prog prog' : IRProgram) (c c' : IRConfig) : Prop :=
  ∃ n c1, Steps prog n c c1 ∧ (TermRel DStack (irStep prog c1) (irStep prog' c') ∨
    ∃ c2 c2', irStep prog c1 = .next c2 ∧ irStep prog' c' = .next c2' ∧ DCfg c2 c2')

theorem DRes.lock {prog prog' : IRProgram} {c c' c2 c2' : IRConfig} (h1 : irStep prog c = .next c2)
    (h2 : irStep prog' c' = .next c2') (h : DCfg c2 c2') : DRes prog prog' c c' :=
  ⟨0, c, .refl, .inr ⟨c2, c2', h1, h2, h⟩⟩

theorem DRes.term {prog prog' : IRProgram} {c c' : IRConfig}
    (h : TermRel DStack (irStep prog c) (irStep prog' c')) : DRes prog prog' c c' :=
  ⟨0, c, .refl, .inl h⟩

theorem DRes.prim {prog prog' : IRProgram} {c c' : IRConfig} (hk : DStack k k') (vs : List IRValue)
    (h1 : irStep prog c = irPrimFinish p vs k) (h2 : irStep prog' c' = irPrimFinish p vs k') :
    DRes prog prog' c c' := by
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
    | call1 f x d =>
      exact .inr ⟨_, _, rfl, rfl, .ret (.cons .appFun (.cons (.primArgs (m := []) rfl .nil) hk))⟩
    | call2 f a b d =>
      exact .inr ⟨_, _, rfl, rfl, .ret (.cons .appFun (.cons (.appArg (m := []) rfl (.var rfl))
        (.cons (.primArgs (m := []) rfl .nil) hk)))⟩
  | none =>
    simp only
    cases vs.mapM IRValue.asLit with
    | none => exact .inl .stuck
    | some ls =>
      dsimp only
      cases p.eval ls with
      | ok l => exact .inr ⟨_, _, rfl, rfl, .ret hk⟩
      | error m => exact .inl .failed

/-- Simulation from an evaluation configuration (by recursion on the relation: a dropped
binding is three silent steps of the original, then the body). -/
theorem DR.sim {prog prog' : IRProgram} (hP : DProg prog prog') :
    DR m e e' → ∀ {env env' : List IRValue} {k k' : List IRFrame}, EnvDel m env env' → DStack k k' →
      DRes prog prog' (.eval e env k) (.eval e' env' k')
  | .drop (v := v) (b := b) hv hb, env, env', k, k', henv, hk => by
    have hsteps : ∃ w, Steps prog 3 (.eval (.letE v b) env k) (.eval b (w :: env) k) := by
      cases v with
      | lit l => exact ⟨.lit l, .step rfl (.step rfl (.single rfl))⟩
      | mkClo f => exact ⟨.clo f env, .step rfl (.step rfl (.single rfl))⟩
      | _ => simp [IRExpr.pureB] at hv
    obtain ⟨w, hs⟩ := hsteps
    obtain ⟨n, c1, hs1, hr⟩ := DR.sim hP hb (env := w :: env) (henv : EnvDel (false :: m) (w :: env) env') hk
    exact ⟨3 + n, c1, hs.trans hs1, hr⟩
  | .var (i := i) hj, env, env', k, k', henv, hk => by
    have hl := henv.lookup hj
    cases hi : env[i]? with
    | none =>
      rw [hi] at hl
      exact .term (by simp only [irStep, hi, ← hl]; exact .stuck)
    | some v =>
      rw [hi] at hl
      exact .lock (by simp only [irStep, hi]) (by simp only [irStep, ← hl]) (.ret (v := v) hk)
  | .lit, _, _, _, _, _, hk => .lock rfl rfl (.ret hk)
  | .mkClo hm, env, env', _, _, henv, hk => by
    have := henv.eq_of_allTrue hm
    subst this
    exact .lock rfl rfl (.ret hk)
  | .global (g := g), _, _, _, _, _, hk => by
    rcases hP.globals g with ⟨h1, h2⟩ | ⟨gl, gl', h1, h2, hr⟩
    · exact .term (by simp only [irStep, h1, h2]; exact .stuck)
    · exact .lock (by simp only [irStep, h1]) (by simp only [irStep, h2]) (.eval (m := []) (env := []) (env' := []) rfl hr hk)
  | .fail, _, _, _, _, _, _ => .term .failed
  | .app hf ha, _, _, _, _, henv, hk => .lock rfl rfl (.eval henv hf (.cons (.appArg henv ha) hk))
  | .letE hv hb, _, _, _, _, henv, hk => .lock rfl rfl (.eval henv hv (.cons (.letBody henv hb) hk))
  | .con ha, _, _, _, _, henv, hk => by
    cases ha with
    | nil => exact .lock rfl rfl (.ret hk)
    | cons h hs => exact .lock rfl rfl (.eval henv h (.cons (.conArgs henv hs) hk))
  | .case hs ha, _, _, _, _, henv, hk => .lock rfl rfl (.eval henv hs (.cons (.caseAlts henv ha) hk))
  | .prim ha, _, _, _, _, henv, hk => by
    cases ha with
    | nil => exact .prim hk [] rfl rfl
    | cons h hs => exact .lock rfl rfl (.eval henv h (.cons (.primArgs henv hs) hk))
  | .ite hc ht he, _, _, _, _, henv, hk => .lock rfl rfl (.eval henv hc (.cons (.iteBranch henv ht he) hk))
  | .perform ha, _, _, _, _, henv, hk => .lock rfl rfl (.eval henv ha (.cons .performArg hk))

/-- **Step simulation for dead-let elimination.** -/
theorem dle_plusSim {prog prog' : IRProgram} (hP : DProg prog prog') : PlusSim prog prog' DCfg DStack := by
  intro c c' h
  cases h with
  | eval henv he hk => exact he.sim hP henv hk
  | ret hk =>
    rename_i v
    cases hk with
    | nil => exact DRes.term .done
    | cons hf hk =>
      cases hf with
      | appArg henv ha => exact DRes.lock rfl rfl (.eval henv ha (.cons .appFun hk))
      | appFun =>
        rename_i f
        cases f with
        | lit => exact DRes.term .stuck
        | con => exact DRes.term .stuck
        | arr => exact DRes.term .stuck
        | clo fi cenv =>
          rcases hP.funs fi with ⟨h1, h2⟩ | ⟨fn, fn', h1, h2, hr⟩
          · exact DRes.term (by simp only [irStep, h1, h2]; exact .stuck)
          · exact DRes.lock (by simp only [irStep, h1]) (by simp only [irStep, h2])
              (.eval (m := []) (env := v :: IRValue.clo fi cenv :: cenv) (env' := v :: IRValue.clo fi cenv :: cenv) rfl hr hk)
      | letBody henv hb => exact DRes.lock rfl rfl (.eval (henv.push_true v) hb hk)
      | conArgs henv hrest =>
        cases hrest with
        | nil => exact DRes.lock rfl rfl (.ret hk)
        | cons h hs => exact DRes.lock rfl rfl (.eval henv h (.cons (.conArgs henv hs) hk))
      | caseAlts henv ha =>
        cases v with
        | lit => exact DRes.term .stuck
        | clo => exact DRes.term .stuck
        | arr => exact DRes.term .stuck
        | con t c vs =>
          rcases ha.getElem? (i := c) with ⟨h1, h2⟩ | ⟨alt, alt', h1, h2, hr⟩
          · exact DRes.term (by simp only [irStep, h1, h2]; exact .stuck)
          · have hd := henv.append vs.reverse
            exact DRes.lock (by simp only [irStep, h1]) (by simp only [irStep, h2]) (.eval hd (hr _) hk)
      | primArgs henv hrest =>
        cases hrest with
        | nil => exact DRes.prim hk _ rfl rfl
        | cons h hs => exact DRes.lock rfl rfl (.eval henv h (.cons (.primArgs henv hs) hk))
      | iteBranch henv ht he =>
        cases v with
        | lit l =>
          cases l with
          | bool b =>
            cases b
            · exact DRes.lock rfl rfl (.eval henv he hk)
            · exact DRes.lock rfl rfl (.eval henv ht hk)
          | _ => exact DRes.term .stuck
        | clo => exact DRes.term .stuck
        | con => exact DRes.term .stuck
        | arr => exact DRes.term .stuck
      | performArg => exact DRes.term (.request hk)

/-- **Dead-let elimination preserves behaviour (forward).** -/
theorem dle_forward (prog : IRProgram) (n : Nat) (hne : ∀ c0, (irRun prog n prog.start).1 ≠ .exhausted c0) :
    ∃ m, m ≤ n ∧ OptOut DStack (irRun prog n prog.start).1 (irRun prog.dle m prog.dle.start).1 :=
  plusSim_forward (dle_plusSim (DProg.dle prog)) n _ _ (.eval (m := []) rfl (dle_DR _) .nil) hne

/-- **Dead-let elimination preserves behaviour (backward).** -/
theorem dle_backward (prog : IRProgram) (m : Nat)
    (hne : ∀ c0, (irRun prog.dle m prog.dle.start).1 ≠ .exhausted c0) :
    ∃ n, OptOut DStack (irRun prog n prog.start).1 (irRun prog.dle m prog.dle.start).1 :=
  plusSim_backward (dle_plusSim (DProg.dle prog)) m _ _ (.eval (m := []) rfl (dle_DR _) .nil) hne

/-- Resuming related continuations with the same response continues the simulation. -/
theorem dle_resume (prog : IRProgram) (hk : DStack k k') (r : IRValue) (n : Nat)
    (hne : ∀ c0, (irRun prog n (irResume k r)).1 ≠ .exhausted c0) :
    ∃ m, m ≤ n ∧ OptOut DStack (irRun prog n (irResume k r)).1 (irRun prog.dle m (irResume k' r)).1 :=
  plusSim_forward (dle_plusSim (DProg.dle prog)) n _ _ (.ret hk) hne

end Noema.Compile

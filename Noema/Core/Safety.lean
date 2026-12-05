import Noema.Core.Typing
import Noema.Core.Machine
/-!
# Type safety and effect soundness of the reference machine

`step_safe` is the single-step theorem from which the guarantees follow:
a well-typed configuration

* is never `stuck` (progress),
* steps to a well-typed configuration of the same result type (preservation),
* finishes only with a value of its declared type, and
* requests only effect operations in the permitted set `E`, with an argument of
  the declared type, and its continuation accepts any response of the declared
  result type (effect soundness; with `E = []` the computation is pure).

`run_safe` lifts it to fuel-bounded execution.
-/
namespace Noema

/-- Typing of runtime values. -/
inductive ValTy (P : Program) : Value → Ty → Prop
  | lit : ValTy P (.lit l) l.ty
  | clo : Forall2 (ValTy P) env Γ → HasType P (dom :: .arrow dom L cod :: Γ) L body cod →
      ValTy P (.clo env body) (.arrow dom L cod)
  | con : P.type? t = some td → td.ctors[k]? = some c → Forall2 (ValTy P) vs (c.inst targs) →
      ValTy P (.con t k vs) (.adt t targs)
  /-- An array of `τ`: every element is a `τ`. -/
  | arr : (∀ v ∈ xs.toList, ValTy P v τ) → ValTy P (.arr xs) (.array τ)

abbrev ValsTy (P : Program) := Forall2 (ValTy P)

/-- Typing of continuation frames: `FrameTy P E f A B` accepts an `A` and
continues with a `B`. -/
inductive FrameTy (P : Program) (E : List EffId) : Frame → Ty → Ty → Prop
  | appArg : ValsTy P env Γ → HasType P Γ E a A → L ⊆ E →
      FrameTy P E (.appArg env a) (.arrow A L B) B
  | appFun : ValTy P f (.arrow A L B) → L ⊆ E → FrameTy P E (.appFun f) A B
  | letBody : ValsTy P env Γ → HasType P (A :: Γ) E b B → FrameTy P E (.letBody env b) A B
  | conArgs : P.type? t = some td → td.ctors[k]? = some c → c.inst targs = dts ++ A :: rts →
      ValsTy P done.reverse dts → ValsTy P env Γ → HasTypes P Γ E rest rts →
      FrameTy P E (.conArgs t k done env rest) A (.adt t targs)
  | caseAlts : ValsTy P env Γ → P.type? t = some td →
      AltsTy P Γ E (td.ctors.map (·.inst targs)) alts B →
      FrameTy P E (.caseAlts env alts) (.adt t targs) B
  | primArgs : p.sig.1 = dts ++ A :: rts → ValsTy P done.reverse dts → ValsTy P env Γ →
      HasTypes P Γ E rest rts → FrameTy P E (.primArgs p done env rest) A p.sig.2
  | iteBranch : ValsTy P env Γ → HasType P Γ E t B → HasType P Γ E e B →
      FrameTy P E (.iteBranch env t e) .bool B
  | performArg : op ∈ E → P.eff? op = some sig → FrameTy P E (.performArg op) sig.arg sig.res

inductive StackTy (P : Program) (E : List EffId) : List Frame → Ty → Ty → Prop
  | nil : StackTy P E [] A A
  | cons : FrameTy P E f A B → StackTy P E k B R → StackTy P E (f :: k) A R

inductive ConfigTy (P : Program) (E : List EffId) : Config → Ty → Prop
  | eval : ValsTy P env Γ → HasType P Γ E e A → StackTy P E k A R → ConfigTy P E (.eval e env k) R
  | ret : ValTy P v A → StackTy P E k A R → ConfigTy P E (.ret v k) R

/-! ## Auxiliary facts -/

theorem forall2_getElem? {R : α → β → Prop} : ∀ {l₁ : List α} {l₂ : List β} {i : Nat} {b : β},
    Forall2 R l₁ l₂ → l₂[i]? = some b → ∃ a, l₁[i]? = some a ∧ R a b
  | _, _, _, _, .nil, h => by simp at h
  | _, _, 0, _, .cons hab _, h => by simp at h; subst h; exact ⟨_, rfl, hab⟩
  | _, _, i + 1, _, .cons _ hrest, h => by simp at h; simpa using forall2_getElem? hrest h

theorem forall2_reverse {R : α → β → Prop} : ∀ {a : List α} {b : List β},
    Forall2 R a b → Forall2 R a.reverse b.reverse
  | _, _, .nil => .nil
  | _, _, .cons h1 h2 => by
      simp only [List.reverse_cons]
      exact forall2_append (forall2_reverse h2) (.cons h1 .nil)

theorem AltsTy.get : ∀ {fss : List (List Ty)} {alts : List Expr} {c : Nat} {fs : List Ty},
    AltsTy P Γ E fss alts τ → fss[c]? = some fs →
    ∃ alt, alts[c]? = some alt ∧ HasType P (fs.reverse ++ Γ) E alt τ
  | [], _, _, _, _, h => by simp at h
  | _ :: _, _, 0, _, h, hc => by
      cases h with
      | cons ha _ => simp at hc; subst hc; exact ⟨_, rfl, ha⟩
  | _ :: _, _, c + 1, _, h, hc => by
      cases h with
      | cons _ hs => simp at hc; simpa using AltsTy.get hs hc

theorem HasTypes.nil_inv : HasTypes P Γ E [] τs → τs = [] := by
  intro h; cases h; rfl

theorem HasTypes.cons_inv : HasTypes P Γ E (e :: es) τs →
    ∃ τ τs', τs = τ :: τs' ∧ HasType P Γ E e τ ∧ HasTypes P Γ E es τs' := by
  intro h; cases h with
  | cons h1 h2 => exact ⟨_, _, rfl, h1, h2⟩

theorem ValTy.base : ValTy P v τ → τ.isBase = true → ∃ l, v = .lit l ∧ l.ty = τ := by
  intro h hb
  cases h with
  | lit => exact ⟨_, rfl, rfl⟩
  | clo => simp [Ty.isBase] at hb
  | con => simp [Ty.isBase] at hb
  | arr => simp [Ty.isBase] at hb

theorem ValTy.bool_inv : ValTy P v .bool → ∃ b, v = .lit (.bool b) := by
  intro h
  obtain ⟨l, rfl, hl⟩ := h.base rfl
  cases l <;> simp [Lit.ty] at hl
  exact ⟨_, rfl⟩

theorem ValTy.arrow_inv : ValTy P f (.arrow A L B) →
    ∃ cenv Γ body, f = .clo cenv body ∧ ValsTy P cenv Γ ∧ HasType P (A :: .arrow A L B :: Γ) L body B := by
  intro h
  generalize hT : Ty.arrow A L B = T at h
  cases h with
  | lit => rename_i l; cases l <;> simp [Lit.ty] at hT
  | clo h1 h2 => cases hT; exact ⟨_, _, _, rfl, h1, h2⟩
  | con => cases hT
  | arr => cases hT

theorem ValTy.adt_inv : ValTy P v (.adt t targs) →
    ∃ k vs td c, v = .con t k vs ∧ P.type? t = some td ∧ td.ctors[k]? = some c ∧ ValsTy P vs (c.inst targs) := by
  intro h
  generalize hT : Ty.adt t targs = T at h
  cases h with
  | lit => rename_i l; cases l <;> simp [Lit.ty] at hT
  | clo => cases hT
  | con h1 h2 h3 => cases hT; exact ⟨_, _, _, _, rfl, h1, h2, h3⟩
  | arr => cases hT

theorem ValTy.array_inv : ValTy P v (.array τ) → ∃ xs, v = .arr xs ∧ ∀ x ∈ xs.toList, ValTy P x τ := by
  intro h
  generalize hT : Ty.array τ = T at h
  cases h with
  | lit => rename_i l; cases l <;> simp [Lit.ty] at hT
  | clo => cases hT
  | con => cases hT
  | arr h1 => cases hT; exact ⟨_, rfl, h1⟩

theorem ValTy.int_inv : ValTy P v .int → ∃ n, v = .lit (.int n) := by
  intro h
  obtain ⟨l, rfl, hl⟩ := h.base rfl
  cases l <;> simp [Lit.ty] at hl
  exact ⟨_, rfl⟩

/-- A successful primitive always returns a literal of its declared result
type, whatever its arguments. -/
theorem litUn_ty {inp : Lit → Option α} {out : γ → Lit} {f : α → Except String γ} {T : Ty}
    (hout : ∀ g, (out g).ty = T) : litUn inp out f ls = .ok l → l.ty = T := by
  unfold litUn
  split
  · split
    · intro h
      cases hf : f _ <;> rw [hf] at h <;> simp [Except.map] at h
      subst h; exact hout _
    · intro h; cases h
  · intro h; cases h

theorem litBin_ty {inp₁ : Lit → Option α} {inp₂ : Lit → Option β} {out : γ → Lit}
    {f : α → β → Except String γ} {T : Ty}
    (hout : ∀ g, (out g).ty = T) : litBin inp₁ inp₂ out f ls = .ok l → l.ty = T := by
  unfold litBin
  split
  · split
    · intro h
      cases hf : f _ _ <;> rw [hf] at h <;> simp [Except.map] at h
      subst h; exact hout _
    · intro h; cases h
  · intro h; cases h

theorem litTer_ty {inp₁ : Lit → Option α} {inp₂ : Lit → Option β} {inp₃ : Lit → Option δ}
    {out : γ → Lit} {f : α → β → δ → Except String γ} {T : Ty}
    (hout : ∀ g, (out g).ty = T) : litTer inp₁ inp₂ inp₃ out f ls = .ok l → l.ty = T := by
  unfold litTer
  split
  · split
    · intro h
      cases hf : f _ _ _ <;> rw [hf] at h <;> simp [Except.map] at h
      subst h; exact hout _
    · intro h; cases h
  · intro h; cases h

theorem Prim.eval_ty (p : Prim) (ls : List Lit) (l : Lit) : p.eval ls = .ok l → l.ty = p.sig.2 := by
  intro h
  cases p with
  | callForeign id ps r => simp [Prim.eval] at h
  | arrMake | arrLen | arrGet | arrSet | arrPush | arrSlice | arrFold | arrMap | arrFoldK | arrMapK
  | arrEmpty =>
    simp [Prim.eval] at h
  | _ =>
    simp only [Prim.eval] at h <;>
    first
    | exact litBin_ty (fun _ => rfl) h
    | exact litUn_ty (fun _ => rfl) h
    | exact litBin_ty (IntWidth.lit_ty _) h
    | exact litUn_ty (IntWidth.lit_ty _) h
    | exact litBin_ty (FloatWidth.lit_ty _) h
    | exact litUn_ty (FloatWidth.lit_ty _) h
    | exact litTer_ty (FloatWidth.lit_ty _) h
    | exact litBin_ty (MemScalar.lit_ty _) h
    | exact litTer_ty (fun _ => rfl) h

theorem mapM_asLit {vs : List Value} {τs : List Ty} (h : ValsTy P vs τs) (hb : ∀ τ ∈ τs, τ.isBase = true) :
    ∃ ls, vs.mapM Value.asLit = some ls := by
  induction h with
  | nil => exact ⟨[], rfl⟩
  | cons hv _ ih =>
    obtain ⟨l, rfl, _⟩ := hv.base (hb _ (by simp))
    obtain ⟨ls, hls⟩ := ih (fun τ hτ => hb τ (by simp [hτ]))
    exact ⟨l :: ls, by simp [List.mapM_cons, Value.asLit, hls]⟩

/-! ## The single-step theorem -/

/-- What a step of a configuration of result type `R` is allowed to produce. -/
def StepOk (P : Program) (E : List EffId) (R : Ty) : Step → Prop
  | .next c => ConfigTy P E c R
  | .done v => ValTy P v R
  | .request op v k => op ∈ E ∧ ∃ sig, P.eff? op = some sig ∧ ValTy P v sig.arg ∧ StackTy P E k sig.res R
  | .failed _ => True
  | .stuck _ => False

/-! ### Array primitives -/

/-- Applying a pure function `f : A → C` to `x : A`, then resuming `q`. -/
theorem call1_safe {f x : Value} {done : List Value} {q : Prim} {dts : List Ty}
    (hf : ValTy P f (.arrow A [] C)) (hx : ValTy P x A) (hq : q.sig.1 = dts ++ [C])
    (hd : ValsTy P done.reverse dts) (hk : StackTy P E k q.sig.2 R) :
    StepOk P E R (.next (.ret x (.appFun f :: .primArgs q done [] [] :: k))) :=
  .ret hx (.cons (.appFun hf (List.nil_subset _)) (.cons (.primArgs hq hd .nil .nil) hk))

/-- Applying a pure curried function `f : A → B → C` to `a` and `b`, then resuming `q`. -/
theorem call2_safe {f a b : Value} {done : List Value} {q : Prim} {dts : List Ty}
    (hf : ValTy P f (.arrow A [] (.arrow B [] C))) (ha : ValTy P a A) (hb : ValTy P b B)
    (hq : q.sig.1 = dts ++ [C]) (hd : ValsTy P done.reverse dts) (hk : StackTy P E k q.sig.2 R) :
    StepOk P E R (.next (.ret a (.appFun f :: .appArg [b] (.var 0) :: .primArgs q done [] [] :: k))) :=
  .ret ha (.cons (.appFun hf (List.nil_subset _))
    (.cons (.appArg (.cons hb .nil) (.var rfl) (List.nil_subset _)) (.cons (.primArgs hq hd .nil .nil) hk)))

theorem mem_toList_getElem {xs : Array Value} {i : Nat} (h : i < xs.size) : xs[i] ∈ xs.toList :=
  Array.getElem_mem_toList h

/-- Well-typed array primitives never get stuck and produce values of their type. -/
theorem arr_safe {vs : List Value} (hop : p.arrOp? = some op) (hv : ValsTy P vs p.sig.1)
    (hk : StackTy P E k p.sig.2 R) : StepOk P E R ((arrStep Value.ops op vs).toStep p k) := by
  cases p <;> simp [Prim.arrOp?] at hop <;> subst hop <;> simp only [Prim.sig] at hv hk
  case arrEmpty t =>
    match vs, hv with
    | [], .nil => exact .ret (.arr fun v hv => by simp at hv) hk
  case arrMake t =>
    match vs, hv with
    | [n, x], .cons hn (.cons hx .nil) =>
      obtain ⟨n, rfl⟩ := hn.int_inv
      simp only [arrStep, Value.ops, ValOps.asInt, Value.asLit, Option.bind_some, Lit.getInt]
      split
      · refine .ret (.arr fun v hv => ?_) hk
        simp only [Array.toList_replicate, List.mem_replicate] at hv
        rw [hv.2]; exact hx
      · trivial
  case arrLen t =>
    match vs, hv with
    | [a], .cons ha .nil =>
      obtain ⟨xs, rfl, _⟩ := ha.array_inv
      exact .ret .lit hk
  case arrGet t =>
    match vs, hv with
    | [a, i], .cons ha (.cons hi .nil) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      obtain ⟨i, rfl⟩ := hi.int_inv
      simp only [arrStep, Value.ops, ValOps.asInt, Value.asLit, Value.asArr, Option.bind_some, Lit.getInt]
      split
      · next h => exact .ret (hxs _ (mem_toList_getElem h.2)) hk
      · trivial
  case arrSet t =>
    match vs, hv with
    | [a, i, x], .cons ha (.cons hi (.cons hx .nil)) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      obtain ⟨i, rfl⟩ := hi.int_inv
      simp only [arrStep, Value.ops, ValOps.asInt, Value.asLit, Value.asArr, Option.bind_some, Lit.getInt]
      split
      · refine .ret (.arr fun v hv => ?_) hk
        rw [Array.toList_set] at hv
        rcases List.mem_or_eq_of_mem_set hv with h | h
        · exact hxs _ h
        · rw [h]; exact hx
      · trivial
  case arrPush t =>
    match vs, hv with
    | [a, x], .cons ha (.cons hx .nil) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      refine .ret (.arr fun v hv => ?_) hk
      simp only [Array.toList_push, List.mem_append, List.mem_singleton] at hv
      rcases hv with h | h
      · exact hxs _ h
      · rw [h]; exact hx
  case arrSlice t =>
    match vs, hv with
    | [a, o, n], .cons ha (.cons ho (.cons hn .nil)) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      obtain ⟨o, rfl⟩ := ho.int_inv
      obtain ⟨n, rfl⟩ := hn.int_inv
      simp only [arrStep, Value.ops, ValOps.asInt, Value.asLit, Value.asArr, Option.bind_some, Lit.getInt]
      split
      · refine .ret (.arr fun v hv => ?_) hk
        simp only [Array.toList_extract, List.extract] at hv
        exact hxs _ (List.mem_of_mem_drop (List.mem_of_mem_take hv))
      · trivial
  case arrFold t s =>
    match vs, hv with
    | [a, init, f], .cons ha (.cons hi (.cons hf .nil)) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      simp only [arrStep, Value.ops, Value.asArr]
      split
      · next h =>
        exact call2_safe (dts := [.array t, .arrow s [] (.arrow t [] s), .int]) hf hi
          (hxs _ (mem_toList_getElem h)) rfl (.cons (.arr hxs) (.cons hf (.cons .lit .nil))) hk
      · exact .ret hi hk
  case arrFoldK t s =>
    match vs, hv with
    | [a, f, i, acc], .cons ha (.cons hf (.cons hi (.cons hacc .nil))) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      obtain ⟨i, rfl⟩ := hi.int_inv
      simp only [arrStep, Value.ops, ValOps.asInt, Value.asLit, Value.asArr, Option.bind_some, Lit.getInt]
      split
      · split
        · next h =>
          exact call2_safe (dts := [.array t, .arrow s [] (.arrow t [] s), .int]) hf hacc
            (hxs _ (mem_toList_getElem h)) rfl (.cons (.arr hxs) (.cons hf (.cons .lit .nil))) hk
        · exact .ret hacc hk
      · trivial
  case arrMap t s =>
    match vs, hv with
    | [a, f], .cons ha (.cons hf .nil) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      simp only [arrStep, Value.ops, Value.asArr]
      split
      · next h =>
        refine call1_safe (dts := [.array t, .arrow t [] s, .int, .array s]) hf
          (hxs _ (mem_toList_getElem h)) rfl (.cons (.arr hxs) (.cons hf (.cons .lit (.cons (.arr ?_) .nil)))) hk
        simp [Array.emptyWithCapacity_eq]
      · exact .ret (.arr (by simp)) hk
  case arrMapK t s =>
    match vs, hv with
    | [a, f, i, out, y], .cons ha (.cons hf (.cons hi (.cons ho (.cons hy .nil)))) =>
      obtain ⟨xs, rfl, hxs⟩ := ha.array_inv
      obtain ⟨i, rfl⟩ := hi.int_inv
      obtain ⟨ys, rfl, hys⟩ := ho.array_inv
      have hp : ValTy P (.arr (ys.push y)) (.array s) := .arr fun v hv => by
        simp only [Array.toList_push, List.mem_append, List.mem_singleton] at hv
        rcases hv with h | h
        · exact hys _ h
        · rw [h]; exact hy
      simp only [arrStep, Value.ops, ValOps.asInt, Value.asLit, Value.asArr, Option.bind_some, Lit.getInt]
      split
      · split
        · next h =>
          exact call1_safe (dts := [.array t, .arrow t [] s, .int, .array s]) hf
            (hxs _ (mem_toList_getElem h)) rfl (.cons (.arr hxs) (.cons hf (.cons .lit (.cons hp .nil)))) hk
        · exact .ret hp hk
      · trivial

theorem primFinish_safe {vs : List Value} (hv : ValsTy P vs p.sig.1) (hk : StackTy P E k p.sig.2 R) :
    StepOk P E R (primFinish p vs k) := by
  unfold primFinish
  cases hop : p.arrOp? with
  | some op => exact arr_safe hop hv hk
  | none =>
    obtain ⟨ls, hls⟩ := mapM_asLit hv (Prim.sig_base p hop)
    simp only
    rw [hls]
    simp only
    split
    · next l hl => exact .ret (by rw [← Prim.eval_ty p ls l hl]; exact .lit) hk
    · trivial

theorem con_eval_safe {args : List Expr} (henv : ValsTy P env Γ) (ht : P.type? t = some td)
    (hc : td.ctors[k]? = some c) (hargs : HasTypes P Γ E args (c.inst targs))
    (hk : StackTy P E K (.adt t targs) R) : StepOk P E R (step P (.eval (.con t targs k args) env K)) := by
  cases args with
  | nil =>
    have := hargs.nil_inv
    exact .ret (.con ht hc (by rw [this]; exact .nil)) hk
  | cons a rest =>
    obtain ⟨τ, τs', heq, ha, hrest⟩ := hargs.cons_inv
    exact .eval henv ha (.cons (.conArgs ht hc (dts := []) (by simpa using heq) .nil henv hrest) hk)

theorem prim_eval_safe {args : List Expr} (henv : ValsTy P env Γ) (hargs : HasTypes P Γ E args p.sig.1)
    (hk : StackTy P E K p.sig.2 R) : StepOk P E R (step P (.eval (.prim p args) env K)) := by
  cases args with
  | nil =>
    have h0 := hargs.nil_inv
    exact primFinish_safe (by rw [h0]; exact .nil) hk
  | cons a rest =>
    obtain ⟨τ, τs', heq, ha, hrest⟩ := hargs.cons_inv
    exact .eval henv ha (.cons (.primArgs (dts := []) (by simpa using heq) .nil henv hrest) hk)

theorem conArgs_ret_safe {rest : List Expr} (hv : ValTy P v A) (ht : P.type? t = some td)
    (hc : td.ctors[k]? = some c) (heq : c.inst targs = dts ++ A :: rts)
    (hdone : ValsTy P done.reverse dts) (henv : ValsTy P env Γ) (hrest : HasTypes P Γ E rest rts)
    (hk : StackTy P E K (.adt t targs) R) :
    StepOk P E R (step P (.ret v (.conArgs t k done env rest :: K))) := by
  cases rest with
  | nil =>
    have h0 := hrest.nil_inv
    subst h0
    simp only [step]
    refine .ret (.con ht hc ?_) hk
    rw [heq, List.reverse_cons]
    exact forall2_append hdone (.cons hv .nil)
  | cons a rest' =>
    obtain ⟨τ, τs', heq', ha, hrest'⟩ := hrest.cons_inv
    subst heq'
    simp only [step]
    refine .eval henv ha (.cons (.conArgs ht hc (dts := dts ++ [A]) (by simp [heq]) ?_ henv hrest') hk)
    rw [List.reverse_cons]
    exact forall2_append hdone (.cons hv .nil)

theorem primArgs_ret_safe {rest : List Expr} (hv : ValTy P v A) (heq : p.sig.1 = dts ++ A :: rts)
    (hdone : ValsTy P done.reverse dts) (henv : ValsTy P env Γ) (hrest : HasTypes P Γ E rest rts)
    (hk : StackTy P E K p.sig.2 R) :
    StepOk P E R (step P (.ret v (.primArgs p done env rest :: K))) := by
  cases rest with
  | nil =>
    have h0 := hrest.nil_inv
    subst h0
    simp only [step]
    refine primFinish_safe ?_ hk
    rw [heq, List.reverse_cons]
    exact forall2_append hdone (.cons hv .nil)
  | cons a rest' =>
    obtain ⟨τ, τs', heq', ha, hrest'⟩ := hrest.cons_inv
    subst heq'
    simp only [step]
    refine .eval henv ha (.cons (.primArgs (dts := dts ++ [A]) (by simp [heq]) ?_ henv hrest') hk)
    rw [List.reverse_cons]
    exact forall2_append hdone (.cons hv .nil)

theorem step_safe (hP : P.WellTyped) (h : ConfigTy P E c R) : StepOk P E R (step P c) := by
  cases h with
  | eval henv he hk =>
    cases he with
    | var hi =>
      obtain ⟨v, hv, hvt⟩ := forall2_getElem? henv hi
      simp only [step, hv]; exact .ret hvt hk
    | lit => exact .ret .lit hk
    | fn hb => exact .ret (.clo henv hb) hk
    | app hf ha hL => exact .eval henv hf (.cons (.appArg henv ha hL) hk)
    | letE hv hb => exact .eval henv hv (.cons (.letBody henv hb) hk)
    | ref hd _ =>
      simp only [step, hd]
      rename_i targs _
      have hb := (hP.def_typed _ _ hd).substTy hP targs
      exact .eval .nil (hb.weaken (List.nil_subset _)) hk
    | con ht _ hc hargs => exact con_eval_safe henv ht hc hargs hk
    | case hs ht ha => exact .eval henv hs (.cons (.caseAlts henv ht ha) hk)
    | prim hargs => exact prim_eval_safe henv hargs hk
    | ite hc ht he => exact .eval henv hc (.cons (.iteBranch henv ht he) hk)
    | perform hop hsig ha => exact .eval henv ha (.cons (.performArg hop hsig) hk)
    | fail => trivial
  | ret hv hk =>
    cases hk with
    | nil => exact hv
    | cons hf hk =>
      cases hf with
      | appArg henv ha hL => exact .eval henv ha (.cons (.appFun hv hL) hk)
      | appFun hf hL =>
        obtain ⟨cenv, Γ', body, rfl, hcenv, hbody⟩ := hf.arrow_inv
        exact .eval (.cons hv (.cons hf hcenv)) (hbody.weaken hL) hk
      | letBody henv hb => exact .eval (.cons hv henv) hb hk
      | conArgs ht hc heq hdone henv hrest => exact conArgs_ret_safe hv ht hc heq hdone henv hrest hk
      | caseAlts henv ht ha =>
        rename_i _ targs
        obtain ⟨k', vs, td', ctor, rfl, ht', hc, hvs⟩ := hv.adt_inv
        rw [ht] at ht'; cases ht'
        obtain ⟨alt, halt, haltt⟩ := ha.get (c := k') (fs := ctor.inst targs) (by simp [hc])
        simp only [step, halt]
        exact .eval (forall2_append (forall2_reverse hvs) henv) haltt hk
      | primArgs heq hdone henv hrest => exact primArgs_ret_safe hv heq hdone henv hrest hk
      | iteBranch henv ht he =>
        obtain ⟨b, rfl⟩ := hv.bool_inv
        cases b
        · exact .eval henv he hk
        · exact .eval henv ht hk
      | performArg hop hsig => exact ⟨hop, _, hsig, hv, hk⟩

/-! ## Fuel-bounded execution -/

/-- What an execution of a configuration of result type `R` may end in. -/
def OutcomeOk (P : Program) (E : List EffId) (R : Ty) : Outcome → Prop
  | .value v => ValTy P v R
  | .request op v k => op ∈ E ∧ ∃ sig, P.eff? op = some sig ∧ ValTy P v sig.arg ∧ StackTy P E k sig.res R
  | .failed _ => True
  | .stuck _ => False
  | .exhausted c => ConfigTy P E c R

/-- Type safety of fuel-bounded execution: never stuck, results well typed,
effect requests confined to `E`, exhaustion resumable. -/
theorem run_safe (hP : P.WellTyped) : ∀ (fuel : Nat) {c : Config},
    ConfigTy P E c R → OutcomeOk P E R (run P fuel c).1
  | 0, _, h => h
  | fuel + 1, c, h => by
    have hs := step_safe hP h
    simp only [run]
    revert hs
    cases step P c with
    | next c' => intro hs; exact run_safe hP fuel hs
    | done v => intro hs; exact hs
    | request op v k => intro hs; exact hs
    | failed m => intro _; trivial
    | stuck w => intro hs; exact hs.elim

/-- Resuming a suspended well-typed machine with a well-typed response yields
a well-typed configuration. -/
theorem resume_safe (hk : StackTy P E k τ R) (hr : ValTy P r τ) : ConfigTy P E (resume k r) R :=
  .ret hr hk

theorem start_safe (h : HasType P [] E e R) : ConfigTy P E (Config.start e) R :=
  .eval .nil h .nil

/-- Pure computation isolation: a program typed with no permitted effects never
issues an effect request, under any fuel. -/
theorem pure_no_request (hP : P.WellTyped) (h : HasType P [] [] e R) (fuel : Nat) :
    ∀ op v k, (run P fuel (Config.start e)).1 ≠ .request op v k := by
  intro op v k heq
  have := run_safe hP fuel (start_safe h)
  rw [heq] at this
  exact List.not_mem_nil this.1

end Noema

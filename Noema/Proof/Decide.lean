import Noema.Proof.Prop
/-!
# Verified decision procedure for the finite fragment

`checkDecide P fuel env p` returns a `DVerdict` for a proposition:

* `holds e` runs `e` with `fuel`: `true` proves it; any other *final* outcome
  (another value, failure, stuck, an effect request) disproves it, because
  final outcomes are unique (`run_final_unique`); fuel exhaustion is
  `unresolved`, never a verdict.
* `all ty body` enumerates the values of a *finite* type (`enumTy`) and checks
  `body` at each; non-finite types make it `unresolved`.
* `imp` / `and` combine verdicts by the truth tables of the connectives.
* `obsEq a b` is decided only when both sides purely run to values within the
  fuel: equal observations that are first order prove it, different
  observations disprove it; everything else is `unresolved` (conservative).

Finite types are `bool`, `unit` and algebraic types all of whose constructor
fields (after instantiation) are finite, up to the nesting limit `enumDepth`.
`int`, `str`, `u64`, function types, type variables, unknown types, and
recursive types (which always exceed the nesting limit) are rejected with a
reason.

Guarantees: `checkDecide_sound`, `checkDecide_refute`; the enumeration is
sound and complete (`enumTy_sound`, `enumTy_complete`, and the requested form
`enumerate_complete`).
-/
namespace Noema

/-! ## Determinism of `run` -/

def Outcome.isExhausted : Outcome → Bool
  | .exhausted _ => true
  | _ => false

/-- A final (non-exhausted) outcome is unchanged by more fuel. -/
theorem run_final_mono (P : Program) (n k : Nat) (c : Config)
    (h : (run P n c).1.isExhausted = false) : run P (n + k) c = run P n c := by
  rw [run_add]
  rcases hr : run P n c with ⟨o, s⟩
  rw [hr] at h
  cases o <;> simp_all [Outcome.isExhausted]

/-- Final outcomes are unique across fuels. -/
theorem run_final_unique (P : Program) (c : Config) (n m : Nat)
    (hn : (run P n c).1.isExhausted = false) (hm : (run P m c).1.isExhausted = false) :
    (run P n c).1 = (run P m c).1 := by
  have e₁ := run_final_mono P n m c hn
  have e₂ := run_final_mono P m n c hm
  rw [Nat.add_comm] at e₂
  rw [← e₁, e₂]

/-! ## Enumeration of finite types -/

/-- All combinations: one element of `xs` in front of each list of `yss`. -/
def productCons (xs : List Value) (yss : List (List Value)) : List (List Value) :=
  xs.flatMap fun x => yss.map (x :: ·)

/-- Enumerate all field tuples, given an enumerator `f` for single types. -/
def enumFields (f : Ty → Except String (List Value)) : List Ty → Except String (List (List Value))
  | [] => .ok [[]]
  | ty :: tys =>
    match f ty, enumFields f tys with
    | .ok xs, .ok yss => .ok (productCons xs yss)
    | .error e, _ => .error e
    | _, .error e => .error e

/-- Enumerate the values of constructors `k, k+1, …` of type `t`. -/
def enumCtors (f : Ty → Except String (List Value)) (t : TypeId) (targs : List Ty) :
    Nat → List CtorDecl → Except String (List Value)
  | _, [] => .ok []
  | k, c :: cs =>
    match enumFields f (c.inst targs), enumCtors f t targs (k + 1) cs with
    | .ok vss, .ok rest => .ok (vss.map (Value.con t k) ++ rest)
    | .error e, _ => .error e
    | _, .error e => .error e

/-- Enumerate all values of a finite type; `depth` bounds algebraic nesting. -/
def enumTy (P : Program) : Nat → Ty → Except String (List Value)
  | _, .bool => .ok [.lit (.bool true), .lit (.bool false)]
  | _, .unit => .ok [.lit .unit]
  | _, .int => .error "int is not a finite type"
  | _, .str => .error "str is not a finite type"
  | _, .u64 => .error "u64 is not enumerable (2^64 values)"
  | _, .u8 | _, .u16 | _, .u32 | _, .i32 | _, .i64 | _, .i8 | _, .i16 | _, .u128 | _, .i128 =>
    .error "fixed-width integer types are not enumerated"
  | _, .char => .error "char is not enumerated"
  | _, .f32 | _, .f64 => .error "floating-point types are not enumerated"
  | _, .bytes => .error "bytes is not a finite type"
  | _, .array _ => .error "array types are not finite types"
  | _, .tvar _ => .error "a type variable is not a finite type"
  | _, .arrow _ _ _ => .error "function types are not finite types"
  | 0, .adt t _ => .error s!"type {t}: nesting limit reached (recursive types are not finite)"
  | d + 1, .adt t targs =>
    match P.type? t with
    | none => .error s!"unknown type {t}"
    | some td => enumCtors (enumTy P d) t targs 0 td.ctors

/-- Nesting limit used by the decision procedure. -/
def enumDepth : Nat := 32

/-- All values of a finite type (or why the type is not finite). -/
def enumerate (P : Program) (ty : Ty) : Except String (List Value) := enumTy P enumDepth ty

/-! ### Soundness and completeness of the enumeration -/

theorem mem_productCons {xs : List Value} {yss : List (List Value)} {vs : List Value} :
    vs ∈ productCons xs yss ↔ ∃ x ∈ xs, ∃ ys ∈ yss, vs = x :: ys := by
  simp only [productCons, List.mem_flatMap, List.mem_map]
  constructor
  · rintro ⟨x, hx, ys, hys, rfl⟩; exact ⟨x, hx, ys, hys, rfl⟩
  · rintro ⟨x, hx, ys, hys, rfl⟩; exact ⟨x, hx, ys, hys, rfl⟩

theorem enumFields_sound {P : Program} {f : Ty → Except String (List Value)}
    (hf : ∀ ty xs, f ty = .ok xs → ∀ v ∈ xs, ValTy P v ty) :
    ∀ (tys : List Ty) (vss : List (List Value)), enumFields f tys = .ok vss →
      ∀ vs ∈ vss, ValsTy P vs tys
  | [], vss, h, vs, hvs => by
    simp [enumFields] at h; subst h; simp at hvs; subst hvs; exact .nil
  | ty :: tys, vss, h, vs, hvs => by
    simp only [enumFields] at h
    split at h
    · next xs yss hx hy =>
      cases h
      obtain ⟨x, hxm, ys, hys, rfl⟩ := mem_productCons.1 hvs
      exact .cons (hf ty xs hx x hxm) (enumFields_sound hf tys yss hy ys hys)
    · cases h
    · cases h

theorem enumFields_complete {P : Program} {f : Ty → Except String (List Value)}
    (hf : ∀ ty xs v, f ty = .ok xs → ValTy P v ty → v ∈ xs) :
    ∀ {tys : List Ty} {vs : List Value} {vss : List (List Value)}, enumFields f tys = .ok vss →
      ValsTy P vs tys → vs ∈ vss
  | [], _, vss, h, hvs => by
    cases hvs; simp [enumFields] at h; subst h; simp
  | ty :: tys, _, vss, h, .cons hv hvs => by
    simp only [enumFields] at h
    split at h
    · next xs yss hx hy =>
      cases h
      exact mem_productCons.2 ⟨_, hf ty xs _ hx hv, _, enumFields_complete hf hy hvs, rfl⟩
    · cases h
    · cases h

theorem enumCtors_sound {P : Program} {f : Ty → Except String (List Value)}
    (hf : ∀ ty xs, f ty = .ok xs → ∀ v ∈ xs, ValTy P v ty) (t : TypeId) (targs : List Ty) :
    ∀ (k : Nat) (cs : List CtorDecl) (xs : List Value), enumCtors f t targs k cs = .ok xs →
      ∀ v ∈ xs, ∃ i c vs, cs[i]? = some c ∧ v = .con t (k + i) vs ∧ ValsTy P vs (c.inst targs)
  | _, [], xs, h, v, hv => by simp [enumCtors] at h; subst h; simp at hv
  | k, c :: cs, xs, h, v, hv => by
    simp only [enumCtors] at h
    split at h
    · next vss rest hvss hrest =>
      cases h
      rcases List.mem_append.1 hv with hv | hv
      · obtain ⟨vs, hvs, rfl⟩ := List.mem_map.1 hv
        exact ⟨0, c, vs, rfl, rfl, enumFields_sound hf _ vss hvss vs hvs⟩
      · obtain ⟨i, c', vs, hi, rfl, hvs⟩ := enumCtors_sound hf t targs (k + 1) cs rest hrest v hv
        exact ⟨i + 1, c', vs, by simpa using hi, by simp [Nat.add_assoc, Nat.add_comm 1 i], hvs⟩
    · cases h
    · cases h

theorem enumCtors_complete {P : Program} {f : Ty → Except String (List Value)}
    (hf : ∀ ty xs v, f ty = .ok xs → ValTy P v ty → v ∈ xs) (t : TypeId) (targs : List Ty) :
    ∀ (k : Nat) (cs : List CtorDecl) (xs : List Value) (i : Nat) (c : CtorDecl) (vs : List Value),
      enumCtors f t targs k cs = .ok xs → cs[i]? = some c → ValsTy P vs (c.inst targs) →
      Value.con t (k + i) vs ∈ xs
  | _, [], _, _, _, _, _, hi, _ => by simp at hi
  | k, c :: cs, xs, i, c', vs, h, hi, hvs => by
    simp only [enumCtors] at h
    split at h
    · next vss rest hvss hrest =>
      cases h
      cases i with
      | zero =>
        simp at hi; subst hi
        exact List.mem_append_left _ (List.mem_map.2 ⟨vs, enumFields_complete hf hvss hvs, rfl⟩)
      | succ i =>
        simp at hi
        have := enumCtors_complete hf t targs (k + 1) cs rest i c' vs hrest hi hvs
        rw [Nat.add_right_comm] at this
        exact List.mem_append_right _ this
    · cases h
    · cases h

theorem enumTy_sound (P : Program) :
    ∀ (d : Nat) (ty : Ty) (xs : List Value), enumTy P d ty = .ok xs → ∀ v ∈ xs, ValTy P v ty
  | d, .bool, xs, h, v, hv => by
    simp [enumTy] at h; subst h
    simp at hv
    rcases hv with rfl | rfl
    · exact ValTy.lit (l := .bool true)
    · exact ValTy.lit (l := .bool false)
  | d, .unit, xs, h, v, hv => by
    simp [enumTy] at h; subst h; simp at hv; subst hv; exact ValTy.lit (l := .unit)
  | _, .int, _, h, _, _ | _, .str, _, h, _, _ | _, .u64, _, h, _, _ | _, .tvar _, _, h, _, _
  | _, .u8, _, h, _, _ | _, .u16, _, h, _, _ | _, .u32, _, h, _, _ | _, .i32, _, h, _, _
  | _, .i64, _, h, _, _ | _, .f32, _, h, _, _ | _, .f64, _, h, _, _ | _, .bytes, _, h, _, _
  | _, .i8, _, h, _, _ | _, .i16, _, h, _, _ | _, .u128, _, h, _, _ | _, .i128, _, h, _, _
  | _, .char, _, h, _, _
  | _, .array _, _, h, _, _
  | _, .arrow _ _ _, _, h, _, _ | 0, .adt _ _, _, h, _, _ => by simp [enumTy] at h
  | d + 1, .adt t targs, xs, h, v, hv => by
    simp only [enumTy] at h
    split at h
    · cases h
    · next td htd =>
      obtain ⟨i, c, vs, hi, rfl, hvs⟩ :=
        enumCtors_sound (enumTy_sound P d) t targs 0 td.ctors xs h v hv
      rw [Nat.zero_add]
      exact .con htd hi hvs

theorem enumTy_complete (P : Program) :
    ∀ (d : Nat) (ty : Ty) (xs : List Value) (v : Value), enumTy P d ty = .ok xs → ValTy P v ty → v ∈ xs
  | d, .bool, xs, v, h, hv => by
    simp [enumTy] at h; subst h
    obtain ⟨b, rfl⟩ := hv.bool_inv
    cases b <;> simp
  | d, .unit, xs, v, h, hv => by
    simp [enumTy] at h; subst h
    obtain ⟨l, rfl, hl⟩ := hv.base rfl
    cases l <;> simp [Lit.ty] at hl
    simp
  | _, .int, _, _, h, _ | _, .str, _, _, h, _ | _, .u64, _, _, h, _ | _, .tvar _, _, _, h, _
  | _, .u8, _, _, h, _ | _, .u16, _, _, h, _ | _, .u32, _, _, h, _ | _, .i32, _, _, h, _
  | _, .i64, _, _, h, _ | _, .f32, _, _, h, _ | _, .f64, _, _, h, _ | _, .bytes, _, _, h, _
  | _, .i8, _, _, h, _ | _, .i16, _, _, h, _ | _, .u128, _, _, h, _ | _, .i128, _, _, h, _
  | _, .char, _, _, h, _
  | _, .array _, _, _, h, _
  | _, .arrow _ _ _, _, _, h, _ | 0, .adt _ _, _, _, h, _ => by simp [enumTy] at h
  | d + 1, .adt t targs, xs, v, h, hv => by
    simp only [enumTy] at h
    split at h
    · cases h
    · next td htd =>
      obtain ⟨k, vs, td', c, rfl, htd', hc, hvs⟩ := hv.adt_inv
      rw [htd] at htd'; cases htd'
      have := enumCtors_complete (fun ty xs v => enumTy_complete P d ty xs v) t targs 0 td.ctors
        xs k c vs h hc hvs
      rwa [Nat.zero_add] at this

/-- Every value of a finite type is enumerated. -/
theorem enumerate_complete {P : Program} {ty : Ty} {vs : List Value} {v : Value}
    (h : enumerate P ty = .ok vs) (hv : ValTy P v ty) : v ∈ vs :=
  enumTy_complete P enumDepth ty vs v h hv

/-- Every enumerated value has the type. -/
theorem enumerate_sound {P : Program} {ty : Ty} {vs : List Value} {v : Value}
    (h : enumerate P ty = .ok vs) (hv : v ∈ vs) : ValTy P v ty :=
  enumTy_sound P enumDepth ty vs h v hv

/-! ## The decision procedure -/

inductive DVerdict where
  | proven
  | disproven
  | unresolved
  deriving Repr, Inhabited, DecidableEq

/-- DVerdict for `holds` from the outcome of one fuel-bounded run. -/
def holdsVerdict : Outcome → DVerdict
  | .value (.lit (.bool true)) => .proven
  | .exhausted _ => .unresolved
  | _ => .disproven

theorem holdsVerdict_proven {o : Outcome} (h : holdsVerdict o = .proven) :
    o = .value (.lit (.bool true)) := by
  unfold holdsVerdict at h
  split at h
  · rfl
  · cases h
  · cases h

theorem holdsVerdict_disproven {o : Outcome} (h : holdsVerdict o = .disproven) :
    o.isExhausted = false ∧ o ≠ .value (.lit (.bool true)) := by
  refine ⟨?_, ?_⟩
  · cases o <;> simp_all [holdsVerdict, Outcome.isExhausted]
  · rintro rfl; simp [holdsVerdict] at h

def andVerdict : DVerdict → DVerdict → DVerdict
  | .proven, .proven => .proven
  | .disproven, _ => .disproven
  | _, .disproven => .disproven
  | _, _ => .unresolved

def impVerdict : DVerdict → DVerdict → DVerdict
  | .disproven, _ => .proven
  | _, .proven => .proven
  | .proven, .disproven => .disproven
  | _, _ => .unresolved

/-- Decide a proposition in the finite fragment with the given fuel. -/
def checkDecide (P : Program) (fuel : Nat) : List Value → PropExpr → DVerdict
  | env, .holds e => holdsVerdict (run P fuel (.eval e env [])).1
  | env, .all ty body =>
    match enumerate P ty with
    | .error _ => .unresolved
    | .ok vs =>
      if vs.all (fun v => checkDecide P fuel (v :: env) body == .proven) then .proven
      else if vs.any (fun v => checkDecide P fuel (v :: env) body == .disproven) then .disproven
      else .unresolved
  | env, .obsEq a b =>
    match (run P fuel (.eval a env [])).1, (run P fuel (.eval b env [])).1 with
    | .value v₁, .value v₂ =>
      if v₁.observe = v₂.observe then
        (if v₁.observe.firstOrder then .proven else .unresolved)
      else .disproven
    | _, _ => .unresolved
  | env, .imp a b => impVerdict (checkDecide P fuel env a) (checkDecide P fuel env b)
  | env, .and a b => andVerdict (checkDecide P fuel env a) (checkDecide P fuel env b)

theorem andVerdict_cases {a b : DVerdict} :
    (andVerdict a b = .proven → a = .proven ∧ b = .proven) ∧
    (andVerdict a b = .disproven → a = .disproven ∨ b = .disproven) := by
  cases a <;> cases b <;> simp [andVerdict]

theorem impVerdict_cases {a b : DVerdict} :
    (impVerdict a b = .proven → a = .disproven ∨ b = .proven) ∧
    (impVerdict a b = .disproven → a = .proven ∧ b = .disproven) := by
  cases a <;> cases b <;> simp [impVerdict]

/-- Soundness and refutation soundness together, by induction on the
proposition. -/
theorem checkDecide_correct (P : Program) (fuel : Nat) :
    ∀ (p : PropExpr) (env : List Value),
      (checkDecide P fuel env p = .proven → p.denote P env) ∧
      (checkDecide P fuel env p = .disproven → ¬ p.denote P env)
  | .holds e, env => by
    simp only [checkDecide, PropExpr.denote]
    refine ⟨fun h => ⟨fuel, holdsVerdict_proven h⟩, fun h => ?_⟩
    rintro ⟨n, hn⟩
    obtain ⟨hfin, hne⟩ := holdsVerdict_disproven h
    have hn' : (run P n (.eval e env [])).1.isExhausted = false := by
      rw [hn]; rfl
    exact hne ((run_final_unique P _ fuel n hfin hn').trans hn)
  | .all ty body, env => by
    simp only [checkDecide, PropExpr.denote]
    split
    · simp
    · next vs hvs =>
      have ih := fun v => checkDecide_correct P fuel body (v :: env)
      refine ⟨fun h => ?_, fun h => ?_⟩
      · split at h
        · next hall =>
          intro v hv
          have := List.all_eq_true.1 hall v (enumerate_complete hvs hv)
          exact (ih v).1 (by simpa using this)
        · split at h <;> cases h
      · split at h
        · cases h
        · split at h
          · next hany =>
            obtain ⟨v, hvm, hv⟩ := List.any_eq_true.1 hany
            intro hall
            exact (ih v).2 (by simpa using hv) (hall v (enumerate_sound hvs hvm))
          · cases h
  | .obsEq a b, env => by
    simp only [checkDecide, PropExpr.denote]
    split
    · next v₁ v₂ h₁ h₂ =>
      refine ⟨fun h => ?_, fun h => ?_⟩
      · split at h
        · next heq => exact cobsEq_of_run_values h₁ h₂ heq
        · cases h
      · split at h
        · split at h <;> cases h
        · next hne => exact not_cobsEq_of_run_values h₁ h₂ hne
    · simp
  | .imp a b, env => by
    simp only [checkDecide, PropExpr.denote]
    have iha := checkDecide_correct P fuel a env
    have ihb := checkDecide_correct P fuel b env
    refine ⟨fun h => ?_, fun h => ?_⟩
    · rcases impVerdict_cases.1 h with h | h
      · exact fun ha => absurd ha (iha.2 h)
      · exact fun _ => ihb.1 h
    · obtain ⟨ha, hb⟩ := impVerdict_cases.2 h
      exact fun himp => ihb.2 hb (himp (iha.1 ha))
  | .and a b, env => by
    simp only [checkDecide, PropExpr.denote]
    have iha := checkDecide_correct P fuel a env
    have ihb := checkDecide_correct P fuel b env
    refine ⟨fun h => ?_, fun h => ?_⟩
    · obtain ⟨ha, hb⟩ := andVerdict_cases.1 h
      exact ⟨iha.1 ha, ihb.1 hb⟩
    · rcases andVerdict_cases.2 h with h | h
      · exact fun hab => iha.2 h hab.1
      · exact fun hab => ihb.2 h hab.2

theorem checkDecide_sound {P : Program} {fuel : Nat} {env : List Value} {p : PropExpr}
    (h : checkDecide P fuel env p = .proven) : p.denote P env :=
  (checkDecide_correct P fuel p env).1 h

theorem checkDecide_refute {P : Program} {fuel : Nat} {env : List Value} {p : PropExpr}
    (h : checkDecide P fuel env p = .disproven) : ¬ p.denote P env :=
  (checkDecide_correct P fuel p env).2 h

end Noema

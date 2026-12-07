import Noema.Core.Typing
import Noema.Graph.Object
import Noema.Tool.Wf
import Noema.Gate.Wf
/-!
# Verified type checker

`Check.infer P Γ E e` decides the kernel relation `HasType P Γ E e τ`
(`Noema.Core.Typing`):

* `Check.infer_sound`: every type `infer` returns is derivable;
* `Check.infer_complete`: every derivable type is the one `infer` returns, for
  expressions without an empty `case` (`Expr.noEmptyCase`);
* `Check.hasType_unique`: on that fragment typing is unique.

## The empty `case`

`HasType.case` gives `case s []` (a scrutinee of a type with no
constructors) *every* type `τ`, because `AltsTy.nil` leaves `τ` free.  Such an
expression has no unique type, so `infer` rejects it with `Diag.emptyCase`.
That is sound (rejecting is always sound) and the completeness theorem is
stated, honestly, for exactly the fragment the checker decides: expressions
for which `Expr.noEmptyCase` holds.  `Expr` itself is unchanged.

## Programs

`Check.checkSnapshot` checks every effect signature and every definition body
of a snapshot and reports *all* failing objects;
`Check.checkSnapshot_ok` shows success implies `Program.WellTyped`.
`Check.wfSnapshot` adds diagnostics-only well-formedness checks (type
variables in range, algebraic types exist with the right arity); type safety
does not depend on them.
-/
namespace Noema

/-! ## Fragment decided by the checker -/

mutual
/-- No `case` in the expression has an empty list of alternatives. -/
def Expr.noEmptyCase : Expr → Bool
  | .var _ | .lit _ | .ref _ _ | .fail _ _ => true
  | .fn _ _ _ b => Expr.noEmptyCase b
  | .app f a => Expr.noEmptyCase f && Expr.noEmptyCase a
  | .letE v b => Expr.noEmptyCase v && Expr.noEmptyCase b
  | .con _ _ _ args => Expr.noEmptyCaseList args
  | .case s alts => !alts.isEmpty && Expr.noEmptyCase s && Expr.noEmptyCaseList alts
  | .prim _ args => Expr.noEmptyCaseList args
  | .ite c t e => Expr.noEmptyCase c && Expr.noEmptyCase t && Expr.noEmptyCase e
  | .perform _ a => Expr.noEmptyCase a
def Expr.noEmptyCaseList : List Expr → Bool
  | [] => true
  | e :: es => Expr.noEmptyCase e && Expr.noEmptyCaseList es
end

namespace Check

/-! ## Diagnostics -/

/-- Structured diagnostics.  `path` fields are short human-readable
descriptions of where in the expression the problem was found. -/
inductive Diag where
  /-- Variable index `index` in a context of `ctxLen` variables. -/
  | unboundVar (index ctxLen : Nat)
  | mismatch (expected actual : Ty) (path : String)
  | unknownDef (d : DefId)
  | unknownType (t : TypeId)
  | unknownEffect (op : EffId)
  /-- A definition referenced with the wrong number of type arguments. -/
  | defArity (d : DefId) (expected actual : Nat)
  /-- An algebraic type used with the wrong number of type arguments. -/
  | typeArity (t : TypeId) (expected actual : Nat)
  /-- Wrong number of arguments to a constructor or primitive. -/
  | argCount (path : String) (expected actual : Nat)
  | ctorOutOfRange (t : TypeId) (ctor count : Nat)
  /-- Number of `case` alternatives differs from the number of constructors. -/
  | altsCount (expected actual : Nat)
  /-- A `case` without alternatives has no unique type and is rejected. -/
  | emptyCase
  | effectNotPermitted (op : EffId) (permitted : List EffId)
  | latentNotSubset (latent permitted : List EffId)
  | notFunction (actual : Ty)
  | notAdt (actual : Ty)
  /-- An effect signature mentions a type variable. -/
  | effSigNotClosed (op : EffId)
  /-- Well-formedness: type variable `index` used where only `bound` are in scope. -/
  | tvarOutOfRange (index bound : Nat) (path : String)
  /-- A foreign function declaration or call whose signature is unusable:
  non-base types, an unknown foreign object, or a call signature that differs
  from the declaration's. -/
  | foreignSig (id : String) (why : String)
  /-- A `tool` declaration that is not well-formed (`Noema.Tool.ToolDecl.wf`). -/
  | toolDecl (id : String) (why : String)
  /-- A `primitive` declaration that is not admissible (shape of its type, or its fast
  implementation does not fit the declared type). -/
  | primitiveDecl (id : String) (why : String)
  /-- A `cmdschema` declaration that is not well-formed (`Noema.Gate.CmdSchemaDecl.wf`). -/
  | cmdSchemaDecl (id : String) (why : String)
  deriving Repr, Inhabited

/-! ## Latent-effect inclusion -/

/-- Boolean test for `L ⊆ E`. -/
def effSubset (L E : List EffId) : Bool := L.all fun x => E.contains x

theorem effSubset_iff {L E : List EffId} : effSubset L E = true ↔ L ⊆ E := by
  simp [effSubset, List.subset_def]

/-! ## The checker -/

mutual
/-- Infer the type of `e` in program `P`, context `Γ`, permitted effects `E`. -/
def infer (P : Program) (Γ : List Ty) (E : List EffId) : Expr → Except Diag Ty
  | .var i =>
    match Γ[i]? with
    | some τ => .ok τ
    | none => .error (.unboundVar i Γ.length)
  | .lit l => .ok l.ty
  | .fn dom L cod body =>
    match infer P (dom :: .arrow dom L cod :: Γ) L body with
    | .error d => .error d
    | .ok τ => if τ = cod then .ok (.arrow dom L cod) else .error (.mismatch cod τ "function body")
  | .app f a =>
    match infer P Γ E f with
    | .error d => .error d
    | .ok (.arrow A L B) =>
      match infer P Γ E a with
      | .error d => .error d
      | .ok τa =>
        if τa = A then
          if effSubset L E then .ok B else .error (.latentNotSubset L E)
        else .error (.mismatch A τa "function argument")
    | .ok τ => .error (.notFunction τ)
  | .letE v b =>
    match infer P Γ E v with
    | .error d => .error d
    | .ok A => infer P (A :: Γ) E b
  | .ref d targs =>
    match P.def? d with
    | none => .error (.unknownDef d)
    | some dd =>
      if targs.length = dd.params then .ok (dd.ty.subst targs)
      else .error (.defArity d dd.params targs.length)
  | .con t targs k args =>
    match P.type? t with
    | none => .error (.unknownType t)
    | some td =>
      if targs.length = td.arity then
        match td.ctors[k]? with
        | none => .error (.ctorOutOfRange t k td.ctors.length)
        | some c =>
          if args.length = (c.inst targs).length then
            match checkArgs P Γ E 0 args (c.inst targs) with
            | .error d => .error d
            | .ok () => .ok (.adt t targs)
          else .error (.argCount "constructor" (c.inst targs).length args.length)
      else .error (.typeArity t td.arity targs.length)
  | .case s alts =>
    match infer P Γ E s with
    | .error d => .error d
    | .ok (.adt t targs) =>
      match P.type? t with
      | none => .error (.unknownType t)
      | some td => inferAlts P Γ E 0 (td.ctors.map (·.inst targs)) alts
    | .ok τ => .error (.notAdt τ)
  | .prim p args =>
    if args.length = p.sig.1.length then
      match checkArgs P Γ E 0 args p.sig.1 with
      | .error d => .error d
      | .ok () => .ok p.sig.2
    else .error (.argCount "primitive" p.sig.1.length args.length)
  | .ite c t e =>
    match infer P Γ E c with
    | .error d => .error d
    | .ok τc =>
      if τc = .bool then
        match infer P Γ E t with
        | .error d => .error d
        | .ok τt =>
          match infer P Γ E e with
          | .error d => .error d
          | .ok τe => if τe = τt then .ok τt else .error (.mismatch τt τe "if else branch")
      else .error (.mismatch .bool τc "if condition")
  | .perform op a =>
    match P.eff? op with
    | none => .error (.unknownEffect op)
    | some sig =>
      if op ∈ E then
        match infer P Γ E a with
        | .error d => .error d
        | .ok τa => if τa = sig.arg then .ok sig.res else .error (.mismatch sig.arg τa "effect argument")
      else .error (.effectNotPermitted op E)
  | .fail τ _ => .ok τ
/-- Check arguments `es` against expected types `ts`; `k` is the position of
the first one (for diagnostics). -/
def checkArgs (P : Program) (Γ : List Ty) (E : List EffId) (k : Nat) :
    List Expr → List Ty → Except Diag Unit
  | [], [] => .ok ()
  | e :: es, t :: ts =>
    match infer P Γ E e with
    | .error d => .error d
    | .ok τ => if τ = t then checkArgs P Γ E (k + 1) es ts else .error (.mismatch t τ s!"argument {k}")
  | [], ts => .error (.argCount "arguments" (k + ts.length) k)
  | es, [] => .error (.argCount "arguments" k (k + es.length))
/-- The type of a non-empty list of `case` alternatives: alternative `k`
binds the fields `fs` of constructor `k`, all alternatives agree. -/
def inferAlts (P : Program) (Γ : List Ty) (E : List EffId) (k : Nat) :
    List (List Ty) → List Expr → Except Diag Ty
  | [], [] => .error .emptyCase
  | fs :: fss, a :: as =>
    match infer P (fs.reverse ++ Γ) E a with
    | .error d => .error d
    | .ok τ =>
      match checkAlts P Γ E (k + 1) fss as τ with
      | .error d => .error d
      | .ok () => .ok τ
  | [], as => .error (.altsCount k (k + as.length))
  | fss, [] => .error (.altsCount (k + fss.length) k)
/-- Check the remaining alternatives against the type `τ` of the first. -/
def checkAlts (P : Program) (Γ : List Ty) (E : List EffId) (k : Nat) :
    List (List Ty) → List Expr → Ty → Except Diag Unit
  | [], [], _ => .ok ()
  | fs :: fss, a :: as, τ =>
    match infer P (fs.reverse ++ Γ) E a with
    | .error d => .error d
    | .ok τ' => if τ' = τ then checkAlts P Γ E (k + 1) fss as τ
      else .error (.mismatch τ τ' s!"case alternative {k}")
  | [], as, _ => .error (.altsCount k (k + as.length))
  | fss, [], _ => .error (.altsCount (k + fss.length) k)
end

/-! ## Soundness -/

mutual
theorem infer_sound_aux (P : Program) : (e : Expr) → ∀ {Γ E τ},
    infer P Γ E e = .ok τ → HasType P Γ E e τ
  | .var i, Γ, E, τ, h => by
    simp only [infer] at h
    split at h <;> simp_all
    exact .var (by assumption)
  | .lit l, Γ, E, τ, h => by
    simp only [infer, Except.ok.injEq] at h; subst h; exact .lit
  | .fn dom L cod body, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i τb hb
      split at h
      · simp only [Except.ok.injEq] at h; subst h; subst_vars
        exact .fn (infer_sound_aux P body hb)
      · simp at h
  | .app f a, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i A L B hf
      split at h
      · simp at h
      · rename_i τa ha
        split at h
        · split at h
          · simp only [Except.ok.injEq] at h; subst h; subst_vars
            exact .app (infer_sound_aux P f hf) (infer_sound_aux P a ha)
              (effSubset_iff.mp (by assumption))
          · simp at h
        · simp at h
    · simp at h
  | .letE v b, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i A hv
      exact .letE (infer_sound_aux P v hv) (infer_sound_aux P b h)
  | .ref d targs, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i dd hd
      split at h
      · simp only [Except.ok.injEq] at h; subst h; exact .ref hd (by assumption)
      · simp at h
  | .con t targs k args, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i td ht
      split at h
      · split at h
        · simp at h
        · rename_i c hc
          split at h
          · split at h
            · simp at h
            · rename_i ha
              simp only [Except.ok.injEq] at h; subst h
              exact .con ht (by assumption) hc (checkArgs_sound P args ha)
          · simp at h
      · simp at h
  | .case s alts, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i t targs hs
      split at h
      · simp at h
      · rename_i td ht
        exact .case (infer_sound_aux P s hs) ht (inferAlts_sound P alts h)
    · simp at h
  | .prim p args, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · split at h
      · simp at h
      · rename_i ha
        simp only [Except.ok.injEq] at h; subst h
        exact .prim (checkArgs_sound P args ha)
    · simp at h
  | .ite c t e, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i τc hc
      split at h
      · split at h
        · simp at h
        · rename_i τt ht
          split at h
          · simp at h
          · rename_i τe he
            split at h
            · simp only [Except.ok.injEq] at h; subst h; subst_vars
              exact .ite (infer_sound_aux P c hc) (infer_sound_aux P t ht) (infer_sound_aux P e he)
            · simp at h
      · simp at h
  | .perform op a, Γ, E, τ, h => by
    simp only [infer] at h
    split at h
    · simp at h
    · rename_i sig hsig
      split at h
      · split at h
        · simp at h
        · rename_i τa ha
          split at h
          · simp only [Except.ok.injEq] at h; subst h; subst_vars
            exact .perform (by assumption) hsig (infer_sound_aux P a ha)
          · simp at h
      · simp at h
  | .fail ty m, Γ, E, τ, h => by
    simp only [infer, Except.ok.injEq] at h; subst h; exact .fail
theorem checkArgs_sound (P : Program) : (es : List Expr) → ∀ {Γ E k ts},
    checkArgs P Γ E k es ts = .ok () → HasTypes P Γ E es ts
  | [], Γ, E, k, ts, h => by
    cases ts
    · exact .nil
    · simp [checkArgs] at h
  | e :: es, Γ, E, k, ts, h => by
    cases ts with
    | nil => simp [checkArgs] at h
    | cons t ts =>
      simp only [checkArgs] at h
      split at h
      · simp at h
      · rename_i τ he
        split at h
        · subst_vars; exact .cons (infer_sound_aux P e he) (checkArgs_sound P es h)
        · simp at h
theorem inferAlts_sound (P : Program) : (as : List Expr) → ∀ {Γ E k fss τ},
    inferAlts P Γ E k fss as = .ok τ → AltsTy P Γ E fss as τ
  | [], Γ, E, k, fss, τ, h => by
    cases fss <;> simp [inferAlts] at h
  | a :: as, Γ, E, k, fss, τ, h => by
    cases fss with
    | nil => simp [inferAlts] at h
    | cons fs fss =>
      simp only [inferAlts] at h
      split at h
      · simp at h
      · rename_i τ' ha
        split at h
        · simp at h
        · rename_i hc
          simp only [Except.ok.injEq] at h; subst h
          exact .cons (infer_sound_aux P a ha) (checkAlts_sound P as hc)
theorem checkAlts_sound (P : Program) : (as : List Expr) → ∀ {Γ E k fss τ},
    checkAlts P Γ E k fss as τ = .ok () → AltsTy P Γ E fss as τ
  | [], Γ, E, k, fss, τ, h => by
    cases fss
    · exact .nil
    · simp [checkAlts] at h
  | a :: as, Γ, E, k, fss, τ, h => by
    cases fss with
    | nil => simp [checkAlts] at h
    | cons fs fss =>
      simp only [checkAlts] at h
      split at h
      · simp at h
      · rename_i τ' ha
        split at h
        · subst_vars; exact .cons (infer_sound_aux P a ha) (checkAlts_sound P as h)
        · simp at h
end

/-- Soundness: a type returned by the checker is derivable. -/
theorem infer_sound {P : Program} {Γ : List Ty} {E : List EffId} {e : Expr} {τ : Ty}
    (h : infer P Γ E e = .ok τ) : HasType P Γ E e τ :=
  infer_sound_aux P e h

theorem checkArgs_sound' {P : Program} {Γ : List Ty} {E : List EffId} {k : Nat}
    {es : List Expr} {ts : List Ty} (h : checkArgs P Γ E k es ts = .ok ()) : HasTypes P Γ E es ts :=
  checkArgs_sound P es h

theorem inferAlts_sound' {P : Program} {Γ : List Ty} {E : List EffId} {k : Nat}
    {fss : List (List Ty)} {as : List Expr} {τ : Ty}
    (h : inferAlts P Γ E k fss as = .ok τ) : AltsTy P Γ E fss as τ :=
  inferAlts_sound P as h

/-! ## Completeness -/

theorem _root_.Noema.HasTypes.length_eq : HasTypes P Γ E es ts → es.length = ts.length
  | .nil => rfl
  | .cons _ hs => by simp [hs.length_eq]

mutual
theorem infer_complete_aux : HasType P Γ E e τ → e.noEmptyCase = true → infer P Γ E e = .ok τ
  | .var h, _ => by simp [infer, h]
  | .lit, _ => by simp [infer]
  | .fn h, hn => by
    simp only [Expr.noEmptyCase] at hn
    simp [infer, infer_complete_aux h hn]
  | .app hf ha hL, hn => by
    simp only [Expr.noEmptyCase, Bool.and_eq_true] at hn
    simp [infer, infer_complete_aux hf hn.1, infer_complete_aux ha hn.2, effSubset_iff.mpr hL]
  | .letE hv hb, hn => by
    simp only [Expr.noEmptyCase, Bool.and_eq_true] at hn
    simp [infer, infer_complete_aux hv hn.1, infer_complete_aux hb hn.2]
  | .ref h1 h2, _ => by simp [infer, h1, h2]
  | .con h1 h2 h3 h4, hn => by
    simp only [Expr.noEmptyCase] at hn
    simp [infer, h1, h2, h3, h4.length_eq, checkArgs_complete h4 hn]
  | .case hs ht ha, hn => by
    simp only [Expr.noEmptyCase, Bool.and_eq_true, Bool.not_eq_true', List.isEmpty_eq_false_iff] at hn
    simp [infer, infer_complete_aux hs hn.1.2, ht, inferAlts_complete ha hn.1.1 hn.2]
  | .prim h, hn => by
    simp only [Expr.noEmptyCase] at hn
    simp [infer, h.length_eq, checkArgs_complete h hn]
  | .ite hc ht he, hn => by
    simp only [Expr.noEmptyCase, Bool.and_eq_true] at hn
    simp [infer, infer_complete_aux hc hn.1.1, infer_complete_aux ht hn.1.2,
      infer_complete_aux he hn.2]
  | .perform hop hsig ha, hn => by
    simp only [Expr.noEmptyCase] at hn
    simp [infer, hop, hsig, infer_complete_aux ha hn]
  | .fail, _ => by simp [infer]
theorem checkArgs_complete : HasTypes P Γ E es ts → Expr.noEmptyCaseList es = true →
    checkArgs P Γ E k es ts = .ok ()
  | .nil, _ => by simp [checkArgs]
  | .cons h hs, hn => by
    simp only [Expr.noEmptyCaseList, Bool.and_eq_true] at hn
    simp [checkArgs, infer_complete_aux h hn.1, checkArgs_complete hs hn.2]
theorem inferAlts_complete : AltsTy P Γ E fss as τ → as ≠ [] → Expr.noEmptyCaseList as = true →
    inferAlts P Γ E k fss as = .ok τ
  | .nil, hne, _ => absurd rfl hne
  | .cons h hs, _, hn => by
    simp only [Expr.noEmptyCaseList, Bool.and_eq_true] at hn
    simp [inferAlts, infer_complete_aux h hn.1, checkAlts_complete hs hn.2]
theorem checkAlts_complete : AltsTy P Γ E fss as τ → Expr.noEmptyCaseList as = true →
    checkAlts P Γ E k fss as τ = .ok ()
  | .nil, _ => by simp [checkAlts]
  | .cons h hs, hn => by
    simp only [Expr.noEmptyCaseList, Bool.and_eq_true] at hn
    simp [checkAlts, infer_complete_aux h hn.1, checkAlts_complete hs hn.2]
end

/-- Completeness on the fragment without empty `case`: every derivable type is
the one the checker returns. -/
theorem infer_complete {P : Program} {Γ : List Ty} {E : List EffId} {e : Expr} {τ : Ty}
    (h : HasType P Γ E e τ) (hn : e.noEmptyCase = true) : infer P Γ E e = .ok τ :=
  infer_complete_aux h hn

/-- The checker decides typing on the fragment without empty `case`. -/
theorem infer_iff {P : Program} {Γ : List Ty} {E : List EffId} {e : Expr} {τ : Ty}
    (hn : e.noEmptyCase = true) : infer P Γ E e = .ok τ ↔ HasType P Γ E e τ :=
  ⟨infer_sound, fun h => infer_complete h hn⟩

/-- Types are unique on the fragment without empty `case`. -/
theorem hasType_unique {P : Program} {Γ : List Ty} {E : List EffId} {e : Expr} {τ₁ τ₂ : Ty}
    (h₁ : HasType P Γ E e τ₁) (h₂ : HasType P Γ E e τ₂) (hn : e.noEmptyCase = true) : τ₁ = τ₂ := by
  have := (infer_complete h₁ hn).symm.trans (infer_complete h₂ hn)
  simpa using this

/-- A checker error on the fragment without empty `case` means the
expression has no type at all. -/
theorem infer_error_untypable {P : Program} {Γ : List Ty} {E : List EffId} {e : Expr} {d : Diag}
    (h : infer P Γ E e = .error d) (hn : e.noEmptyCase = true) : ∀ τ, ¬ HasType P Γ E e τ := by
  intro τ ht
  rw [infer_complete ht hn] at h
  cases h

/-! ## Program-level checking -/

/-- Parameter types and result of a curried pure function type `a₁ → … → aₙ → r`
(each arrow with no latent effect). -/
def Ty.curried : Ty → List Ty × Ty
  | .arrow a [] b => ((Ty.curried b).1.cons a, (Ty.curried b).2)
  | t => ([], t)

/-- A primitive's declared type: a pure curried function over base types. -/
def primTypeOk (ty : Ty) : Bool :=
  let c := Ty.curried ty
  !c.1.isEmpty && c.1.all Ty.isBase && c.2.isBase

/-- Admissibility of a primitive's declaration (everything except its reference body, which
`checkObject` checks exactly like a definition): no type parameters, a pure curried function
type over base types, and a fast implementation whose signature is the declared one. -/
def checkPrimitiveShape (P : Program) (id : ObjId) (d : PrimitiveDecl) : Except Diag Unit :=
  if d.ref.params ≠ 0 then .error (.primitiveDecl id "a primitive takes no type parameters")
  else if !primTypeOk d.ref.ty then
    .error (.primitiveDecl id "the type must be a pure curried function over base types")
  else
    let c := Ty.curried d.ref.ty
    match d.fast with
    | none => .ok ()
    | some (.prim q) =>
      if q.sig = c then .ok ()
      else .error (.primitiveDecl id "the fast kernel primitive has a different signature")
    | some (.foreign f) =>
      match P.foreign? f with
      | some sg => if sg = c then .ok () else .error (.primitiveDecl id "the fast foreign function has a different signature")
      | none => .error (.primitiveDecl id "the fast foreign object does not exist")
    | some (.intrinsic n) =>
      if n.isEmpty then .error (.primitiveDecl id "empty intrinsic name") else .ok ()

/-- Check one semantic object: effect signatures closed, definition bodies of
their declared type with no variables and no effects. -/
def checkObject (P : Program) : ObjId → SemObject → Except Diag Unit
  | op, .effect sig => if sig.arg.closed && sig.res.closed then .ok () else .error (.effSigNotClosed op)
  | id, .foreign fd =>
    if fd.params.all Ty.isBase && fd.res.isBase then .ok ()
    else .error (.foreignSig id "parameter and result types must be base types")
  | id, .tool td =>
    match Noema.Tool.ToolDecl.wf td with
    | .ok () => .ok ()
    | .error why => .error (.toolDecl id why)
  | id, .cmdschema sd =>
    match Noema.Gate.CmdSchemaDecl.wf sd with
    | .ok () => .ok ()
    | .error why => .error (.cmdSchemaDecl id why)
  | _, .defn dd =>
    match infer P [] [] dd.body with
    | .error d => .error d
    | .ok τ => if τ = dd.ty then .ok () else .error (.mismatch dd.ty τ "definition body")
  | id, .primitive pd =>
    match checkPrimitiveShape P id pd with
    | .error d => .error d
    | .ok () =>
      match infer P [] [] pd.ref.body with
      | .error d => .error d
      | .ok τ => if τ = pd.ref.ty then .ok () else .error (.mismatch pd.ref.ty τ "primitive reference definition")
  | _, _ => .ok ()

/-- Diagnostics of every failing object. -/
def checkEntries (P : Program) : List (ObjId × SemObject) → List (ObjId × Diag)
  | [] => []
  | (id, o) :: rest =>
    match checkObject P id o with
    | .error d => (id, d) :: checkEntries P rest
    | .ok () => checkEntries P rest

/-- Type check a whole snapshot, reporting all failing objects. -/
def checkSnapshot (s : Snapshot) : Except (List (ObjId × Diag)) Unit :=
  match checkEntries s.toProgram s.entries with
  | [] => .ok ()
  | ds => .error ds

theorem checkEntries_nil {P : Program} : {es : List (ObjId × SemObject)} →
    checkEntries P es = [] → ∀ id o, (id, o) ∈ es → checkObject P id o = .ok ()
  | [], _, _, _, hm => by simp at hm
  | (id', o') :: rest, h, id, o, hm => by
    simp only [checkEntries] at h
    split at h
    · simp at h
    · rename_i hok
      simp only [List.mem_cons, Prod.mk.injEq] at hm
      rcases hm with ⟨rfl, rfl⟩ | hm
      · exact hok
      · exact checkEntries_nil h id o hm

theorem lookup_mem {id : ObjId} {o : SemObject} : {es : List (ObjId × SemObject)} →
    es.lookup id = some o → (id, o) ∈ es
  | [], h => by simp [List.lookup] at h
  | (k, v) :: rest, h => by
    simp only [List.lookup] at h
    split at h
    · rename_i heq
      have : id = k := by simpa using heq
      subst this; simp only [Option.some.injEq] at h; subst h; simp
    · exact List.mem_cons_of_mem _ (lookup_mem h)

theorem checkSnapshot_entries {s : Snapshot} (h : checkSnapshot s = .ok ()) :
    checkEntries s.toProgram s.entries = [] := by
  unfold checkSnapshot at h
  split at h
  · assumption
  · simp at h

/-- Snapshot-level soundness: a snapshot that passes the checker is a
well-typed program. -/
theorem checkSnapshot_ok {s : Snapshot} (h : checkSnapshot s = .ok ()) : s.toProgram.WellTyped := by
  have hall := checkEntries_nil (checkSnapshot_entries h)
  constructor
  · intro op sig hsig
    simp only [Snapshot.toProgram] at hsig
    split at hsig
    · rename_i d hget
      simp only [Option.some.injEq] at hsig; subst hsig
      have hc := hall op _ (Snapshot.mem_of_get? hget)
      simp only [checkObject] at hc
      split at hc
      · simpa using (by assumption : (d.arg.closed && d.res.closed) = true)
      · simp at hc
    · simp at hsig
  · intro d dd hd
    simp only [Snapshot.toProgram] at hd
    split at hd
    · rename_i dd' hget
      simp only [Option.some.injEq] at hd; subst hd
      have hc := hall d _ (Snapshot.mem_of_get? hget)
      simp only [checkObject] at hc
      split at hc
      · simp at hc
      · rename_i τ hτ
        split at hc
        · subst_vars; exact infer_sound hτ
        · simp at hc
    · rename_i pd hget
      simp only [Option.some.injEq] at hd; subst hd
      have hc := hall d _ (Snapshot.mem_of_get? hget)
      simp only [checkObject] at hc
      split at hc
      · simp at hc
      · split at hc
        · simp at hc
        · rename_i τ hτ
          split at hc
          · subst_vars; exact infer_sound hτ
          · simp at hc
    · simp at hd

/-! ## Well-formedness (diagnostics only)

These checks report problems that do not threaten type safety (an opaque
`tvar` cannot go wrong at run time) but indicate an ill-formed program: type
variables outside the declared parameters, algebraic types that do not exist
or are used at the wrong arity.  No theorem depends on them. -/

mutual
/-- Diagnostics for a type with `bound` type variables in scope. -/
def wfTy (P : Program) (bound : Nat) (path : String) : Ty → List Diag
  | .tvar i => if i < bound then [] else [.tvarOutOfRange i bound path]
  | .array t => wfTy P bound path t
  | .arrow a _ b => wfTy P bound path a ++ wfTy P bound path b
  | .adt t args =>
    let here := match P.type? t with
      | none => [Diag.unknownType t]
      | some td => if args.length = td.arity then [] else [.typeArity t td.arity args.length]
    here ++ wfTyList P bound path args
  | _ => []
def wfTyList (P : Program) (bound : Nat) (path : String) : List Ty → List Diag
  | [] => []
  | t :: ts => wfTy P bound path t ++ wfTyList P bound path ts
end

/-- The element types an array primitive carries. -/
def _root_.Noema.Prim.tyArgs : Prim → List Ty
  | .arrMake t | .arrLen t | .arrGet t | .arrSet t | .arrPush t | .arrSlice t => [t]
  | .arrFold t s | .arrMap t s | .arrFoldK t s | .arrMapK t s => [t, s]
  | .arrEmpty t => [t]
  | _ => []

/-- A foreign call must name a `foreign` object and carry exactly its signature. -/
def wfPrim (P : Program) : Prim → List Diag
  | .callForeign id ps r =>
    match P.foreign? id with
    | none => [.foreignSig id "no foreign object with this identity"]
    | some (ps', r') =>
      if ps = ps' ∧ r = r' then [] else [.foreignSig id "call signature differs from the declaration"]
  | _ => []

mutual
/-- Diagnostics for the type annotations inside an expression. -/
def wfExpr (P : Program) (bound : Nat) : Expr → List Diag
  | .fn a _ b body => wfTy P bound "function annotation" a ++ wfTy P bound "function annotation" b ++
      wfExpr P bound body
  | .app f a => wfExpr P bound f ++ wfExpr P bound a
  | .letE v b => wfExpr P bound v ++ wfExpr P bound b
  | .ref _ ts => wfTyList P bound "reference type argument" ts
  | .con _ ts _ args => wfTyList P bound "constructor type argument" ts ++ wfExprList P bound args
  | .case s alts => wfExpr P bound s ++ wfExprList P bound alts
  | .prim p args => wfPrim P p ++ wfTyList P bound "array element type" p.tyArgs ++ wfExprList P bound args
  | .ite c t e => wfExpr P bound c ++ wfExpr P bound t ++ wfExpr P bound e
  | .perform _ a => wfExpr P bound a
  | .fail ty _ => wfTy P bound "fail annotation" ty
  | .var _ | .lit _ => []
def wfExprList (P : Program) (bound : Nat) : List Expr → List Diag
  | [] => []
  | e :: es => wfExpr P bound e ++ wfExprList P bound es
end

/-- Well-formedness diagnostics of one object. -/
def wfObject (P : Program) : SemObject → List Diag
  | .type td => td.ctors.flatMap fun c => wfTyList P td.arity s!"constructor {c.name}" c.fields
  | .effect sig => wfTy P 0 "effect argument" sig.arg ++ wfTy P 0 "effect result" sig.res
  | .defn dd => wfTy P dd.params "definition type" dd.ty ++ wfExpr P dd.params dd.body
  | .primitive pd => wfTy P pd.ref.params "primitive type" pd.ref.ty ++ wfExpr P pd.ref.params pd.ref.body
  | _ => []

/-- Well-formedness diagnostics of every object of a snapshot. -/
def wfSnapshot (s : Snapshot) : List (ObjId × Diag) :=
  s.entries.flatMap fun (id, o) => (wfObject s.toProgram o).map fun d => (id, d)

end Check
end Noema

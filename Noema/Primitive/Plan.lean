import Noema.Primitive.Admit
/-!
# Primitives in backends: reference by default, fast path only under policy

The kernel sees a `primitive` object as its reference definition
(`Snapshot.toProgram_lowerPrims`).  A backend may *substitute the fast implementation*, but only
when the operator's `Policy` accepts the status of the agreement evidence (default: `proven`
only) and the backend can run that kind of implementation:

* `FastImpl.prim q`: the substituted definition is the eta-expansion `fn x₁ … xₙ => prim q [x₁ … xₙ]`;
* `FastImpl.foreign f`: `prim (callForeign f params res)` (only when the backend links foreign symbols);
* `FastImpl.intrinsic n`: only for intrinsic names the backend declares.

`specialize` builds the substituted snapshot, `specializeChecked` re-checks it with the verified
type checker and falls back to the reference definitions if the substitution does not type check,
so a compiled program is always a *plain definition* program accepted by the checker: kernel
safety is untouched (`specializeChecked_typed`).  What the substitution preserves *semantically*
is exactly what the agreement evidence says; that is the trusted part, recorded in `docs/SECURITY.md`.
The Wasm backend always uses the reference definitions (`Snapshot.lowerPrims`).
-/
namespace Noema.Primitive

/-- Operator policy for backends. -/
structure Policy where
  /-- statuses of agreement evidence under which a fast path may replace the reference -/
  accept : List VStatus := [.proven]
  /-- whether the backend links trusted foreign symbols -/
  foreignLinked : Bool := false
  /-- backend intrinsics -/
  intrinsics : List String := []
  deriving Repr, Inhabited

inductive Choice where
  | fast (f : FastImpl)
  | reference (why : String)
  deriving Repr, DecidableEq, Inhabited

/-- Which implementation a backend uses for a primitive under a policy. -/
def _root_.Noema.PrimitiveDecl.choice (pol : Policy) (d : PrimitiveDecl) : Choice :=
  match d.fast with
  | none => .reference "no fast implementation declared"
  | some f =>
    match d.agreement with
    | none => .reference "no agreement evidence"
    | some a =>
      if !pol.accept.contains a.status then
        .reference s!"agreement evidence is '{statusLabel a.status}'; the operator policy accepts only {pol.accept.map statusLabel}"
      else
        match f with
        | .prim _ => .fast f
        | .foreign _ => if pol.foreignLinked then .fast f else .reference "the backend does not link foreign symbols"
        | .intrinsic n => if pol.intrinsics.contains n then .fast f else .reference s!"the backend has no intrinsic '{n}'"

def mkCurried : List Ty → Ty → Ty
  | [], r => r
  | a :: as, r => .arrow a [] (mkCurried as r)

/-- `fn x₁ … xₙ => body` over the parameter types `ps` (each `fn` binds the argument at 0 and
itself at 1, so the parameter `j` of `n` is `var (2 * (n - 1 - j))` in the innermost body). -/
def eta : List Ty → Ty → Expr → Expr
  | [], _, body => body
  | a :: as, r, body => .fn a [] (mkCurried as r) (eta as r body)

def paramVars (n : Nat) : List Expr := (List.range n).map fun j => .var (2 * (n - 1 - j))

/-- The definition a backend compiles for a primitive whose fast path is used. -/
def fastDef (d : PrimitiveDecl) (f : FastImpl) : Option DefDecl :=
  let c := Check.Ty.curried d.ref.ty
  match f with
  | .prim q => some ⟨0, d.ref.ty, eta c.1 c.2 (.prim q (paramVars c.1.length))⟩
  | .foreign id => some ⟨0, d.ref.ty, eta c.1 c.2 (.prim (.callForeign id c.1 c.2) (paramVars c.1.length))⟩
  | .intrinsic _ => none

/-- What a primitive object becomes in the specialised snapshot. -/
def _root_.Noema.PrimitiveDecl.compiled (pol : Policy) (d : PrimitiveDecl) : DefDecl :=
  match d.choice pol with
  | .fast f => (fastDef d f).getD d.ref
  | .reference _ => d.ref

def specializeObj (pol : Policy) : SemObject → SemObject
  | .primitive d => .defn (d.compiled pol)
  | o => o

/-- Replace each primitive by the definition the backend compiles. -/
def specialize (pol : Policy) (s : Snapshot) : Snapshot :=
  ⟨s.entries.map fun e => (e.1, specializeObj pol e.2)⟩

/-- `specialize`, falling back to the reference definitions if the substituted program does not
type check. -/
def specializeChecked (pol : Policy) (s : Snapshot) : Snapshot :=
  let s' := specialize pol s
  match Check.checkSnapshot s' with
  | .ok () => s'
  | .error _ => s.lowerPrims

/-- Whether the substitution was kept (as opposed to the fallback). -/
def substitutionKept (pol : Policy) (s : Snapshot) : Bool :=
  match Check.checkSnapshot (specialize pol s) with
  | .ok () => true
  | .error _ => false

/-- The choice actually in effect for each primitive (reported in compile output). -/
def report (pol : Policy) (s : Snapshot) : List (ObjId × Choice) :=
  s.entries.filterMap fun e =>
    match e.2 with
    | .primitive d =>
      some (e.1, if substitutionKept pol s then d.choice pol
                 else .reference "the fast-path substitution did not type check")
    | _ => none

/-! ## Theorems -/

/-- Without any usable fast path the specialisation is the reference reading. -/
theorem choice_reference_compiled (pol : Policy) (d : PrimitiveDecl) (why : String)
    (h : d.choice pol = .reference why) : d.compiled pol = d.ref := by
  simp [PrimitiveDecl.compiled, h]

/-- The default policy never substitutes a fast path whose evidence is not `proven`. -/
theorem choice_default_needs_proven (d : PrimitiveDecl) (f : FastImpl)
    (h : d.choice {} = .fast f) : ∃ a, d.agreement = some a ∧ a.status = .proven := by
  unfold PrimitiveDecl.choice at h
  cases hf : d.fast with
  | none => simp [hf] at h
  | some f' =>
    cases ha : d.agreement with
    | none => simp [hf, ha] at h
    | some a =>
      refine ⟨a, rfl, ?_⟩
      simp only [hf, ha] at h
      split at h
      · cases h
      · rename_i hn
        simpa [Policy.accept] using hn

/-- A policy that accepts nothing always compiles the reference definition. -/
theorem choice_accept_none (d : PrimitiveDecl) (fl : Bool) (ins : List String) :
    ∃ why, d.choice ⟨[], fl, ins⟩ = .reference why := by
  cases hc : d.choice ⟨[], fl, ins⟩ with
  | reference w => exact ⟨w, rfl⟩
  | fast f' =>
    exfalso
    unfold PrimitiveDecl.choice at hc
    cases hf : d.fast with
    | none => simp [hf] at hc
    | some f =>
      cases ha : d.agreement with
      | none => simp [hf, ha] at hc
      | some a => simp [hf, ha] at hc

theorem checkEntries_nil_of_forall {P : Program} : (es : List (ObjId × SemObject)) →
    (∀ id o, (id, o) ∈ es → Check.checkObject P id o = .ok ()) → Check.checkEntries P es = []
  | [], _ => rfl
  | (id, o) :: rest, h => by
    have h1 := h id o (List.mem_cons_self ..)
    simp only [Check.checkEntries, h1]
    exact checkEntries_nil_of_forall rest fun i x hx => h i x (List.mem_cons_of_mem _ hx)

/-- A primitive passes the checker only if its reference definition does as a plain definition. -/
theorem checkObject_asDef {P : Program} {id : ObjId} {o : SemObject}
    (h : Check.checkObject P id o = .ok ()) : Check.checkObject P id o.asDef = .ok () := by
  cases o with
  | primitive pd =>
    simp only [Check.checkObject] at h
    split at h
    · simp at h
    · simp only [SemObject.asDef, Check.checkObject]
      split at h
      · simp at h
      · rename_i τ hτ
        simpa [hτ] using h
  | _ => simpa [SemObject.asDef] using h

/-- Type checking is preserved by reading every primitive as its reference definition. -/
theorem checkSnapshot_lowerPrims {s : Snapshot} (h : Check.checkSnapshot s = .ok ()) :
    Check.checkSnapshot s.lowerPrims = .ok () := by
  have hall := Check.checkEntries_nil (Check.checkSnapshot_entries h)
  unfold Check.checkSnapshot
  rw [Snapshot.toProgram_lowerPrims]
  have : Check.checkEntries s.toProgram s.lowerPrims.entries = [] := by
    apply checkEntries_nil_of_forall
    intro id o hmem
    simp only [Snapshot.lowerPrims, List.mem_map] at hmem
    obtain ⟨⟨k, v⟩, hv, he⟩ := hmem
    simp only [Prod.mk.injEq] at he
    obtain ⟨rfl, rfl⟩ := he
    exact checkObject_asDef (hall k v hv)
  rw [this]

/-- **Compiled programs type check.**  If a snapshot with primitives type checks, so does the
snapshot a backend compiles, under any policy: kernel safety applies to what is compiled. -/
theorem specializeChecked_typed (pol : Policy) {s : Snapshot} (h : Check.checkSnapshot s = .ok ()) :
    Check.checkSnapshot (specializeChecked pol s) = .ok () := by
  unfold specializeChecked
  cases hc : Check.checkSnapshot (specialize pol s) with
  | ok u => cases u; simp only [hc]
  | error e => simp only [hc]; exact checkSnapshot_lowerPrims h

/-- With a policy that accepts no evidence, the compiled snapshot is the reference reading,
on every object. -/
theorem specialize_accept_none (fl : Bool) (ins : List String) (s : Snapshot) :
    specialize ⟨[], fl, ins⟩ s = s.lowerPrims := by
  unfold specialize Snapshot.lowerPrims
  congr 1
  apply List.map_congr_left
  intro e _
  cases hq : e.2 with
  | primitive d =>
    obtain ⟨why, hw⟩ := choice_accept_none d fl ins
    simp [specializeObj, SemObject.asDef, PrimitiveDecl.compiled, hw]
  | _ => simp [specializeObj, SemObject.asDef]

end Noema.Primitive

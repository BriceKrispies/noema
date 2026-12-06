import Noema.Primitive.Agreement
import Noema.Core.Check
import Noema.Core.Machine
/-!
# Admitting a primitive (pure)

A `primitive` object (`Noema.PrimitiveDecl`) is a reference definition plus an optional fast
implementation and the evidence that the two agree.  The transaction gate admits a primitive
only if

* its declaration type checks (`Noema.Check.checkObject`: pure curried function type over base
  types, reference body of exactly that type, fast implementation of the declared signature) —
  this is part of the ordinary validation of every transaction;
* **a claimed fast path has agreement evidence that the commit policy accepts and that really
  supports its label, for the statement rendered from this object** (`admission`, WG-6272): the
  stored `binders`/`fast`/`reference` text must equal `renderStatement pd` (`statementCheck`), so
  a proof about another function cannot be attached; the fast path must be a kernel primitive;
  * `proven` needs `Evidence.leanTerm` and the shell's attestation (`attested`) that the pinned,
    sandboxed Lean accepted that proof of the rendered obligation *in this request* (compile
    attests again, through the cached checker verdict); `Evidence.decide` (finite domains only) is
    instead enumerated here on the reference machine, and needs no attestation;
  * `boundedVerified` (tested / differential) needs `Evidence.bounded` rows and a *kernel*
    differential run: for every row the kernel primitive and the reference definition (run on the
    reference machine) must agree, and at least one row must exist; foreign and intrinsic fast
    paths cannot be run by the reference machine, so they cannot carry this label;
  * `assumed` needs `Evidence.assume`; every other status, or evidence of another kind, is refused.

The statuses a commit accepts are the policy's `primAccept`.  Whether a *backend* may use a fast
path is a separate operator policy (`Noema.Primitive.Policy`, default: `proven` only).
-/
namespace Noema.Primitive

def statusLabel : VStatus → String
  | .proven => "proven" | .disproven => "disproven" | .runtimeEnforced => "runtime-enforced"
  | .boundedVerified => "bounded-verified" | .assumed => "assumed" | .unresolved => "unresolved"

/-- `f a₁ … aₙ` with literal arguments. -/
def applyLits (f : Expr) : List Lit → Expr
  | [] => f
  | l :: ls => applyLits (.app f (.lit l)) ls

/-- What was observed of one evaluation. -/
inductive Obs where
  | ok (l : Lit)
  | fail
  | unfinished
  deriving DecidableEq

/-- The reference definition `id` applied to literals, run on the reference machine. -/
def refObs (P : Program) (id : ObjId) (fuel : Nat) (args : List Lit) : Obs :=
  match (run P fuel (Config.start (applyLits (.ref id []) args))).1 with
  | .value (.lit l) => .ok l
  | .failed _ => .fail
  | _ => .unfinished

def kernelObs (q : Prim) (args : List Lit) : Obs :=
  match q.eval args with
  | .ok l => .ok l
  | .error _ => .fail

/-- Both sides produce the same literal, or both fail (messages are not compared). -/
def rowAgrees (P : Program) (id : ObjId) (fuel : Nat) (q : Prim) (ps : List Ty) (row : List Lit) : Bool :=
  decide (row.map Lit.ty = ps) && decide (refObs P id fuel row = kernelObs q row) &&
    decide (refObs P id fuel row ≠ .unfinished)

/-- Boundary values of a base type, for the sanity probe of `proven` claims. -/
def probeLits : Ty → List Lit
  | .bool => [.bool false, .bool true]
  | .int => [.int 0, .int 1, .int (-1), .int 2147483648]
  | .u8 => [.u8 0, .u8 1, .u8 127, .u8 128, .u8 255]
  | .u16 => [.u16 0, .u16 1, .u16 32768, .u16 65535]
  | .u32 => [.u32 0, .u32 1, .u32 2147483647, .u32 2147483648, .u32 4294967295]
  | .u64 => [.u64 0, .u64 1, .u64 9223372036854775808, .u64 18446744073709551615]
  | .i32 => [.i32 0, .i32 1, .i32 4294967295, .i32 2147483648, .i32 2147483647]
  | .i64 => [.i64 0, .i64 1, .i64 18446744073709551615, .i64 9223372036854775808]
  | .i8 => [.i8 0, .i8 1, .i8 127, .i8 128, .i8 255]
  | .i16 => [.i16 0, .i16 1, .i16 32767, .i16 32768, .i16 65535]
  | .u128 => [.u128 0 0, .u128 1 0, .u128 18446744073709551615 0, .u128 0 1, .u128 0 9223372036854775808,
              .u128 18446744073709551615 18446744073709551615]
  | .i128 => [.i128 0 0, .i128 1 0, .i128 18446744073709551615 9223372036854775807, .i128 0 9223372036854775808,
              .i128 18446744073709551615 18446744073709551615]
  | .char => [.char 'a', .char (Char.ofNat 0), .char (Char.ofNat 55295), .char (Char.ofNat 57344),
              .char (Char.ofNat 1114111)]
  -- f32/f64 bit patterns: ±0, ±1.0, ±inf, the default NaN, a subnormal, the largest finite
  | .f32 => [.f32 0, .f32 2147483648, .f32 1065353216, .f32 3212836864, .f32 2139095040, .f32 4290772992,
             .f32 1, .f32 2139095039]
  | .f64 => [.f64 0, .f64 9223372036854775808, .f64 4607182418800017408, .f64 9218868437227405312,
             .f64 18444492273895866368, .f64 1]
  | _ => []

/-- Every combination of probe values of the parameter types (at most `cap` rows). -/
def probeRows (cap : Nat) : List Ty → List (List Lit)
  | [] => [[]]
  | t :: ts => ((probeLits t).flatMap fun l => (probeRows cap ts).map (l :: ·)).take cap

/-- The stored statement text must be the rendering of the object (`renderStatement`): a Lean proof
is checked against the statement of this fast path and this reference definition, and no other. -/
def statementCheck (a : PrimAgreement) (pd : PrimitiveDecl) : Option String :=
  match renderStatement pd with
  | .error why => some s!"no agreement statement is generated for this fast path: {why}"
  | .ok r =>
    if a.binders != r.binders || a.fast != r.fast || a.reference != r.reference then
      some "the stored agreement statement differs from the statement generated from this primitive's fast path and reference definition"
    else none

/-- What an accepted stored statement means: its text is exactly the rendering of the object. -/
theorem statementCheck_none (a : PrimAgreement) (pd : PrimitiveDecl) (h : statementCheck a pd = none) :
    ∃ r, renderStatement pd = .ok r ∧ a.binders = r.binders ∧ a.fast = r.fast ∧ a.reference = r.reference := by
  unfold statementCheck at h
  cases hr : renderStatement pd with
  | error e => simp [hr] at h
  | ok r =>
    simp only [hr] at h
    split at h
    · simp at h
    · rename_i hc
      refine ⟨r, rfl, ?_, ?_, ?_⟩
      · exact Classical.byContradiction fun hne => hc (by simp [bne_iff_ne, hne])
      · exact Classical.byContradiction fun hne => hc (by simp [bne_iff_ne, hne])
      · exact Classical.byContradiction fun hne => hc (by simp [bne_iff_ne, hne])

/-- `none` when the primitive's fast path is admissible, otherwise the reason it is refused. -/
def admission (accept : List VStatus) (attested : List (ObjId × PrimitiveDecl)) (P : Program)
    (id : ObjId) (pd : PrimitiveDecl) : Option String :=
  match pd.fast with
  | none => none
  | some f =>
    match pd.agreement with
    | none => some "a fast path needs agreement evidence"
    | some a =>
      if !accept.contains a.status then
        some s!"agreement evidence is '{statusLabel a.status}', which the policy does not accept for a fast path"
      else
        match statementCheck a pd with
        | some why => some why
        | none =>
        match a.status, a.evidence with
        | .proven, .leanTerm _ =>
          if !decide ((id, pd) ∈ attested) then
            some "claimed proven, but the Lean proof was not accepted by the checker for this request (use evidence.check / txn.commit through the shell)"
          else
            -- the proven statement is text written by the author; a kernel differential probe over
            -- boundary values catches a statement that does not describe the reference definition
            match f with
            | .prim q =>
              if (probeRows 512 (Check.Ty.curried pd.ref.ty).1).all (rowAgrees P id 100000 q (Check.Ty.curried pd.ref.ty).1) then none
              else some "the proof is accepted, but the fast kernel primitive disagrees with the reference definition on a probe input: the proven statement does not describe this reference definition"
            | _ => none
        | .proven, .decide fuel =>
          -- exhaustive decide: every argument tuple of a finite domain, on the reference machine
          match f, finiteRows (Check.Ty.curried pd.ref.ty).1 with
          | .prim q, some rows =>
            if rows.all (rowAgrees P id fuel q (Check.Ty.curried pd.ref.ty).1) then none
            else some "exhaustive check: the fast kernel primitive disagrees with the reference definition on an input of the finite domain"
          | .prim _, none => some "exhaustive decide needs a finite domain (bool, u8, u16 arguments, at most 65536 tuples)"
          | _, _ => some "exhaustive decide needs a kernel primitive as fast path"
        | .boundedVerified, .bounded rows fuel =>
          match f with
          | .prim q =>
            if rows.isEmpty then some "bounded evidence has no rows"
            else if rows.all (rowAgrees P id fuel q (Check.Ty.curried pd.ref.ty).1) then none
            else some "the fast kernel primitive disagrees with the reference definition on a listed input"
          | _ => some "differential evidence needs a kernel primitive as fast path (foreign and intrinsic paths cannot be run by the reference machine)"
        | .assumed, .assume _ => none
        | st, _ => some s!"the evidence does not support the claimed status '{statusLabel st}'"

/-- Refusals among the touched identities of a result snapshot. -/
def refusals (accept : List VStatus) (attested : List (ObjId × PrimitiveDecl)) (r : Snapshot)
    (ids : List ObjId) : List (ObjId × String) :=
  ids.filterMap fun id =>
    match r.get? id with
    | some (.primitive pd) => (admission accept attested r.toProgram id pd).map (id, ·)
    | _ => none

/-- No fast path means nothing to admit: a reference-only primitive is always admissible
(beyond type checking). -/
theorem admission_reference_only (accept : List VStatus) (attested : List (ObjId × PrimitiveDecl))
    (P : Program) (id : ObjId) (pd : PrimitiveDecl) (h : pd.fast = none) :
    admission accept attested P id pd = none := by
  simp [admission, h]

/-- A fast path is never admitted without evidence. -/
theorem admission_needs_evidence (accept : List VStatus) (attested : List (ObjId × PrimitiveDecl))
    (P : Program) (id : ObjId) (pd : PrimitiveDecl) (f : FastImpl) (hf : pd.fast = some f)
    (ha : pd.agreement = none) : admission accept attested P id pd ≠ none := by
  simp [admission, hf, ha]

/-- A fast path whose evidence is not of a status the policy accepts is refused. -/
theorem admission_policy (accept : List VStatus) (attested : List (ObjId × PrimitiveDecl))
    (P : Program) (id : ObjId) (pd : PrimitiveDecl) (f : FastImpl) (a : PrimAgreement)
    (hf : pd.fast = some f) (ha : pd.agreement = some a) (hs : a.status ∉ accept) :
    admission accept attested P id pd ≠ none := by
  simp [admission, hf, ha, hs]

/-- A `proven` claim backed by a Lean proof is admitted only with the checker's attestation for this
very object.  (Exhaustive `decide` evidence needs no attestation: see `admission`.) -/
theorem admission_proven_attested (accept : List VStatus) (attested : List (ObjId × PrimitiveDecl))
    (P : Program) (id : ObjId) (pd : PrimitiveDecl) (f : FastImpl) (a : PrimAgreement) (t : String)
    (hf : pd.fast = some f) (ha : pd.agreement = some a) (hp : a.status = .proven)
    (he : a.evidence = .leanTerm t)
    (hok : admission accept attested P id pd = none) : (id, pd) ∈ attested := by
  unfold admission at hok
  simp only [hf, ha] at hok
  split at hok
  · simp at hok
  · split at hok
    · simp at hok
    · simp only [hp, he] at hok
      split at hok
      · simp at hok
      · rename_i hn
        simpa using hn

end Noema.Primitive

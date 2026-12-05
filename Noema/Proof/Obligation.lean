import Noema.Proof.Decide
/-!
# Proof obligations and evidence checking

`checkEvidence P p ev` checks submitted evidence against proposition `p` and
returns a verification status with a human-readable message.  Evidence is
never trusted because its submitter claims success:

* `decide fuel` runs the verified decision procedure `checkDecide`; only this
  route can produce `proven` (`checkEvidence_proven_sound`).
* `bounded inputs fuel` instantiates the outermost `all` binders of `p` with
  each input row (literals, each checked against its binder's type) and
  decides the instance.  All rows proven gives `boundedVerified` (a test
  result, never `proven`); a row disproven is a counterexample and gives
  `disproven`, which *is* a sound disproof (`checkEvidence_disproven_sound`);
  otherwise `unresolved`.
* `leanTerm` needs the isolated Lean kernel checker in the shell and is
  `unresolved` here.
* `assume r` records an explicit assumption: `assumed`.
* `rewrite steps` is a rewrite certificate; it is replayed against the
  verified rule registry by `Noema.Optimize.checkEvidenceCert` (a higher
  layer), and is `unresolved` here.
-/
namespace Noema

/-- A proof obligation and its current verification state. -/
structure Obligation where
  id : String
  prop : PropId
  statement : PropExpr
  status : VStatus
  assumptions : List String
  evidence : String
  revision : String
  deriving Repr, Inhabited, DecidableEq

/-- Decide one bounded instance: bind the row's literals to the outermost
`all` binders (first literal to the outermost binder), then decide the rest. -/
def boundedRow (P : Program) (fuel : Nat) : List Lit → List Value → PropExpr → DVerdict
  | [], env, p => checkDecide P fuel env p
  | l :: ls, env, .all ty body =>
    if l.ty = ty then boundedRow P fuel ls (.lit l :: env) body else .unresolved
  | _ :: _, _, _ => .unresolved

theorem boundedRow_refute (P : Program) (fuel : Nat) :
    ∀ (row : List Lit) (env : List Value) (p : PropExpr),
      boundedRow P fuel row env p = .disproven → ¬ p.denote P env
  | [], env, p, h => checkDecide_refute h
  | l :: ls, env, .all ty body, h => by
    simp only [boundedRow] at h
    split at h
    · next hty =>
      intro hall
      exact boundedRow_refute P fuel ls _ body h (hall _ (hty ▸ ValTy.lit))
    · cases h
  | _ :: _, _, .holds _, h | _ :: _, _, .obsEq _ _, h | _ :: _, _, .imp _ _, h
  | _ :: _, _, .and _ _, h => by simp [boundedRow] at h

/-- Bounded verification over a list of input rows. -/
def checkBounded (P : Program) (fuel : Nat) (inputs : List (List Lit)) (p : PropExpr) :
    VStatus × String :=
  if inputs.isEmpty then (.unresolved, "bounded evidence lists no inputs")
  else if inputs.any (fun row => boundedRow P fuel row [] p == .disproven) then
    (.disproven, "counterexample found among the bounded inputs")
  else if inputs.all (fun row => boundedRow P fuel row [] p == .proven) then
    (.boundedVerified, s!"holds on all {inputs.length} listed inputs (not a proof)")
  else (.unresolved, "some bounded inputs could not be decided (ill-typed input or fuel exhausted)")

/-- Check evidence for a proposition. -/
def checkEvidence (P : Program) (p : PropExpr) : Evidence → VStatus × String
  | .decide fuel =>
    match checkDecide P fuel [] p with
    | .proven => (.proven, "decided by the verified finite decision procedure")
    | .disproven => (.disproven, "refuted by the verified finite decision procedure")
    | .unresolved =>
      (.unresolved, "outside the decidable finite fragment, or evaluation fuel exhausted")
  | .bounded inputs fuel => checkBounded P fuel inputs p
  | .leanTerm _ => (.unresolved, "requires the isolated Lean kernel checker (shell)")
  | .assume r => (.assumed, s!"assumed: {r}")
  | .rewrite _ => (.unresolved, "rewrite certificates are replayed by Noema.Optimize.checkEvidenceCert")

theorem checkBounded_not_proven (P : Program) (fuel : Nat) (inputs : List (List Lit)) (p : PropExpr) :
    (checkBounded P fuel inputs p).1 ≠ .proven := by
  unfold checkBounded
  split
  · simp
  · split
    · simp
    · split <;> simp

theorem checkBounded_disproven_sound {P : Program} {fuel : Nat} {inputs : List (List Lit)}
    {p : PropExpr} (h : (checkBounded P fuel inputs p).1 = .disproven) : ¬ p.denote P [] := by
  unfold checkBounded at h
  split at h
  · simp at h
  · split at h
    · next hany =>
      obtain ⟨row, _, hrow⟩ := List.any_eq_true.1 hany
      exact boundedRow_refute P fuel row [] p (by simpa using hrow)
    · split at h <;> simp at h

/-- Only checked evidence yields `proven`, and then the proposition holds. -/
theorem checkEvidence_proven_sound {P : Program} {p : PropExpr} {ev : Evidence}
    (h : (checkEvidence P p ev).1 = .proven) : p.denote P [] := by
  cases ev with
  | decide fuel =>
    simp only [checkEvidence] at h
    split at h
    · next hd => exact checkDecide_sound hd
    · cases h
    · cases h
  | bounded inputs fuel => exact absurd h (checkBounded_not_proven P fuel inputs p)
  | leanTerm _ => cases h
  | assume _ => cases h
  | rewrite _ => cases h

/-- `disproven` is a sound refutation. -/
theorem checkEvidence_disproven_sound {P : Program} {p : PropExpr} {ev : Evidence}
    (h : (checkEvidence P p ev).1 = .disproven) : ¬ p.denote P [] := by
  cases ev with
  | decide fuel =>
    simp only [checkEvidence] at h
    split at h
    · cases h
    · next hd => exact checkDecide_refute hd
    · cases h
  | bounded inputs fuel => exact checkBounded_disproven_sound h
  | leanTerm _ => cases h
  | assume _ => cases h
  | rewrite _ => cases h

/-- `assumed` arises exactly from an explicit assumption. -/
theorem checkEvidence_assumed_iff {P : Program} {p : PropExpr} {ev : Evidence} :
    (checkEvidence P p ev).1 = .assumed ↔ ∃ r, ev = .assume r := by
  constructor
  · intro h
    cases ev with
    | decide fuel =>
      simp only [checkEvidence] at h
      split at h <;> cases h
    | bounded inputs fuel =>
      simp only [checkEvidence, checkBounded] at h
      split at h
      · cases h
      · split at h
        · cases h
        · split at h <;> cases h
    | leanTerm _ => cases h
    | rewrite _ => cases h
    | assume r => exact ⟨r, rfl⟩
  · rintro ⟨r, rfl⟩; rfl

/-- Build an obligation from checked evidence. -/
def Obligation.discharge (P : Program) (id : String) (propId : PropId) (p : PropExpr)
    (ev : Evidence) (revision : String) : Obligation :=
  { id, prop := propId, statement := p,
    status := (checkEvidence P p ev).1,
    assumptions := match ev with | .assume r => [r] | _ => [],
    evidence := (checkEvidence P p ev).2,
    revision }

theorem Obligation.discharge_proven {P : Program} {id : String} {propId : PropId} {p : PropExpr}
    {ev : Evidence} {rev : String} (h : (Obligation.discharge P id propId p ev rev).status = .proven) :
    p.denote P [] := checkEvidence_proven_sound h

theorem Obligation.discharge_disproven {P : Program} {id : String} {propId : PropId} {p : PropExpr}
    {ev : Evidence} {rev : String}
    (h : (Obligation.discharge P id propId p ev rev).status = .disproven) : ¬ p.denote P [] :=
  checkEvidence_disproven_sound h

end Noema

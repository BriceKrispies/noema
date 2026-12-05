import Noema.Rewrite.Rules
import Noema.Proof.Obligation
import Noema.Txn.Types
/-!
# Rewrite certificates

A rewrite certificate (`Evidence.rewrite steps`) for `obsEq a b` lists the
steps `(rule name, position path)` that turn `a` into `b`.  It is never
trusted: `checkCert a b steps` replays every step with
`RewriteRule.applyAt`, looking the rule up by name in the verified
`registry`, and succeeds only when the replay produces *exactly* `b`.

* `checkCert_sound`: a certificate that checks is a rewrite sequence
  (`RwStar a b`), hence (`checkCert_obsEq`) an observational equivalence under
  every program, and (`checkCert_refs`) introduces no new references.
* `checkEvidenceCert` extends `Noema.checkEvidence` with certificates: for
  `obsEq a b` with `rewrite steps` evidence it answers `proven` exactly when
  `checkCert a b steps` (`checkEvidenceCert_rewrite_proven_iff`); every other
  case is `checkEvidence`.  Its soundness theorems
  (`checkEvidenceCert_proven_sound`, `checkEvidenceCert_disproven_sound`) have
  the same statements as those of `checkEvidence`.
* `certVerifier` is the pipeline verifier built on it.
-/
namespace Noema.Optimize
open Noema.Rewrite

/-- One certificate step: registered rule name and position. -/
abbrev Step := String × List Nat

/-- Replay a certificate: apply each step in order. -/
def replay : Expr → List Step → Option Expr
  | e, [] => some e
  | e, (n, p) :: rest =>
    match findRule? n with
    | none => none
    | some r =>
      match r.applyAt p e with
      | none => none
      | some e' => replay e' rest

/-- The certificate check: the replay of `steps` from `old` is exactly `new`. -/
def checkCert (old new : Expr) (steps : List Step) : Bool := decide (replay old steps = some new)

theorem findRule?_mem {n : String} {r : RewriteRule} (h : findRule? n = some r) : r ∈ registry :=
  List.mem_of_find?_eq_some h

theorem replay_rwStar : ∀ (steps : List Step) (e e' : Expr), replay e steps = some e' → RwStar e e'
  | [], e, e', h => by simp [replay] at h; subst h; exact .refl
  | (n, p) :: rest, e, e', h => by
    simp only [replay] at h
    split at h
    · cases h
    · next r hr =>
      split at h
      · cases h
      · next e₁ he =>
        exact .step (RewriteRule.applyAt_rw (registry_sound r (findRule?_mem hr)) he)
          (replay_rwStar rest e₁ e' h)

/-- **Certificate soundness**: a certificate that checks is a rewrite sequence. -/
theorem checkCert_sound {old new : Expr} {steps : List Step} (h : checkCert old new steps = true) :
    RwStar old new :=
  replay_rwStar steps old new (of_decide_eq_true h)

/-- A certificate that checks proves observational equivalence under every program. -/
theorem checkCert_obsEq {old new : Expr} {steps : List Step} (h : checkCert old new steps = true)
    (P : Program) : ObsEq P old new :=
  (checkCert_sound h).obsEq

/-- A certificate that checks introduces no new references (no new authority). -/
theorem checkCert_refs {old new : Expr} {steps : List Step} (h : checkCert old new steps = true) :
    ∀ x ∈ new.refs, x ∈ old.refs :=
  (checkCert_sound h).refs_subset

/-- `checkEvidence` extended with rewrite certificates. -/
def checkEvidenceCert (P : Program) (p : PropExpr) (ev : Evidence) : VStatus × String :=
  match ev, p with
  | .rewrite steps, .obsEq a b =>
    if checkCert a b steps then
      (.proven, s!"rewrite certificate of {steps.length} steps replays to the new expression (Noema.Optimize.checkCert_sound)")
    else (.unresolved, "rewrite certificate does not replay to the new expression")
  | .rewrite _, _ => (.unresolved, "a rewrite certificate only discharges an obsEq statement")
  | _, _ => checkEvidence P p ev

/-- For an `obsEq` statement with certificate evidence: `proven` exactly when
the certificate checks. -/
theorem checkEvidenceCert_rewrite_proven_iff {P : Program} {a b : Expr} {steps : List Step} :
    (checkEvidenceCert P (.obsEq a b) (.rewrite steps)).1 = .proven ↔ checkCert a b steps = true := by
  simp only [checkEvidenceCert]
  split <;> simp_all

/-- Non-certificate evidence is checked exactly as by `checkEvidence`. -/
theorem checkEvidenceCert_other {P : Program} {p : PropExpr} {ev : Evidence}
    (h : ∀ steps, ev ≠ .rewrite steps) : checkEvidenceCert P p ev = checkEvidence P p ev := by
  cases ev with
  | rewrite steps => exact absurd rfl (h steps)
  | _ => rfl

/-- **Soundness**: `proven` means the proposition holds. -/
theorem checkEvidenceCert_proven_sound {P : Program} {p : PropExpr} {ev : Evidence}
    (h : (checkEvidenceCert P p ev).1 = .proven) : p.denote P [] := by
  cases ev with
  | rewrite steps =>
    cases p with
    | obsEq a b =>
      exact checkCert_obsEq (checkEvidenceCert_rewrite_proven_iff.1 h) P
    | _ => simp [checkEvidenceCert] at h
  | _ => exact checkEvidence_proven_sound h

/-- `disproven` is a sound refutation (certificates never disprove). -/
theorem checkEvidenceCert_disproven_sound {P : Program} {p : PropExpr} {ev : Evidence}
    (h : (checkEvidenceCert P p ev).1 = .disproven) : ¬ p.denote P [] := by
  cases ev with
  | rewrite steps =>
    cases p with
    | obsEq a b =>
      simp only [checkEvidenceCert] at h
      split at h <;> cases h
    | _ => simp [checkEvidenceCert] at h
  | _ => exact checkEvidence_disproven_sound h

/-- The transaction verifier with certificate checking. -/
def certVerifier : Verifier := ⟨checkEvidenceCert⟩

theorem certVerifier_proven_sound {P : Program} {p : PropExpr} {ev : Evidence}
    (h : (certVerifier.check P p ev).1 = .proven) : p.denote P [] :=
  checkEvidenceCert_proven_sound h

end Noema.Optimize

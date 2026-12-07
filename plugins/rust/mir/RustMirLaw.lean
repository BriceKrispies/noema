import Lean
/-!
# Proof automation for the codec laws (WG-6440)

`dlaws h` is a tactic, not a definition any program or theorem statement uses.  Given a hypothesis `h` that is a
conjunction of `RustMir.At bs p (e x)` facts, it adds for every conjunct whose encoder has a `RustMir.Dc`
instance the equation of the matching decoder (`RustMir.Dc.eq`).  It only builds terms the kernel then checks.
It lives outside `RustMir` because tactic code runs in `MetaM`, and the audit's `io` rule forbids `IO`-family
constants in the audited modules.
-/
open Lean Elab Tactic Meta

elab "dlaws " h:ident : tactic => withMainContext do
  let hE ← elabTerm h none
  let rec go : Nat → Expr → Array Expr → MetaM (Array Expr)
    | 0, e, acc => pure (acc.push e)
    | f + 1, e, acc => do
      let t ← whnfR (← inferType e)
      if t.isAppOf ``And then
        let l ← mkAppM ``And.left #[e]
        let r ← mkAppM ``And.right #[e]
        go f r (← go f l acc)
      else pure (acc.push e)
  let comps ← go 64 hE #[]
  for c in comps do
    let some eq ← (try some <$> mkAppM `RustMir.Dc.eq #[c] catch _ => pure none) | continue
    let ty ← inferType eq
    let g ← getMainGoal
    let (_, g') ← (← g.assert `hl ty eq).intro1
    replaceMainGoal [g']

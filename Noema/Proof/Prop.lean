import Noema.Semantics.Equiv
import Noema.Graph.Object
/-!
# Meaning of Noema propositions

`PropExpr.denote P env p` interprets a Noema proposition as a Lean
proposition.  `env` is the machine environment for the free variables of the
proposition's expressions (index 0 first); `all` binders push onto it.

* `holds e`: some fuel runs `e` (in `env`, with an empty continuation) to the
  boolean value `true`.  No effects are permitted: a run that issues an effect
  request ends in `Outcome.request`, which is not `true`, so such an `e` never
  holds.
* `all ty body`: `body` holds for every value `v` of type `ty` (`ValTy`), with
  `v` bound at index 0.
* `obsEq a b`: the two expressions, closed over `env`, are observationally
  equivalent configurations (`CObsEq`, `Noema.Semantics.Equiv`).
* `imp`, `and`: Lean's implication and conjunction.
-/
namespace Noema

def PropExpr.denote (P : Program) : List Value → PropExpr → Prop
  | env, .holds e => ∃ n, (run P n (.eval e env [])).1 = .value (.lit (.bool true))
  | env, .all ty body => ∀ v, ValTy P v ty → PropExpr.denote P (v :: env) body
  | env, .obsEq a b => CObsEq P (.eval a env []) (.eval b env [])
  | env, .imp a b => PropExpr.denote P env a → PropExpr.denote P env b
  | env, .and a b => PropExpr.denote P env a ∧ PropExpr.denote P env b

end Noema

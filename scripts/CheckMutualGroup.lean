import LeanElab.MutualGroup
import Noema.Ingest.IR

/-!
WG-7202. Check the compiler records on two imported recursive groups.
The expectations below come from the source equations, including duplicate
calls and external helpers. External calls must never become group edges.
-/
namespace CheckMutualGroup
open Lean LeanElab.MutualGroup Noema.Ingest

private def check (env : Environment) (root : Name) (expected : List (Name × List Name)) :
    Except String Unit := do
  let rows ← observe env root
  unless rows.map (fun r => (r.original.name, r.calls.map Prod.snd)) == expected do
    throw s!"wrong ordered group or recursive call destinations at {root}"
  for row in rows do
    unless row.owner == `Noema.Ingest.IR && row.companion.name == Compiler.mkUnsafeRecName row.original.name &&
        decide (row.calls.map Prod.fst).Nodup do
      throw s!"wrong owner, companion or call sites for {row.original.name}"
    -- Any member is a valid entry point and yields the same complete block.
    replay env row.original.name rows
    replay env root (← observe env row.original.name)
    if (observe env row.companion.name).isOk then throw "accepted a companion as a safe root"
  let a :: b :: rest := rows | throw "expected multiple members"
  let (path, dest) :: calls := a.calls | throw "missing recursive call"
  let other := if dest == a.original.name then b.original.name else a.original.name
  let reject := fun (proposed : List Member) => do
    if (replay env root proposed).isOk then throw s!"accepted changed group for {root}"
  reject rows.tail
  reject (a :: rows)
  reject (b :: a :: rest)
  reject (a :: a :: rest)
  let stale := fun (changed : Member) => reject (changed :: rows.tail)
  stale {a with owner := `Other}
  stale {a with original := {a.original with safety := .partial}}
  stale {a with original := {a.original with value := b.original.value}}
  stale {a with original := {a.original with all := a.original.all.reverse}}
  stale {a with companion := b.companion}
  stale {a with companion := {a.companion with safety := .safe}}
  stale {a with companion := {a.companion with all := a.companion.all.tail}}
  stale {a with companion := {a.companion with levelParams := [`u]}}
  stale {a with companion := {a.companion with type := b.companion.type}}
  stale {a with companion := {a.companion with value := b.companion.value}}
  stale {a with calls}
  stale {a with calls := (path, other) :: calls}
  stale {a with calls := (0 :: path, dest) :: calls}
  -- Ordinary alpha comparison would fail to notice this stale binder.
  let .lam _ ty body bi := a.companion.value | throw "expected a leading parameter"
  stale {a with companion := {a.companion with value := .lam `changed ty body bi}}

private def controls (env : Environment) : Except String Unit := do
  let ty := ``IngestTy.refs
  let tys := ``IngestTy.refsList
  check env ty [(ty, [tys, ty, ty, ty]), (tys, [ty, tys])]
  let term := ``IngestTerm.refs
  let terms := ``IngestTerm.refsList
  let alts := ``IngestTerm.refsAlts
  check env term [
    (term, [terms, term, term, terms, term, term, terms, terms, term, alts, term, term, term, terms]),
    (alts, [term, alts]), (terms, [term, terms])]
  if (replay env ty (← observe env term)).isOk then throw "accepted a substituted group"
  for n in [``arrOpRefs, ``IngestTy, `Missing.mutual] do
    if (observe env n).isOk then throw s!"accepted ineligible root {n}"

run_meta do
  if let .error why := controls (← getEnv) then throwError "{why}"

end CheckMutualGroup

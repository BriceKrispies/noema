import LeanElab.SortReplay

/-! WG-7179. Compile-time controls for dependent definition replay. -/
namespace CheckSortReplay
open Lean LeanElab.SortReplay

universe u v

def specialize {α : Sort u} {β : α → Sort v} (f : (a : α) → β a) (a : α) : β a := f a

def twin {α : Sort u} {β : α → Sort v} (f : (a : α) → β a) (a : α) : β a := f a

def family (α : Sort u) (β : Sort v) := (x : α) → (_ : x = x) → β

noncomputable def select {α : Sort u} (h : Nonempty α) : α := Classical.choice h

private def controls (env : Environment) : Except String Unit := do
  let roots := #[``specialize, ``family, ``List.recOn, ``select]
  let good ← capture env roots
  let mut rows : Array (Name × Json) := #[]
  for n in roots, payload in good do
    let raw := (← payload).compress
    rows := rows.push (n, ← Json.parse raw)
  let some (_, Json.obj first) := rows[0]? | throw "missing dependent definition"
  let bad := #[`CheckSortReplay.missing, ``unsafeCast, ``propext, ``List]
  for result in ← capture env bad do
    if result.isOk then throw "captured an ineligible declaration"
  let mut wrong := bad.map fun n => (n, Json.obj first)
  wrong := wrong.push (``twin, .obj first)
  for (field,replacement) in [("value", Json.null), ("nodes", .arr #[]),
      ("levelParams", .arr #[]), ("type", .null), ("unexpected", .bool true)] do
    wrong := wrong.push (``specialize, .obj (first.insert field replacement))
  let results ← replay env (rows ++ wrong)
  unless results.size == rows.size + wrong.size do throw "lost replay row"
  for n in roots, result in results do
    let axioms ← result
    let expected := if n == ``select then #[``Classical.choice] else #[]
    unless axioms == expected do throw s!"unexpected assumptions for {n}: {axioms}"
  for result in results.extract rows.size results.size do
    if result.isOk then throw "accepted a stale or ineligible record"

run_meta do
  if let .error why := controls (← getEnv) then throwError "{why}"

end CheckSortReplay

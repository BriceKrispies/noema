import Std.Data.HashMap
import Std.Data.HashSet

/-!
# First failed dependencies

A dialect supplies the identity that actually blocked each decision. Reads for
invalidation, including speculative lookups, are not evidence of failure.
Identities are local to one checked program. Keep direct edges for replay and
memoize only inside this traversal of the final verdicts.
-/
namespace Noema.Layer2.Blockers

inductive EndKind where
  | terminal | missing | cycle | ambiguous
  deriving Inhabited, BEq, Hashable, Repr

structure Endpoint where
  kind : EndKind
  id : Nat
  deriving Inhabited, BEq, Hashable, Repr

structure Index where
  ends : Std.HashMap Nat Endpoint := {}
  counts : Std.HashMap Endpoint Nat := {}
  deriving Inhabited

/-- One outgoing edge at most, because translation stops at its first failed
prerequisite. Collapse cycles to their smallest id, independent of row order.
Repeated source identities have no unique witness and must not overwrite one
another. The count includes the terminal vertex itself when present. -/
def index (rows : Array (Nat × Option Nat)) : Index := Id.run do
  let mut edges : Std.HashMap Nat (Option Nat) := {}
  let mut duplicate : Std.HashSet Nat := {}
  for (id, via) in rows do
    if edges.contains id then duplicate := duplicate.insert id
    edges := edges.insert id via
  let mut ends : Std.HashMap Nat Endpoint := {}
  let mut counts : Std.HashMap Endpoint Nat := {}
  for (src, _) in rows do
    if ends.contains src then continue
    let mut path : Array Nat := #[]
    let mut seen : Std.HashMap Nat Nat := {}
    let mut v := src
    let mut stop : Endpoint := ⟨.missing, v⟩
    for _ in [:edges.size + 1] do
      if let some known := ends.get? v then
        stop := known
        break
      if let some first := seen.get? v then
        stop := ⟨.cycle, (path.extract first path.size).foldl min v⟩
        break
      let some edge := edges.get? v | do
        stop := ⟨.missing, v⟩
        break
      seen := seen.insert v path.size
      path := path.push v
      if duplicate.contains v then
        stop := ⟨.ambiguous, v⟩
        break
      match edge with
      | some next => v := next
      | none =>
        stop := ⟨.terminal, v⟩
        break
    for id in path do ends := ends.insert id stop
    counts := counts.insert stop (counts.getD stop 0 + path.size)
  return { ends, counts }

#guard (let rows := #[(1, some 2), (3, some 2), (2, some 4), (4, none),
                       (10, some 8), (8, some 9), (9, some 8), (5, some 6),
                       (11, some 11), (12, none), (12, some 1), (13, some 12)]
        let check := fun (i : Index) =>
          i.counts.get? ⟨.terminal, 4⟩ == some 4 && i.ends.get? 1 == some ⟨.terminal, 4⟩ &&
          i.counts.get? ⟨.cycle, 8⟩ == some 3 && i.ends.get? 5 == some ⟨.missing, 6⟩ &&
          i.ends.get? 11 == some ⟨.cycle, 11⟩ && i.counts.get? ⟨.ambiguous, 12⟩ == some 2
        check (index rows) && check (index rows.reverse))

end Noema.Layer2.Blockers

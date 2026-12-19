import Lean

/-!
WG-7202. Observe an imported mutual block before translating any of its members.
Lean records the original block on the safe definitions and a second block on
the executable companions. Check both against the declaring module. A typed
body with its calls redirected to the originals does not prove the original
recursion equations or authorize a worker to use the companions as evidence.
-/
namespace LeanElab.MutualGroup
open Lean

structure Member where
  original : DefinitionVal
  companion : DefinitionVal
  owner : Name
  /-- Routes to saturated recursive heads, in expression order. Revisit shared nodes. -/
  calls : List (List Nat × Name)

-- DefinitionVal/Expr BEq alone cannot detect changes to binder names and annotations.
private def same (a b : DefinitionVal) : Bool :=
  a.name == b.name && a.levelParams == b.levelParams && a.all == b.all &&
    a.safety == b.safety && a.hints == b.hints && a.type.equal b.type && a.value.equal b.value

private def lookup (env : Environment) (n : Name) : Except String DefinitionVal := do
  let some (.defnInfo d) := env.find? n (skipRealize := true)
    | throw s!"missing definition {n}"
  unless d.name == n do throw s!"mislabelled definition {n}"
  return d

/-- Check the actual module slot as well as Lean's name index. An IR-only
registration, a local shadow or a stale merged environment cannot supply it. -/
private def records (env : Environment) (root : Name) (wanted : List Name) :
    Except String (Name × Std.HashMap Name DefinitionVal) := do
  let some idx := env.getModuleIdxFor? root | throw s!"missing imported owner of {root}"
  let some owner := env.header.moduleNames[idx.toNat]? | throw s!"invalid owner of {root}"
  let some md := env.header.moduleData[idx.toNat]? | throw s!"missing module {owner}"
  unless env.getModuleIdx? owner == some idx && md.constNames.size == md.constants.size do
    throw s!"inconsistent module table for {owner}"
  let mut out : Std.HashMap Name DefinitionVal := {}
  for n in md.constNames, ci in md.constants do
    unless wanted.contains n do continue
    let .defnInfo d := ci | throw s!"expected a definition at {owner}:{n}"
    let some (.defnInfo k) := env.toKernelEnv.find? n | throw s!"missing kernel record {n}"
    unless !out.contains n && env.getModuleIdxFor? n == some idx && same d k &&
        same d (← lookup env n) do throw s!"ambiguous or stale definition {owner}:{n}"
    out := out.insert n d
  return (owner, out)

-- Same child numbers as CallOccurrences. Only the function side of an
-- application accumulates arguments. A bare companion is not a direct call.
private def walk (defs : Std.HashMap Name DefinitionVal) (rev : List Nat) (args : Nat) :
    Expr → Except String (List (List Nat × Name))
  | .const n us => do
    if defs.contains n && (Compiler.isUnsafeRecName? n).isNone then
      throw s!"direct reference to original {n} at {rev.reverse}"
    let some dest := Compiler.isUnsafeRecName? n | return []
    let some d := defs[dest]? | throw s!"out-of-group companion {n} at {rev.reverse}"
    unless d.safety == .safe do throw s!"invalid recursive destination {dest} at {rev.reverse}"
    unless args > 0 && args == d.type.getForallArity && us.length == d.levelParams.length do
      throw s!"unsaturated recursive call to {dest} at {rev.reverse}"
    return [(rev.reverse, dest)]
  | .app f a => do
    return (← walk defs (0 :: rev) (args+1) f) ++ (← walk defs (1 :: rev) 0 a)
  | .lam _ t b _ => do
    return (← walk defs (2 :: rev) 0 t) ++ (← walk defs (3 :: rev) 0 b)
  | .forallE _ t b _ => do
    return (← walk defs (4 :: rev) 0 t) ++ (← walk defs (5 :: rev) 0 b)
  | .letE _ t v b _ => do
    return (← walk defs (6 :: rev) 0 t) ++ (← walk defs (7 :: rev) 0 v) ++
      (← walk defs (8 :: rev) 0 b)
  | .mdata _ b => walk defs (9 :: rev) args b
  | .proj _ _ b => walk defs (10 :: rev) 0 b
  | .bvar _ | .sort _ | .lit _ => return []
  | .fvar _ | .mvar _ => throw "open recursive body"

/-- Kernel.check rejects partial constants. Rebind exactly the group's calls,
preserving their universe arguments, then check the entire resulting term. -/
private def checkBody (env : Environment) (names : List Name) (d c : DefinitionVal) :
    Except String Unit := do
  let rebound := c.value.replace fun e => do
    let .const n us := e | none
    let dest ← Compiler.isUnsafeRecName? n
    guard (names.contains dest)
    return mkConst dest us
  for term in [mkConst d.name (c.levelParams.map Level.param), d.value, rebound] do
    let .ok inferred := Kernel.check env {} term | throw s!"kernel rejected body of {d.name}"
    unless Kernel.isDefEqGuarded env {} inferred d.type do
      throw s!"kernel type mismatch for {d.name}"

private def resolve (env : Environment) (root : Name) (names : List Name) :
    Except String (List Member) := do
  unless names.length > 1 && names.contains root && decide names.Nodup do
    throw s!"expected a complete mutual block containing {root}"
  for n in names do
    unless !n.isAnonymous && !n.isInternal && !n.hasMacroScopes && !isPrivateName n &&
        (Compiler.isUnsafeRecName? n).isNone && (n.toString (escape := false)).toName == n do
      throw s!"noncanonical mutual member {n}"
  let twins := names.map Compiler.mkUnsafeRecName
  let (owner, defs) ← records env root (names ++ twins)
  let mut rows := #[]
  for n in names, twin in twins do
    let some d := defs[n]? | throw s!"missing original {n} in {owner}"
    let some c := defs[twin]? | throw s!"missing companion {twin} in {owner}"
    unless d.safety == .safe && d.all == names && c.safety == .partial &&
        c.hints == .opaque && c.all == twins && d.levelParams == c.levelParams &&
        d.type.equal c.type do throw s!"inconsistent recursive records for {n}"
    let calls ← walk defs [] 0 c.value
    checkBody env names d c
    rows := rows.push ({original := d, companion := c, owner, calls} : Member)
  let edges := fun n => ((rows.find? (·.original.name == n)).map (·.calls.map Prod.snd)).getD []
  unless (SCC.scc names edges).length == 1 do throw s!"disconnected mutual group at {root}"
  return rows.toList

/-- Discover the ordered group from a safe original, never from a proposed member list. -/
def observe (env : Environment) (root : Name) : Except String (List Member) := do
  let d ← lookup env root
  unless d.safety == .safe do throw s!"expected a safe original at {root}"
  resolve env root d.all

/-- Independently re-read the group starting at the compiler companion. Check
all slots, including exact bodies and repeated call sites, in the live environment. -/
def replay (env : Environment) (root : Name) (rows : List Member) : Except String Unit := do
  let c ← lookup env (Compiler.mkUnsafeRecName root)
  let some names := c.all.mapM Compiler.isUnsafeRecName?
    | throw s!"malformed companion group at {root}"
  let live ← resolve env root names
  unless rows.length == live.length do throw s!"incomplete or extended mutual group at {root}"
  for row in rows, expected in live do
    unless row.owner == expected.owner && same row.original expected.original &&
        same row.companion expected.companion && row.calls == expected.calls do
      throw s!"stale mutual member at {expected.original.name}"

end LeanElab.MutualGroup

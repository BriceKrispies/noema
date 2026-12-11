import GhidraPlugin.TranslateBase
import Noema.Core.Machine
/-!
# Memory operations of the P-code translation (WG-6658)

The `memory` rule family of the dialect `ghidra-pcode` (`LOAD` and `STORE`), moved here from
`Translate.lean`. Each handler runs the operation's own reads and writes and then continues through
the continuation `k` the dispatch in `Translate.lean` supplies (the rest of the instruction with its
next environment), so the handler holds the whole operation and the dispatch only matches the
operation shape and supplies the continuation. The address-to-offset definition `ghidra.off` that
these handlers address through stays with the shared state in `GhidraPlugin.TranslateBase`.

Every access these handlers generate goes through the checked offset `addrOffC` (WG-6590), so the
`memory` rule verifies at run time that `[addr, addr + size)` lies within a single layout region
and fails with `region-crossing` (or the existing `unmapped address`) instead of reading or writing
the neighbouring region's bytes in the one-buffer state. The handlers hold no `Layout` (agreement
builds it after translation), so no access is proved in-region at translate time and none is refused
statically; the check is the per-access guard in `TranslateBase.addrOffC`.
-/
namespace GhidraPlugin.Translate.Memory

open Noema GhidraPlugin.Export

/-- A `LOAD`: read the addressed bytes of the state and bind the output varnode, then continue. -/
def loadOp (env : Env) (o p : Vn) (k : Env → R Tr) : R Tr := do
  let w ← wOf o.size
  let a ← readVn env p
  let s ← stateVar env
  let v : Expr := .prim (.bytesGet (.int w)) [s, addrOffC a o.size]
  let (e, cs, rs) ← writeVn env o v k
  .ok (e, cs, "memory" :: rs)

/-- A `STORE`: write the value varnode to the addressed bytes of the state, then continue with the new state. -/
def storeOp (env : Env) (p v : Vn) (k : Env → R Tr) : R Tr := do
  let w ← wOf v.size
  let a ← readVn env p
  let x ← readVn env v
  let s ← stateVar env
  let st : Expr := .prim (.bytesSet (.int w)) [s, addrOffC a v.size, x]
  let (rest, cs, rs) ← k ("S" :: env)
  .ok (.letE st rest, cs, "memory" :: rs)

end GhidraPlugin.Translate.Memory

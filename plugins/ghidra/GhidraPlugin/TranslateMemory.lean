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
-/
namespace GhidraPlugin.Translate.Memory

open Noema GhidraPlugin.Export

/-- A `LOAD`: read the addressed bytes of the state and bind the output varnode, then continue. -/
def loadOp (env : Env) (o p : Vn) (k : Env → R Tr) : R Tr := do
  let w ← wOf o.size
  let a ← readVn env p
  let s ← stateVar env
  let v : Expr := .prim (.bytesGet (.int w)) [s, addrOff a]
  let (e, cs, rs) ← writeVn env o v k
  .ok (e, cs, "memory" :: rs)

/-- A `STORE`: write the value varnode to the addressed bytes of the state, then continue with the new state. -/
def storeOp (env : Env) (p v : Vn) (k : Env → R Tr) : R Tr := do
  let w ← wOf v.size
  let a ← readVn env p
  let x ← readVn env v
  let s ← stateVar env
  let st : Expr := .prim (.bytesSet (.int w)) [s, addrOff a, x]
  let (rest, cs, rs) ← k ("S" :: env)
  .ok (.letE st rest, cs, "memory" :: rs)

end GhidraPlugin.Translate.Memory

import GhidraPlugin.TranslateBase
import Noema.Core.Machine
/-!
# Control-flow operations of the P-code translation (WG-6658)

The `flow` rule family of the dialect `ghidra-pcode` (`RETURN`, `BRANCH`, `CBRANCH`, `CALL`,
`BRANCHIND`, `CALLIND`, `CALLOTHER`), moved here from `Translate.lean`. Each handler runs the
operation and continues through the `lower` the dispatch in `Translate.lean` supplies (the
translation of the instruction's operations from an index, in an environment), so the handlers hold
the whole operations and the dispatch only matches the operation shape and supplies `lower`. The
shared jump targets (`jumpTo`, `fallthrough`) stay with the shared state in
`GhidraPlugin.TranslateBase`.
-/
namespace GhidraPlugin.Translate.Flow

open Noema GhidraPlugin.Export

/-- The target of a p-code relative branch inside the instruction: the signed operation offset. -/
def relTarget (i : Nat) (t : Vn) : Int :=
  (i : Int) + (if t.off ≥ 2 ^ (8 * t.size - 1) then (t.off : Int) - 2 ^ (8 * t.size) else t.off)

/-- A `RETURN`: the result is the state. -/
def returnOp (env : Env) : R Tr := do
  .ok (← stateVar env, [], ["flow"])

/-- A `BRANCH` to varnode `t` at operation index `i`. -/
def branchOp (ctx : Ctx) (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.space == .ram then do
    let (e, cs, rs) ← jumpTo ctx env t.off
    .ok (e, cs, "flow" :: rs)
  else if t.space == .const then do
    let target := relTarget i t
    if target ≤ (i : Int) then .error "intra-instruction-backward-branch"
    else lower target.toNat env
  else .error "branch-target-space"

/-- A `CBRANCH` to varnode `t` on condition varnode `c` at operation index `i`. -/
def cbranchOp (ctx : Ctx) (env : Env) (i : Nat) (t c : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  let cond ← readVn env c
  let (thenE, c1, _) ←
    if t.space == .ram then jumpTo ctx env t.off
    else if t.space == .const then do
      let target := relTarget i t
      if target ≤ (i : Int) then throw "intra-instruction-backward-branch"
      let (e, cs, _) ← lower target.toNat env
      pure (e, cs, [])
    else throw "branch-target-space"
  let (elseE, c2, r2) ← lower (i + 1) env
  let w ← wOf c.size
  .ok (.ite (cmp .ne w cond (lit w 0)) thenE elseE, c1 ++ c2, "flow" :: r2)

/-- A `CALL` to varnode `t` at operation index `i`. -/
def callOp (ctx : Ctx) (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.space != .ram then .error "call-target-space"
  else do
    let s ← stateVar env
    let (rest, cs, rs) ← lower (i + 1) ("S" :: env)
    if ctx.callable.contains t.off then
      .ok (.letE (.app (.ref (fnId t.off) []) s) rest, t.off :: cs, "flow" :: rs)
    else
      .ok (.letE (effectCall s (lit .u64 t.off)) rest, cs, "flow" :: ("effect:" ++ hex t.off) :: rs)

/-- A `BRANCHIND` (WG-6587): a constant target varnode is a direct branch to that address, translated exactly as a
ram `BRANCH` to it (`jumpTo`: an instruction of this function, a callable entry, an effect for an untranslated
entry, else the refusal `branch-out-of-function:<target>`). Every other target shape (a register, a temporary, a ram
slot whose contents are the target) is refused as `indirect-jump`, as before: no rule reads the section bytes a
`GPX2` Doc carries for jump tables or pointer slots yet (WG-6660 phase 1 threads them into `Ctx` unused). -/
def branchIndOp (ctx : Ctx) (env : Env) (t : Vn) : R Tr :=
  if t.space == .const then do
    let (e, cs, rs) ← jumpTo ctx env t.off
    .ok (e, cs, "flow" :: rs)
  else .error "indirect-jump"

/-- A `CALLIND` through varnode `t` at operation index `i`. -/
def callIndOp (env : Env) (i : Nat) (t : Vn) (lower : Nat → Env → R Tr) : R Tr := do
  if t.size != 8 then throw "call-target-size"
  else do
    let s ← stateVar env
    let tv ← readVn env t
    let (rest, cs, rs) ← lower (i + 1) ("S" :: env)
    .ok (.letE (effectCall s tv) rest, cs, "flow" :: "effect:indirect" :: rs)

/-- A `CALLOTHER`, named through the first input varnode. The user-operation names `LOCK` and `UNLOCK` (WG-6662)
continue with the environment and state unchanged and name the `lock` rule: they are sequential no-ops, the
atomicity deviation recorded in `GhidraPlugin.Translate`'s memory-model paragraph. Every other user-operation is
refused with its user-operation name, as before. -/
def callOtherOp (ctx : Ctx) (env : Env) (i : Nat) (first : Option Vn) (lower : Nat → Env → R Tr) : R Tr := do
  let nm := match first with
    | some v => (ctx.userops.find? (fun (p : Nat × String) => p.1 == v.off)).map (fun (p : Nat × String) => p.2) |>.getD ("#" ++ hex v.off)
    | none => "?"
  if nm == "LOCK" || nm == "UNLOCK" then do
    let (e, cs, rs) ← lower (i + 1) env
    .ok (e, cs, "lock" :: rs)
  else .error s!"callother:{nm}"

end GhidraPlugin.Translate.Flow

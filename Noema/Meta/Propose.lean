import Noema.Meta.Quote
/-!
# Metaprogram results are proposals

**Rule.** The result of running a metaprogram is *only ever a proposal of
operations*: a `meta.List meta.Op` value that `opsOfValue` decodes into
`MetaOp`s.  A proposal is never applied directly.  Applying it goes through the
transaction pipeline (validation, type checking, contract and proof checks,
atomic commit), which is wired by the coordinator, not here.  Nothing in this
module reads or writes a snapshot.

`MetaOp` is the local, pipeline-independent form of an operation:
`put id obj` inserts or replaces the object `id`, `remove id` deletes it.  Only
definitions, types and effects are quotable (`Noema.Meta.quoteObj`), so only
they can be proposed.
-/
namespace Noema
namespace Meta

inductive MetaOp where
  | put (id : ObjId) (obj : SemObject)
  | remove (id : ObjId)
  deriving Repr, Inhabited, DecidableEq

def quoteOp : MetaOp → Option Value
  | .put id o => (quoteObj o).map fun v => .con "meta.Op" 0 [qStr id, v]
  | .remove id => some (.con "meta.Op" 1 [qStr id])

def unquoteOp : Value → Option MetaOp
  | .con "meta.Op" 0 [id, o] => do
    let id ← dStr id
    let o ← unquoteObj o
    some (.put id o)
  | .con "meta.Op" 1 [id] => do
    let id ← dStr id
    some (.remove id)
  | _ => none

theorem unquote_quoteOp {op : MetaOp} {v : Value} (h : quoteOp op = some v) :
    unquoteOp v = some op := by
  cases op with
  | put id o =>
    simp only [quoteOp] at h
    cases hq : quoteObj o with
    | none => simp [hq] at h
    | some w =>
      simp [hq] at h
      subst h
      simp [unquoteOp, dStr_qStr, unquote_quoteObj hq]
  | remove id =>
    simp only [quoteOp, Option.some.injEq] at h
    subst h
    simp [unquoteOp, dStr_qStr]

theorem valTy_quoteOp {P : Program} (hm : HasMeta P) {op : MetaOp} {v : Value}
    (h : quoteOp op = some v) : ValTy P v tOp := by
  cases op with
  | put id o =>
    simp only [quoteOp] at h
    cases hq : quoteObj o with
    | none => simp [hq] at h
    | some w =>
      simp [hq] at h
      subst h
      exact .con hm.op (k := 0) rfl (.cons (valTy_qStr id) (.cons (valTy_quoteObj hm hq) .nil))
  | remove id =>
    simp only [quoteOp, Option.some.injEq] at h
    subst h
    exact .con hm.op (k := 1) rfl (.cons (valTy_qStr id) .nil)

/-- Quote a list of operations as a `meta.List meta.Op`. -/
def quoteOps : List MetaOp → Option Value
  | [] => some qNil
  | op :: ops => do
    let h ← quoteOp op
    let t ← quoteOps ops
    some (qCons h t)

/-- Decode the value a metaprogram returned into a proposal.  Errors say what
was malformed; no partial proposal is ever returned. -/
def opsOfValue : Value → Except String (List MetaOp)
  | .con "meta.List" 0 [] => .ok []
  | .con "meta.List" 1 [h, t] =>
    match unquoteOp h with
    | none => .error "malformed meta.Op in proposal"
    | some op =>
      match opsOfValue t with
      | .error e => .error e
      | .ok ops => .ok (op :: ops)
  | _ => .error "proposal is not a meta.List"

/-- Decoding the quotation of a list of operations returns exactly those operations. -/
theorem opsOfValue_quoteOps : (ops : List MetaOp) → {v : Value} → quoteOps ops = some v →
    opsOfValue v = .ok ops
  | [], v, h => by
      simp only [quoteOps, Option.some.injEq] at h
      subst h; rfl
  | op :: ops, v, h => by
      simp only [quoteOps] at h
      cases hq : quoteOp op with
      | none => simp [hq] at h
      | some w =>
        cases hr : quoteOps ops with
        | none => simp [hq, hr] at h
        | some r =>
          simp [hq, hr] at h
          subst h
          simp [qCons, opsOfValue, unquote_quoteOp hq, opsOfValue_quoteOps ops hr]

theorem valTy_quoteOps {P : Program} (hm : HasMeta P) : (ops : List MetaOp) → {v : Value} →
    quoteOps ops = some v → ValTy P v (tList tOp)
  | [], v, h => by
      simp only [quoteOps, Option.some.injEq] at h
      subst h; exact valTy_qNil hm _
  | op :: ops, v, h => by
      simp only [quoteOps] at h
      cases hq : quoteOp op with
      | none => simp [hq] at h
      | some w =>
        cases hr : quoteOps ops with
        | none => simp [hq, hr] at h
        | some r =>
          simp [hq, hr] at h
          subst h
          exact valTy_qCons hm (valTy_quoteOp hm hq) (valTy_quoteOps hm ops hr)

end Meta
end Noema

import Noema.Ingest.AppendSemantics
import Noema.Optimize.Search

/-!
WG-7179. Find repeated list traversal in a checked snapshot. In
`(xs ++ ys) ++ zs`, append traverses the spine of `xs` twice. Moving the
inner append to the right saves one traversal of `xs` when it is nonempty.
These are proposals only. The caller must check the replacement and its
obligations against the live dependencies before committing an edit.
-/
namespace Noema.Optimize.Append
open Noema.Ingest.RecursiveCalls

/-- One rotation, identified within a snapshot by the definition and the
standard `Rewrite.applyAt` path. Both expressions are complete bodies. -/
structure Candidate where
  id : ObjId
  path : List Nat
  before : Expr
  after : Expr
  deriving Repr, DecidableEq

/-- Require the same instantiated operator twice and check the full generic
declarations used by the reference-machine append proof. No identifier or
namespace convention establishes the meaning of the operator. -/
def reassociate? (s : Snapshot) (e : Expr) : Option Expr := do
  let .app (.app (.ref op [a]) (.app (.app (.ref inner [b]) x) y)) z := e | none
  guard (op = inner ∧ a = b)
  let some (.defn d) := s.get? op | none
  let .arrow (.adt t _) _ _ := d.ty | none
  guard (d = appendDefinition t op)
  let some (.type td) := s.get? t | none
  guard (td = listDefinition t)
  let cat (u v : Expr) := Expr.app (.app (.ref op [a]) u) v
  return cat x (cat y z)

/-- In snapshot key order, then preorder within each eligible definition.
Each candidate changes exactly one site in the original body. A scoped
request reads the requested definition directly, without scanning the store. -/
def discover (s : Snapshot) (onlyId : Option ObjId := none) : List Candidate :=
  let defs := match onlyId with
    | none => targets s
    | some id =>
      match s.get? id with
      | some (.defn d) => if eligible id then [(id, d.body)] else []
      | _ => []
  defs.flatMap fun (id, body) =>
    (paths body).filterMap fun path =>
      (Rewrite.applyAt (reassociate? s) path body).map fun updated =>
        ⟨id, path, body, updated⟩

/-- Preserve the source declaration's type parameters and signature. -/
def candidates (s : Snapshot) (onlyId : Option ObjId := none) : List (ObjId × List Nat × SemObject) :=
  (discover s onlyId).filterMap fun c => do
    let some (.defn d) := s.get? c.id | none
    return (c.id, c.path, .defn { d with body := c.after })

end Noema.Optimize.Append

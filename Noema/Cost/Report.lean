import Noema.Cost.Run
import Noema.Graph.Object
/-!
# Work and span per definition (WG-6305)

`report` runs every definition of a snapshot on the cost machine and returns its work `W` and span
`S`.  What is run is stated with each entry (`applied`):

* a definition whose type is not a function: its body is evaluated (`ref d`);
* a function whose parameter type has a default value (`unit`, the numbers, `bool`, `str`, empty
  `bytes`, empty arrays): the function applied to that default (`main ()` for a program entry);
* otherwise the definition is listed with the reason it was not run (generic, or a parameter type
  with no default).

The costs are those of `Noema.Cost.crun` (`crun_agree`: the step count is `Noema.run`'s).  The
report also gives the greedy-scheduler bound `W / P + S` for each requested number of processors
(`Noema.Cost.Sched.brent_div`) and the average parallelism `W / S`.
-/
namespace Noema.Cost
open Noema

/-- A default argument of a type, as an expression. -/
def defaultArg : Ty → Option Expr
  | .unit => some (.lit .unit)
  | .int => some (.lit (.int 0))
  | .bool => some (.lit (.bool false))
  | .str => some (.lit (.str ""))
  | .u64 => some (.lit (.u64 0))
  | .u8 => some (.lit (.u8 0))
  | .u16 => some (.lit (.u16 0))
  | .u32 => some (.lit (.u32 0))
  | .i32 => some (.lit (.i32 0))
  | .i64 => some (.lit (.i64 0))
  | .i8 => some (.lit (.i8 0))
  | .i16 => some (.lit (.i16 0))
  | .u128 => some (.lit (.u128 0 0))
  | .i128 => some (.lit (.i128 0 0))
  | .char => some (.lit (.char (Char.ofNat 97)))
  | .f32 => some (.lit (.f32 0))
  | .f64 => some (.lit (.f64 0))
  | .bytes => some (.lit (.bytes ByteArray.empty))
  | .array t => some (.prim (.arrEmpty t) [])
  | _ => none

/-- The measured cost of one definition. -/
structure DefCost where
  id : DefId
  ty : Ty
  /-- the argument the function was applied to, `none` for a value definition -/
  applied : Option String
  outcome : String
  steps : Nat
  work : Nat
  span : Nat

/-- The outcome in one word, with the failure message, the effect, or the stuck reason. -/
def outcomeBrief : Outcome → String
  | .value _ => "value"
  | .request op _ _ => "request " ++ op
  | .failed m => "failed: " ++ m
  | .stuck w => "stuck: " ++ w
  | .exhausted _ => "exhausted"

/-- The expression to run for a definition, and what it was applied to. -/
def defEntry (id : DefId) (dd : DefDecl) : Except String (Expr × Option String) :=
  if dd.params ≠ 0 then .error "generic (type parameters)"
  else match dd.ty with
    | .arrow dom _ _ =>
      match defaultArg dom with
      | some a => .ok (.app (.ref id []) a, some dom.fmt)
      | none => .error s!"parameter type {dom.fmt} has no default argument"
    | _ => .ok (.ref id [], none)

/-- Run one definition within `fuel` steps. -/
def costDef (P : Program) (fuel : Nat) (id : DefId) (dd : DefDecl) : Except String DefCost := do
  let (e, applied) ← defEntry id dd
  let r := crun P fuel (.start e)
  .ok { id, ty := dd.ty, applied, outcome := outcomeBrief r.outcome, steps := r.steps, work := r.cost.work,
        span := r.cost.span }

/-- Every definition of a snapshot (primitives by their reference definition). -/
def snapshotDefs (s : Snapshot) : List (DefId × DefDecl) :=
  s.entries.filterMap fun (id, o) => match o with
    | .defn d => some (id, d)
    | .primitive p => some (id, p.ref)
    | _ => none

/-- The cost of every definition of a snapshot (`Except`: why it was not run). -/
def report (s : Snapshot) (fuel : Nat) : List (DefId × Except String DefCost) :=
  let P := s.toProgram
  (snapshotDefs s).map fun (id, dd) => (id, costDef P fuel id dd)

/-- Greedy-scheduler time bound on `p` processors (`Sched.brent_div`): `W / p + S`. -/
def DefCost.bound (c : DefCost) (p : Nat) : Nat := c.work / p + c.span

end Noema.Cost

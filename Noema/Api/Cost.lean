import Noema.Api.Optimize
import Noema.Cost.Report
/-!
# `cost.report`: work and span of every definition (WG-6305)

Runs every definition of a revision on the cost machine (`Noema.Cost.crun`: the reference machine
with a cost graph) and reports, per definition, the step count, the work `W`, the span `S`, the
average parallelism `W / S` and, for each number of processors asked for, the time bound a greedy
scheduler guarantees, `W / P + S` (`Noema.Cost.Sched.brent_div`).  No state changes.

Like `Noema.Api.Optimize`, it is written against a `Store` so the server can dispatch
`costMethods` without this module editing `Handle.lean`.
-/
namespace Noema.Api.Cost
open Noema.Json Noema.Cost

/-- A cost method: a pure function of the store. -/
structure CMethod where
  name : String
  summary : String
  params : List (String × String)
  run : Store → J → R J

/-- `n / d` to two decimals, as text (`d = 0` gives `"-"`). -/
def ratio2 (n d : Nat) : String :=
  if d = 0 then "-"
  else
    let h := n * 100 / d
    let f := h % 100
    s!"{h / 100}.{if f < 10 then "0" else ""}{f}"

def encDefCost (procs : List Nat) (c : DefCost) : J :=
  .obj [("id", .str c.id), ("type", .str c.ty.fmt),
        ("applied", match c.applied with | some a => .str a | none => .null),
        ("outcome", .str c.outcome), ("steps", .num c.steps), ("work", .num c.work), ("span", .num c.span),
        ("parallelism", .str (ratio2 c.work c.span)),
        ("greedyBound", .arr (procs.map fun (p : Nat) => .obj [("procs", .num (Int.ofNat p)), ("time", .num (Int.ofNat (c.bound p)))]))]

def decProcs (p : J) : R (List Nat) :=
  match paramOpt p "procs" with
  | none => .ok [1, 4, 16, 64]
  | some (.arr xs) => xs.mapM fun x => match x.getNat? with
      | some n => if n = 0 then fail eParams "procs must be positive" else .ok n
      | none => fail eParams "procs must be natural numbers"
  | some _ => fail eParams "procs must be a list of natural numbers"

def mReport : CMethod :=
  { name := "cost.report",
    summary := "Work W (total operations) and span S (longest dependency chain) of every definition, from the cost machine (the reference machine with a cost graph; steps equal Noema.run's), with parallelism W/S and the greedy-scheduler bound W/P + S per processor count. Functions are applied to a default argument (stated per entry); no state change.",
    params := [("rev|branch", "revision (default: head of main)"),
               ("fuel", "step budget per definition, default 200000"),
               ("defs", "optional list of definition ids (default: every definition)"),
               ("procs", "processor counts for the greedy bound, default [1, 4, 16, 64]")],
    run := fun s p => do
      let (_, rv) ← Optimize.target s p
      let fuel ← pNat p "fuel" 200000
      let procs ← decProcs p
      let only : Option (List String) := match paramOpt p "defs" with
        | some (.arr xs) => some (xs.filterMap fun x => x.getStr?)
        | _ => none
      let keep (id : String) : Bool := match only with | some l => l.contains id | none => true
      let rs := (Noema.Cost.report rv.snapshot fuel).filter fun (id, _) => keep id
      let ok := rs.filterMap fun (_, r) => match r with | .ok c => some (encDefCost procs c) | .error _ => none
      let skipped := rs.filterMap fun (id, r) => match r with
        | .error why => some (J.obj [("id", .str id), ("why", .str why)])
        | .ok _ => none
      .ok (.obj [("rev", .num rv.id), ("fuel", .num fuel), ("definitions", .arr ok), ("skipped", .arr skipped),
                 ("model", .str "work = machine steps + data work; span = longest dependency chain; arguments, constructor fields and function/argument evaluate in parallel, let/case/if/function bodies and arrFold sequentially, arrMap elements in parallel (Noema.Cost.Machine, Noema.Cost.Prim)"),
                 ("guarantee", .str "Noema.Cost.crun_agree, Noema.Cost.cstep_erase, Noema.Cost.cstep_steps, Noema.Cost.Sched.brent_div")]) }

def costMethods : List CMethod := [mReport]

/-- Dispatch one cost method by name. -/
def callCost (s : Store) (m : String) (p : J) : Option (R J) :=
  (costMethods.find? (·.name == m)).map fun meth => meth.run s p

end Noema.Api.Cost

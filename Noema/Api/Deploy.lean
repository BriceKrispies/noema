import Noema.Api.Handle
import Noema.Deploy.Model
import Noema.Build.Named
/-!
# Deployment methods of the machine API

`deploy.create | activate | rollback | step | get`, over the pure model of
`Noema.Deploy.Model`.  They are written against a `Store` and a `DeployState`
(the set of deployments) rather than `ApiState`, so the coordinator can embed
`DeployState` into `ApiState` and dispatch `deployMethods` next to the other
methods without this module editing `Handle.lean`.

Every method either returns a new `DeployState` or fails with a structured
error and the state is unchanged (the caller keeps its old `DeployState`).
-/
namespace Noema.Api.Deploy
open Noema.Json Noema.Deploy

structure DeployState where
  deployments : List Deployment := []

/-- A deployment method: like `Noema.Api.Method`, over a store and the deployment set. -/
structure DMethod where
  name : String
  summary : String
  params : List (String × String)
  run : Store → DeployState → J → R (DeployState × J)

/-! ## Encoders -/

def encFrame (f : Deploy.Version) : J :=
  .obj [("rev", .num f.rev), ("state", encValue f.state)]

def encDeployment (d : Deployment) : J :=
  .obj [("name", .str d.name), ("machine", .str d.machine), ("fuel", .num d.fuel),
        ("rev", .num d.cur.rev), ("state", encValue d.cur.state),
        ("history", .arr (d.history.map encFrame)),
        ("next", strs ["deploy.step", "deploy.activate", "deploy.rollback"])]

/-- Structured error: code, message and machine-readable data. -/
def encDeployError : DeployError → Int × String × J
  | .illTyped ds => (eType, "the revision does not type check",
      .obj [("problem", .str "typeErrors"),
            ("errors", .arr (ds.map fun (id, d) => .obj [("object", .str id), ("diagnostic", encDiag d)]))])
  | .noMachine id => (eNotFound, s!"no machine '{id}' in the revision", .obj [("problem", .str "noMachine"), ("machine", .str id)])
  | .badInit why => (eType, "initial state rejected", .obj [("problem", .str "badInit"), ("why", .str why)])
  | .initFailed => (eRejected, "initial state could not be computed", .obj [("problem", .str "initFailed")])
  | .stateTypeChanged o n => (eType, "state type changed; a migration is required",
      .obj [("problem", .str "stateTypeChanged"), ("old", encTy o), ("new", encTy n),
            ("next", strs ["deploy.activate with a 'migration' expression"])])
  | .badMigration why => (eType, "migration rejected", .obj [("problem", .str "badMigration"), ("why", .str why)])
  | .migrationFailed why => (eRejected, "migration failed", .obj [("problem", .str "migrationFailed"), ("why", .str why)])
  | .invariantViolated i => (eRejected, s!"invariant {i} of the new revision does not hold on the migrated state",
      .obj [("problem", .str "invariantViolated"), ("index", .num i), ("unchanged", .bool true)])
  | .nothingToRollback => (eRejected, "no earlier version to roll back to", .obj [("problem", .str "nothingToRollback")])

def failDeploy (e : DeployError) : R α :=
  let (c, m, d) := encDeployError e
  fail c m d

/-! ## Parameters -/

def revOfStore (s : Store) (p : J) : R Revision := do
  let r ← match paramOpt p "rev" with
    | some j => match j.getNat? with | some n => .ok n | none => fail eParams "rev must be a natural number"
    | none =>
      let b := match paramOpt p "branch" with | some (.str b) => b | _ => Store.mainBranch
      match s.head b with | some h => .ok h | none => fail eNotFound s!"no branch '{b}'"
  if isolatedHistory s r then fail eRejected "cannot deploy an isolated candidate"
  match s.getRev r with
  | some rv => .ok rv
  | none => fail eNotFound s!"no revision {r}"

def findDeployment (ds : DeployState) (name : String) : R Deployment :=
  match ds.deployments.find? (·.name == name) with
  | some d => .ok d
  | none => fail eNotFound s!"no deployment '{name}'" (.obj [("next", strs ["deploy.create"])])

def replaceDeployment (ds : DeployState) (d : Deployment) : DeployState :=
  ⟨ds.deployments.map fun x => if x.name == d.name then d else x⟩

/-! ## Methods -/

def mCreate : DMethod :=
  { name := "deploy.create", summary := "Deploy a machine of a revision: type check, compute and verify the initial state.",
    params := [("name", "new deployment name"), ("machine", "machine id"), ("rev|branch", "revision (default: head of main)"),
               ("fuel", "per-evaluation budget, default 100000")],
    run := fun s ds p => do
      let name ← pStr p "name"
      if (ds.deployments.find? (·.name == name)).isSome then
        fail eRejected s!"deployment '{name}' already exists" (.obj [("next", strs ["deploy.get"])])
      let mid ← pStr p "machine"
      let rv ← revOfStore s p
      let fuel ← pNat p "fuel" 100000
      match create name mid rv.id rv.snapshot fuel with
      | .error e => failDeploy e
      | .ok d => .ok (⟨ds.deployments ++ [d]⟩, encDeployment d) }

def mActivate : DMethod :=
  { name := "deploy.activate", summary := "Move a deployment to another revision, hot-reloading or migrating its state; all or nothing.",
    params := [("name", "deployment"), ("rev|branch", "target revision"),
               ("migration", "optional closed function Old -> New (required when the state type changes)")],
    run := fun s ds p => do
      let d ← findDeployment ds (← pStr p "name")
      let rv ← revOfStore s p
      let mig ← match paramOpt p "migration" with
        | none => .ok none
        | some j => do .ok (some (← liftD (decExpr j)))
      match activate d rv.id rv.snapshot mig with
      | .error e => failDeploy e
      | .ok d' => .ok (replaceDeployment ds d', .obj [("deployment", encDeployment d'), ("from", .num d.cur.rev),
          ("migrated", .bool mig.isSome), ("guarantee", .str "Noema.Deploy.activate_invariants, activate_typed, activate_atomic")]) }

def mRollback : DMethod :=
  { name := "deploy.rollback", summary := "Restore the previous version of a deployment with the state it had when replaced.",
    params := [("name", "deployment")],
    run := fun _ ds p => do
      let d ← findDeployment ds (← pStr p "name")
      match rollback d with
      | .error e => failDeploy e
      | .ok d' => .ok (replaceDeployment ds d', .obj [("deployment", encDeployment d'),
          ("guarantee", .str "Noema.Deploy.rollback_restores")]) }

def mStep : DMethod :=
  { name := "deploy.step", summary := "Apply one transition request to a deployment (guard and invariants enforced; a rejection leaves it unchanged).",
    params := [("name", "deployment"), ("transition", "transition name"), ("param", "parameter value")],
    run := fun _ ds p => do
      let d ← findDeployment ds (← pStr p "name")
      let t ← pStr p "transition"
      let v ← liftD (decValue 64 (← param p "param"))
      let (d', verdict) := Deploy.step d t v
      .ok (replaceDeployment ds d', .obj [("transition", .str t), ("verdict", .str (reprStr verdict)),
          ("accepted", .bool (match verdict with | Verdict.accepted => true | _ => false)),
          ("state", encValue d'.cur.state), ("rev", .num d'.cur.rev),
          ("guarantee", .str "Noema.Deploy.step_good, step_rejected_unchanged")]) }

def mGet : DMethod :=
  { name := "deploy.get", summary := "One deployment by name, or all deployments.",
    params := [("name", "optional deployment name")],
    run := fun _ ds p => do
      match paramOpt p "name" with
      | some (.str n) => do .ok (ds, encDeployment (← findDeployment ds n))
      | _ => .ok (ds, .obj [("deployments", .arr (ds.deployments.map encDeployment))]) }

def deployMethods : List DMethod := [mCreate, mActivate, mRollback, mStep, mGet]

/-- Dispatch one deployment method by name. -/
def callDeploy (s : Store) (ds : DeployState) (m : String) (p : J) : Option (R (DeployState × J)) :=
  (deployMethods.find? (·.name == m)).map fun meth => meth.run s ds p

/-! ## Demonstration

A counter with the invariant `state <= 100`.  Revision 1 deploys it; revision 2
keeps the type.  A hot reload keeps the state; a migration doubles it; a
migration that would break the new invariant is refused and nothing changes;
rollback restores the exact earlier state.  Checked at build time. -/

open N in
private def ex (n : NExpr) : Expr := match n.toDB [] with | .ok e => e | .error _ => default

private def counterMachine (limit : Int) : MachineDecl :=
  { state := .int, init := ex (N.int 0)
    transitions := [TransitionDecl.mk "add" .int []
      (ex (N.lam "s" .int (.arrow .int [] .bool) (N.lam "p" .int .bool (N.le (N.int 0) (N.v "p")))))
      (ex (N.lam "s" .int (.arrow .int [] .int) (N.lam "p" .int .int (N.add (N.v "s") (N.v "p")))))]
    invariants := [ex (N.lam "s" .int .bool (N.le (N.v "s") (N.int limit)))] }

private def demoStore : Store :=
  let s0 := Store.initial
  let (s1, _) := s0.commitRev "main" [0] (Snapshot.empty.insert "m.counter" (.machine (counterMachine 100))) "t" "v1" 1 []
  let (s2, _) := s1.commitRev "main" [1] (Snapshot.empty.insert "m.counter" (.machine (counterMachine 100))) "t" "v2" 2 []
  s2

private def intJ (n : Int) : J := .obj [("int", .num n)]

private def doubling : J := encExpr (ex (N.lam "s" .int .int (N.mul (N.v "s") (N.int 2))))

private def call (ds : DeployState) (m : String) (p : List (String × J)) : Option (DeployState × J) :=
  match callDeploy demoStore ds m (.obj p) with
  | some (.ok r) => some r
  | _ => none

private def callErr (ds : DeployState) (m : String) (p : List (String × J)) : Option String :=
  match callDeploy demoStore ds m (.obj p) with
  | some (.error (_, _, d)) => (d.get? "problem").bind J.getStr?
  | _ => none

private def stateOf (ds : DeployState) : Option Int :=
  match ds.deployments.head? with
  | some d => match d.cur.state with | .lit (.int n) => some n | _ => none
  | none => none

private def demo : Option (DeployState × Nat) := do
  let (ds, _) ← call ⟨[]⟩ "deploy.create" [("name", .str "c"), ("machine", .str "m.counter"), ("rev", .num 1)]
  let (ds, _) ← call ds "deploy.step" [("name", .str "c"), ("transition", .str "add"), ("param", intJ 30)]
  let (ds, _) ← call ds "deploy.activate" [("name", .str "c"), ("rev", .num 2)]
  let (ds, _) ← call ds "deploy.activate" [("name", .str "c"), ("rev", .num 1), ("migration", doubling)]
  pure (ds, ds.deployments.head?.map (·.history.length) |>.getD 0)

-- create + step + hot reload + migration: 30 -> 30 -> 60
#guard (demo.bind fun (ds, _) => stateOf ds) == some 60
#guard (demo.map fun (_, n) => n) == some 2

-- a step beyond the invariant is rejected and the state stays
#guard
  match call ⟨[]⟩ "deploy.create" [("name", .str "c"), ("machine", .str "m.counter"), ("rev", .num 1)] with
  | some (ds, _) =>
    match call ds "deploy.step" [("name", .str "c"), ("transition", .str "add"), ("param", intJ 101)] with
    | some (ds', j) => stateOf ds' == some 0 && (j.get? "accepted").bind J.getBool? == some false
    | none => false
  | none => false

-- a migration that breaks the new invariant is refused, state unchanged
#guard
  match call ⟨[]⟩ "deploy.create" [("name", .str "c"), ("machine", .str "m.counter"), ("rev", .num 1)] with
  | some (ds, _) =>
    match call ds "deploy.step" [("name", .str "c"), ("transition", .str "add"), ("param", intJ 60)] with
    | some (ds, _) =>
      callErr ds "deploy.activate" [("name", .str "c"), ("rev", .num 2), ("migration", doubling)] == some "invariantViolated"
        && stateOf ds == some 60
    | none => false
  | none => false

-- rollback restores the exact earlier state and revision
#guard
  match call ⟨[]⟩ "deploy.create" [("name", .str "c"), ("machine", .str "m.counter"), ("rev", .num 1)] with
  | some (ds, _) =>
    match call ds "deploy.step" [("name", .str "c"), ("transition", .str "add"), ("param", intJ 30)] with
    | some (ds, _) =>
      match call ds "deploy.activate" [("name", .str "c"), ("rev", .num 2), ("migration", doubling)] with
      | some (ds2, _) =>
        stateOf ds2 == some 60 &&
        match call ds2 "deploy.rollback" [("name", .str "c")] with
        | some (ds3, _) => stateOf ds3 == some 30 && (ds3.deployments.head?.map (·.cur.rev)) == some 1
        | none => false
      | none => false
    | none => false
  | none => false

-- structured errors: unknown machine, nothing to roll back
#guard callErr ⟨[]⟩ "deploy.create" [("name", .str "c"), ("machine", .str "m.nope"), ("rev", .num 1)] == some "noMachine"
#guard
  match call ⟨[]⟩ "deploy.create" [("name", .str "c"), ("machine", .str "m.counter"), ("rev", .num 1)] with
  | some (ds, _) => callErr ds "deploy.rollback" [("name", .str "c")] == some "nothingToRollback"
  | none => false

end Noema.Api.Deploy

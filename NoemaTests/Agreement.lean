import NoemaTests.NativeTest
import Codegen.Target
/-!
# The shared agreement harness (WG-6697, WG-6498)

What every target is compared with and how: a *case* (`NativeTest.Case`: store definitions, here a snapshot of
named kernel terms whose `main : unit -> τ` is run as `main ()`), the **reference** the reference machine gives
for it (`reference`: type check, lowering to the IR, `refRun`; its outcome line, console and exit code), and the
**comparison** of a target's observation with that reference under the target's agreement hook
(`compare`, `Codegen.Codegen.Target.disagreements` after the normalisation of closure environments).

A target plugs in by running the cases it accepts and returning one `Observation` per case:

* C: `NoemaTests.CBackendTest` (the ingested backend over the IR, one batch executable, compared with `compare`);
* Rust: `NoemaTests.RustAgree` (the lowering of `Codegen.Kernel` from the case's definitions, one executable of
  one module per case).

Cases a target's scan refuses (`Codegen.Kernel.scan`) are not run and are reported by construct id.  Output goes
under `out/`.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NativeTest

namespace NoemaTests.Agreement

mutual
/-- A closure value reduced to its function index: the C backend's closure holds only the environment slots its
body reads (the reference closure holds the whole environment), so the environment of a closure that is part of
a program's result is not part of what must agree. -/
def noClosureEnv : Noema.Json.J → Noema.Json.J
  | .obj kvs =>
    if kvs.any (·.1 == "clo") then .obj (kvs.filter (·.1 == "clo"))
    else .obj (noClosureEnvKvs kvs)
  | .arr xs => .arr (noClosureEnvList xs)
  | j => j
def noClosureEnvList : List Noema.Json.J → List Noema.Json.J
  | [] => []
  | x :: xs => noClosureEnv x :: noClosureEnvList xs
def noClosureEnvKvs : List (String × Noema.Json.J) → List (String × Noema.Json.J)
  | [] => []
  | (k, v) :: kvs => (k, noClosureEnv v) :: noClosureEnvKvs kvs
end

def sameOutcome (c ref : String) : Bool :=
  c == ref ||
  match Noema.Json.parse c, Noema.Json.parse ref with
  | .ok a, .ok b => (noClosureEnv a).render == (noClosureEnv b).render
  | _, _ => false

/-- The reference's answer to a case, and what a target needs to build it. -/
structure Reference where
  name : String
  snap : Snapshot
  eff : EffectiveAuthority
  json : String
  console : String
  exit : Nat

/-- A case's reference run: the snapshot is checked, `main ()` is lowered to the IR and run by `refRun`.  The
outcome must be the one the case expects (`Case.expect`, a prefix) and the console the one it states. -/
def reference (c : Case) : Except String Reference := do
  let s ← match snapshotOf c with
    | .ok s => pure s
    | .error e => throw s!"construction: {e}"
  if let .error _ := Check.checkSnapshot s then throw "ill-typed snapshot"
  let mainTy := match s.toProgram.def? "main" with
    | some d => d.ty
    | none => .unit
  let E := latentEffects mainTy
  if let .error _ := Check.infer s.toProgram [] E entry then throw "ill-typed entry"
  let prog ← match lower s entry with
    | .ok p => pure p
    | .error _ => throw "lowering failed"
  let man : AuthorityManifest :=
    { defaultManifest with requested := requestedOfEntry mainTy, permitted := c.permitted,
                           granted := c.granted, enforced := c.granted,
                           executionPolicy := "differential-test", artifactId := c.name }
  let eff := man.authority
  let (ro, rh) := refRun prog eff c.fuel 1000 {} prog.start
  let refJson := ro.json
  unless refJson.startsWith c.expect do throw s!"reference outcome {refJson} does not start with {c.expect}"
  unless rh.console == c.console do throw s!"reference console {rh.console.quote} expected {c.console.quote}"
  pure { name := c.name, snap := s, eff, json := refJson, console := rh.console, exit := ro.exitCode }

def Reference.observation (r : Reference) : Codegen.Target.Observation :=
  { outcome := r.json, console := r.console, exit := r.exit }

/-- The fields on which a target's observation differs from the reference, under the target's hook. -/
def compare (h : Codegen.Target.AgreementHook) (r : Reference) (got : Codegen.Target.Observation) : List String :=
  let got := if sameOutcome got.outcome r.json then { got with outcome := r.json } else got
  Codegen.Target.disagreements h r.observation got

/-- What a case's run came to, for the report. -/
inductive Verdict where
  /-- the target's scan refused the case: the construct ids -/
  | refused (ids : List String)
  /-- not run by this target, and why (a limit of the target recorded as a gap) -/
  | skipped (why : String)
  /-- the target's output trapped where the reference answers: the answer does not fit the target's integers -/
  | limit
  | agree
  | disagree (fields : List String) (detail : String)

def Verdict.tag : Verdict → String
  | .refused _ => "refused"
  | .skipped _ => "skipped"
  | .limit => "limit"
  | .agree => "agree"
  | .disagree _ _ => "DISAGREE"

end NoemaTests.Agreement

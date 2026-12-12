import NoemaShell.Shell
import NoemaTests.Agreement
import Noema.Api.Handle
/-!
# Agreement cases from a store (WG-6703)

The agreement corpus of `NoemaTests.AgreementCorpus` is built in Lean.  An application's cases are definitions of
a store: definitions `unit -> τ` under a prefix (`--cases PREFIX`, default `case.`), written in the Noema language
(`examples/noema-lang/app-agreement`).  A case may answer any type: the outcome compared is the canonical value.
A case is run as `main ()` of a small snapshot that holds exactly the definitions and types it reaches (by
`deps`) and a `main` that is the case itself: the reference machine runs it, `Codegen.Kernel` lowers the same
definitions, and `NoemaTests.RustAgree --store DB` compares the two.
-/
open Noema Noema.Compile Noema.Authority Noema.Backend NativeTest NoemaTests.Agreement NoemaShell

namespace NoemaTests.StoreAgree

/-- The ids a definition reaches through `deps`, itself first. -/
def closure (s : Snapshot) (root : String) : List String := Id.run do
  let mut seen : Std.HashSet String := {}
  let mut todo := [root]
  let mut out : Array String := #[]
  for _ in [0:s.entries.length + 2] do
    match todo with
    | [] => break
    | x :: rest =>
      todo := rest
      if seen.contains x then continue
      seen := seen.insert x
      match s.get? x with
      | some o =>
        out := out.push x
        todo := o.deps.filter (fun d => !seen.contains d) ++ todo
      | none => pure ()
  return out.toList

/-- The store's case definitions: those under `pre` of type `unit -> τ`, in id order. -/
def caseIds (s : Snapshot) (pre : String := "case.") : List String :=
  let ids := s.entries.filterMap fun (i, o) =>
    match o with
    | .defn d => match d.ty with
      | .arrow .unit _ _ => if i.startsWith pre then some i else none
      | _ => none
    | _ => none
  (ids.toArray.qsort (· < ·)).toList

/-- The snapshot of one case: what it reaches, and `main` = the case. -/
def reduced (s : Snapshot) (caseId : String) : Except String Snapshot := do
  let mut r := Snapshot.empty
  for (t, d) in hostTypes do r := r.insert t (.type d)
  for (op, d) in hostEffects do r := r.insert op (.effect d)
  for id in closure s caseId do
    match s.get? id with
    | some o => r := r.insert id o
    | none => pure ()
  match s.get? caseId with
  | some (.defn d) =>
    match d.ty with
    | .arrow .unit eff cod => pure (r.insert "main" (.defn ⟨0, d.ty, .fn .unit eff cod (.app (.ref caseId []) (.var 0))⟩))
    | _ => throw s!"{caseId} is not a function of unit"
  | _ => throw s!"{caseId} is not a definition"

/-- The reference machine's answer to a snapshot whose `main : unit -> τ` is run as `main ()`. -/
def referenceOf (name : String) (s : Snapshot) (fuel : Nat := 2000000000) : Except String Reference := do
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
    { defaultManifest with requested := requestedOfEntry mainTy, permitted := [],
                           granted := [], enforced := [],
                           executionPolicy := "differential-test", artifactId := name }
  let eff := man.authority
  let (ro, rh) := refRun prog eff fuel 1000 {} prog.start
  pure { name, snap := s, eff, json := ro.json, console := rh.console, exit := ro.exitCode }

/-- The head snapshot of a store. -/
def loadHead (db : String) : IO Snapshot := do
  let (h, sv) ← openServer db
  Sqlite.close h
  match sv.api.store.head Store.mainBranch with
  | some r =>
    match sv.api.store.getRev r with
    | some rv => pure rv.snapshot
    | none => throw (IO.userError "no head revision")
  | none => throw (IO.userError "no head revision")

end NoemaTests.StoreAgree

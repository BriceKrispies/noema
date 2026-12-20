import Noema.Api.Handle
import Noema.Optimize.Append
import Noema.Optimize.Workload
import Noema.Optimize.Search
/-!
# `optimize.propose`: bounded self-optimisation over the machine API

Runs `Noema.Optimize.search` on a revision and returns, without changing any
state, a transaction ready for `txn.commit`:

* `ops`: `[{"put": [id, object]}]`, each definition with its rewritten body;
* `evidence`: `[["equiv:" ++ id, {"rewrite": [[rule, path], ...]}]]`, keyed
  like the pipeline's equivalence obligations (`Txn.equivKey`);
* per-definition cost deltas;
* a `Txn.previewIn` preview under the certificate-checking verifier
  (`Noema.Optimize.certVerifier`).

Written against a `Store` (pattern of `Noema.Api.Deploy`) so the coordinator
can dispatch `optimizeMethods` without this module editing `Handle.lean`.
The API verifier replays rewrite certificates through `checkEvidenceCert`.

`optimize.select` measures individual rewrites on caller-supplied workloads.
It returns a choice without automatically authorizing a transaction.

`optimize.appendCandidates` is a separate, read-only discovery query.
Its results are uncertified suggestions for one definition, with no
transaction, evidence, cost claim or permission to replace the definition.
-/
namespace Noema.Api.Optimize
open Noema.Json Noema.Optimize

/-- An optimisation method: a pure function of the store. -/
structure OMethod where
  name : String
  summary : String
  params : List (String × String)
  run : Store → J → R J

/-! ## Parameters -/

/-- The branch named by `branch` (default `main`) and the revision named by
`rev` (default: that branch's head). -/
def target (s : Store) (p : J) : R (String × Revision) := do
  let b := match paramOpt p "branch" with | some (.str b) => b | _ => Store.mainBranch
  let r ← match paramOpt p "rev" with
    | some j => match j.getNat? with | some n => .ok n | none => fail eParams "rev must be a natural number"
    | none => match s.head b with | some h => .ok h | none => fail eNotFound s!"no branch '{b}'"
  match s.getRev r with
  | some rv => .ok (b, rv)
  | none => fail eNotFound s!"no revision {r}"

def budgetOf (p : J) : R Budget := do
  let d : Budget := {}
  .ok { maxSteps := ← pNat p "maxSteps" d.maxSteps, maxObjects := ← pNat p "maxObjects" d.maxObjects,
        maxGrowth := ← pNat p "maxGrowth" d.maxGrowth }

/-! ## The transaction -/

/-- The rewritten object of a proposal (the snapshot's declaration with the new body). -/
def proposalObject (snap : Snapshot) (pr : Noema.Optimize.Proposal) : Option SemObject :=
  match snap.get? pr.id with
  | some (.defn d) => some (.defn { d with body := pr.newBody })
  | _ => none

def proposalOps (snap : Snapshot) (ps : List Noema.Optimize.Proposal) : List Op :=
  ps.filterMap fun pr => (proposalObject snap pr).map (Op.put pr.id)

def proposalEvidence (ps : List Noema.Optimize.Proposal) : List (PropId × Evidence) :=
  ps.map fun pr => (Txn.equivKey pr.id, .rewrite pr.steps)

/-- The optimisation transaction for a revision on a branch. -/
def proposeTxn (b : String) (rv : Revision) (ps : List Noema.Optimize.Proposal) (time : Nat) : Txn :=
  { branch := b, base := rv.id, ops := proposalOps rv.snapshot ps, author := "optimizer", role := "agent",
    message := s!"optimize: {ps.length} definitions rewritten with certificates", time,
    evidence := proposalEvidence ps }

/-! ## Encoders -/

def encOp : Op → J
  | .put id o => .obj [("put", .arr [.str id, encObject o])]
  | .remove id => .obj [("remove", .str id)]

def encProposal (pr : Noema.Optimize.Proposal) : J :=
  .obj [("id", .str pr.id), ("steps", .arr (pr.steps.map encRwStep)),
        ("costBefore", .num pr.costBefore), ("costAfter", .num pr.costAfter),
        ("delta", .num (Int.ofNat pr.costAfter - Int.ofNat pr.costBefore)),
        ("sizeBefore", .num (Rewrite.size pr.oldBody)), ("sizeAfter", .num (Rewrite.size pr.newBody)),
        ("oldBody", encExpr pr.oldBody), ("newBody", encExpr pr.newBody)]

def encEvidenceEntry (e : PropId × Evidence) : J := .arr [.str e.1, encEvidence e.2]

/-! ## Methods -/

def mPropose : OMethod :=
  { name := "optimize.propose",
    summary := "Propose certified semantics-preserving rewrites of definition bodies that strictly lower cost (no state change).",
    params := [("rev|branch", "revision (default: head of main)"),
               ("maxSteps", "total rule applications, default 256"),
               ("maxObjects", "definitions examined, default 1024"),
               ("maxGrowth", "allowed size growth per definition, default 0")],
    run := fun s p => do
      let (b, rv) ← target s p
      let bud ← budgetOf p
      let ps := search rv.snapshot bud
      let t := proposeTxn b rv ps s.clock
      let pv ← match Txn.previewIn certVerifier s t with
        | .ok pv => .ok (encPreview pv)
        | .error r => fail eRejected "preview rejected" (encRejection r)
      let ops := t.ops.map encOp
      let ev := t.evidence.map encEvidenceEntry
      .ok (.obj [("rev", .num rv.id), ("branch", .str b),
                 ("proposals", .arr (ps.map encProposal)),
                 ("ops", .arr ops), ("evidence", .arr ev),
                 ("costBefore", .num (ps.map (·.costBefore)).sum),
                 ("costAfter", .num (ps.map (·.costAfter)).sum),
                 ("txn", .obj [("branch", .str b), ("base", .num rv.id), ("ops", .arr ops), ("evidence", .arr ev),
                               ("author", .str t.author), ("message", .str t.message)]),
                 ("preview", pv),
                 ("guarantee", .str "Noema.Optimize.search_cert_ok, search_obsEq, search_refs, search_cost_lt, checkEvidenceCert_proven_sound"),
                 ("next", strs ["txn.commit with the 'txn' fields"])]) }

/-- Return the single-site rotations in expression preorder. The original
revision is used for every candidate, including the operator lookups. -/
def mAppendCandidates : OMethod :=
  { name := "optimize.appendCandidates",
    summary := "List uncertified append reassociations in one stored definition (read only).",
    params := [("rev", "revision number"), ("id", "one eligible definition id")],
    run := fun s p => do
      let .obj fields := p | fail eParams "expected an object with rev and id"
      unless fields.countP (·.1 == "id") == 1 && fields.countP (·.1 == "rev") == 1 do
        fail eParams "expected exactly one rev and one id"
      let some rev := (← param p "rev").getNat? | fail eParams "rev must be a natural number"
      let id ← pStr p "id"
      let some rv := s.getRev rev | fail eNotFound s!"no revision {rev}"
      let some (.defn _) := rv.snapshot.get? id | fail eNotFound s!"no definition '{id}' in revision {rev}"
      unless eligible id do fail eParams s!"ineligible optimization target '{id}'"
      let edits := (Noema.Optimize.Append.candidates rv.snapshot (some id)).map fun (_, path, obj) =>
        J.obj [("path", .arr (path.map fun i => .num (.ofNat i))), ("object", encObject obj)]
      return .obj [("rev", .num rv.id), ("id", .str id), ("candidates", .arr edits)] }

private def readCalls (p : J) : R (List Workload.Call) := do
  let .arr calls ← param p "calls" | fail eParams "expected a list of calls"
  if calls.isEmpty then fail eParams "empty workload"
  calls.mapM fun call => do
    let .arr [.str id, .arr args] := call | fail eParams "expected [id, arguments]"
    return (id, ← liftD (args.mapM (decValue 256)))

private def encSteps (xs : Workload.Trace) : J :=
  .arr (xs.map fun x => .num x.2)

/-- Only the store supplies alternatives and measurements. A client cannot
supply its own cheaper cost, observation or replacement. Calls may target
callers of the edited function. No host effects are serviced. -/
def mSelect : OMethod :=
  { name := "optimize.select",
    summary := "Measure a revision and select the first cheapest non-regressing candidate. Read only. Requires separate proof before use.",
    params := [("rev", "revision number"), ("id", "one eligible definition id"),
      ("family", "registry or append"), ("calls", "nonempty list of [id, arguments]"),
      ("fuel", "reference steps per call, default 100000"),
      ("maxTrials", "candidate budget, default 256")],
    run := fun s p => do
      let .obj fields := p | fail eParams "expected parameters"
      unless (fields.map Prod.fst).Nodup do fail eParams "duplicate parameter"
      let some rev := (← param p "rev").getNat? | fail eParams "rev must be a natural number"
      let some rv := s.getRev rev | fail eNotFound s!"no revision {rev}"
      let id ← pStr p "id"
      unless eligible id do fail eParams s!"ineligible optimization target '{id}'"
      let snap := rv.snapshot
      let some (.defn d) := snap.get? id | fail eNotFound s!"no definition '{id}' in revision {rev}"
      let calls ← readCalls p
      let fuel ← pNat p "fuel" 100000
      let budget ← pNat p "maxTrials" 256
      let family ← pStr p "family"
      let edits : List (Noema.Optimize.Step × Expr) ← match family with
        | "registry" => pure (Noema.Optimize.candidates d.body)
        | "append" => pure ((Noema.Optimize.Append.discover snap (some id)).map fun c =>
          (("List.append_assoc", c.path), c.after))
        | _ => fail eParams "expected registry or append"
      if edits.length > budget then fail eParams "candidate budget exceeded"
      let before ← liftD (Workload.observe snap.toProgram fuel calls)
      let mut trials := []
      for ((rule, path), body) in edits, ordinal in [:edits.length] do
        let obj := SemObject.defn { d with body }
        let trial := (snap.insert id obj).toProgram
        if let .error diag := Check.checkObject trial id obj then
          fail eType "ill-typed candidate" (encDiag diag)
        let after ← liftD (Workload.observe trial fuel calls)
        trials := ((ordinal, rule, path, obj), after) :: trials
      let best := match Workload.choose before trials.reverse with
        | none => J.null
        | some ((ordinal, rule, path, obj), after) =>
          .obj [("ordinal", .num ordinal), ("rule", .str rule),
            ("path", .arr (path.map fun i => .num (.ofNat i))), ("object", encObject obj),
            ("steps", encSteps after)]
      return .obj [("rev", .num rev), ("id", .str id), ("family", .str family),
        ("baseline", encSteps before), ("count", .num edits.length), ("selected", best)] }

def optimizeMethods : List OMethod := [mPropose, mAppendCandidates, mSelect]

/-- Dispatch one optimisation method by name. -/
def callOptimize (s : Store) (m : String) (p : J) : Option (R J) :=
  (optimizeMethods.find? (·.name == m)).map fun meth => meth.run s p

/-! ## Demonstration

Revision 2 adds `app.k`, a constant with foldable arithmetic, a dead `let`
and an `if true`; `app.inc`, a function whose body multiplies by a constant
`1 * 3`; and `meta.k`, a foldable definition in the reflection namespace,
which the optimiser must not touch.  `optimize.propose` returns two
proposals; the transaction it returns (decoded from its JSON like any
`txn.commit` request) commits under `certVerifier` and the default policy
without `authorizedChanges`; a tampered certificate is rejected. -/

private def lit (n : Int) : Expr := .lit (.int n)

/-- `let 5 in (2 * 3) + (if true then 4 else 0)`: `let` value unused. -/
private def kBody : Expr :=
  .letE (lit 5) (.prim .intAdd [.prim .intMul [lit 2, lit 3], .ite (.lit (.bool true)) (lit 4) (lit 0)])

/-- `fn (x : int) => x + 1 * 3`. -/
private def incBody : Expr :=
  .fn .int [] .int (.prim .intAdd [.var 0, .prim .intMul [lit 1, lit 3]])

private def seedSnapshot : Snapshot :=
  ((genesisSnapshot.insert "app.k" (.defn { params := 0, ty := .int, body := kBody })).insert
    "app.inc" (.defn { params := 0, ty := .arrow .int [] .int, body := incBody })).insert
    "meta.k" (.defn { params := 0, ty := .int, body := .prim .intAdd [lit 1, lit 1] })

private def demoStore : Store :=
  (genesisStore.commitRev Store.mainBranch [1] seedSnapshot "t" "seed" 1 []).1

private def demoResult : Option J :=
  match callOptimize demoStore "optimize.propose" (.obj [("branch", .str "main")]) with
  | some (.ok j) => some j
  | _ => none

private def demoTxn : Option Txn := do
  let j ← demoResult
  let tj ← j.get? "txn"
  match decTxn { store := demoStore, policy := defaultPolicy } tj with
  | .ok t => some t
  | .error _ => none

private def commits (t : Txn) : Bool :=
  match Txn.commit certVerifier defaultPolicy demoStore t with
  | .ok _ => true
  | .error _ => false

private def rejectedUnauthorized (t : Txn) : Bool :=
  match Txn.commit certVerifier defaultPolicy demoStore t with
  | .error (.unauthorizedChange _) => true
  | _ => false

private def newBodyOf (t : Txn) (id : ObjId) : Option Expr :=
  t.ops.findSome? fun op => match op with
    | .put i (.defn d) => if i == id then some d.body else none
    | _ => none

/-- Drop the last step of every certificate. -/
private def tamper (t : Txn) : Txn :=
  { t with evidence := t.evidence.map fun (k, e) => match e with
      | .rewrite st => (k, .rewrite st.dropLast)
      | e => (k, e) }

-- two proposals (app.k, app.inc); meta.k untouched
#guard (((demoResult.bind (·.get? "proposals")).bind J.getArr?).map List.length) == some 2
#guard (demoTxn.map fun t => t.ops.map Op.target) == some ["app.inc", "app.k"]
-- the bodies are optimised: 10 and fn x => x + 3
#guard (demoTxn.bind fun t => newBodyOf t "app.k") == some (lit 10)
#guard (demoTxn.bind fun t => newBodyOf t "app.inc") ==
  some (.fn .int [] .int (.prim .intAdd [.var 0, lit 3]))
-- no authorizedChanges, and the commit with the certificates is accepted
#guard (demoTxn.map fun t => t.authorizedChanges.isEmpty && commits t) == some true
-- a tampered certificate is rejected (the equivalence obligation stays unresolved)
#guard (demoTxn.map fun t => rejectedUnauthorized (tamper t)) == some true
-- a certificate for another body is rejected as well
#guard (demoTxn.map fun t => rejectedUnauthorized
  { t with evidence := t.evidence.map fun (k, _) => (k, .rewrite [("constant-fold", [1])]) }) == some true

end Noema.Api.Optimize

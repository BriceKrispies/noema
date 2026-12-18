import Noema.Api.Codec
import Noema.Graph.DataEval
import Noema.Txn.Pipeline
import Noema.Primitive.Plan
import Noema.Txn.Proposal
import Noema.Txn.Rebase
import Noema.Merge.ThreeWay
import Noema.Proof.Obligation
import Noema.Sim.Drive
import Noema.Semantics.Machine
import Noema.Project.Text
import Noema.Meta.Package
import Noema.Meta.Propose
import Noema.Authority
import Noema.Optimize.Cert
/-!
# The machine-oriented programming interface (pure)

`handle : ApiState → J → ApiState × J` is the whole agent interface: the
JSON-RPC shell (`NoemaShell.Rpc`) only moves bytes and persists the store.
Every operation returns structured data; errors carry machine-readable codes
and diagnostics; results suggest valid next operations where they are
mechanically known.

Trusted foundation: the store's genesis revision (revision 1 on `main`)
installs the host effect vocabulary (`host.*`) and the reflection package
(`meta.*`).  These namespaces are not writable by any transaction
(`trustedNs`), so programs may reference but never redefine them.
-/
namespace Noema.Api
open Noema.Json

/-! ## State -/

/-- A recorded execution, for causal inspection and replay. -/
structure TraceRecord where
  id : Nat
  rev : RevId
  expr : Expr
  responses : List Value
  /-- the run-time argument the expression was applied to (`expr.eval` with `arg`) -/
  arg : Option Value := none
  outcome : String
  events : List Event
  steps : Nat

structure ApiState where
  store : Store
  policy : CommitPolicy
  traces : List TraceRecord := []
  nextTrace : Nat := 0
  /-- Compilation policy: host capabilities executables may be permitted at all
  (set by the operator, never by the API). -/
  permitted : Authority.Policy := []
  /-- Operator policy for backends: which agreement evidence lets a primitive's fast path
  replace its reference definition (default: `proven` only; never set by the API). -/
  primPolicy : Primitive.Policy := {}

/-- Trusted declarations installed at genesis. -/
def foundation : List (ObjId × SemObject) :=
  (Authority.hostTypes.map fun (id, d) => (id, .type d)) ++
  (Authority.hostEffects.map fun (id, d) => (id, .effect d)) ++
  Meta.metaPackage

def genesisSnapshot : Snapshot :=
  foundation.foldl (fun s (id, o) => s.insert id o) Snapshot.empty

/-- The initial store: revision 0 (empty) and revision 1 (trusted foundation)
on `main`. -/
def genesisStore : Store :=
  (Store.commitRev Store.initial Store.mainBranch [0] genesisSnapshot
    "noema" "genesis: trusted foundation" 0 []).1

/-- Default commit policy: one role `agent` that may write every non-trusted
identity; protected contracts need proof or runtime enforcement. -/
def defaultPolicy : CommitPolicy :=
  { roles := [{ name := "agent", prefixes := [""] }],
    requireProofs := true,
    accepted := [.proven, .runtimeEnforced] }

def ApiState.init (policy : CommitPolicy := defaultPolicy) : ApiState :=
  { store := genesisStore, policy }

/-- Evidence checker of the API: the verified checkers plus rewrite certificates. -/
def verifier : Verifier := ⟨Optimize.checkEvidenceCert⟩

/-! ## Responses -/

def ok (id : J) (result : J) : J := .obj [("jsonrpc", .str "2.0"), ("id", id), ("result", result)]

def err (id : J) (code : Int) (msg : String) (data : J := .null) : J :=
  .obj [("jsonrpc", .str "2.0"), ("id", id), ("error", .obj [("code", .num code), ("message", .str msg), ("data", data)])]

/-- Error codes. -/
def eParse : Int := -32700
def eInvalid : Int := -32600
def eMethod : Int := -32601
def eParams : Int := -32602
def eRejected : Int := 1
def eNotFound : Int := 2
def eType : Int := 3

abbrev R := Except (Int × String × J)

def fail (code : Int) (msg : String) (data : J := .null) : R α := .error (code, msg, data)

def liftD (x : D α) : R α := match x with
  | .ok a => .ok a
  | .error m => fail eParams m

def param (p : J) (k : String) : R J := match p.get? k with
  | some v => .ok v
  | none => fail eParams s!"missing parameter '{k}'"

def paramOpt (p : J) (k : String) : Option J := match p.get? k with
  | some .null => none
  | x => x

def pStr (p : J) (k : String) : R String := do
  match (← param p k).getStr? with | some s => .ok s | none => fail eParams s!"parameter '{k}' must be a string"

def pNat (p : J) (k : String) (dflt : Nat) : R Nat :=
  match paramOpt p k with
  | none => .ok dflt
  | some j => match j.getNat? with | some n => .ok n | none => fail eParams s!"parameter '{k}' must be a natural number"

def pBool (p : J) (k : String) (dflt : Bool) : Bool :=
  match paramOpt p k with | some (.bool b) => b | _ => dflt

def strs (xs : List String) : J := .arr (xs.map .str)

/-! ## Encoders for reports -/

def encDiag (d : Check.Diag) : J := .str (reprStr d)

def encProblem : Problem → J
  | .emptyId => .obj [("problem", .str "emptyId")]
  | .removeMissing id => .obj [("problem", .str "removeMissing"), ("id", .str id)]
  | .notWF => .obj [("problem", .str "notWellFormed")]
  | .danglingRef s d => .obj [("problem", .str "danglingRef"), ("from", .str s), ("to", .str d)]
  | .typeErrors ds => .obj [("problem", .str "typeErrors"),
      ("errors", .arr (ds.map fun (id, d) => .obj [("object", .str id), ("diagnostic", encDiag d)]))]
  | .requiredMissing p => .obj [("problem", .str "requiredMissing"), ("prop", .str p)]

def encStatusList (xs : List (PropId × VStatus)) : J :=
  .arr (xs.map fun (p, s) => .obj [("prop", .str p), ("status", .str s.name)])

def encRejection : Rejection → J
  | .noBranch b => .obj [("rejection", .str "noBranch"), ("branch", .str b)]
  | .noRevision r => .obj [("rejection", .str "noRevision"), ("rev", .num r)]
  | .conflict h => .obj [("rejection", .str "conflict"), ("head", .num h),
      ("next", strs ["txn.rebase", "rev.diff"])]
  | .draft => .obj [("rejection", .str "draft")]
  | .invalid ps => .obj [("rejection", .str "invalid"), ("problems", .arr (ps.map encProblem))]
  | .needsApproval g n => .obj [("rejection", .str "needsApproval"), ("got", .num g), ("need", .num n),
      ("next", strs ["txn.propose", "proposal.approve"])]
  | .unauthorizedWrite ids => .obj [("rejection", .str "unauthorizedWrite"), ("ids", strs ids)]
  | .authorityForbidden ops => .obj [("rejection", .str "authorityForbidden"), ("ops", strs ops)]
  | .contractRemoved ps => .obj [("rejection", .str "contractRemoved"), ("props", strs ps)]
  | .disproven ks => .obj [("rejection", .str "disproven"), ("props", strs ks)]
  | .contractUnverified ks => .obj [("rejection", .str "contractUnverified"), ("props", encStatusList ks),
      ("next", strs ["prop.check", "txn.preview"])]
  | .unauthorizedChange ks => .obj [("rejection", .str "unauthorizedChange"), ("obligations", encStatusList ks),
      ("next", strs ["optimize.propose (certified rewrites)", "authorizedChanges", "evidence"])]
  | .rebaseConflict ids => .obj [("rejection", .str "rebaseConflict"), ("ids", strs ids)]
  | .branchExists b => .obj [("rejection", .str "branchExists"), ("branch", .str b)]
  | .proposal m => .obj [("rejection", .str "proposal"), ("message", .str m)]
  | .primitiveRefused rs => .obj [("rejection", .str "primitiveRefused"),
      ("primitives", .arr (rs.map fun (id, why) => .obj [("primitive", .str id), ("reason", .str why)])),
      ("next", strs ["evidence.check (a Lean proof of the agreement obligation)", "a bounded-verified differential row list", "drop the fast path"])]

def encDiff (d : Diff) : J := .obj [("added", strs d.added), ("removed", strs d.removed), ("changed", strs d.changed)]

def encClass : ChangeClass → String
  | .added => "added" | .removed => "removed" | .structural => "structural"
  | .annotation => "annotation" | .behavioural => "behavioural"

def encVerified (v : Verified) : J :=
  .obj [("obligation", .str v.ob.key), ("kind", .str (reprStr v.ob.kind)),
        ("statement", match v.ob.stmt with | some p => encProp p | none => .null),
        ("status", .str v.status.name), ("message", .str v.msg)]

def encPreview (pv : Preview) : J :=
  .obj [("diff", encDiff pv.diff),
        ("problems", .arr (pv.problems.map encProblem)),
        ("changes", .arr (pv.analysis.classes.map fun (id, c) => .obj [("id", .str id), ("class", .str (encClass c))])),
        ("affected", strs (pv.analysis.affectedOld ++ pv.analysis.affectedNew).eraseDups),
        ("newHostOps", strs pv.analysis.newHostOps),
        ("obligations", .arr (pv.verified.map encVerified))]

/-- A revision from its id, parents, snapshot id (hex), metadata and number of objects. -/
def encRevWith (id : RevId) (parents : List RevId) (sid : String) (info : RevInfo) (n : Nat) : J :=
  .obj [("rev", .num id), ("parents", .arr (parents.map fun p => J.num (Int.ofNat p))), ("snapshot", .str sid),
        ("author", .str info.author), ("message", .str info.message), ("time", .num info.time),
        ("verification", encStatusList info.summary), ("objects", .num n)]

def encRevision (r : Revision) : J := encRevWith r.id r.parents r.snapId.hex r.info r.snapshot.entries.length

def encEvent : Event → J
  | .request op a => .obj [("event", .str "request"), ("op", .str op), ("arg", encValue a)]
  | .response v => .obj [("event", .str "response"), ("value", encValue v)]
  | .abort r => .obj [("event", .str "abort"), ("reason", .str r)]
  | .failure m => .obj [("event", .str "failure"), ("message", .str m)]
  | .final v => .obj [("event", .str "final"), ("value", encValue v)]
  | .stuck w => .obj [("event", .str "stuck"), ("why", .str w)]
  | .outOfFuel => .obj [("event", .str "outOfFuel")]
  | .needResponse op => .obj [("event", .str "needResponse"), ("op", .str op)]

def encDriveOutcome : DriveOutcome → J
  | .value v => .obj [("outcome", .str "value"), ("value", encValue v)]
  | .failed m => .obj [("outcome", .str "failed"), ("message", .str m)]
  | .stuck w => .obj [("outcome", .str "stuck"), ("why", .str w)]
  | .aborted r => .obj [("outcome", .str "aborted"), ("reason", .str r)]
  | .exhausted _ => .obj [("outcome", .str "exhausted")]
  | .needResponse op a _ => .obj [("outcome", .str "needResponse"), ("op", .str op), ("arg", encValue a),
      ("next", strs ["expr.eval with an extended 'responses' list"])]

/-! ## Lookups -/

/-- The revision a request names (`rev`, or the head of `branch`, default `main`), before it is looked up. -/
def revIdIn (branches : List (String × RevId)) (p : J) : R RevId :=
  match paramOpt p "rev" with
  | some j => match j.getNat? with | some n => .ok n | none => fail eParams "rev must be a natural number"
  | none =>
    let b := match paramOpt p "branch" with | some (.str b) => b | _ => Store.mainBranch
    match branches.lookup b with | some h => .ok h | none => fail eNotFound s!"no branch '{b}'"

def revOf (st : ApiState) (p : J) : R Revision := do
  let r ← revIdIn st.store.branches p
  match st.store.getRev r with
  | some rv => .ok rv
  | none => fail eNotFound s!"no revision {r}"

def decOp : J → D Op
  | .obj [("put", .arr [.str id, o])] => do .ok (.put id (← decObject o))
  | .obj [("remove", .str id)] => .ok (.remove id)
  | _ => .error "malformed op (expected {\"put\": [id, object]} or {\"remove\": id})"

private def candidatePrefix := "noema.isolated.v1/"

def decTxn (st : ApiState) (p : J) : R Txn := do
  let branch := match paramOpt p "branch" with | some (.str b) => b | _ => Store.mainBranch
  let message := match paramOpt p "message" with | some (.str m) => m | _ => ""
  if message.startsWith candidatePrefix then fail eRejected "reserved isolated edit marker"
  let base ← match paramOpt p "base" with
    | some j => match j.getNat? with | some n => .ok n | none => fail eParams "base must be a natural number"
    | none => match st.store.head branch with | some h => .ok h | none => fail eNotFound s!"no branch '{branch}'"
  let ops ← liftD (decList decOp (← param p "ops"))
  let strList (k : String) : R (List String) := match paramOpt p k with
    | none => .ok []
    | some j => liftD (decList (fun x => need x.getStr? s!"{k} entries must be strings") j)
  let evidence ← match paramOpt p "evidence" with
    | none => .ok []
    | some j => liftD (decList (fun x => match x with
        | .arr [.str pid, ev] => do .ok (pid, ← decEvidence ev)
        | _ => .error "evidence entries are [propId, evidence]") j)
  .ok { branch, base, ops, evidence,
        author := (match paramOpt p "author" with | some (.str a) => a | _ => "agent"),
        role := (match paramOpt p "role" with | some (.str r) => r | _ => "agent"),
        message,
        time := st.store.clock,
        authorizedChanges := ← strList "authorizedChanges",
        protectedContracts := ← strList "protectedContracts",
        requiredProps := ← strList "requiredProps",
        draft := pBool p "draft" false }

def decExprP (p : J) (k : String := "expr") : R Expr := do liftD (decExpr (← param p k))

/-! ## Methods -/

structure Method where
  name : String
  summary : String
  params : List (String × String)
  run : ApiState → J → R (ApiState × J)

def pure_ (f : ApiState → J → R J) : ApiState → J → R (ApiState × J) := fun st p => do .ok (st, ← f st p)

def paginate (xs : List α) (p : J) : R (List α × J) := do
  let off ← pNat p "offset" 0
  let lim ← pNat p "limit" 100
  let page := (xs.drop off).take lim
  .ok (page, .obj [("offset", .num off), ("limit", .num lim), ("total", .num xs.length),
                   ("more", .bool (off + page.length < xs.length))])

/-- The answer of `object.get` for object `id` of revision `rid`, from what the revision holds at `id`. -/
def objectGetJ (rid : RevId) (id : ObjId) : Option SemObject → R J
  | some o => .ok (.obj [("id", .str id), ("rev", .num rid), ("kind", .str o.kind),
      ("contentId", .str (Hash.contentIdOf o).hex), ("object", encObject o),
      ("text", .str (Project.objectLine id o)), ("deps", strs o.deps.eraseDups),
      ("next", strs ["query.rdeps", "query.affected", "txn.preview"])])
  | none => fail eNotFound s!"no object '{id}' in revision {rid}"

/-- The answer of `branch.list`. -/
def branchListJ (branches : List (String × RevId)) : J :=
  .arr (branches.map fun (b, r) => .obj [("branch", .str b), ("head", .num r)])

def mObjectGet : Method :=
  { name := "object.get", summary := "Fetch one semantic object by logical identity.",
    params := [("id", "object identity"), ("rev|branch", "revision (default: head of main)")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let id ← pStr p "id"
      objectGetJ rv.id id (rv.snapshot.get? id) }

def mObjectList : Method :=
  { name := "object.list", summary := "List object identities with kinds (filter by kind/prefix; paginated).",
    params := [("kind", "optional kind filter"), ("prefix", "optional identity prefix"), ("offset,limit", "pagination")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let kind : Option String := match paramOpt p "kind" with | some (.str k) => some k | _ => none
      let pre : String := match paramOpt p "prefix" with | some (.str k) => k | _ => ""
      let xs := rv.snapshot.entries.filter fun (id, o) => id.startsWith pre && (kind.map (· == o.kind)).getD true
      let (page, pmeta) ← paginate xs p
      .ok (.obj [("rev", .num rv.id), ("objects", .arr (page.map fun (id, o) => .obj [("id", .str id), ("kind", .str o.kind)])),
                 ("page", pmeta)]) }

def mObjectSearch : Method :=
  { name := "object.search", summary := "Semantic search: identities, notes, or objects referencing a given identity.",
    params := [("text", "substring of identity or note text"), ("references", "optional identity that results must reference")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let txt := match paramOpt p "text" with | some (.str t) => t | _ => ""
      let refs := match paramOpt p "references" with | some (.str r) => some r | _ => none
      let hit (id : ObjId) (o : SemObject) : Bool :=
        ((id.splitOn txt).length > 1 || txt.isEmpty ||
          (match o with | .note _ t => (t.splitOn txt).length > 1 | _ => false)) &&
        (refs.map fun r => o.deps.contains r).getD true
      let xs := rv.snapshot.entries.filter fun (id, o) => hit id o
      let (page, pmeta) ← paginate xs p
      .ok (.obj [("results", .arr (page.map fun (id, o) => .obj [("id", .str id), ("kind", .str o.kind)])), ("page", pmeta)]) }

def mDeps : Method :=
  { name := "query.deps", summary := "Direct or transitive dependencies of an object (conservative, complete).",
    params := [("id", "identity"), ("transitive", "bool, default false")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let id ← pStr p "id"
      let ds := if pBool p "transitive" false then (rv.snapshot.closure [id]).filter (· != id) else (rv.snapshot.depsOf id).eraseDups
      let (page, pmeta) ← paginate ds p
      .ok (.obj [("id", .str id), ("deps", strs page), ("page", pmeta)]) }

def mRdeps : Method :=
  { name := "query.rdeps", summary := "Objects that (transitively) depend on the given identities: impact analysis.",
    params := [("ids", "array of identities")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let ids ← liftD (decList (fun x => need x.getStr? "ids must be strings") (← param p "ids"))
      let aff := (rv.snapshot.affected ids).filter fun x => !ids.contains x
      let (page, pmeta) ← paginate aff p
      .ok (.obj [("affected", strs page), ("page", pmeta), ("guarantee", .str "Noema.Snapshot.affected_complete")]) }

def mAuthorityOf : Method :=
  { name := "query.authority", summary := "Host authority (host.* effect operations) reachable from an object.",
    params := [("id", "identity")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let id ← pStr p "id"
      .ok (.obj [("id", .str id), ("hostOps", strs (rv.snapshot.hostAuthority id))]) }

def mExprCheck : Method :=
  { name := "expr.check", summary := "Type check a closed expression against a revision (verified checker).",
    params := [("expr", "expression"), ("effects", "permitted effect ids, default []")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let e ← decExprP p
      let effs ← match paramOpt p "effects" with
        | none => .ok []
        | some j => liftD (decList (fun x => need x.getStr? "effects must be strings") j)
      match Check.infer rv.snapshot.toProgram [] effs e with
      | .ok t => .ok (.obj [("type", encTy t), ("text", .str (toString t)), ("guarantee", .str "Noema.Check.infer_sound")])
      | .error d => fail eType "type error" (encDiag d) }

def recordTrace (st : ApiState) (rv : Revision) (e : Expr) (rs : List Value) (d : DriveResult (List HandlerResult))
    (arg : Option Value := none) : ApiState × Nat :=
  let rec_ : TraceRecord := { id := st.nextTrace, rev := rv.id, expr := e, responses := rs, arg,
                              outcome := (encDriveOutcome d.outcome).render, events := d.trace, steps := d.steps }
  ({ st with traces := st.traces ++ [rec_], nextTrace := st.nextTrace + 1 }, st.nextTrace)

/-- The starting configuration of an evaluation: the closed expression itself, or its
application to a run-time argument (`applyConfig`). -/
def startConfig (e : Expr) : Option Value → Config
  | none => Config.start e
  | some v => applyConfig e v

/-- A run-time data argument (WG-6261): `{"value": <object id>}` names a value object of the
revision; `{"ty": <type>, "hex": <compact encoding>}` gives the data inline.  Either way the data is
checked against its declared type (`DataVal.check`, sound by `DataVal.check_sound`). -/
def decDataArg (rv : Revision) (j : J) : R (Ty × DataVal) := do
  let (ty, d) ← match j with
    | .obj [("value", .str id)] => match rv.snapshot.get? id with
      | some (.value vd) => .ok (vd.ty, vd.val)
      | some _ => fail eType s!"'{id}' is not a value object"
      | none => fail eNotFound s!"no object '{id}' in revision {rv.id}"
    | j => do let vd ← liftD (decValueDeclJ j); .ok (vd.ty, vd.val)
  if DataVal.check rv.snapshot.toProgram ty d then .ok (ty, d)
  else fail eType s!"the data value does not have its declared type {ty}"

def mExprEval : Method :=
  { name := "expr.eval", summary := "Evaluate a closed expression on the reference machine, optionally applied to a run-time data argument. Effect requests are answered only from the supplied 'responses' (replay/simulation): no host authority.",
    params := [("expr", "expression (a function when 'arg' is given)"), ("fuel", "step budget, default 100000"),
               ("responses", "values answering effect requests in order"),
               ("arg", "optional run-time argument: {value: <value object id>} or {ty, hex} (compact data encoding); checked against its type")],
    run := fun st p => do
      let rv ← revOf st p
      let e ← decExprP p
      let fuel ← pNat p "fuel" 100000
      let rs ← match paramOpt p "responses" with
        | none => .ok []
        | some j => liftD (decList (decValue 64) j)
      let arg ← match paramOpt p "arg" with
        | none => .ok none
        | some j => do let (_, d) ← decDataArg rv j; .ok (some d.toValue)
      let d := driveWith rv.snapshot.toProgram rs fuel (startConfig e arg)
      let (st', tid) := recordTrace st rv e rs d arg
      .ok (st', .obj [("result", encDriveOutcome d.outcome), ("steps", .num d.steps), ("trace", .num tid),
                      ("next", strs ["trace.get", "trace.replay"])]) }

def mTraceGet : Method :=
  { name := "trace.get", summary := "Inspect a recorded execution: causal sequence of requests, responses and outcome.",
    params := [("trace", "trace id")],
    run := pure_ fun st p => do
      let tid ← pNat p "trace" 0
      match st.traces.find? (·.id == tid) with
      | some t => .ok (.obj [("trace", .num t.id), ("rev", .num t.rev), ("expr", encExpr t.expr), ("hasArg", .bool t.arg.isSome), ("steps", .num t.steps),
                             ("events", .arr (t.events.map encEvent)), ("outcome", .str t.outcome)])
      | none => fail eNotFound s!"no trace {tid}" }

def mTraceReplay : Method :=
  { name := "trace.replay", summary := "Deterministically replay a recorded execution and compare.",
    params := [("trace", "trace id")],
    run := pure_ fun st p => do
      let tid ← pNat p "trace" 0
      match st.traces.find? (·.id == tid) with
      | none => fail eNotFound s!"no trace {tid}"
      | some t =>
        match st.store.getRev t.rev with
        | none => fail eNotFound "revision missing"
        | some rv =>
          let d := driveWith rv.snapshot.toProgram t.responses (t.steps + 1) (startConfig t.expr t.arg)
          let same := (encDriveOutcome d.outcome).render == t.outcome && d.steps == t.steps
          .ok (.obj [("identical", .bool same), ("steps", .num d.steps), ("result", encDriveOutcome d.outcome),
                     ("guarantee", .str "Noema.replay_faithful")]) }

def mTxnPreview : Method :=
  { name := "txn.preview", summary := "Run the transaction lifecycle (validate, analyse, obligations, verify) without committing.",
    params := [("ops", "[{put:[id,object]} | {remove:id}]"), ("branch,base,author,role,message", "optional"),
               ("authorizedChanges,protectedContracts,requiredProps", "identity lists"), ("evidence", "[[propId, evidence]]"),
               ("draft", "bool")],
    run := pure_ fun st p => do
      let t ← decTxn st p
      match Txn.previewIn verifier st.store t with
      | .ok pv => .ok (.obj [("preview", encPreview pv), ("next", strs ["txn.commit", "txn.propose"])])
      | .error r => fail eRejected "preview rejected" (encRejection r) }

def mTxnCommit : Method :=
  { name := "txn.commit", summary := "Commit a transaction atomically; rejection leaves the store unchanged.",
    params := [("(as txn.preview)", "")],
    run := fun st p => do
      let t ← decTxn st p
      match Txn.commit verifier st.policy st.store t with
      | .ok (s', r) =>
        let summary := match s'.getRev r with | some rv => encRevision rv | none => .null
        .ok ({ st with store := s' }, .obj [("committed", .bool true), ("rev", .num r), ("revision", summary),
          ("next", strs ["rev.diff", "project.markdown", "query.rdeps"])])
      | .error r => fail eRejected "transaction rejected" (encRejection r) }

def mTxnRebase : Method :=
  { name := "txn.rebase", summary := "Re-target a transaction to the current branch head when its operations do not clash.",
    params := [("(as txn.preview)", "")],
    run := pure_ fun st p => do
      let t ← decTxn st p
      match Txn.rebase st.store t with
      | .ok t' => .ok (.obj [("base", .num t'.base), ("next", strs ["txn.commit"])])
      | .error r => fail eRejected "rebase rejected" (encRejection r) }

def mPropose : Method :=
  { name := "txn.propose", summary := "Store a reviewable proposed transaction with its preview.",
    params := [("(as txn.preview)", "")],
    run := fun st p => do
      let t ← decTxn st p
      match Store.propose verifier st.store t with
      | .ok (s', pid) => .ok ({ st with store := s' }, .obj [("proposal", .num pid), ("next", strs ["proposal.approve", "proposal.land"])])
      | .error r => fail eRejected "proposal rejected" (encRejection r) }

/-- The marker links an isolated revision to its durable draft. Check the
revision number and the draft as well as the prefix. Aliases, edits to the
branch and rejection of the draft cannot erase the revision's ancestry. -/
def candidateMarker (rev : RevId) : String := candidatePrefix ++ s!"{rev}/"

def candidatePair (pr : Proposal) (r : Revision) : Bool :=
  pr.txn.draft && pr.txn.branch.startsWith "candidate/" &&
    r.info.message.startsWith (candidateMarker r.id) &&
    r.info.message == pr.txn.message && r.parents == [pr.txn.base]

def isolatedHistory (s : Store) (rev : RevId) : Bool :=
  s.proposals.any (fun p => p.txn.draft && p.txn.branch.startsWith "candidate/") &&
    (s.log rev).any fun r => s.proposals.any (candidatePair · r)

def mApprove : Method :=
  { name := "proposal.approve", summary := "Approve a proposal (approver must differ from its author).",
    params := [("proposal", "id"), ("approver", "name")],
    run := fun st p => do
      let pid ← pNat p "proposal" 0
      let who ← pStr p "approver"
      if (st.store.findProposal pid).any (fun pr => st.store.revs.any (candidatePair pr)) then
        fail eRejected "isolated drafts cannot be approved for promotion"
      match Store.approve st.policy st.store pid who with
      | .ok s' => .ok ({ st with store := s' }, .obj [("approved", .bool true)])
      | .error r => fail eRejected "approval rejected" (encRejection r) }

def mRejectProposal : Method :=
  { name := "proposal.reject", summary := "Reject a proposal.", params := [("proposal", "id")],
    run := fun st p => do
      let pid ← pNat p "proposal" 0
      match Store.rejectProposal st.store pid with
      | .ok s' => .ok ({ st with store := s' }, .obj [("rejected", .bool true)])
      | .error r => fail eRejected "reject failed" (encRejection r) }

def mLand : Method :=
  { name := "proposal.land", summary := "Commit an approved proposal through the full pipeline.", params := [("proposal", "id")],
    run := fun st p => do
      let pid ← pNat p "proposal" 0
      match Store.land verifier st.policy st.store pid with
      | .ok (s', r) => .ok ({ st with store := s' }, .obj [("committed", .bool true), ("rev", .num r)])
      | .error r => fail eRejected "landing rejected" (encRejection r) }

def mProposals : Method :=
  { name := "proposal.list", summary := "List proposals with state and preview summary.", params := [],
    run := pure_ fun st _ => .ok (.arr (st.store.proposals.map fun pr =>
      .obj [("proposal", .num pr.id), ("state", .str (reprStr pr.state)), ("author", .str pr.txn.author),
            ("message", .str pr.txn.message), ("approvals", strs pr.approvals), ("preview", encPreview pr.preview)])) }

def mBranchCreate : Method :=
  { name := "branch.create", summary := "Create a branch at a revision (O(1), structurally shared).",
    params := [("name", "branch"), ("rev|branch", "source")],
    run := fun st p => do
      let rv ← revOf st (match p with | .obj kvs => .obj (kvs.filter (·.1 != "name")) | j => j)
      let name ← pStr p "name"
      match st.store.createBranch name rv.id with
      | .ok s' => .ok ({ st with store := s' }, .obj [("branch", .str name), ("head", .num rv.id)])
      | .error r => fail eRejected "branch creation rejected" (encRejection r) }

def mBranchList : Method :=
  { name := "branch.list", summary := "List branches and heads.", params := [],
    run := pure_ fun st _ => .ok (branchListJ st.store.branches) }

def mRevLog : Method :=
  { name := "rev.log", summary := "Ancestry of a revision (immutable history).", params := [("rev|branch", "start")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let (page, pmeta) ← paginate (st.store.log rv.id) p
      .ok (.obj [("log", .arr (page.map encRevision)), ("page", pmeta)]) }

def mRevGet : Method :=
  { name := "rev.get", summary := "Revision metadata and verification summary.", params := [("rev|branch", "revision")],
    run := pure_ fun st p => do .ok (encRevision (← revOf st p)) }

def mRevDiff : Method :=
  { name := "rev.diff", summary := "Semantic difference between two revisions (object level).", params := [("a", "rev"), ("b", "rev")],
    run := pure_ fun st p => do
      let a ← pNat p "a" 0
      let b ← pNat p "b" 0
      match st.store.diffRevs a b with
      | some d => .ok (encDiff d)
      | none => fail eNotFound "unknown revision" }

def mRollback : Method :=
  { name := "rev.rollback", summary := "Restore an earlier revision's program as a new revision (through the commit pipeline).",
    params := [("branch", "branch"), ("target", "revision to restore"), ("author,role", "optional")],
    run := fun st p => do
      let b := match paramOpt p "branch" with | some (.str b) => b | _ => Store.mainBranch
      let tgt ← pNat p "target" 0
      if isolatedHistory st.store tgt then
        fail eRejected "cannot restore an isolated candidate as a trusted revision"
      let author := match paramOpt p "author" with | some (.str a) => a | _ => "agent"
      let role := match paramOpt p "role" with | some (.str a) => a | _ => "agent"
      match Txn.rollbackTxn st.store b tgt author role st.store.clock with
      | .error r => fail eRejected "rollback rejected" (encRejection r)
      | .ok t =>
        match Txn.commit verifier st.policy st.store t with
        | .ok (s', r) => .ok ({ st with store := s' }, .obj [("committed", .bool true), ("rev", .num r)])
        | .error r => fail eRejected "rollback rejected" (encRejection r) }

def encConflict (c : Merge.Conflict) : J := .str (reprStr c)

def mMerge : Method :=
  { name := "merge", summary := "Three-way semantic merge of 'source' into 'target' (preview with commit=false).",
    params := [("target", "branch"), ("source", "branch"), ("commit", "bool, default true")],
    run := fun st p => do
      let tgt ← pStr p "target"
      let src ← pStr p "source"
      if (st.store.head src).any (isolatedHistory st.store) then
        fail eRejected "cannot merge an isolated candidate"
      match Merge.mergeTxn verifier st.policy st.store tgt src "agent" "agent" st.store.clock with
      | .error (.missing m) => fail eNotFound m
      | .error (.conflicts rep) =>
        fail eRejected "semantic merge conflicts" (.obj [("unresolved", .arr (rep.unresolved.map encConflict)),
          ("resolved", .arr (rep.resolved.map encConflict))])
      | .ok (rep, t) =>
        if !(pBool p "commit" true) then
          .ok (st, .obj [("mergeable", .bool true), ("resolved", .arr (rep.resolved.map encConflict)), ("ops", .num t.ops.length)])
        else match Txn.commit verifier st.policy st.store t with
          | .ok (s', r) => .ok ({ st with store := s' }, .obj [("committed", .bool true), ("rev", .num r),
              ("resolved", .arr (rep.resolved.map encConflict))])
          | .error r => fail eRejected "merge commit rejected" (encRejection r) }

def mPropCheck : Method :=
  { name := "prop.check", summary := "Check evidence for a proposition (verified checkers; tests never yield 'proven').",
    params := [("prop", "proposition or {\"id\": propId}"), ("evidence", "evidence")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let pj ← param p "prop"
      let pe ← match pj with
        | .obj [("id", .str pid)] => match rv.snapshot.get? pid with
          | some (.prop d) => .ok d.stmt
          | _ => fail eNotFound s!"no proposition '{pid}'"
        | j => liftD (decProp j)
      let ev ← liftD (decEvidence (← param p "evidence"))
      let (status, msg) := Optimize.checkEvidenceCert rv.snapshot.toProgram pe ev
      .ok (.obj [("status", .str status.name), ("message", .str msg),
                 ("guarantee", .str "Noema.checkEvidence_proven_sound, Noema.checkEvidence_disproven_sound")]) }

def mMachineRun : Method :=
  { name := "machine.run", summary := "Apply a sequence of transitions to a state machine (guards and invariants enforced; rejected transitions leave state unchanged).",
    params := [("machine", "machine id"), ("steps", "[[transition, paramValue], ...]"), ("fuel", "per-evaluation budget")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let mid ← pStr p "machine"
      let fuel ← pNat p "fuel" 100000
      let m ← match rv.snapshot.get? mid with
        | some (.machine m) => .ok m
        | _ => fail eNotFound s!"no machine '{mid}'"
      let P := rv.snapshot.toProgram
      let steps ← liftD (decList (fun x => match x with
        | .arr [.str t, v] => do .ok (t, ← decValue 64 v)
        | _ => .error "steps are [transition, value]") (← param p "steps"))
      let some s0 := initState P m fuel | fail eRejected "initial state could not be computed"
      let noHost : Handler Unit := ⟨fun s _ _ => (s, .abort "machine.run grants no effects")⟩
      let (_, out) := steps.foldl (fun (s, acc) (t, v) =>
        let r := applyTransition P m fuel noHost () s t v
        (r.state, acc ++ [.obj [("transition", .str t), ("verdict", .str (reprStr r.verdict)), ("state", encValue r.state)]]))
        (s0, ([] : List J))
      .ok (.obj [("initial", encValue s0), ("steps", .arr out), ("guarantee", .str "Noema.reject_unchanged, Noema.accepted_invariants")]) }

def mProject : Method :=
  { name := "project", summary := "Derived projection of a revision: format = text | markdown | dot | json.",
    params := [("format", "text|markdown|dot|json")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let fmt := match paramOpt p "format" with | some (.str f) => f | _ => "text"
      let s := rv.snapshot
      match fmt with
      | "text" => .ok (.obj [("text", .str s.toText)])
      | "markdown" => .ok (.obj [("markdown", .str (s.toMarkdown s!"Revision {rv.id}" rv.info.summary))])
      | "dot" => .ok (.obj [("dot", .str s.toDot)])
      | "json" => .ok (.obj [("objects", .arr (s.entries.map fun (id, o) => .obj [("id", .str id), ("object", encObject o)]))])
      | f => fail eParams s!"unknown format '{f}'" }

def mMetaRun : Method :=
  { name := "meta.propose", summary := "Run a metaprogram (a definition returning meta.List meta.Op) and turn its result into a proposed transaction preview. Metaprograms never modify the store directly.",
    params := [("expr", "closed expression of type meta.List meta.Op"), ("fuel", "budget")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let e ← decExprP p
      let fuel ← pNat p "fuel" 1000000
      let P := rv.snapshot.toProgram
      match Check.infer P [] [] e with
      | .error d => fail eType "metaprogram does not type check" (encDiag d)
      | .ok _ =>
        match (run P fuel (Config.start e)).1 with
        | .value v =>
          match Meta.opsOfValue v with
          | .error m => fail eRejected s!"metaprogram result is not a list of operations: {m}"
          | .ok mops =>
            let ops : List Op := mops.map fun | .put id o => .put id o | .remove id => .remove id
            let t : Txn := { branch := Store.mainBranch, base := rv.id, ops, author := "metaprogram", role := "agent",
                             time := st.store.clock, message := "metaprogram proposal" }
            match Txn.previewIn verifier st.store t with
            | .ok pv => .ok (.obj [("ops", .arr (ops.map fun
                  | .put id o => .obj [("put", .arr [.str id, encObject o])]
                  | .remove id => .obj [("remove", .str id)])), ("preview", encPreview pv),
                  ("next", strs ["txn.commit with these ops", "txn.propose"])])
            | .error r => fail eRejected "preview rejected" (encRejection r)
        | _ => fail eRejected "metaprogram did not produce a value within the budget" }

/-- How one primitive is compiled, for reports. -/
def encChoice (pol : Primitive.Policy) (id : ObjId) (d : PrimitiveDecl) (c : Primitive.Choice) : J :=
  .obj ([("primitive", .str id),
         ("choice", .str (match c with | .fast _ => "fast" | .reference _ => "reference")),
         ("declaredFast", match d.fast with
            | some f => encFastImplJ f
            | none => .null),
         ("evidence", match d.agreement with
            | some a => .str (Primitive.statusLabel a.status)
            | none => .str "none"),
         ("accepted", .arr (pol.accept.map fun st => .str (Primitive.statusLabel st)))] ++
        (match c with | .reference why => [("reason", .str why)] | .fast _ => []))

def encPrimReport (pol : Primitive.Policy) (s : Snapshot) : J :=
  .arr ((Primitive.report pol s).filterMap fun (id, c) =>
    match s.get? id with
    | some (.primitive d) => some (encChoice pol id d c)
    | _ => none)

def mPrimitivePlan : Method :=
  { name := "primitive.plan",
    summary := "Which implementation a backend compiles for each primitive object of a revision under the operator's primitive policy (default: the fast path only if its agreement evidence is proven; otherwise the reference definition). The Wasm backend always compiles the reference definitions.",
    params := [("rev,branch", "optional"), ("backend", "native (default) | wasm")],
    run := pure_ fun st p => do
      let rv ← revOf st p
      let wasm := match p.get? "backend" with | some (.str "wasm") => true | _ => false
      let pol : Primitive.Policy := if wasm then ⟨[], false, [], []⟩ else st.primPolicy
      .ok (.obj [("rev", .num rv.id), ("backend", .str (if wasm then "wasm" else "native")),
                 ("primitives", encPrimReport pol rv.snapshot),
                 ("guarantee", .str "Noema.Primitive.specializeChecked_typed")]) }

def vocabulary : J :=
  .obj [
    ("types", strs ["int", "bool", "str", "unit", "u64", "{tvar:i}", "{arrow:[dom,[effects],cod]}", "{adt:[name,[args]]}"]),
    ("expressions", strs ["var", "lit", "fn", "app", "let", "ref", "con", "case", "prim", "if", "perform", "fail", "named"]),
    ("primitives", .arr (allPrims.map fun p => .obj [("name", .str p.name),
        ("args", .arr (p.sig.1.map encTy)), ("result", encTy p.sig.2)])),
    ("objects", strs ["type", "effect", "defn", "machine", "prop", "evidence", "resource", "note", "foreign", "mir", "spirv", "tool", "primitive"]),
    ("hostEffects", .arr (Authority.hostEffects.map fun (id, d) => .obj [("id", .str id), ("arg", encTy d.arg), ("res", encTy d.res)])),
    ("verificationStatuses", strs ["proven", "disproven", "runtime-enforced", "bounded-verified", "assumed", "unresolved"]),
    ("evidence", strs ["decide", "bounded", "leanTerm", "assume", "rewrite"]),
    ("trustedNamespaces", strs ["noema.", "host.", "meta. (installed at genesis)"]),
    ("semantics", .str "de Bruijn indices (0 = innermost); fn binds argument at 0 and itself at 1; case alternatives bind constructor fields with the last field at 0; reference machine Noema.step / Noema.run")]

/-- All methods; `noema.describe` is added by `handle`. -/
def methods : List Method :=
  [mObjectGet, mObjectList, mObjectSearch, mDeps, mRdeps, mAuthorityOf, mExprCheck, mExprEval, mTraceGet, mTraceReplay,
   mTxnPreview, mTxnCommit, mTxnRebase, mPropose, mApprove, mRejectProposal, mLand, mProposals,
   mPrimitivePlan, mBranchCreate, mBranchList, mRevLog, mRevGet, mRevDiff, mRollback, mMerge, mPropCheck, mMachineRun, mProject, mMetaRun]

def describe (extra : List (String × String)) : J :=
  .obj [("name", .str "noema"), ("protocol", .str "JSON-RPC 2.0, one request per line"),
        ("methods", .arr ((methods.map fun m => .obj [("method", .str m.name), ("summary", .str m.summary),
            ("params", .obj (m.params.map fun (k, v) => (k, .str v)))]) ++
          extra.map fun (n, s) => .obj [("method", .str n), ("summary", .str s)])),
        ("vocabulary", vocabulary)]

/-- Handle one parsed request.  `extra` names shell-provided methods (for
self-description only). -/
def handleJ (extra : List (String × String)) (st : ApiState) (req : J) : ApiState × J :=
  let id := (req.get? "id").getD .null
  match req.get? "method" with
  | some (.str "noema.describe") => (st, ok id (describe extra))
  | some (.str m) =>
    let params := (req.get? "params").getD (.obj [])
    match methods.find? (·.name == m) with
    | none => (st, err id eMethod s!"unknown method '{m}'" (.obj [("next", .str "noema.describe")]))
    | some meth =>
      match meth.run st params with
      | .ok (st', r) => (st', ok id r)
      | .error (c, msg, d) => (st, err id c msg d)
  | _ => (st, err id eInvalid "missing method")

def handle (extra : List (String × String)) (st : ApiState) (line : String) : ApiState × String :=
  match parse line with
  | .error e => (st, (err .null eParse e).render)
  | .ok req => let (st', r) := handleJ extra st req; (st', r.render)

/-- A rejected or failing request never changes the API state. -/
theorem handleJ_error_unchanged (extra) (st : ApiState) (req : J) (m : String) (meth : Method)
    (hm : req.get? "method" = some (.str m)) (hne : m ≠ "noema.describe")
    (hf : methods.find? (·.name == m) = some meth) {c msg d}
    (he : meth.run st ((req.get? "params").getD (.obj [])) = .error (c, msg, d)) :
    (handleJ extra st req).1 = st := by
  unfold handleJ
  rw [hm]
  split
  · next h => cases h; exact absurd rfl hne
  · next heq => cases heq; simp only [hf, he]
  · next h => exact absurd rfl (h m)

end Noema.Api
